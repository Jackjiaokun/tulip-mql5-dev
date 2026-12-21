"""Train ONNX slot 6 (EA2027-N06): a WIDE-FEATURE gated regressor.

New focus vs slots 1-5: drastically increase FEATURE COUNT. Slots 1-2 used
8/12 hand features; slots 3-5 used a 4-channel sequence. Slot 6 uses 32
hand-crafted features spanning multiple time horizons, plus a learnable
per-feature gate (feature selection) and a wide MLP head.

32 features (all reproducible point-wise in MQL5 with a 420-bar lookback):
  0-5   momentum_3/5/10/20/40/60  - ATR-normalized close momentum
  6-10  ema_dev_10/20/50/100/200  - (close-EMA_n)/ATR
  11-14 ema_slope_10_5/20_5/50_10/200_10 - EMA slope / ATR
  15-16 rsi7_dev, rsi14_dev        - (RSI-50)/50
  17-19 macd_line/signal/hist      - MACD(12,26,9) / ATR
  20-22 bb_pos/bb_width/bb_dev     - Bollinger(20,2) position/width/dev
  23-25 atr14/close, atr50/close, atr14/atr50
  26-28 pos20/pos50/pos100         - channel position [-1,1]
  29    vol_change                 - ATR14 slope (10 bars)
  30    body_strength              - (close-open)/ATR of last closed bar
  31    range_pct                  - (high-low)/close * 1000

Network: normalized features -> sigmoid(feature_gate)*x -> 32-64-32-16-1
regressor on tanh(forward-6-bar return / ATR / 2), MSE.
The gate is a plain parameter folded into the graph (Sigmoid+Mul primitive ops).

Outputs:
  models/EA2027_N06.onnx
  config/onnx_n06.json

Usage:
  python scripts/onnx_train_n06.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N06.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n06.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FEATURES = [
    "mom_3", "mom_5", "mom_10", "mom_20", "mom_40", "mom_60",
    "ema_dev_10", "ema_dev_20", "ema_dev_50", "ema_dev_100", "ema_dev_200",
    "ema_slope_10_5", "ema_slope_20_5", "ema_slope_50_10", "ema_slope_200_10",
    "rsi7_dev", "rsi14_dev",
    "macd_line", "macd_signal", "macd_hist",
    "bb_pos", "bb_width", "bb_dev",
    "atr14_close", "atr50_close", "atr_ratio",
    "pos20", "pos50", "pos100",
    "vol_change", "body_strength", "range_pct",
]
N_IN = len(FEATURES)
HORIZON = 6
TARGET_SCALE = 2.0
WARMUP = 420
EPOCHS = 40
BATCH = 256
LR = 2e-3
SEED = 20270102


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


def rsi(close, period):
    diff = np.diff(close, prepend=close[0])
    gain = wilder(np.maximum(diff, 0.0), period)
    loss = wilder(np.maximum(-diff, 0.0), period)
    denom = gain + loss
    rs = np.divide(gain, loss, out=np.ones_like(gain), where=loss > 1e-12)
    r = 100.0 - 100.0 / (1.0 + rs)
    r[denom < 1e-12] = 50.0
    return r


def rolling_mean(x, period):
    out = np.empty_like(x)
    cs = np.concatenate(([0.0], np.cumsum(x, dtype=np.float64)))
    for i in range(len(x)):
        lo = max(0, i - period + 1)
        out[i] = (cs[i + 1] - cs[lo]) / (i - lo + 1)
    return out


def rolling_std(x, period):
    out = np.empty_like(x)
    for i in range(len(x)):
        lo = max(0, i - period + 1)
        seg = x[lo:i + 1]
        out[i] = seg.std() if len(seg) > 1 else 0.0
    return out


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


def build_features(open_, high, low, close):
    n = len(close)
    tr = true_range(high, low, close)
    atr14 = wilder(tr, 14)
    atr50 = wilder(tr, 50)
    a = np.where(atr14 > 1e-9, atr14, 1e-9)
    e10, e20, e50 = ema(close, 10), ema(close, 20), ema(close, 50)
    e100, e200 = ema(close, 100), ema(close, 200)
    r7, r14 = rsi(close, 7), rsi(close, 14)
    macd = e12 = ema(close, 12) - ema(close, 26)
    sig = ema(macd, 9)
    sma20 = rolling_mean(close, 20)
    sd20 = rolling_std(close, 20)
    hh20, ll20 = rolling_hh(high, 20), rolling_ll(low, 20)
    hh50, ll50 = rolling_hh(high, 50), rolling_ll(low, 50)
    hh100, ll100 = rolling_hh(high, 100), rolling_ll(low, 100)

    f = np.zeros((n, N_IN), dtype=np.float32)
    for j, p in enumerate([3, 5, 10, 20, 40, 60]):
        f[:, j] = (close - lag(close, p)) / a
    f[:, 6] = (close - e10) / a
    f[:, 7] = (close - e20) / a
    f[:, 8] = (close - e50) / a
    f[:, 9] = (close - e100) / a
    f[:, 10] = (close - e200) / a
    f[:, 11] = (e10 - lag(e10, 5)) / a
    f[:, 12] = (e20 - lag(e20, 5)) / a
    f[:, 13] = (e50 - lag(e50, 10)) / a
    f[:, 14] = (e200 - lag(e200, 10)) / a
    f[:, 15] = (r7 - 50.0) / 50.0
    f[:, 16] = (r14 - 50.0) / 50.0
    f[:, 17] = macd / a
    f[:, 18] = sig / a
    f[:, 19] = (macd - sig) / a
    upper, lower = sma20 + 2.0 * sd20, sma20 - 2.0 * sd20
    f[:, 20] = (close - lower) / np.maximum(upper - lower, 1e-9)
    f[:, 21] = (upper - lower) / np.maximum(sma20, 1e-9)
    f[:, 22] = (close - sma20) / np.maximum(sd20, 1e-9)
    f[:, 23] = atr14 / close
    f[:, 24] = atr50 / close
    f[:, 25] = atr14 / np.maximum(atr50, 1e-9)
    f[:, 26] = 2.0 * (close - ll20) / np.maximum(hh20 - ll20, 1e-9) - 1.0
    f[:, 27] = 2.0 * (close - ll50) / np.maximum(hh50 - ll50, 1e-9) - 1.0
    f[:, 28] = 2.0 * (close - ll100) / np.maximum(hh100 - ll100, 1e-9) - 1.0
    f[:, 29] = (atr14 - lag(atr14, 10)) / np.maximum(atr14, 1e-9)
    f[:, 30] = (close - open_) / a
    f[:, 31] = (high - low) / close * 1000.0
    return f, atr14


class Net(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.gate = nn.Parameter(torch.zeros(N_IN))   # sigmoid gate, init 0.5 keep-all
        self.net = nn.Sequential(
            nn.Linear(N_IN, 64), nn.ReLU(),
            nn.Linear(64, 32), nn.ReLU(),
            nn.Linear(32, 16), nn.ReLU(),
            nn.Linear(16, 1),
        )

    def forward(self, x):
        z = (x - self.mean) / self.std
        z = torch.sigmoid(self.gate) * z
        return self.net(z)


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

    open_ = np.array([r["open"] for r in rates], dtype=np.float64)
    high = np.array([r["high"] for r in rates], dtype=np.float64)
    low = np.array([r["low"] for r in rates], dtype=np.float64)
    close = np.array([r["close"] for r in rates], dtype=np.float64)
    print("Bars:", len(close), "| features:", N_IN)

    feats, atr = build_features(open_, high, low, close)
    n = len(close)
    fwd = np.full(n, np.nan, dtype=np.float64)
    fwd[:n - HORIZON] = (close[HORIZON:] - close[:n - HORIZON]) / np.where(atr[:n - HORIZON] > 1e-9, atr[:n - HORIZON], 1e-9)
    y = np.tanh(fwd / TARGET_SCALE)

    split = int(n * 0.8)
    tr_idx = np.arange(WARMUP, split - HORIZON)
    va_idx = np.arange(split, n - HORIZON)
    tr_idx = tr_idx[np.isfinite(y[tr_idx])]
    va_idx = va_idx[np.isfinite(y[va_idx])]

    mean = feats[tr_idx].mean(axis=0)
    std = feats[tr_idx].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xtr = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Ytr = torch.tensor(y[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(y[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = Net(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-5)
    loss_fn = nn.MSELoss()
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
            print("epoch %2d train_mse %.5f val_mse %.5f" % (ep + 1, tot / len(perm), va_loss))

    model.eval()
    with torch.no_grad():
        pred = model(Xva).cpu().numpy().ravel()
    corr = float(np.corrcoef(pred, y[va_idx])[0, 1])
    sign_acc = float((np.sign(pred) == np.sign(y[va_idx])).mean())
    gates = torch.sigmoid(model.gate).detach().cpu().numpy()
    print("Val corr %.4f | sign %.4f | gate min/max %.3f/%.3f" % (corr, sign_acc, gates.min(), gates.max()))
    top = sorted(zip(FEATURES, gates), key=lambda t: -t[1])[:8]
    print("Top gated features:", ", ".join("%s=%.2f" % (n_, g) for n_, g in top))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["score"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "score": {0: "batch"}},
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
    ort_out = sess.run(["score"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)

    meta = {
        "slot": 6,
        "code": "N06",
        "model": "models/EA2027_N06.onnx",
        "onnx_path_in_terminal": "EA2027_N06.onnx",
        "framework": "PyTorch wide-feature gated regressor -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "wide-feature gated regressor",
        "features": FEATURES,
        "n_features": N_IN,
        "input_shape": [1, N_IN],
        "output_shape": [1, 1],
        "output": "score = tanh(forward return / ATR / 2) in [-1,1]",
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "feature_gate": "learnable sigmoid gate folded into graph (Sigmoid+Mul)",
        "gate_values": [float(v) for v in gates],
        "horizon_bars": HORIZON,
        "target_scale_atr": TARGET_SCALE,
        "warmup_bars": WARMUP,
        "train_bars": int(len(tr_idx)),
        "val_bars": int(len(va_idx)),
        "val_corr": corr,
        "val_sign_agreement": sign_acc,
        "top_gated_features": [{"feature": n_, "gate": float(g)} for n_, g in top],
        "symbol": SYMBOL,
        "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 6 wide-feature demo; H4 trend gate in EA; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes)" % (ONNX_PATH, os.path.getsize(ONNX_PATH)))
    print("Wrote %s" % META_PATH)


if __name__ == "__main__":
    main()
