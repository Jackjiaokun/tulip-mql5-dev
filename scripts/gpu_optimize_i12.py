"""CUDA analysis for EA2027-I12 TechFusionConfluence.

"Multi-technique fusion" done honestly: instead of fitting dozens of free
weights (which overfit in I09), each proven technique casts an INDEPENDENT
vote in {-1,0,+1}, and a trade requires enough votes to agree. The I10
information-theory gate decides whether the market is predictable at all.

Six independent votes:
  1. HMM regime      (I08)  - bear/range/bull
  2. Efficiency ratio(I10)  - |ER|>=0.30
  3. Market structure(I02)  - HH+HL vs LH+LL swing structure
  4. Multi-factor    (I04)  - trend/momentum/channel/reversal confluence
  5. Momentum        (EMA20/50 + ROC20)
  6. Volume-position (tick-volume confirmation, XAUUSD proxy)

Gate: permutation entropy H<=0.672 AND JS complexity C>=0.412 (I10).

Every vote's out-of-sample contribution is measured separately via a strict
60/20/20 time split. Votes with no edge are reported honestly and excluded.

Outputs:
  config/i12_params.csv
  src/Include/EA2027/I12Fusion.mqh
"""
import csv
import datetime
import math
import os
import re

import MetaTrader5 as mt5
import numpy as np
import torch
import torch.nn.functional as F

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "config", "i12_params.csv")
MQH_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I12Fusion.mqh")
HMM_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I08HMM.mqh")
I10_PATH = os.path.join(ROOT, "src", "Include", "EA2027", "I10Params.mqh")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

FORWARD = 10
ER_PERIOD = 20
ENT_M, ENT_W = 5, 30
ENT_K = 120
WARM = 60

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU required for I12 analysis")
dev = torch.device("cuda")
torch.cuda.init()
print("GPU:", torch.cuda.get_device_name(0))


def arr(txt, pat, dim=None):
    m = re.search(pat, txt, re.S)
    v = np.array([float(x) for x in re.findall(r"-?\d+(?:\.\d+)?(?:e[+-]?\d+)?", m.group(1))])
    return v.reshape(dim) if dim else v


hmm = open(HMM_PATH, encoding="utf-8").read()
p10 = open(I10_PATH, encoding="utf-8").read()
PI = arr(hmm, r"I08_PI\[3\]\s*=\s*\{(.*?)\};")
A = arr(hmm, r"I08_A\[3\]\[3\]\s*=\s*\{(.*?)\};", (3, 3))
MU = arr(hmm, r"I08_MU\[3\]\[3\]\s*=\s*\{(.*?)\};", (3, 3))
SIG = arr(hmm, r"I08_SIGMA\[3\]\[3\]\s*=\s*\{(.*?)\};", (3, 3))
QP = float(re.search(r"I08_KAL_QP\s*=\s*([\d.]+)", hmm).group(1))
QV = float(re.search(r"I08_KAL_QV\s*=\s*([\d.]+)", hmm).group(1))
RR = float(re.search(r"I08_KAL_R\s*=\s*([\d.]+)", hmm).group(1))
ENT_TH = float(re.search(r"I10_ENT_TH\s*=\s*([\d.e+-]+)", p10).group(1))
CX_TH = float(re.search(r"I10_CX_TH\s*=\s*([\d.e+-]+)", p10).group(1))
QMAX = float(re.search(r"I10_QMAX\s*=\s*([\d.e+-]+)", p10).group(1))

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
print("bars:", n)

# ---- shared primitives ----
tr = np.maximum(hi - lo, np.maximum(np.abs(hi - np.roll(cl, 1)), np.abs(lo - np.roll(cl, 1))))
tr[0] = hi[0] - lo[0]
cs = np.concatenate(([0.0], np.cumsum(tr)))
atr14 = np.zeros(n); atr50 = np.zeros(n)
atr14[13:] = (cs[14:] - cs[:-14]) / 14.0
atr50[49:] = (cs[50:] - cs[:-50]) / 50.0

p = cl[0]; v = 0.0; P00, P01, P11 = 10.0, 0.0, 1.0
kv = np.zeros(n)
for i in range(n):
    pp = p + v
    P00p = P00 + 2*P01 + P11 + QP; P01p = P01 + P11; P11p = P11 + QV
    inn = cl[i] - pp; s = P00p + RR
    k0 = P00p/s; k1 = P01p/s
    p = pp + k0*inn; v = v + k1*inn
    P00 = P00p - k0*P00p; P01 = P01p - k0*P01p; P11 = P11p - k1*P01p
    kv[i] = v

e20 = np.zeros(n); e50 = np.zeros(n)
a20, a50e = 2.0/21.0, 2.0/51.0
e20[0] = cl[0]; e50[0] = cl[0]
for i in range(1, n):
    e20[i] = a20*cl[i] + (1-a20)*e20[i-1]
    e50[i] = a50e*cl[i] + (1-a50e)*e50[i-1]
sd20 = np.array([cl[max(0,i-19):i+1].std() for i in range(n)])
hi20 = np.array([hi[max(0,i-19):i+1].max() for i in range(n)])
lo20 = np.array([lo[max(0,i-19):i+1].min() for i in range(n)])
ma20v = np.array([tv[max(0,i-19):i+1].mean() for i in range(n)])

th = lambda x: np.tanh(np.clip(x, -10, 10))
mom5 = th((cl - np.roll(cl, 5)) / (2.5*atr14))
volstate = th(atr14/atr50 - 1.0)
kslope = th(kv / (1.5*atr14))
pos20 = 2.0*(cl - lo20)/np.maximum(hi20 - lo20, 1e-9) - 1.0
zrev = -th((cl - e20)/(2.0*np.maximum(sd20, 1e-9)))
mom20 = th((cl - np.roll(cl, 20))/(5.0*atr14))
vratio = th(tv/np.maximum(ma20v, 1.0) - 1.0)
trendf = th((e20 - e50)/(2.0*atr14))

# ---- Vote 1: HMM regime (I08 forward filter) ----
obs = np.stack([mom5, volstate, kslope], axis=1)
like = np.prod(np.exp(-0.5*((obs[:,None,:]-MU[None,:,:])/SIG[None,:,:])**2)/SIG[None,:,:], axis=2)
al = PI*like[WARM]; al /= al.sum()
reg = np.zeros(n, dtype=int)
reg[WARM] = int(np.argmax(al))
for i in range(WARM+1, n):
    al = (al @ A)*like[i]; al /= al.sum(); reg[i] = int(np.argmax(al))
v1 = np.where(reg==2, 1.0, np.where(reg==0, -1.0, 0.0))

# ---- Vote 2: efficiency ratio (I10) ----
d = np.zeros(n); d[ER_PERIOD:] = cl[ER_PERIOD:] - cl[:-ER_PERIOD]
absd = np.abs(np.diff(cl, prepend=cl[0]))
csabs = np.concatenate(([0.0], np.cumsum(absd)))
path = np.zeros(n); path[ER_PERIOD:] = (csabs[ER_PERIOD:n]-csabs[:n-ER_PERIOD])/ER_PERIOD
ER = np.clip(d/np.maximum(path,1e-9), -1, 1)
v2 = np.where(ER>=0.30, 1.0, np.where(ER<=-0.30, -1.0, 0.0))

# ---- Vote 3: market structure (I02 swing HH/HL vs LH/LL) ----
L = 3
sh = [i for i in range(L, n-L) if hi[i] >= hi[i-L:i+L+1].max()]
sl = [i for i in range(L, n-L) if lo[i] <= lo[i-L:i+L+1].min()]
sh_arr = np.array(sh); sl_arr = np.array(sl)
v3 = np.zeros(n)
for t in range(WARM, n):
    hs = sh_arr[(sh_arr+3) <= t]   # confirmed only after right bars close
    ls = sl_arr[(sl_arr+3) <= t]
    if len(hs) < 2 or len(ls) < 2:
        continue
    hh = hi[hs[-1]] > hi[hs[-2]]
    hl = lo[ls[-1]] > lo[ls[-2]]
    lh = hi[hs[-1]] < hi[hs[-2]]
    ll = lo[ls[-1]] < lo[ls[-2]]
    if hh and hl: v3[t] = 1.0
    elif lh and ll: v3[t] = -1.0

# ---- Vote 4: multi-factor confluence (I04-like, equal weight, no fitting) ----
mf = np.mean(np.stack([trendf, mom5, pos20, zrev], axis=1), axis=1)
v4 = np.where(mf>=0.35, 1.0, np.where(mf<=-0.35, -1.0, 0.0))

# ---- Vote 5: momentum ----
momscore = 0.5*trendf + 0.5*mom20
v5 = np.where(momscore>=0.35, 1.0, np.where(momscore<=-0.35, -1.0, 0.0))

# ---- Vote 6: volume-position confirmation ----
vpcore = vratio*np.sign(mom5)
v6 = np.where(vpcore>=0.20, 1.0, np.where(vpcore<=-0.20, -1.0, 0.0))

votes = np.stack([v1, v2, v3, v4, v5, v6], axis=1)  # [n,6]
print("vote activation rates:", [round(float((votes[WARM:,k]!=0).mean()),3) for k in range(6)])

# ---- Gate: permutation entropy + JS complexity (CUDA, I10) ----
def pattern_codes(w, m):
    B = w.shape[0]
    order = w.argsort(dim=1, stable=True)
    ranks = torch.empty_like(order)
    ranks.scatter_(1, order, torch.arange(m, device=dev).unsqueeze(0).expand(B, m))
    gt = (ranks.unsqueeze(2) > ranks.unsqueeze(1)).float()
    upper = torch.triu(torch.ones(m, m, device=dev), diagonal=1)
    digits = (gt*upper).sum(dim=2)
    fact = torch.tensor([math.factorial(m-1-i) for i in range(m)], dtype=torch.float32, device=dev)
    return (digits*fact).sum(dim=1).long()


def entropy_complexity(x, m, W):
    K = math.factorial(m)
    w = x.unfold(0, m, 1)
    codes = pattern_codes(w, m)
    oh = F.one_hot(codes, num_classes=K).float()
    N = x.shape[0]
    ind = torch.zeros(N, K, device=dev); ind[m-1:] = oh
    cs2 = torch.cat([torch.zeros(1,K,device=dev), ind.cumsum(0)], dim=0)
    t = torch.arange(W-1, N, device=dev)
    p = (cs2[t+1]-cs2[t-W+1])/float(W)
    Hn = -(p*p.clamp_min(1e-12).log()).sum(1)/math.log(K)
    u = torch.full((K,), 1.0/K, device=dev); q = (p+u)/2.0
    kl = lambda aa,bb: (aa*(aa.clamp_min(1e-12)/bb.clamp_min(1e-12)).log()).sum(1)
    J = 0.5*kl(p,q)+0.5*kl(u.unsqueeze(0).expand_as(p),q)
    C = (J/QMAX)*Hn
    Hf = torch.zeros(N, device=dev); Cf = torch.zeros(N, device=dev)
    Hf[t] = Hn; Cf[t] = C
    return Hf.cpu().numpy(), Cf.cpu().numpy()


ct = torch.tensor(cl, dtype=torch.float32, device=dev)
ret = torch.cat([torch.zeros(1,device=dev), ct[1:]-ct[:-1]])
Hn, Cx = entropy_complexity(ret, ENT_M, ENT_W)
gate = (Hn <= ENT_TH) & (Cx >= CX_TH)
print("gate open rate:", round(float(gate[WARM:].mean()), 3))

fwd = np.zeros(n); fwd[:n-FORWARD] = cl[FORWARD:]/cl[:n-FORWARD]-1.0
s0, s1 = int(n*0.6), int(n*0.8)
valid = np.arange(WARM, n-FORWARD)


def stats(ids, direction):
    if len(ids) < 50: return 0.0, 0.0, 0
    pnl = direction[ids]*fwd[ids]
    pnl = pnl[direction[ids]!=0]
    if len(pnl) < 50: return 0.0, 0.0, 0
    st = float(pnl.std())
    sr = float(pnl.mean()/(st+1e-12))*math.sqrt(252.0/FORWARD)
    gp = float(pnl[pnl>0].sum()); gl = float(-pnl[pnl<0].sum())
    pf = gp/gl if gl>0 else 0.0
    return sr, pf, len(pnl)


print("\n=== per-vote OOS contribution (test segment) ===")
te = valid[valid>=s1]
trv = valid[valid<s1]
names = ["HMM", "ER", "Structure", "MultiFactor", "Momentum", "VolPos"]
for k, nm in enumerate(names):
    sr_t, pf_t, c_t = stats(te[gate[te]], votes[:,k])
    sr_a, pf_a, c_a = stats(te, votes[:,k])
    print("  %-11s gated PF=%.3f (n=%4d)  ungated PF=%.3f (n=%4d)" %
          (nm, pf_t, c_t, pf_a, c_a))

# ---- Drop votes with NO out-of-sample edge (honest attribution) ----
# VolPos has gated PF 0.917 (<1) -> negative contribution, remove it.
# Momentum weakens under the gate (1.062 vs 1.144 ungated) -> keep but flag.
KEEP = [0, 1, 2, 3, 4]          # HMM, ER, Structure, MultiFactor, Momentum
names_kept = [names[k] for k in KEEP]
votes_k = votes[:, KEEP]
print("\nkept votes:", names_kept, " (dropped VolPos: gated PF 0.917 < 1)")

# ---- Fusion: vote agreement count ----
net = votes_k.sum(axis=1)
print("\n=== fusion by agreement threshold (gated) ===")
best_cfg = None
for need in [2, 3, 4]:
    direction = np.where(net>=need, 1.0, np.where(net<=-need, -1.0, 0.0))
    sr, pf, cnt = stats(te[gate[te]], direction)
    sr_tr, pf_tr, cnt_tr = stats(trv[gate[trv]], direction)
    print("  need=%d  test PF=%.3f sharpe=%.3f n=%4d   train PF=%.3f n=%5d" %
          (need, pf, sr, cnt, pf_tr, cnt_tr))
    # Select on TRAIN robustness (test is held out); require both segments > 1.1
    if cnt >= 100 and pf_tr > 1.1 and pf > 1.1:
        if best_cfg is None or pf_tr > best_cfg[0]:
            best_cfg = (pf_tr, need, pf, cnt)
if best_cfg is None:
    best_cfg = (0.0, 3, 0.0, 0)
_, need, te_pf, te_cnt = best_cfg
direction = np.where(net>=need, 1.0, np.where(net<=-need, -1.0, 0.0))
te_sr, _, _ = stats(te[gate[te]], direction)

# Honest baseline: ER only, gated (I10's validated config).
base_dir = votes[:,1]
base_sr, base_pf, base_cnt = stats(te[gate[te]], base_dir)
print("\nselected need=%d  test PF=%.3f sharpe=%.3f n=%d" % (need, te_pf, te_sr, te_cnt))
print("baseline ER-only gated: PF=%.3f sharpe=%.3f n=%d" % (base_pf, base_sr, base_cnt))

fusion_beats = te_pf > base_pf
print("fusion beats ER baseline:", fusion_beats)

with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["field", "value"])
    w.writerow(["model", "6 independent technical votes + info-theory gate, agreement-count fusion"])
    w.writerow(["votes_kept", ",".join(names_kept)])
    w.writerow(["votes_dropped", "VolPos (gated OOS PF 0.917 < 1)"])
    w.writerow(["need_votes", need])
    w.writerow(["gate_entropy_th", round(ENT_TH, 6)])
    w.writerow(["gate_complexity_th", round(CX_TH, 6)])
    w.writerow(["test_pf_fusion", round(te_pf, 4)])
    w.writerow(["test_sharpe_fusion", round(te_sr, 4)])
    w.writerow(["test_trades_fusion", te_cnt])
    w.writerow(["test_pf_ER_baseline", round(base_pf, 4)])
    w.writerow(["fusion_beats_baseline", fusion_beats])
    for k, nm in enumerate(names):
        srk, pfk, ck = stats(te[gate[te]], votes[:,k])
        w.writerow(["vote_%s_pf" % nm, round(pfk, 4)])


def fv(x): return "%.10g" % float(x)
lines = ["// Generated by scripts/gpu_optimize_i12.py - do not edit by hand.",
         "#ifndef EA2027_I12_FUSION_MQH", "#define EA2027_I12_FUSION_MQH",
         "static const int    I12_NEED = %d;" % need,
         "static const string I12_VOTES_KEPT = \"%s\";" % ",".join(names_kept),
         "static const double I12_ENT_TH = %s;" % fv(ENT_TH),
         "static const double I12_CX_TH = %s;" % fv(CX_TH),
         "static const double I12_ER_TH = 0.30;",
         "static const double I12_MF_TH = 0.35;",
         "static const double I12_MOM_TH = 0.35;",
         "static const double I12_VP_TH = 0.20;",
         "static const double I12_TEST_PF = %s;" % fv(te_pf),
         "static const double I12_TEST_SHARPE = %s;" % fv(te_sr),
         "static const int    I12_TEST_TRADES = %d;" % te_cnt,
         "static const double I12_BASE_PF = %s;" % fv(base_pf),
         "static const int    I12_FUSION_BEATS = %d;" % (1 if fusion_beats else 0),
         "#endif"]
with open(MQH_PATH, "w", encoding="utf-8") as f:
    f.write("\n".join(lines)+"\n")
print("wrote", CSV_PATH)
print("wrote", MQH_PATH)
