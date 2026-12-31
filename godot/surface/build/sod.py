"""Дернина: прижатая сухая трава клочьями, без исходников.  python3 surface/build/sod.py
sod_c.png — цвет (среднее около 0.3 в линейном) + высота в альфе, sod_n.png — нормаль XY + шероховатость. Плитка 2.6 м."""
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


turn = soft(3.0, 1) * 5.0  # клочья уложены каждый в свою сторону
lump = soft(6.0, 2)
tone = soft(9.0, 3)

count, steps = 26000, 260
x, y = rng.random(count) * N, rng.random(count) * N
order = np.argsort(rng.random(count) + 0.5 * lump[y.astype(int), x.astype(int)])  # на бугре травинки сверху
x, y = x[order], y[order]
ang = turn[y.astype(int), x.astype(int)] + rng.normal(size=count) * 0.38
bend = rng.normal(size=count) * 0.7
size = rng.uniform(90, 300, count)
wide = rng.uniform(2.0, 5.5, count)
# Солома, бурая, оливковая, серая
kinds = np.array([[0.46, 0.33, 0.20], [0.33, 0.21, 0.12], [0.25, 0.24, 0.12], [0.36, 0.32, 0.27]])
near = tone[y.astype(int), x.astype(int)]
pick = np.where(rng.random(count) < 0.35 + 0.5 * near, 2, rng.choice([0, 1, 1, 3], count))
col = kinds[pick] * rng.uniform(0.45, 1.35, (count, 1))

color = np.full((N, N, 3), [0.07, 0.045, 0.028]) * (1.0 + 0.5 * rng.random((N, N, 1)))
high = np.zeros((N, N))
t = np.linspace(0, 1, steps)
for i in range(count):
    a = ang[i] + bend[i] * t
    dx, dy = np.cos(a), np.sin(a)
    px, py = x[i] + np.cumsum(dx) * size[i] / steps, y[i] + np.cumsum(dy) * size[i] / steps
    half = wide[i] * (1.0 - t ** 2) * 0.5 + 0.4
    for o in np.arange(-3, 3.1, 0.7):
        ok = np.abs(o) <= half
        u, v = (px - dy * o)[ok].astype(int) % N, (py + dx * o)[ok].astype(int) % N
        round_ = 1.0 - (o / (half[ok] + 0.3)) ** 2
        color[v, u] = col[i] * (0.55 + 0.45 * round_)[:, None]
        high[v, u] = 0.25 + 0.6 * i / count + 0.15 * round_

gx = (np.roll(high, -1, 1) - np.roll(high, 1, 1)) * 2.4
gy = (np.roll(high, -1, 0) - np.roll(high, 1, 0)) * 2.4
color *= (0.35 + 0.8 * high + 0.25 * lump)[..., None].clip(0.15)


def half(a):
    k = N // OUT_N
    return a.reshape(OUT_N, k, OUT_N, k, -1).mean((1, 3))


def save(name, a):
    raw = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba" if a.shape[2] == 4 else "rgb24", "-s", f"{OUT_N}x{OUT_N}", "-i", "-", f"{OUT}/{name}.png"], input=raw, check=True)
    if not os.path.exists(f"{OUT}/{name}.png.import"):
        open(f"{OUT}/{name}.png.import", "w").write(open(f"{OUT}/noise.png.import").read().split("uid=")[0] + "\n[params]\n\ncompress/mode=2\ncompress/high_quality=true\ncompress/normal_map=2\nmipmaps/generate=true\ndetect_3d/compress_to=0\n")


color = half(color)
color = color ** 1.35
color *= 0.3 / color.mean()
save("sod_c", np.dstack([color.clip(0, 1) ** (1 / 2.2), half(high)]))
save("sod_n", np.dstack([0.5 - half(gx), 0.5 + half(gy), np.full((OUT_N, OUT_N, 1), 0.93)]))
print("средний", color.mean((0, 1)).round(3))
