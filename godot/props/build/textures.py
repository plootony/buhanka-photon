"""Оцинковка с износом (tex/wear.png) и лист дорожных знаков (tex/signs.png).
  python3 props/build/textures.py"""
import os, subprocess
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tex")
FONT = "/usr/share/fonts/liberation/LiberationSans-Bold.ttf"
rng = np.random.default_rng(7)


def save(a, path, extra=()):
    h, w, _ = a.shape
    raw = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-i", "-", *extra, path], input=raw, check=True)


def cloud(n, fx, fy, power=1.6):
    """Бесшовный шум 0..1; fx, fy — предельные частоты (вытянутость пятен)."""
    f = np.fft.fft2(rng.standard_normal((n, n)))
    u, v = np.meshgrid(np.fft.fftfreq(n) * n, np.fft.fftfreq(n) * n)
    r = np.hypot(u / fx, v / fy)
    f *= np.where(r > 0, 1 / (0.15 + r) ** power, 0) * np.exp(-(r / 6) ** 2)
    a = np.real(np.fft.ifft2(f))
    a = (a - a.mean()) / a.std()
    return np.clip(a * 0.2 + 0.5, 0, 1)


# --- износ: R — яркость цинка (морозный узор и потёки), G — шероховатость, B — где раньше проступает ржавчина
n = 512
pts = rng.random((900, 2)) * n
tone = rng.random(900)
y, x = np.mgrid[0:n, 0:n]
best = np.full((n, n), 1e9); cell = np.zeros((n, n))
for (px, py), t in zip(pts, tone):
    dx = np.abs(x - px); dx = np.minimum(dx, n - dx)
    dy = np.abs(y - py); dy = np.minimum(dy, n - dy)
    d = dx * dx + dy * dy
    m = d < best
    best = np.where(m, d, best); cell = np.where(m, t, cell)
streak = cloud(n, 40, 3)
spots = cloud(n, 12, 12, 1.3)
save(np.dstack([0.5 + (cell - 0.5) * 0.16 + (streak - 0.5) * 0.5 + (spots - 0.5) * 0.3,
                0.5 + (spots - 0.5) * 0.7 + (cell - 0.5) * 0.12,
                cloud(n, 22, 14, 1.1)]), os.path.join(OUT, "wear.png"))

# --- знаки, лист 2048 × 2048
S = 2048
BLUE, WHITE, RED, INK = (0.022, 0.16, 0.42), (0.80, 0.81, 0.80), (0.62, 0.03, 0.03), (0.03, 0.03, 0.03)
a = np.zeros((S, S, 3)) + 0.3
yy, xx = np.mgrid[0:S, 0:S].astype(float)


def paint(mask, c):
    global a
    m = np.clip(mask, 0, 1)[..., None]
    a = a * (1 - m) + np.array(c) * m


def rbox(x0, y0, x1, y1, r):
    dx = np.maximum(np.maximum(x0 + r - xx, xx - x1 + r), 0); dy = np.maximum(np.maximum(y0 + r - yy, yy - y1 + r), 0)
    return np.where((xx > x0 - 1) & (xx < x1 + 1) & (yy > y0 - 1) & (yy < y1 + 1), r - np.hypot(dx, dy) + 0.5, 0)


def poly(p):
    """Выпуклый многоугольник, вершины по часовой стрелке на экране."""
    d = np.full((S, S), 1e9)
    for (x0, y0), (x1, y1) in zip(p, p[1:] + p[:1]):
        d = np.minimum(d, ((x1 - x0) * (yy - y0) - (y1 - y0) * (xx - x0)) / np.hypot(x1 - x0, y1 - y0))
    return d + 0.5


def line(p, w):
    d = np.full((S, S), 1e9)
    for (x0, y0), (x1, y1) in zip(p, p[1:]):
        t = np.clip(((xx - x0) * (x1 - x0) + (yy - y0) * (y1 - y0)) / ((x1 - x0) ** 2 + (y1 - y0) ** 2), 0, 1)
        d = np.minimum(d, np.hypot(xx - x0 - t * (x1 - x0), yy - y0 - t * (y1 - y0)))
    return w / 2 - d + 0.5


# Указатель: 0..2048 × 0..748
paint(rbox(0, 0, 2048, 748, 1), WHITE)
paint(rbox(26, 26, 2022, 722, 46), BLUE)
# Треугольники: опасный поворот вправо, влево, крутой спуск
for k in range(3):
    ox, oy = k * 512, 768
    tri = lambda q: [(ox + 256, oy + 14 + q * 2), (ox + 506 - q * 1.73, oy + 450 - q), (ox + 6 + q * 1.73, oy + 450 - q)]
    paint(rbox(ox, oy, ox + 512, oy + 470, 1), RED); paint(poly(tri(48)), WHITE)
    if k < 2:
        f = 1 if k == 0 else -1
        paint(line([(ox + 256 - f * 34, oy + 380), (ox + 256 - f * 34, oy + 300), (ox + 256 - f * 14, oy + 262), (ox + 256 + f * 26, oy + 236)], 32), INK)
        tip = [(ox + 256 + f * 66, oy + 212), (ox + 256 + f * 34, oy + 272), (ox + 256 + f * 2, oy + 214)]
        paint(poly(tip if f > 0 else tip[::-1]), INK)
    else:
        paint(poly([(ox + 150, oy + 300), (ox + 372, oy + 384), (ox + 150, oy + 384)]), INK)
# Круг «50»
r = np.hypot(xx - 1792, yy - 1010)
paint(rbox(1536, 768, 2048, 1252, 1), RED); paint(192 - r, WHITE)
# Километровые таблички 320 × 200
KM = ["12", "13", "14", "15"]
for k in range(4):
    paint(rbox(k * 336, 1290, k * 336 + 320, 1490, 1), WHITE); paint(rbox(k * 336 + 10, 1300, k * 336 + 310, 1480, 16), BLUE)

text = [("ДОБРО ПОЖАЛОВАТЬ", 1024, 232, 164), ("В D2L", 1024, 508, 236), ("50", 1792, 1010, 210)]
text += [(KM[k], k * 336 + 160, 1390, 150) for k in range(4)]
f = [f"drawtext=fontfile={FONT}:text='{t}':fontsize={size}:borderw={5 if size > 160 and t[0] in "ДВ" else 0}:bordercolor=0xe6e8e6:fontcolor={'0x202020' if t == '50' else '0xe6e8e6'}:x={cx}-text_w/2:y={cy}-text_h/2" for t, cx, cy, size in text]
# Считали в линейном цвете, в файл — sRGB
a = np.where(a < 0.0031308, a * 12.92, 1.055 * np.clip(a, 1e-6, 1) ** (1 / 2.4) - 0.055)
save(a, os.path.join(OUT, "signs.png"), ["-vf", ",".join(f)])
