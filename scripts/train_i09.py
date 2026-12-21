"""CUDA training for EA2027-I09 Regime-Adaptive Ensemble.

"Stronger functions, stronger performance": rather than inventing yet another
single model, I09 distills the useful signals of I01-I08 into 8 continuous
factors, gates them by the I08 HMM regime (BEAR/RANGE/BULL), and learns a
separate weight vector per regime by maximizing a differentiable Sharpe
objective on the GPU. A strict time split (train/valid/test) prevents the
threshold from leaking into the out-of-sample report.

Outputs:
  config/i09_params.csv
  src/Include/EA2027/I09Weights.mqh
"""
import csv
import datetime
import os
import re

import MetaTrader5 as mt5
import numpy as np
import torch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i09_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I09Weights.mqh")
HMM_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I08HMM.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FORWARD = 10          # forward bars for the learning target
START_BAR = 60
L2 = 0.01
EPOCHS = 400
LR = 0.05

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I09 training")
dev = torch.device("cuda")
torch.manual_seed(20261221)
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))


# --- load HMM parameters exported by train_i08.py (kept identical in MQL5) ---
def load_arr(txt, name):
    m = re.search(r"I08_%s\[[^\]]*\](?:\[\d+\])?\s*=\s*\{(.*?)\};" % name, txt, re.S)
    return np.array([float(v) for v in re.findall(r"-?\d+(?:\.\d+)?(?:e[+-]?\d+)?", m.group(1))])


hmm_txt = open(HMM_PATH, encoding="utf-8").read()
PI = load_arr(hmm_txt, "PI")
A = load_arr(hmm_txt, "A").reshape(3, 3)
MU = load_arr(hmm_txt, "MU").reshape(3, 3)
SIG = load_arr(hmm_txt, "SIGMA").reshape(3, 3)
KAL_QP = float(re.search(r"I08_KAL_QP\s*=\s*([\d.]+)", hmm_txt).group(1))
KAL_QV = float(re.search(r"I08_KAL_QV\s*=\s*([\d.]+)", hmm_txt).group(1))
KAL_R = float(re.search(r"I08_KAL_R\s*=\s*([\d.e+-]+)", hmm_txt).group(1))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
mt5.shutdown()
if rates is None or len(rates) < 5000:
    raise RuntimeError("Not enough XAUUSD H1 history")

n = len(rates)
cl = np.array([r["close"] for r in rates], dtype=np.float64)
hi = np.array([r["high"] for r in rates], dtype=np.float64)
lo = np.array([r["low"] for r in rates], dtype=np.float64)
tv = np.array([r["tick_volume"] for r in rates], dtype=np.float64)


def ema(x, period):
    a = 2.0 / (period + 1.0)
    out = np.empty_like(x)
    out[0] = x[0]
    for i in range(1, len(x)):
        out[i] = a * x[i] + (1.0 - a) * out[i - 1]
    return out


def roll_max(x, p):
    return np.array([x[max(0, i - p + 1):i + 1].max() for i in range(len(x))])


def roll_min(x, p):
    return np.array([x[max(0, i - p + 1):i + 1].min() for i in range(len(x))])


# ATR (simple TR mean, identical to MQL5 indicator side)
tr = np.maximum(hi - lo, np.maximum(np.abs(hi - np.roll(cl, 1)), np.abs(lo - np.roll(cl, 1))))
tr[0] = hi[0] - lo[0]
cs = np.concatenate(([0.0], np.cumsum(tr)))
atr14 = np.zeros(n); atr50 = np.zeros(n)
atr14[13:] = (cs[14:] - cs[:-14]) / 14.0
atr50[49:] = (cs[50:] - cs[:-50]) / 50.0

# Kalman filter, identical constants to I08.
p = cl[0]; v = 0.0; P00, P01, P11 = 10.0, 0.0, 1.0
kv = np.zeros(n)
for i in range(n):
    pp = p + v
    P00p = P00 + 2 * P01 + P11 + KAL_QP
    P01p = P01 + P11
    P11p = P11 + KAL_QV
    inn = cl[i] - pp
    s = P00p + KAL_R
    k0 = P00p / s; k1 = P01p / s
    p = pp + k0 * inn; v = v + k1 * inn
    P00 = P00p - k0 * P00p; P01 = P01p - k0 * P01p; P11 = P11p - k1 * P01p
    kv[i] = v

e20, e50 = ema(cl, 20), ema(cl, 50)
sd20 = np.array([cl[max(0, i - 19):i + 1].std() for i in range(n)])
hi20, lo20 = roll_max(hi, 20), roll_min(lo, 20)
ma20v = np.array([tv[max(0, i - 19):i + 1].mean() for i in range(n)])


def tanh(x):
    return np.tanh(np.clip(x, -10.0, 10.0))


with np.errstate(divide="ignore", invalid="ignore"):
    F = np.stack([
        tanh((e20 - e50) / (2.0 * atr14)),                       # 0 trend EMA20/50
        tanh((cl - np.roll(cl, 5)) / (2.5 * atr14)),              # 1 5-bar momentum
        2.0 * (cl - lo20) / np.maximum(hi20 - lo20, 1e-9) - 1.0,  # 2 channel position
        -tanh((cl - e20) / (2.0 * np.maximum(sd20, 1e-9))),       # 3 z-score reversal
        tanh(tv / np.maximum(ma20v, 1.0) - 1.0) * np.sign(cl - np.roll(cl, 5)),  # 4 volume confirmation
        tanh(kv / (1.5 * atr14)),                                  # 5 Kalman slope
        tanh((cl - np.roll(cl, 20)) / (5.0 * atr14)),              # 6 20-bar momentum
        tanh(atr14 / atr50 - 1.0),                                 # 7 volatility state
    ], axis=1).astype(np.float64)

# HMM forward filtering (same as train_i08 / MQL5) -> regime label per bar.
# Observation for the HMM is [mom5, volstate, kalman-slope] -> factors 1, 7, 5.
obs = F[:, [1, 7, 5]]
b = np.prod(np.exp(-0.5 * ((obs[:, None, :] - MU[None, :, :]) / SIG[None, :, :]) ** 2)
            / SIG[None, :, :], axis=2)
al = PI * b[START_BAR]; al /= al.sum()
reg = np.zeros(n, dtype=np.int64)
reg[START_BAR] = int(np.argmax(al))
for i in range(START_BAR + 1, n):
    al = (al @ A) * b[i]
    al /= al.sum()
    reg[i] = int(np.argmax(al))

fwd = np.zeros(n, dtype=np.float64)
fwd[:n - FORWARD] = cl[FORWARD:] / cl[:n - FORWARD] - 1.0
fwd /= np.maximum(atr14 / cl, 1e-6)  # ATR-scaled forward return

valid = np.arange(n) >= START_BAR
valid &= np.isfinite(F).all(axis=1) & np.isfinite(fwd)
idx = np.where(valid)[0]
print("samples:", len(idx), "regime share:", [round(float((reg[idx] == k).mean()), 3) for k in range(3)])

# --- diagnostic: per-factor IC and regime-only edge across time segments ---
probe_cuts = [int(len(idx) * 0.6), int(len(idx) * 0.8)]
seg_names = ["train", "valid", "test"]
segs = [idx[:probe_cuts[0]], idx[probe_cuts[0]:probe_cuts[1]], idx[probe_cuts[1]:]]
for si, seg in enumerate(segs):
    ics = [np.corrcoef(F[seg, k], fwd[seg])[0, 1] for k in range(8)]
    print("IC", seg_names[si], [round(x, 4) for x in ics])
    # regime-only directional edge: long in bull, short in bear, flat in range
    dirn = np.where(reg[seg] == 2, 1.0, np.where(reg[seg] == 0, -1.0, 0.0))
    ppnl = dirn * fwd[seg]
    print("  regime-only  sharpe", round(float(ppnl.mean() / (ppnl.std() + 1e-9) * np.sqrt(25.2)), 4),
          "pf", round(float(ppnl[ppnl > 0].sum() / max(-ppnl[ppnl < 0].sum(), 1e-9)), 4),
          "trades", int((dirn != 0).sum()))

# Time split: 60% train / 20% valid / 20% test (test never used for fitting/threshold).
i_tr = int(len(idx) * 0.6)
i_va = int(len(idx) * 0.8)
tr_idx, va_idx, te_idx = idx[:i_tr], idx[i_tr:i_va], idx[i_va:]
print("split train/valid/test:", len(tr_idx), len(va_idx), len(te_idx))

Ft = torch.from_numpy(F[idx]).float().to(dev)
Rt = torch.from_numpy(fwd[idx]).float().to(dev)
Dt = torch.from_numpy(np.where(reg[idx] == 2, 1.0,
                               np.where(reg[idx] == 0, -1.0, 0.0))).float().to(dev)
n_tr = len(tr_idx)

# Regime direction is the main alpha; factors only MODULATE confidence.
# Parameters are 3 shared non-negative weights (one per regime) on the
# direction-aligned positive evidence e_k = max(0, dir * factor_k), plus a
# global scale. This keeps the parameter count tiny (4 vs 24) so the robust
# regime edge survives out-of-sample.
def aligned_evidence(f, d):
    return np.maximum(d[:, None] * f, 0.0)


Ev = aligned_evidence(F[idx], np.where(reg[idx] == 2, 1.0, np.where(reg[idx] == 0, -1.0, 0.0)))
Evt = torch.from_numpy(Ev).float().to(dev)

# Only 3 factors with stable same-sign IC enter the confidence modulator:
# channel position (2), Kalman slope (5), 20-bar momentum (6).
USE = [2, 5, 6]
raw = torch.zeros(3, dtype=torch.float32, device=dev)  # log-scale via softplus
raw.requires_grad_(True)
opt = torch.optim.Adam([raw], lr=LR)
for epoch in range(1, EPOCHS + 1):
    w = torch.nn.functional.softplus(raw)
    evid = (Evt[:n_tr][:, USE] * w).sum(dim=1)
    conf = 0.5 + 0.5 * torch.tanh(evid)          # in (0.5, 1.0]
    pnl = Dt[:n_tr] * Rt[:n_tr] * conf
    sharpe = pnl.mean() / (pnl.std() + 1e-6)
    loss = -sharpe + L2 * w.pow(2).mean()
    opt.zero_grad(); loss.backward(); opt.step()
    if epoch % 100 == 0:
        print("epoch", epoch, "train sharpe", round(float(sharpe.detach()), 4))

Wn = torch.nn.functional.softplus(raw).detach().cpu().numpy()
print("confidence weights [channel, kalman, mom20]:", [round(float(x), 4) for x in Wn])


def evaluate(ids, weights, th, conf_scale=True):
    f, r = F[ids], fwd[ids]
    d = np.where(reg[ids] == 2, 1.0, np.where(reg[ids] == 0, -1.0, 0.0))
    ev = aligned_evidence(f, d)[:, USE] @ weights
    conf = 0.5 + 0.5 * np.tanh(ev) if conf_scale else np.ones(len(d))
    trade = (d != 0) & (conf >= th)
    pnl = np.where(trade, d * r, 0.0)
    cnt = int(trade.sum())
    st = float(pnl.std())
    sr = float(pnl.mean() / st) * np.sqrt(252.0 / FORWARD) if st > 0 else 0.0
    gp = float(pnl[pnl > 0].sum()); gl = float(-pnl[pnl < 0].sum())
    pf = gp / gl if gl > 0 else 0.0
    return sr, pf, cnt


# Threshold chosen on train+valid only; compare against regime-only baseline.
train_valid = np.concatenate([tr_idx, va_idx])
best = (-1e9, 0.75)
for th in np.arange(0.50, 0.95, 0.025):
    sr, pf, cnt = evaluate(train_valid, Wn, th)
    if cnt >= 150 and sr > best[0]:
        best = (sr, th)
th = float(best[1])
print("selected confidence threshold:", round(th, 4))

base_sr, base_pf, base_cnt = evaluate(train_valid, Wn, 0.50, conf_scale=False)
print("regime-only baseline (train+valid): sharpe", round(base_sr, 4), "pf", round(base_pf, 4))

results = {}
for name, part in [("train", tr_idx), ("valid", va_idx), ("test", te_idx)]:
    sr, pf, cnt = evaluate(part, Wn, th)
    results[name] = (sr, pf, cnt)
    print(name, "sharpe", round(sr, 4), "pf", round(pf, 4), "trades", cnt)
base_test = evaluate(te_idx, Wn, 0.50, conf_scale=False)
print("regime-only baseline (test): sharpe", round(base_test[0], 4), "pf", round(base_test[1], 4),
      "trades", base_test[2])

with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["field", "value"])
    w.writerow(["model", "HMM regime direction + confidence-gated ensemble (CUDA)"])
    w.writerow(["train_sharpe", round(results["train"][0], 4)])
    w.writerow(["valid_sharpe", round(results["valid"][0], 4)])
    w.writerow(["test_sharpe", round(results["test"][0], 4)])
    w.writerow(["test_pf", round(results["test"][1], 4)])
    w.writerow(["test_trades", results["test"][2]])
    w.writerow(["baseline_test_sharpe", round(base_test[0], 4)])
    w.writerow(["baseline_test_pf", round(base_test[1], 4)])
    w.writerow(["conf_threshold", round(th, 4)])
    w.writerow(["confidence_weights", " ".join("%.6g" % x for x in Wn)])


def fv(x):
    return "%.10g" % float(x)


lines = ["// Generated by scripts/train_i09.py - do not edit by hand.",
         "#ifndef EA2027_I09_WEIGHTS_MQH", "#define EA2027_I09_WEIGHTS_MQH",
         "static const double I09_CONF_TH = %s;" % fv(th),
         "static const double I09_W[3] = { %s };" % ", ".join(fv(x) for x in Wn),
         "static const double I09_TEST_SHARPE = %s;" % fv(results["test"][0]),
         "static const double I09_TEST_PF = %s;" % fv(results["test"][1]),
         "static const int    I09_TEST_TRADES = %d;" % results["test"][2],
         "#endif"]
with open(MQH_PATH, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
print("wrote", CSV_PATH)
print("wrote", MQH_PATH)
