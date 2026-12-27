"""Фурнитура дверей изнутри: рычажок замка, стеклоподъёмник, ремень-ручка со скобами. Вызывает tools/build_body.py.

Форма и места — по снимкам заводских поздних машин. Все детали в одном слоте "fit" со своей картинкой (цвет, нормали,
шероховатость с металлом), общий атлас кузова с потёртостями и ржавчиной их не касается.
Размеры — метры. Точка на двери: q, n — нормаль внутрь салона, a — вперёд вдоль двери, b — вверх.
"""
import bpy, math
from mathutils import Vector
import meshkit as mk

SLOT = "fit"
MM = 1 / 128                     # картинка — 128 × 128 мм в развёртке
# Полосы картинки по высоте, мм: зерно пластика, лента поперёк, гладкий пластик, глянец; винт — квадрат 16 мм
GRAIN, STRAP, SATIN, GLOSS, SCREW = (2, 38), (44, 76), (82, 92), (96, 106), (8, 118)
WIDE = .029                      # ширина ленты


def flat_patch(zone):
    """Ровная краска: вся деталь в маленьком пятне полосы, но развёртка не вырождена."""
    lo, hi = zone
    return lambda s, t: ((64 + max(-60, min(60, s * 300))) * MM, ((lo + hi) / 2 + max(-3, min(3, t * 30))) * MM)


satin, gloss = flat_patch(SATIN), flat_patch(GLOSS)
grain = lambda s, t: ((64 + s * 1000) * MM, (sum(GRAIN) / 2 + t * 1000) * MM)


def face(pts, uvs, out):
    """Грань лицом к out."""
    n = sum(((pts[i - 1] - pts[0]).cross(p - pts[0]) for i, p in enumerate(pts) if i > 1), Vector())
    if n.length < 1e-12:
        return
    if n.dot(out) < 0:
        pts, uvs = pts[::-1], uvs[::-1]
    b = len(mk.V)
    mk.V.extend(tuple(p) for p in pts)
    mk.FUV[len(mk.F)] = uvs
    mk.F.append((tuple(range(b, b + len(pts))), SLOT))


def weld(start):
    """Слить совпавшие точки граней, добавленных с номера start: без этого не будет сглаживания."""
    v0, f0 = start
    seen, keep, to = {}, [], {}
    for i in range(v0, len(mk.V)):
        k = tuple(round(c, 6) for c in mk.V[i])
        if k not in seen:
            seen[k] = v0 + len(keep)
            keep.append(mk.V[i])
        to[i] = seen[k]
    mk.V[v0:] = keep
    for i in range(f0, len(mk.F)):
        f, m = mk.F[i]
        mk.F[i] = (tuple(to[j] for j in f), m)


def mark():
    return len(mk.V), len(mk.F)


def skin(rings, paint, closed=True):
    """Поверхность по сечениям с одинаковым числом точек. paint(i, k) — функция развёртки (s, t) грани между сечениями i и i + 1.
    Лицом наружу от середины сечений."""
    n, along = len(rings[0]), 0.0
    mids = [sum(r, Vector()) / n for r in rings]
    for i, (r0, r1) in enumerate(zip(rings, rings[1:])):
        step, mid, s = (mids[i + 1] - mids[i]).length, (mids[i] + mids[i + 1]) / 2, 0.0
        for k in range(n if closed else n - 1):
            j = (k + 1) % n
            p = [r0[k], r0[j], r1[j], r1[k]]
            ds = (r0[k] - r0[j]).length
            put = paint(i, k)
            uv = [put(along, s), put(along, s + ds), put(along + step, s + ds), put(along + step, s)]
            out = sum(p, Vector()) / 4 - mid
            if len({tuple(round(c, 7) for c in q) for q in p}) < 4:        # сошлось в точку
                q = [(p[m], uv[m]) for m in range(4) if (p[m] - p[m - 1]).length > 1e-7]
                p, uv = [e for e, _ in q], [e for _, e in q]
            if len(p) > 2:
                face(p, uv, out)
            s += ds
        along += step


def lathe(q, n, a, b, prof, k, put=satin, cut=None, cap=None):
    """Тело вращения вокруг n: prof — (радиус, высота). cut(x, y, i) — срезать точку сечения. Крышка — развёрткой cap."""
    rings = []
    for i, (r, h) in enumerate(prof):
        ring = [(r * math.cos(2 * math.pi * (j + .5) / k), r * math.sin(2 * math.pi * (j + .5) / k)) for j in range(k)]
        rings.append([(*(cut(x, y, i) if cut else (x, y)), h) for x, y in ring])
    at = lambda p: q + a * p[0] + b * p[1] + n * p[2]
    for i, (r0, r1) in enumerate(zip(rings, rings[1:])):
        dr, dh = prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]
        for j in range(k):
            m = (j + 1) % k
            p = [r0[j], r0[m], r1[m], r1[j]]
            c = sum((Vector(e) for e in p), Vector()) / 4
            rad = (a * c.x + b * c.y).normalized()
            face([at(e) for e in p], [put(e[0], e[1] + e[2]) for e in p], rad * dh - n * dr)
    top = rings[-1]
    face([at(e) for e in top], [(cap or put)(e[0], e[1]) for e in top], n)


def screw(q, n, a, r, k):
    """Светлый винт с крестом: низкая головка, крест — картинкой."""
    b = n.cross(a)
    pic = lambda s, t: ((SCREW[0] + s / r * 7.4) * MM, (SCREW[1] + t / r * 7.4) * MM)
    st = mark()
    lathe(q, n, a, b, ((r, -.001), (r * .97, .0012), (r * .72, .0026)) if mk.FULL else ((r, -.001), (r * .8, .0022)), k, pic, cap=pic)
    weld(st)


def smooth_path(pts, m):
    """Плавная кривая через точки, m отрезков между соседними."""
    p = [Vector(q) for q in pts]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for i in range(1, len(p) - 2):
        for j in range(m):
            t = j / m
            out.append(.5 * (2 * p[i] + (p[i + 1] - p[i - 1]) * t + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t * t
                             + (3 * p[i] - p[i - 1] - 3 * p[i + 1] + p[i + 2]) * t ** 3))
    return out + [p[-2]]


def lever(q, n, fwd, up, turn=0.0):
    """Рычажок замка: ступенчатая розетка, высокая шейка с винтом на конце и изогнутый рычажок, который из неё вытекает.
    turn — опустить конец вперёд, градусы; при нуле конец смотрит вперёд и вверх, как на передних дверях."""
    full, c, s = mk.FULL, math.cos(math.radians(turn)), math.sin(math.radians(turn))
    a, b = fwd * c - up * s, up * c + fwd * s
    st = mark()
    lathe(q, n, fwd, up, ((.0215, -.004), (.0215, .0022), (.0203, .0036), (.0178, .0040), (.0168, .0076), (.0155, .0092), (.0130, .0110), (.0115, .0150),
                          (.0109, .0230), (.0112, .0380), (.0106, .0430), (.0090, .0450)) if full else
          ((.0215, -.004), (.0208, .0034), (.0172, .0042), (.0162, .0086), (.0112, .0140), (.0110, .0410), (.0090, .0450)), 32 if full else 12)
    weld(st)
    screw(q + n * .0449, n, a, .0072, 16 if full else 8)
    # ось рычажка: вперёд, вверх, от обшивки (к концу дальше: у передней двери она загибается навстречу)
    axis = ((0, 0, .0325), (.012, .010, .0365), (.0325, .033, .0405), (.0505, .064, .0445), (.0613, .091, .0470), (.0660, .110, .0482))
    # полуширина в плоскости двери и полутолщина: у шейки во всю её ширину, сечение книзу сходит на неё раструбом
    size = ((.0110, .0118), (.0100, .0080), (.0071, .0060), (.0056, .0049), (.0045, .0041), (.0044, .0041))
    m = 5 if full else 2
    line = [q + a * p.x + b * p.y + n * p.z for p in smooth_path(axis, m)]
    size = [(p.x, p.y) for p in smooth_path([(*e, 0) for e in size], m)]
    if not full:                                   # середина первого отрезка спрятана в шейке
        del line[1], size[1]
    k = 14 if full else 6
    rings = []
    for i, p in enumerate(line):
        d = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
        side = n.cross(d).normalized()
        out = d.cross(side)
        e = max(0, 1 - (p - line[-1]).length / .009)            # утолщение только на самом кончике
        w, t = size[i][0] + .0011 * e, size[i][1] + .0010 * e
        rings.append([p + side * w * math.cos(2 * math.pi * (z + .5) / k) + out * t * math.sin(2 * math.pi * (z + .5) / k) for z in range(k)])
    d = (line[-1] - line[-2]).normalized()
    for x, y in (((.0022, .86), (.0040, .52), (.0046, .0)) if full else ((.0036, .55),)):          # круглый кончик
        rings.append([line[-1] + d * x + (e - line[-1]) * y for e in rings[len(line) - 1]])
    st = mark()
    skin(rings, lambda i, z: satin)
    if not full:
        face(rings[-1], [satin(e, 0) for e in range(k)], d)
    weld(st)


def crank(q, n, d):
    """Стеклоподъёмник: основание с канавкой и лысками, плечо, ступенька вниз, рукоятка, кнопка. d — куда смотрит рукоятка."""
    full, w = mk.FULL, n.cross(d)
    st = mark()
    k = 32 if full else 16
    if full:
        prof = ((.0255, -.004), (.0255, .0070), (.0250, .0084), (.0238, .0090), (.0212, .0090), (.0207, .0074), (.0194, .0074), (.0189, .0100), (.0178, .0106))
        hub = 6
    else:
        prof, hub = ((.0255, -.004), (.0252, .0085), (.0210, .0090), (.0200, .0072), (.0185, .0100)), 4
    def cut(x, y, i):                              # x — вдоль рукоятки; лыска сзади на ободе и две вдоль рукоятки на середине
        return (max(x, -.0232), y) if 0 < i < hub else (x, max(-.0172, min(.0172, y))) if i >= hub else (x, y)
    lathe(q, n, d, w, prof, k, cut=cut)
    weld(st)
    # рукоятка: место вдоль, полуширина, верх; толщина сходит к кнопке
    rows = [(.000, .0168, .0262), (.026, .0158, .0264), (.036, .0150, .0258), (.046, .0140, .0216), (.056, .0134, .0212), (.103, .0120, .0204)]
    if not full:
        del rows[1]
    ends = 5 if full else 3
    turnr = [(-.0215 + .0168 * (1 - math.cos(math.pi / 2 * i / ends)), .0168 * math.sin(math.pi / 2 * i / ends)) for i in range(1, ends)]
    rows = [(x, max(y, .004), .0262 - .0022 * (1 - y / .0168) ** 2) for x, y in turnr] + ([(-.0047, .0168, .0262)] if full else []) + rows
    rows += [(.103 + .0120 * math.sin(math.pi / 2 * i / ends), max(.003, .0120 * math.cos(math.pi / 2 * i / ends)), .0204 - .0014 * (i / ends) ** 2) for i in range(1, ends)]
    if full:
        rows = [(-.0215, .0022, .0238)] + rows + [(.115, .0020, .0188)]
    rings = []
    for x, y, z in rows:
        r = min(.0032, y * .6)
        low = .0100 if x < .040 else .0100 - .0030 * min(1, (x - .040) / .02)
        half = [(y * .97, low), (y, low + .002), (y, z - r)] + ([(y - r * .12, z - r * .5), (y - r * .5, z - r * .13)] if full else []) + [(y - r, z)]
        if not full:
            half = [half[0], half[2], half[3]]
        sec = half + [(-u, v) for u, v in half[::-1]]
        rings.append([q + d * x + w * u + n * v for u, v in sec])
    m = len(rings[0])
    top = m // 2 - 1
    # верх рукоятки кладётся на зерно прямо сверху, остальное гладкое
    st = mark()
    for i, (r0, r1) in enumerate(zip(rings, rings[1:])):
        mid = sum(r0 + r1, Vector()) / (2 * m)
        for z in range(m if full else m - 1):     # низ рукоятки обращён к обшивке: в potato его нет
            j = (z + 1) % m
            p = [r0[z], r0[j], r1[j], r1[z]]
            put = grain if z == top and abs(rows[i][2] - rows[i + 1][2]) <= .002 else satin
            face(p, [put((e - q).dot(d) - .045, (e - q).dot(w)) for e in p], sum(p, Vector()) / 4 - mid)
    for r, o in ((rings[0], -d), (rings[-1], d)):
        face(r, [satin((e - q).dot(w), (e - q).dot(n)) for e in r], o)
    weld(st)
    # кнопка: скруглённый край, канавка и утопленный кружок
    c = q + d * .103
    st = mark()
    lathe(c, n, d, w, ((.0135, .0130), (.0154, .0155), (.0166, .0370), (.0163, .0392), (.0152, .0406), (.0138, .0410), (.0114, .0408), (.0108, .0394), (.0100, .0392)) if full else
          ((.0146, .0140), (.0166, .0370), (.0146, .0408), (.0112, .0408), (.0106, .0386)), 28 if full else 14, cap=grain)
    weld(st)


def bracket(q, n, d):
    """Штампованная скоба ремня: полукруглый конец, бортик по краю, приподнятая середина; открытой стороной к ленте (d)."""
    full, w = mk.FULL, n.cross(d)
    R, L, m = .0195, .0270, 14 if full else 7
    # отступ от края внутрь, высота: бортик, канавка, стенка, верх
    prof = ((0, -.004), (0, .0026), (.0006, .0034), (.0016, .0034), (.0024, .0026), (.0034, .0028), (.0042, .0060), (.0052, .0092), (.0064, .0104), (.0082, .0108)) if full else \
        ((0, -.004), (.0004, .0034), (.0030, .0028), (.0052, .0094), (.0078, .0108))
    layers = []
    for o, h in prof:
        r = R - o
        arc = [(r * math.cos(t), r * math.sin(t)) for t in (math.pi / 2 + math.pi * j / m for j in range(m + 1))]
        layers.append([q + d * x + w * y + n * h for x, y in [(L, r)] + arc + [(L, -r)]])
    mid = q + d * .004
    uv = lambda e: gloss((e - q).dot(d), (e - q).dot(w) + (e - q).dot(n))
    st = mark()
    for i, (r0, r1) in enumerate(zip(layers, layers[1:])):
        do, dh = prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]
        for k in range(len(r0) - 1):
            p = [r0[k], r0[k + 1], r1[k + 1], r1[k]]
            c = sum(p, Vector()) / 4 - mid
            c -= n * c.dot(n)
            if k in (0, len(r0) - 2):
                c -= d * c.dot(d)
            face(p, [uv(e) for e in p], c.normalized() * dh + n * do)
    top = layers[-1]
    e = len(top) - 1
    for k in range(len(top) // 2):                 # верх — полосами поперёк
        p = [top[k], top[k + 1], top[e - k - 1], top[e - k]]
        p = p[:3] if k + 1 == e - k - 1 else p
        if k + 1 <= e - k - 1:
            face(p, [uv(v) for v in p], n)
    wall = [r[0] for r in layers] + [r[-1] for r in layers[::-1]]
    face(wall, [uv(v) for v in wall], d)
    weld(st)
    screw(q + n * .0106, n, (d + w * .5).normalized(), .0082, 16 if full else 8)


def strap(at, p0, p1, bow=.044):
    """Ремень-ручка от p0 до p1 (место по двери и высота, мм); at(u, H) — точка обшивки и нормаль. Рёбра вдоль, лента с мягким переломом
    ближе к нижней скобе: длинный почти прямой участок, изгиб, короткий."""
    full = mk.FULL
    (a, na), (b, nb) = at(*p0), at(*p1)
    d, long = (b - a).normalized(), (b - a).length
    da, db = ((d - e * d.dot(e)).normalized() for e in (na, nb))
    bracket(a, na, da)
    bracket(b, nb, -db)
    m = 20 if full else 7
    h, t2 = WIDE / 2, .0024
    if full:                                       # семь рёбер, скруглённые края
        sec = [(-h, -t2), (-h - .0004, 0), (-h, t2 * .8)]
        for i in range(7):
            c, r = -h + .0021 + i * (WIDE - .0042) / 6, .0021
            sec += [(c - r * .72, t2), (c - r * .35, t2 + .0009), (c + r * .35, t2 + .0009), (c + r * .72, t2)]
        sec += [(h, t2 * .8), (h + .0004, 0), (h, -t2)]
    else:
        sec = [(-h, -t2), (-h, t2 * .5), (-h + .0016, t2 * 1.3), (h - .0016, t2 * 1.3), (h, t2 * .5), (h, -t2)]
    out_, line, nor = .0285, [], []                 # внутри скобы лента прямая
    span = [i / (m - 2) for i in range(m - 1)] if full else [0, .38, .55, .68, .82, 1]
    for x in [.014] + [out_ + (long - 2 * out_) * e for e in span] + [long - .014]:
        e = (x - out_) / (long - 2 * out_)
        f = -.12 * math.log(math.exp(-e / .63 / .12) + math.exp(-(1 - e) / .37 / .12)) if 0 < e < 1 else 0
        k = x / long                               # основа выходит из каждой скобы вдоль неё: обшивка между ними чуть вогнута
        base = a * ((1 + 2 * k) * (1 - k) ** 2) + da * (long * k * (1 - k) ** 2) + b * (k * k * (3 - 2 * k)) - db * (long * k * k * (1 - k))
        line.append(base + na.lerp(nb, k).normalized() * (.0056 + (bow - .0056) * max(0, f)))
        nor.append(na.lerp(nb, k).normalized())
    rings = []
    for i, p in enumerate(line):
        t = (line[min(i + 1, m)] - line[max(i - 1, 0)]).normalized()
        side = nor[i].cross(t).normalized()
        o = t.cross(side)
        rings.append([p + side * u + o * v for u, v in sec])
    s0 = (STRAP[0] + STRAP[1]) / 2
    st = mark()
    for i, (r0, r1) in enumerate(zip(rings, rings[1:])):
        mid = sum(r0 + r1, Vector()) / (2 * len(sec))
        for k in range(len(sec)):
            j = (k + 1) % len(sec)
            p = [r0[k], r0[j], r1[j], r1[k]]
            u0, u1 = i / m * 120 + 4, (i + 1) / m * 120 + 4
            v = lambda e: s0 + max(-15.2, min(15.2, sec[e][0] * 1000)) if j else s0 + 15.4 + (0 if e else .4)     # изнанка гладкая
            face(p, [(u0 * MM, v(k) * MM), (u0 * MM, v(j) * MM), (u1 * MM, v(j) * MM), (u1 * MM, v(k) * MM)], sum(p, Vector()) / 4 - mid)
    weld(st)


# ------------------------------------------------------------------ Картинка и материал
def soften(o, deg=66):
    """Potato: у грубых шестигранных сечений рёбра острее общего порога сглаживания — нормали фурнитуры считаются со своим."""
    me, near, lim = o.data, {}, math.cos(math.radians(deg))
    fit = {p.index for p in me.polygons if me.materials[p.material_index] == mk.MATS[SLOT]}
    for k in fit:
        for i in me.polygons[k].vertices:
            near.setdefault(i, []).append(me.polygons[k])
    new = [c.vector.copy() for c in me.corner_normals]
    for k in fit:
        p = me.polygons[k]
        for l in p.loop_indices:
            new[l] = sum((q.normal * q.area for q in near[me.loops[l].vertex_index] if q.normal.dot(p.normal) > lim), Vector()).normalized()
    me.normals_split_custom_set(new)


def keep_uv(o):
    """Развёртку фурнитуры спрятать в свой атрибут: общая развёртка кузова перед запеканием её затрёт."""
    if not mk.FULL:
        soften(o)
    lay = o.data.uv_layers.get("UVMap")
    if lay:
        a = o.data.attributes.new("fit_uv", "FLOAT_VECTOR", "CORNER")
        uv = [tuple(q.uv) for q in lay.data]
        o.data.uv_layers.remove(lay)
        for q, (u, v) in zip(o.data.attributes["fit_uv"].data, uv):
            q.vector = (u, v, 0)


def put_uv(o, mat):
    """После запекания вернуть развёртку фурнитуры на место."""
    a = o.data.attributes.get("fit_uv")
    if a:
        uv = (o.data.uv_layers.active or o.data.uv_layers.new(name="UVMap")).data
        for p in o.data.polygons:
            if o.data.materials[p.material_index] == mat:
                for l in p.loop_indices:
                    uv[l].uv = a.data[l].vector[:2]
        o.data.attributes.remove(o.data.attributes["fit_uv"])


def pictures():
    """Цвет, нормали и шероховатость с металлом: зерно пластика, резиновые рёбра, гладкие полосы и винт. Рисунок свой, без чужих знаков."""
    import numpy as np
    N = 1024 if mk.FULL else 512
    mm = N / 128
    rnd = np.random.default_rng(4520)
    y, x = (np.mgrid[0:N, 0:N] + .5) / mm
    f = np.hypot(np.fft.fftfreq(N)[:, None], np.fft.fftfreq(N)[None]) * mm              # волн на мм
    def noise(at, wide):
        h = np.fft.ifft2(np.fft.fft2(rnd.standard_normal((N, N))) * np.exp(-((f - at) / wide) ** 2)).real
        return h / h.std()
    soft = lambda e, a, b: np.clip((e - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((e - a) / (b - a), 0, 1))
    band = lambda zone, pad=2: (y >= zone[0] - pad) & (y < zone[1] + pad)
    high, slow, fine = np.zeros((N, N)), noise(.03, .05), noise(.9, .5)
    col = np.ones((N, N, 3)) * np.array((.0135, .0135, .0140))                           # гладкий чёрный пластик
    rough, metal = np.full((N, N), .42), np.zeros((N, N))
    g = band(GRAIN)
    wrinkle = np.tanh(noise(.62, .28) * 1.3)                                             # шагрень: пупырышки около 1,5 мм
    high[g] = wrinkle[g] * .09
    col[g] = (np.array((.0150, .0150, .0156)) * (1 + .16 * wrinkle)[..., None])[g]
    rough[g] = (.50 - .05 * wrinkle)[g]
    s = band(STRAP, 3)
    v = (y - sum(STRAP) / 2 + WIDE * 500) / (WIDE * 1000)                                 # поперёк ленты 0…1
    on = (v > .02) & (v < .98)
    rib = np.where(on, np.abs(np.sin(np.pi * np.clip((v - .02) / .96, 0, 1) * 7)) ** .55, 1.0)
    streak = np.fft.ifft2(np.fft.fft2(rnd.standard_normal((N, N))) * np.exp(-(np.fft.fftfreq(N)[None] * mm / .03) ** 2 - (np.fft.fftfreq(N)[:, None] * mm / 1.2) ** 2)).real
    streak /= streak.std()
    tone = (.52 + .48 * rib) * (1 + .05 * streak + .05 * slow + .04 * fine)
    col[s] = (np.array((.0700, .0725, .0760)) * tone[..., None])[s]
    rough[s] = (.70 + .03 * fine)[s]
    high[s] = (fine * .004 + (0 if mk.FULL else rib * .55))[s]                            # в полной модели рёбра настоящие
    g = band(GLOSS)
    col[g], rough[g] = (.0060, .0060, .0063), .14
    dx, dy = x - SCREW[0], y - SCREW[1]
    r = np.hypot(dx, dy)
    g = (np.abs(dx) < 8.6) & (np.abs(dy) < 8.6)
    c, e = math.cos(.35), math.sin(.35)
    p, q = np.abs(dx * c + dy * e), np.abs(dy * c - dx * e)
    cross = np.maximum(soft(-p, -1.05, -.75) * soft(-q, -3.7, -3.2), soft(-q, -1.05, -.75) * soft(-p, -3.7, -3.2))
    lum = (1 - .86 * cross) * (1 - .35 * soft(r, 6.6, 7.4)) * (1 + .03 * noise(.5, .4))
    col[g] = (np.array((.56, .56, .54) if mk.FULL else (.42, .42, .41)) * lum[..., None])[g]
    rough[g], metal[g], high[g] = (.30 + .3 * cross)[g], ((.9 if mk.FULL else .35) * (1 - cross))[g], (-.5 * cross)[g]
    hx, hy = ((np.roll(high, -1, k) - np.roll(high, 1, k)) / 2 * mm for k in (1, 0))
    nor = np.dstack([-hx, -hy, np.ones_like(hx)])
    nor /= np.linalg.norm(nor, axis=2, keepdims=True)
    srgb = np.where(col > .0031308, 1.055 * np.clip(col, 1e-6, 1) ** (1 / 2.4) - .055, col * 12.92)
    out = []
    for name, d in (("fit", srgb), ("fit_normal", nor * .5 + .5), ("fit_orm", np.dstack([np.ones_like(rough), rough, metal]))):
        im = bpy.data.images.new(name, N, N)
        if name != "fit":
            im.colorspace_settings.name = "Non-Color"
        px = np.ones((N, N, 4), np.float32)
        px[..., :3] = np.clip(d, 0, 1)
        im.pixels.foreach_set(px.ravel())
        im.update()
        im.pack()
        out.append(im)
    return out


def material(m):
    m.name = "DoorFit"
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    b = t.nodes.new("ShaderNodeBsdfPrincipled")
    t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    tex = []
    for im in pictures():
        tex.append(t.nodes.new("ShaderNodeTexImage"))
        tex[-1].image = im
    sp, nm = t.nodes.new("ShaderNodeSeparateColor"), t.nodes.new("ShaderNodeNormalMap")
    t.links.new(tex[0].outputs[0], b.inputs["Base Color"])
    t.links.new(tex[1].outputs[0], nm.inputs["Color"])
    t.links.new(nm.outputs[0], b.inputs["Normal"])
    t.links.new(tex[2].outputs[0], sp.inputs[0])
    t.links.new(sp.outputs[1], b.inputs["Roughness"])
    t.links.new(sp.outputs[2], b.inputs["Metallic"])
