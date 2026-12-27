"""Картинки отделки кабины для tools/cabin_trim.py: значки и повторяющиеся рисунки материалов.

    python3 tools/make_trim_face.py       (нужны numpy и ffmpeg с drawtext)
    blender ... tools/build_cabin.py

trim_face.png            значки с прозрачностью: подрулевые рычаги, сигнал на ступице, схема передач на ручке;
                         где что лежит — таблица MARKS, её же читает cabin_trim.py;
trim_<вид>.png           рисунок материала, повторяется без шва; светлота около единицы, цвет даёт материал;
trim_<вид>_n.png         нормали к нему (идут только в полную модель);
trim_parts.png, trim_parts_orm.png   палитра гладких деталей: клетки по порядку PARTS.
Стороны образцов в метрах — TILE.
"""
import math, os, subprocess
import numpy as np

DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "textures")
# Значок → место на картинке 1024×512: x0, y0, x1, y1
MARKS = {"updown": (0, 0, 128, 256), "turn": (128, 0, 384, 128), "wiper": (384, 0, 640, 224), "washer": (640, 0, 896, 256),
         "horn": (128, 128, 384, 256), "gears": (24, 280, 232, 488)}
SIZE = (1024, 512)
TILE = {"leather": (.064, .064), "cloth": (.064, .064), "insert": (.095, .08227), "rubber": (.064, .064)}
# Гладкие детали: цвет (линейный), металл, шероховатость
PARTS = {"gloss": ((.0125, .0120, .0110), .0, .22), "zinc": ((.46, .42, .17), .75, .38), "steel": ((.52, .52, .52), 1.0, .42),
         "white": ((.62, .62, .60), .0, .60), "red": ((.62, .045, .020), .0, .40), "satin": ((.0275, .0260, .0240), .0, .48),
         "dark": ((.003, .003, .003), .0, .95), "web": ((.0215, .0200, .0180), .0, .80), "mirror": ((.50, .52, .54), 1.0, .04),
         "grey": ((.42, .42, .40), .0, .55), "thread": ((.60, .60, .58), .0, .90), "iron": ((.0315, .0300, .0275), .3, .55),
         "letter": ((.0470, .0440, .0400), .0, .34)}
CELLS, CELL = 4, 16                                          # палитра 4 × 4 клетки по 16 точек


def save(name, a):
    a = np.clip(a * 255 + .5, 0, 255).astype(np.uint8)
    h, w, n = a.shape
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", {3: "rgb24", 4: "rgba"}[n], "-s", "%dx%d" % (w, h),
                    "-i", "-", os.path.join(DIR, name)], input=a.tobytes(), check=True)


def srgb(c):
    c = np.clip(np.asarray(c, float), 0, 1)
    return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)


def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ Повторяющиеся рисунки
def noise(n, lo, hi, seed):
    """Шум без шва: частоты от lo до hi волн на сторону; размах около ±1."""
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((n, n)))
    k = np.hypot(*np.meshgrid(np.fft.fftfreq(n, 1 / n), np.fft.fftfreq(n, 1 / n)))
    a = np.fft.ifft2(f * np.exp(-(k / hi) ** 2) * (1 - np.exp(-(k / lo) ** 2))).real
    return a / a.std() / 2


def cells(n, m, seed, warp):
    """Ячейки кожи: расстояние до второй точки минус до первой, в долях ячейки; без шва."""
    rng = np.random.default_rng(seed)
    p = rng.random((m, m, 2))
    y, x = np.mgrid[0:n, 0:n] / n * m
    x, y = x + warp * noise(n, 4, 14, seed + 1), y + warp * noise(n, 4, 14, seed + 2)
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    d1, d2 = np.full((n, n), 9.0), np.full((n, n), 9.0)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            q = p[(iy + dy) % m, (ix + dx) % m]
            d = np.hypot(ix + dx + q[..., 0] - x, iy + dy + q[..., 1] - y)
            d2 = np.where(d < d1, d1, np.minimum(d2, d))
            d1 = np.minimum(d1, d)
    return d2 - d1


def normal(h, side, depth):
    """Нормали (OpenGL) по высоте 0..1: side — сторона образца, depth — высота единицы, м. Ось y картинки — вниз."""
    n = h.shape[0]
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2 * depth / (side[0] / h.shape[1])
    gy = (np.roll(h, 1, 0) - np.roll(h, -1, 0)) / 2 * depth / (side[1] / n)
    v = np.dstack([-gx, -gy, np.ones_like(h)])
    return v / np.linalg.norm(v, axis=2, keepdims=True) * .5 + .5


def tile(name, tone, h, depth):
    save("trim_%s.png" % name, np.repeat(srgb(tone)[..., None], 3, 2))
    save("trim_%s_n.png" % name, normal(h, TILE[name], depth))


def leather():
    n = 1024
    f = cells(n, 34, 5, .55)
    h = step(f, .0, .42) * .8 + step(cells(n, 70, 9, .3), .0, .5) * .2 + .10 * noise(n, 3, 12, 3)
    tile("leather", .80 + .26 * (h - h.mean()) + .03 * noise(n, 100, 300, 8), h, .00022)


def cloth():
    n, t = 1024, 96                                           # нитей на сторону
    y, x = np.mgrid[0:n, 0:n] / n * t
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    over = (ix + iy) % 4 < 2                                  # саржа 2/2
    along, across = np.where(over, x, y) % 1, np.where(over, y, x) % 1
    h = np.sin(np.pi * across) ** .6 * (.75 + .25 * np.sin(np.pi * along))
    rng = np.random.default_rng(2)
    yarn = np.where(over, rng.random((t, t))[iy, ix], rng.random((t, t))[ix, iy])
    tone = (.45 + .5 * h) * (.72 + .42 * yarn) * (1 + .10 * noise(n, 20, 60, 4)) * np.where(over, 1.06, .94)
    tile("cloth", tone, h, .00018)


def insert():
    """Светлые трёхлучевые вертушки на тёмной основе, шаг 9,5 мм (фото 8.jpg)."""
    n, m = 1024, 10
    y, x = np.mgrid[0:n, 0:n] / n
    x, y = x * m, y * m * math.sqrt(3) / 2 * (TILE["insert"][1] / TILE["insert"][0]) / (math.sqrt(3) / 2)
    d = np.full((n, n), 9.0)
    def seg(ax, ay, bx, by, px, py):
        vx, vy = bx - ax, by - ay
        t = np.clip(((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy), 0, 1)
        return np.hypot(px - ax - vx * t, py - ay - vy * t)
    rows = y / (math.sqrt(3) / 2)
    iy0 = np.floor(rows).astype(int)
    for dy in range(-1, 3):
        r = iy0 + dy
        cy = r * math.sqrt(3) / 2
        off = np.where(r % 2, .5, 0)
        ix0 = np.floor(x - off).astype(int)
        for dx in range(-1, 3):
            px, py = x - (ix0 + dx + off), y - cy
            for k in range(3):                               # лучи идут к соседям и расходятся с их лучами
                a = math.radians(120 * k + 6)
                ex, ey = .52 * math.cos(a), .52 * math.sin(a)
                hx, hy = ex + .10 * math.cos(a + math.radians(75)), ey + .10 * math.sin(a + math.radians(75))
                d = np.minimum(d, np.minimum(seg(0, 0, ex, ey, px, py), seg(ex, ey, hx, hy, px, py)))
    h = step(d, .185, .115)
    thread = .5 + .5 * np.sin(2 * np.pi * (np.mgrid[0:n, 0:n][1] + np.mgrid[0:n, 0:n][0]) / n * 128)
    tone = (.13 + .87 * h) * (.86 + .14 * thread) * (1 + .06 * noise(n, 60, 200, 6))
    tile("insert", tone, h * .8 + thread * .2, .00030)


def rubber():
    n = 512
    h = .5 + .2 * noise(n, 30, 90, 1)
    tile("rubber", .80 + .10 * noise(n, 20, 80, 1), h, .00008)


# ------------------------------------------------------------------ Значки
SS = 4


class Mark:
    """Значок: белое или выдавленное. Точки — в пикселях картинки от середины, y вверх."""
    def __init__(self, name):
        x0, y0, x1, y1 = MARKS[name]
        w, h = x1 - x0, y1 - y0
        y, x = np.mgrid[0:h * SS, 0:w * SS]
        self.box, self.x, self.y = (x0, y0, x1, y1), (x + .5) / SS - w / 2, h / 2 - (y + .5) / SS
        self.a = np.zeros_like(self.x)

    def line(self, pts, r):
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            vx, vy = bx - ax, by - ay
            t = np.clip(((self.x - ax) * vx + (self.y - ay) * vy) / (vx * vx + vy * vy + 1e-9), 0, 1)
            self.a[np.hypot(self.x - ax - vx * t, self.y - ay - vy * t) < r] = 1

    def poly(self, pts, v=1):
        inside = np.zeros_like(self.a, bool)
        for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
            if ay != by:
                inside ^= ((ay > self.y) != (by > self.y)) & (self.x < (bx - ax) * (self.y - ay) / (by - ay) + ax)
        self.a[inside] = v

    def text(self, s, cx, cy, h):
        font = next(p for p in (d + "/DejaVuSans-Bold.ttf" for d in ("/usr/share/fonts/TTF", "/usr/share/fonts/truetype/dejavu",
                                                                    "/usr/share/fonts/dejavu")) if os.path.exists(p))
        raw = subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=black:s=400x400,format=gray", "-vf",
                              "drawtext=fontfile=%s:text='%s':fontcolor=white:fontsize=300:x=60:y=50" % (font, s), "-frames:v", "1",
                              "-f", "rawvideo", "-pix_fmt", "gray", "-"], stdout=subprocess.PIPE, check=True).stdout
        g = np.frombuffer(raw, np.uint8).reshape(400, 400) > 127
        ys, xs = np.where(g)
        g = g[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        k = g.shape[0] / h
        i, j = np.floor((cy + h / 2 - self.y) * k).astype(int), np.floor((self.x - cx) * k + g.shape[1] / 2).astype(int)
        ok = (i >= 0) & (j >= 0) & (i < g.shape[0]) & (j < g.shape[1])
        self.a[ok] = np.maximum(self.a[ok], g[i[ok], j[ok]])

    def small(self, a):
        h, w = a.shape
        return a.reshape(h // SS, SS, w // SS, SS).mean((1, 3))

    def white(self, out):
        x0, y0, x1, y1 = self.box
        out[y0:y1, x0:x1, :3] = srgb(.72)
        out[y0:y1, x0:x1, 3] = self.small(self.a) * .95

    def pressed(self, out, sign=1):
        """Выдавленный значок: верхняя кромка в тени, нижняя ловит свет; sign=-1 — выпуклый, он светлее основы."""
        x0, y0, x1, y1 = self.box
        lit = (np.roll(self.a, SS * 2, 0) - self.a) * sign        # > 0 под нижней кромкой
        light, dark, flat = self.small(np.clip(lit, 0, 1)), self.small(np.clip(-lit, 0, 1)), self.small(self.a)
        body = flat * .55
        tone = np.where(dark > np.maximum(light, .3), .002, np.where(light > .1, .30, .002 if sign > 0 else .11))
        out[y0:y1, x0:x1, :3] = srgb(tone)[..., None]
        out[y0:y1, x0:x1, 3] = np.clip(np.maximum(np.maximum(light * .95, dark * .9), body), 0, 1)


def arrow(m, x0, x1, y, w, head):
    """Контур стрелки ⇨ от x0 к острию x1."""
    s = 1 if x1 > x0 else -1
    b = x1 - s * head
    m.line([(x0, y - w), (b, y - w), (b, y - w * 2.1), (x1, y), (b, y + w * 2.1), (b, y + w), (x0, y + w), (x0, y - w)], 5)


def fan(m, cx, cy, k):
    """Стекло со щёткой."""
    arc = lambda r, a0, a1: [(cx + r * k * math.cos(math.radians(a)), cy + r * k * math.sin(math.radians(a))) for a in np.linspace(a0, a1, 14)]
    m.line(arc(100, 42, 138) + arc(38, 138, 42) + arc(100, 42, 43), 6 * k ** .5)
    m.line([(cx, cy + 8 * k), (cx - 46 * k, cy + 82 * k)], 6 * k ** .5)
    m.line([(cx - 8 * k, cy + 10 * k), (cx + 12 * k, cy + 2 * k)], 9 * k ** .5)


def marks():
    out = np.zeros((SIZE[1], SIZE[0], 4))
    m = Mark("updown")
    m.line([(0, -70), (0, 70)], 6)
    for s in (1, -1):
        m.poly([(-24, 66 * s), (24, 66 * s), (0, 108 * s)])
    m.white(out)
    m = Mark("turn")
    arrow(m, -14, -112, 0, 17, 44)
    arrow(m, 14, 112, 0, 17, 44)
    m.white(out)
    m = Mark("wiper")
    fan(m, 0, -62, 1.25)
    m.white(out)
    m = Mark("washer")
    fan(m, -46, -104, .82)
    for y, n in ((104, 1), (62, 1), (22, 4)):
        for k in range(n):
            w = 108 / n
            m.line([(-96 + w * k, y), (-96 + w * k + w - (12 if n > 1 else 0), y)], 8)
    m.line([(84, -104), (84, 70)], 9)
    m.poly([(54, 60), (114, 60), (84, 116)])
    m.white(out)
    m = Mark("horn")
    m.line([(-112, 24), (-112, -6)], 8)
    m.line([(-112, 12), (20, 14), (62, 30), (104, 38), (104, -38), (62, -26), (20, -8), (-112, 0)], 8)
    m.line([(-60, -4), (-64, -22), (-50, -36), (-8, -36), (6, -24), (2, -8)], 8)
    m.pressed(out)
    m = Mark("gears")                                          # в игре четыре передачи и задняя
    m.line([(-56, 0), (56, 0)], 5)
    for x, up, low in ((-56, 1, 1), (0, 1, 1), (56, 0, 1)):
        m.line([(x, 32 * up), (x, -32 * low)], 5)
    for s, x, y in (("1", -56, 66), ("3", 0, 66), ("2", -56, -66), ("4", 0, -66), ("R", 58, -66)):
        m.text(s, x, y, 46)
    m.pressed(out, -1)
    save("trim_face.png", out)


def parts():
    n = CELLS * CELL
    col, orm = np.zeros((n, n, 3)), np.zeros((n, n, 3))
    for k, (c, metal, rough) in enumerate(PARTS.values()):
        y, x = k // CELLS * CELL, k % CELLS * CELL
        col[y:y + CELL, x:x + CELL] = srgb(c)
        orm[y:y + CELL, x:x + CELL] = (1, rough, metal)
    save("trim_parts.png", col)
    save("trim_parts_orm.png", orm)


if __name__ == "__main__":
    leather(), cloth(), insert(), rubber(), marks(), parts()
