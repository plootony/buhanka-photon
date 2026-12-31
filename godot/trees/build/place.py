"""Расстановка деревьев по карте местности. Пишет trees/data/forest.bin и forest.json, их читает trees/trees.gd.
  python3 -I trees/build/place.py        (заново после любой правки land/build/build_land.py, моделей или линии столбов)
Участок до s = 3000 (z > CUT) утверждён и лежит готовым в forest_old.npz; заново считается только то, что дальше.
Рассадить всё с нуля: place.py --fresh.
Места у дороги — в координатах (s — путь, x — от оси, вправо плюс), как в Land.road_at."""
import json, os, re, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.join(HERE, "..", "..")
land = json.load(open(f"{ROOT}/land/land.json")); nx, nz, x0, z0, CELL = land["nx"], land["nz"], land["x0"], land["z0"], land["cell"]
grid = lambda n, t: np.fromfile(f"{ROOT}/land/{n}.bin", t).reshape(nz, nx).astype(float)
H = grid("height", "<f4"); WOOD = grid("wood", "u1") / 255; ROAD = grid("road", "u1") / 4; SHORE = (grid("shore", "u1") - 128) / 2
road = np.array(land["road"]); STEP = land["step"]; S = np.arange(len(road)) * STEP
info = json.load(open(f"{ROOT}/trees/data/trees.json")); K = [r["name"] for r in info]
REACH, HIGH = np.array([r["reach"] for r in info]), np.array([r["height"] for r in info])
FRESH = "--fresh" in sys.argv; CUT = -2690.0; rng = np.random.default_rng(48 if FRESH else 49)
TOWN = (-80, 235, -3560, -3110)  # площадка городка: там сажает town/
SMALL, BIG, NEAR = 24.0, 256.0, 260.0  # участок моделей, участок картинок, дальше NEAR от дороги моделей нет


def at(g, x, z):
    u, v = np.clip((x - x0) / CELL, 0, nx - 1.001), np.clip((z - z0) / CELL, 0, nz - 1.001); i, j = u.astype(int), v.astype(int); f, h = u - i, v - j
    return (g[j, i] * (1 - f) + g[j, i + 1] * f) * (1 - h) + (g[j + 1, i] * (1 - f) + g[j + 1, i + 1] * f) * h


def ss(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def noise(x, z, scale, seed):
    r = np.random.default_rng(seed).random((256, 256)); u, v = x / scale + 1000, z / scale + 1000; i, j = np.floor(u).astype(int), np.floor(v).astype(int); f, g = u - i, v - j
    f, g = f * f * (3 - 2 * f), g * g * (3 - 2 * g); q = lambda a, b: r[(j + b) % 256, (i + a) % 256]
    return (q(0, 0) * (1 - f) + q(1, 0) * f) * (1 - g) + (q(0, 1) * (1 - f) + q(1, 1) * f) * g


def spot(s, off):
    """(s, x) → мир."""
    s = np.asarray(s, float); p = np.stack([np.interp(s, S, road[:, k]) for k in (0, 2)], -1); q = np.stack([np.interp(s + 1, S, road[:, k]) - np.interp(s - 1, S, road[:, k]) for k in (0, 2)], -1)
    q /= np.linalg.norm(q, axis=-1, keepdims=True); return p + np.stack([-q[..., 1], q[..., 0]], -1) * np.asarray(off)[..., None]


# --- случайный лес: сетка со сдвигом
G = 3.7
gx, gz = np.meshgrid(np.arange(x0, x0 + (nx - 1) * CELL, G), np.arange(z0, z0 + (nz - 1) * CELL if FRESH else CUT, G))
x, z = (gx + rng.uniform(0, G, gx.shape)).ravel(), (gz + rng.uniform(0, G, gz.shape)).ravel()
ok = (x < x0 + (nx - 1) * CELL) & (z < (z0 + (nz - 1) * CELL if FRESH else CUT)); x, z = x[ok], z[ok]
order = np.argsort(road[:, 2]); s = np.interp(z, road[order, 2], S[order]); off = x - np.interp(z, road[order, 2], road[order, 0])
rd, sh, wd = at(ROAD, x, z), at(SHORE, x, z), at(WOOD, x, z)
clump = noise(x, z, 17, 1) * 0.6 + noise(x, z, 41, 2) * 0.4
p = wd * (0.20 + 0.75 * ss(0.36, 0.62, clump))
lake = (off > 0) & (off < 220) & (s < 900)
p *= np.where(lake, 0.42, 1.0)  # к озеру редко: виден закат
p = np.where((off > 0) & (off < 220) & (s > 330) & (s < 640), p * 0.55, p)
p = np.where((off < 0) & (off > -32) & (s > 375) & (s < 500), p * 0.30, p)  # справа за камерой место 48 — небо над поворотом
p = np.where((off > 0) & (off < 30) & (s > 385) & (s < 500), p * 0.12, p)
p = np.maximum(p, np.where((off < -14) & (off > -120) & (s > 900) & (s < 1500), 0.012 + 0.10 * ss(0.62, 0.72, noise(x, z, 30, 5)), 0))  # склон: одиночки и кучки
p = np.maximum(p, np.where((s > 1445) & (s < 2030) & (rd > 9) & (rd < 45), 0.10 + 0.25 * ss(0.45, 0.6, clump), 0) * ss(2, 8, sh))  # подъём, ночь: кроны по сторонам
# долина с холма (место 47): стена елей и берёз слева внизу, луг перед ней
c0 = spot(2002.0, 1.75); d0 = spot(2030.0, 0.0) - spot(2002.0, 0.0); d0 /= np.linalg.norm(d0)
fw, lt = (x - c0[0]) * d0[0] + (z - c0[1]) * d0[1], -(x - c0[0]) * d0[1] + (z - c0[1]) * d0[0]  # вперёд, вправо
ang = lt / np.maximum(fw, 1)
edge = np.interp(ang, [-1.1, -0.75, -0.35, -0.1], [54, 62, 80, 126]) + 11 * np.sin(lt / 17) + 7 * np.sin(lt / 7)  # опушка уходит вдаль наискось
wall = ss(-6, 8, fw - edge) * (1 - ss(260, 380, fw)) * ss(-1.35, -1.2, ang) * (1 - ss(-0.10, -0.03, ang)) * (lt < -14)
p = np.where(wall > 0.05, np.maximum(p, wall * (0.16 + 0.70 * ss(0.36, 0.52, noise(x, z, 14, 6) * 0.55 + noise(x, z, 33, 7) * 0.45))), p)
keep_out = (fw > -5) & (fw < 175) & (wall < 0.05) & (ang < 0.9) & (ang > -1.6) # луг и вид
p = np.where(keep_out, p * 0.03, p); p = np.where((s > 1930) & (s < 2070) & (off > 0) & (off < 40), 0, p)  # указатель справа
p = np.where((s > 1960) & (s < 2750) & (off > 0) & (off < 200), np.minimum(p, 0.010) + 0.004, p)
p = np.where((s > 2250) & (s < 2750) & (off < 0) & (wall < 0.05), np.minimum(p + 0.006, 0.2 + wd), p)
wet = SHORE < 0; last = np.where(wet.any(1), x0 + (nx - 1 - wet[:, ::-1].argmax(1)) * CELL, 1e9)  # дальний берег в каждой строке
back = x - np.interp(z, z0 + np.arange(nz) * CELL, last)
p = np.where((back > 2) & (back < 230), np.maximum(p, 0.92 * (1 - 0.35 * ss(110, 230, back)) * (0.55 + 0.45 * ss(0.3, 0.45, clump))), p)  # сплошная полоса леса за озером
# городок: внутри пусто, вокруг стена леса, к озеру реже
out = np.hypot(np.maximum(np.maximum(TOWN[0] - x, x - TOWN[1]), 0), np.maximum(np.maximum(TOWN[2] - z, z - TOWN[3]), 0))
ring = ss(5, 12, out + 4 * np.sin(x / 9) + 4 * np.sin(z / 11)) * (1 - ss(75, 130, out)); lakeside = ss(TOWN[1] - 10, TOWN[1] + 15, x)
p = np.where(out < 130, np.maximum(p, ring * (0.55 + 0.4 * ss(0.36, 0.5, clump)) * (1 - 0.65 * lakeside)) * (out > 5), p)
p *= ss(1.5, 5, sh)
p = np.where(sh < 60, p, p)
pri = rng.random(len(x)); ok = pri < p
x, z, s, off, rd, sh, wd, wall, clump, back = (q[ok] for q in (x, z, s, off, rd, sh, wd, wall, clump, back))

# --- породы: пятнами
n = len(x); belt = np.hypot(np.maximum(np.maximum(TOWN[0] - x, x - TOWN[1]), 0), np.maximum(np.maximum(TOWN[2] - z, z - TOWN[3]), 0)) < 110; con = noise(x, z, 75, 11) * 0.6 + noise(x, z, 24, 12) * 0.4; bir = noise(x, z, 60, 13) * 0.65 + noise(x, z, 20, 14) * 0.35; pn = noise(x, z, 95, 15)
w_sp = 0.18 + 1.8 * ss(0.46, 0.66, con); w_bi = 0.22 + 1.3 * ss(0.46, 0.64, bir); w_br = 0.45 + 0.5 * (1 - ss(0.4, 0.6, con)); w_pi = 0.05 + 0.9 * ss(0.58, 0.75, pn); w_yo = 0.10 + 0.9 * (1 - ss(0.12, 0.5, wd))
lake = (off > 0) & (off < 220) & (s < 900)
w_sp = np.where(lake, w_sp * 0.10, w_sp); w_br = np.where(lake, w_br * 0.35, w_br); w_yo = np.where(lake, w_yo * 1.6, w_yo); w_pi = np.where(lake, w_pi * 0.5, w_pi)
on_wall = wall > 0.05; w_sp = np.where(on_wall, 0.9 + 1.1 * ss(0.45, 0.6, noise(x, z, 12, 16)), w_sp); w_pi = np.where(on_wall, 0.03, w_pi); w_yo = np.where(on_wall, 0.35, w_yo)
shore = (back > 0) & (back < 230); w_sp = np.where(shore, w_sp + 0.9, w_sp); w_yo = np.where(shore, 0.1, w_yo)
w_sp = np.where(belt, w_sp + 0.8, w_sp)
isl = (sh < 20) & (off > 85) & (s > 600) & (s < 1700) & (x < 330); w_yo = np.where(isl, 3.0, w_yo)
W = np.stack([w_bi, w_br, w_yo, w_sp, w_pi], -1); W = np.cumsum(W, -1) / W.sum(-1, keepdims=True); fam = (rng.random(n)[:, None] > W).sum(-1)
pick = lambda names, pr: np.array([K.index(q) for q in names])[np.searchsorted(np.cumsum(pr), rng.random(n) * 0.9999)]
kind = np.choose(fam, [pick(["birch_a", "birch_b", "birch_c", "birch_bare"], [.3, .27, .25, .18]), pick(["broad_a", "broad_b", "broad_c"], [.34, .33, .33]), pick(["young_a", "young_b", "young_c"], [.36, .24, .40]),
                      pick(["spruce_a", "spruce_b", "spruce_c", "spruce_young"], [.3, .3, .22, .18]), pick(["pine_a", "pine_b"], [.5, .5])])
size = np.clip(rng.normal(0.95, 0.13, n), 0.66, 1.25); size = np.where(fam == 1, size * 0.9, size); size = np.where(wall > 0.05, size * 0.9, size)

# --- поставленные руками: s, x, порода, размер (кадры 48, 49, 50, 47)
HERO = [
    (407, -12.6, "broad_a", 1.12), (421, -14.5, "broad_c", 1.1), (430, -14.5, "spruce_c", 1.05), (437, -21, "spruce_a", 1.0), (402, -19, "broad_b", 1.1), (447, -30, "birch_b", 1.0), 
    (409, 13.6, "birch_bare", 1.15), (430, 14.2, "birch_c", 1.05), (446, 34, "young_a", 1.25), (452, 21, "birch_bare", 0.85), (458, 30, "young_c", 1.15), (437, 38, "young_b", 1.3), (468, 24, "young_c", 1.0),
    (480, 7.6, "pine_a", 1.05), (500, 13, "young_c", 1.1), (512, 9, "young_c", 1.2), (505, -13, "young_c", 1.2), (512, -17, "young_a", 1.4), (520, -12, "birch_b", 0.75), (534, -16, "spruce_b", 0.8), (528, 12, "spruce_b", 0.72), (545, 14, "young_c", 1.3), (550, -14, "young_c", 1.3), (556, -20, "broad_b", 0.8),
    (1150.5, -11.4, "spruce_a", 0.86), (1167, -38, "pine_a", 1.0), (1171, -47, "pine_b", 0.85), (1181, -35, "spruce_b", 0.72), (1184, -30.5, "birch_b", 0.86), (1187, -27, "young_c", 1.35), (1190, -33, "broad_b", 0.72), (1196, -24, "spruce_b", 0.75), (1200, -21, "young_c", 1.3),
    (1203, -10.5, "pine_a", 0.98), (1206, -12.5, "pine_b", 0.82), (1201, -13.8, "pine_a", 0.86), (1220, -20, "birch_a", 0.7), (1226, -25, "spruce_c", 0.6), (1232, -18, "young_c", 1.3), (1215, -72, "pine_b", 0.95), (1222, -64, "spruce_a", 0.8), (1228, -78, "spruce_b", 0.8), (1236, -58, "birch_c", 0.8), (1240, -70, "broad_c", 0.8),
    (1290, -13, "spruce_b", 0.8), (1310, -17, "birch_a", 0.8),
    (1462, -9.5, "birch_a", 0.95), (1470, -14, "spruce_b", 0.95), (1476, 14, "broad_b", 0.85), (1484, -10, "broad_b", 0.95), (1495, 15, "birch_c", 0.9), (1503, -11.5, "spruce_c", 0.85), (1512, 13.5, "spruce_b", 0.8), (1524, -10, "birch_b", 1.0), (1530, 14, "broad_c", 0.8), (1546, -12, "broad_a", 0.85),
    (2118, -26, "young_c", 1.2), (2150, -24, "birch_b", 0.62), (2158, -28, "young_c", 1.3), (2196, -21, "spruce_b", 0.6), (2214, -18, "birch_a", 0.66), (2222, -23, "young_c", 1.3), (2262, -20, "broad_b", 0.7), (2300, -22, "spruce_b", 0.7), (2310, -27, "birch_b", 0.7),
    (2338, 17, "birch_a", 0.62), (2346, 21, "young_c", 1.2), (2420, 24, "young_c", 1.3), (2436, 34, "broad_b", 0.66), (2395, 60, "young_c", 1.2), (2480, 48, "birch_b", 0.7),
]
hs, ho = np.array([h[0] for h in HERO], float), np.array([h[1] for h in HERO], float); hp = spot(hs, ho); hk = np.array([K.index(h[2]) for h in HERO]); hz = np.array([h[3] for h in HERO])
# стена елей слева в долине (47): ряд у бровки, между ними рыжие берёзы
def wall_at(a, deep): f = np.interp(a, [-1.1, -0.75, -0.35, -0.1], [50, 58, 76, 122]) + deep; return c0 + d0 * f + np.array([-d0[1], d0[0]]) * f * a
row = [];
for a in np.arange(-1.12, -0.10, 0.030):
    for deep in (rng.uniform(0, 7), rng.uniform(9, 22)):
        sp = rng.random() < 0.66; row.append((wall_at(a + rng.normal(0, 0.008), deep), K.index(rng.choice(["spruce_a", "spruce_b", "spruce_c", "spruce_young"], p=[.36, .34, .24, .06]) if sp else rng.choice(["birch_a", "birch_b", "birch_c", "broad_b", "young_c"], p=[.25, .25, .15, .15, .2])), rng.uniform(0.62, 1.0)))
hp = np.vstack([hp, [q[0] for q in row]]); hk, hz = np.r_[hk, [q[1] for q in row]].astype(int), np.r_[hz, [q[2] for q in row]]
# островки
ip, ik, iz = [], [], []
for cx, cz, rx, rz, m in ((235, -1240, 52, 15, 15), (190, -640, 9, 22, 9)):
    for _ in range(m):
        a, r = rng.uniform(0, 6.28), np.sqrt(rng.random()) * 0.72; q = (cx + np.cos(a) * r * rx, cz + np.sin(a) * r * rz)
        if at(SHORE, np.array([q[0]]), np.array([q[1]]))[0] > 1.5: ip.append(q); ik.append(K.index(rng.choice(["young_c", "young_a", "spruce_young", "birch_b", "spruce_b"], p=[.4, .25, .12, .13, .10]))); iz.append(rng.uniform(0.6, 0.95))
hp = np.vstack([hp, ip]); hk, hz = np.r_[hk, ik].astype(int), np.r_[hz, iz]
if not FRESH: hp, hk, hz = hp[:0], hk[:0], hz[:0]
nh = len(hk)
x, z, kind, size = np.r_[hp[:, 0], x], np.r_[hp[:, 1], z], np.r_[hk, kind], np.r_[hz, size]; rd = at(ROAD, x, z); hero = np.arange(len(x)) < nh

# --- мешают: дорога, провода, соседи
fam = np.array([0] * 4 + [1] * 3 + [2] * 3 + [3] * 4 + [4] * 2)[kind]; reach = REACH[kind] * size; tall = HIGH[kind] * size
need = np.where(fam == 3, 4.9 + reach, np.where(fam == 2, 5.6 + reach * 0.7, 8.0)); need = np.maximum(need, 6.8)
bad = (rd < need) & ~hero | (rd < 6.8)
src = open(f"{ROOT}/props/props.gd").read(); m = re.search(r"const POLES.*?=\s*\[(.*?)\]", src, re.S)
if m:
    pol = np.array([[float(a), float(b)] for a, b in re.findall(r"Vector2\(([-\d.]+),\s*([-\d.]+)\)", m[1])]); t = np.arange(pol[0, 0], pol[-1, 0], 4.0); w = spot(t, np.interp(t, pol[:, 0], pol[:, 1]))
    d = np.full(len(x), 99.0); close = np.nonzero(rd < 40)[0]; d[close] = np.linalg.norm(np.stack([x, z], -1)[close][:, None] - w[None], axis=-1).min(1)
    gap = np.where(tall > 6, 1.2 + reach * 0.8, 3.0); bad |= ~hero & (d < gap) | hero & (d < 3.0)
    if (hero & (d < 3.0)).any(): print('у столбов убраны свои:', [HERO[i][:3] for i in np.nonzero(hero & (d < 3.0))[0] if i < len(HERO)])
else: print("линии столбов нет: провода не обходим")
r = np.where(hero, np.where(np.arange(len(x)) < len(HERO), 9.0, 3.6), np.choose(fam, [1.9, 2.6, 1.3, 1.9, 2.2]) * size); pri = np.where(hero, -1, rng.random(len(x)))
if not FRESH:  # у границы участков не наступать на старые
    old = np.load(f"{HERE}/forest_old.npz")["rows"]; edge = old[old[:, 11] < CUT + 12]; m = len(edge)
    x, z, r, pri, bad, hero = np.r_[edge[:, 3], x], np.r_[edge[:, 11], z], np.r_[np.full(m, 2.2), r], np.r_[np.full(m, -2.0), pri], np.r_[np.zeros(m, bool), bad], np.r_[np.zeros(m, bool), hero]
else: m = 0
cell = 6.0; key = {}
for i in np.argsort(pri, kind="stable"):  # кто первый, тот и стоит
    if bad[i]: continue
    a, b = int(x[i] // cell), int(z[i] // cell); fine = True
    if not hero[i]:
        for u in (a - 1, a, a + 1):
            for v in (b - 1, b, b + 1):
                for j in key.get((u, v), ()):
                    q = (r[i] + r[j]) * (0.5 if hero[j] else 1); 
                    if (x[i] - x[j]) ** 2 + (z[i] - z[j]) ** 2 < q * q: fine = False; break
                if not fine: break
            if not fine: break
    if fine: key.setdefault((a, b), []).append(i)
idx = np.array(sorted(i - m for v in key.values() for i in v if i >= m)); x, z = x[m:], z[m:]; x, z, kind, size, fam = (q[idx] for q in (x, z, kind, size, fam)); n = len(x)

# --- пачки: 12 чисел преобразования + 4 своих
y = np.minimum.reduce([at(H, x + a, z + b) for a, b in ((0, 0), (.35, 0), (-.35, 0), (0, .35), (0, -.35))]) - 0.04
yaw = rng.uniform(0, 2 * np.pi, n); lean = rng.normal(0, np.where(fam == 3, 0.012, 0.03)[:, None], (n, 2)); high = size * rng.uniform(0.94, 1.08, n)
c, sn = np.cos(yaw), np.sin(yaw); X = np.stack([c * size, 0 * c, -sn * size], -1); Z = np.stack([sn * size, 0 * c, c * size], -1); Y = np.stack([lean[:, 0], np.ones(n), lean[:, 1]], -1) * high[:, None]
tone = np.clip(noise(x, z, 45, 21) * 0.7 + rng.random(n) * 0.5 - 0.1, 0, 1); bright = np.clip(rng.normal(1, 0.1, n), 0.75, 1.25)
buf = np.stack([X[:, 0], Y[:, 0], Z[:, 0], x, X[:, 1], Y[:, 1], Z[:, 1], y, X[:, 2], Y[:, 2], Z[:, 2], z, tone, rng.random(n), bright, kind / 32.0], -1).astype("<f4")
if not FRESH:
    buf = np.vstack([old, buf]); n = len(buf); x, z = buf[:, 3].astype(float), buf[:, 11].astype(float); kind = np.round(buf[:, 15] * 32).astype(int)
d_road = np.full(n, 1e9)
for a in range(0, n, 20000): d_road[a:a + 20000] = np.linalg.norm(np.stack([x, z], -1)[a:a + 20000, None] - road[None, ::10, [0, 2]], axis=-1).min(1)
B = np.stack([x // BIG, z // BIG], -1).astype(int); C = np.stack([x // SMALL, z // SMALL], -1).astype(int); live = d_road < NEAR
o = np.lexsort((kind, C[:, 1], C[:, 0], ~live, B[:, 1], B[:, 0])); buf, B, C, live, kind = buf[o], B[o], C[o], live[o], kind[o]
def runs(keys):
    ch = np.r_[0, np.nonzero((np.diff(keys, axis=0) != 0).any(1))[0] + 1, len(keys)]; return [(int(a), int(b - a)) for a, b in zip(ch[:-1], ch[1:])]
far = runs(B); near = [(a, m, int(kind[a])) for a, m in runs(np.column_stack([B, C, kind, live])) if live[a]]
buf.tofile(f"{ROOT}/trees/data/forest.bin")
json.dump({"far": far, "near": near}, open(f"{ROOT}/trees/data/forest.json", "w"))
for q in (110, 160, 210, 260, 320): print("долина", q, [round(float(at(H, *[np.array([v]) for v in c0 + d0 * q + np.array([-d0[1], d0[0]]) * q * a])[0]), 1) for a in (-0.9, -0.6, -0.3, 0)], end="; ")
print("\nдеревьев", n, "из них близко к дороге", int(live.sum()), "пачек", len(near), "+", len(far), "по породам", np.bincount(kind, minlength=16).tolist())
