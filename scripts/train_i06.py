"""GPU/CUDA neural network training for EA2027-I06.

Trains a tiny 8-16-1 MLP on real XAUUSD H1 data to normalize the next
5-bar return. Weights are exported as MQL5 static arrays so the custom
indicator can run inference entirely on the terminal side.

Outputs:
  config/i06_params.csv
  src/Include/EA2027/I06Model.mqh
"""
import csv
import datetime
import os

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i06_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I06Model.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)
FORWARD = 20
WARM = 200
HIDDEN = 8

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I06 training")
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
    raise RuntimeError("Not enough XAUUSD H1/H4 history")

n = len(rates)
t1 = np.array([r["time"] for r in rates], dtype=np.int64)
cl = np.ascontiguousarray([r["close"] for r in rates], dtype=np.float32)
hi = np.ascontiguousarray([r["high"] for r in rates], dtype=np.float32)
lo = np.ascontiguousarray([r["low"] for r in rates], dtype=np.float32)
tv = np.ascontiguousarray([r["tick_volume"] for r in rates], dtype=np.float32)

# H4 EMA200 direction aligned to each H1 bar (no lookahead).
t4 = np.array([r["time"] for r in r4], dtype=np.int64)
c4 = np.array([r["close"] for r in r4], dtype=np.float64)
a4 = 2.0 / 201.0
e4 = np.empty_like(c4)
e4[0] = c4[0]
for i in range(1, len(c4)):
    e4[i] = a4 * c4[i] + (1 - a4) * e4[i-1]
dir4 = np.where(c4 > e4, 1.0, -1.0)
j4 = np.searchsorted(t4, t1, side="right") - 1
h4dir = np.where(j4 >= 0, dir4[np.maximum(j4, 0)], 0.0).astype(np.float32)


def wilder(arr, p):
    out = np.zeros(len(arr), dtype=np.float64)
    if len(arr) == 0:
        return out
    out[0] = arr[0]
    for i in range(1, len(arr)):
        out[i] = out[i-1] + (arr[i] - out[i-1]) / p
    return out


n0 = len(cl)
trn = np.zeros(n0)
pdm = np.zeros(n0)
mdm = np.zeros(n0)
for i in range(1, n0):
    trn[i] = max(hi[i]-lo[i], abs(hi[i]-cl[i-1]), abs(lo[i]-cl[i-1]))
    up, dn = hi[i]-hi[i-1], lo[i-1]-lo[i]
    pdm[i] = up if (up > dn and up > 0) else 0.0
    mdm[i] = dn if (dn > up and dn > 0) else 0.0
atrw = wilder(trn, 14)
pdi = 100 * wilder(pdm, 14) / np.maximum(atrw, 1e-9)
mdi = 100 * wilder(mdm, 14) / np.maximum(atrw, 1e-9)
dx = 100 * np.abs(pdi - mdi) / np.maximum(pdi + mdi, 1e-9)
adx = wilder(dx, 14).astype(np.float32)
c = torch.tensor(cl, dtype=torch.float32, device=dev)
h = torch.tensor(hi, dtype=torch.float32, device=dev)
l = torch.tensor(lo, dtype=torch.float32, device=dev)
v = torch.tensor(tv, dtype=torch.float32, device=dev)
h4t = torch.tensor(h4dir, dtype=torch.float32, device=dev)
adxt = torch.tensor(adx, dtype=torch.float32, device=dev)
xx = c.view(1, 1, n)
print("Bars on GPU:", n)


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

# Market structure feature, same confirmed-swing logic as I02/I04 (CPU).
sh_i, sh_p, sl_i, sl_p, order = [], [], [], [], []
for i in range(3, n - 5):
    is_hi, is_lo = True, True
    for j in range(i - 3, i + 4):
        if j == i:
            continue
        if hi[j] >= hi[i]:
            is_hi = False
        if lo[j] <= lo[i]:
            is_lo = False
        if not is_hi and not is_lo:
            break
    if hi[i] - lo[i] < 20.0 * 0.001:
        continue
    typ, price = (1, hi[i]) if is_hi else ((-1, lo[i]) if is_lo else (0, 0))
    if typ == 0:
        continue
    if order and order[-1] == typ:
        ap, ai = (sh_p, sh_i) if typ == 1 else (sl_p, sl_i)
        if (typ == 1 and price <= ap[-1]) or (typ == -1 and price >= ap[-1]):
            continue
        ap[-1], ai[-1] = price, i
        continue
    if typ == 1:
        sh_i.append(i); sh_p.append(price)
    else:
        sl_i.append(i); sl_p.append(price)
    order.append(typ)
struct = np.full(n, 50.0, dtype=np.float32)
ph = pl = 0
for b in range(n):
    while ph < len(sh_i) and sh_i[ph] + 3 <= b:
        ph += 1
    while pl < len(sl_i) and sl_i[pl] + 3 <= b:
        pl += 1
    if ph >= 2 and pl >= 2:
        if sh_p[ph-1] > sh_p[ph-2] and sl_p[pl-1] > sl_p[pl-2]:
            struct[b] = 100.0
        elif sh_p[ph-1] < sh_p[ph-2] and sl_p[pl-1] < sl_p[pl-2]:
            struct[b] = 0.0
struct_t = torch.tensor(struct, dtype=torch.float32, device=dev)
print("Swings: high", len(sh_i), "low", len(sl_i))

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
fwd_price[:n - FORWARD] = c[FORWARD:] - c[:n - FORWARD]
R_all = fwd_price / atr          # forward move in ATR units (scale-free)
target = torch.tanh(R_all / 4.0)
valid = torch.zeros(n, dtype=torch.bool, device=dev)
valid[WARM:n - FORWARD] = True
valid &= torch.isfinite(R_all) & torch.isfinite(target)

X = features[valid]
y = target[valid].unsqueeze(1)
R = R_all[valid]
split = int(X.shape[0] * 0.8)
Xtr, ytr, Rtr = X[:split], y[:split], R[:split]
Xte, yte, Rte = X[split:], y[split:], R[split:]
print("Train", Xtr.shape[0], "Test", Xte.shape[0])

model = nn.Sequential(nn.Linear(10, HIDDEN), nn.Tanh(), nn.Linear(HIDDEN, 1), nn.Tanh()).to(dev)
opt = torch.optim.Adam(model.parameters(), lr=0.005, weight_decay=1e-3)
for epoch in range(1, 401):
    opt.zero_grad()
    pred = model(Xtr)
    loss = F.mse_loss(pred, ytr)
    loss.backward()
    opt.step()
    if epoch % 200 == 0:
        print("epoch", epoch, "loss", round(float(loss.detach()), 6))

with torch.no_grad():
    ptr = model(Xtr).squeeze()
    pte = model(Xte).squeeze()

corr = torch.corrcoef(torch.stack([pte, yte.squeeze()]))[0, 1].item()
acc = float(((pte > 0) == (Rte > 0)).float().mean())
print("Test corr %.4f directional accuracy %.4f" % (corr, acc))


def strat_stats(pred, ret, th):
    long = pred > th
    short = pred < -th
    trade = long | short
    cnt = int(trade.sum())
    if cnt < 50:
        return 0.0, 0.0, cnt
    r = torch.where(long, ret, torch.where(short, -ret, torch.zeros_like(ret)))[trade]
    mean = float(r.mean())
    sd = float(r.std(unbiased=False))
    sharpe = mean / sd if sd > 0 else 0.0
    pf = float(torch.clamp(r, min=0).sum()) / max(float(torch.clamp(-r, min=0).sum()), 1e-9)
    return sharpe, pf, cnt


best_th, best_sharpe = 0.0, -1e9
for th in np.arange(0.05, 0.36, 0.025):
    sr, pf, cnt = strat_stats(ptr, Rtr, float(th))
    if cnt >= 50 and sr > best_sharpe:
        best_sharpe, best_th = sr, float(th)
te_sharpe, te_pf, te_cnt = strat_stats(pte, Rte, best_th)
print("Threshold %.2f (train sharpe %.4f) | test sharpe %.4f pf %.3f trades %d" %
      (best_th, best_sharpe, te_sharpe, te_pf, te_cnt))

w1 = model[0].weight.detach().cpu().numpy()   # [16,8]
b1 = model[0].bias.detach().cpu().numpy()
w2 = model[2].weight.detach().cpu().numpy()[0]  # [16]
b2 = float(model[2].bias.detach().cpu().numpy()[0])

with open(CSV_PATH, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["architecture", "threshold", "test_corr", "test_accuracy", "test_sharpe",
                "test_pf", "test_trades", "source"])
    w.writerow(["10-%d-1" % HIDDEN, round(best_th, 2), round(corr, 4), round(acc, 4), round(te_sharpe, 4),
                round(te_pf, 4), te_cnt, "cuda_torch_mlp_xauusd_h1"])

rows1 = []
for j in range(10):
    vals = ",".join("%.8f" % w1[k, j] for k in range(HIDDEN))
    rows1.append("   {%s}" % vals)
b1s = ",".join("%.8f" % x for x in b1)
w2s = ",".join("%.8f" % x for x in w2)
mqh = """// Generated by scripts/train_i06.py - do not edit by hand.
#ifndef __EA2027_I06_MODEL_MQH__
#define __EA2027_I06_MODEL_MQH__
#define I06_THRESHOLD %.2f
#define I06_TEST_CORR %.4f
#define I06_TEST_ACC %.4f
#define I06_TEST_SHARPE %.4f
#define I06_TEST_PF %.4f
static const double I06_W1[10][%d] = {
%s
};
static const double I06_B1[%d] = {%s};
static const double I06_W2[%d] = {%s};
static const double I06_B2 = %.8f;
#endif // __EA2027_I06_MODEL_MQH__
""" % (best_th, corr, acc, te_sharpe, te_pf, HIDDEN, ",\n".join(rows1),
       HIDDEN, b1s, HIDDEN, w2s, b2)
with open(MQH_PATH, "w", encoding="ascii", newline="\n") as f:
    f.write(mqh)

print("Written:", CSV_PATH)
print("Written:", MQH_PATH)
