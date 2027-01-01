"""Дернина и лесная подстилка, без исходников.  python3 surface/build/sod.py
sod — прижатая зелёная трава с редкой ветошью, плитка 2,6 м; needles — мох и опавшая хвоя с редкими листьями и веточками, 2 м.
<имя>_c.png — цвет (среднее 0,3 в линейном, тон задаёт land.gdshaderinc) + высота в альфе, <имя>_n.png — нормаль XY + шероховатость."""
import os, subprocess
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tex")
N, OUT_N = 2048, 1024
rng = np.random.default_rng(5)


def soft(cells, seed):
    """Бесшовный гладкий шум -1..1."""
    f = np.fft.fftfreq(N) * N
    q = np.hypot(*np.meshgrid(f, f))
    a = np.fft.ifft2(np.fft.fft2(np.random.default_rng(seed).normal(size=(N, N))) * np.exp(-(q / cells) ** 2)).real
    return a / np.abs(a).max()


def scatter(count, over):
    """Места штрихов; где over больше, штрихи ложатся сверху."""
    x, y = rng.random(count) * N, rng.random(count) * N
    order = np.argsort(rng.random(count) + 0.5 * over[y.astype(int), x.astype(int)])
    return x[order], y[order]


def strokes(color, high, x, y, ang, bend, size, wide, col, low, top, tip=2.0):
    """Штрихи один поверх другого, высота растёт от low до top. tip — где сужается: 2 — к концу, 0 — листом к обоим концам."""
    count, steps = len(x), int(max(size.max(), 8))
    t = np.linspace(0, 1, steps)
    across = np.arange(-wide.max() / 2 - 0.4, wide.max() / 2 + 0.5, 0.7)
    shape = 1.0 - t ** 2 if tip else np.sin(np.pi * t) ** 1.2
    for i in range(count):
        a = ang[i] + bend[i] * t
        dx, dy = np.cos(a), np.sin(a)
        px, py = x[i] + np.cumsum(dx) * size[i] / steps, y[i] + np.cumsum(dy) * size[i] / steps
        half = wide[i] * shape * 0.5 + 0.4
        for o in across:
            ok = np.abs(o) <= half
            u, v = (px - dy * o)[ok].astype(int) % N, (py + dx * o)[ok].astype(int) % N
            round_ = 1.0 - (o / (half[ok] + 0.3)) ** 2
            color[v, u] = col[i] * (0.55 + 0.45 * round_)[:, None]
            high[v, u] = low + (top - low) * i / count + 0.15 * round_


def half(a):
    k = N // OUT_N
    return a.reshape(OUT_N, k, OUT_N, k, -1).mean((1, 3))


def png(name, a):
    raw = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba" if a.shape[2] == 4 else "rgb24", "-s", f"{OUT_N}x{OUT_N}", "-i", "-", f"{OUT}/{name}.png"], input=raw, check=True)
    if not os.path.exists(f"{OUT}/{name}.png.import"):
        open(f"{OUT}/{name}.png.import", "w").write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=true\ncompress/normal_map=2\nmipmaps/generate=true\ndetect_3d/compress_to=0\n')


def save(name, color, high, lump):
    gx = (np.roll(high, -1, 1) - np.roll(high, 1, 1)) * 2.4
    gy = (np.roll(high, -1, 0) - np.roll(high, 1, 0)) * 2.4
    color = half(color * (0.35 + 0.8 * high + 0.25 * lump)[..., None].clip(0.15)) ** 1.35
    color *= 0.3 / color.mean()
    png(name + "_c", np.dstack([color.clip(0, 1) ** (1 / 2.2), half(high)]))
    png(name + "_n", np.dstack([0.5 - half(gx), 0.5 + half(gy), np.full((OUT_N, OUT_N, 1), 0.93)]))
    print(name, "средний", color.mean((0, 1)).round(3))


def sod():
    turn, lump, tone = soft(3.0, 1) * 5.0, soft(6.0, 2), soft(9.0, 3)  # клочья уложены каждый в свою сторону
    color = np.full((N, N, 3), [0.045, 0.055, 0.025]) * (1.0 + 0.5 * rng.random((N, N, 1)))
    high = np.zeros((N, N))
    count = 26000
    x, y = scatter(count, lump)
    at = y.astype(int), x.astype(int)
    # Сочная, тёмная, оливковая; ветошь соломенная и бурая — каждая восьмая
    green = np.array([[0.24, 0.31, 0.13], [0.17, 0.24, 0.10], [0.30, 0.31, 0.15]])
    dry = np.array([[0.44, 0.37, 0.22], [0.31, 0.24, 0.14]])
    pick = np.where(rng.random(count) < 0.3 + 0.5 * tone[at], 2, rng.integers(0, 2, count))
    col = np.where(rng.random((count, 1)) < 0.12, dry[rng.integers(0, 2, count)], green[pick]) * rng.uniform(0.5, 1.35, (count, 1))
    strokes(color, high, x, y, turn[at] + rng.normal(size=count) * 0.38, rng.normal(size=count) * 0.7,
            rng.uniform(90, 300, count), rng.uniform(2.0, 5.5, count), col, 0.25, 0.85)
    save("sod", color, high, lump)


def needles():
    lump, moss = soft(7.0, 12), soft(5.0, 13) + 0.35 * soft(24.0, 14)
    color = np.full((N, N, 3), [0.10, 0.075, 0.05]) * (0.7 + 0.6 * rng.random((N, N, 1)))
    high = np.zeros((N, N))

    def lay(count, sizes, wides, cols, low, top, where, tip=2.0):
        x, y = scatter(count, lump)
        ok = where(moss[y.astype(int), x.astype(int)])
        x, y = x[ok], y[ok]
        n = len(x)
        col = np.array(cols)[rng.integers(0, len(cols), n)] * rng.uniform(0.6, 1.3, (n, 1))
        strokes(color, high, x, y, rng.random(n) * 6.283, rng.normal(size=n) * 0.25, rng.uniform(*sizes, n), rng.uniform(*wides, n), col, low, top, tip)

    grain = lambda m: rng.normal(size=len(m)) * 0.10
    lay(26000, (35, 75), (1.5, 2.6), [[0.29, 0.20, 0.12], [0.22, 0.15, 0.09], [0.35, 0.26, 0.15]], 0.1, 0.4, lambda m: m + grain(m) < 0.12)
    lay(90000, (9, 26), (2.5, 5.0), [[0.19, 0.25, 0.09], [0.14, 0.20, 0.08], [0.26, 0.29, 0.11]], 0.35, 0.75, lambda m: m + grain(m) > -0.06)
    lay(5000, (35, 75), (1.5, 2.6), [[0.36, 0.26, 0.15], [0.25, 0.17, 0.10]], 0.5, 0.8, lambda m: m < 9)
    lay(60, (120, 420), (5, 11), [[0.27, 0.23, 0.18], [0.18, 0.14, 0.10]], 0.6, 0.8, lambda m: m < 9)
    lay(60, (50, 85), (20, 34), [[0.27, 0.16, 0.08], [0.20, 0.12, 0.07], [0.29, 0.24, 0.10]], 0.6, 0.8, lambda m: m < 9, 0.0)
    save("needles", color, high, lump)


sod()
needles()
