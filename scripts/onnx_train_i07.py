"""Train the I07 ONNX model: 10-feature MLP scored natively by MT5.

Reuses the I06 feature/target recipe but exports a standard ONNX graph
(opset12, float32) with normalization folded in, so the MQL5 indicator
only feeds raw features to OnnxRun(). Model bytes + threshold are written
directly into src/Include/EA2027/I07ModelData.mqh (tester-safe).

Outputs:
  models/EA2027_I07.onnx
  config/i07_params.csv
  src/Include/EA2027/I07ModelData.mqh
"""
import csv
import datetime
import os

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

try:
    import onnx
    import onnxruntime as ort
except ImportError as exc:
    raise SystemExit("Install onnx + onnxruntime first") from exc

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ONNX_PATH = os.path.join(ROOT, "models", "EA2027_I07.onnx")
CSV_PATH = os.path.join(ROOT, "config", "i07_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I07ModelData.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)
FORWARD, WARM, HIDDEN = 20, 200, 8
N_IN = 10

if not torch.cuda.is_available():
    raise RuntimeError("CUDA required for I07 training")
dev = torch.device("cuda")
torch.manual_seed(20261221)
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
r4 = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H4, START, END)
mt5.shutdown()
if rates is None or len(rates) < 5000 or r4 is None or len(r4) < 500:
    raise RuntimeError("Not enough H1/H4 history")

n = len(rates)
t1 = np.array([r["time"] for r in rates], np.int64)
cl = np.array([r["close"] for r in rates], np.float32)
hi = np.array([r["high"] for r in rates], np.float32)
lo = np.array([r["low"] for r in rates], np.float32)
tv = np.array([r["tick_volume"] for r in rates], np.float32)
c = torch.tensor(cl, dtype=torch.float32, device=dev)
h = torch.tensor(hi, dtype=torch.float32, device=dev)
l = torch.tensor(lo, dtype=torch.float32, device=dev)
v = torch.tensor(tv, dtype=torch.float32, device=dev)


def ema_series(s, p):
    a = 2.0 / (p + 1.0)
    L = min(600, max(p * 6, 64))
    k = torch.exp(torch.arange(L, dtype=torch.float32, device=dev) * np.log1p(-a)) * a
    return F.conv1d(s.view(1, 1, n), k.flip(0).view(1, 1, L), padding=L - 1).view(-1)[:n]


def rolling_mean(s, p):
    k = torch.ones(1, 1, p, dtype=torch.float32, device=dev) / p
    return F.conv1d(s.view(1, 1, n), k, padding=p - 1).view(-1)[:n]


def shift(s, k):
    return torch.cat([torch.zeros(k, dtype=torch.float32, device=dev), s[:n-k]])


ema20, ema50 = ema_series(c, 20), ema_series(c, 50)
prev = torch.cat([c[:1], c[:-1]])
tr = torch.maximum(h - l, torch.maximum(torch.abs(h - prev), torch.abs(l - prev)))
atr = rolling_mean(tr, 14).clamp(min=1e-6)
atr50 = rolling_mean(tr, 50).clamp(min=1e-6)
vma = rolling_mean(v, 20).clamp(min=1e-6)

t4 = np.array([r["time"] for r in r4], np.int64)
c4 = np.array([r["close"] for r in r4], np.float64)
a4 = 2.0 / 201.0
e4 = np.empty_like(c4); e4[0] = c4[0]
for i in range(1, len(c4)):
    e4[i] = a4 * c4[i] + (1 - a4) * e4[i-1]
dir4 = np.where(c4 > e4, 1.0, -1.0)
j4 = np.searchsorted(t4, t1, side="right") - 1
h4dir = np.where(j4 >= 0, dir4[np.maximum(j4, 0)], 0.0).astype(np.float32)


def wilder_np(arr, p):
    out = np.zeros(len(arr), dtype=np.float64)
    if len(arr):
        out[0] = arr[0]
        for i in range(1, len(arr)):
            out[i] = out[i-1] + (arr[i] - out[i-1]) / p
    return out


trn = np.zeros(n); pdm = np.zeros(n); mdm = np.zeros(n)
for i in range(1, n):
    trn[i] = max(hi[i]-lo[i], abs(hi[i]-cl[i-1]), abs(lo[i]-cl[i-1]))
    up, dn = hi[i]-hi[i-1], lo[i-1]-lo[i]
    pdm[i] = up if (up > dn and up > 0) else 0.0
    mdm[i] = dn if (dn > up and dn > 0) else 0.0
aw = wilder_np(trn, 14)
pdi = 100 * wilder_np(pdm, 14) / np.maximum(aw, 1e-9)
mdi = 100 * wilder_np(mdm, 14) / np.maximum(aw, 1e-9)
dx = 100 * np.abs(pdi - mdi) / np.maximum(pdi + mdi, 1e-9)
adx = wilder_np(dx, 14).astype(np.float32)

sh_i, sh_p, sl_i, sl_p, order = [], [], [], [], []
for i in range(3, n - 5):
    is_hi, is_lo = True, True
    for j in range(i - 3, i + 4):
        if j == i:
            continue
        if hi[j] >= hi[i]: is_hi = False
        if lo[j] <= lo[i]: is_lo = False
        if not is_hi and not is_lo: break
    if hi[i] - lo[i] < 0.02: continue
    typ, price = (1, hi[i]) if is_hi else ((-1, lo[i]) if is_lo else (0, 0))
    if typ == 0: continue
    if order and order[-1] == typ:
        ap, ai = (sh_p, sh_i) if typ == 1 else (sl_p, sl_i)
        if (typ == 1 and price <= ap[-1]) or (typ == -1 and price >= ap[-1]): continue
        ap[-1], ai[-1] = price, i
        continue
    if typ == 1: sh_i.append(i); sh_p.append(price)
    else: sl_i.append(i); sl_p.append(price)
    order.append(typ)
struct = np.full(n, 50.0, np.float32)
ph = pl = 0
for b in range(n):
    while ph < len(sh_i) and sh_i[ph] + 3 <= b: ph += 1
    while pl < len(sl_i) and sl_i[pl] + 3 <= b: pl += 1
    if ph >= 2 and pl >= 2:
        if sh_p[ph-1] > sh_p[ph-2] and sl_p[pl-1] > sl_p[pl-2]: struct[b] = 100.0
        elif sh_p[ph-1] < sh_p[ph-2] and sl_p[pl-1] < sl_p[pl-2]: struct[b] = 0.0

struct_t = torch.tensor(struct, dtype=torch.float32, device=dev)
h4t = torch.tensor(h4dir, dtype=torch.float32, device=dev)
adxt = torch.tensor(adx, dtype=torch.float32, device=dev)
features = torch.stack([
    torch.tanh((c - ema20) / (2.0 * atr)),
    torch.tanh((c - ema50) / (3.0 * atr)),
    torch.tanh((ema20 - ema50) / (2.0 * atr)),
    torch.tanh((c - shift(c, 10)) / (3.0 * atr)),
    torch.tanh((c - shift(c, 20)) / (5.0 * atr)),
    torch.tanh(atr / atr50 - 1.0),
    (struct_t - 50.0) / 50.0,
    torch.tanh(v / vma - 1.0),
    h4t,
    torch.tanh((adxt - 20.0) / 20.0),
], dim=1)

fwd_price = torch.full((n,), float("nan"), dtype=torch.float32, device=dev)
fwd_price[:n-FORWARD] = c[FORWARD:] - c[:n-FORWARD]
R_all = fwd_price / atr
target = torch.tanh(R_all / 4.0)
valid = torch.zeros(n, dtype=torch.bool, device=dev)
valid[WARM:n-FORWARD] = True
valid &= torch.isfinite(R_all) & torch.isfinite(target)

X = features[valid]
y = target[valid].unsqueeze(1)
R = R_all[valid]
split = int(X.shape[0] * 0.8)
Xtr, ytr, Rtr = X[:split], y[:split], R[:split]
Xte, yte, Rte = X[split:], y[split:], R[split:]
print("Train", Xtr.shape[0], "Test", Xte.shape[0])

mean = Xtr.mean(dim=0).detach()
std = Xtr.std(dim=0).detach().clamp(min=1e-6)


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.register_buffer("mean", mean)
        self.register_buffer("std", std)
        self.net = nn.Sequential(nn.Linear(N_IN, HIDDEN), nn.Tanh(),
                                 nn.Linear(HIDDEN, 1), nn.Tanh())
    def forward(self, x):
        return self.net((x - self.mean) / self.std)


model = Net().to(dev)
opt = torch.optim.Adam(model.parameters(), lr=0.005, weight_decay=1e-3)
for ep in range(1, 401):
    opt.zero_grad()
    loss = F.mse_loss(model(Xtr), ytr)
    loss.backward()
    opt.step()
    if ep % 200 == 0:
        print("epoch", ep, "loss", round(float(loss.detach()), 6))

with torch.no_grad():
    ptr = model(Xtr).squeeze()
    pte = model(Xte).squeeze()
corr = float(torch.corrcoef(torch.stack([pte, yte.squeeze()]))[0, 1])
acc = float(((pte > 0) == (Rte > 0)).float().mean())


def stats(pred, ret, th):
    lo, sh = pred > th, pred < -th
    tr = lo | sh
    cnt = int(tr.sum())
    if cnt < 30: return 0.0, 0.0, cnt
    rr = torch.where(lo, ret, torch.where(sh, -ret, torch.zeros_like(ret)))[tr]
    m = float(rr.mean()); sd = float(rr.std(unbiased=False))
    sr = m / sd if sd > 0 else 0.0
    pf = float(torch.clamp(rr, min=0).sum()) / max(float(torch.clamp(-rr, min=0).sum()), 1e-9)
    return sr, pf, cnt


best_th, best_sr = 0.0, -1e9
for th in np.arange(0.05, 0.31, 0.025):
    sr, pf, cnt = stats(ptr, Rtr, float(th))
    if cnt >= 50 and sr > best_sr:
        best_sr, best_th = sr, float(th)
te_sr, te_pf, te_cnt = stats(pte, Rte, best_th)
print("Test corr %.4f acc %.4f | th %.2f test sharpe %.4f pf %.3f trades %d" %
      (corr, acc, best_th, te_sr, te_pf, te_cnt))

dummy = torch.zeros(1, N_IN, dtype=torch.float32, device=dev)
kwargs = dict(input_names=["features"], output_names=["score"], opset_version=12,
              do_constant_folding=True,
              dynamic_axes={"features": {0: "batch"}, "score": {0: "batch"}})
try:
    torch.onnx.export(model, dummy, ONNX_PATH, dynamo=False, **kwargs)
except TypeError:
    torch.onnx.export(model, dummy, ONNX_PATH, **kwargs)
onnx.checker.check_model(onnx.load(ONNX_PATH))
sess = ort.InferenceSession(ONNX_PATH, providers=["CPUExecutionProvider"])
sample = Xte[:8].cpu().numpy()
with torch.no_grad():
    torch_out = model(torch.tensor(sample, dtype=torch.float32, device=dev)).cpu().numpy()
ort_out = sess.run(["score"], {"features": sample})[0]
diff = float(np.max(np.abs(torch_out - ort_out)))
if diff > 2e-3:
    raise RuntimeError("ONNX/PyTorch mismatch %.3g" % diff)
print("ONNX verify OK max diff %.2e" % diff)

with open(CSV_PATH, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["architecture", "threshold", "test_corr", "test_accuracy", "test_sharpe",
                "test_pf", "test_trades", "source"])
    w.writerow(["10-%d-1" % HIDDEN, round(best_th, 2), round(corr, 4), round(acc, 4),
                round(te_sr, 4), round(te_pf, 4), te_cnt, "cuda_torch_onnx_i07"])

with open(ONNX_PATH, "rb") as fh:
    data = fh.read()
lines = [
    "// Generated by scripts/onnx_train_i07.py - do not edit by hand.",
    "#ifndef __EA2027_I07_MODEL_DATA_MQH__",
    "#define __EA2027_I07_MODEL_DATA_MQH__",
    "#define I07_THRESHOLD %.2f" % best_th,
    "#define I07_TEST_CORR %.4f" % corr,
    "#define I07_TEST_ACC %.4f" % acc,
    "#define I07_TEST_SHARPE %.4f" % te_sr,
    "#define I07_TEST_PF %.4f" % te_pf,
    "const uchar gI07ModelBytes[%d] = {" % len(data),
]
for i in range(0, len(data), 16):
    lines.append("   " + ",".join("0x%02X" % b for b in data[i:i+16]) + ",")
lines += ["};", "#endif // __EA2027_I07_MODEL_DATA_MQH__", ""]
os.makedirs(os.path.dirname(MQH_PATH), exist_ok=True)
with open(MQH_PATH, "w", encoding="ascii", newline="\n") as fh:
    fh.write("\n".join(lines))
print("Wrote", ONNX_PATH, CSV_PATH, MQH_PATH)
