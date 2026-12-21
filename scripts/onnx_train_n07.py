"""Train ONNX slot 7 (EA2027-N07): high-confidence direction classifier.

Goal: HIGH WIN RATE + STABILITY (not max return). Unlike slots 1-6 which
optimize generic accuracy/return, slot 7 is trained to be SELECTIVE: it learns
P(up) but the label margins are widened so ambiguous bars are avoided, and the
EA combines it with a staged breakeven engine (G18 style, 91% win-rate core).

  * 12 features (same proven set as N02)
  * label = up only if forward-6-bar return > +0.6 ATR, down only if < -0.6 ATR,
            otherwise the bar is DROPPED from training (learn only clear moves)
  * binary sigmoid output [1,1] = P(up)
  * opset12, batch dynamic, normalization folded into graph

The EA trades only when P is extreme (>InpBuyProb / <InpSellProb) AND H4 trend
agrees, then locks profit early via breakeven. This is tuned for win rate.

Outputs:
  models/EA2027_N07.onnx
  config/onnx_n07.json

Usage:
  python scripts/onnx_train_n07.py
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
    raise SystemExit("Install onnx + onnxruntime first") from exc

try:
    import MetaTrader5 as mt5
except ImportError as exc:  # pragma: no cover
    raise SystemExit("Install MetaTrader5 first") from exc

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "models")
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N07.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n07.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom1_atr", "mom5_atr", "mom20_atr", "rsi14",
    "ema20_dev", "ema50_dev", "ema20_50_spread", "ema20_slope",
    "atr_pct", "pos20", "atr_expand", "pos50",
]
N_IN, N_H1, N_H2, N_OUT = len(FEATURES), 16, 8, 1
HORIZON = 6
MARGIN_ATR = 0.6        # clear-move threshold: learn only decisive bars
WARMUP = 360
EPOCHS = 35
BATCH = 256
LR = 2e-3
SEED = 20270103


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


def lag(arr, k):
    out = np.empty_like(arr)
    out[:k] = arr[0]
    out[k:] = arr[:-k]
    return out


def build_features(close, high, low):
    n = len(close)
    atr14 = wilder(true_range(high, low, close), 14)
    atr50 = wilder(true_range(high, low, close), 50)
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


class Net(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.net = nn.Sequential(
            nn.Linear(N_IN, N_H1), nn.ReLU(),
            nn.Linear(N_H1, N_H2), nn.ReLU(),
            nn.Linear(N_H2, 1), nn.Sigmoid(),
        )

    def forward(self, x):
        return self.net((x - self.mean) / self.std)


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
    fwd[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / np.where(atr[:n - HORIZON] > 1e-9, atr[:n - HORIZON], 1e-9)

    # Only keep decisive bars: up if fwd>+MARGIN, down if fwd<-MARGIN, drop middle.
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

    model = Net(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)
    loss_fn = nn.BCELoss()
    for ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(len(Xtr), device=dev)
        tot = 0.0
        for s in range(0, len(perm), BATCH):
            ii = perm[s:s + BATCH]
            opt.zero_grad()
            loss = loss_fn(model(Xtr[ii]), Ytr[ii])
            loss.backward()
            opt.step()
            tot += loss.item() * len(ii)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                va_loss = loss_fn(model(Xva), Yva).item()
                acc = ((model(Xva) >= 0.5).float() == Yva).float().mean().item()
            print("epoch %2d train_bce %.4f val_bce %.4f val_acc %.3f" % (
                ep + 1, tot / len(perm), va_loss, acc))

    model.eval()
    with torch.no_grad():
        prob = model(Xva).cpu().numpy().ravel()
    acc = float(((prob >= 0.5).astype(np.float32) == label[va_idx]).mean())
    # On decisive bars, high-confidence predictions should be even more accurate.
    hi_conf = np.abs(prob - 0.5) > 0.25
    hi_acc = float(((prob[hi_conf] >= 0.5).astype(np.float32) == label[va_idx][hi_conf]).mean()) if hi_conf.any() else 0.0
    print("Val acc %.4f | high-conf acc %.4f (n=%d)" % (acc, hi_acc, hi_conf.sum()))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["prob"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "prob": {0: "batch"}},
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
    ort_out = sess.run(["prob"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)

    meta = {
        "slot": 7, "code": "N07",
        "model": "models/EA2027_N07.onnx",
        "onnx_path_in_terminal": "EA2027_N07.onnx",
        "framework": "PyTorch -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "high-confidence direction classifier + staged breakeven EA",
        "features": FEATURES,
        "input_shape": [1, N_IN], "output_shape": [1, 1],
        "output": "sigmoid P(up) trained on decisive bars only",
        "label_margin_atr": MARGIN_ATR,
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "mean": [float(v) for v in mean], "std": [float(v) for v in std],
        "horizon_bars": HORIZON, "warmup_bars": WARMUP,
        "train_bars": int(len(tr_idx)), "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc,
        "symbol": SYMBOL, "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 7 high-win-rate demo; breakeven + H4 gate in EA; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | val_acc %.3f hi_conf %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, hi_acc))


if __name__ == "__main__":
    main()
