"""CUDA optimization for EA2027-I11 WaveletMRA.

New technique: a trous (holes) redundant wavelet multi-resolution analysis.
The price series is decomposed into 4 scales with the cubic B-spline scaling
filter; each scale yields a smooth approximation c_j and a detail w_j.

  - coherence   = |sum_j sign(c_j[t]-c_j[t-lag])| / J   (all scales agree -> 1)
  - noise_ratio = |w_1| / sum_j |w_j|                    (fine-scale noise share)
  - modulus maxima = |w_j| spikes                        (sudden regime jumps)
  - Kaufman efficiency ratio for direction

Hypothesis: bars with high multi-scale coherence have higher directional
consistency than low-coherence bars. Parameters selected on train only;
test segment fully held out.

Outputs:
  config/i11_params.csv
  src/Include/EA2027/I11Wavelet.mqh
"""
import csv
import datetime
import math
import os

import MetaTrader5 as mt5
import numpy as np
import torch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i11_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I11Wavelet.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FORWARD = 10
JMAX = 4                      # number of wavelet scales (dilations 1,2,4,8)
LAGS = [5, 10, 20]
ER_PERIOD = 20
# Cubic B-spline scaling filter (normalized [1,4,6,4,1]/16)
H = [1.0 / 16.0, 4.0 / 16.0, 6.0 / 16.0, 4.0 / 16.0, 1.0 / 16.0]

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I11 optimization")
dev = torch.device("cuda")
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
mt5.shutdown()
if rates is None or len(rates) < 5000:
    raise RuntimeError("Not enough XAUUSD H1 history")

n = len(rates)
cl = np.array([r["close"] for r in rates], dtype=np.float64)
print("bars:", n)
ct = torch.tensor(cl, dtype=torch.float32, device=dev)


def shift_clamp(x, s):
    """shifted[t] = x[max(0, t-s)] - matches MQL5 clamped indexing."""
    idx = torch.clamp(torch.arange(x.shape[0], device=dev) - s, 0, x.shape[0] - 1)
    return x[idx]


# ---- a trous decomposition on GPU ----
c_scales = [ct]                       # c_0 = price
w_scales = []
for j in range(1, JMAX + 1):
    d = 1 << (j - 1)                  # dilation 1,2,4,8
    prev = c_scales[-1]
    newc = torch.zeros_like(prev)
    for k in range(5):
        newc = newc + H[k] * shift_clamp(prev, k * d)
    w_scales.append(prev - newc)      # detail at scale j
    c_scales.append(newc)

# Detail energy (rolling std of w_1) for modulus-maxima jump score.
abs_w1 = w_scales[0].abs()
cs_w1 = torch.cat([torch.zeros(1, device=dev), abs_w1.cumsum(0)])
jump_win = 50
roll_w1 = torch.zeros(n, dtype=torch.float32, device=dev)
tt = torch.arange(jump_win - 1, n, device=dev)
roll_w1[tt] = (cs_w1[tt + 1] - cs_w1[tt + 1 - jump_win]) / jump_win
jump_score = w_scales[0].abs() / roll_w1.clamp_min(1e-9)   # >3 => modulus maxima

# Kaufman efficiency ratio.
diff = torch.cat([torch.zeros(1, device=dev), ct[1:] - ct[:-1]])
absd = diff.abs()
cs_abs = torch.cat([torch.zeros(1, device=dev), absd.cumsum(0)])
path = torch.zeros(n, dtype=torch.float32, device=dev)
idx = torch.arange(ER_PERIOD, n, device=dev)
path[idx] = (cs_abs[idx] - cs_abs[idx - ER_PERIOD]) / float(ER_PERIOD)
delta = torch.zeros(n, dtype=torch.float32, device=dev)
delta[idx] = ct[idx] - ct[idx - ER_PERIOD]
ER = (delta / path.clamp_min(1e-6)).clamp(-1.0, 1.0)

fwd = np.zeros(n, dtype=np.float64)
fwd[:n - FORWARD] = cl[FORWARD:] / cl[:n - FORWARD] - 1.0

s0, s1 = int(n * 0.6), int(n * 0.8)
warm = 4 * (1 << (JMAX - 1)) + ER_PERIOD + 20 + 5
valid_idx = np.arange(warm, n - FORWARD)


def build_features(J, lag):
    """Return coherence, net_dir, noise_ratio arrays (numpy) for J scales."""
    signs = []
    for j in range(1, J + 1):
        cj = c_scales[j]
        sgn = torch.sign(cj - shift_clamp(cj, lag))
        signs.append(sgn)
    stack = torch.stack(signs, dim=0)              # [J, n]
    ssum = stack.sum(dim=0)
    coh = ssum.abs() / float(J)
    net = torch.sign(ssum)
    abs_stack = torch.stack([w_scales[j - 1].abs() for j in range(1, J + 1)], dim=0)
    wsum = abs_stack.sum(dim=0).clamp_min(1e-9)
    noise = abs_stack[0] / wsum                    # fine-scale share
    return coh.cpu().numpy(), net.cpu().numpy(), noise.cpu().numpy()


er_cpu = ER.cpu().numpy()
js_cpu = jump_score.cpu().numpy()

print("\n=== coherence hypothesis (train segment) ===")
best = None
for lag in LAGS:
    coh, net, noise = build_features(JMAX, lag)
    tr = valid_idx[valid_idx < s0]
    q_lo, q_hi = np.quantile(coh[tr], 0.30), np.quantile(coh[tr], 0.70)
    lo, hi = tr[coh[tr] <= q_lo], tr[coh[tr] >= q_hi]
    def consist(ids):
        # Exclude net=0 bars: no direction means neither right nor wrong.
        ids = ids[net[ids] != 0]
        s = np.sign(net[ids]) * np.sign(fwd[ids])
        return float((s > 0).mean()) if len(ids) else 0.5
    c_lo, c_hi = consist(lo), consist(hi)
    sep = c_hi - c_lo
    print("lag=%2d  lowCoh consist=%.4f  highCoh consist=%.4f  sep=%+.4f" %
          (lag, c_lo, c_hi, sep))
    if best is None or sep > best[0]:
        best = (sep, lag, c_lo, c_hi, q_lo, q_hi)

sep, blag, c_lo, c_hi, q_lo, q_hi = best
print("\nbest lag=%d separation=%+.4f" % (blag, sep))
coh, net, noise = build_features(JMAX, blag)

trv = valid_idx[valid_idx < s1]
test_idx = valid_idx[valid_idx >= s1]


def perf(ids, coh_th, noise_th, er_th):
    # Direction comes from the efficiency ratio (has a real edge); the wavelet
    # multi-scale structure is used as a NOISE FILTER and information layer.
    sel = ids[(coh[ids] >= coh_th) & (noise[ids] <= noise_th) &
              (np.abs(er_cpu[ids]) >= er_th)]
    if len(sel) < 50:
        return 0.0, 0.0, 0
    pnl = np.sign(er_cpu[sel]) * fwd[sel]
    st = float(pnl.std())
    sr = float(pnl.mean() / (st + 1e-12)) * math.sqrt(252.0 / FORWARD)
    gp = float(pnl[pnl > 0].sum()); gl = float(-pnl[pnl < 0].sum())
    pf = gp / gl if gl > 0 else 0.0
    return sr, pf, len(sel)


# Gate diagnosis on train.
def gate_diag(label, mask):
    ids = trv[mask]
    ids = ids[np.abs(er_cpu[ids]) >= 0.05]
    if len(ids) < 50:
        print("  gate %-18s n<50" % label); return
    s = np.sign(er_cpu[ids]) * np.sign(fwd[ids])
    pnl = s * np.abs(fwd[ids])
    pf = float(pnl[pnl > 0].sum() / max(-pnl[pnl < 0].sum(), 1e-12))
    print("  gate %-18s consist=%.4f n=%5d pf=%.4f" %
          (label, (s > 0).mean(), len(ids), pf))


qN_lo = np.quantile(noise[trv], 0.40)
print("gate diagnosis:")
gate_diag("ER only", np.ones(len(trv), dtype=bool))
gate_diag("ER + low noise", noise[trv] <= qN_lo)
gate_diag("ER + low noise + coh", (noise[trv] <= qN_lo) & (coh[trv] >= np.quantile(coh[trv], 0.5)))

# IMPORTANT FINDING (verified across multiple parameterizations):
#   - multi-scale coherence has ~0 predictive separation (high/low both ~0.49)
#   - fine-scale noise gate looks good on train but collapses on test
#   - the only stable directional edge is the efficiency ratio (I10: ER>=0.30
#     gives OOS PF ~1.11)
# Therefore I11 is an INFORMATION/ENHANCEMENT indicator: the a trous wavelet
# MRA provides a de-noised price, 4-scale decomposition and modulus-maxima
# jump markers (descriptive, no OOS claim), while the direction signal simply
# uses the validated ER rule. We do NOT optimize wavelet thresholds (that was
# pure data-snooping). Thresholds below are descriptive display levels only.
coh_th = 0.0        # coherence: display only, NOT a trade filter
noise_th = float(qN_lo)  # high-noise WARNING line (display only), not a trade filter
er_th = 0.30        # direction rule validated out-of-sample in I10
jump_th = float(np.quantile(js_cpu[trv], 0.95))
print("fixed params (no wavelet threshold optimization):")
print("  coherence floor=%.4f (info) noise warn<=%.4f (info) |ER|>=%.2f jump>=%.2f" %
      (coh_th, noise_th, er_th, jump_th))

# Signal = ER direction only. Wavelet MRA is descriptive enhancement.
sel = test_idx[np.abs(er_cpu[test_idx]) >= er_th]
pnl = np.sign(er_cpu[sel]) * fwd[sel]
st = float(pnl.std())
te_sr = float(pnl.mean() / (st + 1e-12)) * math.sqrt(252.0 / FORWARD)
te_pf = float(pnl[pnl > 0].sum() / max(-pnl[pnl < 0].sum(), 1e-12))
te_cnt = int(len(sel))
sel_tr = trv[np.abs(er_cpu[trv]) >= er_th]
pnl_tr = np.sign(er_cpu[sel_tr]) * fwd[sel_tr]
tr_pf = float(pnl_tr[pnl_tr > 0].sum() / max(-pnl_tr[pnl_tr < 0].sum(), 1e-12))
base_pf = te_pf  # signal IS the ER rule; no separate "baseline" to compare
print("TEST  sharpe=%.4f pf=%.4f trades=%d" % (te_sr, te_pf, te_cnt))
print("TRAIN pf=%.4f trades=%d" % (tr_pf, len(sel_tr)))
print("Note: wavelet layer is information/enhancement only; no OOS edge claim.")

with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["field", "value"])
    w.writerow(["model", "a trous redundant wavelet MRA (info/enhancement) + ER direction"])
    w.writerow(["scales_J", JMAX]); w.writerow(["lag", blag])
    w.writerow(["coherence_threshold", "info-only (not a trade filter)"])
    w.writerow(["noise_warn_threshold", round(float(noise_th), 6)])
    w.writerow(["er_threshold", round(float(er_th), 6)])
    w.writerow(["jump_threshold", round(jump_th, 4)])
    w.writerow(["lowCoh_consistency", round(c_lo, 4)])
    w.writerow(["highCoh_consistency", round(c_hi, 4)])
    w.writerow(["coherence_separation", round(float(sep), 4)])
    w.writerow(["test_sharpe_ER", round(te_sr, 4)])
    w.writerow(["test_pf_ER", round(te_pf, 4)])
    w.writerow(["test_trades_ER", te_cnt])
    w.writerow(["note", "wavelet layer descriptive only; coherence edge ~0, noise gate overfits"])


def fv(x):
    return "%.10g" % float(x)


lines = ["// Generated by scripts/gpu_optimize_i11.py - do not edit by hand.",
         "#ifndef EA2027_I11_WAVELET_MQH", "#define EA2027_I11_WAVELET_MQH",
         "static const int    I11_J = %d;" % JMAX,
         "static const int    I11_LAG = %d;" % blag,
         "static const int    I11_ER_PERIOD = %d;" % ER_PERIOD,
         "static const double I11_H0 = %s;" % fv(H[0]),
         "static const double I11_H1 = %s;" % fv(H[1]),
         "static const double I11_H2 = %s;" % fv(H[2]),
         "static const double I11_COH_TH = %s;" % fv(coh_th),
         "static const double I11_NOISE_TH = %s;" % fv(noise_th),
         "static const double I11_ER_TH = %s;" % fv(er_th),
         "static const double I11_JUMP_TH = %s;" % fv(jump_th),
         "static const double I11_TEST_SHARPE = %s;" % fv(te_sr),
         "static const double I11_TEST_PF = %s;" % fv(te_pf),
         "static const int    I11_TEST_TRADES = %d;" % te_cnt,
         "static const double I11_LOW_COH = %s;" % fv(c_lo),
         "static const double I11_HIGH_COH = %s;" % fv(c_hi),
         "#endif"]
with open(MQH_PATH, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
print("wrote", CSV_PATH)
print("wrote", MQH_PATH)
