"""Train ONNX slot 8 (EA2027-N08): Mixture-of-Experts + uncertainty gate.

NEW IDEA vs slots 1-7 (all single networks):
  * 4 expert MLPs each learn a different sub-space of the same 12 features.
  * A softmax GATING network routes each bar to a weighted mix of experts.
  * Output has 5 values: [fused_prob, e0, e1, e2, e3].
  * The EA computes DISAGREEMENT = std(e0..e3) as epistemic uncertainty.
    High disagreement means "no expert is confident" -> the EA SKIPS the
    trade. This is the first ONNX slot that uses model self-uncertainty as a
    risk filter, on top of the proven N07 staged-breakeven engine.

  * 12 features (same proven set as N02/N07, so EA feature code is reused).
  * label = decisive-direction binary (forward-6-bar return > +/-0.6 ATR),
            ambiguous bars dropped, exactly like N07 (win-rate oriented).
  * Load-balancing loss prevents expert collapse (all bars -> one expert).
  * opset12, batch dynamic, normalization folded into graph.

Outputs:
  models/EA2027_N08.onnx
  config/onnx_n08.json

Usage:
  python scripts/onnx_train_n08.py
"""
import datetime
import json
import os

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

try:
    import onnx
    import onnxruntime as ort
except ImportError as exc:  # pragma: no cover
    raise SystemExit("Install onnx + onnxruntime first") from exc

try:
    import MetaTrader5 as mt5
except ImportError as exc:  # pragma: no cover
    raise SystemExit("Install MetaTrader5 first") from exc

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "models")
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N08.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n08.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom1_atr", "mom5_atr", "mom20_atr", "rsi14",
    "ema20_dev", "ema50_dev", "ema20_50_spread", "ema20_slope",
    "atr_pct", "pos20", "atr_expand", "pos50",
]
N_IN, N_EXPERTS, N_H = len(FEATURES), 4, 8
N_OUT = 1 + N_EXPERTS  # fused + each expert prob => 5 values
HORIZON = 6
MARGIN_ATR = 0.6
WARMUP = 360
EPOCHS = 40
BATCH = 256
LR = 2e-3
LB_WEIGHT = 0.02       # load-balancing loss weight
SEED = 20270108


def ema(x, period):
    a = 2.0 / (period + 1.0)
    out = np.empty_like(x)
    out[0] = x[0]
    for i in range(1, len(x)):
        out[i] = a * x[i] + (1.0 - a) * out[i - 1]
    return out


def true_range(high, low, close):
    prev = np.concatenate(([close[0]], close[:-1]))
    return np.maximum.reduce([high - low, np.abs(high - prev), np.abs(low - prev)])


def wilder(x, period):
    out = np.empty_like(x)
    out[0] = x[0]
    a = 1.0 / period
    for i in range(1, len(x)):
        out[i] = out[i - 1] + a * (x[i] - out[i - 1])
    return out


def rsi(close, period=14):
    diff = np.diff(close, prepend=close[0])
    gain = wilder(np.maximum(diff, 0.0), period)
    loss = wilder(np.maximum(-diff, 0.0), period)
    rs = np.divide(gain, loss, out=np.ones_like(gain), where=loss > 1e-12)
    r = 100.0 - 100.0 / (1.0 + rs)
    r[gain + loss < 1e-12] = 50.0
    return r


def rolling_hh(high, period):
    out = np.empty_like(high)
    for i in range(len(high)):
        out[i] = high[max(0, i - period + 1):i + 1].max()
    return out


def rolling_ll(low, period):
    out = np.empty_like(low)
    for i in range(len(low)):
        out[i] = low[max(0, i - period + 1):i + 1].min()
    return out


def lag(arr, k):
    out = np.empty_like(arr)
    out[:k] = arr[0]
    out[k:] = arr[:-k]
    return out


def build_features(close, high, low):
    n = len(close)
    tr = true_range(high, low, close)
    atr14 = wilder(tr, 14)
    atr50 = wilder(tr, 50)
    a = np.where(atr14 > 1e-9, atr14, 1e-9)
    e20, e50 = ema(close, 20), ema(close, 50)
    r14 = rsi(close, 14)
    hh20, ll20 = rolling_hh(high, 20), rolling_ll(low, 20)
    hh50, ll50 = rolling_hh(high, 50), rolling_ll(low, 50)
    f = np.zeros((n, N_IN), dtype=np.float32)
    f[:, 0] = (close - lag(close, 1)) / a
    f[:, 1] = (close - lag(close, 5)) / a
    f[:, 2] = (close - lag(close, 20)) / a
    f[:, 3] = (r14 - 50.0) / 50.0
    f[:, 4] = (close - e20) / a
    f[:, 5] = (close - e50) / a
    f[:, 6] = (e20 - e50) / a
    f[:, 7] = (e20 - lag(e20, 5)) / a
    f[:, 8] = atr14 / close * 1000.0
    f[:, 9] = 2.0 * (close - ll20) / np.maximum(hh20 - ll20, 1e-9) - 1.0
    f[:, 10] = atr14 / np.maximum(atr50, 1e-9) - 1.0
    f[:, 11] = 2.0 * (close - ll50) / np.maximum(hh50 - ll50, 1e-9) - 1.0
    return f, atr14


class Expert(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(N_IN, N_H), nn.ReLU(),
            nn.Linear(N_H, 1), nn.Sigmoid(),
        )

    def forward(self, x):
        return self.net(x)          # [B,1]


class MoE(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.experts = nn.ModuleList([Expert() for _ in range(N_EXPERTS)])
        self.gate = nn.Sequential(nn.Linear(N_IN, N_EXPERTS), nn.Softmax(dim=-1))

    def forward(self, x):
        z = (x - self.mean) / self.std
        w = self.gate(z)                                   # [B,E]
        probs = torch.cat([e(z) for e in self.experts], dim=1)  # [B,E]
        fused = (w * probs).sum(dim=1, keepdim=True)       # [B,1]
        return torch.cat([fused, probs], dim=1)            # [B,5]


def main():
    os.makedirs(MODEL_DIR, exist_ok=True)
    torch.manual_seed(SEED)
    np.random.seed(SEED)
    dev = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print("GPU:", torch.cuda.get_device_name(0) if torch.cuda.is_available() else "CPU")

    if not mt5.initialize(path=TERMINAL):
        raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
    rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
    mt5.shutdown()
    if rates is None or len(rates) < 10000:
        raise RuntimeError("Not enough XAUUSD H1 history")

    close = np.array([r["close"] for r in rates], dtype=np.float64)
    high = np.array([r["high"] for r in rates], dtype=np.float64)
    low = np.array([r["low"] for r in rates], dtype=np.float64)
    print("Bars:", len(close))

    feats, atr = build_features(close, high, low)
    n = len(close)
    fwd = np.full(n, np.nan, dtype=np.float64)
    fwd[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / np.where(
        atr[:n - HORIZON] > 1e-9, atr[:n - HORIZON], 1e-9)

    label = np.full(n, -1, dtype=np.int64)
    label[fwd > MARGIN_ATR] = 1
    label[fwd < -MARGIN_ATR] = 0

    split = int(n * 0.8)
    tr_idx = np.arange(WARMUP, split - HORIZON)
    va_idx = np.arange(split, n - HORIZON)
    tr_idx = tr_idx[label[tr_idx] >= 0]
    va_idx = va_idx[label[va_idx] >= 0]
    print("Train decisive bars:", len(tr_idx), "| val:", len(va_idx))

    mean = feats[tr_idx].mean(axis=0)
    std = feats[tr_idx].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xtr = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Ytr = torch.tensor(label[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(label[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = MoE(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)

    def loss_fn(out, y):
        bce = F.binary_cross_entropy(out[:, 0:1], y)
        # load balancing: encourage uniform expert usage (prevent collapse)
        z = (Xtr - model.mean) / model.std
        usage = model.gate(z).mean(dim=0)              # [E]
        lb = (usage * N_EXPERTS).var()                # 0 when perfectly balanced
        return bce + LB_WEIGHT * lb

    for ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(len(Xtr), device=dev)
        tot = 0.0
        for s in range(0, len(perm), BATCH):
            ii = perm[s:s + BATCH]
            opt.zero_grad()
            loss = loss_fn(model(Xtr[ii]), Ytr[ii])
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            tot += loss.item() * len(ii)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                p = model(Xva)[:, 0:1]
                va_loss = F.binary_cross_entropy(p, Yva).item()
                acc = ((p >= 0.5).float() == Yva).float().mean().item()
            print("epoch %2d train %.4f val_bce %.4f val_acc %.3f" % (ep + 1, tot / len(perm), va_loss, acc))

    model.eval()
    with torch.no_grad():
        out = model(Xva).cpu().numpy()
    fused = out[:, 0]
    exp = out[:, 1:]
    y = label[va_idx]
    acc = float(((fused >= 0.5).astype(np.float32) == y).mean())
    disagree = exp.std(axis=1)
    hi_conf = np.abs(fused - 0.5) > 0.25
    hi_acc = float(((fused[hi_conf] >= 0.5).astype(np.float32) == y[hi_conf]).mean()) if hi_conf.any() else 0.0
    # Uncertainty check: low-disagreement predictions should be MORE accurate
    lo_dis = disagree < np.median(disagree)
    lo_acc = float(((fused[lo_dis] >= 0.5).astype(np.float32) == y[lo_dis]).mean()) if lo_dis.any() else 0.0
    hi_dis = ~lo_dis
    hi_dis_acc = float(((fused[hi_dis] >= 0.5).astype(np.float32) == y[hi_dis]).mean()) if hi_dis.any() else 0.0
    with torch.no_grad():
        z = (Xva - model.mean) / model.std
        usage = model.gate(z).mean(dim=0).cpu().numpy()
    print("Val acc %.4f | high-conf acc %.4f | low-disagree acc %.4f vs high-disagree %.4f" % (
        acc, hi_acc, lo_acc, hi_dis_acc))
    print("Expert usage:", [round(float(u), 3) for u in usage], "| median disagreement %.4f" % float(np.median(disagree)))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["moe_out"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "moe_out": {0: "batch"}},
    )
    try:
        torch.onnx.export(model, dummy, ONNX_PATH, dynamo=False, **export_kwargs)
    except TypeError:
        torch.onnx.export(model, dummy, ONNX_PATH, **export_kwargs)

    onnx.checker.check_model(onnx.load(ONNX_PATH))
    sess = ort.InferenceSession(ONNX_PATH, providers=["CPUExecutionProvider"])
    sample = feats[va_idx[:8]].astype(np.float32)
    with torch.no_grad():
        torch_out = model(torch.tensor(sample, dtype=torch.float32, device=dev)).cpu().numpy()
    ort_out = sess.run(["moe_out"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)
    print("ORT output shape:", ort_out.shape, "(expect [8,5])")

    meta = {
        "slot": 8, "code": "N08",
        "model": "models/EA2027_N08.onnx",
        "onnx_path_in_terminal": "EA2027_N08.onnx",
        "framework": "PyTorch -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "mixture-of-experts + uncertainty-gated breakeven",
        "features": FEATURES,
        "n_experts": N_EXPERTS,
        "input_shape": [1, N_IN], "output_shape": [1, N_OUT],
        "output": "moe_out [fused_prob, e0, e1, e2, e3]; EA uses std(e0..e3) as uncertainty",
        "label_margin_atr": MARGIN_ATR,
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "mean": [float(v) for v in mean], "std": [float(v) for v in std],
        "horizon_bars": HORIZON, "warmup_bars": WARMUP,
        "train_bars": int(len(tr_idx)), "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc,
        "low_disagreement_accuracy": lo_acc, "high_disagreement_accuracy": hi_dis_acc,
        "expert_usage": [float(u) for u in usage],
        "median_disagreement": float(np.median(disagree)),
        "symbol": SYMBOL, "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 8 MoE + uncertainty demo; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | val_acc %.3f hi_conf %.3f lo_dis %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, hi_acc, lo_acc))


if __name__ == "__main__":
    main()
