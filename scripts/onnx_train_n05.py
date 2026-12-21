"""Train ONNX slot 5 (EA2027-N05): a Transformer self-attention REGRESSOR.

A new technique vs slots 1-4 (MLP / CNN / LSTM). Slot 5 uses multi-head
self-attention over the 32-bar sequence so every bar can attend to every
other bar, capturing long-range dependencies that CNN/LSTM cannot.

To stay compatible with MetaTrader's embedded ONNX Runtime, the Transformer
encoder is hand-written with PRIMITIVE ops only:
  * learnable positional embedding (a fixed [1,32,D] buffer)
  * multi-head scaled dot-product attention: MatMul / scale / Softmax / MatMul
  * residual + LayerNorm + feed-forward (MatMul / ReLU / MatMul)
  * NO torch.nn.MultiheadAttention / fused attention operators

  * input  : [batch, 32, 4] float32, channels body_atr/range_atr/rsi_dev/pos20
  * output : [batch, 1] score = tanh(forward-6-bar return / ATR / 2), MSE
  * batch dynamic, seq/heads/channels fixed

Outputs:
  models/EA2027_N05.onnx
  config/onnx_n05.json

Usage:
  python scripts/onnx_train_n05.py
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
ONNX_PATH = os.path.join(MODEL_DIR, "EA2027_N05.onnx")
META_PATH = os.path.join(ROOT, "config", "onnx_n05.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

CHANNELS = ["body_atr", "range_atr", "rsi_dev", "pos20"]
SEQ = 32
N_CH = 4
D_MODEL = 32          # must be divisible by N_HEADS
N_HEADS = 4
HEAD_DIM = D_MODEL // N_HEADS
FFN_HIDDEN = 64
HORIZON = 6
TARGET_SCALE = 2.0
WARMUP = 360
EPOCHS = 30
BATCH = 256
LR = 2e-3
SEED = 20270101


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


def build_channels(open_, high, low, close):
    n = len(close)
    atr = wilder(true_range(high, low, close), 14)
    a = np.where(atr > 1e-9, atr, 1e-9)
    r14 = rsi(close, 14)
    hh, ll = rolling_hh(high, 20), rolling_ll(low, 20)
    f = np.zeros((n, N_CH), dtype=np.float32)
    f[:, 0] = (close - open_) / a
    f[:, 1] = (high - low) / a
    f[:, 2] = (r14 - 50.0) / 50.0
    f[:, 3] = 2.0 * (close - ll) / np.maximum(hh - ll, 1e-9) - 1.0
    return f, atr


def build_dataset(ch, close, atr):
    n = len(close)
    X, y = [], []
    for t in range(WARMUP, n - HORIZON):
        fwd = (close[t + HORIZON] - close[t]) / max(atr[t], 1e-9)
        seq = ch[t - SEQ + 1:t + 1]
        if seq.shape[0] != SEQ or not np.isfinite(seq).all():
            continue
        X.append(seq)
        y.append(np.tanh(fwd / TARGET_SCALE))
    return np.stack(X).astype(np.float32), np.array(y, dtype=np.float32)


class MultiHeadAttention(nn.Module):
    """Hand-written scaled dot-product attention, primitive ops only."""
    def __init__(self, d_model, heads):
        super().__init__()
        self.heads = heads
        self.head_dim = d_model // heads
        self.qkv = nn.Linear(d_model, 3 * d_model)
        self.proj = nn.Linear(d_model, d_model)

    def forward(self, x):
        b, s, d = x.shape
        qkv = self.qkv(x)                                  # [B,S,3D]
        q, k, v = qkv.chunk(3, dim=-1)
        # [B,S,D] -> [B,heads,S,head_dim]
        q = q.view(b, s, self.heads, self.head_dim).permute(0, 2, 1, 3)
        k = k.view(b, s, self.heads, self.head_dim).permute(0, 2, 1, 3)
        v = v.view(b, s, self.heads, self.head_dim).permute(0, 2, 1, 3)
        scores = torch.matmul(q, k.transpose(-2, -1)) / (self.head_dim ** 0.5)
        attn = torch.softmax(scores, dim=-1)
        ctx = torch.matmul(attn, v)                        # [B,heads,S,head_dim]
        ctx = ctx.permute(0, 2, 1, 3).contiguous().view(b, s, d)
        return self.proj(ctx)


class TransformerBlock(nn.Module):
    def __init__(self, d_model, heads, ffn_hidden):
        super().__init__()
        self.attn = MultiHeadAttention(d_model, heads)
        self.ln1 = nn.LayerNorm(d_model)
        self.ffn = nn.Sequential(
            nn.Linear(d_model, ffn_hidden), nn.ReLU(),
            nn.Linear(ffn_hidden, d_model),
        )
        self.ln2 = nn.LayerNorm(d_model)

    def forward(self, x):
        h = self.ln1(x + self.attn(x))
        h = self.ln2(h + self.ffn(h))
        return h


class TransformerNet(nn.Module):
    def __init__(self, mean, std):
        super().__init__()
        self.register_buffer("mean", torch.tensor(mean, dtype=torch.float32).view(1, 1, N_CH))
        self.register_buffer("std", torch.tensor(std, dtype=torch.float32).view(1, 1, N_CH))
        # learnable positional embedding as a fixed buffer [1, SEQ, D_MODEL]
        self.register_buffer("pos", torch.randn(1, SEQ, D_MODEL) * 0.02)
        self.embed = nn.Linear(N_CH, D_MODEL)
        self.block = TransformerBlock(D_MODEL, N_HEADS, FFN_HIDDEN)
        self.head = nn.Linear(D_MODEL, 1)

    def forward(self, x):
        z = (x - self.mean) / self.std
        h = self.embed(z) + self.pos
        h = self.block(h)
        return self.head(h[:, -1, :])   # [B,1] from last position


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
    print("Bars:", len(close))

    ch, atr = build_channels(open_, high, low, close)
    X, y = build_dataset(ch, close, atr)
    print("Samples:", len(X))

    split = int(len(X) * 0.8)
    Xtr, ytr = X[:split], y[:split]
    Xva, yva = X[split:], y[split:]

    mean = Xtr.reshape(-1, N_CH).mean(axis=0)
    std = Xtr.reshape(-1, N_CH).std(axis=0)
    std = np.where(std < 1e-6, 1.0, std)

    Xtr_t = torch.tensor(Xtr, dtype=torch.float32, device=dev)
    Ytr_t = torch.tensor(ytr, dtype=torch.float32, device=dev).view(-1, 1)
    Xva_t = torch.tensor(Xva, dtype=torch.float32, device=dev)
    Yva_t = torch.tensor(yva, dtype=torch.float32, device=dev).view(-1, 1)

    model = TransformerNet(mean, std).to(dev)
    opt = torch.optim.Adam(model.parameters(), lr=LR, weight_decay=1e-4)
    loss_fn = nn.MSELoss()
    for ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(len(Xtr_t), device=dev)
        tot = 0.0
        for s in range(0, len(perm), BATCH):
            ii = perm[s:s + BATCH]
            opt.zero_grad()
            loss = loss_fn(model(Xtr_t[ii]), Ytr_t[ii])
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            tot += loss.item() * len(ii)
        if (ep + 1) % 10 == 0 or ep == 0:
            model.eval()
            with torch.no_grad():
                va_loss = loss_fn(model(Xva_t), Yva_t).item()
            print("epoch %2d train_mse %.5f val_mse %.5f" % (ep + 1, tot / len(perm), va_loss))

    model.eval()
    with torch.no_grad():
        pred = model(Xva_t).cpu().numpy().ravel()
    corr = float(np.corrcoef(pred, yva)[0, 1])
    sign_acc = float((np.sign(pred) == np.sign(yva)).mean())
    print("Val corr %.4f | sign agreement %.4f" % (corr, sign_acc))

    dummy = torch.zeros(1, SEQ, N_CH, dtype=torch.float32, device=dev)
    export_kwargs = dict(
        input_names=["sequence"], output_names=["score"],
        opset_version=12, do_constant_folding=True,
        dynamic_axes={"sequence": {0: "batch"}, "score": {0: "batch"}},
    )
    try:
        torch.onnx.export(model, dummy, ONNX_PATH, dynamo=False, **export_kwargs)
    except TypeError:
        torch.onnx.export(model, dummy, ONNX_PATH, **export_kwargs)

    onnx.checker.check_model(onnx.load(ONNX_PATH))
    sess = ort.InferenceSession(ONNX_PATH, providers=["CPUExecutionProvider"])
    sample = Xva[:8]
    with torch.no_grad():
        torch_out = model(torch.tensor(sample, dtype=torch.float32, device=dev)).cpu().numpy()
    ort_out = sess.run(["score"], {"sequence": sample})[0]
    max_diff = float(np.max(np.abs(torch_out - ort_out)))
    if max_diff > 2e-3:
        raise RuntimeError("ONNX/PyTorch mismatch: %g" % max_diff)
    print("ONNX verification OK: max|pytorch-onnx| = %.2e" % max_diff)

    meta = {
        "slot": 5,
        "code": "N05",
        "model": "models/EA2027_N05.onnx",
        "onnx_path_in_terminal": "EA2027_N05.onnx",
        "framework": "PyTorch hand-written Transformer -> ONNX opset12 float32, native MT5 OnnxRun",
        "kind": "transformer self-attention regressor",
        "channels": CHANNELS,
        "input_shape": [1, SEQ, N_CH],
        "output_shape": [1, 1],
        "output": "score = tanh(forward return / ATR / 2) in [-1,1]",
        "normalization": "folded into ONNX graph (mean/std buffers, per channel)",
        "d_model": D_MODEL,
        "n_heads": N_HEADS,
        "attention": "hand-written scaled dot-product (MatMul/Softmax), no fused op",
        "positional_embedding": "learnable [1,32,D] buffer",
        "mean": [float(v) for v in mean],
        "std": [float(v) for v in std],
        "sequence_length": SEQ,
        "horizon_bars": HORIZON,
        "target_scale_atr": TARGET_SCALE,
        "warmup_bars": WARMUP,
        "train_samples": int(len(Xtr)),
        "val_samples": int(len(Xva)),
        "val_corr": corr,
        "val_sign_agreement": sign_acc,
        "symbol": SYMBOL,
        "timeframe": "H1",
        "data_range": "2021-10-15..2026-10-09",
        "purpose": "ONNX slot 5 Transformer demo; H4 trend gate in EA; not a production signal",
    }
    with open(META_PATH, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, ensure_ascii=False, indent=2)
    print("Wrote %s (%d bytes)" % (ONNX_PATH, os.path.getsize(ONNX_PATH)))
    print("Wrote %s | val_corr %.4f sign %.4f" % (META_PATH, corr, sign_acc))


if __name__ == "__main__":
    main()
