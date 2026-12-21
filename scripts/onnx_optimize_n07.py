"""Fast Python pre-optimizer for ONNX slot 7 (N07).

Purpose: shrink the MT5 optimizer search space. Loads the trained N07 model
via onnxruntime, replays real XAUUSD H1 bars with a simplified bar-level
model (breakeven engine included), and grid-searches the key EA inputs for a
high-win-rate / low-drawdown region. Outputs candidate ranges to feed the
MT5 genetic optimizer (Optimization=1).

This is a PRE-optimizer only: final numbers must be confirmed by the MT5
strategy tester (spread, stops, real tick handling).

Usage:
  python scripts/onnx_optimize_n07.py
"""
import datetime
import itertools
import json
import os

import numpy as np
import onnxruntime as ort
import MetaTrader5 as mt5

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL = os.path.join(ROOT, "models", "EA2027_N07.onnx")
META = os.path.join(ROOT, "config", "onnx_n07.json")
OUT = os.path.join(ROOT, "config", "onnx_n07_opt.json")

TERMINAL = r"D:\MetaTrader 5 EXNESS\terminal64.exe"
SYMBOL = "XAUUSD"
START = datetime.datetime(2021, 10, 15)
END = datetime.datetime(2026, 10, 9)
COST_R = 0.05


def ema(x, p):
    a = 2.0 / (p + 1.0); out = np.empty_like(x); out[0] = x[0]
    for i in range(1, len(x)): out[i] = a * x[i] + (1 - a) * out[i - 1]
    return out

def trange(h, l, c):
    prev = np.concatenate(([c[0]], c[:-1]))
    return np.maximum.reduce([h - l, np.abs(h - prev), np.abs(l - prev)])

def wilder(x, p):
    out = np.empty_like(x); out[0] = x[0]; a = 1.0 / p
    for i in range(1, len(x)): out[i] = out[i - 1] + a * (x[i] - out[i - 1])
    return out

def rsi(c, p=14):
    d = np.diff(c, prepend=c[0]); g = wilder(np.maximum(d, 0), p); ls = wilder(np.maximum(-d, 0), p)
    rs = np.divide(g, ls, out=np.ones_like(g), where=ls > 1e-12)
    r = 100 - 100 / (1 + rs); r[(g + ls) < 1e-12] = 50
    return r

def rh(h, p):
    o = np.empty_like(h)
    for i in range(len(h)): o[i] = h[max(0, i - p + 1):i + 1].max()
    return o

def rl(l, p):
    o = np.empty_like(l)
    for i in range(len(l)): o[i] = l[max(0, i - p + 1):i + 1].min()
    return o

def lag(a, k):
    o = np.empty_like(a); o[:k] = a[0]; o[k:] = a[:-k]; return o

def features(o, h, l, c):
    n = len(c); a14 = wilder(trange(h, l, c), 14); a50 = wilder(trange(h, l, c), 50)
    a = np.where(a14 > 1e-9, a14, 1e-9); e20 = ema(c, 20); e50 = ema(c, 50); r14 = rsi(c, 14)
    hh20, ll20 = rh(h, 20), rl(l, 20); hh50, ll50 = rh(h, 50), rl(l, 50)
    f = np.zeros((n, 12), dtype=np.float32)
    f[:, 0] = (c - lag(c, 1)) / a; f[:, 1] = (c - lag(c, 5)) / a; f[:, 2] = (c - lag(c, 20)) / a
    f[:, 3] = (r14 - 50) / 50; f[:, 4] = (c - e20) / a; f[:, 5] = (c - e50) / a
    f[:, 6] = (e20 - e50) / a; f[:, 7] = (e20 - lag(e20, 5)) / a; f[:, 8] = a14 / c * 1000
    f[:, 9] = 2 * (c - ll20) / np.maximum(hh20 - ll20, 1e-9) - 1
    f[:, 10] = a14 / np.maximum(a50, 1e-9) - 1
    f[:, 11] = 2 * (c - ll50) / np.maximum(hh50 - ll50, 1e-9) - 1
    return f, a14


def backtest(probs, o, h, l, c, atr, buy_p, sell_p, be_atr, be_lock, sl_atr, tp_atr, h4_dir, start=360):
    """Bar-level long/short with breakeven. Returns (win, pf, ret, dd, n)."""
    eq, peak, dd = 1.0, 1.0, 0.0
    wins = losses = 0; n = 0
    i = start
    while i < len(c) - 1:
        p = probs[i]; d = 0
        if p > buy_p and h4_dir[i] > 0: d = 1
        elif p < sell_p and h4_dir[i] < 0: d = -1
        if d == 0:
            i += 1; continue
        entry = o[i + 1]; sd = max(sl_atr * atr[i], 1e-9); be_trig = be_atr * atr[i]
        stop = entry - d * sd; limit = entry + d * tp_atr * sd
        be_done = False; exit_r = None
        for j in range(i + 1, min(i + 30, len(c))):
            if d > 0:
                if l[j] <= stop: exit_r = (stop - entry) / sd; break
                if h[j] >= limit: exit_r = (limit - entry) / sd; break
                if not be_done and (c[j] - entry) >= be_trig:
                    stop = entry + be_lock * 1e-3 * sd; be_done = True
            else:
                if h[j] >= stop: exit_r = (entry - stop) / sd; break
                if l[j] <= limit: exit_r = (entry - limit) / sd; break
                if not be_done and (entry - c[j]) >= be_trig:
                    stop = entry - be_lock * 1e-3 * sd; be_done = True
        if exit_r is None: exit_r = d * (c[min(i + 30, len(c) - 1)] - entry) / sd
        net = exit_r - COST_R
        eq *= (1 + 0.01 * net); peak = max(peak, eq); dd = max(dd, 1 - eq / peak)
        if net > 0: wins += 1
        else: losses += 1
        n += 1; i = j + 1
    if n == 0: return (0, 0, 1.0, 0.0, 0)
    pf = wins / max(losses, 1) * ((np.mean([1]) if False else 1))
    return (wins / n, pf, eq, dd, n)


def main():
    if not mt5.initialize(path=TERMINAL): raise RuntimeError("mt5 init failed")
    rates = mt5.copy_rates_range(SYMBOL, mt5.TIMEFRAME_H1, START, END); mt5.shutdown()
    o = np.array([r["open"] for r in rates], dtype=np.float64)
    h = np.array([r["high"] for r in rates], dtype=np.float64)
    l = np.array([r["low"] for r in rates], dtype=np.float64)
    c = np.array([r["close"] for r in rates], dtype=np.float64)
    f, atr = features(o, h, l, c)
    meta = json.load(open(META, encoding="utf-8"))
    sess = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"])
    probs = sess.run(["prob"], {"features": f.astype(np.float32)})[0]
    # H4 direction proxy: close vs EMA200 on H1 (approximation of H4 trend gate).
    e200 = ema(c, 200); h4_dir = np.where(c > e200, 1, -1).astype(np.int32)

    grid = {
        "buy_p": [0.55, 0.58, 0.62], "sell_p": [0.42, 0.45, 0.48],
        "be_atr": [0.05, 0.10, 0.20], "be_lock_points": [30, 50, 90],
        "sl_atr": [1.5, 2.0], "tp_atr": [2.0, 3.0],
    }
    results = []
    keys = list(grid)
    for combo in itertools.product(*[grid[k] for k in keys]):
        p = dict(zip(keys, combo))
        win, pf, eq, dd, n = backtest(probs, o, h, l, c, atr, p["buy_p"], p["sell_p"],
                                       p["be_atr"], p["be_lock_points"], p["sl_atr"], p["tp_atr"], h4_dir)
        if n < 40: continue
        # objective: high win rate + low drawdown, require pf>1
        score = win - 0.3 * dd + 0.02 * min(np.log(max(eq, 1)), 3)
        if pf > 1.0: results.append((score, win, pf, eq, dd, n, p))
    results.sort(key=lambda x: -x[0])
    print("Top 8 (score, win, pf, ret, dd, n, params):")
    for r in results[:8]:
        print("%.3f win=%.3f pf=%.2f eq=%.3f dd=%.3f n=%d %s" % (r[0], r[1], r[2], r[3], r[4], r[5], r[6]))
    top = results[:5]
    out = {
        "purpose": "N07 pre-optimization ranges for MT5 genetic optimizer",
        "note": "proxy backtest; confirm with MT5 tester Optimization=1 Model=2",
        "top": [{"score": r[0], "win": r[1], "pf": float(r[2]), "equity": r[3], "dd": r[4], "n": r[5], "params": r[6]} for r in top],
        "suggested_ranges": {
            "InpBuyProb": sorted(set(r[6]["buy_p"] for r in top)),
            "InpSellProb": sorted(set(r[6]["sell_p"] for r in top)),
            "InpBreakevenAtr": sorted(set(r[6]["be_atr"] for r in top)),
            "InpBreakevenLock": sorted(set(r[6]["be_lock_points"] for r in top)),
            "InpSlAtr": sorted(set(r[6]["sl_atr"] for r in top)),
            "InpTpAtr": sorted(set(r[6]["tp_atr"] for r in top)),
        },
    }
    json.dump(out, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print("Wrote", OUT)


if __name__ == "__main__":
    main()
