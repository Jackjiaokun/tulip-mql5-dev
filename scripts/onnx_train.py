"""Train a small XAUUSD direction model and export it to native ONNX.

This script is the training side of the EA2027 ONNX development environment.
It produces an ONNX model that MetaTrader 5 can load natively via OnnxCreate()
/ OnnxRun() (no runtime Python, no weight header needed).

Pipeline:
  1. Pull real XAUUSD H1 history through MetaTrader5.
  2. Build 8 features that are reproduced bit-for-bit in MQL5 (see the
     matching implementation in src/Experts/EA2027/EA2027_N01_OnnxSignal.mq5).
  3. Train an 8-16-8-3 MLP (down / flat / up) with normalization folded INTO
     the exported graph, so MQL5 only needs to feed raw features.
  4. Export opset-12 float32 ONNX (batch fixed at 1), verify with onnxruntime
     that PyTorch and ONNX outputs agree.
  5. Write config/onnx.json (metadata consumed by the EA / docs).

Outputs:
  models/EA2027_N01.onnx        - the native ONNX model
  config/onnx.json              - feature spec, normalization, shape, metrics

Usage:
  python scripts/onnx_train.py
"""
import datetime
import json
import os

import numpy as np
import torch
import torch.nn as nn

try:
    import onnx
    import onnxruntime as ort
except ImportError as exc:  # pragma: no cover
    raise SystemExit("Install onnx + onnxruntime first: pip install onnx onnxruntime") from exc

try:
    import MetaTrader5 as mt5
except ImportError as exc:  # pragma: no cover
    raise SystemExit("Install MetaTrader5 first: pip install metatrader5") from exc

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "models")
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N01.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom1_atr", "mom5_atr", "mom20_atr", "rsi14",
    "ema20_dev", "ema20_slope", "atr_pct", "pos20",
]
N_IN, N_H1, N_H2, N_OUT = len(FEATURES), 16, 8, 3
HORIZON = 5           # forward bars for labels
THRESH = 0.5          # ATR units separating up/down from flat
WARMUP = 320          # bars discarded so EMA/ATR/RSI recursion has converged
EPOCHS = 40
BATCH = 256
LR = 2e-3
SEED = 20271228


# ---------------------------------------------------------------------------
# Feature engineering. MUST stay identical to the MQL5 EA implementation.
# All recursion seeds use the first element of the supplied array; WARMUP
# bars are dropped afterwards so the seed choice is irrelevant downstream.
# ---------------------------------------------------------------------------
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
    denom = gain + loss
    rs = np.divide(gain, loss, out=np.ones_like(gain), where=loss > 1e-12)
    r = 100.0 - 100.0 / (1.0 + rs)
    r[denom < 1e-12] = 50.0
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


def build_features(close, high, low):
    n = len(close)
    atr = wilder(true_range(high, low, close), 14)
    atr_safe = np.where(atr > 1e-9, atr, 1e-9)
    e20 = ema(close, 20)
    r14 = rsi(close, 14)
    hh = rolling_hh(high, 20)
    ll = rolling_ll(low, 20)

    def lag(arr, k):
        out = np.empty_like(arr)
        out[:k] = arr[0]
        out[k:] = arr[:-k]
        return out

    f = np.zeros((n, N_IN), dtype=np.float32)
    f[:, 0] = (close - lag(close, 1)) / atr_safe
    f[:, 1] = (close - lag(close, 5)) / atr_safe
    f[:, 2] = (close - lag(close, 20)) / atr_safe
    f[:, 3] = (r14 - 50.0) / 50.0
    f[:, 4] = (close - e20) / atr_safe
    f[:, 5] = (e20 - lag(e20, 5)) / atr_safe
    f[:, 6] = atr / close * 1000.0
    f[:, 7] = 2.0 * (close - ll) / np.maximum(hh - ll, 1e-9) - 1.0
    return f, atr


def build_labels(close, atr):
    n = len(close)
    fwd = np.full(n, np.nan, dtype=np.float64)
    fwd[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / np.where(atr[:n - HORIZON] > 1e-9, atr[:n - HORIZON], 1e-9)
    y = np.full(n, 1, dtype=np.int64)  # 1 = flat
    y[fwd > THRESH] = 2               # up
    y[fwd < -THRESH] = 0              # down
    y[np.isnan(fwd)] = -1             # invalid tail
    return y


class Net(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.net = nn.Sequential(
            nn.Linear(N_IN, N_H1), nn.ReLU(),
            nn.Linear(N_H1, N_H2), nn.ReLU(),
            nn.Linear(N_H2, N_OUT),
        )

    def forward(self, x):
        return self.net((x - self.mean) / self.std)


def main():
    os.makedirs(MODEL_DIR, exist_ok=True)
    torch.manual_seed(SEED)
    np.random.seed(SEED)

    print("GPU:", torch.cuda.get_device_name(0) if torch.cuda.is_available() else "CPU")
    dev = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    if not mt5.initialize(path=TERMINAL):
        raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
    rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
    mt5.shutdown()
    if rates is None or len(rates) < 10000:
        raise RuntimeError("Not enough XAUUSD H1 history (need >=10000 bars)")

    close = np.array([r["close"] for r in rates], dtype=np.float64)
    high = np.array([r["high"] for r in rates], dtype=np.float64)
    low = np.array([r["low"] for r in rates], dtype=np.float64)
    print("Bars:", len(close), "| date range:", rates[0]["time"], "->", rates[-1]["time"])

    feats, atr = build_features(close, high, low)
    y = build_labels(close, atr)

    # Time-ordered split: train on the first 80%, validate on the last 20%.
    split = int(len(feats) * 0.8)
    tr_idx = np.arange(WARMUP, split - HORIZON)
    va_idx = np.arange(split, len(feats) - HORIZON)
    tr_idx = tr_idx[y[tr_idx] >= 0]
    va_idx = va_idx[y[va_idx] >= 0]

    mean = feats[tr_idx].mean(axis=0)
    std = feats[tr_idx].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xtr = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Ytr = torch.tensor(y[tr_idx], dtype=torch.long, device=dev)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(y[va_idx], dtype=torch.long, device=dev)

    model = Net(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR)
    loss_fn = nn.CrossEntropyLoss()
    for ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(len(Xtr), device=dev)
        tot = 0.0
        for s in range(0, len(perm), BATCH):
            idx = perm[s:s + BATCH]
            opt.zero_grad()
            loss = loss_fn(model(Xtr[idx]), Ytr[idx])
            loss.backward()
            opt.step()
            tot += loss.item() * len(idx)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                va_loss = loss_fn(model(Xva), Yva).item()
                acc = (model(Xva).argmax(1) == Yva).float().mean().item()
            print("epoch %2d train_loss %.4f val_loss %.4f val_acc %.3f" % (ep + 1, tot / len(perm), va_loss, acc))

    model.eval()
    with torch.no_grad():
        pred = model(Xva).argmax(1).cpu().numpy()
    acc = float((pred == y[va_idx]).mean())
    counts = [int((y[va_idx] == c).sum()) for c in range(3)]

    # Export with normalization folded in. Fixed batch=1 matches OnnxSetInputShape.
    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["logits"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "logits": {0: "batch"}},
    )
    try:
        torch.onnx.export(model, dummy, ONNX_PATH, dynamo=False, **export_kwargs)
    except TypeError:
        torch.onnx.export(model, dummy, ONNX_PATH, **export_kwargs)

    # Verify: onnxruntime must reproduce PyTorch logits.
    onnx_model = onnx.load(ONNX_PATH)
    onnx.checker.check_model(onnx_model)
    sess = ort.InferenceSession(ONNX_PATH, providers=["CPUExecutionProvider"])
    sample = feats[va_idx[:8]].astype(np.float32)
    with torch.no_grad():
        torch_out = model(torch.tensor(sample, dtype=torch.float32, device=dev)).cpu().numpy()
    ort_out = sess.run(["logits"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch output mismatch: max_diff=%g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)

    meta = {
        "model": "models/EA2027_N01.onnx",
        "onnx_path_in_terminal": "EA2027_N01.onnx",
        "framework": "PyTorch -> ONNX opset12 float32, native MT5 OnnxRun",
        "features": FEATURES,
        "input_shape": [1, N_IN],
        "output_shape": [1, N_OUT],
        "output_labels": ["down", "flat", "up"],
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "mean": [float(v) for v in mean],
        "std": [float(v) for v in std],
        "horizon_bars": HORIZON,
        "label_threshold_atr": THRESH,
        "warmup_bars": WARMUP,
        "train_bars": int(len(tr_idx)),
        "val_bars": int(len(va_idx)),
        "val_accuracy": acc,
        "val_class_counts_down_flat_up": counts,
        "symbol": SYMBOL,
        "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX environment smoke/demo model; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)

    print("Wrote %s (%d bytes)" % (ONNX_PATH, os.path.getsize(ONNX_PATH)))
    print("Wrote %s" % META_PATH)
    print("Val accuracy %.3f | class counts %s | ONNX size %d bytes" % (acc, counts, os.path.getsize(ONNX_PATH)))


if __name__ == "__main__":
    main()
