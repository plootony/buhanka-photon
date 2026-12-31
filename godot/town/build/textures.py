"""Слои атласа материалов: приводит исходники Poly Haven к общему виду и рисует вывески и мозаику.
  python3 town/build/textures.py <папка с jpg> [sign — только лист вывесок, jpg не нужны]  →  <папка>/out/*.raw (RGBA8 с мипами), дальше build/assemble.gd tex
Цвет слоя поделён на свой средний, поэтому настоящий цвет целиком задаёт оттенок вершины."""
import os, subprocess, sys
os.environ["QT_QPA_PLATFORM"] = "offscreen"
import numpy as np
from PySide6.QtGui import QImage, QPainter, QFont, QColor, QGuiApplication, QPen, QPolygonF, QPainterPath
from PySide6.QtCore import Qt, QRectF, QPointF

SRC = sys.argv[1]; ONLY_SIGN = "sign" in sys.argv[2:]; OUT = SRC + "/out"; os.makedirs(OUT, exist_ok=True)
N = 1024
rng = np.random.default_rng(4)
lin = lambda c: np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
srgb = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.clip(c, 0, None) ** (1 / 2.4) - 0.055)


def load(name, ch=3):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", f"{SRC}/{name}.jpg", "-vf", f"scale={N}:{N}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    a = np.frombuffer(raw, np.uint8).reshape(N, N, 3) / 255.0
    return a if ch == 3 else a[..., :1]


def save(name, a, color):
    """RGBA 0..1 с мипами; color — усреднять в линейном."""
    out = []
    v = a.copy()
    if color: v[..., :3] = lin(v[..., :3])
    n = N
    while True:
        w = v.copy()
        if color: w[..., :3] = srgb(w[..., :3])
        out.append((np.clip(w, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes())
        if n == 1: break
        v = (v[::2, ::2] + v[1::2, ::2] + v[::2, 1::2] + v[1::2, 1::2]) / 4; n //= 2
    open(f"{OUT}/{name}.raw", "wb").write(b"".join(out))


def layer(i, src, keep=0.35, contrast=1.0):
    """keep — сколько оставить своей цветности."""
    c = lin(load(src + "_c")); g = c @ [0.25, 0.6, 0.15]
    c = g[..., None] + (c - g[..., None]) * keep
    c = c / g.mean()
    c = np.clip(1 + (c - 1) * contrast, 0.03, 3.9)
    c = srgb(c * 0.25)  # в шейдере ×4: запас на светлое
    r, ao = load(src + "_r", 1), load(src + "_a", 1); h = load(src + "_h", 1); n = load(src + "_n")
    h = (h - h.min()) / max(h.max() - h.min(), 1e-3)
    save(f"c{i}", np.concatenate([c, h], -1), True)
    save(f"n{i}", np.concatenate([n[..., :2], r, ao], -1), False)
    print(i, src, "средняя яркость исходника %.3f" % g.mean())


for i, (s, k, q) in enumerate([("dirty_concrete", 0.5, 1.1), ("gravel_embedded_concrete", 0.4, 0.9), ("worn_mossy_plasterwall", 0.7, 1.0), ("blue_plaster_weathered", 0.12, 1.2),
                               ("painted_worn_brick", 0.35, 1.0), ("factory_brick", 0.6, 1.0), ("worn_corrugated_iron", 0.12, 0.8), ("rusty_painted_metal", 0.10, 0.55),
                               ("wood_peeling_paint_weathered", 0.22, 0.75), ("bitumen", 0.5, 1.0)]):
    if not ONLY_SIGN: layer(i, s, k, q)

app = QGuiApplication([])


def canvas():
    im = QImage(N, N, QImage.Format_RGB888); im.fill(QColor(90, 88, 84)); return im


def pixels(im):
    p = np.frombuffer(im.constBits(), np.uint8).reshape(im.height(), im.bytesPerLine())[:, :im.width() * 3].reshape(im.height(), im.width(), 3) / 255.0
    return p.copy()


def cloud(sx, sy, seed):
    r = np.random.default_rng(seed); f = np.fft.fft2(r.standard_normal((N, N))); u, v = np.meshgrid(np.fft.fftfreq(N) * N, np.fft.fftfreq(N) * N); q = np.hypot(u / sx, v / sy)
    a = np.real(np.fft.ifft2(f * 1 / (0.3 + q) ** 1.6 * np.exp(-(q / 8) ** 2))); a = (a - a.mean()) / a.std(); return np.clip(a * 0.22 + 0.5, 0, 1)


def text(p, r, s, size, color, family="Liberation Sans", bold=True, stretch=100, flags=Qt.AlignCenter):
    f = QFont(family); f.setPixelSize(size); f.setBold(bold); f.setStretch(stretch); p.setFont(f); p.setPen(QColor(color)); p.drawText(QRectF(*r), flags, s)


# --- вывески: место на листе (x, y, w, h в пикселях) — в build/kit.py: SIGN
im = canvas(); p = QPainter(im); p.setRenderHint(QPainter.Antialiasing)
p.fillRect(0, 0, 1024, 160, QColor("#8f8a7c")); text(p, (0, 0, 1024, 160), "ПРОДУКТЫ", 128, "#6b1f1a", stretch=112)
p.fillRect(0, 160, 512, 128, QColor("#8c8d8a")); text(p, (0, 160, 512, 128), "D2L", 112, "#23303f")
p.fillRect(512, 160, 512, 128, QColor("#58626a")); text(p, (512, 160, 512, 128), "РЕМОНТ ОБУВИ", 58, "#b9b6a6")
p.fillRect(0, 288, 256, 384, QColor("#a09e94"))  # расписание
text(p, (0, 292, 256, 40), "АВТОБУС № 4", 28, "#22262c"); text(p, (0, 328, 256, 26), "D2L — Озёрная — Лесхоз", 17, "#22262c", bold=False)
p.setPen(QPen(QColor("#45484c"), 2))
for i in range(9): p.drawLine(16, 362 + i * 34, 240, 362 + i * 34)
for x in (16, 90, 165, 240): p.drawLine(x, 362, x, 362 + 8 * 34)
for i in range(8):
    for j in range(3):
        if (i, j) in ((6, 2), (7, 1), (7, 2)): continue
        text(p, (16 + j * 75, 362 + i * 34, 75, 34), "%02d:%02d" % (6 + i * 2 - (i > 4), (7 + j * 19 + i * 11) % 60), 20, "#2a2d33", bold=False)
p.fillRect(256, 288, 256, 256, QColor("#6f6253"))  # доска объявлений
for x, y, w, h, c, s in ((268, 300, 84, 116, "#a8a69b", "ПРОДАМ\nдиван"), (362, 296, 70, 98, "#a39f8c", "Пропала\nсобака"), (440, 310, 62, 88, "#9c9a92", "Сниму\nкомнату"), (274, 428, 96, 66, "#a29b86", "СОБРАНИЕ\nв 18:00"), (380, 408, 60, 84, "#aaa89f", "КУПЛЮ\nрога"), (446, 412, 56, 118, "#98958a", "График\nотключения\nводы")):
    p.fillRect(x, y, w, h, QColor(c)); text(p, (x, y + 3, w, 40), s, 13, "#2b2b2e"); p.setPen(QPen(QColor("#6d6d6d"), 1))
    for k in range((h - 46) // 7): p.drawLine(x + 6, y + 46 + k * 7, x + w - 6 - (k * 13) % 20, y + 46 + k * 7)
for i, s in enumerate(("ОЗЁРНАЯ  4", "ОЗЁРНАЯ  6", "ОЗЁРНАЯ  7", "ОЗЁРНАЯ  9", "ЛЕСНАЯ  2", "ЛЕСНАЯ  5")):
    p.fillRect(512, 288 + i * 64, 256, 64, QColor("#2b3f58")); p.setPen(QPen(QColor("#9d9e99"), 3)); p.drawRect(517, 293 + i * 64, 246, 54); text(p, (512, 288 + i * 64, 256, 64), s, 32, "#b7b8b2")
p.fillRect(768, 288, 192, 288, QColor("#263f66")); p.fillRect(784, 304, 160, 256, QColor("#a7a8a4"))  # остановка
p.setPen(Qt.NoPen); p.setBrush(QColor("#1b1d20")); p.drawRoundedRect(804, 344, 120, 168, 14, 14); p.setBrush(QColor("#a7a8a4")); p.drawRoundedRect(816, 362, 96, 66, 6, 6); p.drawEllipse(816, 470, 20, 20); p.drawEllipse(892, 470, 20, 20)
p.setBrush(QColor("#1b1d20")); p.drawRect(812, 508, 22, 22); p.drawRect(894, 508, 22, 22)
p.fillRect(256, 544, 128, 128, QColor("#8c7a2c")); p.setBrush(Qt.NoBrush); p.setPen(QPen(QColor("#191919"), 8)); p.drawPolygon(QPolygonF([QPointF(320, 556), QPointF(374, 658), QPointF(266, 658)]))
p.setPen(QPen(QColor("#191919"), 9)); p.drawPolyline(QPolygonF([QPointF(330, 588), QPointF(308, 622), QPointF(332, 622), QPointF(312, 652)]))
p.fillRect(384, 544, 128, 128, QColor("#9b9a92")); text(p, (384, 544, 128, 128), "4", 100, "#23303f")
for i in range(4):  # таблички подъездов
    x, y = 768 + i % 2 * 128, 576 + i // 2 * 40; p.fillRect(x, y, 128, 40, QColor("#8f9290")); text(p, (x, y + 1, 128, 22), f"ПОДЪЕЗД {i + 1}", 16, "#23303f"); text(p, (x, y + 20, 128, 18), f"кв. {i * 20 + 1}–{i * 20 + 20}", 13, "#23303f", bold=False)
p.fillRect(768, 656, 256, 48, QColor("#7d8078")); text(p, (768, 656, 256, 48), "КОТЕЛЬНАЯ", 34, "#5a2019")
p.fillRect(0, 672, 768, 32, QColor("#8a8a82"))  # номера гаражей и сараев
for i in range(12): text(p, (i * 64, 672, 64, 32), str(i + 1), 28, "#2a2d30")
# полка с товаром: виднеется в окне киоска
p.fillRect(0, 704, 1024, 320, QColor("#2c241c"))
pal = ["#7a2a20", "#2e5a3a", "#96803a", "#2e4a72", "#8d8a80", "#6a4526", "#8a5a2a", "#4a2a44", "#a09468"]
for row in range(4):
    y = 704 + row * 80; x = 4
    while x < 1010:
        w = int(rng.integers(14, 44)); h = int(rng.integers(34, 64)); c = pal[int(rng.integers(len(pal)))]; m = int(rng.integers(1, 5))
        for k in range(m):
            if x + w > 1020: break
            if w < 24: p.setPen(Qt.NoPen); p.setBrush(QColor(c)); p.drawRoundedRect(x, y + 72 - h, w - 2, h, 6, 6); p.fillRect(x + w // 2 - 4, y + 72 - h - 7, 7, 9, QColor(c).darker(130))
            else: p.fillRect(x, y + 72 - h, w - 2, h, QColor(c))
            p.fillRect(x + 1, y + 72 - h // 2 - 5, w - 4, 11, QColor("#a49c86")); x += w
        x += int(rng.integers(2, 12))
    p.fillRect(0, y + 72, 1024, 8, QColor("#5c5444"))
p.end()
a = pixels(im); w = cloud(24, 24, 1)[..., None]; s = cloud(60, 4, 2)[..., None]; fade = np.ones((N, N, 1)); fade[704:] = 0
a = a * (1 - fade * (0.10 + 0.55 * np.clip(w * 1.6 - 0.5, 0, 1))) + np.array([0.30, 0.25, 0.20]) * fade * 0.42 * np.clip(s * 1.7 - 0.62, 0, 1)
one = np.ones((N, N, 1))
save("c10", np.concatenate([a, one * 0.5], -1), True); save("n10", np.concatenate([one * 0.5, one * 0.5, 0.62 + 0.3 * w, one], -1), False)
if ONLY_SIGN: sys.exit()

# --- мозаика: верх — картина на заднюю стену остановки (2:1), низ — волны на боковые
im = canvas(); p = QPainter(im); p.setRenderHint(QPainter.Antialiasing)
g = [("#20364a", 0, 130), ("#33536a", 130, 90), ("#5f7f86", 220, 60), ("#8d8f78", 280, 40)]
for c, y, h in g: p.fillRect(0, y, 1024, h, QColor(c))
p.setPen(Qt.NoPen); p.setBrush(QColor("#a8672c")); p.drawEllipse(690, 130, 190, 190); p.setBrush(QColor("#8c3a26")); p.drawEllipse(725, 165, 120, 120)
p.setPen(QPen(QColor("#a87c3a"), 9))
for k in range(16):
    t = k / 16 * 6.2832; p.drawLine(QPointF(785 + 112 * np.cos(t), 225 + 112 * np.sin(t)), QPointF(785 + 170 * np.cos(t), 225 + 170 * np.sin(t)))
p.setPen(Qt.NoPen)
for c, y0, am in (("#2f4a3c", 300, 26), ("#23392f", 330, 18)):
    pa = QPainterPath(); pa.moveTo(0, 512)
    for x in range(0, 1025, 16): pa.lineTo(x, y0 + am * np.sin(x / 95 + y0) + (abs((x // 16) % 4 - 2)) * 9)
    pa.lineTo(1024, 512); p.setBrush(QColor(c)); p.drawPath(pa)
for i, c in enumerate(("#3f6f80", "#28506a", "#5d8c94", "#1f3d55")):
    pa = QPainterPath(); y0 = 378 + i * 34; pa.moveTo(0, 512)
    for x in range(0, 1025, 8): pa.lineTo(x, y0 + 13 * np.sin(x / 40 + i * 1.7))
    pa.lineTo(1024, 512); p.setBrush(QColor(c)); p.drawPath(pa)
p.setBrush(QColor("#a9a79a"))  # птицы
for x, y, s in ((170, 120, 1.5), (300, 80, 1.1), (390, 165, 0.8), (520, 105, 0.9)):
    pa = QPainterPath(QPointF(x - 58 * s, y - 20 * s)); pa.quadTo(x - 22 * s, y - 34 * s, x, y); pa.quadTo(x + 22 * s, y - 34 * s, x + 58 * s, y - 20 * s); pa.quadTo(x + 24 * s, y - 14 * s, x, y + 16 * s); pa.quadTo(x - 24 * s, y - 14 * s, x - 58 * s, y - 20 * s); p.drawPath(pa)
p.setBrush(QColor("#93402c")); p.drawPolygon(QPolygonF([QPointF(210, 380), QPointF(420, 380), QPointF(380, 420), QPointF(245, 420)])); p.setBrush(QColor("#a7a596")); p.drawPolygon(QPolygonF([QPointF(312, 210), QPointF(312, 370), QPointF(410, 370)])); p.drawPolygon(QPolygonF([QPointF(300, 240), QPointF(300, 370), QPointF(230, 370)]))
p.fillRect(0, 512, 1024, 512, QColor("#7f8478"))
for i in range(7):
    pa = QPainterPath(); y0 = 540 + i * 70; p.setBrush(Qt.NoBrush); p.setPen(QPen(QColor(("#28506a", "#93402c", "#3f6f80")[i % 3]), 30)); pa.moveTo(0, y0)
    for x in range(0, 1025, 8): pa.lineTo(x, y0 + 22 * np.sin(x / 1024 * 6.2832 * 6))
    p.drawPath(pa)
p.end()
a = pixels(im); T = 8  # кубик 8 px
y, x = np.mgrid[0:N, 0:N]; ty, tx = y // T, (x + (y // T % 2) * 0) // T
mean = a.reshape(N // T, T, N // T, T, 3).mean((1, 3)); jit = rng.normal(1, 0.16, (N // T, N // T, 1)); mean = lin(mean) * jit + rng.normal(0, 0.006, (N // T, N // T, 3))
hole = rng.random((N // T, N // T)); blot = cloud(6, 6, 9)[::T, ::T]; gone = hole < np.clip((blot - 0.62) * 5, 0.004, 0.97)
gx, gy = np.abs((x % T) - 3.5) / 4, np.abs((y % T) - 3.5) / 4; grout = np.clip((np.maximum(gx, gy) - 0.72) * 6, 0, 1)
g2 = gone[ty, tx]; col = mean[ty, tx]; mortar = np.array([0.115, 0.108, 0.098]) * (0.7 + 0.6 * cloud(40, 40, 3)[..., None])
col = np.where(g2[..., None], mortar * 0.8, col * (1 - grout[..., None]) + mortar * grout[..., None]); col *= 0.75 + 0.4 * cloud(30, 6, 5)[..., None]
tilt = rng.normal(0, 0.05, (N // T, N // T, 2))[ty, tx] * (~g2)[..., None]
save("c11", np.concatenate([srgb(np.clip(col, 0, 1)), one * 0.5], -1), True)
rough = np.where(g2, 0.95, 0.5 + 0.4 * grout)[..., None]
save("n11", np.concatenate([0.5 + tilt, rough, 1 - 0.4 * grout[..., None]], -1), False)

# --- тройной шум для грязи: R — потёки, G — пятна, B — мелочь, A — крупные разводы
save("n12", np.stack([cloud(70, 2.2, 21), cloud(9, 9, 22), cloud(60, 60, 23), cloud(3, 3, 24)], -1), False)
