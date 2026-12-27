"""Рисунок заднего фонаря для tools/build_body.py: призмочки, штриховка, кольца и свет отражателя в глубине.

    python3 tools/make_tail.py            (нужны numpy и ffmpeg)

tail.png, tail_n.png   стекло для full: цвет с прозрачностью и нормали;
tail_s.png             стекло для potato: нормалей там нет, сетка видна цветом;
tail_in.png            дно фонаря за стеклом: тёмная глубина и светлое пятно отражателя.
Картинка — фонарь прямо сзади, оранжевая секция сверху, вокруг стекла поле U.TAIL["pad"]. Знаков и номеров не рисуем.
"""
import numpy as np
import uaz452 as U
from make_trim_face import save, srgb, step

T = U.TAIL
W, H = T["s1"] - T["s0"], T["h1"] - T["h0"]
CELL = (4.4, 4.6)                                           # призмочка поперёк и вдоль фонаря, мм


def lerp(a, b, k):
    return np.asarray(a) + (np.asarray(b) - np.asarray(a)) * k[..., None]


def field(w):
    """Координаты точек, мм: x — к борту, y — вверх; e — расстояние до края стекла, s — путь вдоль края."""
    k = w / (W + 2 * T["pad"])
    h = round((H + 2 * T["pad"]) * k)
    x, y = np.meshgrid((np.arange(w) + .5) / k - W / 2 - T["pad"], H / 2 + T["pad"] - (np.arange(h) + .5) / k)
    c, half, deep = T["notch"]
    q = (np.abs(y) - c) / half
    side = W / 2 - deep * np.where(np.abs(q) < 1, np.cos(np.pi * q / 2) ** 2, 0) - np.abs(x)
    end = H / 2 - np.abs(y)
    r = T["r"]
    e = np.where((side < r) & (end < r), r - np.hypot(r - side, r - end), np.minimum(side, end))
    return x, y, e, np.where(side < end, y, x), 1 / k


def spot(x, y):
    """Светлое пятно отражателя, 0…1: неправильной формы, рваное по краям."""
    a = np.where(y > 0, y - T["joint"], -y - T["joint"]) / (H / 2 - T["joint"])          # 0 у стыка, 1 у торца
    b = x / W + .5
    wave = .10 * np.sin(b * 11 + a * 5) + .07 * np.sin(a * 17 - b * 6)
    amber = 1 - step(np.hypot((a - .10) / .66, (b - .66) / .48) + wave, .25, 1.10)
    red = 1 - step(np.hypot((a - .52) / .34, (b - .54) / .28) + wave, .35, 1.05)
    red = np.maximum(red, .32 * (1 - step(np.abs(b - .32 - .1 * a) + wave * .4, .01, .08)) * (1 - step(a, .30, .55)))
    return np.where(y > 0, amber, red)


def glass(w):
    """Стекло: цвет, прозрачность и высота рельефа, мм."""
    x, y, e, s, mm = field(w)
    rnd = np.random.default_rng(452)
    edge = lambda d, a, b: 1 - step(d, a, np.maximum(b, a + mm))
    i, j = np.floor(x / CELL[0]).astype(int), np.floor(y / CELL[1]).astype(int)
    u, v = x / CELL[0] - i, y / CELL[1] - j                 # внутри призмочки: u — к борту, v — вверх
    lit = spot((i + .5) * CELL[0], (j + .5) * CELL[1]) + rnd.uniform(-.20, .20, (64, 64))[i % 64, j % 64]
    lit = np.clip(lit, 0, 1)
    wall = np.maximum(edge(np.minimum(u, 1 - u) * CELL[0], .22, .55), edge(np.minimum(v, 1 - v) * CELL[1], .16, .45))      # перемычки сетки
    arch = np.hypot((u - .62) / .60, (v - .95) / .92)       # свод призмочки: за ним тёмный серп
    dark = step(arch, .80, 1.05) * (1 - wall)
    glow = np.clip(.55 + .5 * u - .25 * v, 0, 1)
    orange = lerp((.13, .030, .010), (.80, .165, .005), lit * (.75 + .25 * glow)) * (1 - .72 * dark[..., None])
    orange = lerp(orange, (.62, .080, .012), .85 * wall)
    red = lerp((.028, .0028, .0034), (.36, .0028, .0050), lit * (.70 + .30 * glow)) * (1 - .72 * dark[..., None])
    red = lerp(red, (.105, .0034, .0050), .60 * wall)
    a_cell = .64 + .20 * dark + .20 * wall
    hgt = .30 * (1 - (2 * u - 1) ** 2) * (1 - (2 * v - 1) ** 2) - .10 * dark
    # средняя секция: штрихи поперёк фонаря, посередине выпуклый кружок с кольцами
    line = .5 + .5 * np.cos(2 * np.pi * y / 1.15)
    streak = .5 + .5 * np.sin(x * .9 + 2.5 * np.sin(y * 1.7))
    wine = lerp((.028, .0026, .0038), (.115, .0032, .0062), line * (.35 + .65 * streak))
    away = np.hypot(x, y)
    r = away / T["dome"]
    ring = .5 + .5 * np.cos(2 * np.pi * away / 1.25)
    eye = lerp((.034, .0015, .0025), (.185, .0030, .0062), np.clip(.15 + .85 * (.35 + .65 * ring) * r ** 1.5, 0, 1))
    eye = lerp(eye, (.55, .060, .010), .7 * ring * step(r, .66, .78) * (1 - step(r, .90, .97)) * step(y / T["dome"], .1, .7) * (.5 + .5 * np.sin(x * .8)))      # рыжие блики колец сверху
    eye = lerp(eye, (.085, .018, .014), .45 * (1 - step(r, .08, .26)))                        # лампа в середине
    on = edge(away, T["dome"], T["dome"] + .3)
    wine = lerp(wine * (1 - .5 * edge(np.abs(away - T["dome"] - .8), .3, 1.6))[..., None], eye, on)
    a_wine = .78 + .06 * on
    h_wine = .05 * line * (1 - on) + .06 * ring * on
    mid = np.abs(y) < T["joint"]
    col = np.where(mid[..., None], wine, np.where((y > 0)[..., None], orange, red))
    alpha, hgt = np.where(mid, a_wine, a_cell), np.where(mid, h_wine, hgt)
    # край: стенка с рёбрышками, над ней светлая кромка; у оранжевой по наружному краю и торцу жёлтый свет
    rib = .5 + .5 * np.cos(2 * np.pi * s / 1.0)
    brim = lerp(np.where((y > T["joint"])[..., None], (.55, .085, .006), (.060, .0018, .0030)), np.where((y > T["joint"])[..., None], (.95, .25, .014), (.170, .0036, .0060)), rib)
    k = edge(e, .9, 1.4)
    col, alpha, hgt = lerp(col, brim, k), alpha + (.72 - alpha) * k, hgt * (1 - k) + .12 * rib * k
    seam = edge(np.abs(np.abs(y) - T["joint"]), 1.2, 1.5)                             # рёбра на стыках секций
    col = lerp(col, np.where((y > 0)[..., None], (.46, .055, .006), (.150, .0030, .0060)), seam)
    alpha, hgt = alpha + (.80 - alpha) * seam, hgt * (1 - seam)
    ragged = .5 + .5 * np.sin(s * 2 * np.pi / CELL[0]) * np.sin(s * .61 + 1)
    gold = edge(np.abs(e - 2.0), .15 + .45 * ragged, .6 + .5 * ragged) * (y > T["joint"]) * np.maximum(step(y, 90, 96), .8 * step(x, 32, 38) * step(y, 58, 66))
    lip = edge(np.abs(e - 1.7), .15, .5) * (y <= T["joint"])
    col = lerp(lerp(col, (.85, .43, .010), gold), (.23, .0050, .0080), .7 * lip)
    return np.dstack((srgb(col), np.clip(alpha + .4 * gold, 0, .95))), hgt, mm


def inside(w):
    """Дно за стеклом: свет уже окрашен стеклом, к стенкам темнее."""
    x, y, e, _, _ = field(w)
    lit = spot(x, y) * (.90 + .10 * np.sin(x * .55 + y * .35))
    col = np.where((y > 0)[..., None], lerp((.022, .005, .002), (.42, .095, .004), lit), lerp((.006, .0007, .0009), (.30, .0024, .0036), lit))
    col = lerp((.018, .0013, .0020), col, step(np.abs(y), T["joint"] + 5, T["joint"] + 13))        # сбоку сквозь бордовую секцию не должно быть видно оранжевого
    return srgb(col * (.25 + .75 * step(e, 5, 14))[..., None])


if __name__ == "__main__":
    col, hgt, mm = glass(768)
    save("tail.png", col)
    n = np.dstack((-np.gradient(hgt, mm, axis=1), np.gradient(hgt, mm, axis=0), np.ones_like(hgt)))        # строки идут вниз, v — вверх
    save("tail_n.png", n / np.linalg.norm(n, axis=2, keepdims=True) / 2 + .5)
    save("tail_s.png", glass(256)[0])
    save("tail_in.png", inside(192))
