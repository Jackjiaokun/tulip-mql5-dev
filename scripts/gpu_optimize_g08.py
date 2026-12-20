"""GPU/CUDA parameter search for EA2027-G08.

Uses PyTorch CUDA to scan Donchian periods over real XAUUSD H1 history
downloaded from MetaTrader 5, and writes the winner to config/g08_params.csv.
"""
import csv
import datetime
import math
import os

import MetaTrader5 as mt5
import numpy as np
import torch

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "config", "g08_params.csv")
TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)
PERIODS = [5, 10, 15, 20, 25, 30, 40, 50]

if not torch.cuda.is_available():
    raise RuntimeError("CUDA GPU not available; EA2027-G08 optimizer requires CUDA")

dev = torch.device("cuda")
print("GPU:", torch.cuda.get_device_name(0))

if not mt5.initialize(path=TERMINAL):
    raise RuntimeError("MT5 initialize failed: %s" % (mt5.last_error(),))
rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END)
mt5.shutdown()
if rates is None or len(rates) < 1000:
    raise RuntimeError("Not enough XAUUSD H1 history")

high = torch.tensor(np.ascontiguousarray(rates["high"]), dtype=torch.float32, device=dev)
low = torch.tensor(np.ascontiguousarray(rates["low"]), dtype=torch.float32, device=dev)
close = torch.tensor(np.ascontiguousarray(rates["close"]), dtype=torch.float32, device=dev)
n = close.numel()
print("Bars on GPU:", n)

results = []
for p in PERIODS:
    idx = torch.arange(p + 1, n - 6, device=dev)
    hi = torch.stack([high[idx - i] for i in range(1, p + 1)]).max(dim=0).values
    lo = torch.stack([low[idx - i] for i in range(1, p + 1)]).min(dim=0).values

    long_sig = close[idx] > hi
    short_sig = close[idx] < lo
    fwd = (close[idx + 5] - close[idx]) / close[idx]
    r = torch.where(long_sig, fwd, torch.where(short_sig, -fwd, torch.zeros_like(fwd)))
    active = long_sig | short_sig
    r = r[active]
    count = int(r.numel())
    if count < 50:
        continue
    mean = float(r.mean())
    std = float(r.std(unbiased=False))
    sharpe = mean / std * math.sqrt(count) if std > 0 else 0.0
    results.append((p, sharpe, mean, count))

if not results:
    raise RuntimeError("No valid parameter candidate")

for r in results:
    print("  period=%d sharpe=%.3f mean=%.6f signals=%d" % r)

results.sort(key=lambda x: x[1], reverse=True)
best = results[0]
print("Best Donchian period: %d | GPU Sharpe: %.3f | mean ret: %.6f | signals: %d" % best)

with open(CONFIG, "w", newline="", encoding="ascii") as f:
    w = csv.writer(f)
    w.writerow(["donchian", "sl_atr", "tp_atr", "chandelier_atr", "gpu_sharpe", "source"])
    w.writerow([best[0], 2.0, 6.0, 3.0, round(best[1], 4), "cuda_torch_xauusd_h1"])

print("Written:", CONFIG)
