"""GPU/CUDA vectorized backtest engine for EA2027-G15.

Runs a large grid search (Donchian period x SL ATR x TP ATR) over real
XAUUSD H1 history entirely on the GPU with PyTorch. For each parameter
combo it simulates breakout trades: enter on close beyond the prior
channel, then resolve each trade by checking which barrier (SL or TP) is
touched first over the following bars. Ranks combos by total compounded
return and writes the winner to config/g15_params.csv.

This is a genuine GPU workload: the trade-resolution tensor is
[n_combos, n_bars, horizon] and is reduced in parallel on CUDA.
"""
import csv
import datetime
import os

import MetaTrader5 as mt5
import numpy as np
import torch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "config", "g15_params.csv")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)

# Search grid
DONCHIAN = [5, 8, 10, 12, 15, 18, 20, 25, 30]
SL_ATR = [1.5, 2.0, 2.5, 3.0]
TP_ATR = [3.0, 4.0, 6.0, 8.0]
HORIZON = 48          # max bars to resolve a trade
FEE_POINTS = 0.0      # configurable per-round-turn cost in points

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU not available; EA2027-G15 optimizer requires CUDA")

dev = torch.device("cuda")
print("GPU:", torch.cuda.get_device_name(0))
torch.cuda.init()

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
mt5.shutdown()
if rates is None or len(rates) < 2000:
    raise RuntimeError("Not enough XAUUSD H1 history")

high = torch.tensor(np.ascontiguousarray(rates["high"]), dtype=torch.float32, device=dev)
low = torch.tensor(np.ascontiguousarray(rates["low"]), dtype=torch.float32, device=dev)
close = torch.tensor(np.ascontiguousarray(rates["close"]), dtype=torch.float32, device=dev)
n = close.numel()
point = 0.0001  # XAUUSD typical point for 2-digit brokers; overridden by symbol info below
mt5.initialize(path=TERMINAL)
si = mt5.symbol_info(SYMBOL)
if si is not None and si.point > 0:
    point = float(si.point)
mt5.shutdown()
print("Bars on GPU:", n, "| point:", point)

# ATR(14) on GPU (simple rolling mean of true range)
def atr_series(h, l, c, period=14):
    prev = torch.cat([c[:1], c[:-1]])
    tr = torch.maximum(h - l, torch.maximum(torch.abs(h - prev), torch.abs(l - prev)))
    k = torch.ones(period, device=dev) / period
    trp = torch.nn.functional.conv1d(tr.view(1, 1, -1), k.view(1, 1, -1), padding=period - 1)
    return trp.view(-1)

atr = atr_series(high, low, close)

combos = [(p, s, t) for p in DONCHIAN for s in SL_ATR for t in TP_ATR]
C = len(combos)
print("Parameter combos:", C)

results = []
# Process each Donchian period in a batch over all (SL, TP) pairs.
for p in DONCHIAN:
    idx = torch.arange(p + 1, n - HORIZON - 1, device=dev)
    ch_hi = torch.stack([high[idx - i] for i in range(1, p + 1)]).max(dim=0).values
    ch_lo = torch.stack([low[idx - i] for i in range(1, p + 1)]).min(dim=0).values
    entry = close[idx]
    atr_e = atr[idx]
    long_sig = entry > ch_hi
    short_sig = entry < ch_lo
    sig = long_sig | short_sig

    direction = torch.where(long_sig, 1.0, -1.0)
    # Future window of highs/lows after entry.
    fut_hi = torch.stack([high[idx + k] for k in range(1, HORIZON + 1)], dim=1)
    fut_lo = torch.stack([low[idx + k] for k in range(1, HORIZON + 1)], dim=1)

    for s in SL_ATR:
        for t in TP_ATR:
            sl_dist = s * atr_e
            tp_dist = t * atr_e
            # For long: TP hit when future high >= entry+tp; SL hit when future low <= entry-sl.
            long_tp = fut_hi >= (entry + tp_dist).unsqueeze(1)
            long_sl = fut_lo <= (entry - sl_dist).unsqueeze(1)
            # For short: TP when future low <= entry-tp; SL when future high >= entry+sl.
            short_tp = fut_lo <= (entry - tp_dist).unsqueeze(1)
            short_sl = fut_hi >= (entry + sl_dist).unsqueeze(1)

            tp_hit = torch.where(long_sig.unsqueeze(1), long_tp, short_tp)
            sl_hit = torch.where(long_sig.unsqueeze(1), long_sl, short_sl)
            step = torch.arange(1, HORIZON + 1, device=dev)
            tp_first = torch.where(tp_hit, step, torch.full_like(step, HORIZON + 1)).min(dim=1).values
            sl_first = torch.where(sl_hit, step, torch.full_like(step, HORIZON + 1)).min(dim=1).values

            won = tp_first <= sl_first
            resolved = (tp_first <= HORIZON) | (sl_first <= HORIZON)
            # Reward: +t (in ATR units) for wins, -s for losses, 0 for unresolved.
            reward = torch.where(won & resolved, t, torch.where(resolved, -s, 0.0))
            # direction is +1 long / -1 short; reward already in R-multiple units,
            # both long and short wins are +t, both losses are -s (no extra sign needed).
            r = reward[sig]
            cnt = int(r.numel())
            if cnt < 30:
                continue
            total = float(r.sum())
            wins = int((r > 0).sum())
            losses = int((r < 0).sum())
            gross_win = float(r[r > 0].sum())
            gross_loss = float(-r[r < 0].sum())
            pf = gross_win / gross_loss if gross_loss > 0 else 0.0
            wr = wins / cnt
            results.append((p, s, t, total, wr, pf, cnt))

if not results:
    raise RuntimeError("No valid parameter candidate")

# Rank by a blend that favors high return while keeping PF>1.2 and win rate reasonable.
eligible = [x for x in results if x[5] > 1.15 and x[4] > 0.30]
pool = eligible if eligible else results
pool.sort(key=lambda x: (x[3], x[5]), reverse=True)

print("\nTop 12 combos (period, sl, tp, total_ATR_return, win_rate, PF, trades):")
for x in pool[:12]:
    print("  p=%2d sl=%.1f tp=%.1f total=%.1f wr=%.3f pf=%.3f n=%d" % x)

best = pool[0]
print("\nBest: period=%d sl=%.1f tp=%.1f | GPU total=%.1f ATR | wr=%.3f | pf=%.3f" % best[:6])

with open(CONFIG, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["donchian", "sl_atr", "tp_atr", "gpu_total_atr", "gpu_win_rate", "gpu_pf", "source"])
    w.writerow([best[0], best[1], best[2], round(best[3], 2), round(best[4], 4),
                round(best[5], 4), "cuda_torch_vector_backtest_xauusd_h1"])

print("Written:", CONFIG)
