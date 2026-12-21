"""Train ONNX slot 13 (EA2027-N13): Fourier KAN network.

NEW TECH vs slots 1-12:
  * ALL previous slots use FIXED activations (ReLU/Sigmoid/Tanh/Softplus)
    with learnable WEIGHTS. KAN (Kolmogorov-Arnold Network, 2024) flips
    this: the ACTIVATION FUNCTION itself is learnable. Each edge carries a
    Fourier series  phi(x) = sum_k [a_k*cos(k*x) + b_k*sin(k*x)] + c.
  * Implemented ONNX-safe: expand cos/sin basis over frequencies k=1..K,
    flatten to [B, 2*in*K], then a plain MatMul mixes edges -> outputs.
    Graph = Cos/Sin/Concat/Reshape/MatMul/Add only -> MQL5 build 6410 safe
    (no Gather/Einsum/custom op). A linear base shortcut stabilizes training.
  * Dual heads (like N10-N12): direction sigmoid + volatility softplus,
    output [p_up, vol_hat] (2 values) for volatility-targeted sizing.
  * 12 hand features (same as N10), mean/std normalization folded into graph.

Combined loss = BCE(dir) + VOL_WEIGHT * MSE(log-vol). opset12, batch dynamic.

Outputs:
  models/EA2027_N13.onnx
  config/onnx_n13.json

Usage:
  python scripts/onnx_train_n13.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N13.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n13.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom1_atr", "mom5_atr", "mom20_atr", "rsi14",
    "ema20_dev", "ema50_dev", "ema20_50_spread", "ema20_slope",
    "atr_pct", "pos20", "atr_expand", "pos50",
]
N_IN = len(FEATURES)
N_H1, N_H2 = 16, 16
GRID = 4                    # Fourier harmonics k = 1..4
HORIZON = 6
MARGIN_ATR = 0.6
WARMUP = 360
EPOCHS = 50
BATCH = 256
LR = 2e-3
VOL_WEIGHT = 0.5
SEED = 20270113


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
    return np.array([high[max(0, i - period + 1):i + 1].max() for i in range(len(high))])


def rolling_ll(low, period):
    return np.array([low[max(0, i - period + 1):i + 1].min() for i in range(len(low))])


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


class FourierKANLinear(nn.Module):
    """Learnable activation per edge via Fourier series, ONNX-safe.

    y_o = sum_i sum_k [ a[i,k,o]*cos(k*x_i) + b[i,k,o]*sin(k*x_i) ] + bias_o
        + base_linear(x)_o
    Implemented by expanding the [B,in,grid] cos/sin basis and one MatMul.
    """

    def __init__(self, in_dim, out_dim, grid=GRID):
        super().__init__()
        self.in_dim = in_dim
        self.grid = grid
        self.register_buffer("freq", torch.arange(1, grid + 1, dtype=torch.float32))
        self.fourier_w = nn.Parameter(torch.randn(2 * in_dim * grid, out_dim) * (0.5 / (in_dim * grid)))
        self.bias = nn.Parameter(torch.zeros(out_dim))
        self.base = nn.Linear(in_dim, out_dim, bias=False)  # stable linear shortcut

    def forward(self, x):
        # x: [B, in_dim]
        phase = x.unsqueeze(2) * self.freq.view(1, 1, -1)   # [B, in, grid]
        basis = torch.cat([torch.cos(phase), torch.sin(phase)], dim=2)  # [B,in,2*grid]
        basis = basis.reshape(x.size(0), -1)                 # [B, in*2*grid]
        return torch.matmul(basis, self.fourier_w) + self.bias + self.base(x)


class KANNet(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.kan1 = FourierKANLinear(N_IN, N_H1)
        self.kan2 = FourierKANLinear(N_H1, N_H2)
        self.dir_head = nn.Sequential(nn.Linear(N_H2, 1), nn.Sigmoid())
        self.vol_head = nn.Sequential(nn.Linear(N_H2, 1), nn.Softplus())

    def forward(self, x):
        z = (x - self.mean) / self.std
        h = self.kan2(self.kan1(z))            # learnable activations, no ReLU
        p = self.dir_head(h)                   # [B,1] P(up)
        v = self.vol_head(h) + 1e-4            # [B,1] predicted vol (>0)
        return torch.cat([p, v], dim=1)        # [B,2]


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
    a = np.where(atr > 1e-9, atr, 1e-9)
    fwd_ret = np.full(n, np.nan, dtype=np.float64)
    fwd_ret[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / a[:n - HORIZON]

    label = np.full(n, -1, dtype=np.int64)
    label[fwd_ret > MARGIN_ATR] = 1
    label[fwd_ret < -MARGIN_ATR] = 0
    vol_target = np.abs(fwd_ret)

    split = int(n * 0.8)
    tr_all = np.arange(WARMUP, split - HORIZON)
    va_all = np.arange(split, n - HORIZON)
    tr_idx = tr_all[label[tr_all] >= 0]
    va_idx = va_all[label[va_all] >= 0]
    tr_vol = tr_all[np.isfinite(vol_target[tr_all])]
    print("Dir train:", len(tr_idx), "val:", len(va_idx), "| vol bars:", len(tr_vol))

    mean = feats[tr_all].mean(axis=0)
    std = feats[tr_all].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xd = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Yd = torch.tensor(label[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xv = torch.tensor(feats[tr_vol], dtype=torch.float32, device=dev)
    Yv = torch.tensor(vol_target[tr_vol].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(label[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = KANNet(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)

    def run_epoch():
        model.train()
        pd = torch.randperm(len(Xd), device=dev)
        pv = torch.randperm(len(Xv), device=dev)
        td = tv = 0.0
        nb = max(len(pd), len(pv))
        for s in range(0, nb, BATCH):
            opt.zero_grad()
            loss = None
            ii = pd[s:s + BATCH]
            if len(ii):
                out = model(Xd[ii])
                ld = F.binary_cross_entropy(out[:, 0:1], Yd[ii])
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
        vhat_all = model(torch.tensor(feats[va_all], dtype=torch.float32, device=dev))[:, 1:2].cpu().numpy().ravel()
    p = out[:, 0]
    y = label[va_idx]
    acc = float(((p >= 0.5).astype(np.float32) == y).mean())
    hi = np.abs(p - 0.5) > 0.25
    hi_acc = float(((p[hi] >= 0.5).astype(np.float32) == y[hi]).mean()) if hi.any() else 0.0
    vol_corr = float(np.corrcoef(vhat_all, vol_target[va_all])[0, 1])
    print("Val acc %.4f hi-conf %.4f vol_corr %.4f vol_hat [%.3f,%.3f]" % (
        acc, hi_acc, vol_corr, float(vhat_all.min()), float(vhat_all.max())))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["kan_out"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "kan_out": {0: "batch"}},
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
    ort_out = sess.run(["kan_out"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max diff %.2e | shape %s" % (max_diff, str(ort_out.shape)))

    meta = {
        "slot": 13, "code": "N13",
        "model": "models/EA2027_N13.onnx",
        "onnx_path_in_terminal": "EA2027_N13.onnx",
        "framework": "PyTorch Fourier KAN -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "Fourier KAN (learnable activation) + staged trailing",
        "architecture": "2 FourierKAN layers (12-16-16, grid=4 harmonics, learnable cos/sin coefficients per edge + linear base shortcut) + dual heads",
        "input_shape": [1, N_IN], "output_shape": [1, 2],
        "output": "kan_out [p_up, vol_hat]",
        "features": FEATURES, "grid_harmonics": GRID,
        "label_margin_atr": MARGIN_ATR,
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "train_dir_bars": int(len(tr_idx)), "train_vol_bars": int(len(tr_vol)), "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc, "vol_correlation": vol_corr,
        "vol_hat_median": float(np.median(vhat_all)),
        "symbol": SYMBOL, "timeframe": "H1", "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 13 Fourier KAN demo; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | acc %.3f vol_corr %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, vol_corr))


if __name__ == "__main__":
    main()
