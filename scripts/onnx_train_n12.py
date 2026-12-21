"""Train ONNX slot 12 (EA2027-N12): Selective State-Space Model (S4D-style).

NEW TECH vs slots 1-11:
  * SSM / state-space model = the 4th sequence paradigm after RNN/CNN/
    Transformer (Mamba family). Continuous dynamics h'(t)=A h(t)+B x(t),
    discretized to a diagonal recurrence h_t = a * h_{t-1} + B x_t.
  * DIAGONAL SSM (S4D-style): one learnable decay per state, initialized
    across multiple time scales (0.80..0.995) so the state holds both short
    and long memory. Expressed only with element-wise Mul/Add -> 100% safe
    for MQL5 native ONNX Runtime (no custom scan operator needed).
  * SELECTIVE GATE (Mamba essence): input-dependent gate g_t = sigmoid(G x_t)
    modulates the write, so the model chooses what to remember per bar.
  * LONGER SEQUENCE: 64 bars x 4 channels (2x N03/N11's 32) -> "raise
    sequence" horizon. Flattened to 256 floats in MQL5, input shape {1,64,4}.
  * Dual heads (like N10/N11): direction sigmoid + volatility softplus,
    output [p_up, vol_hat] (2 values) for volatility-targeted sizing.

Combined loss = BCE(dir) + VOL_WEIGHT * MSE(log-vol). opset12, batch dynamic.

Outputs:
  models/EA2027_N12.onnx
  config/onnx_n12.json

Usage:
  python scripts/onnx_train_n12.py
"""
import datetime
import json
import math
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N12.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n12.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

SEQ_LEN, N_CHANNELS = 64, 4     # doubled vs N11 (32) -> "raise sequence"
D_STATE = 16                    # diagonal SSM state dimension
HORIZON = 6
MARGIN_ATR = 0.6
WARMUP = SEQ_LEN + 40
EPOCHS = 45
BATCH = 256
LR = 2e-3
VOL_WEIGHT = 0.5
DROPOUT = 0.05
SEED = 20270112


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


def build_seq(o, h, l, c):
    n = len(c)
    tr = true_range(h, l, c)
    atr14 = wilder(tr, 14)
    r14 = rsi(c, 14)
    a = np.where(atr14 > 1e-9, atr14, 1e-9)
    body = (c - o) / a
    rng = (h - l) / a
    rsid = (r14 - 50.0) / 50.0
    hh = np.empty(n)
    ll = np.empty(n)
    for i in range(n):
        hh[i] = h[max(0, i - 19):i + 1].max()
        ll[i] = l[max(0, i - 19):i + 1].min()
    span = np.maximum(hh - ll, 1e-9)
    pos = 2.0 * (c - ll) / span - 1.0
    body = np.clip(body, -8, 8)
    rng = np.clip(rng, 0, 8)
    X = np.zeros((n, SEQ_LEN, N_CHANNELS), dtype=np.float32)
    pad = SEQ_LEN - 1
    for i in range(n):
        s = i - pad
        for k in range(SEQ_LEN):
            j = max(0, s + k)
            X[i, k, 0] = body[j]
            X[i, k, 1] = rng[j]
            X[i, k, 2] = rsid[j]
            X[i, k, 3] = pos[j]
    return X, atr14


class SelectiveSSM(nn.Module):
    """Diagonal state-space with input-dependent (selective) write gate.

    Discrete recurrence per state k:
        h_k[t] = a_k * h_k[t-1] + g_k[t] * u_k[t]
        a_k = sigmoid(a_raw[k]) in (0,1) -> stable multi-scale memory
        g_k[t] = sigmoid(G x_t) -> Mamba-style selectivity
    Unrolled over SEQ_LEN with plain Mul/Add/Sigmoid -> ONNX-safe.
    """

    def __init__(self):
        super().__init__()
        self.B_proj = nn.Linear(N_CHANNELS, D_STATE)
        self.G_proj = nn.Linear(N_CHANNELS, D_STATE)
        # multi-scale decay initialization: fast (0.80) .. slow (0.995)
        init = torch.linspace(0.80, 0.995, D_STATE)
        self.a_raw = nn.Parameter(torch.logit(init))
        self.norm = nn.LayerNorm(D_STATE)

    def states(self, x):
        # x: [B, L, C]
        u = self.B_proj(x)                       # [B,L,D]
        g = torch.sigmoid(self.G_proj(x))        # [B,L,D] selectivity
        a = torch.sigmoid(self.a_raw)            # [D]
        h = torch.zeros(x.size(0), D_STATE, device=x.device, dtype=x.dtype)
        steps = []
        for t in range(x.size(1)):
            h = a * h + g[:, t, :] * u[:, t, :]  # diagonal recurrence
            steps.append(h)
        H = torch.stack(steps, dim=1)            # [B,L,D]
        return self.norm(H)


class SSMNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.ssm = SelectiveSSM()
        self.drop = nn.Dropout(DROPOUT)
        self.dir_head = nn.Sequential(nn.Linear(D_STATE, 1), nn.Sigmoid())
        self.vol_head = nn.Sequential(nn.Linear(D_STATE, 1), nn.Softplus())

    def forward(self, x):
        H = self.ssm.states(x)           # [B,L,D]
        h = H.mean(dim=1)                # [B,D] global average pool over time
        h = self.drop(h)
        p = self.dir_head(h)             # [B,1]
        v = self.vol_head(h) + 1e-4      # [B,1]
        return torch.cat([p, v], dim=1)  # [B,2]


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

    o = np.array([r["open"] for r in rates], dtype=np.float64)
    h = np.array([r["high"] for r in rates], dtype=np.float64)
    l = np.array([r["low"] for r in rates], dtype=np.float64)
    c = np.array([r["close"] for r in rates], dtype=np.float64)
    print("Bars:", len(c))

    X, atr = build_seq(o, h, l, c)
    n = len(c)
    a = np.where(atr > 1e-9, atr, 1e-9)
    fwd = np.full(n, np.nan, dtype=np.float64)
    fwd[:n - HORIZON] = (c[HORIZON:] - c[:n - HORIZON]) / a[:n - HORIZON]
    fwd = np.clip(fwd, -5, 5)

    label = np.full(n, -1, dtype=np.int64)
    label[fwd > MARGIN_ATR] = 1
    label[fwd < -MARGIN_ATR] = 0
    vol_target = np.abs(fwd)

    split = int(n * 0.8)
    tr_all = np.arange(WARMUP, split - HORIZON)
    va_all = np.arange(split, n - HORIZON)
    tr_idx = tr_all[label[tr_all] >= 0]
    va_idx = va_all[label[va_all] >= 0]
    tr_vol = tr_all[np.isfinite(vol_target[tr_all])]
    print("Dir train:", len(tr_idx), "val:", len(va_idx), "| vol bars:", len(tr_vol))

    Xtr = torch.tensor(X[tr_idx], dtype=torch.float32, device=dev)
    Ytr = torch.tensor(label[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xv = torch.tensor(X[tr_vol], dtype=torch.float32, device=dev)
    Yv = torch.tensor(vol_target[tr_vol].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(X[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(label[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = SSMNet().to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)

    def run_epoch():
        model.train()
        pd = torch.randperm(len(Xtr), device=dev)
        pv = torch.randperm(len(Xv), device=dev)
        td = tv = 0.0
        nb = max(len(pd), len(pv))
        for s in range(0, nb, BATCH):
            opt.zero_grad()
            loss = None
            ii = pd[s:s + BATCH]
            if len(ii):
                out = model(Xtr[ii])
                ld = F.binary_cross_entropy(out[:, 0:1], Ytr[ii])
                loss = ld
                td += ld.item() * len(ii)
            jj = pv[s:s + BATCH]
            if len(jj):
                outv = model(Xv[jj])
                lv = F.mse_loss(torch.log(outv[:, 1:2]), torch.log(Yv[jj] + 1e-4))
                loss = lv * VOL_WEIGHT if loss is None else loss + lv * VOL_WEIGHT
                tv += lv.item() * len(jj)
            if loss is not None:
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
        return td / max(len(pd), 1), tv / max(len(pv), 1)

    for ep in range(EPOCHS):
        ld, lv = run_epoch()
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                p = model(Xva)[:, 0:1]
                acc = ((p >= 0.5).float() == Yva).float().mean().item()
            print("epoch %2d bce %.4f vol_mse %.4f val_acc %.3f" % (ep + 1, ld, lv, acc))

    model.eval()
    with torch.no_grad():
        out = model(Xva).cpu().numpy()
        vhat_all = model(torch.tensor(X[va_all], dtype=torch.float32, device=dev))[:, 1:2].cpu().numpy().ravel()
        decays = torch.sigmoid(model.ssm.a_raw).detach().cpu().numpy()
    p = out[:, 0]
    y = label[va_idx]
    acc = float(((p >= 0.5).astype(np.float32) == y).mean())
    hi = np.abs(p - 0.5) > 0.25
    hi_acc = float(((p[hi] >= 0.5).astype(np.float32) == y[hi]).mean()) if hi.any() else 0.0
    vol_corr = float(np.corrcoef(vhat_all, vol_target[va_all])[0, 1])
    print("Val acc %.4f hi-conf %.4f vol_corr %.4f vol_hat [%.3f,%.3f]" % (
        acc, hi_acc, vol_corr, float(vhat_all.min()), float(vhat_all.max())))
    print("SSM decays: [%.3f .. %.3f] (multi-scale memory)" % (decays.min(), decays.max()))

    dummy = torch.zeros(1, SEQ_LEN, N_CHANNELS, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["seq"], output_names=["ssm_out"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"seq": {0: "batch"}, "ssm_out": {0: "batch"}},
    )
    try:
        torch.onnx.export(model, dummy, ONNX_PATH, dynamo=False, **export_kwargs)
    except TypeError:
        torch.onnx.export(model, dummy, ONNX_PATH, **export_kwargs)

    onnx.checker.check_model(onnx.load(ONNX_PATH))
    sess = ort.InferenceSession(ONNX_PATH, providers=["CPUExecutionProvider"])
    sample = X[va_idx[:8]]
    with torch.no_grad():
        torch_out = model(torch.tensor(sample, dtype=torch.float32, device=dev)).cpu().numpy()
    ort_out = sess.run(["ssm_out"], {"seq": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max diff %.2e | shape %s" % (max_diff, str(ort_out.shape)))

    meta = {
        "slot": 12, "code": "N12",
        "model": "models/EA2027_N12.onnx",
        "onnx_path_in_terminal": "EA2027_N12.onnx",
        "framework": "PyTorch selective diagonal SSM -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "state-space model + staged trailing",
        "architecture": "selective diagonal SSM (S4D-style), 16 states, multi-scale decay 0.80..0.995, input-dependent write gate, 64-bar unrolled recurrence",
        "input_shape": [1, SEQ_LEN, N_CHANNELS], "output_shape": [1, 2],
        "output": "ssm_out [p_up, vol_hat]",
        "seq_len": SEQ_LEN, "state_dim": D_STATE,
        "channels": ["body_atr", "range_atr", "rsi_dev", "pos20"],
        "label_margin_atr": MARGIN_ATR,
        "train_dir_bars": int(len(tr_idx)), "train_vol_bars": int(len(tr_vol)), "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc, "vol_correlation": vol_corr,
        "vol_hat_median": float(np.median(vhat_all)),
        "ssm_decay_min": float(decays.min()), "ssm_decay_max": float(decays.max()),
        "symbol": SYMBOL, "timeframe": "H1", "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 12 SSM demo; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | acc %.3f vol_corr %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, vol_corr))


if __name__ == "__main__":
    main()
