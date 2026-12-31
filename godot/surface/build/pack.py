"""Текстуры земли, дороги и воды.  python3 surface/build/pack.py <папка с исходниками polyhaven: имя_c.jpg _n _r _h>
<имя>_c.png — цвет + высота в альфе, <имя>_n.png — нормаль XY + шероховатость; noise.png — шумы, waves.png — рябь, leaves — в шейдере."""
import os, subprocess, sys
import numpy as np

RAW, OUT = sys.argv[1], os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tex")
IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=true
compress/normal_map=2
mipmaps/generate=true
detect_3d/compress_to=0
"""


def load(p, n):
    b = subprocess.run(["ffmpeg", "-v", "error", "-i", p, "-vf", f"scale={n}:{n}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(b, np.uint8).reshape(n, n, 3) / 255.0


def save(name, a):
    n, c = a.shape[0], a.shape[2]
    raw = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba" if c == 4 else "rgb24", "-s", f"{n}x{n}", "-i", "-", f"{OUT}/{name}.png"], input=raw, check=True)
    if not os.path.exists(f"{OUT}/{name}.png.import"):
        open(f"{OUT}/{name}.png.import", "w").write(IMPORT)


def fbm(n, cells, seed, octaves=5, gain=0.5, stretch=1):
    """Бесшовный шум 0..1, растянутый до полного размаха."""
    out, amp = np.zeros((n, n)), 1.0
    for o in range(octaves):
        cx, cy = cells * 2 ** o, max(1, cells * 2 ** o // stretch)
        if cx > n // 2: break
        r = np.random.default_rng(seed + o).random((cy, cx))
        u, v = np.arange(n) * cx / n, np.arange(n) * cy / n
        i, j = u.astype(int), v.astype(int)
        f, g = u - i, (v - j)[:, None]
        f, g = f * f * (3 - 2 * f), g * g * (3 - 2 * g)
        a = lambda y, x: r[np.ix_((j + y) % cy, (i + x) % cx)]
        out += amp * ((a(0, 0) * (1 - f) + a(0, 1) * f) * (1 - g) + (a(1, 0) * (1 - f) + a(1, 1) * f) * g)
        amp *= gain
    return (np.argsort(np.argsort(out.ravel())) / (n * n - 1)).reshape(n, n)  # поровну всех значений: порог в шейдере = доля площади


for name, n in (("asphalt_02", 2048), ("worn_asphalt", 1024), ("dry_decay_leaves", 1024), ("mud_forest", 1024), ("stony_dirt_path", 1024), ("forest_leaves_02", 1024)):
    c, nor, r, h = (load(f"{RAW}/{name}_{k}.jpg", n) for k in "cnrh")
    lo, hi = np.percentile(h[..., 0], [1, 99])
    save(name + "_c", np.dstack([c, (h[..., 0] - lo) / (hi - lo)]))
    save(name + "_n", np.dstack([nor[..., 0], nor[..., 1], r[..., 0]]))
    print(name, "средний цвет", (c.reshape(-1, 3).mean(0) * 255).astype(int), "шерох", r.mean().round(2))

save("noise", np.dstack([fbm(1024, 4, 1), fbm(1024, 32, 20, 5), fbm(1024, 8, 40, 6, 0.65), fbm(1024, 128, 60, 3)]))

# Рябь: спектр с преобладающим ветром вдоль X, наклоны поверхности + высота
n = 512
k = np.fft.fftfreq(n) * n
kx, ky = np.meshgrid(k, k)
q = np.hypot(kx, ky); q[0, 0] = 1
spec = np.exp(-(3.0 / q) ** 2) / q ** 1.9 * np.exp(-(q / 110) ** 2) * (0.25 + np.abs(kx / q) ** 3)
rng = np.random.default_rng(7)
w = np.fft.fft2(rng.normal(size=(n, n))) * spec
hgt = np.fft.ifft2(w).real
sx, sy = np.fft.ifft2(w * 1j * kx).real, np.fft.ifft2(w * 1j * ky).real
s = max(np.percentile(np.abs(sx), 99.5), np.percentile(np.abs(sy), 99.5))
save("waves", np.dstack([sx / s * 0.5 + 0.5, sy / s * 0.5 + 0.5, (hgt - hgt.min()) / (hgt.max() - hgt.min())]))
