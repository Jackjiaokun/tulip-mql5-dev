"""EA2027-G34 GPU ESN (Echo State Network / Reservoir Computing) trainer.

COMPUTE SLICE:
  node55 (RTX4060/CUDA) -> train fixed random reservoir + closed-form ridge
                           readout, export compile-time MQL5 model header
  node156 (MT5 Trial5)  -> authoritative backtests of the G34 EA

BRAND-NEW vs G01-G33:
  G26-G33 all use hand-designed arm scores, Q tables, Bayesian posteriors,
  DTW pattern matching or a SOM codebook. G34 is the FIRST EA in this project
  whose signal source is a RECURRENT DYNAMICAL SYSTEM with a fixed random
  reservoir: h[t] = (1-leak)*h[t-1] + leak*tanh(W*h[t-1] + Win*x[t]).
  Only the linear readout is trained (ridge, closed form on GPU). No
  backprop, no ONNX, no runtime file IO.

Features (6), computed IDENTICALLY in MQL5 from CLOSED bars (same as G33):
  0: (close[1]-close[5])/ATR14
  1: (close[1]-close[13])/ATR14
  2: (close[1]-close[25])/ATR14
  3: ATR%/EMA50(ATR%) - 1
  4: (close[1]-EMA20)/ATR14
  5: (close[1]-EMA50)/ATR14
Normalisation reuses G33's train-split MEAN/STD verbatim so the MQL5 side
can read them from G33SomCodebook.mqh -> bitwise identical features.

Target: forward 24-bar return in ATR units, clipped [-8,8].

Usage:
  python gpu_train_g34_esn.py --csv <xau_m15.csv> \
      --out <src/Include/EA2027/G34EsnModel.mqh> --config <config/g34_esn.csv>
"""
import argparse
import numpy as np
import torch

P = argparse.ArgumentParser()
P.add_argument('--csv', required=True)
P.add_argument('--out', required=True)
P.add_argument('--config', required=True)
P.add_argument('--N', type=int, default=48)          # reservoir units
P.add_argument('--DENSITY', type=float, default=0.12)
P.add_argument('--SR', type=float, default=0.90)      # spectral radius
P.add_argument('--LEAK', type=float, default=0.30)
P.add_argument('--INSCALE', type=float, default=0.50)
P.add_argument('--RIDGE', type=float, default=1.0e-2)
P.add_argument('--PERIOD', type=int, default=14)
P.add_argument('--WARM', type=int, default=350)
P.add_argument('--FWD', type=int, default=24)
P.add_argument('--SPLIT', type=float, default=0.70)
P.add_argument('--SEED', type=int, default=20271280)
A = P.parse_args()

if not torch.cuda.is_available():
    raise RuntimeError('G34 ESN trainer requires CUDA GPU (node55)')
dev = torch.device('cuda')
torch.cuda.init()
torch.manual_seed(A.SEED)
np.random.seed(A.SEED)
print('GPU:', torch.cuda.get_device_name(0), flush=True)

# G33 train-split feature normalisation constants (verbatim, from codebook).
G33_MEAN = np.array([0.03494065, 0.10746909, 0.21130763,
                     -0.00107280, 0.08334133, 0.20196951], dtype=np.float64)
G33_STD = np.array([1.28255808, 2.15124556, 3.12092893,
                    0.24637307, 1.33277768, 2.22650895], dtype=np.float64)

raw = np.loadtxt(A.csv, delimiter=',', skiprows=1, dtype=np.float64)
close, high, low = raw[:, 4], raw[:, 2], raw[:, 3]
n = len(close)

# Wilder ATR with SMA seed (matches MetaTrader iATR) -- identical to G33 trainer.
tr = np.empty(n, dtype=np.float64)
tr[0] = high[0] - low[0]
for i in range(1, n):
    tr[i] = max(high[i] - low[i], abs(high[i] - close[i-1]), abs(low[i] - close[i-1]))
atr = np.zeros(n, dtype=np.float64)
atr[A.PERIOD-1] = tr[1:A.PERIOD].mean()
for i in range(A.PERIOD, n):
    atr[i] = atr[i-1] + (tr[i] - atr[i-1]) / A.PERIOD


def ema_sma_seed(x, period):
    out = np.zeros(len(x), dtype=np.float64)
    out[period-1] = x[:period].mean()
    alpha = 2.0 / (period + 1.0)
    for i in range(period, len(x)):
        out[i] = out[i-1] + alpha * (x[i] - out[i-1])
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
Xn = (F[idx] - G33_MEAN) / G33_STD                 # normalised features
Y = (close[idx + A.FWD] - close[idx]) / np.maximum(atr[idx], 1e-9)
Y = np.clip(Y, -8.0, 8.0)
m = len(Xn)
split1 = int(m * A.SPLIT)
split2 = int(m * 0.85)
print('samples:', m, '| train:', split1, '| valid:', split2-split1,
      '| test:', m-split2, flush=True)

# ---- Fixed random reservoir (echo state property: spectral radius < 1) ----
N = A.N
rng = np.random.RandomState(A.SEED)
Win = (rng.rand(N, 6) * 2.0 - 1.0) * A.INSCALE
Wr = (rng.rand(N, N) * 2.0 - 1.0)
mask = (rng.rand(N, N) < A.DENSITY).astype(np.float64)
Wr *= mask
np.fill_diagonal(Wr, 0.0)
# rescale to target spectral radius
eig = np.linalg.eigvals(Wr)
rho = float(np.max(np.abs(eig)))
if rho > 1e-12:
    Wr *= A.SR / rho
print('reservoir N=%d density=%.3f rho=%.4f leak=%.2f' %
      (N, A.DENSITY, A.SR, A.LEAK), flush=True)

# ---- Reservoir state recursion (numpy: no per-step GPU kernel overhead) ----
H = np.zeros((m, N), dtype=np.float64)
h = np.zeros(N, dtype=np.float64)
for t in range(m):
    s = Wr.dot(h) + Win.dot(Xn[t])
    h = (1.0 - A.LEAK) * h + A.LEAK * np.tanh(s)
    H[t] = h

# washout the first 200 reservoir steps
WO = 200
# ---- Closed-form ridge readout on GPU ----
Ht = torch.from_numpy(H[WO:split1].astype(np.float32)).to(dev)
Yt = torch.from_numpy(Y[WO:split1].astype(np.float32)).to(dev)
G = Ht.t().matmul(Ht) + A.RIDGE * torch.eye(N, device=dev)
b = Ht.t().matmul(Yt)
Wout_t = torch.linalg.solve(G, b)              # (N,)
Wout = Wout_t.cpu().numpy().astype(np.float64)
print('readout solved on GPU, |Wout|=%.4f' % float(np.linalg.norm(Wout)), flush=True)


def predict(lo, hi):
    z = H[lo:hi].dot(Wout)
    y = Y[lo:hi]
    corr = float(np.corrcoef(z, y)[0, 1]) if len(z) > 3 else 0.0
    hit = float(np.mean((z > 0) == (y > 0)))
    mse = float(np.mean((z - y) ** 2))
    return corr, hit, mse


tr_c, tr_h, tr_e = predict(WO, split1)
va_c, va_h, va_e = predict(split1, split2)
te_c, te_h, te_e = predict(split2, m)
print('TRAIN corr=%+.4f hit=%.4f mse=%.4f' % (tr_c, tr_h, tr_e), flush=True)
print('VALID corr=%+.4f hit=%.4f mse=%.4f' % (va_c, va_h, va_e), flush=True)
print('TEST  corr=%+.4f hit=%.4f mse=%.4f' % (te_c, te_h, te_e), flush=True)

# ---- Export compile-time MQL5 header ----
def fmt(x):
    return '%.8f' % x

with open(A.out, 'w', encoding='utf-8') as f:
    f.write('// Generated by scripts/gpu_train_g34_esn.py on node55 - do not edit.\n')
    f.write('// Echo State Network: fixed random reservoir + closed-form ridge readout.\n')
    f.write('#ifndef EA2027_G34_ESN_MODEL_MQH\n#define EA2027_G34_ESN_MODEL_MQH\n')
    f.write('#define G34_ESN_N %d\n' % N)
    f.write('#define G34_ESN_LEAK %.6f\n' % A.LEAK)
    f.write('static const double G34_ESN_WIN[G34_ESN_N][6] = {\n')
    for i in range(N):
        f.write('   {' + ','.join(fmt(v) for v in Win[i]) + '},\n')
    f.write('};\n')
    f.write('static const double G34_ESN_W[G34_ESN_N][G34_ESN_N] = {\n')
    for i in range(N):
        f.write('   {' + ','.join(fmt(v) for v in Wr[i]) + '},\n')
    f.write('};\n')
    f.write('static const double G34_ESN_WOUT[G34_ESN_N] = {\n   ')
    f.write(','.join(fmt(v) for v in Wout) + '\n};\n')
    f.write('#endif\n')

with open(A.config, 'w', encoding='utf-8') as f:
    f.write('key,value\n')
    for k, v in [('N', N), ('density', A.DENSITY), ('spectral_radius', A.SR),
                 ('leak', A.LEAK), ('input_scale', A.INSCALE), ('ridge', A.RIDGE),
                 ('seed', A.SEED), ('train_corr', tr_c), ('valid_corr', va_c),
                 ('test_corr', te_c), ('test_hit', te_h), ('test_mse', te_e),
                 ('test_corr_pct', '%.6f' % (100.0 * te_c))]:
        f.write('%s,%s\n' % (k, v))
print('WROTE', A.out, flush=True)
