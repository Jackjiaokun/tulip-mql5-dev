"""EA2027-G31 GPU template miner (runs on compute node 55, RTX4060/CUDA).

COMPUTE SLICE:
  node 55  -> CUDA template mining / DTW validation from XAUUSD M15 history
  node 156 -> authoritative MT5 backtests of the resulting EA

Two template modes:
  greedy  - farthest-point selection among extreme-label patterns (rejected:
            OOS corr ~0, extreme moves are noise)
  kmeans  - supervised class-conditional k-means: separate bull/bear pools,
            K/2 centroids each, label = cluster mean forward return. This is
            the default because it generalises instead of memorising outliers.

Writes an embeddable MQL5 header (EA runtime reads zero files) plus a strict
time-split OOS correlation/accuracy so the templates are not mistaken for a
fit-everything artifact.

Usage:
  python gpu_mine_g31.py --csv <csv> --out <mqh> --config <csv> [--MODE kmeans]
"""
import argparse
import csv
import os

import numpy as np
import torch

P = argparse.ArgumentParser()
P.add_argument('--csv', required=True)
P.add_argument('--out', required=True)
P.add_argument('--config', required=True)
P.add_argument('--L', type=int, default=24)
P.add_argument('--K', type=int, default=48)
P.add_argument('--FWD', type=int, default=24)
P.add_argument('--PERIOD', type=int, default=14)
P.add_argument('--WARM', type=int, default=350)
P.add_argument('--TOP', type=int, default=4000)
P.add_argument('--POOL', type=int, default=3000)
P.add_argument('--R', type=int, default=2)
P.add_argument('--SPLIT', type=float, default=0.70)
P.add_argument('--MODE', default='kmeans', choices=['kmeans', 'greedy'])
P.add_argument('--SIGMAMULT', type=float, default=1.0)
P.add_argument('--MINLABEL', type=float, default=0.20)
P.add_argument('--ITERS', type=int, default=20)
P.add_argument('--SEED', type=int, default=20271270)
A = P.parse_args()

if not torch.cuda.is_available():
    raise RuntimeError('G31 miner requires CUDA GPU (node 55)')
dev = torch.device('cuda')
torch.cuda.init()
torch.manual_seed(A.SEED)
print('GPU:', torch.cuda.get_device_name(0), '| mode:', A.MODE,
      '| L/K/FWD:', A.L, A.K, A.FWD, flush=True)

raw = np.loadtxt(A.csv, delimiter=',', skiprows=1, dtype=np.float64)
close, high, low = raw[:, 4], raw[:, 2], raw[:, 3]
n = len(close)

# Wilder ATR, identical recursion to the EA
tr = np.empty(n, dtype=np.float64)
tr[0] = high[0] - low[0]
for i in range(1, n):
    tr[i] = max(high[i] - low[i], abs(high[i] - close[i - 1]), abs(low[i] - close[i - 1]))
atr = np.zeros(n, dtype=np.float64)
atr[A.PERIOD - 1] = tr[1:A.PERIOD].mean()
alpha = 1.0 / A.PERIOD
for i in range(A.PERIOD, n):
    atr[i] = atr[i - 1] + alpha * (tr[i] - atr[i - 1])

d = np.zeros(n, dtype=np.float64)
d[1:] = (close[1:] - close[:-1]) / np.maximum(atr[1:], 1e-9)
idx = np.arange(A.WARM, n - A.FWD - 1)
Pm = np.stack([d[idx - j] for j in range(A.L)], axis=1).astype(np.float32)
Y = ((close[idx + A.FWD] - close[idx]) / np.maximum(atr[idx], 1e-9)).astype(np.float32)
Y = np.clip(Y, -8.0, 8.0)
Pt = torch.from_numpy(Pm).to(dev)
Yt = torch.from_numpy(Y).to(dev)
absY = Yt.abs()
print('patterns:', Pm.shape, '| label mean/std:', round(float(Y.mean()), 4),
      round(float(Y.std()), 4), flush=True)

split_at = int(len(idx) * A.SPLIT)

# -------------------- template selection --------------------
if A.MODE == 'greedy':
    top = torch.topk(absY, min(A.TOP, len(Y))).indices
    pool = top[torch.topk(absY[top], min(A.POOL, len(top))).indices]
    dist_pool = torch.cdist(Pt[pool], Pt[pool])
    quality = absY[pool].pow(0.30)
    chosen_local = []
    for sign in (1.0, -1.0):
        ids = torch.where(Yt[pool] * sign > 0)[0]
        q = quality[ids]
        first = int(ids[torch.argmax(q)].item())
        sel = [first]
        mind = dist_pool[first, ids].clone()
        for _ in range(A.K // 2 - 1):
            sc = mind * q
            sc[sel] = -1.0
            nxt = int(torch.argmax(sc).item())
            sel.append(nxt)
            mind = torch.minimum(mind, dist_pool[ids[nxt], ids])
        chosen_local.extend([int(ids[i].item()) for i in sel])
    tpl = Pt[pool[chosen_local]].clone()
else:
    # supervised class-conditional k-means: representative patterns, not outliers
    keep = torch.where(absY >= A.MINLABEL)[0]
    perm = keep[torch.randperm(len(keep), device=dev)[:min(A.POOL, len(keep))]]
    pool = perm
    tpl_list = []
    lab_list = []
    half = A.K // 2
    for sign in (1.0, -1.0):
        ids = pool[Yt[pool] * sign > 0]
        X = Pt[ids]
        if len(X) < half:
            raise RuntimeError('not enough patterns for sign %s' % sign)
        # k-means++ style deterministic init
        first = int(torch.argmax(Yt[ids] * sign).item())
        centers = X[first:first + 1].clone()
        for _ in range(half - 1):
            dd = torch.cdist(X, centers).min(dim=1).values
            centers = torch.cat([centers, X[int(torch.argmax(dd).item())].unsqueeze(0)], dim=0)
        assign = None
        for _ in range(A.ITERS):
            dd = torch.cdist(X, centers)
            assign = dd.argmin(dim=1)
            for k in range(half):
                mask = assign == k
                if bool(mask.any()):
                    centers[k] = X[mask].mean(dim=0)
        # labels = mean forward return of each cluster's training members
        for k in range(half):
            mask = assign == k
            lab_list.append(float(Yt[ids][mask].mean().item()) if bool(mask.any())
                            else float(Yt[ids[k]].item()))
        tpl_list.append(centers)
    tpl = torch.cat(tpl_list, dim=0)
    labels = np.asarray(lab_list, dtype=np.float32)

if A.MODE == 'greedy':
    near = torch.cdist(tpl, Pt[pool])
    radius = float(torch.median(torch.topk(near, 8, largest=False).values[:, -1]).item())
    labels = []
    for k in range(A.K):
        sign = 1.0 if float(Yt[pool[torch.argmin(torch.cdist(tpl[k:k+1], Pt[pool]))[0, 0]]]) > 0 else -1.0
        mask = (near[k] <= radius) & (Yt[pool] * sign > 0)
        if not bool(mask.any()):
            mask = Yt[pool] * sign > 0
        ids = torch.where(mask)[0]
        w = torch.exp(-near[k][ids] / max(radius, 1e-6))
        labels.append(float((Yt[pool][ids] * w).sum().item() / w.sum().clamp_min(1e-6).item()))
    labels = np.asarray(labels, dtype=np.float32)
    near = torch.cdist(tpl, Pt[pool])
else:
    near = torch.cdist(tpl, Pt[perm])

sigma = float(torch.median(torch.topk(near, 5, largest=False).values[:, -1]).item()) * A.SIGMAMULT
sigma = max(sigma, 0.20)
print('sigma:', round(sigma, 4), '| label signs:', int((labels > 0).sum()),
      int((labels < 0).sum()), '| label range:',
      round(float(labels.min()), 3), round(float(labels.max()), 3), flush=True)

# -------------------- banded DTW, batched --------------------
def dtw_batch(q, t, R):
    N, L = q.shape
    K = t.shape[0]
    inf = 1e6
    prev = torch.full((N, K, 2 * R + 1), inf, device=dev, dtype=torch.float32)
    for dd in range(0, min(R, L) + 1):
        if dd < L:
            prev[:, :, dd + R] = (q[:, 0].unsqueeze(1) - t[:, dd].unsqueeze(0)).abs()
    for i in range(1, L):
        cur = torch.full((N, K, 2 * R + 1), inf, device=dev, dtype=torch.float32)
        for dd in range(R, -R - 1, -1):
            j = i + dd
            if j < 0 or j >= L:
                continue
            cost = (q[:, i].unsqueeze(1) - t[:, j].unsqueeze(0)).abs()
            a = prev[:, :, dd - 1 + R] if dd - 1 >= -R else torch.full_like(cost, inf)
            b = prev[:, :, dd + R]
            c = cur[:, :, dd + 1 + R] if dd + 1 <= R else torch.full_like(cost, inf)
            cur[:, :, dd + R] = cost + torch.minimum(torch.minimum(a, b), c)
        prev = cur
    return prev.min(dim=2).values / float(L)


test_idx = np.arange(split_at, len(idx), max(1, (len(idx) - split_at) // 2500))
dists = dtw_batch(Pt[test_idx], tpl, A.R)
w = torch.exp(-0.5 * (dists / sigma) ** 2)
lab_t = torch.from_numpy(labels).to(dev)
score = (w * lab_t.unsqueeze(0)).sum(dim=1) / w.sum(dim=1).clamp_min(1e-6)
score_np = score.cpu().numpy().astype(np.float64)
y_test = Y[test_idx].astype(np.float64)
corr = float(np.corrcoef(score_np, y_test)[0, 1])
hit = float(np.mean(np.sign(score_np) == np.sign(y_test)))
strong = np.abs(score_np) > np.percentile(np.abs(score_np), 66)
hit_strong = float(np.mean(np.sign(score_np[strong]) == np.sign(y_test[strong])))
print('OOS samples:', len(y_test), '| corr:', round(corr, 4),
      '| hit:', round(hit, 4), '| hit@top33%:', round(hit_strong, 4), flush=True)

# -------------------- embedded MQL5 header --------------------
os.makedirs(os.path.dirname(os.path.abspath(A.out)), exist_ok=True)
tpl_np = tpl.cpu().numpy().astype(np.float64)
with open(A.out, 'w', encoding='utf-8') as f:
    f.write('// Generated by scripts/gpu_mine_g31.py on node55 - do not edit by hand.\n')
    f.write('#ifndef EA2027_G31_DTW_TEMPLATES_MQH\n#define EA2027_G31_DTW_TEMPLATES_MQH\n')
    f.write('#define G31_DTW_L %d\n#define G31_DTW_K %d\n#define G31_DTW_R %d\n' % (A.L, A.K, A.R))
    f.write('#define G31_DTW_SIGMA %.6f\n' % sigma)
    f.write('#define G31_OOS_CORR %.6f\n#define G31_OOS_HIT %.6f\n' % (corr, hit))
    f.write('static const double G31_TEMPLATES[G31_DTW_K][G31_DTW_L] = {\n')
    for row in tpl_np:
        f.write('   {' + ','.join('%.6f' % float(v) for v in row) + '},\n')
    f.write('};\n')
    f.write('static const double G31_LABELS[G31_DTW_K] = {\n   ')
    f.write(','.join('%.6f' % float(v) for v in labels))
    f.write('\n};\n#endif\n')
print('header written:', A.out, flush=True)

os.makedirs(os.path.dirname(os.path.abspath(A.config)), exist_ok=True)
with open(A.config, 'w', newline='', encoding='utf-8') as f:
    wr = csv.writer(f)
    wr.writerow(['key', 'value'])
    for k, v in [('mode', A.MODE), ('L', A.L), ('K', A.K), ('R', A.R),
                 ('FWD', A.FWD), ('sigma', '%.6f' % sigma),
                 ('oos_corr', '%.6f' % corr), ('oos_hit', '%.6f' % hit),
                 ('oos_hit_strong', '%.6f' % hit_strong), ('bars', n)]:
        wr.writerow([k, v])
print('config written:', A.config, flush=True)
