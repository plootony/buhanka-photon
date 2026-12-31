"""Рельеф, дорога и маска леса. Пишет land/*.bin и land/land.json, их читает land/land.gd.
  python3 land/build/build_land.py [папка]   из папки godot; без папки — сразу в land/
Оси Godot: x вправо, z назад; едем в -Z. Уровень озера — y = 0. Всё озеро справа от дороги (+X)."""
import json, os, sys
import numpy as np

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
CELL = 2.0
X0, X1, Z0, Z1 = -500.0, 1100.0, -4000.0, 300.0
STEP = 2.0  # шаг точек дороги, м

# (x, z, высота полотна). Начало — лес, потом берег, подъём, перевал (вид), спуск в долину
PTS = np.array([
    (0, 260, 6.5), (0, 100, 6.5), (0, 0, 6.5), (0, -150, 6.6), (-22, -300, 7.0), (-12, -450, 6.6), (28, -600, 5.4),
    (62, -730, 3.6), (76, -860, 3.0), (73, -1000, 3.0), (86, -1130, 3.2), (76, -1270, 4.6), (28, -1420, 11.0),
    (-6, -1560, 21.5), (-4, -1700, 32.0), (16, -1800, 31.0), (78, -1905, 23.5), (128, -2020, 15.5), (122, -2160, 10.0),
    (72, -2340, 8.0), (78, -2540, 8.0), (118, -2720, 9.0), (110, -2900, 9.0), (90, -3080, 9.0), (90, -3300, 9.0), (90, -3560, 9.0), (70, -3760, 9.0), (70, -3980, 9.0)], float)


def catmull(p, n=60):
    q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(q) - 2):
        a, b, c, d = q[i - 1], q[i], q[i + 1], q[i + 2]
        t = np.linspace(0, 1, n, endpoint=False)[:, None]
        out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    return np.vstack(out + [p[-1:]])


def smooth(v, r):
    k = np.hanning(2 * r + 1); k /= k.sum()
    return np.convolve(np.pad(v, r, mode="edge"), k, "valid")


def ss(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def noise(x, z, scale, seed):
    """Плавный шум -1..1."""
    r = np.random.default_rng(seed).random((256, 256)) * 2 - 1
    u, v = x / scale + 1000.0, z / scale + 1000.0
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    f, g = u - i, v - j
    f, g = f * f * f * (f * (f * 6 - 15) + 10), g * g * g * (g * (g * 6 - 15) + 10)
    at = lambda a, b: r[(j + b) % 256, (i + a) % 256]
    return (at(0, 0) * (1 - f) + at(1, 0) * f) * (1 - g) + (at(0, 1) * (1 - f) + at(1, 1) * f) * g


def fbm(x, z, scale, seed, n=4):
    s, a, t = 0, 1.0, 0
    for k in range(n):
        s = s + a * noise(x, z, scale / 2 ** k, seed + k); t += a; a *= 0.5
    return s / t


# --- дорога
c = catmull(PTS)
d = np.r_[0, np.cumsum(np.hypot(*np.diff(c[:, :2], axis=0).T))]
s = np.arange(0, d[-1], STEP)
road = np.column_stack([np.interp(s, d, c[:, k]) for k in range(3)])
road[:, 2] = smooth(road[:, 2], 30)
road[:, 0] = smooth(road[:, 0], 12)

# --- сетка
xs, zs = np.arange(X0, X1 + 1, CELL), np.arange(Z0, Z1 + 1, CELL)
X, Z = np.meshgrid(xs, zs)
order = np.argsort(road[:, 1])
rx = np.interp(Z, road[order, 1], road[order, 0])
ry = np.interp(Z, road[order, 1], road[order, 2])

# Ближайшая точка дороги: перебираем точки вокруг той, что на том же z
near = np.interp(zs, road[order, 1], order.astype(float))
best, bs = np.full(X.shape, 1e9), np.zeros(X.shape)
seg = np.diff(road[:, :2], axis=0)
for k in range(-75, 76):
    i = np.clip(np.round(near).astype(int) + k, 0, len(seg) - 1)
    ax, az, dx, dz = (road[i, 0][:, None], road[i, 1][:, None], seg[i, 0][:, None], seg[i, 1][:, None])
    t = np.clip(((X - ax) * dx + (Z - az) * dz) / (dx * dx + dz * dz), 0, 1)
    dist = np.hypot(X - ax - dx * t, Z - az - dz * t)
    m = dist < best
    best = np.where(m, dist, best); bs = np.where(m, i[:, None] + t, bs)
side = np.sign(X - rx)
own = np.interp(bs, np.arange(len(road)), road[:, 2])  # высота полотна у ближайшей точки

# --- берег: x береговой линии по z
SH = np.array([(300, 130), (0, 105), (-200, 82), (-400, 92), (-560, 78), (-680, 72), (-760, 77), (-860, 88), (-1000, 85), (-1130, 98),
               (-1230, 100), (-1330, 150), (-1500, 200), (-1800, 250), (-2000, 290), (-2300, 300), (-2600, 260), (-2900, 300), (-3500, 380), (-4000, 420)], float)[::-1]
shore = smooth(np.interp(zs, SH[:, 0], SH[:, 1]), 12)[:, None]
wob = fbm(X, Z, 60, 5, 3) * 5 * ss(12, 40, X - rx)
far_shore = 520 + 90 * noise(Z * 0 + 3, Z, 420, 41) + 40 * noise(Z * 0 + 9, Z, 130, 43)  # дальний берег
into = np.minimum(X - shore - wob, far_shore - X)  # >0 — вода, м от берега
isle = 26 - np.hypot((X - 235) / 2.6, (Z + 1240) / 0.8)  # островок
isle2 = 16 - np.hypot((X - 190) / 0.7, (Z + 640) / 1.8)
into = np.minimum(into, np.maximum(-isle, -40)); into = np.minimum(into, np.maximum(-isle2, -40))

land = ry + fbm(X, Z, 150, 11) * 5 * ss(15, 90, best) + fbm(X, Z, 34, 21, 3) * 1.3 * ss(9, 30, best)
left = np.maximum(-(X - rx), 0)
land += 16 * ss(30, 330, left) * (0.6 + 0.5 * noise(X, Z, 260, 31)) * (1 - 0.8 * ss(-1760, -1960, Z))  # слева холмы, в долине ровнее
valley = ss(-1775, -1960, Z)
land = land * (1 - valley) + valley * np.minimum(land, 8.5 + fbm(X, Z, 120, 51) * 4 + 6 * ss(100, 350, left))
right_hill = ss(-1350, -1600, Z) * (1 - ss(-1720, -1880, Z))
land = np.where(X > rx, land * (1 - 0.35 * right_hill * ss(20, 160, X - rx)), land)
over = 6 + 34 * ss(10, 400, X - far_shore) * (0.7 + 0.5 * noise(X, Z, 240, 61)) + fbm(X, Z, 70, 63, 3) * 2
land = np.where(X > (shore + far_shore) / 2, over, land)

dry = np.maximum(-into, 0)
beach = 0.25 + dry * 0.10 + 0.004 * dry ** 2
land = np.where(into > 0, -0.25 - np.minimum(into * 0.12, 5), np.minimum(land, beach + fbm(X, Z, 9, 71, 2) * 0.25 * ss(0, 6, dry)))

# --- городок в долине: ровная площадка, строит его town/
town = ss(-3060, -3110, Z) * (1 - ss(-3560, -3610, Z)) * ss(-130, -80, X) * (1 - ss(235, 275, X))
land = land * (1 - town) + 8.75 * town

# --- полотно: насыпь, кювет, плавный выход к местности
bed = own - 0.28
shoulder = own - 0.28 - 0.55 * ss(5.2, 8.0, best)
k = ss(7.5, 26.0, best)
tight = ss(7.0, 11.5, best)  # у воды откос круче
k = np.where((into > -40) & (side > 0), np.maximum(k, tight), k)
h = np.where(best < 5.2, bed, shoulder * (1 - k) + land * k)

# Справа за перевалом склон падает: указатель ниже горизонта, видна долина
way = bs * STEP
h = h - np.where(side > 0, 3.2 * ss(2012, 2032, way) * (1 - ss(2130, 2230, way)) * ss(5.6, 13, best) * (1 - ss(60, 110, best)), 0)

# --- лес: 0..1. Просветы у воды, поле в долине, поляна у перевала
wood = ss(-0.25, 0.35, fbm(X, Z, 95, 81, 3) + 0.15)
wood *= ss(8.5, 15, best)
wood *= ss(1, 9, dry)
wood = np.where(X > rx, wood * (0.55 + 0.45 * ss(60, 200, X - rx)), wood)  # к озеру реже: виден закат
shore_part = ss(-700, -760, Z) * (1 - ss(-1190, -1260, Z))
near_side = X < (shore + far_shore) / 2
wood *= 1 - near_side * shore_part * (1 - ss(28, 85, left)) * 0.93  # у берега слева открытый склон
top = ss(-1600, -1700, Z) * (1 - ss(-2600, -2750, Z))
wood *= 1 - near_side * top * (1 - np.maximum(ss(75, 130, left), 0.8 * ss(190, 260, X - rx))) * 0.97
wood *= 1 - ss(1985, 2000, way) * (1 - ss(2065, 2085, way)) * (1 - ss(14, 22, np.where(side > 0, best - 18, best)))
wood *= 1 - town
wood = np.where(into > 0, 0, wood)

h = h.astype("<f4")
h.tofile(f"{OUT}/height.bin")
(np.clip(wood, 0, 1) * 255).astype(np.uint8).tofile(f"{OUT}/wood.bin")
# расстояние до кромки асфальта-оси и до воды, м (дальше 63,75 — обрезано): 0,25 м на единицу
np.clip(best * 4, 0, 255).astype(np.uint8).tofile(f"{OUT}/road.bin")
np.clip(128 - into * 2, 0, 255).astype(np.uint8).tofile(f"{OUT}/shore.bin")  # 128 — урез воды, больше — суша, 0,5 м
json.dump({"cell": CELL, "x0": X0, "z0": Z0, "nx": len(xs), "nz": len(zs), "step": STEP,
           "road": [[round(float(v), 4) for v in (p[0], p[2], p[1])] for p in road]}, open(f"{OUT}/land.json", "w"))
i = lambda z: int(np.argmin(abs(road[:, 1] - z)))
print("точек дороги", len(road), "длина", s[-1], "сетка", X.shape, "высоты", h.min(), h.max())
for z in (0, -300, -860, -1300, -1700, -1800, -2020, -3080, -3110, -3330, -3560): print(z, "s =", s[i(z)], road[i(z)])
g = np.diff(road[:, 2]) / STEP; print("уклон макс", abs(g).max())
