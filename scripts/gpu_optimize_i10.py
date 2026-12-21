"""CUDA optimization for EA2027-I10 EntropyCompass.

A new paradigm vs I01-I09: instead of forecasting direction directly, I10
first asks "is this market predictable right now?" using information theory.

  - Permutation entropy (Bandt-Pompe): ordinal-pattern Shannon entropy in
    [0,1]. Low entropy = ordered/trending, high entropy = random/noisy.
  - Statistical complexity: Jensen-Shannon divergence to the uniform
    distribution times normalized entropy -> peaks at the "edge of chaos".
  - Kaufman efficiency ratio: signed directional efficiency.

Hypothesis to verify: low-entropy bars have HIGHER directional consistency
than high-entropy bars. Parameters are selected on the train segment only;
test is fully held out.

Outputs:
  config/i10_params.csv
  src/Include/EA2027/I10Params.mqh
"""
import csv
import datetime
import math
import os

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn.functional as F

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i10_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I10Params.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FORWARD = 10          # forward bars used for the predictability test
ORDERS = [3, 4, 5]
WINDOWS = [30, 50, 80, 120]
ER_PERIOD = 20

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I10 optimization")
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


def qmax_js(K):
    """Max Jensen-Shannon divergence to uniform, attained at a delta distribution."""
    u = np.ones(K) / K
    delta = np.zeros(K); delta[0] = 1.0
    q = (delta + u) / 2.0
    def H(p):
        pp = p[p > 0]
        return -np.sum(pp * np.log(pp))
    return H(q) - 0.5 * H(delta) - 0.5 * H(u)


def pattern_codes(w, m):
    """Lehmer code of each length-m window -> integer in [0, m!)."""
    B = w.shape[0]
    order = w.argsort(dim=1, stable=True)
    ranks = torch.empty_like(order)
    ranks.scatter_(1, order, torch.arange(m, device=w.device).unsqueeze(0).expand(B, m))
    gt = (ranks.unsqueeze(2) > ranks.unsqueeze(1)).float()
    upper = torch.triu(torch.ones(m, m, device=w.device), diagonal=1)
    digits = (gt * upper).sum(dim=2)
    fact = torch.tensor([math.factorial(m - 1 - i) for i in range(m)],
                        dtype=torch.float32, device=w.device)
    return (digits * fact).sum(dim=1).long()


def entropy_complexity(x_tensor, m, W):
    """Return normalized permutation entropy H and JS complexity C for every bar."""
    K = math.factorial(m)
    w = x_tensor.unfold(0, m, 1)            # [N-m+1, m]
    codes = pattern_codes(w, m)
    oh = F.one_hot(codes, num_classes=K).float()   # [N-m+1, K]
    N = x_tensor.shape[0]
    ind = torch.zeros(N, K, device=dev)
    ind[m - 1:] = oh
    cs = torch.cat([torch.zeros(1, K, device=dev), ind.cumsum(0)], dim=0)
    t = torch.arange(W - 1, N, device=dev)
    counts = cs[t + 1] - cs[t - W + 1]
    p = counts / float(W)
    H_un = -(p * p.clamp_min(1e-12).log()).sum(dim=1)
    Hn = H_un / math.log(K)
    u = torch.full((K,), 1.0 / K, device=dev)
    q = (p + u) / 2.0
    def kl(a, b):
        return (a * (a.clamp_min(1e-12) / b.clamp_min(1e-12)).log()).sum(dim=1)
    J = 0.5 * kl(p, q) + 0.5 * kl(u.unsqueeze(0).expand_as(p), q)
    C = (J / qmax_js(K)) * Hn
    Hn_full = torch.zeros(N, dtype=torch.float32, device=dev)
    C_full = torch.zeros(N, dtype=torch.float32, device=dev)
    Hn_full[t] = Hn
    C_full[t] = C
    return Hn_full, C_full


ct = torch.tensor(cl, dtype=torch.float32, device=dev)
ret = ct[1:] - ct[:-1]                     # price differences as the ordinal source
ret_full = torch.cat([torch.zeros(1, device=dev), ret])

# Signed Kaufman efficiency ratio.
diff = torch.cat([torch.zeros(1, device=dev), ret])
absd = diff.abs()
cs_abs = torch.cat([torch.zeros(1, device=dev), absd.cumsum(0)])
path = torch.zeros(n, dtype=torch.float32, device=dev)
idx = torch.arange(ER_PERIOD, n, device=dev)
path[idx] = (cs_abs[idx] - cs_abs[idx - ER_PERIOD]) / float(ER_PERIOD)
delta = torch.zeros(n, dtype=torch.float32, device=dev)
delta[idx] = ct[idx] - ct[idx - ER_PERIOD]
ER = delta / path.clamp_min(1e-6)
ER = ER.clamp(-1.0, 1.0)

fwd = np.zeros(n, dtype=np.float64)
fwd[:n - FORWARD] = cl[FORWARD:] / cl[:n - FORWARD] - 1.0
fwd_t = torch.tensor(fwd, dtype=torch.float32, device=dev)

# Time split on bar index (train 60% / valid 20% / test 20%).
s0 = int(n * 0.6); s1 = int(n * 0.8)
valid_bar = torch.arange(n, device=dev) >= max(WINDOWS) + ER_PERIOD
valid_bar &= (torch.arange(n, device=dev) < n - FORWARD)

print("\n=== structure search (train segment) ===")
best = None
results = {}
for m in ORDERS:
    for W in WINDOWS:
        Hn, C = entropy_complexity(ret_full, m, W)
        Hn_cpu, C_cpu = Hn.cpu().numpy(), C.cpu().numpy()
        tr = np.arange(s0)
        tr = tr[tr >= max(m, W) + ER_PERIOD]
        tr = tr[np.isfinite(Hn_cpu[tr])]
        q_lo, q_hi = np.quantile(Hn_cpu[tr], 0.30), np.quantile(Hn_cpu[tr], 0.70)
        lo = tr[Hn_cpu[tr] <= q_lo]
        hi = tr[Hn_cpu[tr] >= q_hi]
        er_cpu, fwd_cpu = ER.cpu().numpy(), fwd
        def consist(ids):
            if len(ids) == 0:
                return 0.5
            s = np.sign(er_cpu[ids]) * np.sign(fwd_cpu[ids])
            return float((s > 0).mean())
        c_lo, c_hi = consist(lo), consist(hi)
        sep = c_lo - c_hi
        results[(m, W)] = (c_lo, c_hi, sep, q_lo, q_hi, Hn, C)
        print("m=%d W=%3d  lowH consist=%.4f  highH consist=%.4f  sep=%+.4f  meanC=%.3f" %
              (m, W, c_lo, c_hi, sep, float(C_cpu[tr].mean())))
        if best is None or sep > best[0]:
            best = (sep, m, W)

sep, bm, bW = best
c_lo, c_hi, _, q_lo, q_hi, Hn, C = results[(bm, bW)]
print("\nbest structure: m=%d W=%d separation=%+.4f" % (bm, bW, sep))

Hn_cpu = Hn.cpu().numpy()
C_cpu = C.cpu().numpy()

# Diagnose three gating ideas on the train segment: low entropy, high complexity,
# and the "edge of chaos" (high complexity with mid-to-low entropy).
er_cpu_d, fwd_d = ER.cpu().numpy(), fwd
diag = np.arange(max(bm, bW) + ER_PERIOD, s0)


def consist_gate(ids):
    if len(ids) < 50:
        return 0.5, 0, 0.0
    s = np.sign(er_cpu_d[ids]) * np.sign(fwd_d[ids])
    pnl = s * np.abs(fwd_d[ids])
    pf = float(pnl[pnl > 0].sum() / max(-pnl[pnl < 0].sum(), 1e-12))
    return float((s > 0).mean()), len(ids), pf


qC_hi = np.quantile(C_cpu[diag], 0.70)
qH_mid = np.quantile(Hn_cpu[diag], 0.50)
for label, mask in [
    ("low entropy", Hn_cpu[diag] <= q_lo),
    ("high complexity", C_cpu[diag] >= qC_hi),
    ("edge of chaos", (C_cpu[diag] >= qC_hi) & (Hn_cpu[diag] <= qH_mid)),
    ("no gate", np.ones(len(diag), dtype=bool)),
]:
    cc, nn_, pp = consist_gate(diag[mask])
    print("  gate %-16s consist=%.4f  n=%5d  pf=%.4f" % (label, cc, nn_, pp))
er_cpu = ER.cpu().numpy()

# Select thresholds on train+valid only, test fully held out.
trv = np.arange(s1)
trv = trv[trv >= max(bm, bW) + ER_PERIOD]
trv = trv[np.isfinite(Hn_cpu[trv])]
test_idx = np.arange(s1, n - FORWARD)
test_idx = test_idx[np.isfinite(Hn_cpu[test_idx])]


def perf(ids, ent_th, er_th):
    sel = ids[(Hn_cpu[ids] <= ent_th) & (np.abs(er_cpu[ids]) >= er_th)]
    if len(sel) < 50:
        return 0.0, 0.0, 0
    pnl = np.sign(er_cpu[sel]) * fwd[sel]
    st = float(pnl.std())
    sr = float(pnl.mean() / (st + 1e-12)) * math.sqrt(252.0 / FORWARD)
    gp = float(pnl[pnl > 0].sum()); gl = float(-pnl[pnl < 0].sum())
    pf = gp / gl if gl > 0 else 0.0
    return sr, pf, len(sel)


# Joint search over entropy ceiling, complexity floor and ER threshold.
# "Edge of chaos" gating (high C) is allowed to win over plain low entropy.
qC_lo, qC_hi = np.quantile(C_cpu[trv], 0.30), np.quantile(C_cpu[trv], 0.70)


def perf2(ids, ent_th, cx_th, er_th):
    sel = ids[(Hn_cpu[ids] <= ent_th) & (C_cpu[ids] >= cx_th) & (np.abs(er_cpu[ids]) >= er_th)]
    if len(sel) < 50:
        return 0.0, 0.0, 0
    pnl = np.sign(er_cpu[sel]) * fwd[sel]
    st = float(pnl.std())
    sr = float(pnl.mean() / (st + 1e-12)) * math.sqrt(252.0 / FORWARD)
    gp = float(pnl[pnl > 0].sum()); gl = float(-pnl[pnl < 0].sum())
    pf = gp / gl if gl > 0 else 0.0
    return sr, pf, len(sel)


best_cfg = None
for ent_th in np.arange(q_lo, q_hi + 1e-9, (q_hi - q_lo) / 5.0):
    for cx_th in np.arange(qC_lo, qC_hi + 1e-9, (qC_hi - qC_lo) / 4.0):
        for er_th in np.arange(0.05, 0.35, 0.05):
            sr, pf, cnt = perf2(trv, ent_th, cx_th, er_th)
            if cnt < 100:
                continue
            if best_cfg is None or sr > best_cfg[0]:
                best_cfg = (sr, ent_th, cx_th, er_th)
if best_cfg is None:
    best_cfg = (0.0, q_hi, qC_lo, 0.10)
_, ent_th, cx_th, er_th = best_cfg
print("selected gates: entropy<=%.4f  complexity>=%.4f  |ER|>=%.4f" % (ent_th, cx_th, er_th))

te_sr, te_pf, te_cnt = perf2(test_idx, ent_th, cx_th, er_th)
tr_sr, tr_pf, tr_cnt = perf2(trv, ent_th, cx_th, er_th)
# Baseline: trade all bars whenever |ER|>=er_th (no entropy/complexity filter).
sel_base = test_idx[np.abs(er_cpu[test_idx]) >= er_th]
pnl_base = np.sign(er_cpu[sel_base]) * fwd[sel_base]
base_pf = float(pnl_base[pnl_base > 0].sum() / max(-pnl_base[pnl_base < 0].sum(), 1e-12))
# Baseline: trade all bars whenever |ER|>=er_th (no entropy filter).
sel_base = test_idx[np.abs(er_cpu[test_idx]) >= er_th]
pnl_base = np.sign(er_cpu[sel_base]) * fwd[sel_base]
base_pf = float(pnl_base[pnl_base > 0].sum() / max(-pnl_base[pnl_base < 0].sum(), 1e-12))
print("TEST  sharpe=%.4f  pf=%.4f  trades=%d" % (te_sr, te_pf, te_cnt))
print("TRAIN sharpe=%.4f  pf=%.4f  trades=%d" % (tr_sr, tr_pf, tr_cnt))
print("TEST baseline (no entropy filter) pf=%.4f  trades=%d" % (base_pf, len(sel_base)))
print("low-H consist=%.4f  high-H consist=%.4f" % (c_lo, c_hi))

with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["field", "value"])
    w.writerow(["model", "permutation entropy + JS complexity + efficiency ratio gating"])
    w.writerow(["order_m", bm]); w.writerow(["window_W", bW])
    w.writerow(["qmax_js", round(qmax_js(math.factorial(bm)), 8)])
    w.writerow(["entropy_threshold", round(float(ent_th), 6)])
    w.writerow(["complexity_threshold", round(float(cx_th), 6)])
    w.writerow(["er_threshold", round(float(er_th), 6)])
    w.writerow(["lowH_consistency", round(c_lo, 4)])
    w.writerow(["highH_consistency", round(c_hi, 4)])
    w.writerow(["separation", round(float(sep), 4)])
    w.writerow(["test_sharpe", round(te_sr, 4)])
    w.writerow(["test_pf", round(te_pf, 4)])
    w.writerow(["test_trades", te_cnt])
    w.writerow(["baseline_test_pf", round(base_pf, 4)])


def fv(x):
    return "%.10g" % float(x)


lines = ["// Generated by scripts/gpu_optimize_i10.py - do not edit by hand.",
         "#ifndef EA2027_I10_PARAMS_MQH", "#define EA2027_I10_PARAMS_MQH",
         "static const int    I10_M = %d;" % bm,
         "static const int    I10_W = %d;" % bW,
         "static const int    I10_K = %d;" % math.factorial(bm),
         "static const int    I10_ER_PERIOD = %d;" % ER_PERIOD,
         "static const double I10_QMAX = %s;" % fv(qmax_js(math.factorial(bm))),
         "static const double I10_ENT_TH = %s;" % fv(ent_th),
         "static const double I10_CX_TH = %s;" % fv(cx_th),
         "static const double I10_ER_TH = %s;" % fv(er_th),
         "static const double I10_TEST_SHARPE = %s;" % fv(te_sr),
         "static const double I10_TEST_PF = %s;" % fv(te_pf),
         "static const int    I10_TEST_TRADES = %d;" % te_cnt,
         "static const double I10_LOW_CONSIST = %s;" % fv(c_lo),
         "static const double I10_HIGH_CONSIST = %s;" % fv(c_hi),
         "#endif"]
with open(MQH_PATH, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
print("wrote", CSV_PATH)
print("wrote", MQH_PATH)
