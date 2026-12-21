"""Train ONNX slot 9 (EA2027-N09): quantile regression, distribution-guided risk.

NEW PARADIGM vs slots 1-8 (all point predictions: class prob / scalar score):
  * The network predicts the FULL DISTRIBUTION of the forward return, as 5
    quantiles [q10, q25, q50, q75, q90] normalized by ATR.
  * Training uses Pinball Loss (proper scoring rule for quantiles).
  * Monotonicity q10<=q25<=q50<=q75<=q90 is guaranteed by construction
    (cumulative softplus), not by post-hoc sorting -> MQL5-safe ops only.
  * The EA reads the distribution:
      - direction from q50 (median forward return)
      - uncertainty from IQR / width (q90-q10): wide distribution = skip
      - ADAPTIVE SL/TP from the quantiles themselves: downside (q50-q10) and
        upside (q90-q50) set the stop/target in ATR units per trade, instead
        of fixed ATR multiples. This targets risk/reward -> performance.

  * 12 features (same proven set as N02/N07/N08).
  * opset12, batch dynamic, normalization folded into graph.

Outputs:
  models/EA2027_N09.onnx
  config/onnx_n09.json

Usage:
  python scripts/onnx_train_n09.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N09.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n09.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom1_atr", "mom5_atr", "mom20_atr", "rsi14",
    "ema20_dev", "ema50_dev", "ema20_50_spread", "ema20_slope",
    "atr_pct", "pos20", "atr_expand", "pos50",
]
N_IN, N_H1, N_H2 = len(FEATURES), 32, 16
TAUS = [0.10, 0.25, 0.50, 0.75, 0.90]
N_Q = len(TAUS)
HORIZON = 6
Y_CLIP = 5.0          # clip forward return to +/-5 ATR
WARMUP = 360
EPOCHS = 45
BATCH = 256
LR = 2e-3
SEED = 20270109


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


class QuantileNet(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.net = nn.Sequential(
            nn.Linear(N_IN, N_H1), nn.ReLU(),
            nn.Linear(N_H1, N_H2), nn.ReLU(),
            nn.Linear(N_H2, N_Q),
        )

    def forward(self, x):
        z = (x - self.mean) / self.std
        raw = self.net(z)                       # [B,5]
        q0 = raw[:, 0:1]                        # lowest quantile (free)
        increments = F.softplus(raw[:, 1:])     # positive gaps -> monotonic
        qs = torch.cat([q0, q0 + torch.cumsum(increments, dim=1)], dim=1)  # [B,5]
        return qs


def pinball(qs, y):
    # qs: [B,5], y: [B,1]
    taus = torch.tensor(TAUS, dtype=y.dtype, device=y.device).view(1, N_Q)
    diff = y - qs                                # [B,5]
    loss = torch.max(taus * diff, (taus - 1.0) * diff)
    return loss.mean()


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
    y = np.full(n, np.nan, dtype=np.float64)
    a = np.where(atr > 1e-9, atr, 1e-9)
    y[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / a[:n - HORIZON]
    y = np.clip(y, -Y_CLIP, Y_CLIP)

    split = int(n * 0.8)
    tr_idx = np.arange(WARMUP, split - HORIZON)
    va_idx = np.arange(split, n - HORIZON)
    tr_idx = tr_idx[np.isfinite(y[tr_idx])]
    va_idx = va_idx[np.isfinite(y[va_idx])]
    print("Train bars:", len(tr_idx), "| val:", len(va_idx))

    mean = feats[tr_idx].mean(axis=0)
    std = feats[tr_idx].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xtr = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Ytr = torch.tensor(y[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(y[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = QuantileNet(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)
    for ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(len(Xtr), device=dev)
        tot = 0.0
        for s in range(0, len(perm), BATCH):
            ii = perm[s:s + BATCH]
            opt.zero_grad()
            loss = pinball(model(Xtr[ii]), Ytr[ii])
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            tot += loss.item() * len(ii)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                va_loss = pinball(model(Xva), Yva).item()
            print("epoch %2d train_pinball %.4f val_pinball %.4f" % (ep + 1, tot / len(perm), va_loss))

    model.eval()
    with torch.no_grad():
        q = model(Xva).cpu().numpy()
    yv = y[va_idx]
    # calibration: fraction of targets below each predicted quantile
    coverage = [(yv <= q[:, i]).mean() for i in range(N_Q)]
    median_acc = float((np.sign(q[:, 2]) == np.sign(yv)).mean())
    mono_ok = bool((np.diff(q, axis=1) >= -1e-6).all())
    width = q[:, 4] - q[:, 0]
    print("Coverage:", [round(float(c), 3) for c in coverage], "(targets:", TAUS, ")")
    print("Median sign accuracy %.4f | monotonic %s | median width %.4f" % (
        median_acc, mono_ok, float(np.median(width))))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["quantiles"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "quantiles": {0: "batch"}},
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
    ort_out = sess.run(["quantiles"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)
    print("ORT output shape:", ort_out.shape, "(expect [8,5])")

    meta = {
        "slot": 9, "code": "N09",
        "model": "models/EA2027_N09.onnx",
        "onnx_path_in_terminal": "EA2027_N09.onnx",
        "framework": "PyTorch -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "quantile regression + distribution-guided adaptive risk",
        "features": FEATURES,
        "taus": TAUS,
        "input_shape": [1, N_IN], "output_shape": [1, N_Q],
        "output": "quantiles [q10,q25,q50,q75,q90] of forward return / ATR",
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "mean": [float(v) for v in mean], "std": [float(v) for v in std],
        "horizon_bars": HORIZON, "warmup_bars": WARMUP, "y_clip_atr": Y_CLIP,
        "train_bars": int(len(tr_idx)), "val_bars": int(len(va_idx)),
        "val_coverage": [float(c) for c in coverage],
        "median_sign_accuracy": median_acc, "monotonic": mono_ok,
        "median_width_atr": float(np.median(width)),
        "symbol": SYMBOL, "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 9 quantile/distribution demo; adaptive SL/TP + breakeven in EA; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | median_acc %.3f width %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), median_acc, float(np.median(width))))


if __name__ == "__main__":
    main()
