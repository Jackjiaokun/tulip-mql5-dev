"""Train ONNX slot 11 (EA2027-N11): Temporal Convolutional Network (TCN).

NEW TECH vs slots 1-10:
  * TCN = stack of DILATED CAUSAL conv residual blocks (dilation 1,2,4,8).
    Receptive field grows exponentially -> multi-scale temporal patterns that
    plain CNN (N03) / LSTM (N04) / attention (N05) do not model the same way.
    Causal padding guarantees no future leakage (left-only padding).
  * Residual blocks: Conv1d(dilated)+ReLU+Dropout+Conv1d + skip connection,
    with 1x1 conv to match channels. This is the canonical TCN architecture.
  * Dual heads (like N10): direction sigmoid + volatility softplus. Output
    [p_up, vol_hat] (2 values) for volatility-targeted sizing in the EA.
  * Input: 32-bar sequence x 4 channels (same as N03), flattened to 128 float
    in MQL5 with OnnxSetInputShape {1,32,4}.

Combined loss = BCE(dir) + VOL_WEIGHT * MSE(log-vol). opset12, batch dynamic.

Outputs:
  models/EA2027_N11.onnx
  config/onnx_n11.json

Usage:
  python scripts/onnx_train_n11.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N11.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n11.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

SEQ_LEN, N_CHANNELS = 32, 4
N_H, N_LEVELS = 24, 4
DILATIONS = [1, 2, 4, 8]
KERNEL = 3
HORIZON = 6
MARGIN_ATR = 0.6
WARMUP = SEQ_LEN + 40
EPOCHS = 40
BATCH = 256
LR = 2e-3
VOL_WEIGHT = 0.5
DROPOUT = 0.1
SEED = 20270111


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
    # per-bar channels: body, range, rsi_dev, pos20
    body = (c - o) / a
    rng = (h - l) / a
    rsid = (r14 - 50.0) / 50.0
    hh = np.empty(n); ll = np.empty(n)
    for i in range(n):
        hh[i] = h[max(0, i - 19):i + 1].max()
        ll[i] = l[max(0, i - 19):i + 1].min()
    span = np.maximum(hh - ll, 1e-9)
    pos = 2.0 * (c - ll) / span - 1.0
    # clip extreme ratio values for stable training
    body = np.clip(body, -8, 8); rng = np.clip(rng, 0, 8)
    # sequence tensor [n, SEQ_LEN, C]: for bar i, window ending at i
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


class TemporalBlock(nn.Module):
    def __init__(self, in_ch, out_ch, dilation, dropout):
        super().__init__()
        pad = (KERNEL - 1) * dilation
        self.net = nn.Sequential(
            nn.Conv1d(in_ch, out_ch, KERNEL, padding=pad, dilation=dilation),
            nn.ReLU(), nn.Dropout(dropout),
            nn.Conv1d(out_ch, out_ch, KERNEL, padding=pad, dilation=dilation),
            nn.ReLU(), nn.Dropout(dropout),
        )
        self.down = nn.Conv1d(in_ch, out_ch, 1) if in_ch != out_ch else nn.Identity()

    def forward(self, x):
        y = self.net(x)
        # causal trim: drop the future-side padding (right side)
        if y.size(2) > x.size(2):
            y = y[:, :, :x.size(2)]
        return F.relu(y + self.down(x))


class TCN(nn.Module):
    def __init__(self):
        super().__init__()
        layers = []
        ch_in = N_CHANNELS
        for d in DILATIONS:
            layers.append(TemporalBlock(ch_in, N_H, d, DROPOUT))
            ch_in = N_H
        self.tcn = nn.Sequential(*layers)
        self.dir_head = nn.Sequential(nn.Linear(N_H, 1), nn.Sigmoid())
        self.vol_head = nn.Sequential(nn.Linear(N_H, 1), nn.Softplus())

    def forward(self, x):
        # x: [B, SEQ_LEN, C] -> conv expects [B, C, L]
        z = x.transpose(1, 2)
        h = self.tcn(z)                 # [B, N_H, L]
        h = h.mean(dim=2)               # global average pool over time
        p = self.dir_head(h)            # [B,1]
        v = self.vol_head(h) + 1e-4     # [B,1]
        return torch.cat([p, v], dim=1) # [B,2]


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

    model = TCN().to(dev)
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
                loss = ld; td += ld.item() * len(ii)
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
    p = out[:, 0]
    y = label[va_idx]
    acc = float(((p >= 0.5).astype(np.float32) == y).mean())
    hi = np.abs(p - 0.5) > 0.25
    hi_acc = float(((p[hi] >= 0.5).astype(np.float32) == y[hi]).mean()) if hi.any() else 0.0
    with torch.no_grad():
        vhat_all = model(torch.tensor(X[va_all], dtype=torch.float32, device=dev))[:, 1:2].cpu().numpy().ravel()
    vol_corr = float(np.corrcoef(vhat_all, vol_target[va_all])[0, 1])
    print("Val acc %.4f hi-conf %.4f vol_corr %.4f vol_hat [%.3f,%.3f]" % (
        acc, hi_acc, vol_corr, float(vhat_all.min()), float(vhat_all.max())))

    dummy = torch.zeros(1, SEQ_LEN, N_CHANNELS, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["seq"], output_names=["tcn_out"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"seq": {0: "batch"}, "tcn_out": {0: "batch"}},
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
    ort_out = sess.run(["tcn_out"], {"seq": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max diff %.2e | shape %s" % (max_diff, str(ort_out.shape)))

    meta = {
        "slot": 11, "code": "N11",
        "model": "models/EA2027_N11.onnx",
        "onnx_path_in_terminal": "EA2027_N11.onnx",
        "framework": "PyTorch TCN -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "temporal convolutional network + staged trailing",
        "architecture": "4 dilated causal residual blocks, dilation 1/2/4/8, kernel 3, channels 24",
        "input_shape": [1, SEQ_LEN, N_CHANNELS], "output_shape": [1, 2],
        "output": "tcn_out [p_up, vol_hat]",
        "seq_len": SEQ_LEN, "channels": ["body_atr", "range_atr", "rsi_dev", "pos20"],
        "label_margin_atr": MARGIN_ATR,
        "train_dir_bars": int(len(tr_idx)), "train_vol_bars": int(len(tr_vol)), "val_bars": int(len(va_idx)),
        "val_accuracy": acc, "high_conf_accuracy": hi_acc, "vol_correlation": vol_corr,
        "vol_hat_median": float(np.median(vhat_all)),
        "symbol": SYMBOL, "timeframe": "H1", "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 11 TCN demo; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes) | acc %.3f vol_corr %.3f" % (
        ONNX_PATH, os.path.getsize(ONNX_PATH), acc, vol_corr))


if __name__ == "__main__":
    main()
