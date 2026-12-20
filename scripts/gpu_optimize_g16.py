"""EA2027-G16 full-throttle optimizer: GPU + CPU + RAM.

Search a large Donchian/SL/TP grid for a high-return config on real XAUUSD H1
history, exploiting all available compute without spawning child processes
(Windows background-shell safe):

  * GPU (CUDA): for each channel period, a 4D tensor [nSL, nTP, CHUNK, H]
    resolves every (SL,TP) trade outcome in parallel. Signals are processed in
    chunks to bound VRAM while keeping the GPU fully busy.
  * CPU (numpy vectorized): the top GPU candidates are re-scored on N
    contiguous walk-forward folds using vectorized numpy (no Python trade
    loops), so a fragile overfit combo is penalized.
  * RAM: full history arrays and per-trade reward tensors stay resident.

Writes the winner to config/g16_params.csv. Final truth is the real MT5 test.
"""
import csv
import datetime
import os
import time

import numpy as np
import torch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "config", "g16_params.csv")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

# Large grid: 13 * 6 * 8 = 624 combos (G15 was 144)
DONCHIAN = [3, 4, 5, 6, 8, 10, 12, 15, 18, 20, 25, 30, 40]
SL_ATR = [1.0, 1.5, 2.0, 2.5, 3.0, 4.0]
HORIZON = 60
CHUNK = 4000
FOLDS = 6
MIN_PF = 1.05
MIN_TRADES = 40
# Realistic proxy: spread cost per round turn in price points. Converted to
# ATR units per trade so the GPU reward stays in ATR-R multiples.
SPREAD_POINTS = 250.0
TP_ATR = [1.5, 2.0, 2.5, 3.0, 4.0, 6.0]   # cap at 6 (10 ATR never resolves -> fake 100% win)

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU not available; G16 optimizer requires CUDA")

dev = torch.device("cuda")
torch.cuda.init()
torch.set_num_threads(8)
print("GPU:", torch.cuda.get_device_name(0), flush=True)
print("CPU logical cores:", os.cpu_count(), "| torch threads:", torch.get_num_threads(), flush=True)
print("Grid combos:", len(DONCHIAN) * len(SL_ATR) * len(TP_ATR), flush=True)

# ---------------------- Data (kept in RAM) ----------------------
import MetaTrader5 as mt5
if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
si = mt5.symbol_info(SYMBOL)
point = float(si.point) if si is not None and si.point > 0 else 0.0001
mt5.shutdown()
if rates is None or len(rates) < 2000:
    raise RuntimeError("Not enough XAUUSD H1 history")

high_np = np.ascontiguousarray(rates["high"], dtype=np.float32)
low_np = np.ascontiguousarray(rates["low"], dtype=np.float32)
close_np = np.ascontiguousarray(rates["close"], dtype=np.float32)
n = len(close_np)
ram_mb = (high_np.nbytes + low_np.nbytes + close_np.nbytes) / (1024 * 1024)
print("Bars:", n, "| history RAM: %.1f MB | point: %g" % (ram_mb, point), flush=True)

high = torch.tensor(high_np, device=dev)
low = torch.tensor(low_np, device=dev)
close = torch.tensor(close_np, device=dev)


def atr_series(h, l, c, period=14):
    prev = torch.cat([c[:1], c[:-1]])
    tr = torch.maximum(h - l, torch.maximum(torch.abs(h - prev), torch.abs(l - prev)))
    k = torch.ones(period, device=dev) / period
    trp = torch.nn.functional.conv1d(tr.view(1, 1, -1), k.view(1, 1, -1), padding=period - 1)
    return trp.view(-1)


atr = atr_series(high, low, close)
step = torch.arange(1, HORIZON + 1, device=dev)
NO_HIT = HORIZON + 1
nSL, nTP = len(SL_ATR), len(TP_ATR)
sl_t = torch.tensor(SL_ATR, device=dev).view(-1, 1, 1)
tp_t = torch.tensor(TP_ATR, device=dev).view(1, -1, 1)

# ---------------------- GPU vectorized backtest ----------------------
results = []
t0 = time.time()
peak = 0.0
for p in DONCHIAN:
    idx = torch.arange(p + 1, n - HORIZON - 1, device=dev)
    ch_hi = torch.stack([high[idx - i] for i in range(1, p + 1)]).max(dim=0).values
    ch_lo = torch.stack([low[idx - i] for i in range(1, p + 1)]).min(dim=0).values
    entry = close[idx]
    atr_e = atr[idx]
    sig_mask = (entry > ch_hi) | (entry < ch_lo)
    sig_idx = torch.nonzero(sig_mask).view(-1)
    ns = int(sig_idx.numel())
    if ns < MIN_TRADES:
        continue

    # Accumulators over [nSL, nTP]
    total_acc = torch.zeros(nSL, nTP, device=dev)
    wins_acc = torch.zeros(nSL, nTP, device=dev)
    losses_acc = torch.zeros(nSL, nTP, device=dev)
    gw_acc = torch.zeros(nSL, nTP, device=dev)
    gl_acc = torch.zeros(nSL, nTP, device=dev)

    for cstart in range(0, ns, CHUNK):
        sub = sig_idx[cstart:cstart + CHUNK]
        cs = int(sub.numel())
        ent = entry[sub]                      # [cs]
        a = atr_e[sub]
        long_sig = (ent > ch_hi[sub])
        fh = torch.stack([high[idx[sub] + k] for k in range(1, HORIZON + 1)], dim=1)
        fl = torch.stack([low[idx[sub] + k] for k in range(1, HORIZON + 1)], dim=1)
        ent4 = ent.view(1, 1, cs, 1)
        fh4 = fh.view(1, 1, cs, HORIZON)
        fl4 = fl.view(1, 1, cs, HORIZON)
        ls = (sl_t * a.view(1, 1, cs)).unsqueeze(3)   # [nSL,1,cs,1]
        lt = (tp_t * a.view(1, 1, cs)).unsqueeze(3)   # [1,nTP,cs,1]
        lg = long_sig.view(1, 1, cs, 1)

        long_tp = fh4 >= (ent4 + lt)
        long_sl = fl4 <= (ent4 - ls)
        short_tp = fl4 <= (ent4 - lt)
        short_sl = fh4 >= (ent4 + ls)
        tpf = torch.where(lg, long_tp, short_tp)
        slf = torch.where(lg, long_sl, short_sl)
        tp_first = torch.where(tpf, step.view(1, 1, 1, HORIZON),
                               torch.full_like(step.view(1, 1, 1, HORIZON), NO_HIT)).min(dim=3).values
        sl_first = torch.where(slf, step.view(1, 1, 1, HORIZON),
                               torch.full_like(step.view(1, 1, 1, HORIZON), NO_HIT)).min(dim=3).values
        won = tp_first <= sl_first
        resolved = (tp_first <= HORIZON) | (sl_first <= HORIZON)
        tr = tp_t.view(1, nTP, 1).expand(nSL, nTP, cs)
        sr = sl_t.view(nSL, 1, 1).expand(nSL, nTP, cs)
        reward = torch.where(won & resolved, tr, torch.where(resolved, -sr, 0.0))
        # Spread cost in ATR units: (spread_points * point) / atr_per_trade.
        # This punishes high-frequency small-TP combos realistically.
        cost_atr = (SPREAD_POINTS * point) / torch.clamp(a.view(1, 1, cs), min=1e-6)
        reward = reward - cost_atr.expand(nSL, nTP, cs)

        total_acc += reward.sum(dim=2)
        wins_acc += (reward > 0).sum(dim=2).float()
        losses_acc += (reward < 0).sum(dim=2).float()
        gw_acc += torch.clamp(reward, min=0).sum(dim=2)
        gl_acc += torch.clamp(-reward, min=0).sum(dim=2)
        peak = max(peak, torch.cuda.max_memory_allocated() / (1024 * 1024))

    pf = gw_acc / torch.clamp(gl_acc, min=1e-6)
    wr = wins_acc / ns
    total_cpu = total_acc.cpu().numpy()
    pf_cpu = pf.cpu().numpy()
    wr_cpu = wr.cpu().numpy()
    for i, s in enumerate(SL_ATR):
        for j, t in enumerate(TP_ATR):
            results.append({"p": p, "sl": s, "tp": t,
                            "total": float(total_cpu[i, j]),
                            "pf": float(pf_cpu[i, j]), "wr": float(wr_cpu[i, j]),
                            "n": ns})
    print("  GPU p=%2d done | signals=%d | elapsed=%.0fs" % (p, ns, time.time() - t0), flush=True)

print("GPU backtest done in %.0fs | peak VRAM: %.0f MB | combos: %d"
      % (time.time() - t0, peak, len(results)), flush=True)

# ---------------------- Candidate ranking ----------------------
eligible = [r for r in results if r["n"] >= MIN_TRADES]
pool = eligible if eligible else results
# Stratify by TP so the candidate pool spans diverse reward/risk profiles
# (otherwise the barrier proxy always picks the largest TP which "always hits").
top = []
for t in TP_ATR:
    # Within each TP stratum, pick best GPU-total combo from several period
    # buckets so short/medium/long channels are all represented.
    for pmin, pmax in [(0, 6), (6, 16), (16, 100)]:
        bucket = [r for r in pool if abs(r["tp"] - t) < 1e-6 and pmin <= r["p"] < pmax]
        bucket.sort(key=lambda x: x["total"], reverse=True)
        top.extend(bucket[:2])
print("\nGPU top per TP stratum (%d candidates):" % len(top), flush=True)
for r in sorted(top, key=lambda x: x["total"], reverse=True)[:10]:
    print("  p=%2d sl=%.1f tp=%.1f gpu_total=%.1f gpu_wr=%.2f n=%d"
          % (r["p"], r["sl"], r["tp"], r["total"], r["wr"], r["n"]), flush=True)

# ---------------------- CPU walk-forward robustness (vectorized numpy) ----------------------
fold_bounds = np.linspace(0, n, FOLDS + 1).astype(int)


def score_fold(cand, lo, hi):
    p, s, t = cand["p"], cand["sl"], cand["tp"]
    h = high_np[lo:hi]; l = low_np[lo:hi]; c = close_np[lo:hi]
    m = len(c)
    if m < p + HORIZON + 30:
        return 0.0
    prev = np.concatenate((c[:1], c[:-1]))
    tr = np.maximum(h - l, np.maximum(np.abs(h - prev), np.abs(l - prev)))
    a_full = np.convolve(tr, np.ones(14, dtype=np.float32) / 14, mode="full")[:m]
    idx = np.arange(p + 1, m - HORIZON - 1)
    if len(idx) == 0:
        return 0.0
    ch_hi = np.stack([h[idx - i] for i in range(1, p + 1)]).max(axis=0)
    ch_lo = np.stack([l[idx - i] for i in range(1, p + 1)]).min(axis=0)
    e = c[idx]; a = a_full[idx]
    long_sig = e > ch_hi
    valid = (a > 0) & ((e > ch_hi) | (e < ch_lo))
    idx = idx[valid]; e = e[valid]; a = a[valid]; long_sig = long_sig[valid]
    if len(idx) == 0:
        return 0.0
    fh = np.stack([h[idx + k] for k in range(1, HORIZON + 1)], axis=1)
    fl = np.stack([l[idx + k] for k in range(1, HORIZON + 1)], axis=1)
    ent = e[:, None]; sl_d = (s * a)[:, None]; tp_d = (t * a)[:, None]
    ltp = fh >= ent + tp_d; lsl = fl <= ent - sl_d
    stp = fl <= ent - tp_d; ssl = fh >= ent + sl_d
    tpf = np.where(long_sig[:, None], ltp, stp)
    slf = np.where(long_sig[:, None], lsl, ssl)
    steps = np.arange(1, HORIZON + 1)[None, :]
    tp_first = np.where(tpf, steps, HORIZON + 1).min(axis=1)
    sl_first = np.where(slf, steps, HORIZON + 1).min(axis=1)
    won = tp_first <= sl_first
    resolved = (tp_first <= HORIZON) | (sl_first <= HORIZON)
    reward = np.where(won & resolved, t, np.where(resolved, -s, 0.0))
    cost = (SPREAD_POINTS * point) / np.maximum(a, 1e-6)
    reward = reward - cost
    return float(reward.sum())


print("\nCPU walk-forward robustness (%d folds, vectorized numpy)..." % FOLDS, flush=True)
t1 = time.time()
for cand in top:
    scores = [score_fold(cand, fold_bounds[f], fold_bounds[f + 1]) for f in range(FOLDS)]
    cand["fold_scores"] = scores
    cand["cpu_total"] = float(sum(scores))
    cand["worst_fold"] = float(min(scores))
    cand["pos_folds"] = int(sum(1 for x in scores if x > 0))
    # Score: favor steady positive total across folds, penalize negative folds.
    cand["robust"] = cand["cpu_total"] + 20.0 * cand["pos_folds"] + 0.5 * cand["worst_fold"]
print("CPU folds done in %.1fs" % (time.time() - t1), flush=True)

top.sort(key=lambda x: x["robust"], reverse=True)
print("\nTop 10 by CPU walk-forward robust score:", flush=True)
for r in top[:10]:
    print("  p=%2d sl=%.1f tp=%.1f cpu_total=%.1f worst=%.1f pos=%d/%d folds=%s"
          % (r["p"], r["sl"], r["tp"], r["cpu_total"], r["worst_fold"],
             r["pos_folds"], FOLDS,
             ",".join("%.0f" % x for x in r["fold_scores"])), flush=True)

best = top[0]
print("\nWINNER: p=%d sl=%.1f tp=%.1f | cpu_total=%.1f worst_fold=%.1f pos=%d/%d | gpu_total=%.1f n=%d"
      % (best["p"], best["sl"], best["tp"], best["cpu_total"], best["worst_fold"],
         best["pos_folds"], FOLDS, best["total"], best["n"]), flush=True)

with open(CONFIG, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["donchian", "sl_atr", "tp_atr", "gpu_total_atr", "cpu_walk_total",
                "worst_fold", "pos_folds", "source"])
    w.writerow([best["p"], best["sl"], best["tp"], round(best["total"], 2),
                round(best["cpu_total"], 2), round(best["worst_fold"], 2),
                best["pos_folds"], "cuda_4d_tensor_cpu_walkforward_xauusd_h1"])
print("Written:", CONFIG, flush=True)
print("Compute used: GPU peak %.0f MB VRAM | %d combos | CPU %d folds x %d cands | RAM %.1f MB history"
      % (peak, len(results), FOLDS, len(top), ram_mb), flush=True)
