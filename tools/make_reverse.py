"""Рисунок фонаря заднего хода и подсветки номера для tools/build_body.py: прозрачные стёкла с желобками и отражатель в глубине.

    python3 tools/make_reverse.py            (нужны numpy и ffmpeg)

reverse.png, reverse_n.png   стекло для full: цвет с прозрачностью и нормали;
reverse_s.png                стекло для potato: нормалей там нет, желобки видны цветом;
reverse_in.png               серебристый отражатель за стеклом;
number.png, number_n.png     полоса стекла подсветки номера, развёрнутая вдоль корпуса.
Картинка фонаря — прямо сзади, вокруг стекла поле U.REVERSE["pad"]. Знаков и надписей не рисуем.
"""
import numpy as np
import uaz452 as U
from make_trim_face import save, srgb, step

R, N = U.REVERSE, U.NUMBER_LAMP
W, H = R["w"], R["high"]
FLUTE, STEP = 4.5, H / 9                                     # желобок поперёк и ступенька вдоль стекла, мм: ступенек восемь
TINT = np.array((.95, .98, 1.0))


def field(w):
    """Координаты точек, мм: x — вправо, y — вверх; e — расстояние до края стекла, s — путь вдоль края."""
    k = w / (W + 2 * R["pad"])
    h = round((H + 2 * R["pad"]) * k)
    x, y = np.meshgrid((np.arange(w) + .5) / k - W / 2 - R["pad"], H / 2 + R["pad"] - (np.arange(h) + .5) / k)
    half, deep = R["notch"]
    side = W / 2 - deep * np.where(np.abs(y) < half, np.cos(np.pi * y / half / 2) ** 2, 0) - np.abs(x)
    end, r = H / 2 - np.abs(y), R["r"]
    corner = (side < r) & (end < r)
    e = np.where(corner, r - np.hypot(r - side, r - end), np.minimum(side, end))
    return x, y, e, np.where(corner, r * np.arctan2(r - end, r - side), np.where(side < end, y, x)), 1 / k


def mirror(x, y):
    """Отражатель, 0…1: серебро с тёмными провалами и светлым пятном у лампы."""
    blob = lambda a, b, p, q: np.exp(-(((x - a) / p) ** 2 + ((y - b) / q) ** 2) ** 1.6)
    v = .36 + .10 * np.sin(x * .21 + 1.3 * np.sin(y * .09)) + .06 * np.sin(y * .24 - x * .07 + 1)
    v += .55 * blob(15, 3, 13, 19) + .28 * blob(-27, 17, 10, 14) + .22 * blob(-14, -30, 20, 8) + .20 * blob(38, -22, 8, 12)
    v -= .34 * blob(-6, 6, 9, 24) + .30 * blob(35, 15, 8, 20) + .28 * blob(-38, -12, 10, 16) + .24 * blob(12, -27, 15, 8) + .20 * blob(4, 36, 26, 6)
    return np.clip(v, .03, 1)


def glass(w, rib=1.3):
    """Стекло: цвет, прозрачность и высота рельефа, мм."""
    x, y, e, s, mm = field(w)
    line = lambda d, h: 1 - step(np.abs(d), h, h + max(mm, .25))
    i, u = np.floor(x / FLUTE + .5), x / FLUTE + .5 - np.floor(x / FLUTE + .5)
    bow = 1 - (2 * u - 1) ** 2                              # выпуклость желобка: 0 на стыке, 1 посередине
    yy = y - .9 * bow                                       # ступенька огибает желобок дугой
    j = np.floor(yy / STEP + .5)
    v = yy / STEP + .5 - j
    rnd = np.random.default_rng(452).uniform(-1, 1, (64, 64))[i.astype(int) % 64, j.astype(int) % 64]
    tone = mirror(i * FLUTE - (u - .5) * 26 + 2 * rnd, j * STEP + (v - .5) * 20)              # каждый желобок показывает отражатель целиком, сжатым
    tone = tone * (.80 + .30 * v) + .05 * rnd
    seam = line((np.abs(u - .5) - .5) * FLUTE, .22)
    tone = tone * (1 - .55 * seam) + .16 * line((u - .70) * FLUTE, .25)
    edge = np.minimum(v, 1 - v) * STEP
    tone = tone * (1 - .45 * line(v * STEP - 1.2, .45))
    lit = line(edge, .28)
    tone = tone + (.78 - tone) * lit * (.55 + .45 * bow)
    alpha = .52 + .16 * seam + .30 * lit
    hgt = .42 * bow + .25 * v
    # скос кромки с частыми рёбрами, на переломе светлая нитка
    teeth = .5 + .5 * np.cos(2 * np.pi * s / rib)
    k = 1 - step(e, R["brim"] - .3, R["brim"] + .3)
    tone = tone + (.26 + .34 * teeth - tone) * k
    alpha = alpha + (.50 + .12 * teeth - alpha) * k
    hgt = hgt * (1 - k) + .16 * teeth * k
    lip = line(e - R["brim"], .35)
    tone, alpha = tone + (.70 - tone) * .7 * lip, alpha + (.85 - alpha) * .7 * lip
    return np.dstack((srgb(np.clip(tone * .84, .015, .8)[..., None] * TINT), np.clip(alpha, 0, .92))), hgt, mm


def inside(w):
    """Отражатель за стеклом: к стенкам темнее."""
    x, y, e, _, _ = field(w)
    v = mirror(x, y) * (.30 + .70 * step(e, 6, 22))
    bulb = np.hypot(x - 2, y - 1)                           # лампа: тёмный ободок патрона, светлая колба
    v = v * (1 - .6 * (1 - step(np.abs(bulb - 11), 1.5, 3.5))) + .35 * (1 - step(bulb, 3, 8))
    return srgb(np.clip(v, .02, .9)[..., None] * TINT)


def strip(w, h):
    """Стекло подсветки номера: частые поперечные рёбра, посередине светлее, к концам темнеет."""
    x, y = np.meshgrid((np.arange(w) + .5) / w - .5, 1 - (np.arange(h) + .5) / h)
    u = (x * N["ribs"]) % 1
    bow = 1 - (2 * u - 1) ** 2
    n = np.floor(x * N["ribs"]).astype(int)
    rnd = np.random.default_rng(131).uniform(0, 1, 256)[n % 256]
    lit = (.35 + .65 * np.exp(-(x / .22) ** 2)) * (.55 + .45 * rnd) * (1 - .75 * step(np.abs(x), .34, .48))
    tone = .04 + .66 * lit * step(u, .30, .55) * (1 - step(u, .72, .92)) + .10 * bow
    tone = tone * (.65 + .35 * step(y, 0, .35)) + .22 * (1 - step(np.abs(y - .90), .03, .07)) * (1 - step(np.abs(x), .36, .46))
    return np.dstack((srgb(np.clip(tone, 0, .8)[..., None] * TINT), np.clip(.50 + .55 * tone, 0, .92))), .5 * bow


def normals(name, hgt, mx, my):
    n = np.dstack((-np.gradient(hgt, mx, axis=1), np.gradient(hgt, my, axis=0), np.ones_like(hgt)))        # строки идут вниз, v — вверх
    save(name, n / np.linalg.norm(n, axis=2, keepdims=True) / 2 + .5)


if __name__ == "__main__":
    col, hgt_, mm_ = glass(1024)
    save("reverse.png", col)
    normals("reverse_n.png", hgt_, mm_, mm_)
    save("reverse_s.png", glass(256, 2.0)[0])
    save("reverse_in.png", inside(256))
    col, hgt_ = strip(1024, 64)
    save("number.png", col)
    normals("number_n.png", hgt_, U.number_strip() / 1024, (N["lens"][1] - N["lens"][0]) / 64)
