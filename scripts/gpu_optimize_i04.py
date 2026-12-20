"""GPU/CUDA weight search for EA2027-I04 MultiFactor Confluence.

Four factor scores are built from real XAUUSD H1 history:
  trend, momentum, market structure, mean-reversion.
The GPU then evaluates hundreds of weight vectors x entry thresholds in
one batched matrix reduction and writes the winner into an MQL5 header.

Outputs:
  config/i04_params.csv
  src/Include/EA2027/I04Weights.mqh
"""
import csv
import datetime
import os

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn.functional as F

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i04_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I04Weights.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)
FORWARD = 5
SWING_L, SWING_R, SWING_MIN_PTS = 3, 3, 20.0
THRESHOLDS = [60.0, 65.0, 70.0, 75.0, 80.0]

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I04 optimizer")
dev = torch.device("cuda")
torch.manual_seed(20261221)
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
si = mt5.symbol_info(SYMBOL)
point = float(si.point) if si is not None and si.point > 0 else 0.001
mt5.shutdown()
if rates is None or len(rates) < 5000:
    raise RuntimeError("Not enough XAUUSD H1 history")

n = len(rates)
hi = np.ascontiguousarray([r["high"] for r in rates], dtype=np.float32)
lo = np.ascontiguousarray([r["low"] for r in rates], dtype=np.float32)
cl = np.ascontiguousarray([r["close"] for r in rates], dtype=np.float32)
x = torch.tensor(cl, dtype=torch.float32, device=dev)
xh = torch.tensor(hi, dtype=torch.float32, device=dev)
xl = torch.tensor(lo, dtype=torch.float32, device=dev)
xx = x.view(1, 1, n)
print("Bars on GPU:", n, "| point:", point)


def ema_series(s, period):
    a = 2.0 / (period + 1.0)
    length = min(600, max(period * 6, 64))
    k = torch.exp(torch.arange(length, dtype=torch.float32, device=dev) * np.log1p(-a)) * a
    return F.conv1d(s.view(1, 1, n), k.flip(0).view(1, 1, length), padding=length - 1).view(-1)[:n]


def rolling_mean(s, period):
    k = torch.ones(1, 1, period, dtype=torch.float32, device=dev) / period
    return F.conv1d(s.view(1, 1, n), k, padding=period - 1).view(-1)[:n]


def rolling_std(s, period):
    m = rolling_mean(s, period)
    m2 = rolling_mean(s * s, period)
    return torch.sqrt(torch.clamp(m2 - m * m, min=1e-8))


ema20, ema50 = ema_series(x, 20), ema_series(x, 50)
prev = torch.cat([x[:1], x[:-1]])
tr = torch.maximum(xh - xl, torch.maximum(torch.abs(xh - prev), torch.abs(xl - prev)))
atr = rolling_mean(tr, 14).clamp(min=1e-6)
sd20 = rolling_std(x, 20).clamp(min=1e-6)

trend = 50.0 + 50.0 * torch.tanh((0.5 * (x - ema50) + 0.5 * (ema20 - ema50)) / (2.0 * atr))
mom_shift = torch.cat([torch.zeros(10, dtype=torch.float32, device=dev), x[:n - 10]])
momentum = 50.0 + 50.0 * torch.tanh((x - mom_shift) / (3.0 * atr))
reversion = 50.0 - 50.0 * torch.tanh(((x - ema20) / sd20) / 2.0)

# Structure factor: same confirmed-swing logic as EA2027-I02, computed on CPU.
sh_i, sh_p, sl_i, sl_p, order = [], [], [], [], []
for i in range(SWING_L, n - 2 - SWING_R):
    is_hi, is_lo = True, True
    for j in range(i - SWING_L, i + SWING_R + 1):
        if j == i:
            continue
        if hi[j] >= hi[i]:
            is_hi = False
        if lo[j] <= lo[i]:
            is_lo = False
        if not is_hi and not is_lo:
            break
    if hi[i] - lo[i] < SWING_MIN_PTS * point:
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

structure = np.full(n, 50.0, dtype=np.float32)
ph = pl = 0
for b in range(SWING_L + SWING_R + 2, n):
    while ph < len(sh_i) and sh_i[ph] + SWING_R <= b:
        ph += 1
    while pl < len(sl_i) and sl_i[pl] + SWING_R <= b:
        pl += 1
    if ph >= 2 and pl >= 2:
        if sh_p[ph-1] > sh_p[ph-2] and sl_p[pl-1] > sl_p[pl-2]:
            structure[b] = 100.0
        elif sh_p[ph-1] < sh_p[ph-2] and sl_p[pl-1] < sl_p[pl-2]:
            structure[b] = 0.0
print("Swings: high", len(sh_i), "low", len(sl_i))

struct_t = torch.tensor(structure, dtype=torch.float32, device=dev)
factors = torch.stack([trend, momentum, struct_t, reversion], dim=1)  # [n,4]

fwd = torch.full((n,), float("nan"), dtype=torch.float32, device=dev)
fwd[:n - FORWARD] = x[FORWARD:] / x[:n - FORWARD] - 1.0
warm = 200
valid = torch.zeros(n, dtype=torch.bool, device=dev)
valid[warm:n - FORWARD] = True
valid &= torch.isfinite(fwd)

# 256 random Dirichlet weights + 4 one-hot vectors + 1 equal-weight vector.
dirichlet = torch.distributions.Dirichlet(torch.ones(4, device=dev) * 1.5).sample((256,))
onehot = torch.eye(4, device=dev)
equal = torch.ones(1, 4, device=dev) / 4.0
W = torch.cat([dirichlet, onehot, equal], dim=0).t().contiguous()  # [4,C]
C = W.shape[1]
scores = factors @ W  # [n,C]
print("GPU combos:", C * len(THRESHOLDS))

results = []
fv = fwd[:, None]
vv = valid[:, None]
for th in THRESHOLDS:
    long_sig = scores >= th
    short_sig = scores <= (100.0 - th)
    trade = (long_sig | short_sig) & vv
    ret = torch.where(long_sig, fv, torch.where(short_sig, -fv, torch.zeros_like(fv)))
    ret = ret * trade
    cnt = trade.sum(dim=0)
    cntf = cnt.clamp(min=1).float()
    s1 = ret.sum(dim=0)
    s2 = (ret * ret).sum(dim=0)
    mean = s1 / cntf
    var = torch.clamp(s2 / cntf - mean * mean, min=1e-12)
    sharpe = mean / torch.sqrt(var)
    pf = torch.clamp(ret, min=0).sum(dim=0) / torch.clamp(-ret, min=0).sum(dim=0).clamp(min=1e-9)
    for j in range(C):
        c = int(cnt[j])
        if c < 80:
            continue
        results.append((float(W[0, j]), float(W[1, j]), float(W[2, j]), float(W[3, j]),
                        th, float(sharpe[j]), float(pf[j]), c))

if not results:
    raise RuntimeError("No valid combo")

eligible = [r for r in results if r[6] > 1.0 and r[7] >= 150]
pool = eligible if eligible else results
pool.sort(key=lambda r: (r[5], r[6]), reverse=True)

print("\nTop 10 (w0 trend, w1 mom, w2 struct, w3 rev, th, sharpe, pf, trades):")
for r in pool[:10]:
    print("  w=(%.3f,%.3f,%.3f,%.3f) th=%.1f sharpe=%.4f pf=%.3f n=%d" % r)

best = pool[0]
print("\nBest: w=(%.3f,%.3f,%.3f,%.3f) th=%.1f | sharpe=%.4f pf=%.3f trades=%d" % best)

with open(CSV_PATH, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["w_trend", "w_momentum", "w_structure", "w_reversion", "threshold",
                "sharpe", "pf", "trades", "source"])
    w.writerow([round(best[0], 4), round(best[1], 4), round(best[2], 4), round(best[3], 4),
                best[4], round(best[5], 4), round(best[6], 4), best[7],
                "cuda_torch_multifactor_h1_xauusd"])

mqh = """// Generated by scripts/gpu_optimize_i04.py - do not edit by hand.
#ifndef __EA2027_I04_WEIGHTS_MQH__
#define __EA2027_I04_WEIGHTS_MQH__
#define I04_W_TREND %.4f
#define I04_W_MOMENTUM %.4f
#define I04_W_STRUCTURE %.4f
#define I04_W_REVERSION %.4f
#define I04_THRESHOLD %.1f
#define I04_SHARPE %.4f
#define I04_PF %.4f
#define I04_TRADES %d
#endif // __EA2027_I04_WEIGHTS_MQH__
""" % best
with open(MQH_PATH, "w", encoding="ascii", newline="\n") as f:
    f.write(mqh)

print("Written:", CSV_PATH)
print("Written:", MQH_PATH)
