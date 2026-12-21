"""EA2027-G33 GPU SOM trainer (runs on node55, RTX4060/CUDA).

COMPUTE SLICE:
  node55 -> train an 8x8 Self-Organizing Map on XAUUSD M15 features, export
            compile-time MQL5 codebook (no EA runtime file IO)
  node156 -> authoritative MT5 backtests of topology-aware Q-learning EA

The SOM is a topology-preserving state representation: nearby map cells
represent similar market states. The EA's Q feedback diffuses to neighbouring
cells, giving smooth generalisation instead of G28's hard 8-state assignment.

Features (6), computed identically in MQL5 from CLOSED bars:
  0: (close[1]-close[5])/ATR14
  1: (close[1]-close[13])/ATR14
  2: (close[1]-close[25])/ATR14
  3: ATR%/EMA50(ATR%) - 1
  4: (close[1]-EMA20)/ATR14
  5: (close[1]-EMA50)/ATR14

Usage:
  python gpu_train_g33_som.py --csv <xau_m15.csv> \
      --out <src/Include/EA2027/G33SomCodebook.mqh> --config <config/g33_som.csv>
"""
import argparse
import csv
import os

import numpy as np
import torch

P = argparse.ArgumentParser()
P.add_argument('--csv', required=True)
P.add_argument('--out', required=True)
P.add_argument('--config', required=True)
P.add_argument('--GRID', type=int, default=8)
P.add_argument('--EPOCHS', type=int, default=30)
P.add_argument('--BATCH', type=int, default=4096)
P.add_argument('--PERIOD', type=int, default=14)
P.add_argument('--WARM', type=int, default=350)
P.add_argument('--FWD', type=int, default=24)
P.add_argument('--SPLIT', type=float, default=0.70)
P.add_argument('--SEED', type=int, default=20271272)
A = P.parse_args()

if not torch.cuda.is_available():
    raise RuntimeError('G33 SOM trainer requires CUDA GPU (node55)')
dev = torch.device('cuda')
torch.cuda.init()
torch.manual_seed(A.SEED)
print('GPU:', torch.cuda.get_device_name(0), flush=True)

raw = np.loadtxt(A.csv, delimiter=',', skiprows=1, dtype=np.float64)
close, high, low = raw[:, 4], raw[:, 2], raw[:, 3]
n = len(close)

# Wilder ATR with SMA seed (matches MetaTrader iATR)
tr = np.empty(n, dtype=np.float64)
tr[0] = high[0] - low[0]
for i in range(1, n):
    tr[i] = max(high[i] - low[i], abs(high[i] - close[i - 1]), abs(low[i] - close[i - 1]))
atr = np.zeros(n, dtype=np.float64)
atr[A.PERIOD - 1] = tr[1:A.PERIOD].mean()
for i in range(A.PERIOD, n):
    atr[i] = atr[i - 1] + (tr[i] - atr[i - 1]) / A.PERIOD


def ema_sma_seed(x, period):
    """MetaTrader iMA MODE_EMA: SMA seed at index period-1, then recursive."""
    out = np.zeros(len(x), dtype=np.float64)
    out[period - 1] = x[:period].mean()
    alpha = 2.0 / (period + 1.0)
    for i in range(period, len(x)):
        out[i] = out[i - 1] + alpha * (x[i] - out[i - 1])
    return out


ema20 = ema_sma_seed(close, 20)
ema50 = ema_sma_seed(close, 50)
atrpct = atr / np.maximum(close, 1e-9)
ema_atrpct = ema_sma_seed(atrpct, 50)

F = np.zeros((n, 6), dtype=np.float64)
F[:, 0] = (close - np.roll(close, 4)) / np.maximum(atr, 1e-9)
F[:, 1] = (close - np.roll(close, 12)) / np.maximum(atr, 1e-9)
F[:, 2] = (close - np.roll(close, 24)) / np.maximum(atr, 1e-9)
F[:, 3] = atrpct / np.maximum(ema_atrpct, 1e-9) - 1.0
F[:, 4] = (close - ema20) / np.maximum(atr, 1e-9)
F[:, 5] = (close - ema50) / np.maximum(atr, 1e-9)

idx = np.arange(A.WARM, n - A.FWD - 1)
X = F[idx]
Y = (close[idx + A.FWD] - close[idx]) / np.maximum(atr[idx], 1e-9)
Y = np.clip(Y, -8.0, 8.0)
split_at = int(len(idx) * A.SPLIT)
mean = X[:split_at].mean(axis=0)
std = X[:split_at].std(axis=0)
std[std < 1e-9] = 1e-9
Xt = torch.from_numpy(((X - mean) / std).astype(np.float32)).to(dev)
Yt = torch.from_numpy(Y.astype(np.float32)).to(dev)
print('samples:', len(X), '| train:', split_at, '| test:', len(X) - split_at, flush=True)
print('feature mean:', np.round(mean, 4).tolist(), flush=True)
print('feature std :', np.round(std, 4).tolist(), flush=True)

G = A.GRID
K = G * G
# grid coordinates for every cell
rc = torch.tensor([[r, c] for r in range(G) for c in range(G)],
                  dtype=torch.float32, device=dev)
# initialise codebook on actual training samples (deterministic)
init_ids = torch.linspace(0, split_at - 1, K, dtype=torch.long, device=dev)
W = Xt[init_ids].clone() + torch.randn((K, 6), device=dev) * 0.02

for ep in range(A.EPOCHS):
    sigma = 3.0 * (0.4 / 3.0) ** (ep / max(1, A.EPOCHS - 1))
    lr = 0.30 * (0.04 / 0.30) ** (ep / max(1, A.EPOCHS - 1))
    perm = torch.randperm(split_at, device=dev)
    for start in range(0, split_at, A.BATCH):
        ids = perm[start:start + A.BATCH]
        xb = Xt[ids]
        d2 = ((xb.unsqueeze(1) - W.unsqueeze(0)) ** 2).sum(dim=2)   # (B,K)
        bmu = d2.argmin(dim=1)
        bd = ((rc[bmu].unsqueeze(1) - rc.unsqueeze(0)) ** 2).sum(dim=2)
        nb = torch.exp(-bd / (2.0 * sigma * sigma))                  # (B,K)
        diff = xb.unsqueeze(1) - W.unsqueeze(0)
        delta = (nb.unsqueeze(2) * lr * diff).sum(dim=0)
        W += delta / max(1, len(ids))
    if ep % 10 == 0 or ep == A.EPOCHS - 1:
        with torch.no_grad():
            dd = ((Xt[split_at:] - W.unsqueeze(0)) ** 2) if False else None
        print('epoch', ep, 'sigma', round(sigma, 3), 'lr', round(lr, 4), flush=True)

# ---- strict OOS diagnostics ----
with torch.no_grad():
    dtest = ((Xt[split_at:].unsqueeze(1) - W.unsqueeze(0)) ** 2).sum(dim=2)
    bmu_test = dtest.argmin(dim=1)
    qerr = float(dtest.min(dim=1).values.mean().sqrt().item())
    y_test = Yt[split_at:]
    # direction predictability of map cells: mean |mean return| per cell
    cell_mean = torch.zeros(K, device=dev)
    cell_cnt = torch.zeros(K, device=dev)
    cell_mean.index_add_(0, bmu_test, y_test)
    cell_cnt.index_add_(0, bmu_test, torch.ones_like(y_test))
    keep = cell_cnt > 30
    sep = float((cell_mean[keep] / cell_cnt[keep]).abs().mean().item())
print('OOS quantization error:', round(qerr, 4),
      '| mean |cell return| (states):', round(sep, 4), flush=True)

# ---- embedded MQL5 header ----
os.makedirs(os.path.dirname(os.path.abspath(A.out)), exist_ok=True)
Wn = W.cpu().numpy().astype(np.float64)
with open(A.out, 'w', encoding='utf-8') as f:
    f.write('// Generated by scripts/gpu_train_g33_som.py on node55 - do not edit by hand.\n')
    f.write('#ifndef EA2027_G33_SOM_CODEBOOK_MQH\n#define EA2027_G33_SOM_CODEBOOK_MQH\n')
    f.write('#define G33_SOM_GRID %d\n#define G33_SOM_N %d\n#define G33_SOM_DIM 6\n' % (G, K))
    f.write('static const double G33_SOM_MEAN[6] = {%s};\n' % ','.join('%.8f' % v for v in mean))
    f.write('static const double G33_SOM_STD[6] = {%s};\n' % ','.join('%.8f' % v for v in std))
    f.write('static const double G33_SOM_W[G33_SOM_N][G33_SOM_DIM] = {\n')
    for row in Wn:
        f.write('   {' + ','.join('%.6f' % float(v) for v in row) + '},\n')
    f.write('};\n#endif\n')
print('header written:', A.out, flush=True)

os.makedirs(os.path.dirname(os.path.abspath(A.config)), exist_ok=True)
with open(A.config, 'w', newline='', encoding='utf-8') as f:
    wr = csv.writer(f)
    wr.writerow(['key', 'value'])
    for k, v in [('grid', G), ('cells', K), ('epochs', A.EPOCHS),
                 ('oos_quant_err', '%.6f' % qerr),
                 ('oos_cell_return', '%.6f' % sep), ('samples', len(X))]:
        wr.writerow([k, v])
print('config written:', A.config, flush=True)
