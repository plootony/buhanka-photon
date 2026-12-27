"""Рисунок шины для tools/build_body.py: боковина с размером, шашки с ламелями, стенки канавок.

    python3 tools/make_tire.py            (нужны numpy и ffmpeg с drawtext)

tire.png, tire_n.png   цвет и нормали для full, 4096×1024 (0,3 мм на точку протектора);
tire_s.png             цвет для potato, 2048×512: рельеф подрисован светлыми кромками, резина ровно-серая (RUBBER_S).
Где что лежит — tire_map.py. Марку шины не рисуем: чужой товарный знак.
"""
import math, os, subprocess
import numpy as np
import tire_map as M
from make_trim_face import save, srgb, step

FONT = subprocess.run(["fc-match", "-f", "%{file}", "Liberation Sans:bold:italic"], stdout=subprocess.PIPE, text=True, check=True).stdout
RUBBER = np.array((.0440, .0455, .0485))   # full, матовый графит: на фото 45–50 из 255 при полу 210. Чуть холодный: солнце игры тёплое, на нём он выходит
                                           # нейтральным. Протектор взят светлее: он почти всегда в тени, иначе шашки сливаются
RUBBER_S = np.array((.0450, .0450, .0445))  # potato: рассеянный свет в тени там синий, холодная резина уходит в синеву — цвет ровный серый
TURN = 2 * math.pi


def blur(a, sx, sy):
    """Размытие по Гауссу, по кругу."""
    f = np.fft.rfft2(a)
    fy, fx = np.fft.fftfreq(a.shape[0])[:, None], np.fft.rfftfreq(a.shape[1])[None]
    return np.fft.irfft2(f * np.exp(-2 * np.pi ** 2 * ((fx * sx) ** 2 + (fy * sy) ** 2)), a.shape)


def letters(s):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=black:s=3000x420",
                          "-vf", "drawtext=fontfile=%s:text='%s':fontcolor=white:fontsize=300:x=60:y=50" % (FONT, s), "-frames:v", "1",
                          "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE, check=True).stdout
    g = np.frombuffer(raw, np.uint8).reshape(420, 3000) / 255
    ys, xs = np.where(g > .5)
    return g[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def flank(w, h, thin):
    """Боковина: строка — радиус (верх — у плеча), столбец — угол. Возвращает высоту, мм, и множитель цвета."""
    r = M.R1 - (np.arange(h)[:, None] + .5) / h * (M.R1 - M.R0)
    a = (np.arange(w)[None] + .5) / w                       # доля оборота
    mask = np.zeros((h, w))
    def put(s, turn, rc, size, wide=1.0):
        g = letters(s)
        k = g.shape[0] / size                               # точек буквы на метр
        x = ((a - turn + .5) % 1 - .5) * TURN * rc
        i, j = np.broadcast_arrays(np.floor((rc + size / 2 - r) * k).astype(int), np.floor(x * k / wide + g.shape[1] / 2).astype(int))
        ok = (i >= 0) & (j >= 0) & (i < g.shape[0]) & (j < g.shape[1])
        mask[ok] = np.maximum(mask[ok], g[i[ok], j[ok]])
    for t in (0, .5):
        put("225/75 R16", t, M.R_TEXT, M.H_TEXT, 1.15)
    for t, s in ((.25, "TUBELESS"), (.75, "M+S"), (.32, "RADIAL"), (.82, "ALL SEASON")):
        put(s, t, .2770, .0085, 1.1)
    dx, dy = TURN * M.R_TEXT / w, (M.R1 - M.R0) / h
    small = np.where(r < .290, .6, 1)                       # мелкие надписи слабее главной
    fat = step(blur(mask, .0010 / dx, .0010 / dy), .12, .38)                # буква жирнее шрифта на 0,7 мм
    soft = np.where(r < .290, blur(mask, .5, .5), fat)
    deep = blur(soft, .0013 / dx, .0013 / dy)
    core = step(deep, .87, .97)                             # середина буквы: от края дальше 2 мм
    edge = soft * (1 - core)                                # буква — толстый выпуклый контур, середина утоплена и темнее
    halo = np.clip(2 * deep, 0, 1) * (1 - soft)             # тень вокруг буквы
    lines, dark = (sum(np.exp(-((r - c - o) / max(d, dy * .8)) ** 4) for c in (.2425, .2660, .2880, .3335)) for o, d in ((0, .0009), (-.0020, .0009)))
    pip = np.exp(-(((a * 36) % 1 - .5) * TURN * .3 / 36 / .0008) ** 2) * step(r, .2895, .2905) * (1 - step(r, .2945, .2955))    # короткие рёбра под надписью
    pip = pip * (np.abs((a * 2 + .5) % 1 - .5) > .20)
    hgt = 3.0 * edge * small + .4 * core + 1.4 * lines + .6 * pip
    return hgt, .82 * (1 + thin * (edge * small + .9 * lines + .6 * pip) - .65 * core - .5 * halo * small - .5 * dark)


def row(name, w, h, thin):
    """Ряд шашек: строка — поперёк (верх — наружный край), столбец — вдоль. Ламели зубчатые, у плеча — прорезь снаружи."""
    rnd = np.random.default_rng(len(name))
    wide = M.ROWS[name] * 1000                              # мм
    y = wide * (1 - (np.arange(h)[:, None] + .5) / h)
    s = (np.arange(w)[None] + .5) / w * M.PER
    k = np.floor(s).astype(int)
    L = M.LONG * M.RT * 1000
    x = (s - k) * M.PITCH * M.RT * 1000                     # мм от начала шашки
    px = M.PITCH * M.RT * 1000 * M.PER / w
    depth = np.zeros((h, w))
    zig = np.abs((y / 5.0) % 1 - .5) * 4 - 1                # зубец ламели, −1…1
    cuts = {"mid": (.27, .52, .77), "side": (.27, .52, .77), "shoulder": (.30, .70)}[name]
    y0, y1 = {"mid": (3, wide - 3), "side": (-1, wide + 1), "shoulder": (4, 33)}[name]
    for c in cuts:
        at = c * L + zig * 1.3 + rnd.uniform(-1.2, 1.2, M.PER)[k]
        depth = np.maximum(depth, np.exp(-((x - at) / max(.6, px * .8)) ** 4) * (y > y0) * (y < y1))
    if name == "shoulder":                                  # прорезь между зубцами и ступенька плеча
        depth = np.maximum(depth, 1.6 * (1 - step(np.abs(x - L / 2 - (y - 40) * .03), 1.3, 2.3)) * step(y, 34, 38))
        depth = np.maximum(depth, .35 * np.exp(-((y - 35.5) / .8) ** 2))
    near = np.minimum(np.minimum(x, L - x), np.minimum(y, wide - y) if name != "shoulder" else y)
    rim = np.exp(-(np.maximum(near, 0) / 1.1) ** 2)         # кромка шашки
    return -1.0 * depth - .5 * rim, 1.5 * (1 - .93 * np.minimum(depth, 1)) * (1 + thin * .9 * rim)


def draw(w, h, thin, rubber=RUBBER):
    hgt, tone = np.zeros((h, w)), np.ones((h, w))
    mm = np.ones((h, 2))                                    # миллиметров на точку: вдоль, поперёк
    done = np.zeros(h, bool)
    for band, (lo, hi) in M.BANDS.items():
        a, b = round((1 - hi) * h), round((1 - lo) * h)
        if band == "wall":                                  # стенка канавки: у шашки светлее, у дна чёрная
            t = np.linspace(1, 0, b - a)[:, None]
            hh, tt = np.zeros((b - a, w)), np.broadcast_to(.03 + .35 * t ** 2, (b - a, w))
        elif band == "flank":
            hh, tt = flank(w, b - a, thin)
            mm[a:b] = TURN * M.R_TEXT * 1000 / w, (M.R1 - M.R0) * 1000 / (b - a)
        else:
            hh, tt = row(band, w, b - a, thin)
            mm[a:b] = M.PITCH * M.RT * 1000 * M.PER / w, M.ROWS[band] * 1000 / (b - a)
        hgt[a:b], tone[a:b], done[a:b] = hh, tt, True
    rows = np.arange(h)                                     # промежутки — цветом ближайшей полосы: мелкие уровни картинки не темнеют
    src = np.where(done)[0]
    near = src[np.abs(rows[:, None] - src[None]).argmin(1)]
    hgt, tone, mm = hgt[near], tone[near], mm[near]
    grain = np.random.default_rng(225).standard_normal((h, w))
    tone = tone * (1 + .05 * blur(grain, 1, 1) * 3.5)
    nx = -(np.roll(hgt, -1, 1) - np.roll(hgt, 1, 1)) / 2 / mm[:, :1]
    ny = (np.roll(hgt, -1, 0) - np.roll(hgt, 1, 0)) / 2 / mm[:, 1:]          # строки идут вниз, v — вверх
    n = np.dstack((nx, ny, np.ones_like(nx)))
    return srgb(tone[..., None] * rubber), n / np.linalg.norm(n, axis=2, keepdims=True) / 2 + .5


if __name__ == "__main__":
    col, nor = draw(4096, 1024, .80)
    save("tire.png", col)
    save("tire_n.png", nor)
    save("tire_s.png", draw(2048, 512, .80, RUBBER_S)[0])
