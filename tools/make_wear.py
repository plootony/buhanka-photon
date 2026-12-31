"""Плитки износа, общие для обеих график: godot/vehicle/wear_rust.png (цвет ржавчины, в альфе её рельеф) и wear_tile.png
(R — риски шлифовки, G — рваный край пятен, B — тонкие царапины, A — зерно). Повторяются без швов.

    blender -b --factory-startup -P tools/make_wear.py
"""
import bpy, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import wear

N = 1024                         # сторона плитки, точек: около 45 см краски
OUT = os.path.join(os.path.dirname(HERE), "godot", "vehicle")
rnd = np.random.default_rng(1958)
R = np.hypot(np.fft.fftfreq(N)[:, None] * N, np.fft.rfftfreq(N)[None] * N)


def spread(a):
    """Любой рисунок → равномерно от 0 до 1."""
    r = np.empty(a.size, np.float32)
    r[np.argsort(a, axis=None)] = np.linspace(0, 1, a.size, dtype=np.float32)
    return r.reshape(a.shape)


def cloud(lo, hi, slope=1.0, src=None):
    """Бесшовные облака: волн на сторону от lo до hi."""
    f = np.fft.rfft2(rnd.standard_normal((N, N)) if src is None else src)
    h = np.fft.irfft2(f * np.clip(R / lo, 0, 1) ** 2 * np.maximum(R, 1) ** -slope * np.exp(-(R / hi) ** 2), (N, N))
    return h / h.std()


def photo(name):
    """Яркость снимка без крупных пятен, по ним заметен повтор."""
    im = bpy.data.images.load(os.path.join(HERE, "textures", name + ".jpg"))
    im.scale(N, N)
    px = np.empty(N * N * 4, np.float32)
    im.pixels.foreach_get(px)
    return cloud(9, 400, 0, px.reshape(N, N, 4)[..., :3] @ np.array((.3, .5, .2), np.float32))


def strokes(many, length, wide, ink, turn=None):
    """Черточки случайного направления, через край плитки переходят на другую сторону."""
    img = np.zeros((N, N), np.float32)
    x, y = rnd.random(many) * N, rnd.random(many) * N
    a = rnd.random(many) * 2 * np.pi if turn is None else rnd.normal(turn, .12, many)
    bend, ln, tone = rnd.normal(0, .004, many), rnd.uniform(*length, many), rnd.uniform(.3, 1, many) * ink
    for q in range(int(ln.max())):
        on = q < ln
        for d in range(wide):
            i, j = (y[on] + d * np.cos(a[on])).astype(int) % N, (x[on] - d * np.sin(a[on])).astype(int) % N
            img[i, j] = np.maximum(img[i, j], (tone[on] * np.minimum(1, (ln[on] - q) / 20)).astype(np.float32))
        x += np.cos(a); y += np.sin(a); a += bend
    return img


# Ржавчина: тёмная буро-коричневая корка; рыжину по краю добавляет шейдер
grain = .8 * photo("rusty_metal_04") + .8 * photo("rust_coarse_01")
crust = spread(cloud(4, 60, 1.3) + .55 * cloud(30, 300, .6) + .45 * grain)
fine = spread(cloud(60, 420, .3) + .5 * grain)
ramp = np.array([(0, .018, .0112, .0086), (.25, .031, .0184, .0135), (.55, .049, .0282, .0200), (.80, .068, .0375, .0255), (1, .096, .0510, .0320)])
k = np.clip(.72 * crust + .28 * fine, 0, 1)
col = np.dstack([np.interp(k, ramp[:, 0], ramp[:, i]) for i in (1, 2, 3)]) * (.84 + .32 * fine[..., None])
srgb = np.where(col > .0031308, 1.055 * col ** (1 / 2.4) - .055, col * 12.92)
wear.save(os.path.join(OUT, "wear_rust.png"), np.dstack([srgb, spread(.6 * crust + .6 * fine)]))

# Шлифовка: пучки дуг от круга болгарки поверх мелких рисок наждачки
sand = np.maximum(strokes(5200, (60, 260), 1, 1.0), .75 * strokes(16000, (25, 110), 1, 1.0, .5))
sand = np.clip(.35 + .5 * sand + .10 * cloud(20, 200, .5), 0, 1)
edge = spread(cloud(10, 400, .95))
hair = np.maximum(strokes(130, (60, 420), 1, 1.0), .55 * strokes(420, (20, 160), 1, 1.0))
wear.save(os.path.join(OUT, "wear_tile.png"), np.dstack([sand, edge, hair, spread(cloud(3, 200, 1.0))]))
print("Плитки износа готовы")
