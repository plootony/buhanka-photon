"""Отделка кабины по фото: руль, колонка с подрулевыми рычагами, сиденья с салазками и ремнями, рычаги, педали,
коврики, козырьки, зеркало, поручень. Вызывает tools/build_cabin.py; значки и рисунки — tools/make_trim_face.py.

Здесь ничего не запекается: у ткани, кожи и резины свои повторяющиеся рисунки с развёрткой в метрах, поэтому вблизи они
чёткие; гладкие детали берут цвет из палитры trim_parts.png; затенение щелей лежит в цвете вершин.
Координаты — оси кабины (как в build_cabin.py): x влево, y вверх, z вперёд. Материалы в игре: TrimLeather, TrimVinyl,
TrimCloth, TrimInsert, TrimRubber, TrimParts, TrimMarks.
"""
import bpy, math, os
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import tessellate_polygon
import uaz452 as U
from make_trim_face import MARKS, SIZE, TILE, PARTS, CELLS

# Материал: рисунок, цвет (линейный), шероховатость, сила нормалей. Тона теплее чёрного: свет неба в кабине синит
LOOK = {"leather": ("leather", (.049, .0445, .040), .48, 1.0), "vinyl": ("leather", (.50, .475, .42), .62, .6),
        "cloth": ("cloth", (.072, .066, .059), .95, 1.0), "insert": ("insert", (.235, .226, .212), .95, 1.0),
        "rubber": ("rubber", (.034, .032, .029), .42, .6)}
FULL, TEX = False, ""
MATS = {}
V, F = [], []                                   # вершины; грани: (номера, материал, развёртка углов)
THIN = set()                                    # грани мелочи (строчка, молния, канты): тени от неё на ткань не падают


def N(full, potato):
    return full if FULL else potato


# ------------------------------------------------------------------ Построение
class At:
    """Построенное внутри with переносится матрицей; развёртка остаётся в своих осях."""
    def __init__(self, m):
        self.m = m
    def __enter__(self):
        self.k = len(V)
    def __exit__(self, *a):
        V[self.k:] = [self.m @ p for p in V[self.k:]]


class Thin:
    """Построенное внутри with — мелочь, она никого не затеняет."""
    def __enter__(self):
        self.k = len(F)
    def __exit__(self, *a):
        THIN.update(range(self.k, len(F)))


def frame(o, x, y, z):
    x, y, z = Vector(x), Vector(y), Vector(z)
    return Matrix(((x[0], y[0], z[0], o[0]), (x[1], y[1], z[1], o[1]), (x[2], y[2], z[2], o[2]), (0, 0, 0, 1)))


def add(mat, faces, uv=None):
    """Грани из точек. Развёртка: своя, клетка палитры для гладких деталей или проекция на ближайшую ось в метрах."""
    if mat in PARTS:
        k = list(PARTS).index(mat)
        spot = ((k % CELLS + .5) / CELLS, 1 - (k // CELLS + .5) / CELLS)
    for idx in faces:
        if mat in PARTS:
            q = [spot] * len(idx)
        elif uv:
            q = [uv[i] for i in idx]
        else:
            p = [V[i] for i in idx]
            n = sum(((p[i] - p[0]).cross(p[i + 1] - p[0]) for i in range(1, len(p) - 1)), Vector())
            a = max(range(3), key=lambda i: abs(n[i]))
            i, j = ((2, 1), (0, 2), (0, 1))[a]
            tu, tv = TILE[LOOK[mat][0]] if mat in LOOK else (1, 1)
            q = [(w[i] / tu, w[j] / tv) for w in p]
        F.append((tuple(idx), mat, q))


def shell(mat, rows, closed=True, caps=(False, False), out=None, uv=None):
    """Оболочка по рядам точек. closed — ряд замкнут; caps — донышки у первого и последнего ряда.
    Сторону выбирает сама: наружу от out (точка внутри) или по знаку объёма. uv — развёртка по рядам."""
    b, n = len(V), len(rows[0])
    pts = [Vector(p) for r in rows for p in r]
    V.extend(pts)
    faces = [(b + i * n + k, b + i * n + (k + 1) % n, b + (i + 1) * n + (k + 1) % n, b + (i + 1) * n + k)
             for i in range(len(rows) - 1) for k in range(n if closed else n - 1)]
    if caps[0]:
        faces.append(tuple(range(b + n - 1, b - 1, -1)))
    if caps[1]:
        faces.append(tuple(range(b + (len(rows) - 1) * n, b + len(rows) * n)))
    c = Vector(out) if out is not None else sum(pts, Vector()) / len(pts)
    vol = 0
    for f in faces:
        p = [V[i] - c for i in f]
        vol += sum(p[0].cross(p[i]).dot(p[i + 1]) for i in range(1, len(p) - 1))
    if vol < 0:
        faces = [f[::-1] for f in faces]
    if uv and mat not in PARTS:                                 # замкнутый ряд: у последней грани развёртка продолжается
        tu, tv = TILE[LOOK[mat][0]]
        for f in faces:
            ks = [(i - b) % n for i in f]
            wrap = closed and 0 in ks and n - 1 in ks and len(f) == 4
            F.append((f, mat, [(uv(((i - b) // n), n if wrap and k == 0 else k)[0] / tu, uv((i - b) // n, n if wrap and k == 0 else k)[1] / tv)
                               for i, k in zip(f, ks)]))
    else:
        add(mat, faces)


def curve(pts, n, closed=False):
    """Плавная кривая через точки (Катмулл — Ром), n отрезков на промежуток."""
    p = [Vector(q) for q in pts]
    m, res = len(p), []
    for i in range(m if closed else m - 1):
        a, b, c, d = (p[(i + k) % m] if closed else p[max(0, min(m - 1, i + k))] for k in (-1, 0, 1, 2))
        for k in range(n):
            t = k / n
            res.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return res if closed else res + [p[-1]]


def tube(mat, path, r, n=12, caps=(True, True), flat=1.0, side=(1, 0, 0)):
    """Труба по точкам; r — число или список; flat — сплющить вдоль side."""
    n = N(n, max(6, round(n * .75)))
    p = [Vector(q) for q in path]
    rs = r if isinstance(r, (list, tuple)) else [r] * len(p)
    rows, run, u = [], [0.0], None
    for i, c in enumerate(p):
        d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
        if u is None:
            u = Vector(side) - d * d.dot(Vector(side))
            if u.length < .05:
                u = d.orthogonal()
        u = (u - d * d.dot(u)).normalized()
        w = d.cross(u)
        rows.append([c + (u * math.cos(t) * flat + w * math.sin(t)) * rs[i] for t in (2 * math.pi * k / n for k in range(n))])
        if i:
            run.append(run[-1] + (c - p[i - 1]).length)
    around = max(1, round(2 * math.pi * max(rs) / .064)) * .064 if max(rs) > .02 else 2 * math.pi * max(rs)
    shell(mat, rows, caps=caps, uv=lambda i, k: (run[i], around * k / n))


def lathe(mat, o, axis, steps, n=20, caps=(True, True), oval=1.0):
    """Тело вращения: steps — (вдоль оси, радиус); oval — вытянуть поперёк."""
    n = N(n, max(6, round(n * .75)))
    a = Vector(axis).normalized()
    u = (Vector((1, 0, 0)) - a * a.x) if abs(a.x) < .9 else Vector((0, 1, 0)) - a * a.y
    u.normalize()
    w = a.cross(u)
    shell(mat, [[Vector(o) + a * d + (u * math.cos(t) * oval + w * math.sin(t)) * r for t in (2 * math.pi * k / n for k in range(n))]
                for d, r in steps], caps=caps)


def rrect(x0, x1, y0, y1, r, n=4):
    """Прямоугольник со скруглёнными углами против часовой."""
    pts = []
    for cx, cy, a0 in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
        pts += [(cx + r * math.cos(math.radians(a0 + 90 * k / n)), cy + r * math.sin(math.radians(a0 + 90 * k / n))) for k in range(n + 1)]
    return pts


def block(mat, lo, hi, r=.003, round_=.002):
    """Брусок: углы скруглены в плоскости xy, кромки сняты."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    c = min(round_, (z1 - z0) / 3)
    k = N(4, 1)
    ring = lambda i, z: [(x, y, z) for x, y in rrect(x0 + i, x1 - i, y0 + i, y1 - i, max(r - i, .0004), k)]
    shell(mat, [ring(c, z0), ring(0, z0 + c), ring(0, z1 - c), ring(c, z1)], caps=(True, True))


def strip(mat, path, width, thick, across):
    """Полоса (лента, рычаг из листа): ширина вдоль across."""
    p = [Vector(q) for q in path]
    rows = []
    for i, c in enumerate(p):
        d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
        w = (Vector(across) - d * d.dot(Vector(across))).normalized()
        n = d.cross(w) * thick / 2
        w = w * width / 2
        rows.append([c - w - n, c + w - n, c + w + n, c - w + n])
    shell(mat, rows, caps=(True, True))


def extrude(mat, poly, z0, z1):
    """Плоская фигура с толщиной (буквы)."""
    n = len(poly)
    shell(mat, [[(x, y, z) for x, y in poly] for z in (z0, z1)])
    b = len(V)
    V.extend(Vector((x, y, z1)) for x, y in poly)
    for t in tessellate_polygon([[Vector((x, y, 0)) for x, y in poly]]):
        p = [poly[i] for i in t]
        up = (p[1][0] - p[0][0]) * (p[2][1] - p[0][1]) - (p[1][1] - p[0][1]) * (p[2][0] - p[0][0])
        add(mat, [tuple(b + i for i in (t if up > 0 else t[::-1]))])


def screw(c, axis, r=.006, mat="steel"):
    """Винт с полукруглой головкой и крестом."""
    a = Vector(axis).normalized()
    lathe(mat, c, a, ((0, r), (r * .30, r * .93), (r * .52, r * .55)), N(14, 8), (False, True))
    if FULL:
        u = a.orthogonal().normalized()
        for w in (u, a.cross(u)):
            strip("dark", [Vector(c) + a * r * .53 - w * r * .42, Vector(c) + a * r * .53 + w * r * .42], r * .18, r * .06, a.cross(w))


def surface(k0):
    """Дерево уже построенных с k0 граней — чтобы положить на них значок."""
    return BVHTree.FromPolygons(V, [f[0] for f in F[k0:]])


def mark(name, tree, o, right, up, view, w, h, lift=.00025, n=4):
    """Значок w × h с серединой o, спроецированный вдоль -view на поверхность tree."""
    right, up, view = Vector(right).normalized(), Vector(up).normalized(), Vector(view).normalized()
    x0, y0, x1, y1 = MARKS[name]
    b, uv = len(V), {}
    for j in range(n + 1):
        for i in range(n + 1):
            p = Vector(o) + right * w * (i / n - .5) + up * h * (j / n - .5)
            hit = tree.ray_cast(p + view * .05, -view, .1)
            uv[len(V)] = ((x0 + (x1 - x0) * i / n) / SIZE[0], 1 - (y1 + (y0 - y1) * j / n) / SIZE[1])
            V.append((hit[0] if hit[0] else p) + view * lift)
    m = n + 1
    faces = [(b + j * m + i, b + j * m + i + 1, b + (j + 1) * m + i + 1, b + (j + 1) * m + i) for j in range(n) for i in range(n)]
    if right.cross(up).dot(view) < 0:
        faces = [f[::-1] for f in faces]
    add("marks", faces, uv)


def outline(half, center, n):
    """Контур, симметричный по x: half — точки правой половины снизу вверх по кругу. Ответ — функция угла: точка на луче из center."""
    pts = [Vector((x, y, 0)) for x, y in half]
    pts += [Vector((-p.x, p.y, 0)) for p in pts[-2:0:-1]]
    ring = [Vector((q.x - center[0], q.y - center[1], 0)) for q in curve(pts, 8, True)]
    def at(t):
        d = Vector((math.cos(t), math.sin(t), 0))
        best = 0
        for a, b in zip(ring, ring[1:] + ring[:1]):
            e = b - a
            k = d.x * e.y - d.y * e.x
            if abs(k) < 1e-12:
                continue
            s, q = (a.x * e.y - a.y * e.x) / k, (a.x * d.y - a.y * d.x) / k
            if -1e-6 <= q <= 1 + 1e-6 and s > best:
                best = s
        return Vector((center[0] + d.x * best, center[1] + d.y * best))
    return [at(2 * math.pi * k / n) for k in range(n)]


def ramp(x, a, b):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def stitches(line, up, pitch=.0046, mat="thread"):
    """Строчка по точкам line; up — нормаль в той же точке. Стежок — выпуклая нитка."""
    if not FULL:
        pitch *= 1.25
    run = [0.0]
    for a, b in zip(line, line[1:]):
        run.append(run[-1] + (b - a).length)
    def at(s):
        i = 1
        while i < len(run) - 1 and run[i] < s:
            i += 1
        t = (s - run[i - 1]) / max(1e-9, run[i] - run[i - 1])
        return line[i - 1].lerp(line[i], t), up[i - 1].lerp(up[i], t).normalized()
    r = .0007
    for k in range(int(run[-1] / pitch)):
        (a, na), (b, nb) = at(k * pitch), at(k * pitch + pitch * .80)
        w = (b - a).cross(na).normalized() * r
        i = len(V)
        if FULL:
            m = (a + b) / 2
            V.extend((a + w, a - w, b - w, b + w, a.lerp(m, .35) + na * .0007, b.lerp(m, .35) + nb * .0007))
            faces = [(i, i + 3, i + 5, i + 4), (i + 2, i + 1, i + 4, i + 5)]
        else:
            V.extend((a + w * 1.2 + na * .0006, a - w * 1.2 + na * .0006, b - w * 1.2 + nb * .0006, b + w * 1.2 + nb * .0006))
            faces = [(i, i + 3, i + 2, i + 1)]
        p = [V[q] for q in faces[0]]
        if (p[1] - p[0]).cross(p[2] - p[0]).dot(na) < 0:
            faces = [f[::-1] for f in faces]
        with Thin():
            add(mat, faces)


# ------------------------------------------------------------------ Руль. Оси: a — вправо от водителя, b — вверх, c — к водителю
RIM_R, RIM_A, RIM_C = .2008, .0157, .0168                       # снаружи ⌀ 433 мм, как у прежнего
HUB = [(0, -.0815), (.030, -.0810), (.055, -.0775), (.080, -.0695), (.1045, -.0575), (.1115, -.0490), (.1120, -.0380), (.1075, -.0060),
       (.1020, .0140), (.0925, .0245), (.0790, .0430), (.0660, .0635), (.0590, .0705), (.0480, .0730), (.0250, .0738), (0, .0740)]
BADGE = (0, .036, .0325, .0178)                                 # овал: середина и полуоси


def wheel(col):
    n = N(120, 48)
    with At(col):
        start = len(F)
        m, k = N(120, 48), N(18, 10)
        rows = [[(math.cos(t) * (RIM_R + RIM_A * math.cos(q)), math.sin(t) * (RIM_R + RIM_A * math.cos(q)), RIM_C * math.sin(q))
                 for q in (2 * math.pi * j / k for j in range(k))] for t in (2 * math.pi * i / m for i in range(m))]
        shell("leather", rows + [rows[0]], uv=lambda i, j: (.064 * 20 * i / m, .096 / 1.5 * 2 * j / k), out=None)
        # сторона обода: снаружи от его средней линии
        f = F[start][0]
        nrm = (V[f[1]] - V[f[0]]).cross(V[f[2]] - V[f[0]])
        if nrm.dot(sum((V[i] for i in f), Vector()) / 4 - Vector((RIM_R, 0, 0))) < 0:
            F[start:] = [(q[::-1], a, uv[::-1]) for q, a, uv in F[start:]]
        # спицы: у обода расширяются и входят в него, у ступицы — стык
        sect = [(math.cos(t), math.sin(t)) for t in (2 * math.pi * j / N(28, 16) for j in range(N(28, 16)))]
        edge = curve([(x, y, 0) for x, y in HUB], 6)
        def side_at(b):
            return max((p.x + (q.x - p.x) * (b - p.y) / (q.y - p.y) for p, q in zip(edge, edge[1:]) if min(p.y, q.y) <= b <= max(p.y, q.y) and p.y != q.y), default=.05)
        plan = [(.0, .0130, -.0540, -.0065, .0105), (.004, .0136, -.0548, -.0060, .0128), (.35, .0130, -.0545, -.0050, .0128), (.60, .0135, -.0555, -.0035, .0130),
                (.74, .0155, -.0590, -.0022, .0134), (.84, .0200, -.0660, -.0012, .0138), (.92, .0275, -.0765, -.0005, .0142), (1.0, .0400, -.0920, .0, .0145)]
        for s in (1, -1):
            rows = []
            for t, hi, lo, cc, th in plan:
                row = []
                for x, y in sect:
                    b = (hi + lo) / 2 + (hi - lo) / 2 * math.copysign(abs(x) ** .62, x)
                    c = cc + th * math.copysign(abs(y) ** .80, y)
                    a0 = side_at(max(-.0565, b)) + .0014
                    a1 = math.sqrt(RIM_R ** 2 - b * b) - .004
                    row.append((s * (a0 + (a1 - a0) * t), b, c))
                rows.append(row)
            shell("leather", rows, caps=(True, False))
        # ступица: от овала к краю, выпуклая, низ загнут от водителя
        x0, y0, ra, rb = BADGE
        ring = curve([(x, y, 0) for x, y in HUB] + [(-x, y, 0) for x, y in HUB[-2:0:-1]], 12, True)
        run = [0.0]
        for p, q in zip(ring, ring[1:] + ring[:1]):
            run.append(run[-1] + (q - p).length)
        rim = []
        for k in range(n):                                       # поровну по длине
            s = run[-1] * k / n
            i = next(j for j in range(1, len(run)) if run[j] >= s)
            rim.append(ring[i - 1].lerp(ring[i % len(ring)], (s - run[i - 1]) / (run[i] - run[i - 1])))
        def oval(k, d=0.0):
            t = 2 * math.pi * k / n - math.pi / 2
            return Vector((x0 + (ra + d) * math.cos(t), y0 + (rb + d) * math.sin(t), 0))
        def inset(k, d):
            t = rim[(k + 1) % n] - rim[k - 1]
            return rim[k] + Vector((-t.y, t.x, 0)).normalized() * d
        def height(p, s):
            c = .0215 - .0075 * s ** 2.6
            c -= .013 * (max(0, -p.y - .030) / .05) ** 2 + .004 * (max(0, p.y - .050) / .024) ** 2
            return c - .0035 * (p.x / .11) ** 2
        g = .0014                                                # ширина канавки
        rows = []
        for s in ([0, .04, .12, .25, .40, .55, .70, .82, .92, 1] if FULL else [0, .15, .4, .7, .9, 1]):
            rows.append([(lambda p: (p.x, p.y, height(p, s)))(oval(k, g).lerp(inset(k, .0065), s)) for k in range(n)])
        for d, drop in ((.0038, .0010), (.0016, .0030), (.0004, .0058), (0, .0090)):
            rows.append([(lambda p, q: (p.x, p.y, height(q, 1) - drop))(inset(k, d), inset(k, .0065)) for k in range(n)])
        rows.append([(p.x, p.y, -.022) for p in (inset(k, .0005) for k in range(n))])
        rows.append([(p.x, p.y, -.036) for p in (inset(k, .012) for k in range(n))])
        rows.append([(p.x * .55, p.y * .60, -.040) for p in rim])
        lip = [[(p.x, p.y, height(p, 0) + dz) for p in (oval(k, d) for k in range(n))] for d, dz in ((g * .8, -.0012), (g * .7, -.004))]
        shell("leather", lip[::-1] + rows, caps=(False, True), out=(0, 0, -.01))
        shell("dark", [[(p.x, p.y, height(p, 0) - .0036) for p in (oval(k, d) for k in range(n))] for d in (g, -.002)], out=(0, 0, -.05))
        top = lambda p, d=0.0: height(Vector((p.x, p.y)), 0) - .0004 + d
        shell("satin", [[(p.x, p.y, top(p, dz)) for p in (oval(k, d) for k in range(n))] for d, dz in ((0, -.004), (0, -.0008), (-.0008, 0))]
              + [[(p.x, p.y, top(p)) for p in (Vector((x0, y0, 0)).lerp(oval(k, -.0008), q) for k in range(n))] for q in (.7, .4, .1)], caps=(False, True), out=(0, .036, -.05))
        # «uaz»: буквы как на фото, 51 × 7,4 мм
        px, z0 = .0512 / 516, height(Vector((0, .036)), 0) - .0010
        for poly in ([(6, 75), (80, 75), (80, 16), (94, 16), (94, 75), (160, 75), (160, 10), (150, 0), (18, 0), (10, 8)],
                     [(180, 75), (322, 75), (340, 60), (340, 0), (180, 0), (176, 8), (176, 40), (252, 40), (252, 54), (176, 58)],
                     [(355, 75), (516, 75), (516, 68), (424, 17), (516, 17), (508, 0), (355, 0), (355, 8), (452, 58), (355, 58)]):
            extrude("letter", [((x - 258) * px, .0360 + (y - 37) * px) for x, y in poly], z0, z0 + .0021)
        extrude("dark", [((x - 258) * px, .0360 + (y - 37) * px) for x, y in ((252, 12), (266, 12), (266, 26), (252, 26))], z0, z0 + .00215)
        block("dark", (-.005, .0180, height(Vector((0, .018)), 0) - .002), (.005, .0194, height(Vector((0, .018)), 0) - .0002), .0002, .0002)
        tree = surface(start)
        for s in (-1, 1):                                        # значки сигнала
            mark("horn", tree, (s * .0475, .0590, .02), (1, 0, 0), (0, 1, 0), (0, 0, 1), .0175, .00875)


# ------------------------------------------------------------------ Колонка
def stalk(s):
    """Подрулевой рычаг: плоский, с изломом и ребром по низу. s — в какую сторону."""
    path = [(.046, -.004, -.078, .011), (.092, .0190, -.066, .0125), (.134, .0425, -.056, .0175), (.143, .0455, -.0545, .0185), (.184, .0460, -.050, .0190), (.1862, .0460, -.050, .0165)]
    rows = []
    for a, b, c, h in path:
        h /= 2
        e = .0012 if a > .185 else 0
        rows.append([(s * a, b + y, c + z) for y, z in ((h, -.0045 + e), (h, .0025 - e), (h - .0012, .0050 - e), (-h * .30, .0050 - e), (-h * .52, .0032 - e), (-h + .001, .0022 - e), (-h, .0005), (-h, -.0045 + e))])
    k = len(F)
    shell("satin", rows, caps=(True, True))
    tree = surface(k)
    for name, a, w, h in ((("updown", .1735, .0046, .0092), ("turn", .1555, .0130, .0065)) if s < 0 else
                          (("wiper", .1555, .0112, .0098), ("washer", .1730, .0098, .0098))):
        mark(name, tree, (s * a, .0490, -.045), (1, 0, 0), (0, 1, 0), (0, 0, 1), w, h, .0004, 1)


def column(col):
    n = N(40, 24)
    with At(col):
        rows = []
        for c, w, up, low in ((-.034, .046, .040, .050), (-.040, .058, .049, .064), (-.055, .0650, .054, .072), (-.12, .0645, .052, .076), (-.20, .0570, .045, .069),
                              (-.262, .0500, .038, .060), (-.272, .0480, .036, .058), (-.275, .0440, .032, .053)):
            rows.append([(w * math.copysign(abs(math.cos(t)) ** .72, math.cos(t)), (up if math.sin(t) > 0 else low) * math.copysign(abs(math.sin(t)) ** .72, math.sin(t)), c)
                         for t in (2 * math.pi * k / n for k in range(n))])
        shell("leather", rows, caps=(True, True))
        for s in (-1, 1):                                        # стык половин и винты снизу
            strip("dark", [(s * (r[0][0] + .0002), .0, r[0][2]) for r in rows[2:7]], .0016, .0010, (0, 1, 0))
            stalk(s)
            lathe("dark", (s * .032, -.0735, -.10), (0, -1, 0), ((-.006, .0075), (.0012, .0075)), 12, (False, True))
        lathe("satin", (.054, -.022, -.165), (1, .0, .12), ((0, .0185), (.012, .0180), (.016, .0150)), N(24, 14))      # замок зажигания
        lathe("steel", (.068, -.022, -.163), (1, .0, .12), ((0, .0120), (.004, .0115), (.005, .0095)), N(20, 12), (False, True))
        block("steel", (.070, -.0260, -.1640), (.080, -.0180, -.1620), .0008, .0004)
        with At(Matrix.Translation((.0895, -.022, -.163)) @ Matrix.Rotation(math.radians(90), 4, "X")):
            block("satin", (-.0110, -.0025, -.0125), (.0110, .0025, .0125), .0020, .0020)
    # труба к полу: по фото круче оси руля; излом спрятан в кожухе
    a, b = col @ Vector((0, -.006, -.235)), Vector((.609, .800, 1.715))
    d = (b - a).normalized()
    L = (b - a).length
    lathe("gloss", a, d, ((0, .0310), (L * .52, .0310)), N(28, 16), (False, False))
    lathe("gloss", a, d, ((L * .50, .0315), (L * .50 + .002, .0375), (L * .515, .0385), (L * .53, .0370), (L * .90, .0400), (L * .97, .0520)), N(28, 16), (False, False))
    up = (0, 1, -.03)
    lathe("rubber", (b.x - .012, .806, b.z - .004), up, ((-.012, .112), (.004, .108), (.007, .103), (.006, .088)), N(40, 24), (False, False), 1.12)
    lathe("gloss", (b.x - .012, .806, b.z - .004), up, ((.000, .094), (.006, .093), (.009, .087), (.011, .076), (.020, .066), (.040, .052), (.060, .043), (.075, .040)), N(40, 24), (False, True), 1.12)
    for x, z in ((-.092, -.034), (.068, -.040), (.070, .036), (-.090, .036), (-.012, -.081)):
        screw((b.x + x, .8150, b.z + z), up, .0065)


# ------------------------------------------------------------------ Сиденья
CUSHION = [(0, .800), (.12, .800), (.205, .803), (.241, .822), (.252, .870), (.256, 1.00), (.254, 1.13), (.243, 1.215), (.212, 1.272), (.155, 1.301), (.080, 1.310), (0, 1.312)]
CUSH_IN = [(0, .806), (.080, .806), (.156, .810), (.166, .860), (.163, .95), (.155, 1.03), (.142, 1.078), (.114, 1.106), (.062, 1.120), (0, 1.124)]
BACK = [(0, -.004), (.12, -.004), (.205, .0), (.240, .022), (.252, .080), (.256, .19), (.252, .28), (.238, .36), (.210, .435), (.181, .50),
        (.163, .56), (.155, .62), (.151, .68), (.142, .714), (.112, .733), (.050, .739), (0, .740)]
BACK_IN = [(0, .006), (.080, .006), (.156, .010), (.168, .060), (.170, .17), (.167, .28), (.152, .365), (.119, .415), (.065, .434), (0, .438)]
TILT = math.radians(11)


def pad(shape, core, center, top, edge, wall, bands, outer, corner=None):
    """Мягкая подушка: вставка core внутри контура shape. top(x, y) — высота лица, edge(x, y) — высота шва по краю,
    wall — боковина: (масштаб, высота от шва); bands — ряды от вставки (0) до шва (1); outer — где шить строчку вдоль края;
    corner — угол вставки, от которого к боку идёт шов (второй — зеркально), или None. Высота — третья координата."""
    n = N(96, 40)
    out_, in_ = outline(shape, center, n), outline(core, center, n)
    c0 = Vector(center)
    def height(k, p):                                            # общая для вставки и ткани, поэтому они сходятся без щели
        gap = (p - in_[k]).length
        h = top(p.x, p.y) - .006 * math.exp(-(gap / .010) ** 2)  # вставка притянута швом
        r = max(0, 1 - (out_[k] - p).length / .055)              # край плавно заваливается к шву
        return h + (edge(p.x, p.y) - h) * r ** 2.4
    def face(k, s):                                              # s: 0 — шов вставки, 1 — шов по краю
        p = in_[k].lerp(out_[k], s)
        return Vector((p.x, p.y, height(k, p)))
    rows = [[face(k, s) for k in range(n)] for s in bands]
    low = [[(lambda q: Vector((q.x, q.y, edge(out_[k].x, out_[k].y) + dh)))(c0.lerp(out_[k], m)) for k in range(n)] for m, dh in wall]
    inside = (center[0], center[1], top(*center) - .06)
    shell("cloth", rows + low, caps=(False, True), out=inside)
    core_rows = []
    for q in ((1, .97, .9, .75, .5, .25, .04) if FULL else (1, .92, .6, .1)):
        row = []
        for k in range(n):
            p = c0.lerp(in_[k], q)
            row.append(Vector((p.x, p.y, height(k, p))))
        core_rows.append(row)
    b = len(F)
    shell("insert", core_rows, caps=(False, True), out=inside)
    tu, tv = TILE["insert"]
    F[b:] = [(f, m, [(V[i].x / tu, V[i].y / tv) for i in f]) for f, m, _ in F[b:]]
    def sew(d, keep):
        """Строчка на расстоянии d от шва по краю."""
        line, up = [], []
        for k in list(range(n)) + [0]:
            s = 1 - d / (out_[k] - in_[k]).length
            p, q, r = face(k, s), face(k, s - .02), face((k + 1) % n, s)
            nn = (q - p).cross(r - p).normalized()
            if nn.z < 0:
                nn = -nn
            if keep(p):
                line.append(p + nn * .0002)
                up.append(nn)
            elif line:
                stitches(line, up)
                line, up = [], []
        if len(line) > 1:
            stitches(line, up)
    for d in (.0045, .0115):
        sew(d, outer)
    if corner:
        for x in (corner[0], -corner[0]):
            k = min(range(n), key=lambda i: (in_[i] - Vector((x, corner[1]))).length)
            with Thin():
                tube("cloth", [face(k, s) + Vector((0, 0, .0006)) for s in bands], .0011, 5)


def seat(xc, side):
    """Сиденье с серединой xc; side — +1 у водителя, −1 у пассажира (наружу, к двери)."""
    bands = [0, .03, .07, .13, .20, .28, .37, .46, .55, .64, .73, .82, .90, .95, 1] if FULL else [0, .08, .3, .6, .85, 1]
    # подушка лежит: x, z → плоскость, высота → y
    lay = Matrix(((1, 0, 0, xc), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    def top(x, z):
        return 1.181 + .028 * ramp(abs(x), .150, .235) * (1 - .55 * ramp(z, 1.10, 1.28)) + .012 * ramp(z, 1.05, 1.18) - .012 * ramp(z, .90, .80)
    k0 = len(F)
    with At(lay):
        pad(CUSHION, CUSH_IN, (0, 1.0), top, lambda x, z: 1.174 - .010 * ramp(z, 1.18, 1.31),
            ((1.006, -.004), (1.018, -.022), (1.016, -.046), (.985, -.074), (.93, -.090), (.80, -.098)), bands,
            lambda p: p.y > .86, (.128, 1.092))
        flip(k0)
    # спинка: строится стоя, потом наклоняется назад
    back = frame((xc, 1.180, .758), (1, 0, 0), (0, math.cos(TILT), -math.sin(TILT)), (0, math.sin(TILT), math.cos(TILT)))
    with At(back):
        def front(x, y):
            return .104 + .010 * math.exp(-((y - .17) / .12) ** 2) + .030 * ramp(abs(x), .160, .240) * (1 - ramp(y, .34, .52)) - .030 * ramp(y, .36, .62)          # подголовник отступает назад, иначе в нём тонет затылок
        rear = lambda y: .004 + .010 * ramp(y, .1, -.0)
        n = N(96, 40)
        pad(BACK, BACK_IN, (0, .26), front, lambda x, y: .082 - .016 * ramp(y, .3, .6), (), bands,
            lambda p: p.y > .035)
        F.pop(next(i for i in range(len(F) - 1, -1, -1) if len(F[i][0]) == n and F[i][1] == "cloth"))    # дно закрывает своя спина
        o = outline(BACK, (0, .26), n)
        c = Vector((0, .26))
        zf = lambda p: .082 - .016 * ramp(p.y, .3, .6)
        rows = [[(p.x, p.y, zf(p)) for p in o]]
        for m, t in ((1.006, .06), (1.012, .30), (1.010, .62), (1.000, .84), (.985, .95), (.955, 1.0)):
            rows.append([(lambda q: (q.x, q.y, zf(p) + (rear(p.y) - zf(p)) * t))(c.lerp(p, m)) for p in o])
        behind = lambda q: rear(q.y) - .010 * (1 - (q.x / .26) ** 2)
        for m in ((.9, .75, .5, .25, .03) if FULL else (.8, .4, .05)):
            rows.append([(lambda q: (q.x, q.y, behind(q)))(c.lerp(p, m)) for p in o])
        k1 = len(F)
        shell("cloth", rows, caps=(False, True), out=(0, .26, .05))
        tree = surface(k1)
        def on(x, y, lift):
            h = tree.ray_cast(Vector((x, y, -.2)), Vector((0, 0, 1)), 1)
            return Vector((x, y, (h[0].z if h[0] else 0) - lift))
        for s in (1, -1):                                        # швы сзади; с внутренней стороны в шве молния
            ys = [.03 + (.69 - .03) * k / N(40, 16) for k in range(N(40, 16) + 1)]
            xs = [s * .80 * max(p.x for p in o if abs(p.y - y) < N(.05, .08)) for y in ys]
            xs = [sum(xs[max(0, i - 2):i + 3]) / len(xs[max(0, i - 2):i + 3]) for i in range(len(xs))]
            line = [on(x, y, .0002) for x, y in zip(xs, ys)]
            with Thin():
                if s == -side:
                    z = [p for p in line if p.y < .52]
                    for d in (-.0065, .0065):
                        tube("cloth", [p + Vector((d, 0, 0)) for p in z], .0034, 6)
                    strip("dark", z, .010, .0016, (1, 0, 0))
                    for a, b in zip(z, z[1:]):                       # зубья
                        for k in range(N(5, 2)):
                            p = a.lerp(b, (k + .5) / N(5, 2))
                            strip("iron", [p + Vector((-.0025, 0, -.0014)), p + Vector((.0025, 0, -.0014))], .0018, .0012, (0, 1, 0))
                    tube("cloth", [p for p in line if p.y >= .50], .0016, 6)
                else:
                    tube("cloth", line, .0016, 6)
        for s in (1, -1):                                        # шарнир спинки: круглая крышка
            lathe("satin", (s * .246, .012, .058), (s, 0, 0), ((0, .058), (.012, .058), (.017, .054), (.019, .046), (.0175, .040), (.0175, .012), (.021, .010)), N(36, 20), (False, True))
        lathe("satin", (side * .262, .012, .058), (side, 0, 0), ((0, .030), (.018, .032), (.026, .030), (.029, .024)), N(24, 14), (False, True))   # ручка наклона
        for k in range(N(12, 0)):
            t = 2 * math.pi * k / 12
            lathe("satin", (side * .264, .012 + .0315 * math.cos(t), .058 + .0315 * math.sin(t)), (side, 0, 0), ((0, .0032), (.019, .0032), (.021, .002)), 6, (False, True))
    # салазки: полозья, поперечина, рычажки с наконечниками, барашек (8.jpg)
    inn = -side
    for s in (-1, 1):
        x = xc + s * .165
        block("iron", (x - .021, 1.0, .850), (x + .021, 1.010, 1.352), .001, .001)
        block("satin", (x - .015, 1.010, .840), (x + .015, 1.030, 1.330), .001, .001)
        block("iron", (x - .012, 1.030, .870), (x + .012, 1.078, 1.270), .001, .001)
        screw((x, 1.010, 1.342), (0, 1, 0), .006, "iron")
    block("satin", (xc - .215, 1.030, 1.296), (xc + .215, 1.036, 1.342), .001, .001)
    block("satin", (xc - .215, 1.018, 1.339), (xc + .215, 1.036, 1.343), .001, .001)
    for q in (-.105, .115):
        x = xc + inn * q * -1
        strip("satin", [(x, 1.039, 1.290), (x, 1.039, 1.345), (x, 1.034, 1.385)], .030, .004, (1, 0, 0))
        strip("satin", [(x + .015, 1.044, 1.290), (x + .015, 1.044, 1.330), (x + .015, 1.040, 1.345)], .012, .003, (0, 1, 0))
        for z, y in ((1.308, 1.0412), (1.362, 1.0392)):
            lathe("dark", (x, y, z), (0, 1, -.08), ((-.002, .0055), (.0006, .0055)), 12, (False, True))
        tube("satin", [(x - inn * .017, 1.033, 1.388), (x + inn * .022, 1.033, 1.388)], .0075, 12)
        tube("iron", [(x - inn * .023, 1.033, 1.388), (x + inn * .030, 1.033, 1.388)], .0045, 10)
        tube("grey", [(x + inn * .024, 1.033, 1.388), (x + inn * .025, 1.033, 1.388), (x + inn * .060, 1.033, 1.388), (x + inn * .061, 1.033, 1.388)], [.0085, .0098, .0098, .0085], N(18, 10))
    x = xc + inn * .200
    tube("satin", [(x - inn * .01, 1.052, 1.20), (x, 1.046, 1.372)], .0055, 8)
    m = N(48, 24)
    star = [(.0150 + .0022 * math.cos(8 * t)) for t in (2 * math.pi * k / m for k in range(m))]
    ax = Vector((0, -.05, 1)).normalized()
    e = Vector((1, 0, 0)); w = ax.cross(e)
    shell("satin", [[Vector((x, 1.046, 1.370)) + ax * d + (e * math.cos(2 * math.pi * k / m) + w * math.sin(2 * math.pi * k / m)) * star[k] * q for k in range(m)]
                    for d, q in ((0, .8), (.002, 1), (.011, 1), (.013, .85), (.011, .6), (.011, .3))], caps=(True, True))
    belt(side)


def flip(k0):
    """Перевернуть грани с k0: матрица укладки подушки — зеркальная."""
    F[k0:] = [(f[::-1], m, uv[::-1]) for f, m, uv in F[k0:]]


def belt(side):
    """Ремень: петля на глухой панели за дверью, замок у кожуха мотора (13.jpg). Катушка водителя стоит на обивке борта —
    её строит build_body.py (X 1540, H 1262), у пассажира своя. Борт завален внутрь, поэтому всё отсчитывается от обивки."""
    s = side
    zc = .615 if s > 0 else .655                                 # у водителя ближе к катушке: лента идёт прямо и не задевает спинку
    def wall(y):                                                 # обивка борта на высоте y: стенка 61 мм с наклоном и лист 9 мм
        return (U.half_outer(U.XF - (zc - U.ZF) * 1000, (y + U.CAB_DY - U.YG) * 1000) - 66 - 9) / 1000
    at = lambda y, d, z: Vector((s * (wall(y) - d), y, z))       # точка перед обивкой на d
    low = .105 if s > 0 else -.095                               # нижний конец ленты в стороне от катушки
    reel = at(1.335, .042, .620) if s > 0 else at(1.205, .041, zc)
    if s < 0:
        x0, x1 = sorted((s * (wall(1.290) - .004), s * (wall(1.150) + .002)))
        block("gloss", (x0, 1.150, zc - .040), (x1, 1.290, zc + .040), .002, .001)
        lathe("satin", reel - Vector((0, 0, .034)), (0, 0, 1), ((0, .028), (.003, .031), (.065, .031), (.068, .028)), N(28, 14))
        lathe("iron", reel + Vector((0, 0, .034)), (0, 0, 1), ((0, .020), (.004, .018), (.005, .008)), N(20, 12), (False, True))
        for y in (1.165, 1.275):
            screw((s * (wall(1.290) - .004), y, zc - .028), (-s, 0, 0), .007)
    ring = at(1.800, .010, zc)
    edge = 1.500                                                 # чуть выше низа глухой панели: до него лента идёт вдоль неё
    way = [ring + Vector((-s * .004, .002, -.004)), at(1.65, .014, zc + low * .2), at(edge, .014, zc + low * .5), at(1.35, .022, zc + low * .72), at(1.045, .014, zc + low)]
    strip("web", [reel, at(edge, .009, zc + (reel.z - zc) * .6), at(1.65, .009, zc), ring + Vector((0, .002, 0))], .046, .0014, (0, 0, 1))
    strip("web", way, .046, .0014, (0, 0, 1))
    tube("satin", curve([ring + Vector(q) for q in ((-s * .004, .004, -.032), (-s * .004, -.004, 0), (-s * .004, .004, .032), (0, .030, .018), (0, .036, 0), (0, .030, -.018))], N(5, 3), True), .0045, 8)
    lathe("satin", at(1.834, -.002, zc), (-s, 0, 0), ((0, .023), (.005, .023), (.006, .016), (.020, .016), (.026, .010)), N(20, 12), (False, True))      # винт с накладкой на панели
    x0, x1 = sorted((s * (wall(1.050) - .010), s * (wall(1.003) + .002)))
    block("iron", (x0, 1.003, zc + low - .022), (x1, 1.050, zc + low + .022), .002, .001)
    tongue = way[3].lerp(way[2], .7)
    tongue.x -= s * .002
    # замок на стебле: чёрный корпус, сверху красная кнопка
    lean = Matrix.Translation((s * .334, 1.120, .885)) @ Matrix.Rotation(math.radians(14), 4, "X")
    with At(lean):
        strip("satin", [(0, -.115, 0), (0, .012, 0)], .020, .008, (0, 0, 1))
        with At(Matrix.Rotation(math.radians(90), 4, "Y")):      # ширина замка вдоль машины
            rows = []
            for y, w, t in ((.0, .017, .008), (.004, .021, .0105), (.050, .024, .0120), (.095, .0255, .0125), (.100, .0245, .0115)):
                rows.append([(x, y, z) for x, z in rrect(-w, w, -t, t, .005, N(4, 2))])
            shell("satin", rows, caps=(True, True))
            rows = [[(x, y, z) for x, z in rrect(-w + .0055, w + .0055, -t, t, .004, N(4, 2))] for y, w, t in ((.092, .0145, .0100), (.1025, .0145, .0100), (.1045, .0125, .0080))]
            shell("red", rows, caps=(False, True))


# ------------------------------------------------------------------ Рычаги
def ball(c, axis, r):
    lathe("gloss", c, axis, [(-r * .98, r * .36)] + [(-r * math.cos(t), r * math.sin(t)) for t in (math.pi * k / N(12, 7) for k in range(2, N(12, 7)))] + [(r * .985, r * .12)], N(24, 14))


def levers():
    cover = lambda z: U.lerp_table(U.COVER_FRONT, z) - U.CAB_DY   # верх кожуха (оси кабины)
    # КПП: прорезь в войлоке, тонкий изогнутый рычаг, груша со схемой
    nrm = Vector((0, .16, -(cover(1.56) - cover(1.40)))).normalized()
    along = Vector((0, cover(1.56) - cover(1.40), .16)).normalized()
    slot = frame((.193, cover(1.525) + .0030, 1.525), (-1, 0, 0), along, Vector((-1, 0, 0)).cross(along))
    with At(slot):
        shell("iron", [[(x, y, z) for x, y in rrect(-w, w, -h, h, .006, 3)] for w, h, z in ((.032, .034, -.012), (.032, .034, .0), (.030, .032, .0015), (.025, .027, .0015), (.024, .026, -.006))], out=(0, 0, -.05))
        shell("dark", [[(x, y, -.004) for x, y in rrect(-w, w, -w, w, w * .3, 3)] for w in (.0262, .001)], caps=(False, True), out=(0, 0, -.05))
        lathe("zinc", (0, 0, -.004), (0, 0, 1), ((0, .0165), (.008, .0160), (.010, .0125), (.020, .0115), (.021, .0080)), N(20, 12), (False, False))
    path = curve([(.190, 1.030, 1.530), (.191, 1.100, 1.521), (.198, 1.165, 1.507), (.218, 1.245, 1.482), (.243, 1.325, 1.456)], N(6, 3))
    tube("zinc", path, .0068, N(14, 8))
    a = (path[-1] - path[-3]).normalized()
    knob = path[-1] - a * .020
    k = len(F)
    prof = [(0, .0105), (.002, .0118), (.018, .0125), (.028, .0150), (.038, .0205), (.048, .0252), (.058, .0272), (.066, .0265), (.0725, .0238), (.0762, .0205), (.0768, .0190), (.0755, .0182), (.0755, .0040)]
    lathe("satin", knob, a, prof, N(36, 18))
    tree = surface(k)
    right = (Vector((-1, 0, 0)) + a * a.x).normalized()
    mark("gears", tree, knob + a * .0755, right, a.cross(right), a, .0250, .0250, .0003, 1)
    # раздатка: рычаг с изгибом (он выше) и прямой
    for x, pts, r in ((-.165, [(-.165, 1.020, 1.552), (-.132, 1.090, 1.525), (-.088, 1.175, 1.492), (-.068, 1.220, 1.473), (-.056, 1.290, 1.446)], .0172),
                      (-.200, [(-.200, 1.020, 1.556), (-.100, 1.218, 1.478)], .0172)):
        path = curve(pts, N(6, 3))
        tube("zinc", path, .0062, N(12, 8))
        a = (path[-1] - path[-2]).normalized()
        lathe("gloss", path[-1] - a * .010, a, ((0, .0078), (.008, .0085)), 12, (True, False))
        ball(path[-1] + a * r * .7, a, r)
        lathe("dark", (x, cover(1.552) - .001, 1.550), nrm, ((-.006, .0180), (.0025, .0175), (.0030, .0120)), N(18, 10), (False, True))
    # ручник: чёрный лаковый рычаг с кнопкой почти стоймя, за ним оцинкованная скоба
    lo, hi = Vector((.374, .820, 1.478)), Vector((.371, 1.075, 1.449))
    d = (hi - lo).normalized()
    with At(frame(lo, Vector((1, 0, 0)), d, Vector((1, 0, 0)).cross(d))):
        L = (hi - lo).length
        rows = [[(x, y, z) for x, z in rrect(-w, w, -t, t, .004, 3)] for y, w, t in ((-.03, .013, .013), (.10, .0125, .012), (L * .60, .0110, .0105), (L * .62, .0128, .0125), (L * .985, .0132, .0128), (L, .0120, .0116))]
        shell("gloss", rows, caps=(True, True))
        lathe("iron", (0, L, 0), (0, 1, 0), ((0, .0100), (.003, .0100)), N(16, 10), (False, True))
        lathe("gloss", (0, L, 0), (0, 1, 0), ((.003, .0058), (.014, .0058), (.016, .0110), (.020, .0118), (.0235, .0095)), N(18, 10), (False, True))
        lathe("iron", (0, L * .52, -.0120), (0, 0, -1), ((0, .0055), (.002, .0050)), 12, (False, True))
        block("gloss", (-.019, -.035, -.016), (.019, -.010, .020), .003, .002)
    with At(frame((.341, .800, 1.548), (-1, 0, 0), (0, .997, -.07), (0, -.07, -.997))):
        ring = lambda i, z: [(x, y, z) for x, y in rrect(-.0235 + i, .0235 - i, -.01 + i, .220 - i, .0232 - i, N(8, 4))]
        shell("zinc", [ring(0, -.010), ring(0, .004), ring(.002, .006), ring(.0065, .006), ring(.0085, .003), ring(.0125, .003), ring(.0145, -.002), ring(.0165, -.002)], caps=(True, True), out=(0, .1, -.02))
        lathe("iron", (0, .175, -.002), (0, 0, 1), ((0, .0048), (.003, .0045)), 10, (False, True))


# ------------------------------------------------------------------ Педали и коврики
def pedal(x, y, z, w, h, arm, ribs):
    """Площадка с рамкой и вертикальными рёбрами; arm — точки штанги."""
    up = Vector((0, .80, .60))
    with At(frame((x, y, z), (-1, 0, 0), up, Vector((-1, 0, 0)).cross(up))):
        bow = lambda yy: -.10 * yy * yy / h                      # чуть выгнута
        k = len(V)
        block("rubber", (-w / 2, -h / 2, -.008), (w / 2, h / 2, .006), .007, .004)
        shell("rubber", [[(a, b, c) for a, b in rrect(-w / 2 + i, w / 2 - i, -h / 2 + i, h / 2 - i, .004, 3)] for i, c in ((.0065, .0055), (.0070, .0078), (.0090, .0078), (.0095, .0062))], out=(0, 0, -.05))
        in_w = w - .023
        for q in range(ribs):
            c = -in_w / 2 + in_w * (q + .5) / ribs
            t = in_w / ribs * .30
            shell("rubber", [[(a, b, e) for a, b in rrect(c - t + i, c + t - i, -h / 2 + .0125 + i, h / 2 - .0125 - i, max(t - i, .0005), N(3, 1))] for i, e in ((0, .0055), (.0002, .0090), (.0012, .0100))], caps=(False, True))
        V[k:] = [Vector((p.x, p.y, p.z + bow(p.y))) for p in V[k:]]
    strip("gloss", arm, .009, .022, (1, 0, 0))


def mats():
    def edge(z):                                                 # край пола у борта — как edge() в build_body.py
        return max(U.COVER_X + .05, min(.800, U.half_outer(U.XF - (z - U.ZF) * 1000, (U.lerp_table(U.CAB_FLOOR, z) + U.CAB_DY - .02 - U.YG) * 1000) / 1000 - .067))
    floor = lambda z: U.lerp_table(U.CAB_FLOOR, z)
    pitch = N(.0090, .0135)
    count = int((1.905 - 1.412) / pitch)
    zs = []                                                      # профиль ребра: канавка, скат, гребень, скат
    for k in range(count):
        z = 1.412 + pitch * k
        zs += [(z, 0), (z + pitch * .30, 0), (z + pitch * .45, .0032), (z + pitch * .85, .0032)] if FULL else [(z, 0), (z + pitch * .42, .0032), (z + pitch * .82, .0032)]
    for s in (1, -1):
        rows = []
        for z, rib in zs:
            y, e = floor(z) + .004, edge(z)
            nose = ramp(z, 1.70, 1.86)                           # впереди край поднимается на обшивку носа
            front = .075 * ramp(z, 1.83, 1.93) ** 1.5
            e = max(e - .07 * ramp(z, 1.80, 1.93) ** 2, .45)
            nose *= 1 - .75 * ramp(z, 1.85, 1.905)
            cols = [(.306, .024), (.312, .008), (.326, 0), (.45, 0), (e - .055 - .02 * nose, 0), (e - .024 - .01 * nose, .004 + .010 * nose), (e - .006, .010 + .026 * nose), (e, .014 + .042 * nose)]
            if not FULL:
                del cols[3], cols[1]
            rows.append([(s * x, y + dy + front + rib * (1 if 0 < i < len(cols) - 1 else .3), z) for i, (x, dy) in enumerate(cols)])
        shell("rubber", rows, closed=False, out=(s * .55, .3, 1.65))


def pedals():
    pedal(.722, .925, 1.612, .066, .080, [(.722, .935, 1.624), (.722, .990, 1.672), (.722, 1.09, 1.700), (.722, 1.19, 1.700)], 5)      # сцепление
    pedal(.494, .925, 1.612, .066, .080, [(.494, .935, 1.624), (.494, .990, 1.672), (.494, 1.09, 1.700), (.494, 1.19, 1.700)], 5)      # тормоз
    pedal(.412, .890, 1.668, .038, .090, [(.412, .905, 1.682), (.412, .965, 1.712), (.418, 1.06, 1.722), (.418, 1.18, 1.722)], 3)      # газ
    mats()


# ------------------------------------------------------------------ Козырьки, зеркало, поручень
VISOR = (.3875, 1.932, 1.440)                                   # середина штанги козырька. Ближе к стеклу нельзя: у борта оно загибается назад, и козырёк утонет в резине


def visor(sg):
    """Мягкий виниловый козырёк 445 × 165 × 16 мм с кантом по краю. Верхний угол у борта срезан: там лобовое стекло заворачивает назад."""
    x, y, z = sg * VISOR[0], VISOR[1], VISOR[2]
    k = N(8, 4)
    def outline(i):
        q, top, out = rrect(-.2215 + i, .2215 - i, -.156 + i, .007 - i, .020 - min(i, .015), k), .007 - i, []
        for a, b in zip(q, q[1:] + q[:1]):
            out.append(a)
            if abs(a[1] - top) + abs(b[1] - top) < 1e-6 and abs(a[0] - b[0]) > .1:      # излом среза на верхней стороне
                out.append((sg * .105, top))
        return [(a, min(b, top - max(0, sg * a - .105) * .52)) for a, b in out]
    ring = lambda i, c: [(x + a, y + b, z + c) for a, b in outline(i)]
    half = ((.0003, .0010), (.0010, .0030), (.0035, .0046), (.008, .0060), (.020, .0076), (.045, .0080), (.070, .0080))
    shell("vinyl", [ring(i, -c) for i, c in half[::-1]] + [ring(i, c) for i, c in half], caps=(True, True))
    edge = ring(.0015, .0)
    tube("vinyl", [Vector(p) for p in edge] + [Vector(edge[0])], .0016, 6, (False, False))
    for s in N((1, -1), ()):                                     # строчка в 8 мм от канта
        line = [Vector((a, b, z + s * .0061)) for a, b, _ in ring(.0085, 0)]
        stitches(line + line[:1], [Vector((0, 0, s))] * (len(line) + 1), .0048, "grey")
    for q in (-.16 * sg, .09 * sg):                                        # хомутики на штанге
        block("satin", (x + q - .010, y - .0072, z - .0078), (x + q + .010, y + .0076, z + .0078), .003, .001)


def roof():
    """Штанги козырьков на стойках к обшивке крыши и салонное зеркало."""
    for sg in (1, -1):
        tube("satin", [(sg * .150, VISOR[1], VISOR[2]), (sg * .490, VISOR[1], VISOR[2])], .006, N(12, 8))
        for x, top in ((.150, 2.030), (.455, 1.980)):
            tube("satin", [(sg * x, VISOR[1] - .006, VISOR[2]), (sg * x, top, VISOR[2])], .007, N(12, 8))
            lathe("satin", (sg * x, top - .004, VISOR[2]), (0, -1, 0), ((0, .017), (.003, .017), (.005, .010)), N(18, 10), (False, True))
    tube("satin", curve([(0, 1.962, 1.525), (0, 1.930, 1.532), (0, 1.880, 1.556)], 4), .0065, N(12, 8))
    lathe("satin", (0, 1.958, 1.526), (0, -1, .1), ((0, .022), (.006, .021), (.010, .012)), N(20, 12), (False, True))
    with At(frame((0, 1.870, 1.547), (-1, 0, 0), (0, 1, 0), (0, 0, -1))):
        k = N(8, 4)
        ring = lambda i, c: [(a, b, c) for a, b in rrect(-.130 + i, .130 - i, -.031 + i, .031 - i, .026 - i, k)]
        shell("satin", [ring(.016, -.016), ring(.006, -.013), ring(.001, -.006), ring(0, .003), ring(.001, .0065), ring(.0035, .0075), ring(.0055, .0060)], caps=(True, False), out=(0, 0, 0))
        shell("mirror", [ring(.0054, .0061), ring(.018, .0061)], caps=(False, True), out=(0, 0, -.05))


def handrail(paint):
    """Поручень на правой стойке лобового (7.webp, 10.jpg). Труба в цвет кузова идёт в общее запекание: paint(вид, ...) — mk.tube и mk.loft.
    Верхняя лапка — в углу над лобовым: ниже стойка между губой стекла и резиной двери всего 13–18 мм."""
    n = Vector((.68, -.37, -.635)).normalized()                 # замер: стойка изнутри, от неё в кабину
    a, b = Vector((-.7526, 1.550, 1.549)), Vector((-.7107, 1.918, 1.3768))
    d = (b - a).normalized()
    path = [a, a + n * .022, a + n * .040 + d * .006, a + n * .050 + d * .022, a + n * .053 + d * .050, a + n * .053 + d * .100, b + n * .053 - d * .120, b + n * .053 - d * .070, b + n * .050 - d * .040, b + n * .038 - d * .014, b + n * .020 - d * .003, b]
    paint("tube", curve(path, N(4, 2)), .0110, N(16, 10))
    for c, s, half in ((a, 1, .021), (b, -1, .0150)):            # лапка овальная: половина ширины half, вдоль трубы 25 мм
        w, up, m = n.cross(d).normalized(), (d - n * d.dot(n)).normalized(), N(28, 14)
        paint("loft", [[tuple(c + n * (h - .004) + (w * (half - q) * math.cos(t) + up * (.025 - q) * math.sin(t))) for t in (2 * math.pi * k / m for k in range(m))]
                       for h, q in ((0, 0), (.0065, .0005), (.0085, .0035), (.0085, min(half - .009, .0055)))], False)
        for q in (d * s, -d * s):
            screw(c + q * .0175 + n * .0045, n, .0045)


# ------------------------------------------------------------------ Сборка
def setup(full, tex):
    global FULL, TEX
    FULL, TEX = full, tex


def image(t, name, data=False):
    n = t.nodes.new("ShaderNodeTexImage")
    n.image = bpy.data.images.get(name) or bpy.data.images.load(os.path.join(TEX, name + ".png"))
    n.image.name = name
    if data:
        n.image.colorspace_settings.name = "Non-Color"
    if not FULL and n.image.size[0] > 512:                      # слабому ПК хватит рисунков вдвое мельче
        n.image.scale(512, 512 * n.image.size[1] // n.image.size[0] if n.image.size[0] == n.image.size[1] else 256)
    if not n.image.packed_file:
        n.image.pack()
    return n


def material(mat):
    """Материал Blender по виду детали (все гладкие детали — один, с палитрой)."""
    key = "parts" if mat in PARTS else mat
    if key in MATS:
        return MATS[key]
    m = MATS[key] = bpy.data.materials.new("Trim" + key.capitalize())
    m.use_nodes = True
    m.use_backface_culling = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    L = t.links.new
    if key == "marks":
        im = image(t, "trim_face")
        L(im.outputs[0], b.inputs["Base Color"])
        L(im.outputs[1], b.inputs["Alpha"])
        b.inputs["Roughness"].default_value = .5
    elif key == "parts":
        L(image(t, "trim_parts").outputs[0], b.inputs["Base Color"])
        sp = t.nodes.new("ShaderNodeSeparateColor")
        L(image(t, "trim_parts_orm", True).outputs[0], sp.inputs[0])
        L(sp.outputs[1], b.inputs["Roughness"])
        L(sp.outputs[2], b.inputs["Metallic"])
    else:
        pic, color, rough, bump = LOOK[key]
        mul = t.nodes.new("ShaderNodeMix")
        mul.data_type, mul.blend_type = "RGBA", "MULTIPLY"
        mul.inputs[0].default_value = 1
        L(image(t, "trim_" + pic).outputs[0], mul.inputs[6])
        mul.inputs[7].default_value = (*color, 1)
        L(mul.outputs[2], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = rough if FULL else min(1, rough + .17)   # без нормалей блик ровный — гасим
        if FULL:
            nm = t.nodes.new("ShaderNodeNormalMap")
            nm.inputs[0].default_value = bump
            L(image(t, "trim_%s_n" % pic, True).outputs[0], nm.inputs["Color"])
            L(nm.outputs[0], b.inputs["Normal"])
    return m


def done(name, origin=(0, 0, 0)):
    """Собрать построенное в объект Blender с началом координат origin."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([(p.x - origin[0], -(p.z - origin[2]), p.y - origin[1]) for p in V], [], [f for f, _, _ in F])
    used = []
    layer = me.uv_layers.new(name="UVMap")
    for p, (_, mat, uv) in zip(me.polygons, F):
        m = material(mat)
        if m not in used:
            used.append(m)
            me.materials.append(m)
        p.material_index = used.index(m)
        for l, q in zip(p.loop_indices, uv):
            layer.data[l].uv = q
    me.attributes.new("thin", "BOOLEAN", "FACE").data.foreach_set("value", [i in THIN for i in range(len(F))])
    me.validate()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(42))
    print("TRIM %-14s %6d tris" % (name, sum(len(p.vertices) - 2 for p in me.polygons)))
    V.clear()
    F.clear()
    THIN.clear()
    return o


def white(o):
    """Белый цвет вершин: им затеняется отделка, у остального он не должен ничего менять. Готовое затенение не трогает."""
    a = o.data.color_attributes.get("Shade")
    if a is None:
        a = o.data.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
        a.data.foreach_set("color", [1.0] * (len(a.data) * 4))
    o.data.color_attributes.active_color = a
    o.data.color_attributes.render_color_index = o.data.color_attributes.active_color_index
    return a


def occlude(o, around=(), reach=.22, rays=None):
    """Затенение щелей и стыков: доля лучей из вершины, которые за reach метров ни во что не упёрлись. around — соседние объекты."""
    rays = rays or N(40, 24)
    pts, polys = [], []
    for q in (o, *around):
        b = len(pts)
        shift = Vector(q.location) if q is not o else Vector()
        pts += [v.co + shift for v in q.data.vertices]
        thin = q.data.attributes.get("thin")
        polys += [[b + i for i in p.vertices] for p in q.data.polygons if not (thin and thin.data[p.index].value)]
    b = len(pts)                                                 # пол, площадки и кожух мотора из build_body.py
    for sg in (1, -1):
        for q in (((.30, 1.0, .58), (.90, 1.0, .58), (.90, 1.0, 1.405), (.30, 1.0, 1.405)), ((.30, .84, 1.405), (.90, .84, 1.405), (.90, 1.0, 1.405), (.30, 1.0, 1.405)),
                  ((.30, .78, 1.40), (.90, .78, 1.40), (.90, .78, 1.95), (.30, .78, 1.95)), ((.30, .78, .58), (.30, 1.155, .58), (.30, 1.155, 1.40), (.30, .78, 1.40)),
                  ((.30, .78, 1.40), (.30, 1.10, 1.40), (.30, 1.04, 1.95), (.30, .78, 1.95))):
            if o.name.startswith("Trim"):
                polys.append(list(range(len(pts), len(pts) + 4)))
                pts += [Vector((sg * x, -z, y)) for x, y, z in q]
    tree = BVHTree.FromPolygons(pts, polys)
    fan = []
    for k in range(rays):
        r, a = math.sqrt((k + .5) / rays), k * 2.39996
        fan.append(Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))))
    a = white(o)
    for v in o.data.vertices:
        q = v.normal.to_track_quat("Z", "Y")
        c = v.co + v.normal * .0012
        s = 0
        for d in fan:
            hit = tree.ray_cast(c, q @ d, reach)
            s += 1 if hit[0] is None else (hit[3] / reach) ** 1.5
        s = .22 + .78 * min(1, s / rays * 1.08)
        a.data[v.index].color = (s, s, s, 1)
    if o.data.attributes.get("thin"):
        o.data.attributes.remove(o.data.attributes["thin"])
