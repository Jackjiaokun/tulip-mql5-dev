"""CUDA training for EA2027-I08 Markov Regime Compass.

New technique vs I01-I07: a Kalman filter (linear state-space model) extracts
a noise-reduced price and trend slope, and a Gaussian Hidden Markov Model
identifies latent market regimes (bear / range / bull). HMM parameters are
trained on GPU with a differentiable log-space forward algorithm, then
exported as MQL5 static arrays so the indicator runs entirely on the terminal.

Outputs:
  config/i08_params.csv
  src/Include/EA2027/I08HMM.mqh
"""
import csv
import datetime
import os

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn.functional as F

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i08_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I08HMM.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

# Kalman constant-velocity model constants (shared with MQL5 via the .mqh).
KAL_QP = 0.5
KAL_QV = 0.05
KAL_R = 4.0
CHUNK = 256
EPOCHS = 300
LR = 0.02

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I08 training")
dev = torch.device("cuda")
torch.manual_seed(20261221)
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
mt5.shutdown()
if rates is None or len(rates) < 5000:
    raise RuntimeError("Not enough XAUUSD H1 history")

n = len(rates)
cl = np.ascontiguousarray([r["close"] for r in rates], dtype=np.float64)
hi = np.ascontiguousarray([r["high"] for r in rates], dtype=np.float64)
lo = np.ascontiguousarray([r["low"] for r in rates], dtype=np.float64)

# True range (simple, not Wilder) and simple ATR windows, identical in MQL5.
tr = np.maximum(hi - lo, np.maximum(np.abs(hi - np.roll(cl, 1)), np.abs(lo - np.roll(cl, 1))))
tr[0] = hi[0] - lo[0]
cs = np.concatenate(([0.0], np.cumsum(tr)))
atr14 = np.zeros(n, dtype=np.float64)
atr50 = np.zeros(n, dtype=np.float64)
atr14[13:] = (cs[14:] - cs[:-14]) / 14.0
atr50[49:] = (cs[50:] - cs[:-50]) / 50.0

# Kalman filter: state [price, velocity], F=[[1,1],[0,1]], H=[1,0].
kp = np.zeros(n, dtype=np.float64)
kv = np.zeros(n, dtype=np.float64)
p = cl[0]
v = 0.0
P00, P01, P11 = 10.0, 0.0, 1.0
for i in range(n):
    pp = p + v
    P00p = P00 + 2.0 * P01 + P11 + KAL_QP
    P01p = P01 + P11
    P11p = P11 + KAL_QV
    inn = cl[i] - pp
    s = P00p + KAL_R
    k0 = P00p / s
    k1 = P01p / s
    p = pp + k0 * inn
    v = v + k1 * inn
    P00 = P00p - k0 * P00p
    P01 = P01p - k0 * P01p
    P11 = P11p - k1 * P01p
    kp[i] = p
    kv[i] = v

# Observation vector: momentum, volatility regime, Kalman slope.
with np.errstate(divide="ignore", invalid="ignore"):
    mom = np.tanh((cl - np.roll(cl, 5)) / (2.5 * atr14))
    vol = np.tanh(atr14 / atr50 - 1.0)
    slope = np.tanh(kv / (1.5 * atr14))
X = np.stack([mom, vol, slope], axis=1).astype(np.float32)
valid = np.arange(n) >= 60
valid &= np.isfinite(X).all(axis=1)
X = X[valid]
ret_fwd = np.zeros(n, dtype=np.float64)
ret_fwd[:n - 20] = cl[20:] / cl[:n - 20] - 1.0
Rtr = ret_fwd[valid]
print("samples:", len(X), "bars:", n)

Xt = torch.from_numpy(X).to(dev)


def softmax(x, dim):
    return torch.softmax(x, dim=dim)


log_pi = torch.zeros(3, dtype=torch.float32, device=dev, requires_grad=True)
log_A = torch.tensor([[2.0, 0.0, 0.0], [0.0, 2.0, 0.0], [0.0, 0.0, 2.0]],
                     dtype=torch.float32, device=dev, requires_grad=True)
mu = torch.tensor([[-0.25, 0.0, -0.20], [0.0, 0.0, 0.0], [0.25, 0.0, 0.20]],
                  dtype=torch.float32, device=dev, requires_grad=True)
log_sigma = torch.tensor(np.log(0.30) * np.ones((3, 3), dtype=np.float32),
                         dtype=torch.float32, device=dev, requires_grad=True)

params = [log_pi, log_A, mu, log_sigma]
opt = torch.optim.Adam(params, lr=LR)

nc = len(Xt) // CHUNK
Xc = Xt[:nc * CHUNK].view(nc, CHUNK, 3)
print("training chunks:", nc, "chunk length:", CHUNK)

best = 1e18
for epoch in range(1, EPOCHS + 1):
    pi = softmax(log_pi, 0)
    A = softmax(log_A, 1)
    sigma = torch.exp(log_sigma)
    logb = -0.5 * ((Xc[:, :, None, :] - mu[None, None, :, :]) / sigma[None, None, :, :]) ** 2
    logb = (logb - torch.log(sigma[None, None, :, :])).sum(-1)  # [nc,T,K]
    la = torch.log(pi.clamp_min(1e-12))[None, :] + logb[:, 0, :]
    logA = torch.log(A.clamp_min(1e-12))
    for t in range(1, CHUNK):
        la = torch.logsumexp(la[:, :, None] + logA[None, :, :], dim=1) + logb[:, t, :]
    ll = torch.logsumexp(la, dim=1).sum()
    loss = -ll / (nc * CHUNK)
    opt.zero_grad()
    loss.backward()
    opt.step()
    if epoch % 50 == 0:
        print("epoch", epoch, "nll", round(float(loss.detach()), 5))
    if float(loss.detach()) < best:
        best = float(loss.detach())

with torch.no_grad():
    pi_np = softmax(log_pi, 0).cpu().numpy()
    A_np = softmax(log_A, 1).cpu().numpy()
    mu_np = mu.cpu().numpy()
    sigma_np = torch.exp(log_sigma).cpu().numpy()

# Order states by momentum mean: 0=bear, 1=range, 2=bull.
order = np.argsort(mu_np[:, 0])
pi_np = pi_np[order]
A_np = A_np[np.ix_(order, order)]
mu_np = mu_np[order]
sigma_np = sigma_np[order]
print("state order:", order.tolist())

# Full-sequence forward filtering for validation (probability space, normalized).
def filter_probs(x, pi, A, mu, sig):
    T = len(x)
    out = np.zeros((T, 3), dtype=np.float64)
    b = np.exp(-0.5 * ((x[:, None, :] - mu[None, :, :]) / sig[None, :, :]) ** 2) / sig[None, :, :]
    b = b.prod(axis=2)  # [T,K] likelihood per state
    al = pi * b[0]
    al /= al.sum()
    out[0] = al
    for t in range(1, T):
        nx = al @ A * b[t]
        nx /= nx.sum()
        al = nx
        out[t] = al
    return out


probs = filter_probs(X, pi_np, A_np, mu_np, sigma_np)
state = probs.argmax(axis=1)
print("state share bear/range/bull:", [round(float((state == k).mean()), 4) for k in range(3)])
print("transition matrix:")
for row in A_np:
    print("   ", [round(float(v), 4) for v in row])

split = int(len(X) * 0.8)
te_state = state[split:]
te_ret = Rtr[split:]
means = [float(te_ret[te_state == k].mean()) if np.any(te_state == k) else 0.0 for k in range(3)]
print("test forward 20-bar mean return by state:", [round(m, 5) for m in means])

# Signal stats: state entry with probability confirmation, no lookahead.
p_up, p_dn = probs[:, 2], probs[:, 0]
prev = np.roll(state, 1)
prev[0] = state[0]
buy = (state == 2) & (prev != 2) & (p_up >= 0.55) & (p_up > p_dn * 1.3)
sell = (state == 0) & (prev != 0) & (p_dn >= 0.55) & (p_dn > p_up * 1.3)
print("signals buy/sell:", int(buy.sum()), int(sell.sum()))

# Write CSV.
with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["field", "value"])
    w.writerow(["model", "3-state Gaussian HMM + Kalman(1,1) constant velocity"])
    w.writerow(["train_nll", round(best, 6)])
    w.writerow(["samples", len(X)])
    w.writerow(["state_share_bear", round(float((state == 0).mean()), 4)])
    w.writerow(["state_share_range", round(float((state == 1).mean()), 4)])
    w.writerow(["state_share_bull", round(float((state == 2).mean()), 4)])
    w.writerow(["test_mean_ret_bear", round(means[0], 5)])
    w.writerow(["test_mean_ret_range", round(means[1], 5)])
    w.writerow(["test_mean_ret_bull", round(means[2], 5)])
    w.writerow(["signal_buy", int(buy.sum())])
    w.writerow(["signal_sell", int(sell.sum())])
    w.writerow(["threshold", 0.55])

# Write MQL5 header.
def fv(x):
    return "%.10g" % float(x)


lines = []
lines.append("// Generated by scripts/train_i08.py - do not edit by hand.")
lines.append("#ifndef EA2027_I08_HMM_MQH")
lines.append("#define EA2027_I08_HMM_MQH")
lines.append("static const double I08_PI[3] = { %s };" % ", ".join(fv(v) for v in pi_np))
lines.append("static const double I08_A[3][3] = {")
for row in A_np:
    lines.append("   { %s }," % ", ".join(fv(v) for v in row))
lines.append("};")
lines.append("static const double I08_MU[3][3] = {")
for row in mu_np:
    lines.append("   { %s }," % ", ".join(fv(v) for v in row))
lines.append("};")
lines.append("static const double I08_SIGMA[3][3] = {")
for row in sigma_np:
    lines.append("   { %s }," % ", ".join(fv(v) for v in row))
lines.append("};")
lines.append("static const double I08_KAL_QP = %s;" % fv(KAL_QP))
lines.append("static const double I08_KAL_QV = %s;" % fv(KAL_QV))
lines.append("static const double I08_KAL_R  = %s;" % fv(KAL_R))
lines.append("#endif")
with open(MQH_PATH, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")

print("wrote", CSV_PATH)
print("wrote", MQH_PATH)
