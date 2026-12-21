"""Train ONNX slot 10 (EA2027-N10): multi-task direction + volatility.

NEW vs slots 1-9 (single-task):
  * Shared backbone, TWO heads:
      - direction head: sigmoid P(up), trained on decisive bars (like N07)
      - volatility head: softplus -> predicted future realized volatility
        (mean absolute forward return / ATR). FIRST slot that predicts
        volatility, used by the EA for volatility-targeted position sizing.
  * Combined loss = BCE(direction) + VOL_WEIGHT * MSE(log-vol).
  * Output [p_up, vol_hat] (2 values), opset12, batch dynamic.

The EA combines: direction entry + volatility-targeted lot (smaller lot when
vol head says choppy) + a HYBRID exit -- early breakeven locks wins (the
90%+ win-rate core) then an ATR trailing stop lets winners RUN, targeting
~200% return (vs ~80-128% when breakeven alone cuts profits too early).

Outputs:
  models/EA2027_N10.onnx
  config/onnx_n10.json

Usage:
  python scripts/onnx_train_n10.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N10.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n10.json")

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
HORIZON = 6
MARGIN_ATR = 0.6
WARMUP = 360
EPOCHS = 40
BATCH = 256
LR = 2e-3
VOL_WEIGHT = 0.5
SEED = 20270110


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


class MultiTaskNet(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32))
        self.backbone = nn.Sequential(
            nn.Linear(N_IN, N_H1), nn.ReLU(),
            nn.Linear(N_H1, N_H2), nn.ReLU(),
        )
        self.dir_head = nn.Sequential(nn.Linear(N_H2, 1), nn.Sigmoid())
        self.vol_head = nn.Sequential(nn.Linear(N_H2, 1), nn.Softplus())

    def forward(self, x):
        z = (x - self.mean) / self.std
        h = self.backbone(z)
        p = self.dir_head(h)                       # [B,1] P(up)
        v = self.vol_head(h) + 1e-4                # [B,1] predicted vol (>0)
        return torch.cat([p, v], dim=1)            # [B,2]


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

    # direction label: decisive bars only
    label = np.full(n, -1, dtype=np.int64)
    label[fwd_ret > MARGIN_ATR] = 1
    label[fwd_ret < -MARGIN_ATR] = 0
    # volatility target: mean absolute forward return / ATR (always available)
    vol_target = np.abs(fwd_ret)

    split = int(n * 0.8)
    tr_all = np.arange(WARMUP, split - HORIZON)
    va_all = np.arange(split, n - HORIZON)
    tr_idx = tr_all[label[tr_all] >= 0]
    va_idx = va_all[label[va_all] >= 0]
    tr_vol = tr_all[np.isfinite(vol_target[tr_all])]       # all bars for vol
    print("Direction decisive bars:", len(tr_idx), "| val:", len(va_idx), "| vol bars:", len(tr_vol))

    mean = feats[tr_all].mean(axis=0)
    std = feats[tr_all].std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xd = torch.tensor(feats[tr_idx], dtype=torch.float32, device=dev)
    Yd = torch.tensor(label[tr_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xv = torch.tensor(feats[tr_vol], dtype=torch.float32, device=dev)
    Yv = torch.tensor(vol_target[tr_vol].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)
    Xva = torch.tensor(feats[va_idx], dtype=torch.float32, device=dev)
    Yva = torch.tensor(label[va_idx].astype(np.float32), dtype=torch.float32, device=dev).view(-1, 1)

    model = MultiTaskNet(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)

    def run_epoch(X, Ydir, Xvol, Yvol):
        model.train()
        perm = torch.randperm(len(X), device=dev)
        vperm = torch.randperm(len(Xvol), device=dev)
        tot_d, tot_v = 0.0, 0.0
        nb = max(len(perm), len(vperm))
        for s in range(0, nb, BATCH):
            opt.zero_grad()
            loss = None
            ii = perm[s:s + BATCH]
            if len(ii):
                out = model(X[ii])
                ld = F.binary_cross_entropy(out[:, 0:1], Ydir[ii])
                loss = ld
                tot_d += ld.item() * len(ii)
            jj = vperm[s:s + BATCH]
            if len(jj):
                outv = model(Xvol[jj])
                # train vol head on log scale for stability
                lv = F.mse_loss(torch.log(outv[:, 1:2]), torch.log(Yvol[jj] + 1e-4))
                loss = lv * VOL_WEIGHT if loss is None else loss + lv * VOL_WEIGHT
                tot_v += lv.item() * len(jj)
            if loss is not None:
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
        return tot_d / max(len(perm), 1), tot_v / max(len(vperm), 1)

    for ep in range(EPOCHS):
        ld, lv = run_epoch(Xd, Yd, Xv, Yv)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                p = model(Xva)[:, 0:1]
                acc = ((p >= 0.5).float() == Yva).float().mean().item()
                # vol head sanity on all val bars
                va_vol = torch.tensor(vol_target[va_all], dtype=torch.float32, device=dev).view(-1, 1)
                vhat = model(torch.tensor(feats[va_all], dtype=torch.float32, device=dev))[:, 1:2]
                vol_mae = (vhat - va_vol).abs().mean().item()
            print("epoch %2d bce %.4f vol_mse %.4f val_acc %.3f vol_mae %.3f" % (ep + 1, ld, lv, acc, vol_mae))

    model.eval()
    with torch.no_grad():
        out = model(Xva).cpu().numpy()
    p = out[:, 0]
    vhat = out[:, 1]
    y = label[va_idx]
    acc = float(((p >= 0.5).astype(np.float32) == y).mean())
    hi_conf = np.abs(p - 0.5) > 0.25
    hi_acc = float(((p[hi_conf] >= 0.5).astype(np.float32) == y[hi_conf]).mean()) if hi_conf.any() else 0.0
    va_vol = vol_target[va_all]
    with torch.no_grad():
        vhat_all = model(torch.tensor(feats[va_all], dtype=torch.float32, device=dev))[:, 1:2].cpu().numpy().ravel()
    vol_corr = float(np.corrcoef(vhat_all, va_vol)[0, 1])
    print("Val acc %.4f | high-conf acc %.4f | vol corr %.4f | vol_hat range [%.3f, %.3f]" % (
        acc, hi_acc, vol_corr, float(vhat_all.min()), float(vhat_all.max())))

    dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["features"], output_names=["mt_out"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"features": {0: "batch"}, "mt_out": {0: "batch"}},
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
    ort_out = sess.run(["mt_out"], {"features": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e | shape %s" % (max_diff, str(ort_out.shape)))

    meta = {
        "slot": 10, "code": "N10",
        "model": "models/EA2027_N10.onnx",
        "onnx_path_in_terminal": "EA2027_N10.onnx",
        "framework": "PyTorch -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "multi-task direction + volatility, trailing-profit engine",
        "features": FEATURES,
        "input_shape": [1, N_IN], "output_shape": [1, 2],
        "output": "mt_out [p_up, vol_hat]; vol_hat = predicted |forward return| / ATR",
        "label_margin_atr": MARGIN_ATR,
        "normalization": "folded into ONNX graph (mean/std buffers)",
        "mean": [float(v) for v in mean], "std": [float(v) for v in std],
        "horizon_bars": HORIZON, "warmup_bars": WARMUP,
        "train_dir_bars": int(len(tr_idx)), "train_vol_bars": int(len(tr_vol)),
        "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc,
        "vol_correlation": vol_corr,
        "vol_hat_median": float(np.median(vhat_all)),
        "symbol": SYMBOL, "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 10 multi-task + volatility-targeted trailing demo; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | acc %.3f hi_conf %.3f vol_corr %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, hi_acc, vol_corr))


if __name__ == "__main__":
    main()
