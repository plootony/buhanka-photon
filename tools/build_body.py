"""Своя буханка с нуля: кузов, двери, стёкла и оснастка по заводскому чертежу УАЗ-220695 и фото.

    blender -b --factory-startup -P tools/build_body.py -- potato
    blender -b --factory-startup -P tools/build_body.py -- full

Быстрый просмотр формы: NOBAKE=1 — без текстур, OUT_DIR=папка — сохранить туда bukhanka.glb и body_test.blend, а не в игру.

Размеры и источники — tools/uaz452.py и DOCS/Кузов УАЗ-452.md. Исходная модель с Sketchfab не используется.
Кузов — оболочка по сечениям (вид сбоку, сверху и спереди с чертежа), толщина стенки 61 мм:
снаружи 1940, внутри 1818 мм, как на чертеже. Проёмы дверей, окон и арок вырезаются булевыми операциями,
двери — те же куски оболочки, вырезанные по своему контуру с зазором.
"""
import bpy, bmesh, os, sys, math
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import meshkit as mk
import uaz452 as U
import door_fit as fit
import tire_map as tm
import wear
from uaz452 import lerp_table as T

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
WALL = 61                        # (1940 − 1818) / 2
GAP = 6                          # зазор двери, мм
bpy.ops.wm.read_factory_settings(use_empty=True)
MATS = {k: bpy.data.materials.new("Slot_" + k)
        for k in ("paint", "black", "chrome", "glass", "lamp", "amber", "red", "rubber", "steel", "cloth", "frame", "bottom",
                  "disc", "tire", "cast", "alu", "mastic", "vinyl", "zinc", "clean", "panel", "bright", "label", "felt",
                  "gloss", "plastic", "shiny", "mirror", "reflect", "clear", "amberl", "redl", "ruby", "nut",
                  "taila", "tailm", "tailr", "tailin", "lampin", "brass", "pane", "seal", "revg", "revin", "numg", "satin", "bay")}
MATS[fit.SLOT] = bpy.data.materials.new("Slot_fit")      # фурнитура дверей: tools/door_fit.py
mk.setup(MATS, FULL)
for k, c in (("paint", (.18, .22, .08)), ("black", (.02, .02, .02)), ("chrome", (.7, .7, .7)), ("glass", (.25, .3, .32)), ("pane", (.05, .06, .06)),
             ("lamp", (.9, .9, .85)), ("amber", (1, .45, .05)), ("red", (.7, .03, .02)), ("rubber", (.03, .03, .03)), ("seal", (.03, .03, .03)), ("steel", (.4, .4, .4)),
             ("cloth", (.03, .03, .03)), ("felt", (.06, .06, .05)), ("frame", (.03, .03, .03)), ("disc", (.5, .5, .5)), ("tire", (.03, .03, .03)),
             ("cast", (.1, .1, .1)), ("alu", (.5, .5, .5)), ("mastic", (.02, .02, .02)), ("vinyl", (.2, .2, .2)), ("zinc", (.6, .55, .3)),
             ("clean", (.20, .27, .06)), ("panel", (.13, .16, .19)), ("bright", (.7, .7, .7)), ("label", (.8, .8, .8)),
             ("gloss", (.01, .01, .01)), ("plastic", (.04, .04, .04)), ("shiny", (.8, .8, .8)), ("mirror", (.8, .85, .9)), ("reflect", (.9, .9, .9)),
             ("clear", (.8, .9, .9)), ("amberl", (1, .3, .02)), ("redl", (.6, .01, .01)), ("ruby", (.6, .01, .02)), ("nut", (.5, .5, .5)),
             ("taila", (1, .3, .02)), ("tailm", (.2, .01, .02)), ("tailr", (.6, .01, .01)), ("tailin", (.2, .05, .02)), ("lampin", (.5, .5, .5)), ("brass", (.6, .45, .2)),
             ("revg", (.7, .75, .8)), ("revin", (.6, .6, .6)), ("numg", (.5, .5, .5)), ("satin", (.02, .02, .02)), ("bay", (.18, .22, .08))):
    MATS[k].diffuse_color = c + (1,)              # только для предпросмотра; в игре цвет даёт запечённая текстура
CUT = bpy.data.materials.new("Cut")             # стенки резаков: после выреза удаляются


def G(X, H, S=0.0):
    """Чертёжные мм → координаты Blender (x влево, y назад, z вверх), м."""
    x, y, z = U.game(X, H, S)
    return Vector((x, -z, y))


# ------------------------------------------------------------------ Оболочка
# Кузов собирается из горизонтальных поясов: каждый — скруглённый прямоугольник в плане. Перед, зад и углы входят
# в пояс целиком, поэтому торцы получаются той же гладкой поверхностью, что и борта, без отдельных «крышек».
LOW_TOP = 800                    # ниже — пояса повторяют низ кузова (он идёт по длине неровно)


def actual_h(hn, X):
    """Высота точки пояса hn на длине X: низкие пояса прижаты к линии низа кузова."""
    if hn >= LOW_TOP:
        return hn
    b = T(U.BOTTOM, X)
    return b + (hn - U.SILL) * (LOW_TOP - b) / (LOW_TOP - U.SILL)


def half_width(H, roof_a=None):
    if roof_a is not None:
        return U.ROOF_EDGE * math.cos(roof_a) * U.HALF
    return T(U.SECTION, H) * U.HALF


def ring(hn, roof_a=None, n=None):
    """Пояс: точки (X, H, S) по кругу — от середины переда по левому борту к середине зада и обратно по правому."""
    nf, nc, ns, nr, ncr = n
    W0_ = half_width(max(hn, LOW_TOP), roof_a)
    cf, cr = U.CORNER_FRONT, U.CORNER_REAR
    uf, asr = 1 - cf["as_"] / W0_ if W0_ > 400 else .1, min(cr["as_"], W0_ * .9)
    ur = 1 - asr / W0_                            # доля ширины, где кончается плоская часть зада
    def at(X, u):
        """Точка пояса на длине X и доле u полуширины: у низких поясов высота и ширина свои на каждой длине."""
        H = actual_h(hn, X)
        return X, H, u * half_width(H, roof_a)
    def front(u):
        H = hn
        for _ in range(4):                        # низ кузова идёт неровно: высота зависит от X
            X = T(U.FRONT, H) + U.front_bow(u, H)
            H = actual_h(hn, X)
        return X
    xr = T(U.REAR_PROFILE, hn)
    for _ in range(4):
        xr = T(U.REAR_PROFILE, actual_h(hn, xr))
    axr = min(cr["ax"], (xr - T(U.FRONT, hn)) * .25)
    out = []
    us = [uf * k / nf for k in range(nf)] + [uf + (1 - uf) * math.sin(math.pi / 2 * k / nc) for k in range(nc)]
    out = [at(front(u), u) for u in us]           # перед: пологая дуга и скруглённый угол
    x0, x1 = front(1), xr - cr["bulge"] - axr
    for k in range(ns):                           # борт
        out.append(at(x0 + (x1 - x0) * k / ns, 1))
    for k in range(ncr):                          # задний угол
        a = math.pi / 2 * k / ncr
        out.append(at(x1 + axr * math.sin(a), 1 - asr / W0_ * (1 - math.cos(a))))
    for k in range(nr + 1):                       # зад: от угла к середине
        t = 1 - k / nr
        out.append(at(xr - cr["bulge"] * t * t, ur * t))
    left = out                                     # S ≥ 0: от середины переда (0) до середины зада (последняя)
    right = [(X, H, -S) for X, H, S in reversed(out[1:-1])]
    return left + right, len(left)


def strip(r, nl, mat="paint", bulge=0.0):
    """Закрыть пояс поперёк: точка слева соединяется с зеркальной справа. bulge — выгиб вверх посередине, м."""
    m = len(r)
    base = len(mk.V)
    for X, H, S in r:
        mk.V.append(U.game(X, H, S))
    for i in range(nl - 1):
        a, b = i, i + 1
        ra, rb = (m - a) % m, (m - b) % m
        if a == 0:
            mk.F.append(((base + a, base + b, base + rb), mat))
        elif b == nl - 1:
            mk.F.append(((base + a, base + b, base + ra), mat))
        else:
            mk.F.append(((base + a, base + b, base + rb, base + ra), mat))


BELT_AT = [U.BELT + q for q in ((-60, -18, -13, -9, -5, -1, 2, 6, 10, 14) if FULL else (-60, -18, -9, -1, 6, 14))]      # высоты поясов у ребра


def shell():
    n = (14, 22, 80, 14, 10) if FULL else (8, 12, 44, 8, 6)
    hs = [U.SILL, 482, 510, 540, 575, 610, 650, 700, 750] if FULL else [U.SILL, 490, 540, 600, 700]
    h = LOW_TOP
    step = 40 if FULL else 80
    while h < U.DRIP - 15:
        hs.append(h)
        h += step
    keys = BELT_AT + ([1405, U.WIN_LO, U.DRIP - 15] if FULL else [1417, U.DRIP - 15])   # рёбра — точно в пояс
    hs = sorted(set(round(q) for q in hs + keys))
    hs = [q for k, q in enumerate(hs) if k == 0 or q in keys or min(abs(q - w) for w in keys) > (12 if FULL else 25)]
    rings = [ring(q, n=n)[0] for q in hs]
    nr = 16 if FULL else 9
    for k in range(1, nr + 1):                    # скат крыши от жёлоба к середине
        a = math.pi / 2 * k / (nr + 1)
        hh = U.DRIP + U.ROOF_DROP * math.sin(a) ** .72
        rings.append(ring(hh, roof_a=a, n=n)[0])
    nl = ring(hs[0], n=n)[1]
    mk.loft("paint", [[U.game(*q) for q in r] for r in rings], caps=False, bevel=0)
    strip(rings[-1], nl)                          # крыша посередине
    strip(rings[0], nl, "bottom")                 # дно: нужно только для булевых операций, потом убирается
    o = mk.done("Shell", label="BODY")
    bm = bmesh.new()                              # крыша и дно сшиваются с поясами: оболочка замкнута
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0002)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(o.data)
    bm.free()
    return o


# ------------------------------------------------------------------ Резаки
def prism(name, outline, axis, depth):
    """Призма: контур (точки Blender) вытянут вдоль axis на ±depth."""
    bm = bmesh.new()
    a = Vector(axis).normalized() * depth
    lo = [bm.verts.new(p - a) for p in outline]
    hi = [bm.verts.new(p + a) for p in outline]
    n = len(outline)
    bm.faces.new(lo[::-1])
    bm.faces.new(hi)
    for k in range(n):
        j = (k + 1) % n
        bm.faces.new((lo[k], lo[j], hi[j], hi[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(CUT)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    o.hide_render = True
    return o


def rounded(pts2, r, n=4):
    """Скругляет углы плоского многоугольника (пары u, v) радиусом r — числом или функцией точки."""
    out = []
    m = len(pts2)
    for k in range(m):
        p0, p1, p2 = Vector(pts2[k - 1]), Vector(pts2[k]), Vector(pts2[(k + 1) % m])
        a, b = (p0 - p1), (p2 - p1)
        la, lb = a.length, b.length
        rr = min(r(*pts2[k]) if callable(r) else r, la / 2.05, lb / 2.05)
        a.normalize(); b.normalize()
        ang = math.acos(max(-1, min(1, a.dot(b))))
        d = rr / math.tan(ang / 2) if ang > 1e-3 else 0
        s, e = p1 + a * d, p1 + b * d
        c = p1 + (a + b).normalized() * (rr / math.sin(ang / 2)) if ang > 1e-3 else p1
        for i in range(n + 1):
            t = i / n
            q = (s * (1 - t) + e * t) if d == 0 else None
            if q is None:
                v0, v1 = s - c, e - c
                q = c + (v0 * (1 - t) + v1 * t).normalized() * rr
            if not out or (Vector(out[-1]) - q).length > 1.0:   # без совпадающих точек: они ломают булевы операции
                out.append((q.x, q.y))
    if (Vector(out[0]) - Vector(out[-1])).length <= 1.0:
        out.pop()
    return out


def side_outline(poly, r):
    """Контур в плоскости борта (X, H) → точки Blender на оси машины (S = 0)."""
    return [G(x, h, 0) for x, h in rounded(poly, r)]


def boolean(target, cutter, op):
    md = target.modifiers.new("b", "BOOLEAN")
    md.operation = op
    md.object = cutter
    md.solver = "EXACT"                # оболочка замкнута и без самопересечений
    md.material_mode = "TRANSFER"
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.modifier_apply(modifier="b")
    # Стенки резака, оказавшиеся внутри кузова, не нужны: проём — это дырка в поверхности.
    k = next((i for i, m in enumerate(target.data.materials) if m == CUT), None)
    if k is not None:
        bm = bmesh.new()
        bm.from_mesh(target.data)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == k], context="FACES")
        bm.to_mesh(target.data)
        bm.free()
        target.data.materials.pop(index=k)
    if os.environ.get("BOOL_LOG"):
        print("BOOL %-6s %-10s %-12s -> %d faces" % (target.name, op, cutter.name, len(target.data.polygons)))


def copy(o, name):
    c = o.copy()
    c.data = o.data.copy()
    c.name = name
    bpy.context.scene.collection.objects.link(c)
    return c


# ------------------------------------------------------------------ Сборка кузова
body = shell()
skin_ref = copy(body, "SkinRef")                 # нетронутая оболочка: по ней ложатся стёкла
skin_ref.hide_render = True


def skin_normals():
    """Гладкая нормаль нетронутой оболочки в любой точке (дно не в счёт)."""
    from mathutils.bvhtree import BVHTree
    from mathutils.interpolate import poly_3d_calc
    me = skin_ref.data
    faces = [p for p in me.polygons if me.materials[p.material_index] != MATS["bottom"]]
    tree, at = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in faces]), {}
    for p in faces:
        for i in p.vertices:
            at[i] = at.get(i, Vector()) + p.normal * p.area
    at = {i: n.normalized() for i, n in at.items()}
    def normal(co):
        loc, _, k, _ = tree.find_nearest(co)
        vs = faces[k].vertices
        return sum((at[j] * w for j, w in zip(vs, poly_3d_calc([me.vertices[j].co for j in vs], loc))), Vector()).normalized()
    return normal


skin_normal = skin_normals()


def thicken(o, t=WALL):
    """Толщина стенки внутрь; кромки проёмов получаются сами. Направление — по гладкой оболочке: свои нормали у узких граней
    после разрезов косые, и кромки проёмов изнутри выходили рваными."""
    outer = [v.co.copy() for v in o.data.vertices]
    md = o.modifiers.new("s", "SOLIDIFY")
    md.thickness = t / 1000
    md.offset = -1
    md.use_even_offset = False             # «ровная» толщина на узких клиньях после разрезов даёт иглы
    md.use_quality_normals = True
    md.use_rim = True
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="s")
    vs, n = o.data.vertices, len(outer)
    if len(vs) != 2 * n or any((vs[i].co - q).length > 1e-5 for i, q in enumerate(outer)):
        raise RuntimeError("порядок точек после придания толщины другой: %s" % o.name)
    for i, q in enumerate(outer):
        vs[n + i].co = q - skin_normal(q) * t / 1000

# Колёсные арки. Двери вырезаются из заготовки donor без арок: рельеф, стыки и жёлоб ложатся только на кузов.
donor = copy(body, "Donor")
arches = [rounded(p, lambda x, h: U.ARCH_ROUND if h > 600 else U.ARCH_ROUND if h > 520 else 45 if h > 470 else 0, 8 if FULL else 5)
          for p in (U.ARCH_FRONT, U.ARCH_REAR)]
for p in arches:                                 # только борта: дно между колёсами остаётся
    for sg in (1, -1):
        boolean(body, prism("Arch", [G(x, h, sg * 950) for x, h in p], (1, 0, 0), .25), "DIFFERENCE")


def arch_gap(X, H):
    """Расстояние до кромки ближайшей арки, мм: внутри выреза — меньше нуля."""
    p = arches[0] if X < 2150 else arches[1]
    d, odd, q = 1e9, False, Vector((X, H))
    for a, b in zip(p, p[1:] + p[:1]):
        a, b = Vector(a), Vector(b)
        t = max(0, min(1, (q - a).dot(b - a) / (b - a).length_squared))
        d = min(d, (a.lerp(b, t) - q).length)
        if (a.y > H) != (b.y > H) and X < a.x + (b.x - a.x) * (H - a.y) / (b.y - a.y):
            odd = not odd
    return -d if odd else d


def arch_thin(X, H):
    """На сколько мм стенка у арки тоньше изнутри: над передней — иначе повёрнутое колесо на полном ходу задевало бы её,
    перед задней внизу — то же с прямым колесом."""
    if X > 2150:
        return 24 * max(0, min(1, (X - 2870) / 36, (3060 - X) / 40, (650 - H) / 40))
    d = max(0, arch_gap(X, H))
    return 48 * (1 - max(0, min(1, (d - 145) / 60))) * max(0, min(1, (H - 590) / 40))


# Двери: контуры в плоскости борта
DF, DS, DR = U.DOOR_FRONT, U.DOOR_SIDE, U.DOOR_REAR
front_poly = ([(DF["x0"], DF["h0"])] + U.DOOR_EDGE + [(DF["x1"], DF["h1"])]
              + U.DOOR_LOW)
side_poly = [(DS["x0"], DS["h0"]), (DS["x0"], DS["h1"]), (DS["x1"], DS["h1"]), (DS["x1"], DS["h0"])]
doors = {}


def cut_door(name, outline, axis, depth, side_s):
    """Вырезает дверь из кузова. side_s — с какой стороны (знак S) брать кусок."""
    big = prism(name + "_gap", outline(GAP / 2), axis, depth)
    small = prism(name + "_cut", outline(-GAP / 2), axis, depth)
    piece = copy(donor, name)
    boolean(piece, small, "INTERSECT")
    boolean(donor, big, "DIFFERENCE")
    boolean(body, big, "DIFFERENCE")
    if side_s is not None:                       # призма прошла насквозь: оставить одну сторону
        bm = bmesh.new()
        bm.from_mesh(piece.data)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x * side_s < 0], context="VERTS")
        bm.to_mesh(piece.data)
        bm.free()
    doors[name] = piece
    return piece


def grow(poly, d):
    """Сдвиг контура наружу на d мм (по нормали к рёбрам, для зазора)."""
    m = len(poly)
    out = []
    turn = 1 if sum(poly[k - 1][0] * poly[k][1] - poly[k][0] * poly[k - 1][1] for k in range(m)) > 0 else -1
    for k in range(m):
        p0, p1, p2 = Vector(poly[k - 1]), Vector(poly[k]), Vector(poly[(k + 1) % m])
        n0 = Vector(((p1 - p0).y, -(p1 - p0).x)).normalized() * turn
        n1 = Vector(((p2 - p1).y, -(p2 - p1).x)).normalized() * turn
        nm = (n0 + n1).normalized()
        out.append(tuple(p1 + nm * d / max(.3, nm.dot(n1))))
    return out


def orient(poly):
    a = sum(poly[k - 1][0] * poly[k][1] - poly[k][0] * poly[k - 1][1] for k in range(len(poly)))
    return poly if a < 0 else poly[::-1]


front_poly, side_poly = orient(front_poly), orient(side_poly)
door_r = lambda x, h: 60 if 570 < h < 800 and 600 < x < 730 else 8          # угол над аркой скруглён, остальные острые
# Передние двери: призма поперёк машины на одну сторону (S > 0 — водитель, S < 0 — пассажир).
for name, sgn in (("Door0", 1), ("Door1", -1)):     # призма только на толщину борта: S 0,725…1,125 м
    cut_door(name, lambda d, p=front_poly, s=sgn: [q + Vector((s * .925, 0, 0)) for q in side_outline(grow(p, d), door_r)],
             (1, 0, 0), .20, sgn)
cut_door("Door2", lambda d: [q + Vector((-.95, 0, 0)) for q in side_outline(grow(side_poly, d), 10)], (1, 0, 0), .15, -1)
# Задние двери: общий проём, потом две створки с зазором посередине (контур в плоскости S, H)
def rear_outline(s0, s1, d):
    rp = orient([(s0, DR["h0"]), (s1, DR["h0"]), (s1, DR["h1"]), (s0, DR["h1"])])
    return [G(4300, h, s) for s, h in rounded(grow(rp, d), 12)]
gap = prism("Rear_gap", rear_outline(-DR["s"], DR["s"], GAP / 2), (0, 1, 0), .12)
for name, s0, s1 in (("Door3", GAP / 2, DR["s"]), ("Door4", -DR["s"], -GAP / 2)):
    piece = copy(donor, name)
    boolean(piece, prism(name + "_cut", rear_outline(s0, s1, -GAP / 2), (0, 1, 0), .12), "INTERSECT")
    doors[name] = piece
boolean(body, gap, "DIFFERENCE")
bpy.data.objects.remove(donor)

# Окна: боковые насквозь (одинаковые с двух сторон), передние двери, лобовое, задние. За передней дверью окна нет: там глухая выштамповка.
cutters = []
for x0, x1 in U.WINDOWS:
    cutters.append(prism("Win", side_outline([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)], U.WIN_R), (1, 0, 0), 1.2))
fg = U.FRONT_GLASS
glass_r = lambda x, h: 40 if h < 1600 else 48
door_glass = orient([(fg["lo"], U.WIN_LO), (fg["x1"], U.WIN_LO), (fg["x1"], U.WIN_HI), (fg["hi"], U.WIN_HI)])
cutters.append(prism("WinF", side_outline(door_glass, glass_r), (1, 0, 0), 1.2))
ws = U.WINDSHIELD
wpoly = orient([(-ws["s"], ws["h0"]), (ws["s"], ws["h0"]), (ws["top"], ws["h1"]), (-ws["top"], ws["h1"])])
ws_r = lambda s_, h: ws["r"] if h < 1600 else ws["r1"]
cutters.append(prism("WinW", [G(400, h, s) for s, h in rounded(wpoly, ws_r, 8)], (0, 1, 0), .40))
gr = U.GRILLE
# проём решётки — трапеция: низ шире верха, верхние углы скруглены сильнее (чертёж 3741, фото спереди)
grille_poly = orient(rounded([(-gr["bottom"], gr["h0"]), (-gr["top"], gr["h1"]), (gr["top"], gr["h1"]), (gr["bottom"], gr["h0"])], 50, 5))
cutters.append(prism("WinG", [G(0, h, s) for s, h in grille_poly], (0, 1, 0), .25))
for sg in (1, -1):                               # гнёзда фар: в вырез встаёт круглая чаша («Оснастка»)
    hl, r_, m = U.HEADLAMP, U.HEADLAMP["bowl_r"] + 6, 48 if FULL else 24      # вырез чуть шире чаши: её край мягко ложится на кузов
    cutters.append(prism("WinL", [G(0, hl["bowl_h"] + r_ * math.sin(a), sg * hl["bowl_s"] + r_ * math.cos(a)) for a in (2 * math.pi * k / m for k in range(m))], (0, 1, 0), .20))
rw = U.REAR_WINDOWS
for sg in (1, -1):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    cutters.append(prism("WinR", [G(4300, h, s) for s, h in rounded(p, rw["r"])], (0, 1, 0), .35))
for part in [body] + list(doors.values()):
    for c in cutters:
        boolean(part, c, "DIFFERENCE")

LEFT, RIGHT, REAR_, ROOF = Vector((1, 0, 0)), Vector((-1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


def flat_uv(p, view):
    """Точка Blender → чертёжные мм на виде: борт (X, H), перед и зад (S, H), крыша (X, S)."""
    X, H, S = U.XF + (p.y + U.ZF) * 1000, (p.z - U.YG) * 1000, p.x * 1000
    return Vector((X, H) if view.x else (S, H) if view.y else (X, S))


def flat_dir(d, view):
    return Vector((0, d.x, d.y) if view.x else (d.x, 0, d.y) if view.y else (d.y, d.x, 0)) / 1000


def imprint(bm, faces, poly, view, seen, waste):
    """Впечатывает выпуклый контур в грани: последовательно режет их плоскостями его сторон. Возвращает грани внутри, все затронутые точки — в seen."""
    for k in range(len(poly)):
        a, b = Vector(poly[k - 1]), Vector(poly[k])
        no = flat_dir(Vector(((b - a).y, -(b - a).x)), view).normalized()
        co = flat_dir(a - flat_uv(Vector((0, 0, 0)), view), view)
        geom = list(faces) + list({e for f in faces for e in f.edges}) + list({v for f in faces for v in f.verts})
        cut = bmesh.ops.bisect_plane(bm, geom=geom, dist=5e-5, plane_co=co, plane_no=no)["geom"]
        seen.update(v for v in cut if isinstance(v, bmesh.types.BMVert))
        cut = [f for f in cut if isinstance(f, bmesh.types.BMFace)]
        faces = [f for f in cut if (f.calc_center_median() - co).dot(no) < 0]
        waste += [f for f in cut if (f.calc_center_median() - co).dot(no) >= 0]
    return faces


RIM_IN = 24                                      # ширина завальцовки окна передней двери изнутри, мм


for o in [body] + list(doors.values()):
    bm = bmesh.new()                       # после разрезов: слить совпадающие точки и выродившиеся грани
    bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=.0005)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=.0005)
    k = next((i for i, m in enumerate(o.data.materials) if m == MATS["bottom"]), None)
    if k is not None:                      # дно оболочки: снизу машина открыта
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index == k], context="FACES")
    bm.to_mesh(o.data)
    bm.free()
    if k is not None:
        o.data.materials.pop(index=k)
    if o.name in ("Door0", "Door1"):       # граница завальцовки окна: у переднего края двери места мало, и блик не должен до него доходить
        view = LEFT if o.name == "Door0" else RIGHT
        band = rounded(grow(door_glass, RIM_IN), lambda x, h: glass_r(x, h) + RIM_IN, 6 if FULL else 3)
        band = band if sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(band, band[1:] + band[:1])) > 0 else band[::-1]
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm.normal_update()
        in_ = imprint(bm, [f for f in bm.faces if f.normal.dot(view) > .15], band, view, set(), [])
        bmesh.ops.triangulate(bm, faces=[f for f in in_ if len(f.verts) > 4], ngon_method="BEAUTY")
        bm.to_mesh(o.data)
        bm.free()
    if not os.environ.get("NOTHICK"):
        thicken(o)
for o in list(bpy.data.objects):
    if o.hide_render and o.name != "SkinRef" and not os.environ.get("KEEP"):
        bpy.data.objects.remove(o)

# ------------------------------------------------------------------ Рельеф: зиги крыши, стыки панелей, выштамповки
# Наносится на готовую стенку и только на её наружную сторону: изнутри салона кузов гладкий, проёмы не трогаются.
from mathutils.bvhtree import BVHTree
SKIN = BVHTree.FromObject(skin_ref, bpy.context.evaluated_depsgraph_get())
WALLS = BVHTree.FromPolygons([v.co for v in skin_ref.data.vertices], [p.vertices for p in skin_ref.data.polygons
                             if skin_ref.data.materials[p.material_index] != MATS["bottom"]])      # то же без дна: от стенки до кромки снизу
for o in (body, doors["Door0"], doors["Door1"]):  # у арок стенка тоньше: см. arch_thin
    for v in o.data.vertices:
        X, H = U.XF + (v.co.y + U.ZF) * 1000, (v.co.z - U.YG) * 1000
        if (X < 1500 and H < 1000 or o == body) and arch_thin(X, H):
            _, nor, _, d = SKIN.find_nearest(v.co)
            if d > .045:
                v.co += nor * arch_thin(X, H) / 1000


def zip_ring(bm, faces, waste, outer, inner, view):
    """Меняет изрезанные грани waste между двумя контурами на ровную полосу: точки обоих сшиваются по порядку обхода."""
    def along(p, poly):
        best = (1e9, 0)
        for k, (a, b) in enumerate(zip(poly, poly[1:] + poly[:1])):
            a, b = Vector(a), Vector(b)
            t = max(0, min(1, (p - a).dot(b - a) / (b - a).length_squared))
            best = min(best, ((a.lerp(b, t) - p).length, (k + t) % len(poly)))
        return best
    mat = waste[0].material_index
    ra = {v for f in waste for v in f.verts}
    rb = {v for f in faces for v in f.verts}
    bmesh.ops.delete(bm, geom=waste, context="FACES")
    loops = []
    for vs, poly in ((ra, outer), (rb, inner)):
        q = [(along(flat_uv(v.co, view), poly), v) for v in vs if v.is_valid]
        loops.append(sorted(((t, v) for (d, t), v in q if d < .12), key=lambda e: e[0]))
    A, B = loops
    A, B, m = A + [(len(outer), A[0][1])], B + [(len(inner), B[0][1])], 0
    i = j = 0
    while i < len(A) - 1 or j < len(B) - 1:
        ta = A[i + 1][0] if i < len(A) - 1 else 1e9
        tb = B[j + 1][0] if j < len(B) - 1 else 1e9
        vs = [A[i][1], B[j][1]]
        both = abs(ta - tb) < .02
        if both or tb < ta:
            vs = vs + [B[j + 1][1]]
            j += 1
        if both or ta <= tb and len(vs) == 2:
            vs = vs + [A[i + 1][1]]
            i += 1
        if len(set(vs)) < 3:
            continue
        f = bm.faces.new(vs)
        f.material_index = mat
        f.normal_update()
        if f.normal.dot(view) < 0:
            f.normal_flip()


def stamp(bm, shape, view, levels, shift=None, floor=None):
    """Выштамповка: shape(отступ) — выпуклый контур (мм, против часовой) с одинаковым числом точек, levels — (отступ, глубина)
    от края к середине. shift(точка, глубина) — своё смещение вместо сдвига по нормали. floor — слот дна (стык: тёмная щель)."""
    poly = shape(0)
    lo = [min(q[i] for q in poly) for i in (0, 1)]
    hi = [max(q[i] for q in poly) for i in (0, 1)]
    faces = []
    for f in bm.faces:                           # наружные грани под контуром
        if f.normal.dot(view) < .15:
            continue
        uv = [flat_uv(v.co, view) for v in f.verts]
        if any(max(q[i] for q in uv) < lo[i] or min(q[i] for q in uv) > hi[i] for i in (0, 1)):
            continue
        c = f.calc_center_median()
        loc, nor, _, dist = SKIN.find_nearest(c)
        if dist < .004 and nor.dot(f.normal) > .5:
            faces.append(f)
    seen, waste = set(), []
    faces = imprint(bm, faces, poly, view, seen, waste)
    for (o0, _), (o1, _) in zip([(0, 0)] + list(levels), levels):
        waste = []
        faces = imprint(bm, faces, shape(o1), view, seen, waste)
        if not faces:
            raise RuntimeError("контур мимо кузова: %s" % (poly[0],))
        if len(poly) > 4:                        # стенка скруглённого контура сшивается заново: без лишних резов по углам
            zip_ring(bm, faces, waste, shape(o0), shape(o1), view)
    if floor is not None:
        for f in faces + [f for f in waste if flat_uv(f.calc_center_median(), view).y < lo[1] + 40]:      # и стенки у нижнего конца: иначе они блестят
            if f.is_valid:
                f.material_index = floor
    prof, deep = [(0, 0)] + list(levels), {}
    side = [(Vector(a), Vector((b[1] - a[1], a[0] - b[0])).normalized()) for a, b in zip(poly, poly[1:] + poly[:1]) if (Vector(a) - Vector(b)).length > .5]
    for v in {v for v in seen if v.is_valid}:
        q = flat_uv(v.co, view)
        d = min((a - q).dot(o) for a, o in side)                     # глубина — по расстоянию до контура
        if d > .05:
            deep[v] = T(prof, d)
    old = {v: v.co.copy() for v in deep}
    for v, d in deep.items():
        v.co = shift(old[v], d) if shift else old[v] - SKIN.find_nearest(old[v])[1].lerp(v.normal, .5 if view.z else 0).normalized() * d / 1000


def slot_outline(u0, u1, v0, v1, r0=0, n=3, r1=None):
    """Прямоугольник со скруглением углов: r0 — нижних, r1 — верхних."""
    r1 = r0 if r1 is None else r1
    def shape(d):
        out = []
        for k, (u, v, su, sv, r) in enumerate(((u1, v1, 1, 1, r1), (u0, v1, -1, 1, r1), (u0, v0, -1, -1, r0), (u1, v0, 1, -1, r0))):
            q = max(r - d, .8) if r else 0
            for i in range(n + 1 if r else 1):
                a = math.pi / 2 * (k + i / n)
                out.append((u - su * (d + q) + q * math.cos(a), v - sv * (d + q) + q * math.sin(a)))
        return out
    return shape


def fold_edges(bm):
    """Кромка арок и порогов: вместо среза во всю толщину стенки — отогнутый фланец 13 мм и тёмная щель за ним."""
    bm.normal_update()
    lay, low = {}, []
    for f in bm.faces:
        if len(f.verts) != 4 or f.normal.z > -.02 and abs(f.normal.y) < .3:
            continue
        q = sorted(((WALLS.find_nearest(v.co)[3], k) for k, v in enumerate(f.verts)))
        if q[1][0] > .006 or q[2][0] < .010:
            continue
        X, H = flat_uv(f.calc_center_median(), LEFT)
        to = min((Vector((0, X_ - X, U.AXLE_H - H)) for X_ in (U.XF, U.XR)), key=lambda q_: q_.length)
        arch = abs(arch_gap(X, H)) < 12 and abs(f.normal.x) < .5 and f.normal.dot(to) > 0        # кромка смотрит на колесо, а не в проём двери
        if arch or (H < 690 and f.normal.z < -.8 and not 320 < X < 372):          # под передним углом двери полоска тоньше канавки
            low.append((f, {f.verts[k] for _, k in q[:2]}))
    no = {}
    for f, outer in low:
        for v in f.verts:
            no[v] = no.get(v, Vector()) + f.normal
    mat = next((i for i, m in enumerate(body.data.materials) if m == MATS["mastic"]), 0)
    def level(v, w):                             # v — на наружной кромке, w — напротив на внутренней
        if v not in lay:
            up = -no[v].normalized() * .013
            d = w.co - v.co
            a, b = v.co + d * .21, v.co + d * .93
            lay[v] = [v] + [bm.verts.new(p) for p in (a, a + up, b + up, b)] + [w]
        return lay[v]
    ends = {}
    for f, outer in low:
        i = next(k for k in range(4) if f.verts[k] in outer and f.verts[(k + 1) % 4] in outer) if any(
            f.verts[k] in outer and f.verts[(k + 1) % 4] in outer for k in range(4)) else None
        if i is None:
            continue
        a, b, c, d = (f.verts[(i + k) % 4] for k in range(4))
        A, B = level(a, d), level(b, c)
        base, mid = f.material_index, f.calc_center_median()
        bmesh.ops.delete(bm, geom=[f], context="FACES_ONLY")
        for k in range(5):
            nf = bm.faces.new((A[k], B[k], B[k + 1], A[k + 1]))
            nf.material_index = mat if k else base
            nf.smooth = True
        for v in (a, b):
            ends.setdefault(v, []).append(mid)
    for v, w in ends.items():                    # торцы канавки у дверных проёмов закрыты
        if len(w) == 1:
            q = bm.faces.new(lay[v][1:5])
            q.material_index = mat
            q.normal_update()
            if q.normal.dot(w[0] - v.co) < 0:
                q.normal_flip()


def blacken(bm, o, poly, view):
    """Дно выштамповки внутри контура — чёрное: чашка под ручкой."""
    if MATS["mastic"].name not in o.data.materials:
        o.data.materials.append(MATS["mastic"])
    k = next(i for i, m in enumerate(o.data.materials) if m == MATS["mastic"])
    edge = [(Vector(a), Vector((b[1] - a[1], a[0] - b[0])).normalized()) for a, b in zip(poly, poly[1:] + poly[:1]) if (Vector(a) - Vector(b)).length > .3]
    for f in bm.faces:
        c = f.calc_center_median()
        if c.x * view.x > .8 and SKIN.find_nearest(c)[3] < .045:
            q = flat_uv(c, view)
            if all((a - q).dot(o_) > 0 for a, o_ in edge):
                f.normal_update()
                if f.normal.dot(view) > .02:
                    f.material_index = k


def fuel_half(h, g=0.0):
    """Полуширина ниши горловины на высоте h, мм: верх — полукруг, бока чуть расходятся книзу. g — припуск наружу (кожух)."""
    fu = U.FUEL
    r = fu["w"] / 2
    c = fu["h1"] - r
    return (r + (fu["low"] - fu["w"]) / 2 * (c - h) / (c - fu["h0"]) if h < c else math.sqrt(max(0, r * r - (h - c) ** 2))) + g


def fuel_deep(h, u=0.0, g=0.0):
    """Глубина свода на высоте h и доле u полуширины: полуворонка — от кромки сверху до самого глубокого места у полки."""
    fu = U.FUEL
    t = min(1, max(0, (fu["h1"] - h) / (fu["h1"] - fu["h0"])))
    return (fu["deep"] * t ** .6 + g) * max(0, 1 - abs(u) ** 2.2) ** (1 / 2.2)


FUEL_ARC = 28 if FULL else 18                    # отрезков в полукруге проёма


def fuel_outline(sg):
    """Проём горловины в плоскости борта (X, H) против часовой: дуга и два острых нижних угла."""
    fu = U.FUEL
    r, x_ = fu["w"] / 2, fu["left"] if sg > 0 else fu["right"]
    arc = [(x_ + r * math.cos(math.pi * k / FUEL_ARC), fu["h1"] - r + r * math.sin(math.pi * k / FUEL_ARC)) for k in range(FUEL_ARC + 1)]
    return arc + [(x_ - fu["low"] / 2, fu["h0"]), (x_ + fu["low"] / 2, fu["h0"])]


def fuel_level(sg, deep, g=0.0, n=None):
    """Где свод (с припуском g) глубже deep: контур (X, H) против часовой, снизу — прямая под полкой."""
    fu, n = U.FUEL, n or (12 if FULL else 7)
    x_, top = fu["left"] if sg > 0 else fu["right"], fu["h1"] - (fu["h1"] - fu["h0"]) * ((deep - g) / fu["deep"]) ** (1 / .6)
    side = []
    for k in range(1, n + 1):
        h = top + (fu["h0"] - top) * (k / n) ** 2              # у вершины чаще: контур там круглый
        side.append((fuel_half(h, g) * max(0, 1 - (deep / fuel_deep(h, 0, g)) ** 2.2) ** (1 / 2.2), h))
    side[-1] = (side[-1][0], fu["h0"] - g)
    return [(x_ + w, h) for w, h in side[::-1]] + [(x_, top)] + [(x_ - w, h) for w, h in side]


def cut_through(bm, poly, view, deep):
    """Сквозной вырез выпуклого контура в одной стороне борта: deep = 0 — наружной, WALL — внутренней."""
    lo, hi = [[f_(q[i] for q in poly) for i in (0, 1)] for f_ in (min, max)]
    faces = []
    for f in bm.faces:
        if f.normal.dot(view) * (-1 if deep else 1) < .15:
            continue
        uv = [flat_uv(v.co, view) for v in f.verts]
        c = f.calc_center_median()
        if c.x * view.x > 0 and all(max(q[i] for q in uv) > lo[i] and min(q[i] for q in uv) < hi[i] for i in (0, 1)) \
                and abs(SKIN.find_nearest(c)[3] * 1000 - deep) < 6:
            faces.append(f)
    inside = imprint(bm, faces, poly, view, set(), [])
    if not inside:
        raise RuntimeError("вырез мимо борта: %s" % (poly[0],))
    bmesh.ops.delete(bm, geom=inside, context="FACES")


def door_cups():
    """Круглые углубления под наружными ручками передних и боковой дверей."""
    hd = U.HANDLE
    for dn, view, x_ in (("Door0", LEFT, hd["front"]), ("Door1", RIGHT, hd["front"]), ("Door2", RIGHT, hd["side"])):
        o, m = doors[dn], 24 if FULL else 14
        shape = lambda d: [(x_ - hd["cup"] + (hd["cup_a"] - d) * math.cos(2 * math.pi * k / m), hd["h"] + (hd["cup_b"] - d) * math.sin(2 * math.pi * k / m)) for k in range(m)]
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm.normal_update()
        stamp(bm, shape, view, ((3, 3), (10, 14), (22, 22)) if FULL else ((4, 4), (18, 20)))
        blacken(bm, o, shape(3.5), view)
        bm.normal_update()
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = e.calc_face_angle(9) < math.radians(28)
        bm.to_mesh(o.data)
        bm.free()
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = o
        o.select_set(True)
        if o.data.has_custom_normals:
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
        md = o.modifiers.new("n", "WEIGHTED_NORMAL")
        md.keep_sharp = True
        bpy.ops.object.modifier_apply(modifier="n")


if not os.environ.get("NOTHICK"):
    door_cups()
    if MATS["mastic"].name not in body.data.materials:
        body.data.materials.append(MATS["mastic"])
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.normal_update()
    dark_ = body.data.materials.find(MATS["mastic"].name)
    if MATS["seal"].name not in body.data.materials:
        body.data.materials.append(MATS["seal"])
    seal_ = body.data.materials.find(MATS["seal"].name)      # дно стыков — мастика в щели: матовая чернота без текстуры
    for xr in U.ROOF_RIBS:                       # зиги крыши: ширина 26, глубина 8 мм (фото), от борта до борта
        stamp(bm, slot_outline(xr - 13, xr + 13, -838, 838, 12, 2), ROOF, ((5, 4.5), (10, 8)) if FULL else ((8, 8),))
    for view, xs in ((LEFT, U.SEAMS["left"]), (RIGHT, U.SEAMS["right"])):
        for x_ in xs:                            # стык панелей: канавка 9 мм (фото крыши — видны стыки между окнами), низ не доходит до кромки
            stamp(bm, slot_outline(x_ - 4.5, x_ + 4.5, T(U.BOTTOM, x_) + 14, 1893), view, ((2, 6),), floor=seal_)
        stamp(bm, slot_outline(1259, 1263, 750, 774), view, ((1, 3),), floor=dark_)              # стык полосы над передней аркой
        press = ((8, 2.5), (18, 7.5), (27, 9.5)) if FULL else ((16, 10),)
        stamp(bm, slot_outline(*U.BLIND, 1424, 1846, 80, 6, 62), view, press)          # глухая панель за передней дверью: окна там нет (фото 14–17)
        q0, q1, q2 = U.REAR_QUARTER              # выштамповка заднего угла: задний край завален
        lean = lambda d, f=slot_outline(q0, q1, 1432, 1872, 92, 6, 84): [(u - (q1 - q2) * max(0, (u - q0) / (q1 - q0)) * (v - 1432) / 440, v) for u, v in f(d)]
        stamp(bm, lean, view, press)
        cut_through(bm, fuel_outline(view.x), view, 0)                                 # проём горловины бака: сама ниша — «Горловины баков»
        cut_through(bm, fuel_level(view.x, WALL - 6), view, WALL)                      # и место для её свода во внутренней стенке
    ts, deep_ = U.TAIL_STAMP, U.TAIL_STAMP["deep"]               # ниша фонаря: дно — плоскость поперёк машины, кромки завальцованы, к борту сходит на нет


    def flatten(p, d):
        """d/deep_ — доля пути от нетронутой поверхности до дна. Дно переходит в скруглённый угол кузова мягко, на 7 мм."""
        X, H = flat_uv(p, LEFT)
        a_, b_ = p.y * 1000, G(T(U.REAR_PROFILE, H) - 18 - deep_, 0).y * 1000
        q = p.copy()
        q.y += (min(a_, b_) - max(7 - abs(a_ - b_), 0) ** 2 / 28 - a_) * d / deep_ / 1000
        return q


    def lattice(view, us, vs):
        """Режет наружные грани сеткой u × v: редкие грани гнутого угла не дают излому лечь ровно."""
        def on(f):
            q = [flat_uv(v.co, view) for v in f.verts]
            return f.normal.dot(view) > .15 and all(max(p_[i] for p_ in q) > w[0] and min(p_[i] for p_ in q) < w[-1] for i, w in enumerate((us, vs))) \
                and SKIN.find_nearest(f.calc_center_median())[3] < .004 and SKIN.find_nearest(f.calc_center_median())[1].dot(f.normal) > .5
        for i, w in enumerate((us, vs)):
            for u in w[1:-1]:
                fs = [f for f in bm.faces if on(f)]
                co = flat_dir(Vector((u, 0) if i == 0 else (0, u)) - flat_uv(Vector((0, 0, 0)), view), view)
                bmesh.ops.bisect_plane(bm, geom=fs + list({e for f in fs for e in f.edges}) + list({v for f in fs for v in f.verts}), dist=5e-5,
                                       plane_co=co, plane_no=flat_dir(Vector((1, 0) if i == 0 else (0, 1)), view).normalized())


    for sg in (1, -1):
        s_ = sorted((sg * ts["s0"], sg * ts["s1"]))
        us = [ts["s0"] + (ts["s1"] - ts["s0"]) * k / 14 for k in range(15)] if FULL else [ts["s0"], 858, ts["s1"]]
        lattice(REAR_, sorted(sg * u for u in us), [ts["h0"] + (ts["h1"] - ts["h0"]) * k / (20 if FULL else 1) for k in range(21 if FULL else 2)])
        stamp(bm, slot_outline(s_[0], s_[1], ts["h0"], ts["h1"], 56, 8 if FULL else 3), REAR_,
              [(o, d * deep_) for o, d in (((3, .06), (7, .28), (11, .57), (15.5, .87), (20, 1)) if FULL else ((5, .14), (13, .80), (20, 1)))], flatten)
    fold_edges(bm)
    bm.normal_update()
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:                           # кромки рельефа чёткие, а гнутые панели (капот, скат крыши) остаются мягкими
        a = e.calc_face_angle(9)
        e.smooth = a < math.radians(28) or a < 1.05 and all(WALLS.find_nearest(v.co)[3] < 3e-4 for f in e.link_faces for v in f.verts)
    bm.to_mesh(body.data)
    bm.free()
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    if body.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    md = body.modifiers.new("n", "WEIGHTED_NORMAL")
    md.keep_sharp = True
    bpy.ops.object.modifier_apply(modifier="n")

# ------------------------------------------------------------------ Стёкла: плоский контур, прижатый к нетронутой оболочке
def hit(origin, direction):
    """Точка на наружной поверхности кузова: луч снаружи. Мимо — пробует на 5 мм ниже."""
    d = Vector(direction).normalized()
    for k in range(8):
        loc, nor, _, _ = SKIN.ray_cast(Vector(origin) - Vector((0, 0, .005 * k)), d)
        if loc is not None:
            return loc, nor
    raise RuntimeError("луч мимо кузова из %s" % (tuple(round(q, 3) for q in origin),))


def join(name, lst):
    bpy.ops.object.select_all(action="DESELECT")
    for o in lst:
        o.select_set(True)
    bpy.context.view_layer.objects.active = lst[0]
    if len(lst) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = o.data.name = name
    return o


def glass(name, outline, axis, depth=.35, side=None, inset=.020):
    """Стекло — кусок нетронутой оболочки по контуру окна (точки Blender, призма вдоль axis), утопленный внутрь.
    Так оно повторяет изгиб кузова без граней. side — оставить только этот борт (знак x).
    Слоёв два: прозрачный и поверх него тёмный, который виден только снаружи (изнанка не рисуется) — из машины обзор ясный."""
    g = copy(skin_ref, name)
    g.hide_render = False
    cutter = prism(name + "_c", outline, axis, depth)
    boolean(g, cutter, "INTERSECT")
    bpy.data.objects.remove(cutter)
    bm = bmesh.new()
    bm.from_mesh(g.data)
    if side is not None:
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x * side < 0], context="VERTS")
    bm.normal_update()
    for f in bm.faces:
        if f.normal.dot(SKIN.find_nearest(f.calc_center_median())[1]) < 0:
            f.normal_flip()
    bm.normal_update()
    for v in bm.verts:
        v.co -= v.normal * inset
    bm.to_mesh(g.data)
    g.data.materials.clear()
    g.data.materials.append(MATS["glass"])
    for p in g.data.polygons:
        p.material_index = 0
        p.use_smooth = True
    dark = copy(g, name + "Pane")
    for v in bm.verts:
        v.co += v.normal * .002
    bm.to_mesh(dark.data)
    bm.free()
    dark.data.materials[0] = MATS["pane"]
    for p in dark.data.polygons:
        p.material_index = 0
        p.use_smooth = True
    return join("Glass", [g, dark])


glass_to = {k: [] for k in ["Body"] + list(doors)}
for i, (x0, x1) in enumerate(U.WINDOWS):
    poly = orient([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)])
    for sgn in (1, -1):
        g = glass("Glass", side_outline(grow(poly, 14), U.WIN_R), (1, 0, 0), 1.2, sgn)
        glass_to["Door2" if (i == 0 and sgn < 0) else "Body"].append(g)
for sgn, dn in ((1, "Door0"), (-1, "Door1")):
    glass_to[dn].append(glass("Glass", side_outline(grow(door_glass, 14), glass_r), (1, 0, 0), 1.2, sgn))
glass_to["Body"].append(glass("Glass", [G(400, h, s) for s, h in rounded(grow(wpoly, 14), ws_r, 8)], (0, 1, 0), .40))
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    glass_to[dn].append(glass("Glass", [G(4300, h, s) for s, h in rounded(grow(p, 14), rw["r"])], (0, 1, 0), .35))


# ------------------------------------------------------------------ Оснастка. Точки на кузове — лучом по нетронутой оболочке.
def on_side(X, H, sgn, out=0.0):
    """Точка борта (оси игры) и наружная нормаль. sgn: +1 — левый борт (водитель), −1 — правый."""
    loc, nor = hit(G(X, H, sgn * 1500), (-sgn, 0, 0))
    p = loc + nor * out
    return Vector((p.x, p.z, -p.y)), Vector((nor.x, nor.z, -nor.y))


def on_front(S, H, out=0.0):
    loc, nor = hit(G(-600, H, S), (0, 1, 0))
    p = loc + nor * out
    return Vector((p.x, p.z, -p.y)), Vector((nor.x, nor.z, -nor.y))


def on_rear(S, H, out=0.0):
    loc, nor = hit(G(5200, H, S), (0, -1, 0))
    p = loc + nor * out
    return Vector((p.x, p.z, -p.y)), Vector((nor.x, nor.z, -nor.y))


def on_roof(X, S, out=0.0):
    loc, nor = hit(G(X, 3500, S), (0, 0, -1))
    p = loc + nor * out
    return Vector((p.x, p.z, -p.y)), Vector((nor.x, nor.z, -nor.y))


def plate_box(mat, c, nor, up, w, h, t, b=.003):
    """Брусок на поверхности: центр c, наружу nor, вверх up, ширина w, высота h, толщина t (оси игры)."""
    n = nor.normalized()
    u = (up - n * up.dot(n)).normalized()
    r = u.cross(n)
    corners = []
    for dz in (0, t):
        for du, dr in ((-1, -1), (-1, 1), (1, 1), (1, -1)):
            corners.append(c + n * dz + u * du * h / 2 + r * dr * w / 2)
    mk.loft(mat, [corners[:4], corners[4:]], caps=True, bevel=b)


UP = Vector((0, 1, 0))
FWD = Vector((0, 0, 1))
parts = {k: [] for k in glass_to}            # что к чему прикрепить в конце
parts["Hood"] = []


def emit(name, group):
    parts[group].append(mk.done(name, label="BODY"))


# --- Резиновые уплотнители окон, рамки сдвижных стёкол, форточки
def densify(poly, step=40.0):
    """Замкнутый контур (мм) с точками не реже step: длинные стороны иначе уходят под выпуклый кузов."""
    out = []
    for k in range(len(poly)):
        a, b = Vector(poly[k]), Vector(poly[(k + 1) % len(poly)])
        n = max(1, int((b - a).length / step))
        out += [tuple(a.lerp(b, i / n)) for i in range(n)]
    return out


RUBBER = ((-15, -22), (-15, 0), (-11, 5), (-4, 7), (4, 7), (9, 4), (11, -3)) if FULL else ((-15, -22), (-14, 4), (-4, 7), (7, 6), (11, -3))
THIN = ((-17, -24), (-17, -5), (-13, -1), (-6, 0), (-3, -5)) if FULL else ((-17, -24), (-15, -1), (-4, -3))        # резинка в раме передней двери
RIM = ((-7, -8), (-5, 3), (1, 6), (8, 5), (12, 1), (13, -3)) if FULL else ((-7, -8), (-3, 5), (9, 4), (13, -3))      # отбортовка этой рамы


LIP_IN = ((-4, -14), (-4, 3), (-1, 6), (8, 6), (13, 2), (13, -3)) if FULL else ((-4, -14), (-3, 5), (9, 5), (13, -3))      # губа лобового в салоне: (от проёма, над стенкой)


def gasket(at, poly, step=40.0, prof=RUBBER, k=1.0, mat="seal"):
    """Уплотнитель окна: полоса с профилем prof — (наружу от стекла, над кузовом), мм, в k раз крупнее. at(u, v) — точка и нормаль."""
    q = densify(poly, step)
    fr = [(at(*a), (Vector(b) - Vector(z)).normalized()) for z, a, b in zip(q[-1:] + q[:-1], q, q[1:] + q[:1])]
    turn = 1 if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(q, q[1:] + q[:1])) > 0 else -1
    base = [Vector(at(a[0] + d.y * 5 * turn, a[1] - d.x * 5 * turn)[0]) for a, (_, d) in zip(q, fr)]
    rows = []
    for (p, n), out in zip([f[0] for f in fr], base):
        o = (out - p - n * (out - p).dot(n)).normalized()
        rows.append([p + o * a * k / 1000 + n * b * (k if b > 0 else 1) / 1000 for a, b in prof])
    mk.loft(mat, rows + rows[:1], caps=False, bevel=0)


for i, (x0, x1) in enumerate(U.WINDOWS):
    poly = orient([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)])
    for sg in (1, -1):
        at_ = lambda u, v: on_side(u, v, sg)
        gasket(at_, rounded(grow(poly, 6), U.WIN_R, 6 if FULL else 4), 90 if FULL else 200, RUBBER, .75)
        if i or sg < 0:                          # сдвижное: сзади меньшее стекло в чёрной рамке, перед ним стойка. Слева в середине стекло цельное
            xm = x0 + (x1 - x0) * U.SLIDER
            a_, b_ = [on_side(xm, h_, sg, -.012)[0] for h_ in (U.WIN_LO + 3, U.WIN_HI - 3)]
            n = on_side(xm, 1640, sg)[1]
            mk.loft("seal", [[q + FWD * u + n * w for u, w in ((-.016, -.010), (-.016, .004), (-.003, .006), (0, .001), (.003, .006), (.014, .004), (.014, -.010))] for q in (a_, b_)], bevel=0)
            frame = rounded([(xm + 8, U.WIN_LO + 9), (x1 - 9, U.WIN_LO + 9), (x1 - 9, U.WIN_HI - 9), (xm + 8, U.WIN_HI - 9)], lambda u, v: 60 if u > xm + 50 else 6, 5 if FULL else 3)
            gasket(at_, frame, 120, ((-9, -20), (-9, -9), (3, -7), (6, -20)))
            for h_ in (U.WIN_LO + 4, U.WIN_HI - 4):                  # замок рамки на стойке: выступ снаружи (фото 14, 16)
                c, n = on_side(xm + 22, h_, sg)
                plate_box("seal", c, n, UP, .062, .016, .011, .003)
        emit("Seal", "Door2" if (i == 0 and sg < 0) else "Body")
for sg, dn in ((1, "Door0"), (-1, "Door1")):     # передняя дверь: отбортованная рама в цвет кузова, внутри резинка
    at_ = lambda u, v: on_side(u, v, sg)
    q = rounded(grow(door_glass, 6), glass_r, 6 if FULL else 4)
    gasket(at_, q, 60 if FULL else 120, RIM, 1.0, "paint")
    gasket(at_, q, 60 if FULL else 120, THIN)
    a_, n = on_side(fg["vent"], U.WIN_LO + 2, sg, -.012)                 # стойка форточки: прямая (3741)
    b_, _ = on_side(fg["vent"], U.WIN_HI - 2, sg, -.012)
    mk.tube("seal", [a_, b_], .010, 8)
    lo_, hi_ = fg["lo"], fg["hi"]
    vent = rounded([(lo_ + 22, U.WIN_LO + 14), (fg["vent"] - 14, U.WIN_LO + 14), (fg["vent"] - 14, U.WIN_HI - 14), (hi_ + 10, U.WIN_HI - 14)], 22, 3)
    gasket(at_, vent, 120, ((-6, -20), (-6, -12), (5, -11), (6, -20)))          # рамка форточки
    emit("Seal", dn)
gasket(on_front, rounded(grow(wpoly, 6), ws_r, 10 if FULL else 6), 60 if FULL else 90)
# губа того же уплотнителя изнутри: чёрная лента по краю внутренней стенки
rows, ring_ = [], densify(rounded(wpoly, ws_r, 12 if FULL else 5), 40 if FULL else 190)
edge_ = []
for u, v in ring_:
    q = hit(G(-600, v, u), (0, 1, 0))[0]
    n = skin_normal(q)
    edge_.append((q - n * WALL / 1000, -n))
mid_ = sum((q for q, _ in edge_), Vector()) / len(edge_)
for (a, _), (q, n), (b, _) in zip(edge_[-1:] + edge_[:-1], edge_, edge_[1:] + edge_[:1]):
    o = (b - a).cross(n).normalized()
    o = o if o.dot(q - mid_) > 0 else -o
    rows.append([tuple((lambda p: (p.x, p.z, -p.y))(q + (o * u + n * h) / 1000)) for u, h in LIP_IN])
mk.loft("seal", rows + rows[:1], caps=False, bevel=0)
emit("Seal", "Body")
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    gasket(on_rear, rounded(grow(p, 6), rw["r"], 8 if FULL else 5), 90 if FULL else 200, RUBBER, .9)
    emit("Seal", dn)

# Чёрная резина в зазоре дверей: стоит на торце двери вровень с краской и заходит на обе кромки,
# поэтому линия снаружи тёмная и ровная, а светлой краски торцов не видно.
EDGE = ((-3, -15), (GAP / 2 + .6, -13), (GAP / 2 + .6, .1 if FULL else -.3), (-GAP / 2 - .5, .1 if FULL else -.3))


def belted(poly):
    """Контур с точками на высотах ребра пояса: иначе резинка срезает уступ хордой."""
    out = []
    for a, b in zip(poly, poly[1:] + poly[:1]):
        cut = sorted((h - a[1]) / (b[1] - a[1]) for h in BELT_AT if min(a[1], b[1]) + 1 < h < max(a[1], b[1]) - 1)
        out += [a] + [tuple(Vector(a).lerp(Vector(b), t)) for t in cut]
    return out


for sg, dn in ((1, "Door0"), (-1, "Door1")):
    gasket(lambda u, v: on_side(u, v, sg), belted(rounded(front_poly, door_r, 5 if FULL else 3)), 60 if FULL else 90, EDGE)
    emit("Seal", dn)
gasket(lambda u, v: on_side(u, v, -1), belted(rounded(side_poly, 10, 3)), 60 if FULL else 90, EDGE)
emit("Seal", "Door2")
for s0, s1, dn in ((GAP / 2, DR["s"], "Door3"), (-DR["s"], -GAP / 2, "Door4")):
    gasket(on_rear, belted(rounded(orient([(s0, DR["h0"]), (s1, DR["h0"]), (s1, DR["h1"]), (s0, DR["h1"])]), 12, 3)), 90 if FULL else 130, EDGE)
    emit("Seal", dn)

# --- Помощники оснастки
SIDE = Vector((1, 0, 0))


def basis(n, up=None):
    n = Vector(n).normalized()
    up = Vector(up if up is not None else UP)
    u = (up - n * up.dot(n)).normalized()
    return n, u, u.cross(n)


def pad(mat, c, n, up, w, h, r, levels, seg=None):
    """Накладка со скруглёнными углами: levels — (наружу, отступ края внутрь), м; w вдоль, h вверх, r — радиус угла.
    В potato углы до 12 мм — простая фаска."""
    n, u, t = basis(n, up)
    seg = seg or (4 if FULL else 2 if r > .012 else 1)
    rings_ = []
    for d, ins in levels:
        a, b, q = w / 2 - ins, h / 2 - ins, max(r - ins, .0008)
        pts = []
        for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(seg + 1):
                g = math.pi / 2 * (k + i / seg)
                pts.append(Vector(c) + n * d + t * (sx * (a - q) + q * math.cos(g)) + u * (sy * (b - q) + q * math.sin(g)))
        rings_.append(pts)
    mk.loft(mat, rings_, bevel=0)


def sweep(mat, frames, sec, closed=False, bevel=0):
    """Профиль sec — (наружу, вверх), мм — вдоль пути из (точка, наружу, вверх)."""
    rings_ = [[p + o * a / 1000 + u * b / 1000 for a, b in sec] for p, o, u in frames]
    mk.loft(mat, rings_ + rings_[:1] if closed else rings_, caps=not closed, bevel=bevel)


def dots(mat, points, r=.004, h=.0007):
    """Точечная сварка и заклёпки: полусфера на шесть граней, без дна."""
    for p, n in points:
        b = len(mk.V)
        mk.V.extend(mk.circle(p, n, r, 6) + mk.circle(p + n * h * .75, n, r * .6, 6) + [tuple(p + n * h)])
        for k in range(6):
            j = (k + 1) % 6
            mk.F.append(((b + k, b + j, b + 6 + j, b + 6 + k), mat))
            mk.F.append(((b + 6 + k, b + 6 + j, b + 12), mat))


# --- Край крыши: сплошная губа по периметру вместо открытого жёлоба; спереди она вытянута в козырёк над лобовым (фото 14, 17).
# Верх губы касается крыши, край подвёрнут, снизу полка уходит к стенке над проёмами дверей (верх проёма с зазором — 1897).
GUT = 1907
loop = ring(GUT, n=(16, 20, 24, 10, 10) if FULL else (8, 11, 9, 5, 5))[0]
eave = []
for k, (X, H, S) in enumerate(loop):
    a, b = loop[k - 1], loop[(k + 1) % len(loop)]
    d = G(b[0], GUT, b[2]) - G(a[0], GUT, a[2])
    o = Vector((-d.y, d.x, 0)).normalized()
    p = G(X, GUT, S)
    o = o if o.dot(p - G(2200, GUT, 0)) > 0 else -o
    loc, _ = hit(p + o * .08, -o)
    w = min(1, max(0, (-o.y - .10) / .65))
    w, r = w * w * (3 - 2 * w), min(1, max(0, o.y))
    out, back = 20 + (U.VISOR - 20) * w + 10 * r, 17 + 80 * w + 6 * r             # вылет и начало на крыше, мм
    z0, z1 = [(SKIN.ray_cast(loc - o * q / 1000 + Vector((0, 0, .5)), Vector((0, 0, -1)))[0].z - loc.z) * 1000 for q in (back, back + 6)]
    m0, m1, run_ = (z0 - z1) / 6, -.18 - .25 * (1 - w), out + back
    row = [(-back - 4, z1 - 4)]
    for t in ((0, .2, .4, .6, .8, 1) if FULL else (0, .35, .7, 1)):
        h0_, h1_ = (1 + 2 * t) * (1 - t) ** 2, t * t * (3 - 2 * t)
        row.append((-back + run_ * t, h0_ * (z0 + .4) + h1_ * -1 + run_ * (t * (1 - t) ** 2 * m0 + t * t * (t - 1) * m1)))
    row += [(out + 2, -4), (out + 1, -9), (out - 5, -10), (out - 8, -7), (-4, -7)] if FULL else [(out + 1, -9), (out - 8, -7), (-4, -7)]
    eave.append([Vector((q.x, q.z, -q.y)) for q in (loc + o * u / 1000 + Vector((0, 0, v / 1000)) for u, v in row)])
mk.loft("paint", eave + eave[:1], caps=False, bevel=0)
for sg in (1, -1):                              # шов стойки: отбортовка с точками сварки вдоль края двери от пояса до крыши
    seam = [on_side(U.door_front(h_) - 13, h_, sg) for h_ in range(1366, 1881, 28 if FULL else 128)]
    sweep("paint", [(p, n, FWD) for p, n in seam], ((-2, 8), (2.5, 6), (3.5, 0), (2.5, -7), (-2, -9)) if FULL else ((-2, 8), (3, 4), (3, -6), (-2, -9)))
    if FULL:
        dots("paint", [(p + n * .0032, n) for p, n in seam], .0030, .0008)      # мельче отбортовки: крупные рвут блик на ней в белый пунктир
emit("Gutter", "Body")

# --- Навеска по фото 14–17: чёрный глянец (gloss), пластик с зерном (plastic), блестящий крепёж (shiny), цветные стёкла поверх гранёных отражателей
def mount(name, group):
    """Как emit, но стороны граней ставит сам: у тонких изогнутых накладок Blender путает «наружу», и drop_buried их убирает.
    Замкнутый кусок — по объёму, открытый лист — наружу от машины."""
    root = list(range(len(mk.V)))
    def find(k):
        while root[k] != k:
            root[k] = root[root[k]]
            k = root[k]
        return k
    for f, _ in mk.F:
        for i in f[1:]:
            root[find(i)] = find(f[0])
    acc = {}
    for f, _ in mk.F:
        a = acc.setdefault(find(f[0]), [0.0, Vector(), Vector(), 0.0, {}])
        p = [Vector(mk.V[i]) for i in f]
        no = sum(((q - p[0]).cross(w - p[0]) for q, w in zip(p[1:], p[2:])), Vector()) / 2
        c = sum(p, Vector()) / len(p)
        a[0] += c.dot(no); a[1] += no; a[2] += c * no.length; a[3] += no.length
        for i, j in zip(f, f[1:] + f[:1]):
            a[4][frozenset((i, j))] = a[4].get(frozenset((i, j)), 0) + 1
    flip = set()
    for k, (vol, no, c, area, edges) in acc.items():
        c /= max(area, 1e-12)
        out = FWD if c.z > 1.68 else -FWD if c.z < -2.05 else SIDE * (1 if c.x > 0 else -1)
        if (vol if all(q == 2 for q in edges.values()) else no.dot(out)) < 0:
            flip.add(k)
    mk.F[:] = [(tuple(reversed(f)) if find(f[0]) in flip else f, m) for f, m in mk.F]
    parts[group].append(mk.done(name, label="BODY", fix=False))


def contour4(c4, radii, seg, sub):
    """Контур по четырём углам со своими радиусами; число точек не зависит от размеров: такие контуры сшиваются между собой."""
    arcs = []
    for k in range(4):
        p, a, b = Vector(c4[k]), (Vector(c4[k - 1]) - Vector(c4[k])).normalized(), (Vector(c4[(k + 1) % 4]) - Vector(c4[k])).normalized()
        half = a.angle(b) / 2
        o, e = p + (a + b).normalized() * radii[k] / math.sin(half), radii[k] / math.tan(half)
        va, vb = p + a * e - o, p + b * e - o
        arcs.append([o + va.lerp(vb, i / seg).normalized() * radii[k] for i in range(seg + 1)])
    out = []
    for a, b in zip(arcs, arcs[1:] + arcs[:1]):
        out += a + [a[-1].lerp(b[0], i / sub) for i in range(1, sub)]
    return out


def cogs(mat, c, n, up, w, h, nx, ny, d):
    """Кубическая структура рассеивателя: сетка гранёных пирамидок высотой d."""
    n, u, t = basis(n, up)
    for i in range(nx):
        for j in range(ny):
            q = [Vector(c) + t * w * ((i + a) / nx - .5) + u * h * ((j + b) / ny - .5) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))]
            b = len(mk.V)
            mk.V.extend(q + [sum(q, Vector()) / 4 + n * d])
            mk.F.extend(((b + k, b + (k + 1) % 4, b + 4), mat) for k in range(4))


def star(mat, c, n, up, w, h, k, deep, rough):
    """Вогнутый гранёный отражатель: середина на deep глубже c, края неровные (до rough), лучи разной ширины."""
    import random
    n, u, t = basis(n, up)
    rnd = random.Random(452)
    ang = sorted([2 * math.pi * (i + rnd.uniform(-.3, .3)) / k % (2 * math.pi) for i in range(k)]
                 + [math.atan2(y, x) % (2 * math.pi) for x, y in ((w, h), (-w, h), (-w, -h), (w, -h))])      # углы прямоугольника — тоже лучи
    rim_ = []
    for a in ang:
        x, y = math.cos(a), math.sin(a)
        rim_.append(Vector(c) + (t * x + u * y) * min(w / 2 / max(abs(x), 1e-6), h / 2 / max(abs(y), 1e-6)) - n * rnd.uniform(0, rough))
    for i in range(len(rim_)):                    # у каждой грани свои точки: иначе сглаживание съест лучи
        b = len(mk.V)
        mk.V.extend((rim_[i], rim_[(i + 1) % len(rim_)], Vector(c) - n * deep))
        mk.F.append(((b, b + 1, b + 2), mat))


def tail_shell(mat, at, rows, cap=None, skip=lambda p, q: False):
    """Открытая оболочка по контурам rows — (наружу, [(x, y)...]); at(x, y, d) — точка. cap — материал донышка на последнем контуре."""
    b, m = len(mk.V), len(rows[0][1])
    mk.V.extend(at(x, y, d) for d, r in rows for x, y in r)
    for i in range(m):
        k = (i + 1) % m
        if not skip(rows[0][1][i], rows[0][1][k]):
            mk.F.extend(((b + j * m + i, b + j * m + k, b + (j + 1) * m + k, b + (j + 1) * m + i), mat) for j in range(len(rows) - 1))
    if cap:
        mk.F.append((tuple(range(b + (len(rows) - 1) * m, b + len(rows) * m)), cap))


def tail_frame(a, b, r, peak):
    """Контур рамки фонаря: скруглённый прямоугольник, нижний край мыском на peak — там винт."""
    seg = 5 if FULL else 2
    arc = lambda sx, sy, g: [(sx * (a - r) + r * math.cos(g + math.pi / 2 * i / seg), sy * (b - r) + r * math.sin(g + math.pi / 2 * i / seg)) for i in range(seg + 1)]
    tip = [(q * .012, -b - peak * (1 - .22 * abs(q))) for q in ((-1, -.5, 0, .5, 1) if FULL else (-1, 1))]
    return arc(1, 1, 0) + arc(-1, 1, math.pi / 2) + arc(-1, -1, math.pi) + tip + arc(1, -1, math.pi * 1.5)


def tail_glass(ins, y0, y1):
    """Контур секции стекла фонаря от стыка y0 до торца y1 (м, от середины) с выемками под винты; ins — отступ внутрь."""
    tl, sg = U.TAIL, 1 if y1 > 0 else -1
    a, b, r = (tl["s1"] - tl["s0"]) / 2000 - ins, abs(y1) - ins, tl["r"] / 1000 - ins
    at_, half, deep = (q / 1000 for q in tl["notch"])
    bite = [(q / 5, math.cos(math.pi * q / 10) ** 2) for q in range(-5, 6)] if FULL else ((-.9, 0), (-.42, .72), (0, 1), (.42, .72), (.9, 0))
    seg = 4 if FULL else 2
    side = [(a, abs(y0))] + [(a - deep * k, at_ + half * q) for q, k in bite]
    side += [(a - r + r * math.cos(math.pi / 2 * i / seg), b - r + r * math.sin(math.pi / 2 * i / seg)) for i in range(seg + 1)]
    return [(x, y * sg) for x, y in side + [(-x, y) for x, y in reversed(side)]]


def half_dome(mat, c, n, steps, lo, top, k):
    """Половина круглого рассеивателя выше (top) или ниже прямой линии lo (доля радиуса первого кольца): steps — (наружу, радиус)."""
    n, u, t = basis(n)
    b0 = len(mk.V)                                # не loft: он замкнул бы полукольца плоской стенкой вдоль разреза
    for d, r in steps:
        y = lo * steps[0][1]
        a0, o = (math.asin(y / r), Vector(c)) if abs(y) < r else (0, Vector(c) + u * y)       # вершина мельче отступа линии: сдвинута на линию
        a, b = (a0, math.pi - a0) if top else (math.pi - a0, 2 * math.pi + a0)
        mk.V.extend(o + n * d + (t * math.cos(a + (b - a) * i / k) + u * math.sin(a + (b - a) * i / k)) * r for i in range(k + 1))
    mk.F.extend(((b0 + j * (k + 1) + i, b0 + j * (k + 1) + i + 1, b0 + (j + 1) * (k + 1) + i + 1, b0 + (j + 1) * (k + 1) + i), mat) for j in range(len(steps) - 1) for i in range(k))


def beam(mat, frames, sec, soft_=15):
    """Балка с закрытым профилем sec и скруглёнными торцами (радиус soft_, мм)."""
    m = Vector((sum(q[0] for q in sec), sum(q[1] for q in sec))) / len(sec)
    def ring_(f, k, d):
        return [f[0] + d + f[1] * (m.x + (a - m.x) * k) / 1000 + f[2] * (m.y + (b - m.y) * k) / 1000 for a, b in sec]
    rows = [ring_(f, 1, Vector()) for f in frames]
    for e, i in ((frames[0], frames[1]), (frames[-1], frames[-2])):
        d = (e[0] - i[0]).normalized() * soft_ / 1000
        tip = [ring_(e, k, d * q) for q, k in ((.5, .95), (.87, .80), (1, .5))]
        rows = tip[::-1] + rows if e is frames[0] else rows + tip
    mk.loft(mat, rows, bevel=0)


def number_frame(c, n, w=.530, h=.132):
    """Пустая рамка номера: чёрный пластик, бортик по краю, три поля с прорезями, гладкая полоска снизу. Надписей нет."""
    n, u, t = basis(n)
    pad("plastic", c, n, u, w, h, .010, ((-.004, 0), (.005, 0), (.007, .002)))
    at = lambda x, y, z=.0: Vector(c) + t * x + u * y + n * z
    lo, hi = -h / 2 + .024, h / 2 - .008
    a, b = w / 2 - .008, .010
    outer_, inner_ = (contour4([(-a + d, lo + d), (-a + d, hi - d), (a - d, hi - d), (a - d, lo + d)], [max(.008 - d, .003)] * 4, 3 if FULL else 2, 1) for d in (0, .005))
    rows = [[at(q.x, q.y, z) for q in loop_] for loop_, z in ((outer_, .006), (outer_, .012), (inner_, .012), (inner_, .006))]
    mk.loft("gloss", rows, caps=False, bevel=0)
    third = (a - b) * 2 / 3
    def slot(x, y, dx, dy):                       # прорезь: тёмный прямоугольник чуть выше пластины
        k = len(mk.V)
        mk.V.extend(at(x + p * dx / 2, y + q * dy / 2, .0076) for p, q in ((-1, -1), (1, -1), (1, 1), (-1, 1)))
        mk.F.append(((k, k + 1, k + 2, k + 3), "gloss"))
    import random
    rnd = random.Random(452)
    for x in (-third / 2, third / 2):             # перемычки между полями
        pad("plastic", at(x, (lo + hi) / 2), n, u, .006, hi - lo - .008, .001, ((.006, 0), (.011, 0)), 1)
    nx, ny = (9, 7) if FULL else (6, 4)
    for side_ in (-1, 1):                         # крайние поля: лабиринт коротких прорезей
        for i in range(nx):
            for j in range(ny):
                if rnd.random() < .80:
                    x, y = side_ * third + (i - (nx - 1) / 2) * (third - .022) / nx, (lo + hi) / 2 + (j - (ny - 1) / 2) * (hi - lo - .016) / ny
                    long_ = rnd.random() < .5
                    slot(x, y, *(((third - .022) / nx * 1.05, .0045) if long_ else (.0045, (hi - lo - .016) / ny * 1.05)))
    for x, y, dx, dy in ((-.036, .024, .062, .034), (.036, .024, .062, .034), (-.054, -.020, .018, .038), (-.026, -.020, .022, .038), (.004, -.020, .026, .038),
                         (.036, -.020, .022, .038), (.060, -.020, .012, .038)):
        slot(x, (lo + hi) / 2 + y, dx, dy)
    for q in (-1, 1):
        mk.turned("shiny", at(q * (a - .013), (lo + hi) / 2, .006), n, ((0, .0055), (.0035, .005), (.005, .003)), 10 if FULL else 6, 0)


# --- Перед: фары в круглых чашах, поворотники, накладка над решёткой, знак, решётка, бампер
hl, tn, gr = U.HEADLAMP, U.TURN, U.GRILLE
NR = 48 if FULL else 24
LAMPS = []                                       # (середина, вправо для смотрящего, вверх) фар: по ним ложится картинка отражателя
for sg in (1, -1):
    c = on_front(sg * hl["s"], hl["h"])[0] + FWD * hl["out"] / 1000            # плоскость ободка: выступает из кузова
    R_, rb = hl["r"] / 1000, hl["bowl_r"]
    around = [2 * math.pi * k / NR for k in range(NR)]
    big = lambda r, out: [on_front(sg * hl["bowl_s"] + r * math.cos(a_), hl["bowl_h"] + r * math.sin(a_), out)[0] for a_ in around]
    rows = [big(rb + r, o) for r, o in (((15, -.0004), (9, .0003), (4, 0), (0, -.0012), (-4, -.0042), (-8, -.0095)) if FULL else ((14, -.0004), (6, .0003), (-1, -.0016), (-7, -.0085)))]       # мягкий завал края внутрь
    seat = [c + Vector((math.cos(a_), math.sin(a_), 0)) * (R_ + .012) - FWD * hl["deep"] / 1000 for a_ in around]
    lip = rows[-1]
    for t in ((.12, .28, .46, .64, .82, 1) if FULL else (.2, .5, 1)):          # вогнутая чаша: у края круче, к фаре положе; сдвинута к борту
        rows.append([Vector((*p.lerp(q, t).xy, p.z + (q.z - p.z) * (1 - (1 - t) ** 1.7))) for p, q in zip(lip, seat)])
    mk.loft("paint", rows, caps=False, bevel=0)
    mk.turned("gloss", c, FWD, ((-hl["deep"] / 1000, R_ + .019), (-.018, R_ + .019), (-.008, R_ + .0175), (-.002, R_ + .014), (0, R_ + .009), (-.001, R_ + .004),
                                (-.006, R_ + .001), (-.030, R_ + .001)), NR, 0, caps=False)      # глубокий глянцевый ободок
    LAMPS.append((c, SIDE, UP))
    rows = []                                                                    # отражатель: параболоид с мелкими гранями; рёбра стекла и лампа — на картинке
    for j, k in enumerate((.99, .90, .78, .64, .50, .36, .24, .12, .01) if FULL else (.99, .62, .30, .01)):
        rows.append([c + Vector((math.cos(a_), math.sin(a_), 0)) * R_ * k + FWD * (-.066 + .058 * k * k + (.004 if (i // (NR // 16) + j) % 2 and 0 < j and k > .3 else 0)) for i, a_ in enumerate(around)])
    mk.loft("lampin", rows, caps=False, bevel=0)
    LENS_ = ((-.003, 1.01), (.003, .93), (.008, .78), (.0125, .52), (.0145, .26), (.015, 0))
    skin_ = lambda r: next(b_ + (a_ - b_) * (r / R_ - rb_) / (ra_ - rb_) for (a_, ra_), (b_, rb_) in zip(LENS_, LENS_[1:]) if r / R_ >= rb_)
    mk.turned("clear", c, FWD, [(d, R_ * max(k, .02)) for d, k in LENS_] if FULL else ((-.003, R_), (.005, R_ * .88), (.0125, R_ * .52), (.015, .002)), NR, 0, caps=False)
    if FULL:                                                                     # светлый ободок у края стекла
        mk.turned("reflect", c, FWD, ((-.006, R_ + .0012), (-.0005, R_ + .0005), (-.0015, R_ - .0030), (-.006, R_ - .0035)), NR, 0, caps=False)
    for q in range(-7, 8) if FULL else ():                                       # рифление стекла изнутри: рёбра во всю высоту
        x_ = q * R_ * .115
        half_ = math.sqrt((R_ * .93) ** 2 - x_ * x_)
        mk.tube("clear", [c + Vector((x_, half_ * e, skin_(math.hypot(x_, half_ * e)) - .001)) for e in (-1, -.75, -.4, 0, .4, .75, 1)], .0006, 3)
    mk.bolts("shiny", [c - FWD * .003 + Vector((math.cos(a_), math.sin(a_), 0)) * (R_ + .013) for a_ in ((-1.57 + sg * .25,) if not FULL else (-1.57 + sg * .25, 1.57))], FWD, .0032, .0025)

    p, n = on_front(sg * tn["s"], tn["h"])       # поворотник: смотрит почти прямо вперёд; выдавка кузова, чёрная прокладка, светлое кольцо, сверху оранжевый, снизу прозрачный
    n, u_, t_ = basis(n + FWD * 1.5)
    r_, kt = tn["r"] / 1000, 32 if FULL else 14
    rows = [[on_front(sg * tn["s"] + q * (r_ * 1000 + 17) * math.cos(a_), tn["h"] + q * (r_ * 1000 + 17) * math.sin(a_), o)[0] for a_ in (2 * math.pi * k / kt for k in range(kt))]
            for q, o in ((1.04, -.002), (.97, .002))]
    base = p + n * .008
    rows.append([base + (t_ * math.cos(a_) + u_ * math.sin(a_)) * (r_ + .012) for a_ in (2 * math.pi * k / kt for k in range(kt))])
    mk.loft("paint", rows, bevel=0)
    mk.turned("plastic", base, n, ((-.004, r_ + .010), (.007, r_ + .010), (.010, r_ + .007)), kt, 0)
    mk.turned("shiny", base, n, ((.008, r_ + .006), (.013, r_ + .005), (.015, r_ + .001), (.012, r_ - .002)), kt, 0)
    lens = [(.012, r_), (.034, r_ * .97), (.043, r_ * .88), (.050, r_ * .66), (.053, r_ * .34), (.054, r_ * .004)]
    half_dome("amberl", base, n, lens, -.15, True, kt // 2)
    half_dome("clear", base, n, lens, -.15, False, kt // 2)
    core = [(.013, r_ * .94), (.018, r_ * .90), (.016, r_ * .60), (.030, r_ * .40), (.034, r_ * .34), (.036, r_ * .004)]        # внутри: отражатель и колпачок лампы
    half_dome("amber", base, n, core, -.35, True, 10 if FULL else 7)
    half_dome("reflect", base, n, core, -.35, False, 10 if FULL else 7)
    if FULL:                                     # рифление внутри: дуги поперёк
        for q in (.05, .28, .50, .70):
            half_dome("amberl", base, n, [(.036 - .02 * q * q, r_ * (q + .03)), (.040 - .02 * q * q, r_ * (q + .05)), (.036 - .02 * q * q, r_ * (q + .07))], -.12 if q > .13 else 0, True, 14)
    mk.bolts("shiny", [base + n * .034 + u_ * q * r_ * .80 + t_ * q * sg * r_ * .35 for q in (1, -1)], n, .0038, .004)

# накладка под номер: чёрная глянцевая подложка на четырёх винтах, перед ней крышка в цвет кузова с отогнутым ободком
pl = U.PLATE


def lean(X, H, a):
    """Плоскость, наклонённая верхом назад: точка (вправо, вверх, наружу; м) от середины и нормаль."""
    c, n = Vector(U.game(X, H)), Vector((0, math.sin(a), math.cos(a)))
    return c, n, lambda x, y, z=0: c + SIDE * x + n * z + Vector((0, math.cos(a), -math.sin(a))) * y


s_, h_, y_, x_, a_ = pl["back"]
c, n, at = lean(x_, h_, a_)
pad("gloss", c, n, UP, s_ * 2 / 1000, y_ * 2 / 1000, .028, ((-.050, .003), (-.004, 0), (0, 0), (.0025, .003)))
y_ = (pl["screw"][1] - h_) / 1000 / math.cos(a_)
for q in (1, -1):                                # два винта внизу
    mk.turned("shiny", at(q * pl["screw"][0] / 1000, y_, .002), n, ((-.002, .005), (.003, .004)), 8 if FULL else 6, 0)
c, n, _ = lean(pl["x"], pl["h"], pl["lean"])
pad("paint", c - n * .0045, n, UP, pl["s"] * 2 / 1000, pl["half"] * 2 / 1000, .026, ((-.014, .004), (-.004, .0005), (0, 0), (.0022, .0018), (.0022, .0042), (0, .0072), (0, .020)))

BADGE = True                                     # знак-«птичка»: отдельная накладка, перед публикацией достаточно поставить False
if BADGE:
    at = lambda s_, h_, o=.004: on_front(s_, h_, o)[0]
    KB, e_ = (20, 5) if FULL else (14, 3)
    hb = U.BADGE_H
    ring_ = [at(21 * math.cos(a_), hb + 23 * math.sin(a_)) for a_ in (2 * math.pi * k / KB for k in range(KB))]
    mk.tube("shiny", ring_ + ring_[:2], .0022, e_)
    for sg in (1, -1):
        mk.tube("shiny", [at(sg * 5, hb - 9), at(sg * 26, hb + 9), at(sg * 58, hb + 20), at(sg * 92, hb + 30)], [.0034, .0036, .0026, .0012], e_)
        mk.tube("shiny", [at(sg * 3, hb - 14), at(sg * 12, hb + 10)], .0020, e_)

# решётка: чёрная глянцевая рамка — сверху скруглена, снизу острые углы до бампера, по углам болты
SG, SB = (8, 9) if FULL else (4, 2)
outer4 = [(-gr["bottom"] - 58, gr["h0"] - 29), (-gr["top"] - 32, gr["h1"] + 32), (gr["top"] + 32, gr["h1"] + 32), (gr["bottom"] + 58, gr["h0"] - 29)]
inner4 = [(-gr["low"], gr["h0"] + 4), (-gr["top"], gr["h1"]), (gr["top"], gr["h1"]), (gr["low"], gr["h0"] + 4)]
def loop4(k, out):
    """Контур рамки: k = 0 — наружный край, 1 — внутренний."""
    q4 = [tuple(Vector(a).lerp(Vector(b), k)) for a, b in zip(outer4, inner4)]
    r0, r1 = 7 + (gr["r0"] - 7) * k ** 1.2, 139 + (gr["r1"] - 139) * k
    return [on_front(q.x, q.y, out / 1000)[0] for q in contour4(q4, [r0, r1, r1, r0], SG, SB)]
rows = [loop4(*q) for q in (((0, -3), (0, 5), (.10, 10), (.30, 11), (.42, 7), (.66, 6), (.76, 10), (.92, 10), (1, 5), (1, -70)) if FULL else
                            ((0, -3), (.04, 9), (.32, 10), (.70, 6), (.95, 9), (1, -30), (1, -70)))]
mk.loft("gloss", rows, caps=False, bevel=0)
for sg in (1, -1):
    p, n = on_front(sg * gr["bolt"][0], gr["bolt"][1], .006)
    mk.turned("shiny", p, n, ((0, .0065), (.004, .006), (.006, .003)), 10 if FULL else 6, 0)
# сетка: просечная, мелким ромбом (шаг вверх pitch, полого), лежит в глубине рамки
gd, pitch, SL = [tuple(q) for q in contour4([tuple(Vector(q) + Vector((8 if q[0] > 0 else -8, 6 if q[1] > 800 else -6))) for q in inner4], [gr["r0"], gr["r1"], gr["r1"], gr["r0"]], 5, 1)], 11.5 if FULL else 19, .55
for way in (1, -1):
    for k in range(-60, 61):
        cut_ = []
        for a, b in zip(gd, gd[1:] + gd[:1]):
            fa, fb = (q[1] - 825 - way * SL * q[0] - k * pitch for q in (a, b))
            if (fa < 0) != (fb < 0):
                cut_.append(Vector(a).lerp(Vector(b), fa / (fa - fb)))
        if len(cut_) == 2 and (cut_[0] - cut_[1]).length > 12:
            a, b = cut_
            m = 3 if FULL and (a - b).length > 150 else 2 if (a - b).length > 150 else 1
            if FULL:
                mk.tube("gloss", [on_front(q.x, q.y, -.017 - .0015 * way)[0] for q in (a.lerp(b, i / m) for i in range(m + 1))], .0019, 3)
            else:                                # плоская полоска лицом вперёд: втрое легче прутка
                w_ = Vector((-(b - a).y, (b - a).x)).normalized() * 2.6
                for i in range(m):
                    k_ = len(mk.V)
                    mk.V.extend(on_front(q.x, q.y, -.017 - .0015 * way)[0] for q in (a.lerp(b, i / m) - w_, a.lerp(b, (i + 1) / m) - w_, a.lerp(b, (i + 1) / m) + w_, a.lerp(b, i / m) + w_))
                    mk.F.append(((k_, k_ + 1, k_ + 2, k_ + 3), "gloss"))
# за сеткой: сигнал, светлый бачок, трубки и балка — их смутно видно на фото, дальше радиатор
# в potato теней там нет: светлое горело бы белым, поэтому тусклый алюминий
c = on_front(244, 802, -.055)[0]
mk.turned("reflect" if FULL else "alu", c, FWD, ((-.020, .030), (-.006, .046), (.002, .046), (.004, .036), (.0, .018), (.010, .012), (.012, .003)), 18 if FULL else 10, 0)
c = on_front(-75, 799, -.080)[0]
(mk.soft if FULL else mk.box)("label" if FULL else "alu", tuple(c - Vector((.052, .042, .022))), tuple(c + Vector((.052, .042, .022))), .008)
mk.turned("black", c + UP * .042, UP, ((0, .018), (.014, .018), (.016, .014)), 10, 0)
mk.tube("steel", [on_front(s_, 862 + 6 * math.sin(s_ / 60), -.085)[0] for s_ in (-280, -140, 0, 140, 290)], .007, 6)
mk.tube("steel", [on_front(s_, h_, -.075)[0] for s_, h_ in ((40, 740), (90, 800), (150, 835), (230, 850))], .005, 5)
mk.box("frame", tuple(on_front(-385, 726, -.062)[0]), tuple(on_front(385, 752, -.042)[0] + Vector((0, 0, .004))))


# передний бампер: гладкая глянцевая балка, концы загнуты за углы (вид сверху 3741, фото 14 и 17)
bf = U.BUMPER_F


def bow(s_, S1, bend, x0, dip, x1):
    """Дуга бампера в плане: S → X. До bend — пологая, дальше четверть эллипса до (S1, x1)."""
    s_ = abs(s_)
    if s_ <= bend:
        return x0 + dip * (s_ / bend) ** 2
    q = min(1, (s_ - bend) / (S1 - bend))
    return x0 + dip + (x1 - x0 - dip) * (1 - math.sqrt(1 - q * q))


def bow_frames(svals, H, f, back):
    """Точки дуги с нормалью в плане: back = −1 — задний бампер (X растёт наружу)."""
    out = []
    for k, s_ in enumerate(svals):
        a, b = svals[max(k - 1, 0)], svals[min(k + 1, len(svals) - 1)]
        d = Vector(U.game(f(b), H, b)) - Vector(U.game(f(a), H, a))
        n = Vector((d.z, 0, -d.x)).normalized()
        out.append((Vector(U.game(f(s_), H, s_)), n if n.x * s_ + n.z * back * 300 > 0 else -n, UP))
    return out


def arc_s(S1, bend, n):
    """Точки S по загнутому концу: равномерно по углу, чтобы дуга была гладкой."""
    return [bend + (S1 - bend) * math.sin(math.pi / 2 * k / n) for k in range(n + 1)]


def roll(hb, d, r=20):
    """Профиль балки: полувысота hb, глубина d, верх скруглён сильнее, на лице чуть заметная складка."""
    a = [(r * (math.sin(t) - 1), hb - r + r * math.cos(t)) for t in (math.pi / 2 * k / (5 if FULL else 2) for k in range(6 if FULL else 3))]
    b = [(9 * (math.cos(t) - 1) - 3, -hb + 9 - 9 * math.sin(t)) for t in (math.pi / 2 * k / (3 if FULL else 2) for k in range(4 if FULL else 3))]
    return [(-d, hb)] + a + [(0, -hb * .12)] + b + [(-d, -hb)]


ends_ = arc_s(bf["s"], bf["bend"], 10 if FULL else 6)
flatb = [bf["bend"] * k / (6 if FULL else 3) for k in range(-(6 if FULL else 3) + 1, 6 if FULL else 3)]
sv = [-q for q in reversed(ends_)] + flatb + ends_
f_front = lambda s_: bow(s_, bf["s"], bf["bend"], bf["x0"], bf["dip"], bf["x1"])
hm, hb = (bf["h0"] + bf["h1"]) / 2, (bf["h1"] - bf["h0"]) / 2
beam("gloss", bow_frames(sv, hm, f_front, 1), roll(hb, 34))
for sg in (1, -1):
    p, n, _ = bow_frames([sg * (bf["cap"][0] + q) for q in (-15, 0, 15)], bf["cap"][1], f_front, 1)[1]
    mk.turned("shiny", p - n * .001, n, ((0, .0105), (.0022, .0100), (.0030, .0080), (.0030, .0045), (.0015, .0035)) if FULL else ((0, .0105), (.0030, .0085), (.0015, .0035)), 14 if FULL else 8, 0)     # заглушка
    mk.box("frame", (sg * .43 - .024, U.YG + .600, U.game(142, 0)[2]), (sg * .43 + .024, U.YG + .680, U.game(66, 0)[2]))       # кронштейн к лонжерону, за балкой
nf = U.NUMBER_F                                  # рамка номера: левее середины машины, закрывает низ решётки
p, n, _ = bow_frames([nf["s"] - 20, nf["s"], nf["s"] + 20], nf["h"], f_front, 1)[1]
number_frame(p + n * .003, n)
pad("plastic", p - UP * .035, n, UP, .30, .040, .004, ((-.004, 0), (.010, 0)), 1)
mount("Front", "Body")

# --- Зад: фонари в выштамповках, составной бампер со сцепкой, стоп-сигнал, фиксаторы дверей
tl = U.TAIL
TAILS = []                                       # (середина, к борту, вверх) фонарей: по ним ложится картинка стекла
for sg in (1, -1):
    w_, h_ = (tl["s1"] - tl["s0"]) / 1000, (tl["h1"] - tl["h0"]) / 1000
    n, u_, t_ = basis((sg * math.sin(.20), 0, -math.cos(.20)))                 # фонарь слегка развёрнут к борту
    c = Vector(U.game(4287, (tl["h0"] + tl["h1"]) / 2, sg * (tl["s0"] + tl["s1"]) / 2))
    hole = prism("TailHole", [Vector((q.x, -q.z, q.y)) for q in (c + t_ * a * (w_ / 2 + .001) + u_ * b * (h_ / 2 + .001) for a, b in ((-1, -1), (-1, 1), (1, 1), (1, -1)))], (n.x, -n.z, n.y), .040)
    boolean(body, hole, "DIFFERENCE")             # проём под чашу: дно выштамповки выше её дна
    bpy.data.objects.remove(hole)
    out_ = t_ if t_.x * sg > 0 else -t_           # к борту
    TAILS.append((c, out_, u_))
    at = lambda x, y, d: c + out_ * x + u_ * y + n * d
    lip = lambda d, i: (d, tail_frame(w_ / 2 + .007 - i, h_ / 2 + .007 - i, .018 - i, .010))
    cup = lambda d: (d, tail_frame(w_ / 2 - .0085, h_ / 2 - .003, .008, 0))
    tail_shell("gloss", at, [lip(-.021, 0), lip(.0005, 0), *([lip(.0034, .0008), lip(.0050, .0026), lip(.0050, .0040), lip(.0036, .0056)] if FULL else [lip(.0050, .0030)]),
                             lip(.0028, .0064), cup(.0028), cup(-.012)], "tailin")        # рамка с отогнутым бортом, в ней чаша с картинкой глубины
    y_ = tl["joint"] / 1000
    steps = ((.0028, 0), (.0108, .0004), (.0122, .0009), (.0130, .0022)) if FULL else ((.0028, 0), (.0116, .0004), (.0130, .0018))
    for m, y in (("taila", h_ / 2), ("tailr", -h_ / 2)):
        tail_shell(m, at, [(d, tail_glass(i, math.copysign(y_, y), y)) for d, i in steps], m, lambda p, q: abs(p[1]) == abs(q[1]) == y_)
        k = len(mk.V)                             # ребро на стыке секций: полоска поверх стекла, без боков — они просвечивали бы чёрным
        mk.V.extend(at(q * (w_ / 2 + .0006), math.copysign(y_, y) + v * .0011, d) for v in (-1, 1) for q, d in ((-1, .0028), (-1, .0137), (1, .0137), (1, .0028)))
        mk.F.extend(((k + i, k + i + 1, k + i + 5, k + i + 4), "taila" if y > 0 else "tailm") for i in range(3))
    b = lambda i: [(q * (w_ / 2 - i), v * y_) for q, v in ((1, -1), (1, 1), (-1, 1), (-1, -1))]
    tail_shell("tailm", at, [(d, b(i)) for d, i in steps], "tailm", lambda p, q: p[1] == q[1])
    r_, k = tl["dome"] / 1000, 36 if FULL else 12
    tail_shell("tailm", at, [(.0125 + .0072 * math.cos(q) ** 1.2, [(r_ * math.sin(q) * math.cos(2 * math.pi * i / k), r_ * math.sin(q) * math.sin(2 * math.pi * i / k)) for i in range(k)])
                             for q in ((1.57, 1.35, 1.1, .85, .6, .35, .12) if FULL else (1.57, 1.05, .45))], "tailm")        # круглый отражатель — единственная выпуклая деталь
    a = w_ / 2 - (tl["notch"][2] - 4.4) / 1000
    for i, (x, y) in enumerate([(p * a, q * tl["notch"][0] / 1000) for p in (1, -1) for q in (1, -1)] + [(0, -h_ / 2 - .0070)]):
        k = 14 if FULL else 6
        tail_shell("brass", at, [(d, [(x + r * math.cos(2 * math.pi * q / k), y + r * math.sin(2 * math.pi * q / k)) for q in range(k)])
                                 for d, r in (((.0025, .0031), (.0040, .0031), (.0052, .0024), (.0058, .0010)) if FULL else ((.0025, .0032), (.0052, .0024)))], "brass")
        g = .5 + i * 1.1                          # шлицы смотрят вразнобой
        a_, b_ = Vector((math.cos(g), math.sin(g))), Vector((-math.sin(g), math.cos(g))) * .00045
        tail_shell("gloss", at, [(.0059 if FULL else .0054, [tuple(Vector((x, y)) + a_ * p * .0024 + b_ * q) for p, q in ((-1, -1), (1, -1), (1, 1), (-1, 1))])], "gloss")
    c, n = on_rear(sg * 868, 1263)              # фиксатор открытой двери на углу кузова: ромб с гнездом на двух винтах
    n, u_, t_ = basis(n)
    q_ = [(0, .043), (.012, .034), (.027, .010), (.027, -.010), (.012, -.034), (0, -.043), (-.012, -.034), (-.027, -.010), (-.027, .010), (-.012, .034)]
    mk.loft("gloss", [[c + n * d + t_ * a * k + u_ * b * k for a, b in q_] for d, k in ((-.006, 1), (.006, 1), (.009, .93))], bevel=0)
    mk.turned("gloss", c, n, ((.008, .021), (.022, .019), (.025, .015), (.024, .011), (.010, .009)), 16 if FULL else 10, 0)
    mk.bolts("shiny", [c + n * .008 + u_ * q for q in (.032, -.032)], n, .0048, .003)
br = U.BUMPER_R
ends_ = arc_s(br["s"], 800, 9 if FULL else 5)
f_rear = lambda s_: bow(s_, br["s"], 800, br["x1"], -26, br["x0"])
hm, hb = (br["h0"] + br["h1"]) / 2, (br["h1"] - br["h0"]) / 2
mount("Tail", "Body")
d_, wr, hr = .036, .160, .066                    # окно под красный отражатель: глубина, ширина, высота
q4 = [(-wr / 2, -hr / 2), (-wr / 2, hr / 2), (wr / 2, hr / 2), (wr / 2, -hr / 2)]
eyes = {}
for sg in (1, -1):                              # угловые секции: глянцевая балка за угол с вырезанным окном
    beam("gloss", bow_frames([sg * q for q in [br["corner"], 500, 600, 690] + ends_], hm, f_rear, -1), roll(hb, 42), 5)
    mount("Beam", "Body")
    p, n, _ = bow_frames([sg * q for q in (690, 718, 746)], hm + 1, f_rear, -1)[1]
    n, u_, t_ = basis(n)
    eyes[sg] = p, n, u_, t_
    hole = prism("WinB", [Vector((q.x, -q.z, q.y)) for q in (p + t_ * a + u_ * b for a, b in q4)], (n.x, -n.z, n.y), d_ - .004)
    boolean(parts["Body"][-1], hole, "DIFFERENCE")
    bpy.data.objects.remove(hole)
for sg in (1, -1):                              # отражатель в глубине окна, два болта
    p, n, u_, t_ = eyes[sg]
    lp = lambda d, g_: [p + t_ * q.x + u_ * q.y + n * d for q in contour4([(a - g_ * (1 if a > 0 else -1), b - g_ * (1 if b > 0 else -1)) for a, b in q4], [.004] * 4, 2, 2)]
    mk.loft("gloss", [lp(-.002, -.005), lp(.0035, -.004), lp(.0045, -.001), lp(.002, .0005), lp(-d_ + .006, .001)], caps=False, bevel=0)     # бортик и стенки окна
    pad("gloss", p - n * d_, n, u_, wr, hr, .004, ((0, 0), (.0065, 0)), 1)
    out_ = t_ if t_.x * sg > 0 else -t_                                                                                           # к борту
    q = p + out_ * .024 - n * .020
    pad("gloss", q, n + out_ * .10, UP, .104, hr - .006, .003, ((-.010, 0), (0, 0)), 1)
    pad("redl", q, n + out_ * .10, UP, .106, hr - .003, .004, ((0, 0), (.0045, .0005), (.0055, .002)))
    for s_ in (424, 590):
        p, n, _ = bow_frames([sg * q for q in (s_ - 10, s_, s_ + 10)], hm + 8, f_rear, -1)[1]
        mk.turned("shiny", p - n * .001, n, ((0, .0115), (.0022, .0110), (.0030, .0085), (.0030, .0050), (.0015, .0040)) if FULL else ((0, .0115), (.0030, .0090), (.0015, .0040)), 14 if FULL else 8, 0)
    a, b = br["step"]                           # средняя секция: закрытый короб со скруглёнными краями, чуть выше и ниже угловых
    beam("gloss", [(Vector(U.game(4363, 634, sg * s_)), -FWD, UP) for s_ in (a + 6, (a + b) / 2, b - 6)], roll(62, 58, 16), 6)
    mk.box("frame", (sg * .43 - .026, U.YG + .590, U.game(4322, 0)[2]), (sg * .43 + .026, U.YG + .640, U.game(4200, 0)[2]))        # к лонжерону
    if sg < 0:                                  # петли-проушины под правой секцией (фото 15)
        for s_ in (150, 330):
            pad("gloss", U.game(4318, 566, sg * s_), (0, -1, 0), FWD, .090, .030, .008, ((-.010, 0), (.004, 0)), 2)
            mk.turned("gloss", U.game(4326, 560, sg * (s_ + 22)), SIDE, ((-.006, .012), (.006, .012)), 10 if FULL else 6, 0)
mk.box("frame", (-.46, U.YG + .590, U.game(4330, 0)[2]), (.46, U.YG + .632, U.game(4312, 0)[2]))                                    # поперечина за секциями
for h_ in (607, 667):                           # сцепка: вилка из двух щёк и блестящий шкворень (фото 15 и 16)
    pad("gloss", U.game(4352, h_, 0), UP, FWD, .078, .110, .036, ((-.006, .001), (-.004, 0), (.004, 0), (.006, .001)))
pad("gloss", U.game(4318, 636, 0), -FWD, UP, .120, .118, .006, ((-.010, 0), (.004, 0), (.006, .002)))
mk.turned("shiny", U.game(4378, 590, 0), UP, ((0, .007), (.006, .010), (.084, .010), (.0845, .0145), (.089, .0145), (.0905, .011)), 14 if FULL else 9, 0)
sl = Vector(U.game(4300, 1866, 0))              # верхний стоп-сигнал на кромке крыши, посередине
pad("gloss", sl, -FWD, UP, .232, .030, .006, ((-.015, 0), (.014, 0), (.017, .003)))
cogs("ruby", sl - FWD * .0165, -FWD, UP, .206, .014, 20 if FULL else 9, 2, .003)
pad("redl", sl - FWD * .0165, -FWD, UP, .214, .020, .004, ((0, 0), (.005, .0005), (.0065, .002)))
c = Vector(U.game(4304, 545, 815))              # противотуманный фонарь под левым углом бампера
pad("plastic", c, -FWD, UP, .138, .090, .006, ((-.045, .006), (-.004, 0), (.004, 0)))
star("ruby", c - FWD * .013, -FWD, UP, .126, .078, 20 if FULL else 10, .007, .002)
pad("redl", c, -FWD, UP, .134, .086, .006, ((.003, 0), (.020, .0005), (.0225, .0025)))
mk.bolts("shiny", [c - FWD * .0205 + SIDE * q for q in (.058, -.058)], -FWD, .004, .004)
mk.box("frame", tuple(c + Vector((-.025, .035, .010))), tuple(c + Vector((.025, .075, .016))))
mount("Rear", "Body")


# --- Ручки: накладная чёрная скоба над круглым углублением, у заднего конца замок
def handle(group, sg, x_):
    """x_ — задний конец ручки; углубление под ней — рельеф двери (U.HANDLE)."""
    hd = U.HANDLE
    n = on_side(x_ - hd["w"] / 2, hd["h"], sg)[1]
    n, u_, t_ = basis(n)
    back_ = t_ if t_.z < 0 else -t_
    c = on_side(x_ - hd["w"] / 2, hd["h"], sg)[0]
    w_ = hd["w"] / 1000
    pad("plastic", c + back_ * (w_ / 2 - .022), n, u_, .040, .038, .008, ((-.004, 0), (.026, 0)), 2)                                 # опоры
    pad("plastic", c - back_ * (w_ / 2 - .018), n, u_, .030, .032, .008, ((-.004, 0), (.026, 0)), 2)
    rows = []
    for q, k, d in ((-.5, .55, .021), (-.485, .84, .020), (-.45, .96, .021), (-.25, 1, .024), (0, 1.03, .025), (.25, 1.06, .024), (.46, 1.08, .021), (.49, .96, .020), (.5, .62, .021)):
        p = c + back_ * w_ * q
        rows.append([p + n * (d + o * (.7 if abs(q) == .5 else 1)) + u_ * v * k for o, v in
                     ((0, -.018), (.006, -.0215), (.013, -.0205), (.0175, -.014), (.0185, 0), (.0175, .014), (.013, .0205), (.006, .0215), (0, .018))])
    mk.loft("plastic", rows, bevel=0)
    mk.turned("shiny", c + back_ * (w_ / 2 - .020) + n * .037, n, ((0, .0085), (.0035, .008), (.0045, .005)), 12 if FULL else 8, 0)
    mount("Handle", group)


handle("Door0", 1, U.HANDLE["front"])
handle("Door1", -1, U.HANDLE["front"])
handle("Door2", -1, U.HANDLE["side"])
# левая задняя створка: фонарь заднего хода, подсветка номера ФП-131, под ними рамка номера
def cross_screw(at, x, y, d, r, turn, mat="shiny"):
    """Винт с полукруглой головкой и крестом; at(x, y, d) — точка, d — откуда головка начинается."""
    k = 14 if FULL else 7
    tail_shell(mat, at, [(d + e * r, [(x + q * r * math.cos(2 * math.pi * i / k), y + q * r * math.sin(2 * math.pi * i / k)) for i in range(k)])
                         for e, q in (((0, 1), (.28, 1), (.52, .80), (.62, .45)) if FULL else ((0, 1), (.55, .72)))], mat)
    a, b = .62 * r, .13 * r
    plus = [(b, b), (b, a), (-b, a), (-b, b), (-a, b), (-a, -b), (-b, -b), (-b, -a), (b, -a), (b, -b), (a, -b), (a, b)]
    c_, s_ = math.cos(turn), math.sin(turn)
    tail_shell("gloss", at, [(d + (.62 if FULL else .55) * r + .0003, [(x + p * c_ - q * s_, y + p * s_ + q * c_) for p, q in plus])], "gloss")


def round_box(a, b, r):
    """Контур прямоугольника со скруглёнными углами: полуширина, полувысота, радиус."""
    seg = 6 if FULL else 5
    return [(sx * (a - r) + r * math.cos(math.pi / 2 * (k + i / seg)), sy * (b - r) + r * math.sin(math.pi / 2 * (k + i / seg)))
            for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))) for i in range(seg + 1)]


def reverse_glass(ins, k=1):
    """Контур стекла фонаря заднего хода с выемками под винты; ins — отступ внутрь, м, k — сжатие к середине."""
    rv, seg = U.REVERSE, 6 if FULL else 5
    a, b, r = rv["w"] / 2000 - ins, rv["high"] / 2000 - ins, rv["r"] / 1000 - ins
    half, deep = (q / 1000 for q in rv["notch"])
    bite = [q / 5 for q in range(5)] if FULL else (0, .35, .68)
    side = [(a - deep * math.cos(math.pi * q / 2) ** 2, half * q) for q in bite] + [(a, half)]
    side += [(a - r + r * math.cos(math.pi / 2 * i / seg), b - r + r * math.sin(math.pi / 2 * i / seg)) for i in range(seg + 1)]
    top = side + [(-x, y) for x, y in reversed(side)]        # верхняя половина справа налево; нижняя — она же, повёрнутая
    return [(x * k, y * k) for x, y in top + [(-x, -y) for x, y in top[1:-1]]]


rv = U.REVERSE
c, n = on_rear(rv["s"], rv["h"])
n, u_, t_ = basis(n)
REVERSE_AT = c, t_ if t_.x < 0 else -t_, u_                  # середина, вправо для смотрящего сзади, вверх: по ним ложится картинка
at = lambda x, y, d: REVERSE_AT[0] + REVERSE_AT[1] * x + u_ * y + n * d
a, b, r = rv["w"] / 2000, rv["high"] / 2000, rv["r"] / 1000
box_ = lambda d, g, k=1: (d, [(x * k, y * k) for x, y in round_box(a + g, b + g, r + g)])
tail_shell("seal", at, [box_(d, g) for d, g in (((-.004, .0060), (.0125, .0060), (.0150, .0050), (.0160, .0030), (.0160, .0005)) if FULL else ((-.004, .0060), (.0135, .0060), (.0160, .0036), (.0160, .0005)))])      # резина
tail_shell("satin", at, [box_(.0155, .0014), box_(.0298, .0014), box_(.0304, .0004), box_(.0304, -.0022)])                               # корпус, под кромкой — полочка до отражателя
tail_shell("shiny", at, [box_(.0298, .0018), box_(.0322, .0018), box_(.0322, -.0002), box_(.0306, -.0002)])                                # кромка
for sg in (1, -1):                              # полка под винт в выемке стекла
    bite = [(x * sg, y) for x, y in reverse_glass(.0012) if x > 0 and abs(y) < rv["notch"][0] / 1000 + .0001]
    bite.sort(key=lambda q: q[1])
    tail_shell("satin", at, [(.0306, bite + [((a + .0004) * sg, bite[-1][1]), ((a + .0004) * sg, bite[0][1])])], "satin")
tail_shell("revin", at, [(d, reverse_glass(.0012, k)) for d, k in (((.0308, 1), (.0220, .955), (.0130, .86), (.0085, .70)) if FULL else ((.0308, 1), (.0150, .88), (.0085, .68)))], "revin")
rim = ((.0310, 0), (.0430, .0042), (.0460, .0053), (.0472, .0072)) if FULL else ((.0310, 0), (.0450, .0046), (.0472, .0072))
tail_shell("revg", at, [(d, reverse_glass(i)) for d, i in rim] + [(.0472 + .0028 * (1 - k * k), reverse_glass(.0072, k)) for k in ((.8, .55, .28) if FULL else (.5,))], "revg")
for sg in (1, -1):
    cross_screw(at, sg * (a - rv["notch"][1] / 1000 + .0046), 0, .0308, .0040, .5 + sg * .35)

nl = U.NUMBER_LAMP
c, n = on_rear(nl["s"], nl["h"])
n, u_, t_ = basis(n)
NUMBER_AT = c, t_ if t_.x < 0 else -t_, u_, n
at = lambda x, y, d: NUMBER_AT[0] + NUMBER_AT[1] * x + NUMBER_AT[2] * y + NUMBER_AT[3] * d
a, b, out_ = nl["w"] / 2000, nl["high"] / 2000, nl["out"] / 1000


def stadium(ins):
    """Контур корпуса: две полуокружности, начало справа снизу."""
    seg, r = 12 if FULL else 6, b - ins
    return [(sg * (a - b + r * math.sin(math.pi * i / seg)), -sg * r * math.cos(math.pi * i / seg)) for sg in (1, -1) for i in range(seg + 1)]


tail_shell("satin", at, [(d, stadium(i)) for d, i in (((-.004, -.006), (.0050, -.006), (.0062, -.005), (.0062, .001)) if FULL else ((-.004, -.006), (.0062, -.0056), (.0062, .001)))])      # площадка: повторяет корпус
lo, hi = (q / 1000 for q in nl["lens"])
soft_ = .0075                                             # скругление торца
rows = [(.005, .0004), (lo - .0004, .0004), (lo, .0016), (hi, .0016), (hi + .0004, 0), (out_ - soft_, 0)]
k = 6 if FULL else 3
rows += [(out_ - soft_ * (1 - math.sin(math.pi / 2 * i / k)), soft_ * (1 - math.cos(math.pi / 2 * i / k))) for i in range(1, k + 1)]
m, per = len(stadium(0)), len(rows) + 2
ring_ = [2 * math.pi * (i + .5) / m - math.pi / 2 for i in range(m)]
hole_ = lambda r: [(r * math.cos(g), r * math.sin(g)) for g in ring_]
was = len(mk.F)
tail_shell("satin", at, [(d, stadium(i)) for d, i in rows] + [(out_, hole_(.0074)), (out_ - .0008, hole_(.0068)), (out_ - .0045, hole_(.0066))], "satin")
face = lambda i: math.degrees(math.acos(max(-1, min(1, -stadium(0)[i][1] / b))))          # угол точки от низа
for i in range(m):                                        # снизу между площадкой и крышкой — стекло
    if max(face(i), face((i + 1) % m)) < nl["wrap"] + .5:
        f, _ = mk.F[was + i * per + 2]
        mk.F[was + i * per + 2] = (f, "numg")
mk.loft("gloss", [[at(x, y, d) for x, y in stadium(i)] for d, i in ((lo - .0002, .0014), (lo - .0002, .0085), (hi + .0002, .0085), (hi + .0002, .0014))], bevel=0)      # что видно за стеклом
cross_screw(at, 0, 0, out_ - .0045, .0052, .4)
c, n = on_rear(U.NUMBER_R["s"], U.NUMBER_R["h"])
number_frame(c + n * .008, n)
for group, sg in (("Door3", 1), ("Door4", -1)):    # ответный шар фиксатора
    c, n = on_rear(sg * 664, 1262)
    pad("gloss", c, n, UP, .028, .078, .0138, ((-.004, 0), (.005, 0), (.008, .003)))
    mk.turned("gloss", c, n, ((.006, .011), (.014, .010), (.020, .007), (.026, .006), (.030, .009), (.036, .010), (.041, .007), (.043, .002)), 12 if FULL else 8, 0)
    mk.bolts("shiny", [c + n * .007 + UP * q for q in (.027, -.027)], n, .0048, .003)
    if sg > 0:
        mount("Handle", group)
c, n = on_rear(-62, 1268)                        # правая створка: замок — розетка и торчащий язычок, рядом наклейка со стрелкой
n, u_, t_ = basis(n)
mk.turned("shiny", c, n, ((-.004, .024), (.003, .024), (.006, .020)), 16 if FULL else 10, 0)
mk.turned("gloss", c, n, ((.004, .019), (.014, .017), (.018, .012)), 14 if FULL else 8, 0)
mk.loft("gloss", [[c + n * d + t_ * a * p + u_ * b * q for a, b in ((-1, -.6), (-.6, -1), (.6, -1), (1, -.6), (1, .6), (.6, 1), (-.6, 1), (-1, .6))]
                  for d, p, q in ((.014, .013, .012), (.034, .016, .010), (.058, .020, .009), (.066, .018, .008), (.068, .012, .005))], bevel=0)
mk.turned("shiny", c + n * .067, n, ((0, .0065), (.002, .005)), 8 if FULL else 6, 0)
c, n = on_rear(-140, 1262)
pad("label", c, n, UP, .046, .112, .006, ((-.001, 0), (.0007, 0), (.0010, .0005)))
arrow = [c + n * .0014 + UP * y - SIDE * x for x, y in ((.007, .038), (.007, .015), (.003, -.008), (-.004, -.024))]
ribbon_ = [(p, .0035) for p in arrow]
for (p, a), (q, b) in zip(ribbon_, ribbon_[1:]):
    k = len(mk.V)
    mk.V.extend((p - SIDE * a, p + SIDE * a, q + SIDE * b, q - SIDE * b))
    mk.F.append(((k, k + 1, k + 2, k + 3), "red"))
k = len(mk.V)
mk.V.extend((arrow[-1] + SIDE * .011 + UP * .001, arrow[-1] - SIDE * .009 + UP * .006, arrow[-1] + SIDE * .006 - UP * .020))
mk.F.append(((k, k + 1, k + 2), "red"))
mount("Handle", "Door4")


# --- Петли. Передние и боковая — чёрные пластиковые накладки, разрезанные по щели: половина на двери, половина на кузове. Задние — стальные, в цвет кузова
def edge_x(H):
    """Край передней двери на высоте H, мм."""
    return T(sorted((h, x) for x, h in U.DOOR_EDGE), H)


def pins(kind, sg):
    """Пальцы двух петель двери (верхний, нижний) и ось через них."""
    return [Vector(q) for q in U.hinge_axis(kind, sg)[:3]]


def foot(c):
    """Место пальца на кузове: X и H ближайшей точки, мм."""
    q = SKIN.find_nearest(Vector((c.x, -c.z, c.y)))[0]
    return U.XF + (U.ZF + q.y) * 1000, (q.z - U.YG) * 1000


def cap_form(x0, x1, ridge=0):
    """Форма накладки между скруглённым концом x0 и стыком x1: доля высоты и доля выступа в точке x. ridge — ложбина у стыка."""
    tip = ((0, .62, .30), (4, .82, .68), (11, .95, .92), (24, 1, 1))
    return lambda x: (T([(d, k) for d, k, _ in tip], abs(x - x0)), T([(d, e) for d, _, e in tip], abs(x - x0)) * (1 - ridge * max(0, 1 - abs(x - x1) / 14)))


def cap(sg, H, hh, rise, form, xs, v0=None, v1=None, low=lambda x: -3, nose=None, round_=True, skew=None):
    """Кусок накладки петли на борту по сечениям xs, мм; v0…v1 — полоса по высоте, если не вся. low — высота низа над кузовом.
    nose = (палец, ось, радиус, знак) — конец у стыка завёрнут вокруг пальца цилиндром: знак +1 — вперёд по машине, −1 — назад.
    skew(v, x) — сдвиг точек по X: стык повторяет наклон шва."""
    prof = [(-hh, .40), (-hh + 5, .80), (-hh + 14, 1), (hh - 14, 1), (hh - 5, .80), (hh, .40)]
    if not FULL:
        prof = [q for q in prof if abs(q[0]) != hh - 5]
    lo, hi = -hh if v0 is None else v0, hh if v1 is None else v1
    vs = [lo] + [v for v, _ in prof if lo < v < hi] + [hi]
    if FULL and not round_:                        # рычаг: узкая фаска по краям
        vs = [lo, lo + 1, hi - 1, hi]
    top = lambda v: T(prof, v) * rise - (1 if FULL and not round_ and v in (lo, hi) else 0)
    rows = []
    for x in xs:
        k, e = form(x)
        at = [on_side(x + (skew(v, x) if skew else 0), H + (v if v in (v0, v1) else v * k), sg) for v in vs]
        rows.append([at[0][0] + at[0][1] * low(x) / 1000] + [p + n * max(top(v) * e, low(x) + .5) / 1000 for v, (p, n) in zip(vs, at)] + [at[-1][0] + at[-1][1] * low(x) / 1000])
    if nose:
        c, ax, r, way = nose
        p, n = on_side(*foot(c), sg)
        h0 = (c - p).dot(n) * 1000
        n = (n - ax * n.dot(ax)).normalized()
        t = ax.cross(n).normalized()
        t = (t if t.z > 0 else -t) * way
        end = []
        for a in ((0, 25, 50, 80) if FULL else (0, 40, 78)):
            u, w = r * math.sin(math.radians(a)), r * math.cos(math.radians(a))
            put = lambda v, d: c + (ax * v * (1 - .16 * (u / r) ** 3 if abs(v) == hh else 1) + t * u + n * d) / 1000      # углы накладки скруглены
            end.append([put(lo, -w)] + [put(v, max(1 - w, min(w, top(v) - h0))) for v in vs] + [put(hi, -w)])
        rows = end[::-1] + rows
    mk.loft("plastic", rows, bevel=0)


def tongue(sg, X, H):
    """Язычок замка на двери у верхней петли: в канавке с трёх сторон, два винта."""
    for mat, x_, w, h, r, lv_ in (("gloss", 22, .044, .044, .005, ((.0200, 0), (.0262, 0))), ("plastic", 19, .038, .034, .003, ((.0200, 0), (.0280, 0), (.0290, .001)))):
        p, n = on_side(X + x_, H, sg)
        pad(mat, p, n, UP, w, h, r, lv_, 2)
    for x_, d in ((21, .0285), (56, .0252)):
        p, n = on_side(X + x_, H, sg)
        mk.turned("shiny", p + n * d, n, ((0, .0052), (.002, .0045)), 8 if FULL else 6, 0)


def steps(a, b, n):
    return [a + (b - a) * k / n for k in range(n + 1)]


def knuckles(sg, H, hh, rise, u, r, xd, xb, mid, c, ax, ridge=0):
    """Петля с пальцем у шва. Кузов: накладка от xb и среднее ушко (полувысота mid) вокруг пальца; дверь: накладка от xd и два крайних ушка.
    u — X пальца, r — радиус ушек. Возвращает, чем строить половину двери и половину кузова."""
    m, g = 3 if FULL else 1, 2 if ridge else 1.2
    skew = lambda v, x: -ax.z / ax.y * v * max(0, 1 - max(0, abs(x - u) - r - g) / 40)       # стык — вдоль оси
    fd, fb = cap_form(xd, u, ridge), cap_form(xb, u, ridge)
    ends = lambda x: [x + (24 if x < u else -24) * q for q in ((0, 1 / 6, 11 / 24) if FULL else (0, 11 / 24))]
    def door():
        a = u + r + g
        far = [q for q in ends(xd) + ([xd - 24] if xd - 24 > a + 3 else []) if q > a + 1][::-1]
        cap(sg, H, hh, rise, fd, steps(a, far[0], m)[:-1] + far if far[0] - a > 8 else [a] + far, skew=skew)
        for lo, hi in ((mid + g, hh), (-hh, -mid - g)):
            cap(sg, H, hh, rise, fd, [a], lo if lo > 0 else None, hi if hi < 0 else None, nose=(c, ax, r, 1), skew=skew)
    def shell_():
        a = u - r - g
        far = [q for q in ends(xb) + ([xb + 24] if xb + 24 < a - 3 else []) if q < a - 1]
        cap(sg, H, hh, rise, fb, far + (steps(far[-1], a, m)[1:] if a - far[-1] > 8 else [a]), skew=skew)
        cap(sg, H, hh, rise, fb, [a], -mid, mid, nose=(c, ax, r, -1), skew=skew)
        mk.tube("gloss", [c + ax * q * (mid + 9) / 1000 for q in (-1, 1)], .0035, 8 if FULL else 6)       # палец
    return door, shell_


for sg, dn in ((1, "Door0"), (-1, "Door1")):
    (up_, lo_, ax), (uh, lh) = pins("front", sg), U.HINGE_H["front"]
    ux, lx = foot(up_)[0], foot(lo_)[0]
    X, L = edge_x(uh), edge_x(lh)
    # верхняя: палец далеко впереди шва, к нему от двери идёт рычаг; в кузовной половине для рычага окно
    # Нижний угол стыка скошен вдоль шва: под ним край двери, при повороте он выходит наружу.
    x0, r, arm, slot = X - 79, 7, 16, 19
    fb, fd = cap_form(x0, X, .15), cap_form(X + 78, X, .15)
    skew = lambda v, x: min(0, edge_x(uh + v) - 3 - X) * max(0, 1 - max(0, abs(x - X) - 2) / 46)
    door_low, body_low = knuckles(sg, lh, 45, 26, lx, 8.5, L + 78, L - 69, 15, lo_, ax, .15)
    cap(sg, uh, 45, 26, fd, [X + q for q in ((2, 16, 28, 41, 54, 67, 74, 78) if FULL else (2, 16, 54, 67, 78))], skew=skew)
    cap(sg, uh, 45, 25.6, fb, [ux + 9, ux + 24, ux + 42, X - 6, X + 3], -arm, arm, lambda x: T([(ux, 8), (ux + 24, 7), (X - 6, 5), (X + 3, 2)], x), (up_, ax, r, 1), False)
    tongue(sg, X, uh)
    door_low()
    p, n = on_side(L + 50, lh, sg)
    mk.turned("shiny", p + n * .0252, n, ((0, .0052), (.002, .0045)), 8 if FULL else 6, 0)
    mount("Hinge", dn)
    front = ux - r - 2.2
    cap(sg, uh, 45, 26, fb, [x0, x0 + 2, front] if FULL else [x0, front])
    for lo, hi in ((slot, None), (None, -slot)):
        cap(sg, uh, 45, 26, fb, [front, x0 + 11, x0 + 24, X - 32, X - 15, X - 1] if FULL else [front, x0 + 24, X - 15, X - 1], lo, hi, skew=skew)
    cap(sg, uh, 45, 26, lambda x: (1, .1), [front, ux + 20, X - 1], -slot, slot, skew=skew)      # дно окна
    mk.tube("gloss", [up_ + ax * q for q in (-.022, .022)], .0035, 8 if FULL else 6)      # палец
    body_low()
    p, n = on_side(L - 34, lh, sg)
    mk.turned("shiny", p + n * .0252, n, ((0, .0080), (.0025, .0070)), 8 if FULL else 6, 0)
    mount("Hinge", "Body")
up_, lo_, ax = pins("side", -1)
side_ = [knuckles(-1, h_, 43, 31, foot(c)[0], 8, DS["x0"] + 36, DS["x0"] - 44, 13, c, ax) for h_, c in zip(U.HINGE_H["side"], (up_, lo_))]
for door_, _ in side_:                              # боковая дверь: компактный колпак поперёк щели
    door_()
mount("Hinge", "Door2")
for (_, body_), h_ in zip(side_, U.HINGE_H["side"]):
    body_()
    p, n = on_side(foot(up_)[0] - 2, h_, -1)
    mk.turned("shiny", p + n * .0300, n, ((0, .0055), (.0025, .0045)), 8 if FULL else 6, 0)
mount("Hinge", "Body")


def leaf_hinge(sg, h_, pin, ax, group):
    """Половина задней петли: group = Body — ушки с пальцем на кузове, иначе — широкая карта на створке с ушком вокруг того же пальца."""
    c, n = on_rear(sg * (DR["s"] + 22 if group == "Body" else DR["s"] - 40), h_)
    n, u_, t_ = basis(n)
    a = SIDE * sg                                  # от створки к кузову
    a = (a - n * a.dot(n)).normalized()
    if group == "Body":
        pad("paint", c + a * .017, n, u_, .036, .074, .006, ((-.006, 0), (.009, 0), (.011, .002)))
        for q in (-.024, .024):                    # два ушка, между ними ушко створки
            pad("paint", pin - n * .020 + ax * q, n, ax, .026, .022, .004, ((.004, 0), (.024, .001), (.029, .006)), 2 if FULL else 1)
        mk.tube("paint", [pin + ax * q for q in (-.042, .042)], .0060, 10 if FULL else 6)
        mk.turned("paint", pin + ax * .040, ax, ((0, .009), (.004, .009), (.006, .006)) if FULL else ((0, .009), (.005, .008)), 8 if FULL else 6, 0)
        mk.bolts("paint", [c + a * .022 + n * .010 + u_ * q for q in (-.022, .022)], n, .006, .004)
    else:
        pad("paint", c, n, u_, .076, .078, .005, ((-.004, 0), (.013, 0), (.015, .002)))
        o_, w = (n - ax * n.dot(ax)).normalized(), .0115
        k_ = 8 if FULL else 5
        e_ = ax.cross(o_) if ax.cross(o_).dot(a) > 0 else -ax.cross(o_)
        far = pin - e_ * .036
        ring_ = [far + o_ * .0070] + [pin + (o_ * math.cos(math.pi * q / k_) + e_ * math.sin(math.pi * q / k_)) * .0070 for q in range(k_ + 1)] + [far - o_ * .0130, far - e_ * .004 - o_ * .0130]
        mk.loft("paint", [[p + ax * q for p in ring_] for q in (-w, w)], bevel=0)      # ушко вокруг пальца
        for q in (-.012, .012):                    # рёбра карты
            pad("paint", c + a * (.004 + q), n, u_, .006, .074, .002, ((.013, 0), (.018, .001)), 1)
        for q in (-.021, .021):                    # утопленные головки под шестигранник
            mk.turned("paint", c - a * .023 + u_ * q, n, ((.014, .010), (.018, .0095), (.018, .006), (.0150, .0055)), 12 if FULL else 8, 0, caps=False)
            mk.turned("gloss", c - a * .023 + u_ * q, n, ((.0150, .0055), (.0152, .001)), 6, 0)


for sg, dn in ((1, "Door3"), (-1, "Door4")):
    up_, lo_, ax = pins("rear", sg)
    for group in (dn, "Body"):
        for h_, c in zip(U.HINGE_H["rear"], (up_, lo_)):
            leaf_hinge(sg, h_, c, ax, group)
        mount("Hinge", group)

# --- Борта: жалюзи, габаритные фонари
lv = U.LOUVRES
for k in range(lv["n"]):                           # жалюзи справа под глухой панелью: штампованные козырьки
    h_ = lv["top"] - k * lv["pitch"]
    a, n = on_side(lv["x"] - lv["w"] / 2, h_, -1)
    b, _ = on_side(lv["x"] + lv["w"] / 2, h_, -1)
    sec = ((-.002, .010), (.005, .008), (.010, .003), (.0115, -.003), (.0095, -.0075), (.006, -.0085), (-.002, -.0070)) if FULL else ((-.002, .010), (.007, .006), (.0115, -.003), (.007, -.0085), (-.002, -.0070))
    mk.loft("paint", [[p + n * (o * e if o > 0 else o) + UP * q * f for o, q in sec]
                      for p, e, f in ((a, .15, .45), (a.lerp(b, .03), .7, .85), (a.lerp(b, .09), 1, 1), (a.lerp(b, .91), 1, 1), (a.lerp(b, .97), .7, .85), (b, .15, .45))
                      if FULL or e not in (.7,)], bevel=0)
    pad("gloss", a.lerp(b, .5) - UP * .0100, n, UP, lv["w"] / 1000 * .80, .005, .002, ((-.002, 0), (.0010, 0)), 1)                       # щель под козырьком
mount("Vent", "Body")
for sg in (1, -1):                                 # габариты: оранжевая полусфера с рёбрами на светлом основании, под жёлобом
    c, n = on_side(*U.ROOF_LIGHT, sg)
    n, u_, t_ = basis(n + SIDE * sg)
    k_ = 28 if FULL else 12
    mk.turned("shiny", c, n, ((-.010, .033), (.004, .033), (.006, .030)), k_, 0)
    mk.turned("amberl", c, n, ((.005, .0315), (.011, .031), (.013, .027)), k_, 0, caps=False)
    rows = []
    for d, r_ in ((.011, .0270), (.026, .0260), (.036, .0225), (.043, .0150), (.046, .0040)) if FULL else ((.011, .0270), (.029, .0255), (.041, .0170), (.046, .0040)):
        rows.append([c + n * d + (t_ * math.cos(2 * math.pi * i / k_) + u_ * math.sin(2 * math.pi * i / k_)) * r_ * (1 if i % 2 else .945) for i in range(k_)])
    mk.loft("amberl", rows, bevel=0)
    mk.turned("amber", c, n, ((.006, .028), (.010, .022), (.012, .012), (.030, .011), (.034, .006)), 12 if FULL else 8, 0)
mount("Lights", "Body")

# --- Зеркала: корпус со скруглёнными углами на двухколенном кронштейне. Площадка — на двери у нижнего переднего угла окна (фото 14 и 17),
# поэтому зеркало — часть двери: открывается и снимается вместе с ней
mr = U.MIRROR
for sg, dn in ((1, "Door0"), (-1, "Door1")):
    base, n = on_side(mr["pad"][0], mr["pad"][1], sg)
    n, u_, t_ = basis(n)
    back_ = t_ if t_.z < 0 else -t_
    pad("plastic", base, n, u_, .066, .064, .005, ((-.004, 0), (.007, 0), (.009, .002)))
    mk.bolts("shiny", [base - back_ * .022 + n * .008 + u_ * q for q in (-.018, .018)], n, .006, .004)
    pole = base + back_ * .014 + n * .028          # стойка: вертикальный цилиндр, в нём первое колено
    pad("plastic", base + back_ * .014, n, u_, .026, .056, .004, ((.004, 0), (.030, .002)), 2)
    mk.turned("plastic", pole - UP * .032, UP, ((0, .013), (.002, .0155), (.062, .0155), (.064, .013)), 14 if FULL else 9, 0)
    face = Vector((-sg * .22, -.03, -1)).normalized()                                                              # зеркало смотрит на водителя
    head = Vector(U.game(mr["head"][0], mr["head"][1], sg * mr["head"][2]))
    fn, fu_, ft = basis(face)
    inn = ft if ft.x * sg < 0 else -ft             # к машине
    joint = head + inn * (mr["w"] / 2000 - .004) - fu_ * .062 - face * .020
    a, b = pole + UP * .028, joint + inn * .024
    mid = a.lerp(b, .5) + UP * .010
    for q, e, r_ in ((a, mid, .019), (mid, b, .016)):       # плоская рычажная штанга из двух колен
        d = (e - q).normalized()
        nn = (n + FWD).normalized()                # широкой стороной вперёд-наружу
        s_ = d.cross(nn).normalized()
        mk.loft("plastic", [[p + s_ * x_ * r_ + nn * y_ * .009 for x_, y_ in ((-1.25, -.6), (-.9, -1), (.9, -1), (1.25, -.6), (1.25, .6), (.9, 1), (-.9, 1), (-1.25, .6))]
                            for p in (q - d * .006, e + d * .006)], bevel=0)
    mk.turned("plastic", mid - n * .010, n, ((0, .012), (.002, .014), (.018, .014), (.020, .012)), 12 if FULL else 8, 0)
    mk.turned("plastic", joint + inn * .036, -inn, ((0, .014), (.004, .020), (.034, .026), (.046, .027)), 16 if FULL else 9, 0)       # шарнир у корпуса
    w_, h_, first = mr["w"] / 1000, mr["h"] / 1000, len(mk.V)
    pad("plastic", head, face, UP, w_, h_, .060, ((-.068, .054), (-.066, .044), (-.061, .030), (-.050, .016), (-.034, .007), (-.014, .001), (.004, 0), (.010, .0015), (.012, .005), (.011, .009), (.006, .011))
        if FULL else ((-.068, .052), (-.060, .028), (-.034, .007), (-.010, 0), (.009, .001), (.012, .005), (.006, .010)), 7 if FULL else 3)
    pad("mirror", head + face * .0062, face, UP, w_ - .021, h_ - .021, .050, ((0, 0), (.0010, .0006)), 7 if FULL else 3)
    for k in range(first, len(mk.V)):              # бока корпуса выпуклые: кверху и книзу он уже
        q = Vector(mk.V[k]) - head
        y = q.dot(fu_) / (h_ / 2)
        mk.V[k] = tuple(Vector(mk.V[k]) - ft * q.dot(ft) * (.17 if y < 0 else .11) * y * y)
    mount("Mirror", dn)

# --- Дворники: оси под краем стекла, крупные поводки сходятся к середине, щётки внахлёст (фото 14 и 17)
for sg in (1, -1):
    lift = 0 if sg < 0 else 16                     # левая щётка лежит чуть выше правой: посередине они расходятся
    piv, n = on_front(sg * 480, 1400)
    n, u_, t_ = basis(n)
    mk.turned("shiny", piv, n, ((-.004, .015), (.006, .014), (.008, .010)), 12 if FULL else 8, 0)
    mk.turned("plastic", piv, n, ((.004, .016), (.014, .020), (.032, .019), (.038, .012)), 14 if FULL else 9, 0)
    mid, nm = on_front(sg * 146, 1503 + lift, .030)
    way_ = (mid - piv).normalized()
    knee = piv + way_ * .085 + n * .030
    side_ = way_.cross(n).normalized()
    mk.loft("plastic", [[p + side_ * a * w_ + n * b * t for a, b in ((-1, -1), (-1, .5), (-.6, 1), (.6, 1), (1, .5), (1, -1))]                            # колпак поводка
                        for p, w_, t in ((piv - way_ * .014 + n * .024, .014, .010), (piv + n * .026, .020, .015), (piv + way_ * .045 + n * .029, .017, .013), (knee, .014, .011))], bevel=0)
    mk.loft("gloss", [[p + side_ * a * w_ + nm * b * t for a, b in ((-1, -1), (-1, .4), (-.5, 1), (.5, 1), (1, .4), (1, -1))]                              # штанга
                      for p, w_, t in ((knee - way_ * .012, .0115, .008), (knee.lerp(mid, .5) + nm * .004, .0095, .0060), (mid - way_ * .03, .0080, .0045), (mid, .0065, .004))], bevel=0)
    line = lambda k: (sg * (300 - 330 * k), 1470 + 58 * k + lift)                                                                                          # щётка: от наружного конца к середине
    blade = [on_front(*line(k), .009)[0] for k in (0, .125, .25, .375, .5, .625, .75, .875, 1)]
    nb = [on_front(*line(k / 8))[1] for k in range(9)]
    up_ = (blade[-1] - blade[0]).normalized()
    sweep("rubber", [(p, q, q.cross(up_).normalized()) for p, q in zip(blade, nb)], [(4, 3), (4, -3), (-1, -3), (-7, 0), (-1, 3)])
    q = lambda k, o: on_front(*line(k), .009 + o)[0]
    mk.tube("gloss", [q(.18, .006), q(.30, .013), q(.46, .018), q(.54, .018), q(.70, .013), q(.82, .006)], [.0045, .0060, .0072, .0072, .0060, .0045], 6 if FULL else 5)     # коромысла
    for a, b in ((.03, .33), (.67, .97)):
        mk.tube("gloss", [q(a, .003), q((a + b) / 2, .009), q(b, .003)], [.0032, .0048, .0032], 5 if FULL else 4)
    mk.turned("plastic", mid - nm * .012, nm, ((0, .009), (.016, .009), (.018, .006)), 10 if FULL else 7, 0)
mount("Wipers", "Body")


# ------------------------------------------------------------------ Салон: пол, кожухи колёс, лавка, кожух мотора, кабина
# Детали салона собираются открытыми листами с заданной стороной (изнанка у стен и пола не видна и не строится),
# поэтому объект сдаётся с fix=False: нормали здесь уже верные.
FY, IX, PZ, BZ, DY = U.FLOOR_Y, U.INNER_X - .004, U.PARTITION_Z, U.BACK_IN_Z, U.CAB_DY
RZ = U.game(U.XR, 0)[2]
W0 = WALL / 1000
XV, YV = Vector((1, 0, 0)), Vector((0, 1, 0))


def bx(mat, a, b_, r=0.0):
    """Брусок по двум любым углам (оси игры); r — скругление рёбер."""
    lo = tuple(min(p, q) for p, q in zip(a, b_))
    hi = tuple(max(p, q) for p, q in zip(a, b_))
    (mk.soft(mat, lo, hi, r) if r else mk.box(mat, lo, hi))


def grid(mat, rows, out, closed=False):
    """Лист по рядам точек; лицом туда, куда в сумме смотрит out (вектор или свой для каждого ряда)."""
    b, n = len(mk.V), len(rows[0])
    mk.V.extend(tuple(q) for r in rows for q in r)
    fs = [(b + i * n + k, b + i * n + (k + 1) % n, b + (i + 1) * n + (k + 1) % n, b + (i + 1) * n + k)
          for i in range(len(rows) - 1) for k in range(n if closed else n - 1)]
    s = 0.0
    for i, f in enumerate(fs):
        p = [Vector(mk.V[q]) for q in f]
        s += (p[2] - p[0]).cross(p[3] - p[1]).dot(out[i // (n if closed else n - 1)] if isinstance(out, list) else out)
    mk.F.extend((f if s > 0 else f[::-1], mat) for f in fs)


def poly(mat, loops, out):
    """Плоский лист: наружный контур и вырезы."""
    from mathutils.geometry import tessellate_polygon
    pts = [Vector(q) for r in loops for q in r]
    b = len(mk.V)
    mk.V.extend(tuple(q) for q in pts)
    for t in tessellate_polygon([[Vector(q) for q in r] for r in loops]):
        p = [pts[q] for q in t]
        f = tuple(b + q for q in t)
        mk.F.append((f if (p[1] - p[0]).cross(p[2] - p[0]).dot(out) > 0 else f[::-1], mat))


def slab(mat, a, b, skip=""):
    """Брусок без фасок; skip — невидимые грани: x X y Y z Z (заглавная — сторона +)."""
    lo, hi = [min(p) for p in zip(a, b)], [max(p) for p in zip(a, b)]
    for ax in range(3):
        for sd, nm in ((0, "xyz"[ax]), (1, "XYZ"[ax])):
            if nm in skip:
                continue
            u, v = [q for q in range(3) if q != ax]
            pts = []
            for du, dv in ((0, 0), (1, 0), (1, 1), (0, 1)):
                p = [0, 0, 0]
                p[ax], p[u], p[v] = (hi if sd else lo)[ax], (hi if du else lo)[u], (hi if dv else lo)[v]
                pts.append(p)
            n = Vector((0, 0, 0))
            n[ax] = 1 if sd else -1
            poly(mat, [pts], n)


def bead(mat, path, n, w, h, closed=False):
    """Выштамповка, планка или рант: трапеция шириной w, высотой h вдоль пути по поверхности с нормалью n."""
    p = [Vector(q) for q in path]
    m = len(p)
    rows = []
    for i, q in enumerate(p):
        a, c = (p[i - 1], p[(i + 1) % m]) if closed else (p[max(i - 1, 0)], p[min(i + 1, m - 1)])
        nn = n[i] if isinstance(n, list) else n
        s = (c - a).cross(nn).normalized()
        rows.append([q - s * w / 2 - nn * .001, q - s * w * .3 + nn * h, q + s * w * .3 + nn * h, q + s * w / 2 - nn * .001])
    if not closed:                                 # торцы
        nl = n if isinstance(n, list) else [n] * m
        rows = [[rows[0][0]] * 2 + [rows[0][3]] * 2] + rows + [[rows[-1][0]] * 2 + [rows[-1][3]] * 2]
        n = [nl[0]] + nl + [nl[-1]]
    grid(mat, rows + ([rows[0]] if closed else []), n)


def pipe(mat, path, r, n):
    """Гнутая труба без перекручивания на крутых гибах (у mk.tube начало сечения там перескакивает)."""
    p = [Vector(q) for q in path]
    rings, u = [], None
    for i, q in enumerate(p):
        a = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
        u = (a.orthogonal() if u is None else u - a * u.dot(a)).normalized()
        w = a.cross(u)
        rings.append([tuple(q + (u * math.cos(t) + w * math.sin(t)) * r) for t in (2 * math.pi * k / n for k in range(n))])
    mk.loft(mat, rings, bevel=0)


def screws(mat, pts, n, r=.007, h=.003):
    """Головки саморезов и кнопок: низкий шестигранный колпачок."""
    if FULL:
        for q in pts:
            c = mk.circle(Vector(q), n, r, 6)
            b = len(mk.V)
            mk.V.extend(c + [tuple(Vector(q) + n * h)])
            mk.F.extend(((b + k, b + (k + 1) % 6, b + 6), mat) for k in range(6))


def vinyl_screws(pts, n):
    """Блестящие винты обивки с шайбами."""
    k = 10 if FULL else 6
    for q in pts:
        q, b = Vector(q), len(mk.V)
        if not FULL:                               # простой колпачок
            mk.V.extend(mk.circle(q, n, .0110, k) + [tuple(q + n * .0045)])
            mk.F.extend(((b + j, b + (j + 1) % k, b + k), "bright") for j in range(k))
            continue
        for r, h in ((.0105, 0), (.0095, .0018), (.0062, .0022), (.0050, .0050)):
            mk.V.extend(mk.circle(q + n * h, n, r, k))
        m = (len(mk.V) - b) // k
        mk.F.extend(((b + i * k + j, b + i * k + (j + 1) % k, b + (i + 1) * k + (j + 1) % k, b + (i + 1) * k + j), "bright") for i in range(m - 1) for j in range(k))
        mk.F.append((tuple(range(b + (m - 1) * k, b + m * k)), "bright"))


def rrect(x0, x1, y0, y1, r, d=0.0):
    """Скруглённый прямоугольник, раздвинутый на d; одинаковое число точек при любом d."""
    n, r = (8 if FULL else 4), r + d
    cs = ((x1 + d - r, y1 + d - r, 0), (x0 - d + r, y1 + d - r, 90), (x0 - d + r, y0 - d + r, 180), (x1 + d - r, y0 - d + r, 270))
    return [(cx + r * math.cos(math.radians(a + 90 * k / n)), cy + r * math.sin(math.radians(a + 90 * k / n))) for cx, cy, a in cs for k in range(n + 1)]


def ribbon(mat, path, side, w, t):
    """Замкнутая лента (ремень): ширина w вдоль side, толщина t."""
    p, sec = [Vector(q) for q in path], []
    for i, q in enumerate(p):
        nn = (p[(i + 1) % len(p)] - p[i - 1]).cross(side).normalized()
        sec.append([tuple(q + side * a * w / 2 + nn * b * t / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
    mk.loft(mat, sec + [sec[0]], caps=False, bevel=0)


def cushion(mat, o, u, w, n, h, su=(), sw=(), R=.028):
    """Подушка: угол o, стороны u и w, наружу n, толщина h; su, sw — доли, где идут прострочки. Изнанки нет."""
    def marks(L, seams):
        e = [0, R * .12, R * .45, R] if FULL else [0, R * .25, R]
        m = e + [L - q for q in e]
        for q in seams:
            m += [q * L - .012, q * L, q * L + .012]
        return sorted(m)
    def drop(d, L, seams):
        t = 1 - min(1, min(d, L - d) / R)
        return R * (1 - math.sqrt(max(0, 1 - t * t))) + .009 * max([0] + [1 - abs(d - q * L) / .0119 for q in seams])
    lu, lw, un, wn = u.length, w.length, u.normalized(), w.normalized()
    mu, mw = marks(lu, su), marks(lw, sw)
    rows = []
    for i, a in enumerate([0] + mu + [lu]):
        edge = i == 0 or i == len(mu) + 1
        rows.append([o + un * a + wn * b + n * (0 if edge or j == 0 or j == len(mw) + 1 else h - min(R, drop(a, lu, su) + drop(b, lw, sw)))
                     for j, b in enumerate([0] + mw + [lw])])
    grid(mat, rows, n)
    if FULL:                                       # кант по верхнему ребру
        e, z_ = R * .22, n * (h - R * .30)
        loop = [o + un * a + wn * b + z_ for a, b in ((R, e), (lu - R, e), (lu - e, R), (lu - e, lw - R), (lu - R, lw - e), (R, lw - e), (e, lw - R), (e, R))]
        sec = [mk.circle(q, loop[(i + 1) % 8] - loop[i - 1], .004, 5) for i, q in enumerate(loop)]
        mk.loft("black", sec + [sec[0]], caps=False, bevel=0)


TRIM = WALL + 9                                    # лицо обивки борта от наружной краски, мм


def trim_at(sg, X, H, d=0.0):
    """Точка на лице обивки борта (или на d мм от неё в салон) ровно на высоте H: стенка чуть наклонена."""
    h = H
    for _ in range(3):
        p = on_side(X, h, sg, -(TRIM + d) / 1000)[0]
        h += H - (p.y - U.YG) * 1000
    return p


PANEL_N = {}                     # точка обивки (оси игры, до миллиметра) → её нормаль по форме двери или борта
at_mm = lambda q: tuple(round(c, 3) for c in q)


def panel_normals(o):
    """Нормали обивки — по форме двери или борта: по граням на мелких клетках была видна полоса смены тона."""
    me = o.data
    new = [c.vector.copy() for c in me.corner_normals]
    for p in me.polygons:
        if me.materials[p.material_index] == MATS["panel"]:
            for l in p.loop_indices:
                x, y, z = me.vertices[me.loops[l].vertex_index].co
                n = PANEL_N.get(at_mm((x, z, -y)))
                if n and Vector((n.x, -n.z, n.y)).dot(p.normal) > .8:      # завёрнутый край остаётся гранёным
                    new[l] = Vector((n.x, -n.z, n.y))
    me.normals_split_custom_set(new)


lined = []                                         # что закрыто обивкой: X, H и борт


def lining(sg, X0, X1, H0, H1):
    """Панель обивки борта (винил по ДВП, 9 мм) по внутренней стенке, гладкая; винты с шайбами по краю (13.jpg)."""
    e = 7
    xs = [X0, X0 + e] + ([X0 + (X1 - X0) * k / (6 if FULL else 4) for k in range(1, 6 if FULL else 4)] if X1 > 4000 or X0 < 1000 else []) + [X1 - e, X1]
    hs = sorted({H0, H0 + e, H1 - e, H1} | {h for h in ((800, 900, 1030, 1140, 1240, U.BELT - 20, U.BELT, U.BELT + 20, U.DRIP - 15, 1915, 1935) if FULL else ((1030, 1200) if X0 < 1900 else ()) + (U.BELT - 15, U.BELT + 15, U.DRIP - 15, 1935)) if H0 + 2 * e < h < H1 - 2 * e})
    def at(x_, h_, d):
        return on_side(x_, h_, sg, -(W0 + d))[0]
    xf = U.FUEL["left" if sg > 0 else "right"]
    hole = fuel_level(sg, TRIM - 1.5) if X0 < xf < X1 and H0 < U.FUEL["h0"] < H1 else None       # свод ниши горловины выступает за обивку
    if hole:
        ra, rb, rc, rd = xf - 62, xf + 62, U.FUEL["h0"] - 12, max(q[1] for q in hole) + 12
        xs, hs = sorted(xs + [ra, rb]), sorted(hs + [rc, rd])
    rows = [[at(x_, h_, .009 if 0 < i < len(xs) - 1 and 0 < j < len(hs) - 1 else -.003) for j, h_ in enumerate(hs)] for i, x_ in enumerate(xs)]
    if hole:                                       # лист вокруг выреза: те же клетки, а вместо средних — плоский кусок до контура; точки общие, иначе виден шов
        from mathutils.geometry import tessellate_polygon
        i0, i1, j0, j1 = xs.index(ra), xs.index(rb), hs.index(rc), hs.index(rd)
        b, n = len(mk.V), len(hs)
        mk.V.extend(tuple(q) for r in rows for q in r)
        mk.V.extend(tuple(trim_at(sg, *q)) for q in hole)
        PANEL_N.update((at_mm(rows[i][j]), -on_side(xs[i], hs[j], sg)[1]) for i in range(1, len(xs) - 1) for j in range(1, n - 1))
        PANEL_N.update((at_mm(trim_at(sg, *q)), -on_side(*q, sg)[1]) for q in hole)
        frame = [(i, j0) for i in range(i0, i1)] + [(i1, j) for j in range(j0, j1)] + [(i, j1) for i in range(i1, i0, -1)] + [(i0, j) for j in range(j1, j0, -1)]
        loops = [[b + i * n + j for i, j in frame], [b + len(xs) * n + k for k in range(len(hole))]]
        ids = loops[0] + loops[1]
        fs = [(b + i * n + j, b + (i + 1) * n + j, b + (i + 1) * n + j + 1, b + i * n + j + 1) for i in range(len(xs) - 1) for j in range(n - 1)
              if not (i0 <= i < i1 and j0 <= j < j1)] + [tuple(ids[q] for q in t) for t in tessellate_polygon([[Vector(mk.V[q]) for q in r] for r in loops])]
        for f in fs:
            p = [Vector(mk.V[q]) for q in f[:3]]
            mk.F.append((f if (p[1] - p[0]).cross(p[2] - p[0]).x * sg < 0 else f[::-1], "panel"))
    else:
        grid("panel", rows, XV * -sg)
    ya, yb = [(at(X0, h_, 0).y - U.YG) * 1000 for h_ in (H0, H1)]           # у скоса крыши лист ниже своей точки снаружи
    lined.append((sg, X0 + 10, X1 - 10, ya + 10, yb - 10))
    nx, ny = max(1, round((X1 - X0 - 50) / 260)), max(1, round((H1 - H0 - 50) / 330))
    pts = [(X0 + 22 + (X1 - X0 - 44) * k / nx, h_) for h_ in (H0 + 22, H1 - 20) for k in range(nx + 1)]
    pts += [(x_, H0 + (H1 - H0) * k / ny) for x_ in (X0 + 22, X1 - 22) for k in range(1, ny)]
    if hole:                                       # винт из-под отбортовки кожуха — в сторону
        pts = [(xf + math.copysign(80, x_ - xf) if h_ < rd and abs(x_ - xf) < 80 else x_, h_) for x_, h_ in pts]
    for x_, h_ in pts:
        c_, n_ = on_side(x_, h_, sg, -(W0 + .0088))
        vinyl_screws([c_], -n_)


# --- Пол: резина по фанере; над задними колёсами вырезан, там кожухи
AW, AL, AH, AR = .569, .3685, .222, .085           # кожух: между кожухами 1138, высота 1315 − 1093 (чертёж 3741), длина 737 и скругление — с него же
CORNER = [(-p.z, p.x) for p in (on_side(X, 702, 1, -.044)[0] for X in range(3960, 4290, 12))]
NF = 7 if FULL else 4
floor_x = lambda z: min(IX, T(CORNER, -z))         # край пола у борта: в заднем углу идёт по стенке, иначе угол пола вылезает наружу
slab("rubber", (-.615, FY - .025, BZ), (.615, FY, PZ + .0255), "Z")
for sg in (1, -1):
    mk.loft("rubber", [[(sg * x_, y_, z_) for x_, y_ in ((.615, FY - .025), (floor_x(z_), FY - .025), (floor_x(z_), FY), (.615, FY))]
                       for z_ in [BZ + .245 * k / NF for k in range(NF + 1)] + [RZ - .34]], bevel=0)
    slab("rubber", (sg * .615, FY - .025, RZ + .34), (sg * IX, FY, PZ + .0255), "Z")
JZ = RZ + .43                                      # стык листов перед кожухами (фото)
slab("alu", (-IX, FY, JZ - .016), (IX, FY + .0025, JZ + .016), "y")
screws("zinc", [(x_ / 10, FY + .0025, JZ) for x_ in range(-8, 9, 2)], YV, .006, .002)
HX, HZ = (-.17, .17), (-.34, -.06)                 # лючок над коробкой передач
slab("rubber", (HX[0], FY, HZ[0]), (HX[1], FY + .004, HZ[1]), "y")
bead("alu", [(HX[0], FY + .003, HZ[0]), (HX[1], FY + .003, HZ[0]), (HX[1], FY + .003, HZ[1]), (HX[0], FY + .003, HZ[1])], YV, .014, .002, True)
screws("zinc", [(x_, FY + .004, z_) for x_ in (HX[0] + .02, 0, HX[1] - .02) for z_ in (HZ[0] + .02, HZ[1] - .02)], YV, .007, .002)
for sg in (1, -1):                                 # круглые заглушки в полу (фото)
    mk.turned("zinc", (sg * .46, FY - .001, RZ - .52), YV, ((0, .042), (.003, .040), (.0045, .030)), 18 if FULL else 10, 0)
if FULL:                                           # рифлёнка: «чечевица» ёлочкой, шаг 62 мм
    for i in range(-14, 15):
        for j in range(44):
            x_, z_ = i * .062, BZ + .10 + j * .062 + (.031 if i % 2 else 0)
            if z_ > PZ - .02 or abs(z_ - JZ) < .035 or (HX[0] - .03 < x_ < HX[1] + .03 and HZ[0] - .03 < z_ < HZ[1] + .03) \
                    or (abs(x_) > AW - .045 and abs(z_ - RZ) < AL + .045) or (abs(abs(x_) - .46) < .06 and abs(z_ - RZ + .52) < .06):
                continue
            d = Vector((.7, 0, .7 if (i + j) % 2 else -.7))
            s = d.cross(YV)
            q, b = Vector((x_, FY, z_)), len(mk.V)
            mk.V.extend(tuple(p) for p in (q + d * .019, q - s * .0065, q - d * .019, q + s * .0065, q + YV * .0028))
            mk.F.extend(((b + k, b + (k + 1) % 4, b + 4) if (d.cross(s)).y < 0 else (b + (k + 1) % 4, b + k, b + 4), "rubber") for k in range(4))
else:
    for k in range(13):
        x_ = -IX + .08 + k * (2 * IX - .16) / 12
        for za, zb in ((BZ + .08, RZ - AL - .04), (RZ + AL + .08, PZ)) if abs(x_) > .52 \
                else ((BZ + .08, JZ - .02), (JZ + .02, HZ[0] - .02 if abs(x_) < .19 else PZ)):
            bead("rubber", [(x_, FY, za), (x_, FY, zb)], YV, .024, .004)
for z_ in (BZ + .005, BZ + .03, BZ + .055):        # порог задних дверей: рифлёная накладка
    bead("steel", [(-.72, FY + .002, z_), (.72, FY + .002, z_)], YV, .010, .0035)
slab("steel", (-.735, FY - .02, BZ - .012), (.735, FY + .002, BZ + .068), "y")

for sg in (1, -1):
    # кожух заднего колеса: скруглённые бока, отбортовка на пол с винтами
    def arch(d, dx, th=0.0, n=24 if FULL else 16):
        return [Vector((sg * (AW + dx + th), FY - .002 + (AH - d - th) * math.sin(math.pi * k / n), RZ + (AL - d - th) * math.cos(math.pi * k / n))) for k in range(n + 1)]
    na = 6 if FULL else 4
    prof = [(AR * (1 - math.sin(t)), AR * (1 - math.cos(t))) for t in (math.pi / 2 * k / na for k in range(na + 1))] + [(0, IX + .002 - AW)]
    mid = Vector((-sg * .5, 1, 0))
    grid("clean", [arch(d, dx) for d, dx in prof], mid)
    poly("clean", [arch(*prof[0])], XV * -sg)
    grid("mastic", [arch(d, dx, .004, 10) for d, dx in (prof[0], prof[-2], prof[-1])], -mid)       # изнанка — над колесом
    poly("mastic", [arch(*prof[0], .004, 10)], XV * sg)
    foot = [Vector((sg * (AW + dx), 0, d)) for d, dx in prof][::-1]
    foot = [(p.x, FY, RZ + AL - p.z) for p in foot] + [(p.x, FY, RZ - AL + p.z) for p in foot[::-1]]
    cen = Vector((sg * IX, FY, RZ))
    lip = [Vector(p) + (Vector(p) - cen).normalized() * .011 for p in foot]
    lip[0].x = lip[-1].x = sg * IX
    bead("clean", lip, YV, .026, .003)
    screws("zinc", [lip[0].lerp(lip[1], t) for t in (.2, .8)] + [lip[-1].lerp(lip[-2], t) for t in (.2, .8)]
           + [Vector((lip[len(lip) // 2].x, FY, RZ + z_)) for z_ in (-.20, -.07, .07, .20)], YV, .007, .006)

    # низ борта за кожухом до пола: стенка там местами чёрная, как в нише колеса, а из салона видна
    grid("clean", [[on_side(3655 + 520 * k / 12, h_, sg, -W0 - .002)[0] for h_ in (706, 740)] for k in range(13)], XV * -sg)

    if U.SALON_GEAR:
        # продольные лавки по бортам: на них места 4…7. Каркас из труб: ноги с лапами, распорки, крепление к борту
        ZA, ZB = -2.03, -.81
        cushion("cloth", Vector((sg * .50, U.SEAT_Y - .075, ZA)), Vector((0, 0, ZB - ZA)), Vector((sg * .365, 0, 0)), YV, .075, (.25, .5, .75), (.5,))
        slab("black", (sg * .505, U.SEAT_Y - .085, ZA + .005), (sg * .860, U.SEAT_Y - .075, ZB - .005), "Y")
        ty, nt = U.SEAT_Y - .097, 8 if FULL else 6
        for x_ in (.53, .84):
            pipe("black", [(sg * x_, ty, ZA + .02), (sg * x_, ty, ZB - .02)], .0125, nt)
        for z_ in (ZA + .05, RZ - .42, ZB - .05):
            pipe("black", [(sg * .53, FY + .003, z_), (sg * .53, ty, z_)], .0125, nt)
            pipe("black", [(sg * .53, ty, z_), (sg * (IX - .004), ty, z_)], .010, nt)
            pipe("black", [(sg * .53, FY + .10, z_), (sg * .80, ty - .006, z_)], .008, nt)                # распорка
            slab("black", (sg * .500, FY, z_ - .024), (sg * .560, FY + .0055, z_ + .024), "y")                # лапа
            screws("zinc", [(sg * x_, FY + .0055, z_) for x_ in (.509, .551)], YV, .006, .004)
            slab("black", (sg * (IX - .010), ty - .035, z_ - .022), (sg * IX, ty + .035, z_ + .022), "X" if sg > 0 else "x")
            screws("zinc", [(sg * (IX - .010), ty + q, z_) for q in (-.025, .025)], XV * -sg, .006, .004)
        # спинка ниже окон, на трёх скобах к борту
        cushion("cloth", Vector((sg * .850, U.SEAT_Y + .075, ZA)), Vector((0, 0, ZB - .06 - ZA)), Vector((0, .235, 0)), XV * -sg, .040, (.25, .5, .75), (), .016)
        slab("black", (sg * .850, U.SEAT_Y + .08, ZA + .005), (sg * .856, U.SEAT_Y + .305, ZB - .065), "x" if sg > 0 else "X")
        for z_ in (ZA + .10, -1.45, ZB - .16):
            slab("black", (sg * .851, U.SEAT_Y + .20, z_ - .02), (sg * .883, U.SEAT_Y + .325, z_ + .02))
            screws("zinc", [(sg * .851, U.SEAT_Y + .317, z_)], XV * -sg, .006, .004)

    # площадка под передним сиденьем над колесом: войлок сверху до порога, спереди и сзади до пола (8.jpg)
    xa, xb = sorted((sg * U.COVER_X, sg * IX))
    zr, zf, r_ = PZ + .012, U.PLATFORM_Z, .012
    bend = [(math.sin(t), math.cos(t)) for t in (math.pi / 2 * k / (4 if FULL else 2) for k in range((4 if FULL else 2) + 1))]
    prof = [(zr, FY)] + [(zr + r_ - r_ * s_, U.PLATFORM_Y - r_ + r_ * c_) for s_, c_ in bend[::-1]] \
        + [(zf - r_ + r_ * s_, U.PLATFORM_Y - r_ + r_ * c_) for s_, c_ in bend] + [(zf, U.CAB_FLOOR[0][1] + DY - .02)]
    nl = [Vector((0, (y1 - y0) * 0 + (z1 - z0), -(y1 - y0))) for (z0, y0), (z1, y1) in zip(prof, prof[1:])]
    grid("felt", [[(x_, y_, z_) for x_ in (xa, xb)] for z_, y_ in prof], nl)
    slab("mastic", (xa, U.PLATFORM_Y - .008, zr + .004), (xb, U.PLATFORM_Y - .006, zf - .004), "xXYzZ")
    # пол под ногами — как у кабины (её коврики лежат на нём), до передка
    prof = list(U.CAB_FLOOR) + [(1.895, U.CAB_FLOOR[-1][1])]
    prof = sorted(prof + [(z_, T(U.CAB_FLOOR, z_)) for z_ in (1.72, 1.79, 1.85) if all(abs(z_ - q[0]) > .015 for q in prof)])
    def edge(z_):
        """Край пола у борта: спереди сужается вместе со скруглением носа, иначе угол выходит над бампером."""
        return max(U.COVER_X + .05, min(IX, U.half_outer(U.XF - (z_ - U.ZF) * 1000, (T(U.CAB_FLOOR, z_) + DY - .02 - U.YG) * 1000) / 1000 - .045))
    rows = []
    for z_, y_ in prof:
        xa, xb = sorted((sg * U.COVER_X, sg * edge(z_)))
        rows.append([(xa, y_ + DY - .02, z_), (xb, y_ + DY - .02, z_), (xb, y_ + DY, z_), (xa, y_ + DY, z_)])
    mk.loft("rubber", rows, bevel=0)
    # щиток передка: закрывает ноги от решётки, идёт вдоль обшивки сразу за её стенкой и за чашами фар
    rows, xs = [], [U.COVER_X - .006, .40, .50, .60, .69, .76]
    for k in range(5):
        y_ = .60 + .415 * k / 4
        H_ = (y_ - U.YG) * 1000
        zz = [U.game(T(U.FRONT, H_) + U.front_bow(x_ * 1000 / half_width(H_), H_) + WALL + 3, 0)[2] for x_ in xs]
        rows.append([(sg * x_, y_, z_) for x_, z_ in zip(xs, zz)] + [(sg * x_, y_, z_ - .006) for x_, z_ in zip(xs[::-1], zz[::-1])])
    mk.loft("mastic", rows, bevel=0)

    # обивка: низ бортов до окон, планка над окнами, простенки, задний угол (фото: винил на саморезах)
    low, high = 733, 1402
    lining(sg, 1330, 1919, low, high)                                      # от передней двери до боковой
    if sg > 0:                                                             # слева двери нет
        lining(sg, 1927, 2886, low, high)
        for a, b in ((1892, 1976), (2845, 2915)):
            lining(sg, a, b, 1412, 1850)
    lining(sg, 2894, 3852, low, high)
    lining(sg, 3860, 4165, low, high)
    lining(sg, 3862, 4150, 1412, 1850)
    lining(sg, 1378, 1884 if sg > 0 else 1919, 1410, 1852)                                # глухая панель вместо первого окна
    lining(sg, 1496, 1919, 1860, 1965)
    lining(sg, 1927, 2886, 1860 if sg > 0 else 1912, 1965)                 # справа — выше проёма двери
    lining(sg, 2894, 4060, 1860, 1965)
    lining(sg, 760, 1488, 1908, 1965)                                      # над передней дверью (13.jpg)

# рамки окон изнутри: выштампованный борт вокруг проёма (фото)
for sg in (1, -1):
    for k, (xa, xb) in enumerate(U.WINDOWS):
        if sg < 0 and k == 0:                      # окно боковой двери
            continue
        q = [on_side(x_, h_, sg, -W0) for x_, h_ in rrect(xa, xb, U.WIN_LO, U.WIN_HI, U.WIN_R, 18)]
        bead("clean", [p for p, _ in q], [-n for _, n in q], .030, .005, True)

# --- Лавка лицом назад: места 2 и 3. Стоит сама, на своих ножках; спинка с двух сторон — сзади её видно из кабины
BN, SY = U.BENCH, U.SEAT_Y
QM = BN["z1"] - .035                               # середина спинки
cushion("cloth", Vector((-BN["half"], SY - .085, BN["z0"])), Vector((2 * BN["half"], 0, 0)), Vector((0, 0, QM - .045 - BN["z0"])), YV, .085, (.25, .5, .75), (.5,))
slab("black", (-BN["half"] + .005, SY - .095, BN["z0"] + .005), (BN["half"] - .005, SY - .085, QM - .05), "Y")
for n_, h_ in ((-1, .045), (1, .035)):
    cushion("cloth", Vector((-BN["half"], SY + .06, QM)), Vector((2 * BN["half"], 0, 0)), Vector((0, BN["top"] - SY - .06, 0)), Vector((0, 0, n_)), h_,
            (.25, .5, .75) if n_ < 0 else (.5,), (), .018)
nt = 8 if FULL else 6
for z_ in (BN["z0"] + .03, QM - .06):
    pipe("black", [(-BN["half"] + .01, SY - .107, z_), (BN["half"] - .01, SY - .107, z_)], .0125, nt)
for sg in (1, -1):
    x_ = sg * .53                                  # ножки мимо кожуха мотора (±0,30)
    pipe("black", [(x_, SY - .107, BN["z0"] + .02), (x_, SY - .107, QM - .02), (x_, SY - .08, QM), (x_, SY + .10, QM)], .0125, nt)   # стойка спинки
    for z_ in (BN["z0"] + .03, QM - .06):
        pipe("black", [(x_, FY + .003, z_), (x_, SY - .107, z_)], .0125, nt)
        slab("black", (x_ - .028, FY, z_ - .024), (x_ + .028, FY + .0055, z_ + .024), "y")
        screws("zinc", [(x_ + q, FY + .0055, z_) for q in (-.020, .020)], YV, .006, .004)
    pipe("black", [(x_, FY + .06, BN["z0"] + .03), (x_, SY - .13, QM - .06)], .008, 6)

# --- Потолок: дуги шляпного профиля и продольные рейки, поручни на кронштейнах, петли, плафоны
BOWS = (1000, 1365, 1757, 2262, 2767, 3272, 3777, 4130)
for X in BOWS:
    q = [on_roof(X, s_) for s_ in range(-840, 841, 70 if FULL else 140)]
    for _ in range(6):                             # нормаль граней скачет: на глянце дуга вышла бы рваной
        q = [(p, (q[max(i - 1, 0)][1] + n * 2 + q[min(i + 1, len(q) - 1)][1]).normalized()) for i, (p, n) in enumerate(q)]
    q = [(p - n * W0, n) for p, n in q]
    bead("clean", [p for p, _ in q], [-n for _, n in q], .052, .016)
    if FULL:
        for p, n in q[1::3]:
            screws("clean", [p - n * .016], -n, .006, .002)
for sg in (1, -1):                                 # стойка борта между дверью и первым окном: дуга потолка опирается на неё
    q = [on_side(1350, h_, sg, -W0) for h_ in (1412, 1500, 1620, 1740, 1850)]
    bead("clean", [p for p, _ in q], [-n for _, n in q], .042, .007)
for s_ in (-430, 430):
    q = [on_roof(x_, s_, -W0) for x_ in (1500, 2800, 4000, 4080, 4130)]
    bead("clean", [p for p, _ in q], [-n for _, n in q], .036, .008)
if U.SALON_GEAR:
    RY = U.ROOF_IN_Y - .09
    for sg in (1, -1):
        ce = on_roof(2500, 620, -W0)[0].y              # потолок над поручнем
        pipe("chrome", [(sg * .62, ce + .002, BZ + .17), (sg * .62, RY + .02, BZ + .175), (sg * .62, RY, BZ + .195),
                           (sg * .62, RY, PZ - .195), (sg * .62, RY + .02, PZ - .175), (sg * .62, ce + .002, PZ - .17)], .0125, 10 if FULL else 8)
        for z_ in (BZ + .17, PZ - .17):
            mk.turned("chrome", (sg * .62, ce - .002 if z_ > 0 else ce - .008, z_), -YV, ((-.004, .030), (.004, .030), (.009, .018)), 14 if FULL else 8, 0)
        for X in BOWS[3:7]:                            # кронштейн под дугой: стойка и хомут
            z_ = U.game(X, 0)[2]
            slab("black", (sg * .611, RY, z_ - .012), (sg * .629, ce - .008, z_ + .012), "yY")
            mk.turned("black", (sg * .62, RY, z_ - .016), FWD, ((0, .018), (.032, .018)), 10 if FULL else 6, .002)
        for z_ in (-.42, -.95, -1.42, -1.90):          # петли-ремни
            ribbon("vinyl", [(sg * .62, RY + .016, z_), (sg * .62, RY + .004, z_ - .017), (sg * .62, RY - .06, z_ - .025), (sg * .62, RY - .145, z_ - .055),
                             (sg * .62, RY - .16, z_ - .045), (sg * .62, RY - .16, z_ + .045), (sg * .62, RY - .145, z_ + .055), (sg * .62, RY - .06, z_ + .025),
                             (sg * .62, RY + .004, z_ + .017)], XV, .022, .003)
            pipe("black", [(sg * .62, RY - .160, z_ - .042), (sg * .62, RY - .160, z_ + .042)], .010, 8 if FULL else 6)
for z_ in (PZ - .45, -1.55):
    ns = 24 if FULL else 14
    mk.turned("black", (0, 1.945, z_), -YV, ((0, .088), (.010, .086), (.014, .076)), ns, 0)
    mk.turned("lamp", (0, 1.945, z_), -YV, ((.008, .075), (.020, .070), (.031, .050), (.036, .018), (.037, .002)), ns, 0)
    screws("zinc", [(x_, 1.932, z_) for x_ in (-.081, .081)], -YV, .005, .003)
if U.SALON_GEAR:
    # поручень у боковой двери — на стойке за проёмом (фото)
    g0, g1 = [on_side(2904, h_, -1, -W0 - .008)[0] for h_ in (1130, 1560)]
    off = Vector((.032, 0, 0))
    pipe("chrome", [g0, g0 + off + YV * .02, g0.lerp(g1, .5) + off, g1 + off - YV * .02, g1], .010, 10 if FULL else 6)
    for q in (g0, g1):
        mk.turned("chrome", q, XV, ((-.004, .022), (.005, .021), (.008, .014)), 12 if FULL else 8, 0)

# --- Подножка у правой боковой двери: рифлёный лист в нише под полом
z0, z1 = U.game(DS["x1"], 0)[2], U.game(DS["x0"], 0)[2]
SX = .835                                          # край ступеньки: внутри двери, низ борта подвёрнут
bx("rubber", (-SX, FY - .23, z0 + .03), (-IX + .26, FY - .20, z1 - .03), .006)
for k in range(5):
    bead("rubber", [(-SX + .02 + .036 * k, FY - .20, z0 + .06), (-SX + .02 + .036 * k, FY - .20, z1 - .06)], YV, .018, .004)
slab("clean", (-IX + .26, FY - .23, z0 + .03), (-IX + .27, FY - .025, z1 - .03), "Y")
for z_, s_ in ((z0 + .025, "Y"), (z1 - .030, "Y")):
    slab("clean", (-SX, FY - .23, z_), (-IX + .26, FY - .025, z_ + .005), s_)
slab("alu", (-IX - .003, FY - .022, z0 + .02), (-IX, FY + .003, z1 - .02), "X")       # уголок по краю пола
slab("alu", (-IX, FY, z0 + .02), (-IX + .035, FY + .003, z1 - .02), "yx")
screws("zinc", [(-IX + .020, FY + .003, z0 + .08 + .19 * k) for k in range(5)], YV, .006, .002)

# --- Огнетушитель ОП-2 на скобе и аптечка (SALON_GEAR) — на глухих панелях у задних дверей, выше спинок лавок: видны и не мешают
def on_panel(k, sg, X, H, y):
    """Перенести построенное с вершины k (стенка z = PZ, лицом к −z, низ на высоте y) на обивку борта в точку X, H."""
    p, n = on_side(X, H, sg, -(W0 + .008))
    up = (on_side(X, H + 200, sg, -(W0 + .008))[0] - p).normalized()
    m = Matrix((up.cross(n), up, n)).transposed()
    mk.V[k:] = [tuple(p + m @ Vector((q[0], q[1] - y, q[2] - PZ))) for q in mk.V[k:]]


if U.SALON_GEAR:
    k0, ex, ez, ey = len(mk.V), 0, PZ - .058, 1.462
    mk.turned("red", (ex, ey, ez), YV, ((0, .040), (.006, .046), (.225, .046), (.250, .036), (.262, .020), (.272, .016)), 20 if FULL else 12, 0)
    mk.turned("black", (ex, ey + .268, ez), YV, ((0, .019), (.030, .017), (.034, .010)), 10, 0)
    slab("black", (ex - .009, ey + .296, ez - .075), (ex + .009, ey + .304, ez + .020))
    slab("steel", (ex - .008, ey + .318, ez - .070), (ex + .008, ey + .323, ez + .016))
    slab("black", (ex - .007, ey + .298, ez + .008), (ex + .007, ey + .320, ez + .018), "yY")
    mk.turned("chrome", (ex + .016, ey + .283, ez), XV, ((0, .012), (.008, .012), (.010, .009)), 10, 0)       # манометр
    pipe("black", [(ex - .014, ey + .283, ez), (ex - .045, ey + .275, ez - .004), (ex - .060, ey + .235, ez - .008), (ex - .057, ey + .14, ez - .008),
                      (ex - .056, ey + .10, ez - .008)], .0065, 8 if FULL else 6)
    mk.turned("black", (ex - .056, ey + .105, ez - .008), -YV, ((0, .008), (.012, .010), (.075, .016)), 10, 0)   # раструб
    for dy in (.045, .185):
        mk.turned("steel", (ex, ey + dy, ez), YV, ((0, .0475), (.018, .0475)), 20 if FULL else 12, 0)
    slab("steel", (ex - .018, ey + .01, PZ - .012), (ex + .018, ey + .225, PZ), "Z")
    slab("steel", (ex - .030, ey - .006, ez - .030), (ex + .030, ey - .001, PZ))
    on_panel(k0, 1, 4020, 1450, ey)
    k0, ax, ay = len(mk.V), 0, 1.50
    mk.soft("vinyl", (ax - .085, ay, PZ - .075), (ax + .085, ay + .19, PZ - .002), .010)
    slab("black", (ax - .0855, ay + .128, PZ - .0755), (ax + .0855, ay + .132, PZ - .004), "Z")                   # разъём крышки
    for a, b in ((.030, .010), (.010, .030)):
        slab("red", (ax - a, ay + .064 - b, PZ - .0765 - a * .02), (ax + a, ay + .064 + b, PZ - .074), "Z")
    slab("steel", (ax - .016, ay + .108, PZ - .081), (ax + .016, ay + .150, PZ - .074), "Z")                      # замок
    pipe("black", [(ax - .04, ay + .186, PZ - .038), (ax - .035, ay + .208, PZ - .038), (ax + .035, ay + .208, PZ - .038), (ax + .04, ay + .186, PZ - .038)], .005, 6)
    on_panel(k0, -1, 4005, 1530, ay)

# --- За сиденьем водителя (13.jpg): поддон аккумулятора с кабелями, блок управления и катушка ремня на обивке борта
bx_, by_, bz_ = U.BATTERY
slab("steel", (bx_ - .127, FY, bz_ - .095), (bx_ + .125, FY + .005, bz_ + .095), "y")
for z_ in (bz_ - .095, bz_ + .092):
    slab("steel", (bx_ - .127, FY, z_), (bx_ + .125, FY + .020, z_ + .003), "y")
nc = 10 if FULL else 6
mk.soft("bright", (bx_ + .086, by_ + .083, bz_ + .040), (bx_ + .114, by_ + .099, bz_ + .070), .004)              # клемма у борта
pipe("black", [(bx_ + .100, by_ + .093, bz_ + .045), (bx_ + .104, by_ + .105, bz_ + .010), (bx_ + .118, by_ + .110, bz_ - .030), (bx_ + .131, by_ + .106, bz_ - .060),
               (bx_ + .140, by_ + .100, bz_ - .075)], .0085, nc)
mk.soft("black", (bx_ - .122, by_ + .080, bz_ + .034), (bx_ - .080, by_ + .104, bz_ + .078), .006)               # вторая под чёрным колпаком
pipe("black", [(bx_ - .108, by_ + .094, bz_ + .040), (bx_ - .124, by_ + .098, bz_ + .030), (bx_ - .138, by_ + .080, bz_ + .034), (bx_ - .142, by_ - .02, bz_ + .060),
               (bx_ - .140, FY + .012, bz_ + .070), (bx_ - .136, FY + .012, bz_ - .060), (bx_ - .100, FY + .012, bz_ - .125), (bx_ + .06, FY + .012, bz_ - .135),
               (bx_ + .122, FY + .012, bz_ - .17), (bx_ + .124, FY + .012, .02), (bx_ + .124, FY + .012, -.38), (bx_ + .124, FY + .004, -.40), (bx_ + .124, FY - .012, -.405)], .0105, nc)   # толстый кабель по полу вдоль борта, конец уходит в пол


def on_wall(X, H):
    """Точка на обивке левого борта, внутрь, вверх и вперёд по ней."""
    p, n = on_side(X, H, 1, -(W0 + .008))
    n = -n
    up = (YV - n * n.y).normalized()
    f_ = n.cross(up)
    return p, n, up, f_ if f_.z > 0 else -f_


p, n, up, fw = on_wall(1800, 1085)
plate_box("bright", p + n * .003, n, up, .150, .118, .010, .003)
plate_box("bright", p + n * .013, n, up, .118, .090, .014, .006)
plate_box("label", p + n * .0265 + up * .012 - fw * .008, n, up, .058, .030, .001, 0)
mk.turned("black", p + n * .0265 - up * .026 - fw * .026, n, ((0, .009), (.0015, .008)), nc + 4, 0)
for a, c in ((-1, -1), (-1, 1), (1, -1), (1, 1)):
    q = p + fw * a * .058 + up * c * .062
    mk.turned("bright", q, n, ((0, .012), (.010, .012)), nc, 0)
    vinyl_screws([q + n * .010], n)
plate_box("black", p + n * .004 - up * .066 - fw * .012, n, up, .070, .024, .016, .003)
q = p - up * .080 - fw * .012 + n * .012
pipe("black", [q + up * .010, q - up * .06, q - up * .16 - fw * .01, q - up * .30 + n * .004, Vector((q.x, FY + .02, q.z - .01))], .0065, nc)

p, n, up, fw = on_wall(1540, 1262)
plate_box("black", p, n, up, .118, .150, .004, .001)
mk.turned("bright", p + n * .004, n, ((0, .038), (.006, .037), (.008, .030)), nc * 2, 0)
plate_box("black", p + n * .012 - up * .004, n, (up + fw).normalized(), .016, .058, .010, .003)
vinyl_screws([p + n * .004 + up * .058 + fw * a * .030 for a in (-1, 1)], n)
mk.turned("black", p + n * .042 + fw * .036 - up * .010, fw, ((0, .030), (.004, .034), (.016, .034), (.018, .031), (.066, .031), (.068, .034), (.080, .034), (.084, .028)), nc * 2, .001)

# --- Кожух мотора: одна мягкая форма из трёх кусков — горб в салоне, съёмная крышка (Hood) и тоннель к радиатору (13.jpg, 9.jpg)
CX, LZ0, LZ1 = U.COVER_X, U.LID_Z[0], U.LID_Z[1]
LIP = U.PLATFORM_Y + .0045                         # низ крышки: лежит на площадках сидений
SKINT = .012                                       # толщина крышки с войлоком
LE = LZ1 + .007                                    # перед крышки нависает на тоннель
OVER = .011                                        # и кончается выше него
NA = 8 if FULL else 5


def skin_at(z, lid=True):
    """Толщина куска кожуха: у переднего края крышки и под ней тоньше — там внизу мотор."""
    return T(((1.28, SKINT), (LZ1 - .02, .010)) if lid else ((1.36, .006), (1.45, SKINT)), z)


def curl(z, lid=True):
    """Мягкая складка войлока у стыков: край подгибается внутрь."""
    a = max(0, 1 - abs(z - LZ0) / .012) ** 2 * .007
    return max(a, max(0, 1 - (LE - z) / .012) ** 2 * .008) if lid else a


def cover_top(z, lid=False):
    """Верх кожуха посередине: сзади круто поднимается от салона, над мотором ровный, спереди крышка кругло скатывается и накрывает тоннель."""
    if z < .60:
        return .80 + .23 * math.sqrt(max(0, 1 - ((.60 - z) / (.60 - U.COVER_BACK)) ** 2))
    if z < .78:
        t = (z - .60) / .18
        return 1.03 + (U.COVER_CROWN - 1.03) * t * t * (3 - 2 * t)
    if lid:
        return U.COVER_CROWN - (U.COVER_CROWN - T(U.COVER_FRONT, LE) - OVER) * (max(0, z - 1.17) / (LE - 1.17)) ** 2
    return T(U.COVER_FRONT, z)


DHX, DHZ, DZ, DEEP, WALL_D = .150, .270, .905, .030, .044      # выштамповка: полуширина, полудлина, середина, глубина, ширина стенки


def dent_in(x, z):
    """Место поперёк стенки выштамповки: 0 — верхний край, 1 — дно, меньше нуля — снаружи."""
    r = .050
    a, b = abs(x) - DHX + r, abs(z - DZ) - DHZ + r
    return (r - math.hypot(max(a, 0), max(b, 0)) + (min(-min(a, 0), -min(b, 0)) if a < 0 and b < 0 else 0)) / WALL_D


def dent(x, z):
    """Глубокая прямоугольная выштамповка сверху с мягкими краями: глубина."""
    t = max(0, min(1, dent_in(x, z)))
    return DEEP * t * t * (3 - 2 * t)


ND = 6 if FULL else 3                                          # отрезков поперёк стенки выштамповки
DX = [DHX - WALL_D * k / ND for k in range(ND + 1)] + ([.075, .040] if FULL else [.055])


def section(z, low, d=0.0, lid=True):
    """Поперечное сечение кожуха на длине z, утопленное на d: слева направо, низ на высоте low. lid=False — тоннель."""
    c = cover_top(z, lid)
    back = max(0, 1 - ((.567 - z) / .1205) ** 2) if z < .567 else 1
    wt = T(((1.17, .335), (LE, .305)) if lid else ((LZ1, .292), (1.53, .298)), z) - .12 + .12 * math.sqrt(back)
    r = T(((U.COVER_BACK, .110), (LZ0, .175), (1.17, .175), (LE, .116)) if lid else ((LZ1, .105), (1.53, .065)), z)
    lean = T(((LZ1, .15), (1.50, .01)), z)
    cx, cy, sag = wt - r, c - .008 - r, .008
    arc = [(cx + (r - d) * math.cos(a), cy + (r - d) * math.sin(a)) for a in (lean + (math.pi / 2 - lean) * k / NA for k in range(NA + 1))]
    (x0, y0), foot = arc[0], max(low, LIP)
    side = [(x0 + (y0 - foot) * math.tan(lean), foot)]
    if low < LIP:
        side.insert(0, (side[0][0], low))
    top = [(q * cx / .160, c - d - sag * (q / .160) ** 2) for q in DX]
    half = side + arc + top
    return [Vector((-x_, y_ - (dent(x_, z) if y_ > c - .05 else 0), z)) for x_, y_ in half] + [Vector((0, c - d - dent(0, z), z))] \
        + [Vector((x_, y_ - (dent(x_, z) if y_ > c - .05 else 0), z)) for x_, y_ in half[::-1]]


def spread(marks, step):
    out = [marks[0]]
    for a, b in zip(marks, marks[1:]):
        k = max(1, math.ceil((b - a) / step - .01))
        out += [a + (b - a) * i / k for i in range(1, k + 1)]
    return out


def shell_of(zs, low, front, back, lid=True):
    """Кусок кожуха: войлок снаружи, изнанка внутри, торцы."""
    up = lambda z: section(z, low, curl(z, lid), lid)
    down = lambda z: section(z, low, max(skin_at(z, lid), curl(z, lid) + .002), lid)
    k0 = len(mk.F)
    grid("felt", [up(z) for z in zs], YV)
    for k in range(k0, len(mk.F) if lid else k0):      # углы выштамповки: четырёхугольник режется вдоль склона, иначе на углу зубцы
        f, m = mk.F[k]
        h = [dent(mk.V[i][0], mk.V[i][2]) for i in f]
        if max(h) - min(h) > 1e-4:
            j = 0 if abs(h[0] - h[2]) <= abs(h[1] - h[3]) else 1
            mk.F[k] = ((f[j], f[j + 1], f[j + 2]), m)
            mk.F.append(((f[j + 2], f[(j + 3) % 4], f[j]), m))
    grid("cloth" if lid else "rubber", [down(z) for z in zs], -YV)               # теми же рядами: на редких изнанка вылезла бы сквозь стенку выштамповки
    for z, n in ((zs[0], back), (zs[-1], front)):
        if n:
            grid("felt", [up(z), down(z)], n)
    for k in (0, -1):
        grid("felt", [[up(z)[k], down(z)[k]] for z in zs], -YV)


cb = U.COVER_BACK
hump = [section(z, FY, curl(z)) for z in ((cb, cb + .0015, cb + .006, cb + .014, cb + .026, cb + .045, cb + .070, cb + .10, cb + .125, LZ0 - .012, LZ0 - .008, LZ0 - .004, LZ0 - .0005) if FULL
                                          else (cb, cb + .003, cb + .014, cb + .035, cb + .070, cb + .11, LZ0 - .012, LZ0 - .006, LZ0 - .0005))]
grid("felt", hump, Vector((0, 1, -1)))
poly("felt", [hump[0]], -FWD)
poly("mastic", [section(LZ0 - .001, .60, .008)], FWD)                                                            # стенка отсека за мотором
grid("felt", [section(z, LIP, d) for z, d in ((LZ0 - .0005, .007), (LZ0 - .0002, SKINT + .004), (LZ0 + .016, SKINT + .004))], YV)                      # язычок под крышку: дно складки
shell_of(spread([LZ1 - .014, LE, 1.40, 1.53, 1.56, 1.70, 1.915], .03 if FULL else .07), .60, None, -FWD, False)
KN = (1.53, 1.56)                                  # изломы верха тоннеля
for x0, x1, z0, z1 in ((.158, .228, 1.488, 1.562), (-.222, -.066, 1.525, 1.577)):                               # прорези рычагов: КПП и раздатка (9.jpg)
    y_ = lambda x, z: cover_top(z) - .008 * min(1, abs(x) / .233) ** 2
    ring_ = [q for a, b in zip(*(lambda r_: (r_, r_[1:] + r_[:1]))(rrect(x0, x1, z0, z1, .008)))
             for q in [a] + [(a[0], k) for k in sorted((k for k in KN if min(a[1], b[1]) < k < max(a[1], b[1])), reverse=a[1] > b[1])]]
    rows = []
    for z in sorted({round(q[1], 5) for q in ring_}):
        xs = [q[0] for q in ring_ if abs(q[1] - z) < 2e-5]
        rows.append([(min(xs) + (max(xs) - min(xs)) * k / 3, z) for k in range(4)])
    grid("rubber", [[(x, y_(x, z) + .001, z) for x, z in r_] for r_ in rows], YV)
    bead("felt", [(x, y_(x, z), z) for x, z in ring_], YV, .010, .002, True)
for sg in (1, -1):                                 # борта отсека под площадками: фланец, резина под крышку, теплоизоляция на шайбах
    slab("mastic", (sg * (CX - .008), .60, LZ0), (sg * CX, U.PLATFORM_Y, LZ1 + .002), "Y")
    slab("clean", (sg * (CX - .014), U.PLATFORM_Y + .0005, LZ0), (sg * (CX + .003), U.PLATFORM_Y + .003, LZ1 + .002))
    bead("rubber", [(sg * (section(z, LIP)[-1].x - .007), U.PLATFORM_Y, z) for z in (LZ0 + .003, 1.17, LZ1)], YV, .012, .004)
    ins, zm = CX - .008, (LZ0 + LZ1) / 2
    for za, zb in ((LZ0 + .02, zm - .012), (zm + .012, LZ1 - .01)):
        grid("mastic", [[Vector((sg * (ins - (.005 if 0 < i < 3 and 0 < j < 3 else 0)), y_, z_)) for j, y_ in enumerate((.632, .640, .835, .843))]
                        for i, z_ in enumerate((za, za + .008, zb - .008, zb))], XV * -sg)
        screws("zinc", [(sg * (ins - .005), y_, z_) for y_ in (.68, .80) for z_ in (za + .04, zb - .04)], XV * -sg, .012, .0015)
parts["Body"].append(mk.done("Interior", label="BODY", fix=False))
panel_normals(parts["Body"][-1])


def drop_hidden():
    """Внутренняя стенка за обивкой не видна: убрать, чтобы не занимала место в текстуре."""
    bm = bmesh.new()
    bm.from_mesh(body.data)
    def hid(f):
        c = f.calc_center_median()
        for sg, x0_, x1_, h0_, h1_ in lined:
            if c.x * sg > .5 and f.normal.x * sg < -.3 and all(
                    x0_ < U.XF + (U.ZF + v.co.y) * 1000 < x1_ and h0_ < (v.co.z - U.YG) * 1000 < h1_ for v in f.verts):
                return True
    bad = [f for f in bm.faces if hid(f)]
    print("BODY за обивкой убрано: %d граней, %.2f м2" % (len(bad), sum(f.calc_area() for f in bad)))
    bmesh.ops.delete(bm, geom=bad, context="FACES")
    bm.to_mesh(body.data)
    bm.free()


drop_hidden()

# --- Горловины баков (фото: 3741 2014 года и кожух 0451-10-5107262): свод-полуворонка в цвет кузова, полка с резиновым кольцом, из него
# вверх выходит горловина с пробкой. Ниша глубже стенки с обивкой, поэтому в салоне её закрывает кожух с отбортовкой


def spaced(pts, d):
    """Выпуклый контур против часовой, раздвинутый на d мм наружу; острые углы остаются острыми."""
    q, out = [Vector(p) for p in pts], []
    for i, p in enumerate(q):
        a, b = (p - q[i - 1]).normalized(), (q[(i + 1) % len(q)] - p).normalized()
        na, nb = Vector((a.y, -a.x)), Vector((b.y, -b.x))
        out.append(p + (na + nb) * d / (1 + na.dot(nb)))
    return out


def fuel_neck(sg):
    fu, side = U.FUEL, XV * sg
    x_ = fu["left"] if sg > 0 else fu["right"]
    skin_ = lambda X, H, d=0.0: on_side(X, H, sg)[0] - side * d / 1000         # точка на d мм вглубь от краски, по горизонтали
    edge = fuel_outline(sg)
    # свод: ряды сверху вниз через точки проёма, поэтому кромка у них общая
    nc, lows = (24, 8) if FULL else (12, 3)
    hs = [edge[k][1] for k in range(FUEL_ARC // 2, -1, -1)]
    hs += [hs[-1] + (fu["h0"] - hs[-1]) * k / lows for k in range(1, lows + 1)]
    us = [-math.copysign(abs(math.cos(math.pi * k / nc)) ** (2 / 2.2), math.cos(math.pi * k / nc)) if k != nc / 2 else 0.0 for k in range(nc + 1)]
    vault = [[skin_(x_ + u * fuel_half(h), h, fuel_deep(h, u)) for u in us] for h in hs]
    grid("bay", vault, side)
    rim_ = [[on_side(*q, sg, o / 1000)[0] for q in spaced(edge, e)] for e, o in ((3.4, -.25), (1.3, .5), (.1, .6), (-.3, -.8))]      # кромка: тонкий ровный рант
    grid("paint", rim_, side, True)
    c = skin_(x_, fu["h0"], fu["neck"])
    nt = 40 if FULL else 20
    ring_ = lambda o, a, d, r, n=nt: [Vector(q) for q in mk.circle(o + a * d, a, r, n)]
    poly("bay", [vault[-1], ring_(c, YV, 0, .038)], YV)                        # полка
    grid("seal", [ring_(c, YV, d, r) for d, r in (((-.001, .0440), (.0022, .0437), (.0034, .0420), (.0036, .036), (.0026, .0325), (-.004, .0300), (-.012, .0210)) if FULL
                                                   else ((-.001, .0440), (.0030, .0427), (.0030, .0325), (-.012, .0210)))], YV, True)
    a = (YV + side * math.tan(math.radians(8))).normalized()                    # пробка чуть наклонена наружу
    mk.loft("seal", [ring_(c, a, d, r) for d, r in (((-.011, .0247), (.004, .0247), (.005, .0260), (.0065, .0260), (.0075, .0247), (.0095, .0247), (.0105, .0260), (.012, .0260), (.013, .0247), (.018, .0247))
                                                    if FULL else ((-.011, .0252), (.018, .0252)))], bevel=0)
    # пробка: волнистый край и широкое ребро-ручка
    f_ = (FWD * -sg).lerp(side, .42)                                              # ребро — наискось, ближним концом вправо от смотрящего, как на фото
    f_ = (f_ - a * f_.dot(a)).normalized()
    t_ = a.cross(f_)
    n, lobes = (108, 18) if FULL else (28, 14)
    rows = []
    for d, r, w in ((.0150, .0270, 0), (.0155, .0297, .5), (.0177, .0310, 1), (.0320, .0310, 1), (.0347, .0299, .6), (.0363, .0270, .1)) if FULL \
            else ((.0150, .0288, 0), (.0172, .0312, 1), (.0325, .0312, 1), (.0363, .0270, 0)):
        rows.append([c + a * d + (f_ * math.cos(q) + t_ * math.sin(q)) * (r - w * .0008 * (1 - math.cos(q * lobes)))
                     for q in (2 * math.pi * k / n for k in range(n))])
    mk.loft("plastic", rows, bevel=0)
    rows, m = [], 6 if FULL else 2
    for d, e in ((.0320, 0), (.0490, .0006), (.0513, .0016), (.0523, .0036)) if FULL else ((.0320, 0), (.0500, .0008), (.0523, .0032)):
        r, loop_ = .0304 - e, []
        for s_ in (1, -1):
            loop_ += [(s_ * math.sqrt(r * r - w * w), s_ * w) for w in ((.0110 - e) * (2 * k / m - 1) for k in range(m + 1))]
            loop_ += [(s_ * -k, s_ * (.0095 - e)) for k in ((-.012, 0, .012) if FULL else (0,))]      # посередине ребро чуть уже
        rows.append([c + a * d + f_ * u + t_ * v for u, v in loop_])
    mk.loft("plastic", rows, bevel=0)
    # кожух в салоне: свод с припуском на лист, снизу крышка, вокруг отбортовка
    g, h0 = 2.5, fu["h0"]
    cont = fuel_level(sg, TRIM, g)
    k_ = len(cont) // 2                                                           # вершина; ряды — пары точек контура
    nk = 14 if FULL else 8
    rows = []
    for (xa, h), (xb, _) in zip(cont[k_ - 1::-1], cont[k_ + 1:]):
        hh = max(h, h0)
        lim = min(.999, (xa - x_) / fuel_half(hh, g))
        rows.append([skin_(x_ + u * fuel_half(hh, g), hh, fuel_deep(hh, u, g)) + YV * (h - hh) / 1000 for u in (-lim * math.cos(math.pi * k / nk) for k in range(nk + 1))])
    grid("clean", [[skin_(x_, cont[k_][1], TRIM)] * (nk + 1)] + rows, -side)
    poly("clean", [rows[-1]], -YV)
    flange = [[trim_at(sg, *q, o) for q in spaced(cont, e)] for e, o in (((-2, 1.6), (11, 1.6), (12.5, 1.0), (13, -.5)) if FULL else ((-2, 1.6), (12, 1.6), (13, -.5)))]
    grid("clean", flange, -side, True)
    mid = spaced(cont, 6.5)
    screws("zinc", [trim_at(sg, *mid[i], 1.6) for i in (0, k_ // 2, k_, len(cont) - 1 - k_ // 2, len(cont) - 1)], -side, .0045, .002)


for sg in (1, -1):
    fuel_neck(sg)
parts["Body"].append(mk.done("Filler", label="BODY", fix=False))


def door_panel(at, cols, mat="panel"):
    """Обивка двери изнутри: гладкий винил на винтах по всей двери ниже окна. at(u, H, d) — точка на d от стенки внутрь;
    cols: место по длине, низ и верх панели."""
    out = at(cols[1][0], cols[1][2] - 100, .05) - at(cols[1][0], cols[1][2] - 100, 0)
    rows = []
    lim = lambda v, a, b: min(max(v, min(a, b) + 26), max(a, b) - 26)
    for i, (u, lo, hi) in enumerate(cols):
        hs = [lo, lo + 7] + [lo + 7 + (hi - lo - 14) * k / 5 for k in (range(1, 5) if FULL else (2, 4))] + [hi - 7, hi]
        rows.append([at(u, h, .009 if 0 < i < len(cols) - 1 and 0 < j < len(hs) - 1 else -.003) for j, h in enumerate(hs)])
        if 0 < i < len(cols) - 1:
            PANEL_N.update((at_mm(q), on_door(at, lim(u, cols[0][0], cols[-1][0]), lim(h, lo, hi), 50)[1]) for q, h in zip(rows[-1][1:-1], hs[1:-1]))
    grid(mat, rows, out)
    n = out.normalized()
    edge = [(u, lo + 24) for u, lo, _ in cols[1:-1]] + [(u, hi - 22) for u, _, hi in cols[1:-1]]
    a, b = cols[0], cols[-1]
    s_ = 22 if b[0] > a[0] else -22
    edge = [(min(max(u, min(a[0], b[0]) + 24), max(a[0], b[0]) - 24), h) for u, h in edge]
    edge += [(a[0] + s_, (a[1] + a[2]) / 2), (b[0] - s_, (b[1] + b[2]) / 2)]
    seen = []
    for u, h in edge:                              # винты не чаще 150 мм
        if all(math.hypot(u - p, h - q) > 150 for p, q in seen):
            seen.append((u, h))
            vinyl_screws([at(u, h, .0088)], n)


def on_door(at, u, h, r=25):
    """Точка обивки двери, нормаль внутрь, направления вперёд (к меньшему u) и вверх — по площадке 2r мм, а не по одной грани оболочки."""
    q, inn = at(u, h, .009), at(u, h, .05) - at(u, h, 0)
    a, up = (at(u - r, h, .009) - at(u + r, h, .009)).normalized(), at(u, h + r, .009) - at(u, h - r, .009)
    n = a.cross(up).normalized()
    n = n if n.dot(inn) > 0 else -n
    return q, n, a, (up - a * up.dot(a)).normalized()


def close_card(group):
    """Собрать обивку с фурнитурой."""
    parts[group].append(mk.done("Card", label="BODY", fix=False))
    panel_normals(parts[group][-1])
    fit.keep_uv(parts[group][-1])


for sg, dn in ((1, "Door0"), (-1, "Door1")):      # перед панели идёт за краем двери, низ — над аркой, дальше над площадкой сиденья
    at = lambda X, H, d, s=sg: on_side(X, H, s, -(W0 + d))[0]
    over = lambda X: T([(560, 604), (585, 640), (664, 800), (700, 870)], X)                    # низ идёт вдоль арки
    top = lambda X: min(1408, T([(b_, a_) for a_, b_ in U.DOOR_LINE if a_ >= 800], X - 62) - 10)      # перед — вдоль края двери
    cols = [(X, over(X), top(X)) for X in ((404, 411, 440, 475, 510, 545, 590, 630, 664) if FULL else (404, 411, 440, 475, 510, 545, 590, 664))] \
        + [(X, 928, 1408) for X in ((672, 790, 910, 1030, 1160, 1278, 1285) if FULL else (672, 790, 1030, 1278, 1285))]
    door_panel(at, cols)
    # места — по снимкам заводских машин: рычажок ближе к переднему краю, стеклоподъёмник под ним, ремень наискось за ними.
    # Вперёд и вверх от рычажка обшивка загибается внутрь: сдвинешь его туда — кончик уйдёт в неё
    q, n, a, b = on_door(at, 710, 1236)
    fit.lever(q, n, a, b)
    q, n, a, b = on_door(at, 752, 1100)
    fit.crank(q, n, (-b - a * .21).normalized())
    fit.strap(lambda u, h, at_=at: on_door(at_, u, h)[:2], (856, 1374), (1020, 1157))
    close_card(dn)
at = lambda X, H, d: on_side(X, H, -1, -(W0 + d))[0]
door_panel(at, [(X, 742, 1404) for X in ((1950, 1957, 2110, 2260, 2405, 2550, 2700, 2856, 2863) if FULL else (1950, 1957, 2260, 2550, 2856, 2863))])
fit.lever(*on_door(at, 2690, 1220), 42)                    # тот же рычажок, но лежит: вперёд и чуть вверх
close_card("Door2")
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    at = lambda S, H, d, s=sg: on_rear(s * S, H, -(W0 + d))[0]
    door_panel(at, [(S, 742, 1396) for S in (28, 35, 190, 370, 550, 698, 705)])
    if sg > 0:
        q, n, a, b = on_door(at, 95, 1200)
        fit.lever(q, n, -a, b, 42)            # от стыка створок к петлям и чуть вверх
    close_card(dn)

# --- Уплотнители дверей изнутри: чёрная резиновая лента поверх зазора (7.webp). Лежит на кузове, у задних дверей посередине — на левой створке
def inner_rims(o):
    """Кромки внутренней стороны стенки: отрезки и нормаль стенки (оси игры)."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.normal_update()
    deep = {v: SKIN.find_nearest(v.co)[3] > .045 for v in bm.verts}
    out, tg = [], lambda q: Vector((q.x, q.z, -q.y))
    for e in bm.edges:
        if all(deep[v] for v in e.verts) and (len(e.link_faces) < 2 or e.calc_face_angle(0) > .7):
            f = min(e.link_faces, key=lambda f_: f_.normal.dot(SKIN.find_nearest(f_.calc_center_median())[1]), default=None)
            if f:
                out.append((tg(e.verts[0].co), tg(e.verts[1].co), tg(f.normal)))
    bm.free()
    return out


def closest(segs, p):
    best = (9, None, None)
    for a, b, n in segs:
        d = b - a
        q = a + d * max(0, min(1, (p - a).dot(d) / max(d.length_squared, 1e-12)))
        w = (q - p).length
        if w < best[0]:
            best = (w, q, n)
    return best


def weather(at, path, one, two, closed=False):
    """Лента вдоль зазора между кусками one и two. path — точки контура, at — точка кузова снаружи и нормаль."""
    fr = []
    for q in path:
        p, n = at(*q)
        w, a, na = closest(one, p - n * W0)
        w2, b, nb = closest(two, a)
        if w > .05 or w2 > .05:
            continue
        n, c = (na + nb).normalized(), (a + b) / 2
        c += n * max(0, (a - c).dot(n), (b - c).dot(n))                       # по более внутренней из двух кромок
        if not fr or (c - fr[-1][0]).length > .012:
            fr.append((c, n, max(.026, (a - b).length + .014)))
    m, rows, ns = len(fr), [], []
    for i in range(m):
        i0, i1 = ((i - 1) % m, (i + 1) % m) if closed else (max(i - 1, 0), min(i + 1, m - 1))
        n = (fr[i0][1] + fr[i][1] * 2 + fr[i1][1]).normalized()
        c, w = fr[i][0], (fr[i0][2] + fr[i][2] * 2 + fr[i1][2]) / 4
        t = (fr[i1][0] - c).normalized() + (c - fr[i0][0]).normalized()
        o = t.cross(n).normalized()
        k = 1 / max(.75, (fr[i1][0] - c).normalized().dot(t.normalized()) if i1 != i else 1)      # на углах лента не сужается
        rows.append([c + o * u * w * k + n * h for u, h in (((-.5, -.007), (-.48, .004), (-.36, .007), (.36, .007), (.48, .004), (.5, -.007)) if FULL
                                                            else ((-.5, -.007), (-.38, .007), (.38, .007), (.5, -.007)))])
        ns.append(n)
    grid("rubber", rows + rows[:1] if closed else rows, ns)


rims = {k: inner_rims(o) for k, o in [("Body", body), *doors.items()]}
step_ = 45 if FULL else 110
for sg, dn in ((1, "Door0"), (-1, "Door1")):
    way = [(DF["x1"], h_) for h_ in (905, 1360)] + [(DF["x1"], DF["h1"] - 4), (U.DOOR_EDGE[-1][0] + 6, DF["h1"] - 4)] + [q for q in U.DOOR_EDGE[::-1][1:]] + [(DF["x0"], 735)]
    way = [q for a, b in zip(way, way[1:]) for q in densify([a, b], step_)[:max(1, int((Vector(b) - Vector(a)).length / step_))]] + way[-1:]
    weather(lambda X, H: on_side(X, H, sg), way, rims[dn], rims["Body"])
weather(lambda X, H: on_side(X, H, -1), densify(rounded([(x_, max(h_, 508)) for x_, h_ in side_poly], 10, 2), step_), rims["Door2"], rims["Body"], True)
r_ = [(DR["s"], DR["h0"]), (DR["s"], DR["h1"]), (-DR["s"], DR["h1"]), (-DR["s"], DR["h0"])]
weather(on_rear, densify(rounded(r_, 12, 2), step_), rims["Door3"] + rims["Door4"], rims["Body"], True)
parts["Body"].append(mk.done("Weather", label="BODY", fix=False))
weather(on_rear, [(0, DR["h0"] + 12 + (DR["h1"] - DR["h0"] - 24) * k / 12) for k in range(13)], rims["Door3"], rims["Door4"])
parts["Door3"].append(mk.done("Weather", label="BODY", fix=False))

# съёмная крышка кожуха: край лежит на площадках, спереди и сзади её подпирают язычки; по бокам снизу защёлки-барашки (8.jpg)
D3 = [WALL_D * k / ND for k in range(ND + 1)]
zs = spread([LZ0 + q for q in ((.0005, .004, .008, .012) if FULL else (.0005, .006, .012))] + [DZ - DHZ + q for q in D3] + [DZ + DHZ - q for q in D3[::-1]]
            + ([1.20, 1.23, 1.26, 1.29, 1.315] if FULL else [1.22, 1.27, 1.31]) + [LE - q for q in ((.012, .008, .004, .0015, 0) if FULL else (.012, .005, 0))], .045 if FULL else .12)
shell_of(zs, LIP, FWD, -FWD)
for sg in (1, -1):
    for z_ in (LZ0 + .16, LZ1 - .13):
        x_ = section(z_, LIP)[-1].x
        slab("bright", (sg * (x_ - .004), LIP, z_ - .010), (sg * (x_ + .026), LIP + .002, z_ + .010))
        mk.turned("bright", (sg * (x_ + .014), LIP + .002, z_), YV, ((0, .004), (.012, .004)), 8, 0)
        mk.turned("black", (sg * (x_ + .014), LIP + .012, z_), YV, ((0, .008), (.004, .0125), (.012, .0125), (.015, .009)), 14 if FULL else 8, 0)
        wing = (sg * (x_ + .014) - .004, LIP + .016, z_ - .018), (sg * (x_ + .014) + .004, LIP + .030, z_ + .018)
        mk.soft("black", *wing, .003) if FULL else slab("black", *wing)
parts["Hood"].append(mk.done("Lid", label="BODY", fix=False))


# ------------------------------------------------------------------ Ходовая. Строится в осях физики (узел Chassis в сцене):
# x_ф = −x, y_ф = y + 0,0561, z_ф = −(z + 0,1324). Вперёд — −z_ф. Каждая часть — от своей точки вращения.
def phys(X, H, S=0.0):
    x, y, z = U.game(X, H, S)
    return Vector((-x, y + .0561, -(z + .1324)))


HUB = U.HUB_Y + .0561                      # 0,377 — центр колеса в осях физики
WX = U.TRACK / 2000                        # 0,7325
ZFp, ZRp = phys(U.XF, 0).z, phys(U.XR, 0).z
DIFF_X = .146                              # редукторы и карданы смещены вправо, как на машине
chassis = {}


def part(name, pivot):
    """Собрать часть ходовой: координаты уже в осях физики, начало — pivot."""
    o = mk.done(name, origin=tuple(pivot), label="CHASSIS")
    chassis[name] = (o, Vector(pivot))
    return o


# --- Колесо 225/75R16 на стальном диске 6½J×16 (фото 14–17): снаружи — +x, ось вращения x, начало — центр ступицы.
# Всё дальше 0,220 м от оси — покрышка, всё ближе 0,215 — диск: между ними TireLook.RIM_CUT режет колесо до голого диска.
# Материалы свои, в атлас ходовой не пекутся: Tire — повторяющийся рисунок tools/make_tire.py, Disc и Nut — ровный цвет.
RT = tm.RT                                 # радиус по шашкам
SEG = 96 if FULL else 48                   # окружность шины: спущенную сплющивает шейдер, на редкой сетке углы
STUD_R = .06985                            # разболтовка 5×139,7 (справочник)
STUD_A = [2 * math.pi * k / 5 for k in range(5)]    # шпилька сверху: углы одинаковы на правых и на развёрнутых левых колёсах
MOUNT = .040                               # вылет ET40: привалочная плоскость диска (подпись к фото диска)


def rap(x, r, a):
    """Точка тела вращения вокруг x: a — угол от верха."""
    return (x, r * math.cos(a), r * math.sin(a))


def mesh(mat, pts, faces, uv=None):
    """Готовые грани; обход — против часовой, если смотреть снаружи. uv — развёртка углов каждой грани."""
    b = len(mk.V)
    if uv:
        g = len(mk.F)
        mk.FUV.update((g + i, q) for i, q in enumerate(uv))
    mk.V.extend(pts)
    mk.F.extend((tuple(b + i for i in f), mat) for f in faces)


def arcs(prof):
    """Длина профиля от начала до каждой точки."""
    s = [0]
    for p, q in zip(prof, prof[1:]):
        s.append(s[-1] + math.dist(p, q))
    return s


def rev(mat, prof, n, closed=False, uv=None):
    """Поверхность вращения вокруг x по профилю (x, r). Профиль идёт к +x — видна снаружи, к −x — изнутри.
    uv(доля оборота, точка профиля) — развёртка."""
    m = len(prof)
    at = [(k, i) for k in range(n) for i in range(m if closed else m - 1)]
    mesh(mat, [rap(x, r, 2 * math.pi * k / n) for k in range(n) for x, r in prof],
         [(k * m + i, (k + 1) % n * m + i, (k + 1) % n * m + (i + 1) % m, k * m + (i + 1) % m) for k, i in at],
         uv and [tuple(uv(q / n, prof[j % m]) for q, j in ((k, i), (k + 1, i), (k + 1, i + 1), (k, i + 1))) for k, i in at])


# Каркас шины: боковина от борта до зубцов плеча с тонкими ободками, дальше — тёмное дно канавок.
flank = [(.0820, .2200), (.0905, .2212), (.0985, .2285), (.1000, .2370), (.1060, .2580), (.1133, .2930), (.1134, .3220), (.1112, .3410)]
if FULL:
    flank = [(.0820, .2200), (.0905, .2212), (.0985, .2285), (.1008, .2350), (.0994, .2390), (.1016, .2450), (.1062, .2590), (.1074, .2602), (.1074, .2622), (.1070, .2634),
             (.1108, .2770), (.1133, .2930), (.1140, .3080), (.1134, .3220), (.1121, .3330), (.1132, .3345), (.1132, .3375), (.1112, .3410)]
crown = [flank[-1], (.1035, .3485), (.0950, .3560), (.0860, .3615), (.0400, .3655)] if FULL else [flank[-1], (.0950, .3560), (.0400, .3655)]
wall = lambda u, t: (u, tm.v_of("wall", t))                    # t: 0 — дно канавки, 1 — у шашки
for s_ in (1, -1):                         # надпись читается с обеих сторон: справа налево угол растёт только на наружной
    p_ = flank if s_ < 0 else flank[::-1]
    rev("tire", [(s_ * x, r) for x, r in p_], SEG, uv=lambda t, q: (-s_ * t, tm.v_of("flank", (q[1] - tm.R0) / (tm.R1 - tm.R0))))
rev("tire", [(-x, r) for x, r in crown] + [(0, .3660)] + crown[::-1], SEG, uv=lambda t, q: wall(t * 2, 0))
n = SEG // 8                               # донце борта: сегменты-хорды закрывают щель 5 мм между бортом (0,220) и закраиной (0,215)
for sx in (1, -1):
    for k in range(0, SEG, n // 2):
        x_ = sx * (.0815 - (.0006 if k // (n // 2) % 2 else 0))
        f = [rap(x_, .2200, 2 * math.pi * (k + i) / SEG) for i in range(n + 1)]
        mesh("tire", f if sx > 0 else f[::-1], [tuple(range(n + 1))], [[wall(0, 0)] * (n + 1)])


# Протектор по фото 14 и 17: пять рядов, косые поперечные канавки, плечевые шашки зубцами заходят на боковину; снизу и сверху узор
# одинаков (центральная симметрия). Шаг ≈ 51 мм, канавки 7–8 мм, глубина 10–12 мм. Ламели — на картинке.
def slant(x):
    """Сдвиг канавки по окружности на ширине x, м: в середине круто, к плечам почти поперёк."""
    return math.copysign(min(abs(x), .057) * .42 + max(abs(x) - .057, 0) * .12, x)


def block(row, k, shift, top, base, zig=0.0):
    """Шашка k ряда row: top и base — точки (x, r) поперёк ряда от середины шины наружу; zig — излом продольных стенок."""
    a0, m, sl, y, wide = tm.PITCH * (k + shift), len(top), .0016 / RT, arcs(top), tm.ROWS[row]
    st = [(0, 0), (.5, zig), (1, 0)] if FULL else [(0, 0), (1, 0)]
    at = lambda x, r, s, e=0.0: rap(x, r, a0 + slant(x) / RT + tm.LONG * s + e)
    U_ = lambda s: (k + s * tm.LONG / tm.PITCH) / tm.PER
    flip, out = top[0][0] > top[-1][0], len(top) > 2           # у плеча наружный край сходит на нет — стенки там нет
    def quad(p, uv):
        mesh("tire", p[::-1] if flip else p, [(0, 1, 2, 3)], [uv[::-1] if flip else uv])
    for (s0, z0), (s1, z1) in zip(st, st[1:]):
        for i in range(m - 1):
            (xa, ra), (xb, rb) = top[i], top[i + 1]
            za, zb = (1, 1) if not out else (1 if i == 0 else 0, 0)            # у плеча ломается только внутренний край
            quad([at(xa + z0 * za, ra, s0), at(xa + z1 * za, ra, s1), at(xb + z1 * zb, rb, s1), at(xb + z0 * zb, rb, s0)],
                 [(U_(s), tm.v_of(row, q / wide)) for s, q in ((s0, y[i]), (s1, y[i]), (s1, y[i + 1]), (s0, y[i + 1]))])
        for i in (0,) if out else (0, m - 1):                  # продольные стенки
            (xt, rt), (xb, rb) = top[i], base[i]
            q = [at(xb + z0, rb, s0), at(xb + z1, rb, s1), at(xt + z1, rt, s1), at(xt + z0, rt, s0)]
            w = [wall(U_(s0), .1), wall(U_(s1), .1), wall(U_(s1), 1), wall(U_(s0), 1)]
            quad(q if i == 0 else q[::-1], w if i == 0 else w[::-1])
    for s, e in ((0, -sl), (1, sl)):                           # торцы
        for i in range(m - 1):
            q = [at(*base[i], s, e), at(*top[i], s), at(*top[i + 1], s), at(*base[i + 1], s, e)]
            w = [wall(y[i] * 2, .1), wall(y[i] * 2, 1), wall(y[i + 1] * 2, 1), wall(y[i + 1] * 2, .1)]
            quad(q if s == 0 else q[::-1], w if s == 0 else w[::-1])


SHOULDER = [(.0605, RT - .0012), (.0930, .3728), (.1040, .3655), (.1096, .3540), (.1115, .3405)] if FULL else [(.0605, RT - .0012), (.0940, .3722), (.1078, .3590), (.1115, .3405)]
FOOT = [(.0585, .3630), (.0890, .3595), (.0965, .3540), (.1030, .3480), (.1090, .3405)] if FULL else [(.0585, .3630), (.0890, .3590), (.0975, .3520), (.1090, .3405)]
for k in range(tm.BLOCKS):
    block("mid", k, 0, [(-.0165, RT - .0002), (.0165, RT - .0002)], [(-.0185, .3645), (.0185, .3645)], .0022)
    for sx in (1, -1):
        block("side", k, .5, [(sx * .0215, RT), (sx * .0535, RT - .0008)], [(sx * .0195, .3645), (sx * .0555, .3635)], -.0022 * sx)
        block("shoulder", k, sx * .22, [(sx * x, r) for x, r in SHOULDER], [(sx * x, r) for x, r in FOOT], .0022 * sx)

# Обод 6½J×16: закраины до 0,215, посадочные полки ∅406, ступеньки к ручью (на фото три светлых кольца); лист 3,5 мм, замкнутый профиль.
out_ = [(-.0935, .2085), (-.0928, .2132), (-.0885, .2150), (-.0845, .2128), (-.0826, .2060), (-.0800, .2032), (-.0560, .2008), (-.0300, .1990),
        (-.0120, .1862), (.0400, .1862), (.0480, .1960), (.0540, .1998), (.0790, .2032), (.0826, .2060), (.0845, .2128), (.0885, .2150), (.0928, .2132), (.0935, .2085)]
in_ = [(.0905, .2085), (.0868, .2095), (.0850, .2030), (.0815, .1995), (.0660, .1985), (.0630, .1950), (.0560, .1935), (.0520, .1890), (.0420, .1826), (-.0135, .1826), (-.0310, .1955),
       (-.0800, .1995), (-.0850, .2030), (-.0868, .2095), (-.0905, .2085)]
if not FULL:                               # potato: без перегибов, которых с двух метров не видно
    out_ = [q for q in out_ if abs(q[0]) not in (.0935, .0826, .0480) and q[0] != -.0560]
    in_ = [q for q in in_ if abs(q[0]) not in (.0868, .0560)]
rev("disc", out_ + in_, 64 if FULL else 38, True)

# Диск: глубокая чаша с гайками, высокое выпуклое кольцо почти вровень с закраиной, десять окон-шестиугольников на его скате.
# Размеры сняты с выпрямленных фото 14–17: край чаши ∅240, середина окон ∅310, окно 48 × 36 мм.
# Ступица в игре не крутится вместе с колесом, поэтому лицевая сторона центра вынесена на 14 мм: неподвижные шпильки
# (до 0,053) остаются за ней при любом угле, а не ходят между гайками.
NUT_X = MOUNT + .014
WIN = {.1720: .090, .1675: .145, .1560: .165, .1435: .140, .1375: .080}                    # радиус → полуширина окна (угол): углы скруглены
WIN.update({r - .0015: w for r, w in WIN.items()})                                         # то же на изнанке
if not FULL:
    WIN = {.1720: .125, .1560: .162, .1375: .115, .1705: .125, .1545: .162, .1360: .115}
STEP_ = 2 * math.pi / 10
cols = []                                  # столбцы сетки: (номер окна, доля полуширины или None — середина перемычки)
for k in range(10):
    cols += [(k, u) for u in ((-1, -.5, .5, 1, .33, None, -.33) if FULL else (-1, 1, None))]
face = [(.0180, .1835), (.0340, .1822), (.0480, .1790), (.0580, .1757), (.0665, .1720), (.0740, .1675), (.0835, .1560), (.0873, .1435), (.0882, .1375), (.0890, .1290), (.0880, .1225),
        (.0850, .1182), (.0790, .1152), (.0640, .1085), (.0575, .1035), (NUT_X, .0960), (NUT_X, .0870), (NUT_X, .0610), (NUT_X, .0545)]
back = [(MOUNT, .0545), (MOUNT, .0975), (.0500, .1055), (.0650, .1130), (.0780, .1185), (.0850, .1260), (.0846, .1360), (.0837, .1420), (.0800, .1545), (.0706, .1660), (.0635, .1705), (.0440, .1765), (.0140, .1810)]
if not FULL:
    face = [q for q in face if q[1] not in (.1822, .1757, .1675, .1435, .1290, .1152, .1035)]
    back = [q for q in back if q[1] not in (.1055, .1185, .1420, .1660)]


win = lambda r: any(abs(q - r) < 1e-6 for q in WIN)


def disc_ring(x, r):
    row = []
    for k, u in cols:
        w = next((w for q, w in WIN.items() if abs(q - r) < 1e-6), .125)
        if u is None:
            a = STEP_ / 2
        elif u == .33:                     # перемычка: между краем окна и серединой
            a = w + (STEP_ / 2 - w) * .5
        elif u == -.33:
            a = STEP_ - w - (STEP_ / 2 - w) * .5
        else:
            a = u * w
        a += k * STEP_
        d = abs((a + math.pi / 5) % (2 * math.pi / 5) - math.pi / 5)               # угол до ближайшей гайки
        xx = x
        if x == NUT_X and .058 < r < .090:                # выштамповка между гайками приподнята
            xx += .0070 * min(1, max(0, (math.degrees(d) - 10) / 9))
        row.append(rap(xx, r, a))
    return row


hole = lambda j: cols[j][1] in (-1, -.5, .5)               # от этого столбца до следующего — окно
def disc_side(prof):
    n, P = len(cols), [disc_ring(*q) for q in prof]
    mesh("disc", [p for q in P for p in q], [(i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j)
         for i in range(len(prof) - 1) for j in range(n) if not (win(prof[i][1]) and win(prof[i + 1][1]) and (hole(j) if FULL else cols[j][1] == -1))])


disc_side(face)
disc_side(back)
F_, B_ = [[disc_ring(*q) for q in s if win(q[1])] for s in (face, back[::-1])]
for k in range(10):                        # стенки окон
    j = [i for i, c in enumerate(cols) if c[0] == k and c[1] in (-1, -.5, .5, 1)]
    fr, bk = [[S[0][i] for i in j] + [q[j[-1]] for q in S[1:-1]] + [S[-1][i] for i in reversed(j)] + [q[j[0]] for q in S[-2:0:-1]] for S in (F_, B_)]
    m = len(fr)
    mesh("disc", fr + bk, [(i, (i + 1) % m, m + (i + 1) % m, m + i) for i in range(m)])
# Гайки M14 на 22, сквозные: шпилька видна в тёмном отверстии
for a in STUD_A:
    c = Vector(rap(NUT_X, STUD_R, a))
    mk.turned("nut", c, (1, 0, 0), ((-.001, .0150), (.0035, .0142), (.0035, .0120)), 14 if FULL else 8, 0, False)          # конус-шайба
    mk.turned("nut", c, (1, 0, 0), ((.0030, .0127), (.0185, .0127), (.0203, .0110)), 6, 0)
    mk.turned("disc", c, (1, 0, 0), ((.0200, .0088), (.0207, .0084)), 12 if FULL else 6, 0)
    mk.turned("nut", c, (1, 0, 0), ((.0200, .0062), (.0218, .0060), (.0226, .0045)) if FULL else ((.0200, .0062), (.0222, .0056)), 10 if FULL else 5, 0)
# Фланец ступицы с двенадцатью болтами крутится вместе с колесом и накрывает неподвижную ступицу с зазором 2 мм. Сквозь отверстие
# в нём выходит гладкий конец ступицы: сзади короткий, спереди муфта (drum) — он круглый, и что он не крутится, не видно.
cap = [(.0545, .0595), (.0575, .0588), (.0590, .0545), (.0860, .0540), (.0875, .0562), (.0965, .0562), (.0978, .0548), (.0978, .0310), (.0950, .0292)]
if not FULL:
    cap = [(.0545, .0590), (.0585, .0545), (.0860, .0540), (.0875, .0560), (.0978, .0555), (.0978, .0292)]
rev("disc", cap, 32 if FULL else 20)
rev("disc", [(.0955, .0292), (.0955, .0520), (.0402, .0520), (.0402, .0550)], 18 if FULL else 12)
mk.bolts("disc", [Vector(rap(.0975, .0465, 2 * math.pi * (k + .5) / 12)) for k in range(12)], (1, 0, 0), .0078, .0075)
if FULL:                                   # концы шпилек в гайках фланца
    for k in range(12):
        mk.turned("disc", Vector(rap(.1045, .0465, 2 * math.pi * (k + .5) / 12)), (1, 0, 0), ((0, .0042), (.0028, .0038)), 6, 0)
a = math.pi * .3                           # вентиль: в полке обода между окнами
mk.tube("disc", [rap(.0600, .1960, a), rap(.0700, .1905, a), rap(.0900, .1880, a)], [.0065, .0045, .0042], 8 if FULL else 5)
if FULL:                                   # балансировочный грузик на закраине (фото 14)
    mk.tube("nut", [rap(.0925, .2085, a + 1.2 + q * .03) for q in range(6)], [.0025, .0042, .0042, .0042, .0042, .0025], 6)
# Обход граней задан явно: у хорд борта «наружу» не определено, поэтому без пересчёта нормалей (не part, а то же с fix=False)
chassis["Wheel"] = (mk.done("Wheel", label="CHASSIS", fix=False), Vector((0, 0, 0)))


# --- Тормозной барабан, щит, ступица и шпильки (фото hub_drum_big, list_hub). Общие для обоих мостов.
def drum(c, sg, front=False):
    """c — центр колеса, sg — сторона (+1 — наружу к +x). Наружу до привалочной плоскости 0,040; радиус не больше 0,155."""
    ax, S1, S2 = Vector((sg, 0, 0)), 40 if FULL else 24, 24 if FULL else 14
    at = lambda d, r, a: c + Vector((sg * d, r * math.cos(a), r * math.sin(a)))
    def ring(mat, prof, n, caps=True):     # точка (d, r, 1) — только для full; торцы не видны, но у открытой поверхности Blender путает лицо с изнанкой
        mk.turned(mat, c, ax, [q[:2] for q in prof if FULL or len(q) == 2], n, 0, caps)
    # щит: штампованный лист с отбортовкой навстречу барабану
    ring("steel", ((-.0290, .1505, 1), (-.0290, .1548), (-.0375, .1548, 1), (-.0400, .1515), (-.0400, .1180), (-.0440, .1120), (-.0440, .0450)), S1)
    # барабан: бурт у щита, гладкий пояс, наружный край, утопленный торец с рёбрами, площадка под диск
    ring("cast", ((-.0270, .1465), (-.0265, .1540), (-.0160, .1540), (-.0140, .1520, 1), (-.0125, .1455), (.0200, .1440, 1), (.0270, .1425), (.0290, .1395, 1),
                  (.0290, .1330), (.0225, .1300), (.0245, .0960), (.0365, .0915), (.0385, .0890, 1), (.0385, .0480)), S1)
    fins = 24 if FULL else 15
    for k in range(fins):                  # радиальные рёбра торца
        a = 2 * math.pi * (k + .5) / fins
        t = Vector((0, -math.sin(a), math.cos(a))) * (.0017 if FULL else .0024)
        lo, hi = [at(.0222, .1315, a), at(.0240, .0950, a)], [at(.0282, .1315, a), at(.0290, .0950, a)]
        p = [lo[0] - t * 1.5, lo[1] - t * 1.5, hi[1] - t, hi[0] - t, hi[0] + t, hi[1] + t, lo[1] + t * 1.5, lo[0] + t * 1.5]
        mesh("cast", [tuple(v) for v in p], [(0, 1, 2, 3), (3, 2, 5, 4), (4, 5, 6, 7)])
    # шпильки M14×1,5 на тех же углах, что гайки колеса; короче настоящих (15 мм вместо 30), чтобы не торчали сквозь диск; резьба — кольцами
    for a in STUD_A:
        pr = [(.0370, .0070)] + ([(.0400 + i * .0024 + d, q) for i in range(5) for d, q in ((0, .0070), (.0012, .0061))] if FULL else []) + [(.0516, .0070), (.0530, .0056)]
        mk.turned("chrome", at(0, STUD_R, a), ax, pr, 8 if FULL else 6, 0)
    for k in range(3):                     # винты барабана: потайные, со шлицем
        o = at(.0383, STUD_R, STUD_A[0] + math.pi / 5 + k * 4 * math.pi / 5)
        mk.turned("steel", o, ax, ((0, .0085), (.0007, .0080)), 12 if FULL else 6, 0)
        if FULL:
            u = Vector((0, .0070, 0))
            mk.tube("black", [o + ax * .0004 + u, o + ax * .0004 - u], .0007, 4)
    bolts = lambda mat, q, d, r, rr, h, dr=1: mk.bolts(mat, [at(d, r, 2 * math.pi * (k + .5) / q) for k in range(q)], ax * dr, rr, h)
    if front:                              # передняя: короткая ступица и муфта отключения; её ручка выходит сквозь фланец колеса (фото 14, 17)
        ring("cast", ((.0370, .0535, 1), (.0400, .0500), (.0660, .0495), (.0670, .0470), (.0680, .0470, 1), (.0685, .0500), (.0750, .0500), (.0760, .0330)), S2)
        ring("black", ((.0745, .0350), (.0900, .0345), (.0925, .0310), (.0930, .0250)), 20 if FULL else 12)
        ring("disc", ((.0900, .0274), (.1040, .0270), (.1060, .0236), (.1270, .0230), (.1295, .0212)), 28 if FULL else 14)
        ring("alu", ((.1290, .0185), (.1302, .0180)), 24 if FULL else 14)
        bolts("steel", 6, .0755, .0420, .0065, .0055)
        for k in range(18 if FULL else 0):                                             # накатка муфты
            a = 2 * math.pi * k / 18
            t = Vector((0, -math.sin(a), math.cos(a))) * .0022
            p = [at(.0765, .0345, a) - t, at(.0765, .0372, a), at(.0765, .0345, a) + t, at(.0885, .0340, a) - t, at(.0885, .0367, a), at(.0885, .0340, a) + t]
            mesh("black", [tuple(v) for v in p], [(0, 1, 4, 3), (1, 2, 5, 4), (3, 4, 5)])
    else:                                  # задняя: длинный цилиндр, фланец полуоси на шести болтах
        ring("cast", ((.0370, .0535, 1), (.0400, .0500), (.0770, .0495), (.0780, .0475), (.0790, .0475, 1), (.0795, .0498), (.0865, .0498), (.0880, .0480)), S2, True)
        bolts("steel", 6, .0880, .0385, .0085, .0055)
        ring("disc", ((.0870, .0274), (.1080, .0268), (.1105, .0240)), 28 if FULL else 14)                           # конец ступицы сквозь фланец колеса (фото 15, 16)
        ring("alu", ((.1100, .0215), (.1114, .0205)), 24 if FULL else 14)
        ring("disc", ((.1110, .0040), (.1118, .0036)), 8 if FULL else 6)
        ring("cast", ((-.0720, .0460), (-.0700, .0600), (-.0560, .0600, 1), (-.0540, .0740), (-.0435, .0740)), S2)       # фланец балки под щитом
        if FULL:
            bolts("steel", 6, -.0540, .0670, .0065, .0055, -1)
    back = lambda y, z, d=-.0398: c + Vector((sg * d, y, z))
    for z in (-.075, .075):                # регулировочные эксцентрики колодок вверху щита, опорные пальцы внизу
        if FULL:
            mk.turned("steel", back(.095, z, -.042), -ax, ((-.004, .0125), (.0020, .0125)), 10, 0)
            mk.bolts("steel", [back(-.112, z * .35)], -ax, .0085, .0080)
        mk.bolts("steel", [back(.095, z, -.0400 if not FULL else -.0440)], -ax, .0095, .0090)
    mk.turned("cast", back(.118, 0, -.038), -ax, ((0, .0190), (.0070, .0180), (.0090, .0110)), 12 if FULL else 7, 0)     # прилив колёсного цилиндра
    mk.bolts("steel", [back(.118, 0, -.046)], -ax, .0075, .0130)                       # штуцер
    if FULL:                               # болты цилиндра и штуцер прокачки
        mk.bolts("steel", [back(.122, z) for z in (-.026, .026)], -ax, .0062, .0055)
        mk.tube("chrome", [back(.133, .012), back(.135, .012, -.056)], [.0042, .0028], 6)

# --- Помощники ходовой и днища
FB = .003 if FULL else 0                   # фаска брусков только в full


def bar(mat, a, b_, b=None):
    """Брусок по двум любым углам; фаска — только в full."""
    lo, hi = [min(p, q) for p, q in zip(a, b_)], [max(p, q) for p, q in zip(a, b_)]
    pr = [(lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])]
    mk.loft(mat, [[(x, y, z) for x, y in pr] for z in (lo[2], hi[2])], bevel=FB if b is None else b)


def bend(path, r=.05, n=None):
    """Ломаная со скруглёнными углами — для трубок и труб."""
    n = n or (6 if FULL else 2)
    p = [Vector(q) for q in path]
    out = [p[0]]
    for a, b, c in zip(p, p[1:], p[2:]):
        s, e = b + (a - b).normalized() * min(r, (a - b).length * .45), b + (c - b).normalized() * min(r, (c - b).length * .45)
        out += [s * (1 - t) ** 2 + b * 2 * t * (1 - t) + e * t * t for t in (k / n for k in range(n + 1))]
    return out + [p[-1]]


def polar(c, r, n, axis, a0=0.0):
    """n точек по окружности вокруг оси x или z — под болты."""
    out = []
    for k in range(n):
        a = a0 + 2 * math.pi * k / n
        u, v = r * math.cos(a), r * math.sin(a)
        out.append(Vector(c) + (Vector((0, u, v)) if axis == "x" else Vector((u, v, 0))))
    return out


SEG = 28 if FULL else 16                   # литьё
LEAF_T = .084                              # пакет рессоры: 14 листов по 6 мм (справочник); в potato 7 по 12
F_DIFF = .235                              # редуктор переднего моста: 229 мм вправо от оси (чертёж 3741, вид спереди)


def diff(x, z, fwd, r):
    """Разъёмный картер редуктора (чертёж 3741): две половины с фланцем поперёк моста, горловина и фланец хвостовика."""
    mk.turned("cast", (x, HUB, z), (1, 0, 0), ((-.165, .050), (-.120, r * .52), (-.065, r * .86), (-.025, r * .97), (-.013, r * .97), (-.013, r + .010),
              (.013, r + .010), (.013, r * .97), (.045, r * .90), (.082, r * .52), (.112, .050)), SEG, 0)
    for s in (1, -1) if FULL else (1,):                                 # болты разъёма (в potato головки с одной стороны)
        mk.bolts("zinc", polar((x + s * .013, HUB, z), r + .001, 12 if FULL else 10, "x", .2), (s, 0, 0), .0075, .007)
    a = Vector((0, 0, fwd))
    nose = .188 if z < 0 else .232                                      # конец фланца хвостовика под фланцем кардана
    mk.turned("cast", (x, HUB, z), a, ((.08, .085), (nose - .075, .066), (nose - .055, .062), (nose - .055, .074), (nose - .040, .074), (nose - .040, .045),
              (nose - .024, .040)), SEG, 0)
    mk.bolts("zinc", [q + a * (nose - .040) for q in polar((x, HUB, z), .064, 6, "z")], a, .006, .006)
    mk.turned("steel", (x, HUB + .006, z), a, ((nose - .03, .032), (nose - .012, .032), (nose - .012, .054), (nose, .054)), 16, 0)
    if FULL:                                                            # рёбра горловины, пробки налива и слива
        for q in polar((0, 0, 0), 1, 4, "z", math.pi / 4):
            c = Vector((x, HUB, z)) + q * .070
            mk.loft("cast", [[c + a * d + q * h + q.cross(a) * w for w, h in ((-.004, -.02), (.004, -.02), (.004, t), (-.004, t))]
                             for d, t in ((.09, .022), (nose - .055, .002))], bevel=0)
    mk.turned("zinc", (x + .055, HUB - .03, z - fwd * r * .80), (0, 0, -fwd), ((0, .014), (.012, .013)), 6, 0)
    mk.turned("zinc", (x + .02, HUB - r * .93, z), (0, -1, 0), ((0, .014), (.010, .013)), 6, 0)


def seat(x, z, r):
    """Площадка рессоры на чулке: щёки держат пакет, стремянки притянуты снизу подкладкой с гайками.
    Верх стремянок ходит вместе с рессорой, низ — здесь: стык спрятан в щеках."""
    bar("cast", (x - .038, HUB - .01, z - .062), (x + .038, HUB + .055, z + .062))
    for s in (1, -1):
        bar("cast", (x + s * .0245, HUB + .053, z - .046), (x + s * .037, HUB + .088, z + .046))
        for dz in (-.055, .055):
            mk.tube("zinc", [(x + s * .030, HUB - r - .034, z + dz), (x + s * .030, HUB + .075, z + dz)], .0058, 6)
            mk.turned("zinc", (x + s * .030, HUB - r - .014, z + dz), (0, -1, 0), ((0, .0115), (.011, .0115)), 6, 0)
    bar("steel", (x - .043, HUB - r - .014, z - .070), (x + .043, HUB - r + .004, z + .070))


def pipe_on_axle(x0, x1, z, r):
    """Тормозная трубка поверх чулка со скобами."""
    mk.tube("zinc", [(x0, HUB + r + .004, z), (x1, HUB + r + .004, z)], .0035, 6 if FULL else 4)
    for t in (.12, .88) if not FULL else (.1, .37, .63, .9):
        x = x0 + (x1 - x0) * t
        if FULL:
            mk.turned("steel", (x - .006, HUB, z), (1, 0, 0), ((0, r + .0095), (.012, r + .0095)), 18, 0)
        else:
            bar("steel", (x - .006, HUB + r - .004, z - .010), (x + .006, HUB + r + .0095, z + .010))


# --- Передний мост: разъёмный картер справа, чулки, площадки рессор, шаровые опоры, рулевая трапеция. Барабаны — на кулаках.
mk.tube("cast", [(-WX + .14, HUB, ZFp), (F_DIFF - .12, HUB, ZFp)], .045, 14)
mk.tube("cast", [(F_DIFF + .09, HUB, ZFp), (WX - .14, HUB, ZFp)], .045, 14)
diff(F_DIFF, ZFp, 1, .138)                 # просвет под картером 220 мм (чертёж 3741)
mk.tube("steel", [(.05, HUB + .04, ZFp), (.05, HUB + .066, ZFp)], .006, 6)                                     # сапун
mk.turned("zinc", (.05, HUB + .066, ZFp), (0, 1, 0), ((0, .010), (.014, .009)), 8, 0)
TR = Vector((0, HUB - .06, ZFp + .16))     # поперечная рулевая тяга — позади моста, концы у рычагов кулаков
mk.tube("steel", [TR + Vector((s * (WX - .16), 0, 0)) for s in (-1, 1)], .0165, 10)
for sg in (1, -1):
    e = TR + Vector((sg * (WX - .10), 0, 0))
    mk.tube("steel", [e - Vector((sg * .085, 0, 0)), e], .0205 if FULL else .020, 10)                          # наконечник с резьбой
    if FULL:
        mk.turned("zinc", e - Vector((sg * .098, 0, 0)), (sg, 0, 0), ((0, .023), (.013, .023)), 6, 0)         # контргайка
        mk.turned("rubber", e + Vector((0, .018, 0)), (0, 1, 0), ((0, .021), (.008, .019), (.014, .011)), 12, 0)
    mk.turned("steel", e - Vector((0, .024, 0)), (0, 1, 0), ((0, .020), (.004, .025), (.036, .025), (.042, .017), (.060, .010)), 12, 0)
    seat(sg * .40, ZFp, .045)
    c = (sg * (WX - .14), HUB, ZFp)        # шаровая опора: фланец с болтами и шар под кулаком
    mk.turned("cast", (c[0] - sg * .045, c[1], c[2]), (sg, 0, 0), ((0, .052), (.012, .075), (.024, .075), (.024, .060), (.045, .078), (.075, .090),
              (.105, .088), (.130, .070)), SEG, 0)
    if FULL:
        mk.bolts("zinc", polar((c[0] - sg * .034, HUB, ZFp), .066, 6, "x"), (-sg, 0, 0), .006, .006)
    bar("cast", (sg * .462, HUB - .008, ZFp + .02), (sg * .472, HUB + .056, ZFp + .108))                       # кронштейн амортизатора
    mk.tube("steel", [(sg * .463, HUB + .03, ZFp + .09), (sg * .532, HUB + .03, ZFp + .09)], .008, 8)
    if FULL:
        mk.turned("zinc", (sg * .526, HUB + .03, ZFp + .09), (sg, 0, 0), ((0, .013), (.010, .012)), 6, 0)
# рычаг левого кулака: к нему приходит продольная тяга (высокий палец — запас на ход подвески)
mk.tube("cast", [(-.585, HUB + .075, ZFp), (-.545, HUB + .085, ZFp - .012), (-.500, HUB + .075, ZFp - .020)], [.020, .016, .018], 8)
mk.turned("cast", (-.500, HUB + .005, ZFp - .020), (0, 1, 0), ((0, .010), (.006, .015), (.085, .017), (.095, .013)), 10, 0)
pipe_on_axle(-.33, .10, ZFp, .045)
if FULL:
    mk.tube("rubber", bend([(-.33, HUB + .049, ZFp), (-.345, HUB + .075, ZFp + .06), (-.45, HUB + .07, ZFp + .055), (-.52, HUB + .06, ZFp + .02)], .03), .005, 6)
part("Axle_F", (0, HUB, ZFp))
for nm, sg in (("Hub_FL", -1), ("Hub_FR", 1)):
    c = Vector((sg * WX, HUB, ZFp))
    ax = Vector((sg, 0, 0))
    drum(c, sg, True)
    N_ = 26 if FULL else 16
    # поворотный кулак: чаша поверх шаровой опоры балки, обойма сальника с болтами, фланец цапфы под щитом
    cup = ((-.1330, .0935), (-.1330, .1010), (-.1270, .1010), (-.1260, .0985), (-.0800, .0985), (-.0620, .0860), (-.0560, .0740), (-.0540, .0740), (-.0535, .0800), (-.0435, .0800))
    mk.turned("cast", c, ax, cup if FULL else cup[:2] + cup[4:6] + cup[8:], N_, 0, False)
    mk.bolts("steel", [c + Vector((-sg * .1330, .0970 * math.cos(q), .0970 * math.sin(q))) for q in (2 * math.pi * (k + .5) / 8 for k in range(8 if FULL else 0))], -ax, .0050, .0045)
    mk.bolts("steel", [c + Vector((-sg * .0535, .0765 * math.cos(q), .0765 * math.sin(q))) for q in (2 * math.pi * (k + .5) / 6 for k in range(6 if FULL else 0))], -ax, .0060, .0055)
    for sy in (1, -1):                       # шкворни: прилив, крышка на четырёх болтах (в нижней — маслёнка)
        k_ = c + Vector((-sg * .1000, 0, 0))
        up = Vector((0, sy, 0))
        mk.turned("cast", k_, up, ((.0850, .0400), (.1090, .0360)), 14 if FULL else 10, 0, False)
        lid = ((.1080, .0360), (.1085, .0390), (.1170, .0390), (.1190, .0365), (.1195, .0200), (.1245, .0170), (.1250, .0020))
        mk.turned("cast", k_, up, lid if FULL else lid[1:3] + lid[4:6], 14 if FULL else 10, 0)
        mk.bolts("steel", [k_ + up * .1190 + Vector((dx, 0, dz)) for dx in (-.0195, .0195) for dz in (-.0195, .0195)], up, .0062, .0060)
        if FULL and sy < 0:
            mk.tube("steel", [k_ + up * .1240, k_ + up * .1320], [.0040, .0028], 6)
    # рычаг рулевой тяги: от кулака к шарниру поперечной тяги (центр y −0,06, z +0,16)
    e = c + Vector((-sg * .0920, -.0600, .1600))
    path = [c + Vector((-sg * .0900, -.0480, .0650)), c + Vector((-sg * .0920, -.0560, .1100)), e]
    secs = []
    for p, w, h in zip(path, (.0230, .0160, .0140), (.0140, .0100, .0080)):
        secs.append([p + Vector((x, y, 0)) for x, y in ((-w, -h * .6), (-w * .6, -h), (w * .6, -h), (w, -h * .6), (w, h * .6), (w * .6, h), (-w * .6, h), (-w, h * .6))])
    mk.loft("cast", secs, bevel=0)
    mk.turned("cast", e - Vector((0, .0110, 0)), (0, 1, 0), ((0, .0190), (.0020, .0205), (.0200, .0205), (.0220, .0190)) if FULL else ((0, .0200), (.0220, .0200)), 14 if FULL else 10, 0)
    # тормозной шланг: от штуцера щита к кронштейну на раме (конец прежний), с обжатыми наконечниками
    h0, h1 = c + Vector((-sg * .0560, .1180, 0)), c + Vector((-sg * .30, .25, -.05))
    hose = [h0, c + Vector((-sg * .0800, .1290, -.0060)), c + Vector((-sg * .1150, .1560, -.0250)), c + Vector((-sg * .1600, .2020, -.0480)), c + Vector((-sg * .2200, .2360, -.0560)), h1]
    mk.tube("black", hose, .0055, 8 if FULL else 6)
    for a, b in ((h0, hose[1]), (h1, hose[-2])):
        d = (b - a).normalized()
        mk.tube("steel", [a - d * .002, a + d * .018], .0078, 8 if FULL else 6)
    part(nm, c)
# Сошка (вниз и к раме) и продольная тяга с наконечниками. Тяга идёт у рессоры: дальше от рамы её задевало бы повёрнутое колесо.
AP = Vector((-.55, .56, ZFp - .45))
A1, A2 = Vector((-.478, HUB + .075, ZFp - .405)), Vector((-.500, HUB + .040, ZFp - .020))
mk.turned("cast", AP, (1, 0, 0), ((-.020, .017), (-.014, .024), (.014, .024), (.020, .017)), 12, 0)
mk.turned("zinc", AP - Vector((.020, 0, 0)), (-1, 0, 0), ((0, .014), (.010, .013)), 6, 0)
mk.tube("cast", [AP, AP.lerp(A1, .55) + Vector((-.012, 0, 0)), A1], [.017, .015, .014], 8)
mk.tube("steel", [A1, A2], .0135, 10)
for e, d in ((A1, A2 - A1), (A2, A1 - A2)):
    d = d.normalized()
    mk.tube("steel", [e, e + d * .075], .0175, 10)
    mk.turned("steel", e - Vector((0, .022, 0)), (0, 1, 0), ((0, .018), (.004, .023), (.034, .023), (.042, .012)), 12, 0)
    if FULL:
        mk.turned("zinc", e + d * .075, d, ((0, .020), (.010, .020)), 6, 0)
part("ArmF", AP)

# --- Задний мост: такой же разъёмный картер, чулки до барабанов
mk.tube("cast", [(-WX + .07, HUB, ZRp), (DIFF_X - .12, HUB, ZRp)], .048, 14)
mk.tube("cast", [(DIFF_X + .09, HUB, ZRp), (WX - .07, HUB, ZRp)], .048, 14)
diff(DIFF_X, ZRp, -1, .155)                # просвет 205 мм (чертёж 220695)
mk.tube("steel", [(-.10, HUB + .04, ZRp), (-.10, HUB + .069, ZRp)], .006, 6)                                   # сапун
mk.turned("zinc", (-.10, HUB + .069, ZRp), (0, 1, 0), ((0, .010), (.014, .009)), 8, 0)
for sg in (1, -1):
    c = Vector((sg * WX, HUB, ZRp))
    drum(c, sg)
    mk.turned("cast", c - Vector((sg * .115, 0, 0)), (sg, 0, 0), ((0, .050), (.014, .078), (.036, .078)), 16, 0)       # фланец чулка под щитом
    if FULL:
        mk.bolts("zinc", polar(c - Vector((sg * .098, 0, 0)), .066, 6, "x"), (-sg, 0, 0), .006, .006)
    seat(sg * .545, ZRp, .048)
    bar("steel", (sg * .462, HUB - .085, ZRp - .140), (sg * .470, HUB - .040, ZRp - .02))                      # кронштейн амортизатора
    bar("steel", (sg * .462, HUB - .062, ZRp - .070), (sg * .505, HUB - .046, ZRp - .02))
    mk.tube("steel", [(sg * .463, HUB - .06, ZRp - .12), (sg * .520, HUB - .06, ZRp - .12)], .008, 8)
pipe_on_axle(-.49, .0, ZRp + .012, .048)
pipe_on_axle(.25, .49, ZRp + .012, .048)
mk.tube("zinc", bend([(.0, HUB + .052, ZRp + .012), (.035, HUB + .13, ZRp + .06), (DIFF_X, HUB + .171, ZRp + .02), (.215, HUB + .10, ZRp + .06),
                      (.25, HUB + .052, ZRp + .012)], .04), .0035, 6 if FULL else 4)                               # трубка через картер
part("Axle_R", (0, HUB, ZRp))

# --- Рессоры: коренной лист с ушками 1200 мм, остальные вплотную под ним. Сжатие — растяжением по y в игре.
# Высота габарита (0,2935) держится нижним концом центрового болта: он спрятан в чулке моста и ходит с ним.
EYE = .632
SEAT = {ZFp: HUB + .0555, ZRp: HUB + .0555}                                    # верх площадки на мосту
for nm, x_, z_ in (("SpringF_L", -.40, ZFp), ("SpringF_R", .40, ZFp), ("LeafR_L", -.545, ZRp), ("LeafR_R", .545, ZRp)):
    leaves = 14 if FULL else 7
    th = LEAF_T / leaves
    mid = SEAT[z_] + LEAF_T                                            # верх пакета над мостом
    rise = EYE - .012 + .008 - mid                                     # до верха коренного листа у ушка

    def at(z, d):
        """Точка на глубине d под верхом коренного листа: листы — параллельные дуги."""
        s = 2 * rise * z / .36
        n = math.hypot(1, s)
        return mid + rise * z * z / .36 - d / n, z_ + z + d * s / n

    for k in range(leaves):
        half = .588 if k == 0 else .575 - (k - 1) * .455 / (leaves - 2)                  # нижний лист — 240 мм
        m = max(4, round((16 if FULL else 10) * half / .588))
        rings = []
        for i in range(m + 1):
            z = -half + 2 * half * i / m
            (ya, za), (yb, zb) = at(z, k * th + (.0004 if k else 0)), at(z, (k + 1) * th)
            rings.append([(x_ - .0225, ya, za), (x_ + .0225, ya, za), (x_ + .0195, yb, zb), (x_ - .0195, yb, zb)])
        mk.loft("steel", rings, caps=True, bevel=0)
    for z in (-.36, -.17, .17, .36):                                    # хомуты: до последнего листа, который ещё достаёт сюда
        n = sum(1 for k in range(leaves) if (.588 if k == 0 else .575 - (k - 1) * .455 / (leaves - 2)) > abs(z) + .02)
        (ya, za), (yb, zb) = at(z, -.004), at(z, n * th + .004)
        mk.loft("steel", [[(x_ + a, y + dy, zz + dz) for a in (-.0265, .0265) for dy, dz in (((0, -.011), (0, .011)) if a < 0 else ((0, .011), (0, -.011)))]
                          for y, zz in ((ya, za), (yb, zb))], bevel=0)
    for t in (-1, 1):                                                   # ушки коренного листа, втулки, пальцы
        c = Vector((x_ - .0225, EYE - .012, z_ + t * .60))
        mk.turned("steel", c, (1, 0, 0), ((0, .0235), (.045, .0235)), 16 if FULL else 10, 0)
        mk.turned("rubber", c - Vector((.004, 0, 0)), (1, 0, 0), ((0, .017), (.053, .017)), 12 if FULL else 8, 0)
        mk.turned("zinc", c - Vector((.021, 0, 0)), (1, 0, 0), ((0, .0095), (.087, .0095)), 6, 0)
    PIN = EYE + .022                                                    # верхний палец серьги — труба через лонжерон
    for sx in (-.0325, .0325):                                          # серьга на заднем ушке
        mk.loft("steel", [[(x_ + sx + a, q.y, q.z) for q in [Vector((0, y + r * math.sin(b), z_ + .60 + r * math.cos(b)))
                          for y, b0 in ((EYE - .012, math.pi), (PIN, 0)) for b in [b0 + math.pi * i / 4 for i in range(5)]]]
                          for a, r in ((-.003, .018), (.003, .018))], bevel=0)
    mk.turned("zinc", (x_, mid - .001, z_), (0, 1, 0), ((0, .011), (.010, .010)), 6, 0)                        # центровой болт: головка
    mk.tube("steel", [(x_, mid - LEAF_T, z_), (x_, EYE - .2935, z_)], .008, 6)                                 # и низ
    bar("steel", (x_ - .040, mid + .001, z_ - .068), (x_ + .040, mid + .008, z_ - .018))                       # накладки и верх стремянок
    bar("steel", (x_ - .040, mid + .001, z_ + .018), (x_ + .040, mid + .008, z_ + .068))
    for dz in (-.055, .055):
        mk.tube("zinc", bend([(x_ - .030, HUB + .02, z_ + dz), (x_ - .030, mid + .015, z_ + dz), (x_ + .030, mid + .015, z_ + dz),
                              (x_ + .030, HUB + .02, z_ + dz)], .014, 3 if FULL else 1), .0068, 6)
    part(nm, (x_, EYE, z_))

# --- Амортизаторы: верх на раме, низ на мосту; в игре сжимаются по y, как рессоры
for nm, x_, z_ in (("ShockF_L", -.50, ZFp + .09), ("ShockF_R", .50, ZFp + .09), ("ShockR_L", -.495, ZRp - .12), ("ShockR_R", .495, ZRp - .12)):
    top = .68
    bot = HUB + .03 if nm[5] == "F" else HUB - .06
    L_ = top - .02 - bot                                                # верхняя проушина на 20 мм ниже начала: не упирается в пол
    n = 18 if FULL else 14
    mk.turned("black", (x_, top - .02, z_), (0, -1, 0), ((.012, .012), (.030, .013), (.032, .0255), (L_ * .56, .0255)), n, 0)      # кожух
    mk.turned("steel", (x_, top - .02, z_), (0, -1, 0), ((L_ * .54, .0215), (L_ - .034, .0215), (L_ - .028, .017), (L_ - .010, .011)), n, 0)   # резервуар
    if FULL:
        for d in (.036, L_ * .56 - .008):
            mk.turned("black", (x_, top - .02 - d, z_), (0, -1, 0), ((0, .0268), (.005, .0268)), n, 0)
    for e in (top - .02, bot):
        mk.turned("steel", (x_ - .014, e, z_), (1, 0, 0), ((0, .018), (.028, .018)), 12, 0)
        mk.turned("rubber", (x_ - .020, e, z_), (1, 0, 0), ((0, .0145), (.040, .0145)), 10, 0)
    if nm[-1] == "L":                                                   # тормозной шланг с рамы на мост: здесь его низ ходит вместе с мостом
        w = .036 if nm[5] == "R" else -.036
        mk.tube("rubber", bend([(x_ + .030, top - .02, z_ + w * .8), (x_ + .012, top - .05, z_ + w), (x_ - .002, bot + .06, z_ + w * 1.15), (x_ + .024, bot - .004, z_ + w * .7)], .05),
                .0055, 8 if FULL else 6)
        for q in ((x_ + .034, top - .02, z_ + w * .8), (x_ + .030, bot - .004, z_ + w * .7)):
            mk.turned("zinc", (q[0] - .010, q[1], q[2]), (1, 0, 0), ((0, .009), (.014, .009)), 6, 0)
    part(nm, (x_, top, z_))

# --- Карданы: от раздатки к мостам, крестовины и шлицевое соединение
for nm, piv, to in (("PropF", Vector((DIFF_X, .5151, -.3474)), Vector((F_DIFF, HUB + .01, ZFp + .21))),
                    ("PropR", Vector((DIFF_X, .5151, -.1024)), Vector((DIFF_X, HUB + .01, ZRp - .25)))):
    d = (to - piv).normalized()
    up = d.cross(Vector((1, 0, 0))).normalized()
    sd = up.cross(d).normalized()
    n = 18 if FULL else 12
    mk.tube("steel", [piv + d * .235, to - d * .085], .032, n)
    mk.turned("steel", piv + d * .080, d, ((0, .024), (.012, .036), (.105, .036), (.110, .041), (.128, .041), (.130, .030), (.160, .032)), n, 0)   # шлицы и сальник
    mk.turned("steel", to - d * .110, d, ((0, .0325), (.004, .035), (.020, .035), (.032, .024)), n, 0)                      # сварной наконечник
    if FULL:                                                            # гофр шлицев, балансировочные пластины, маслёнка
        for k in range(5):
            mk.turned("rubber", piv + d * (.118 + k * .013), d, ((0, .036), (.005, .0405), (.010, .036)), n, 0)
        for q, a in ((piv + d * .30, sd), (to - d * .14, up)):
            w = d.cross(a)
            mk.loft("zinc", [[q + a * h + d * u + w * v for u, v in ((-.018, -.009), (.018, -.009), (.018, .009), (-.018, .009))] for h in (.030, .0345)], bevel=0)
    for e, s_ in ((piv, 1), (to, -1)):
        c = e + d * s_ * .045
        for ax, wy, far in ((sd, up, 0), (up, sd, 1)):                  # крестовина в чашках и две вилки: фланца и вала
            mk.tube("steel", [c - ax * .034, c + ax * .034], .0095, 8)
            for sgn in (1, -1):
                a = ax * sgn
                mk.turned("zinc", c + a * .030, a, ((0, .0145), (.017, .0145)), 10, 0)
                o_ = d * s_ * (.042 if far else -.043)                  # корень вилки: у вала или у фланца
                mk.loft("cast", [[q + wy * w * hw + a * h for w, h in ((-1, .0), (1, .0), (1, .013), (-1, .013))]
                                 for q, hw in ((c + o_ + a * .018, .022), (c + o_ * .45 + a * .031, .021), (c - o_ * .32 + a * .031, .015))], bevel=0)
        mk.turned("steel", e - d * s_ * .005, d * s_, ((0, .055), (.012, .055), (.012, .030), (.018, .028)), n, 0)
        for k in range(4):                                              # болты фланца
            a = math.pi / 4 + k * math.pi / 2
            mk.turned("zinc", e + d * s_ * .006 + (sd * math.cos(a) + up * math.sin(a)) * .043, d * s_, ((0, .0075), (.008, .007)), 6, 0)
    part(nm, piv)

# --- Рама (оси игры): лонжероны из швеллера спереди сближены и идут внутри рессор, за кабиной расходятся (вид снизу),
# над мостами подрезаны под ход подвески. Строка: z, наружная сторона, верх, низ.
RAIL = [(1.9326, .460, .631, .491), (1.900, .460, .631, .491), (1.850, .438, .631, .491), (1.780, .385, .631, .491), (1.735, .360, .631, .491),
        (1.300, .356, .628, .491), (1.210, .356, .626, .545), (.960, .356, .616, .545), (.860, .356, .612, .491), (.440, .356, .597, .491),
        (.320, .364, .595, .491), (-.120, .440, .595, .491), (-.240, .458, .595, .491), (-.320, .460, .595, .491), (-.960, .460, .595, .491),
        (-1.050, .460, .595, .540), (-1.370, .460, .595, .540), (-1.460, .460, .595, .491), (-2.1974, .460, .595, .491)]
FLOOR_LOW = U.FLOOR_Y - .025               # низ пола салона


def rail(z):
    """Лонжерон на длине z: наружная сторона, верх, низ."""
    t = RAIL[::-1]
    return [T([(q[0], q[k]) for q in t], z) for k in (1, 2, 3)]


def along(sg, zs, h, out=.005):
    """Точки вдоль наружной стенки лонжерона: h — доля высоты; для трубок."""
    r = [(z, *rail(z)) for z in zs]
    return [(sg * (x + out), b + (t - b) * h, z) for z, x, t, b in r]


def channel(z, top, low, w, x0, x1, mat="frame", s=1):
    """Поперечина-швеллер, полки назад (s = −1 — вперёд)."""
    sec = [(0, top), (s * w, top), (s * w, top - .006), (s * .006, top - .006), (s * .006, low + .006), (s * w, low + .006), (s * w, low), (0, low)]
    mk.loft(mat, [[(x, y, z - w * s / 2 + dz) for dz, y in sec] for x in (x0, x1)], bevel=0)


for sg in (1, -1):
    rings = []
    for z, x, t, b in RAIL:
        i = x - .055
        rings.append([(sg * a, y, z) for a, y in ((x, t), (i, t), (i, t - .006), (x - .006, t - .006), (x - .006, b + .006), (i, b + .006), (i, b), (x, b))])
    mk.loft("frame", rings, caps=True, bevel=0)
    # передний кронштейн передней рессоры: клин между прежним местом лонжерона (к нему крепится бампер) и отводом внутрь
    zz = (1.885, 1.850, 1.780, 1.735)
    mk.loft("frame", [[(sg * (rail(z)[0] - .002), y, z) for y in (.493, .629)] + [(sg * .4615, y, z) for y in (.629, .493)] for z in zz], bevel=FB)
    for x in (.366, .434):                                               # щёки ушка
        bar("frame", (sg * (x - .0035), .538, 1.655), (sg * (x + .0035), .627, 1.740))
    bar("frame", (sg * .3625, .612, 1.655), (sg * .4375, .627, 1.740))
    # задний кронштейн передней рессоры: труба серьги в косынках
    x = rail(.4896)[0]
    mk.tube("frame", [(sg * (x - .004), .5979, .4896), (sg * .4255, .5979, .4896)], .0145, 10)
    mk.turned("frame", (sg * (x - .002), .5700, .4896), (sg, 0, 0), ((0, .033), (.008, .033)), 12, 0)
    # задняя рессора: спереди консоль со щеками, сзади труба серьги
    for x in (.511, .579):
        bar("frame", (sg * (x - .0035), .538, -.645), (sg * (x + .0035), .604, -.5875))
    bar("frame", (sg * .459, .586, -.645), (sg * .5825, .604, -.5875))
    mk.loft("frame", [[(sg * .459, y, z) for z in (-.645, -.639)] + [(sg * q, y, z) for z in (-.639, -.645)] for y, q in ((.500, .462), (.587, .508))], bevel=0)
    mk.tube("frame", [(sg * .456, .5979, -1.8104), (sg * .5705, .5979, -1.8104)], .0145, 10)
    mk.turned("frame", (sg * .459, .5700, -1.8104), (sg, 0, 0), ((0, .033), (.008, .033)), 12, 0)
    # амортизаторы: передний — литой кронштейн над рессорой, задний — палец с косынкой
    mk.loft("cast", [[(sg * q, y, z) for y, z in ((.604 - h, 1.0 - w), (.604 - h, 1.0 + w), (.604 + h, 1.0 + w), (.604 + h, 1.0 - w))]
                     for q, h, w in ((.355, .030, .036), (.372, .026, .034), (.470, .014, .015))], bevel=FB)
    mk.tube("steel", [(sg * .468, .6039, .9996), (sg * .530, .6039, .9996)], .008, 8)
    mk.turned("frame", (sg * .459, .580, -1.0904), (sg, 0, 0), ((0, .034), (.010, .034)), 12, 0)
    mk.tube("steel", [(sg * .462, .6039, -1.0904), (sg * .524, .6039, -1.0904)], .008, 8)
    # отбойники над мостами
    for z, y in ((U.ZF, .545), (RZ, .540)):
        x = rail(z)[0] - .030
        bar("frame", (sg * x - .028, y - .004, z - .045), (sg * x + .028, y - .0005, z + .045))
        mk.turned("rubber", (sg * x, y - .004, z), (0, -1, 0), ((0, .025), (.010, .025), (.020, .016), (.024, .008)), 12, 0)
    # опора двигателя: полка от лонжерона на лапу, сверху подушка с болтом (снизу место занимает редуктор моста)
    x = rail(1.16)[0]
    bar("frame", (sg * .186, .4835, 1.139), (sg * .350, .4895, 1.187))
    bar("frame", (sg * (x - .010), .484, 1.139), (sg * (x - .004), .552, 1.187))
    mk.turned("rubber", (sg * .208, .4895, 1.163), (0, 1, 0), ((0, .021), (.016, .021)), 12, 0)
    mk.turned("zinc", (sg * .208, .5055, 1.163), (0, 1, 0), ((0, .016), (.002, .016), (.002, .010), (.012, .010)), 6, 0)
    # опора радиатора
    bar("frame", (sg * .288, .6315, 1.805), (sg * .385, .6365, 1.865))
    mk.turned("zinc", (sg * .305, .6365, 1.835), (0, 1, 0), ((0, .010), (.008, .010)), 6, 0)
    # подушки кузова на лонжеронах под балками пола
    for z in ((.545, .10, -.36, -.68, -1.52, -2.05) if FULL else (.545, -.36, -1.52, -2.05)):
        x = rail(z)[0] - .028
        mk.turned("rubber", (sg * x, .5945, z), (0, 1, 0), ((0, .024), (.0115, .024)), 10, 0)
    if FULL:                                                             # заклёпки поперечин и кронштейнов
        for z, dh in [(z + dz, h) for z in (1.70, .36, -.564, -1.74, -2.1174) for dz in (-.028, .028) for h in (.3, .7)] + \
                     [(z + dz, h) for z in (-.616, -1.8104) for dz in (-.05, .05) for h in (.25, .75)] + [(.4896 + dz, h) for dz in (-.05, .05) for h in (.3, .75)]:
            x, t, b = rail(z)
            mk.turned("frame", (sg * x, b + (t - b) * dh, z), (sg, 0, 0), ((0, .0095), (.004, .0075), (.0065, .003)), 8, 0)
        mk.bolts("zinc", [Vector((sg * .4615, y, z)) for y in (.525, .595) for z in (1.765, 1.83)], (sg, 0, 0), .009, .008)
        mk.bolts("zinc", [Vector((sg * (rail(z)[0]), y, z)) for y in (.580, .600) for z in (.972, 1.028)], (sg, 0, 0), .007, .006)
# поперечины с косынками: передняя, под радиатором, средняя за раздаткой (карданный ход вверх — поэтому низкая), две задние
for z, top, low, w in ((1.9000, .625, .497, .066), (1.70, .585, .497, .070), (-.564, .588, .545, .080), (-1.74, .588, .497, .070), (-2.1174, .588, .497, .080)):
    q = rail(z)[0] - .007
    channel(z, top, low, w, -q, q)
    for sg in (1, -1):
        for y in (low - .0035, top + .0005):
            if y < .60 and z < 1.9:
                b = [(sg * q, z - w), (sg * (q - .11), z - w / 2), (sg * (q - .11), z + w / 2), (sg * q, z + w)]
                mk.loft("frame", [[(x_, y + h, z_) for x_, z_ in b] for h in (0, .003)], bevel=0)
# поперечина под коробкой: съёмная, опущена ниже кардана
q = rail(.36)[0]
mk.loft("frame", [[(x, y + a, .36 + b) for a, b in ((0, -.035), (0, .035), (.007, .035), (.007, -.035))]
                  for x, y in ((-q + .002, .484), (-q + .05, .484), (-.235, .336), (.235, .336), (q - .05, .484), (q - .002, .484))], bevel=0)
mk.loft("frame", [[(x, y + a, .36 + b) for a, b in ((0, -.003), (0, .003), (.028, .003), (.028, -.003))]
                  for x, y in ((-q + .05, .458), (-.225, .310), (.225, .310), (q - .05, .458))], bevel=0)
mk.bolts("zinc", [Vector((sg * (q - .027), .484, .36 + dz)) for sg in (1, -1) for dz in (-.02, .02)], (0, -1, 0), .009, .008)
mk.turned("rubber", (0, .343, .36), (0, 1, 0), ((0, .038), (.030, .030)), 12, 0)

# --- Коробка передач за картером сцепления и раздаточная коробка между карданами
GY = .451                                  # ось коленвала и первичного вала
def case(mat, zs, x, y):
    """Литой картер: восьмиугольные сечения (z, полуширина, верх, низ, фаска)."""
    mk.loft(mat, [[(x + a, y + b, z) for a, b in ((-w + c, -lo), (w - c, -lo), (w, -lo + c), (w, up - c), (w - c, up), (-w + c, up), (-w, up - c), (-w, -lo + c))]
                  for z, w, up, lo, c in zs], bevel=FB)
case("alu", ((.5585, .118, .100, .085, .035), (.546, .118, .100, .085, .035), (.546, .094, .080, .078, .02), (.500, .088, .078, .084, .02), (.325, .084, .076, .084, .02),
             (.318, .100, .088, .088, .03), (.300, .100, .088, .088, .03)), 0, GY)
case("alu", ((.505, .070, .012, 0, .006), (.335, .066, .012, 0, .006)), 0, GY + .076)                              # крышка коробки с механизмом выбора
mk.turned("alu", (0, GY + .085, .42), (0, 1, 0), ((0, .034), (.022, .028), (.040, .020)), 12, 0)
mk.bolts("zinc", [Vector((x, GY + y, .546)) for x, y in ((-.106, .05), (-.106, -.04), (.106, .05), (.106, -.04), (-.05, .09), (.05, .09))], (0, 0, -1), .0085, .008)
for z in ((.355, .385, .415, .445, .475) if FULL else (.37, .42, .47)):                                              # рёбра картера
    for s in (1, -1):
        bar("alu", (s * .080, GY - .070, z - .003), (s * .094, GY + .050, z + .003), 0)
    bar("alu", (-.066, GY - .092, z - .003), (.066, GY - .080, z + .003), 0)
mk.turned("zinc", (.086, GY - .045, .400), (1, 0, 0), ((0, .015), (.012, .014)), 6, 0)                              # пробка масла
if FULL:
    mk.bolts("zinc", [Vector((s * .058, GY + .088, z)) for s in (1, -1) for z in (.35, .39, .45, .49)], (0, 1, 0), .006, .005)
# раздатка: ось карданов ниже и правее (x −0,146; y 0,459), валы привода и промежуточный
def egg(z, m):
    """Контур картера раздатки: охватывает две окружности — входной вал и вал карданов."""
    out = []
    for c, r, a0, a1 in (((.0, GY), .092 + m, -80, 80), ((.0, GY), .092 + m, 80, 100), ((-DIFF_X, .459), .078 + m, 100, 260), ((-.07, .415), .085 + m, 255, 285)):
        for k in range(4 if FULL else 3):
            a = math.radians(a0 + (a1 - a0) * k / (4 if FULL else 3))
            out.append((c[0] + r * math.cos(a), c[1] + r * math.sin(a), z))
    return out
mk.loft("alu", [egg(z, m) for z, m in ((.186, -.010), (.180, .0), (.128, .0), (.128, .010), (.114, .010), (.114, .0), (.062, -.004), (.052, -.016))], bevel=0)
case("alu", ((.301, .090, .080, .078, .03), (.180, .086, .078, .076, .03)), .012, GY)                                # проставка к коробке
mk.bolts("zinc", [Vector(q) for k, q in enumerate(egg(.114, .001)) if k % (2 if FULL else 3) == 0], (0, 0, -1), .007, .007)
mk.turned("alu", (-DIFF_X, .459, .182), (0, 0, 1), ((0, .056), (.010, .046), (.0195, .040)), 16, 0)                 # крышка переднего вала
mk.turned("alu", (-DIFF_X, .459, .056), (0, 0, -1), ((0, .060), (.014, .050), (.024, .048)), 16, 0)
mk.turned("cast", (-DIFF_X, .459, .034), (0, 0, -1), ((0, .040), (.0, .084), (.040, .084), (.0405, .076), (.034, .070), (.034, .040), (.052, .036)), SEG, 0)   # барабан ручника
mk.turned("steel", (-DIFF_X, .459, .037), (0, 0, -1), ((0, .088), (.004, .088)), SEG, 0)                              # его щит
mk.turned("zinc", (-.07, .333, .15), (0, -1, 0), ((0, .014), (.012, .013)), 6, 0)
# тяги раздатки уходят в пол кабины
for x, z0, z1 in ((-.100, .150, .640), (-.062, .165, .665)):
    mk.tube("black", bend([(x, .525, z0), (x, .582, z0 + .015), (x - .01, .582, z1 - .04), (x - .01, .612, z1)], .025), .007, 8 if FULL else 6)

# --- Рулевой механизм на левом лонжероне: картер, вал в кабину, вал сошки до начала ArmF (0,55; 0,504; 1,54)
mk.turned("cast", (.4835, .462, 1.5396), (0, 1, 0), ((0, .026), (.008, .040), (.078, .044), (.128, .036), (.138, .026)), 14, 0)
mk.turned("cast", (.485, .504, 1.5396), (1, 0, 0), ((0, .036), (.026, .034), (.040, .024), (.0435, .024)), 14, 0)
bar("cast", (.354, .560, 1.500), (.462, .600, 1.580))
mk.bolts("zinc", [Vector((.392, .560, z)) for z in (1.518, 1.562)], (0, -1, 0), .009, .008)
mk.tube("steel", [(.4835, .596, 1.5396), (.480, .640, 1.552)], .013, 8)

# --- Выпуск: от фланца коллектора над передним карданом, глушитель между карданом и лонжероном, труба над задним мостом
R_ = .0215
SM = 14 if FULL else 9
mk.tube("steel", bend([(-.180, .584, .991), (-.186, .553, .980), (-.255, .553, .890), (-.266, .553, .330), (-.292, .500, .020), (-.300, .425, -.150), (-.300, .420, -.262)], .06),
        R_, SM)
mk.loft("steel", [[(-.180 + a, y, .991 + b) for a, b in ((-.042, -.018), (-.015, -.040), (.015, -.040), (.042, -.018), (.042, .018), (.015, .040), (-.015, .040), (-.042, .018))]
                  for y in (.577, .5855)], bevel=0)
def oval(z, k):
    return [(-.300 + .074 * k * math.cos(a), .420 + .054 * k * math.sin(a), z) for a in (2 * math.pi * i / (24 if FULL else 14) for i in range(24 if FULL else 14))]
mk.loft("steel", [oval(z, k) for z, k in ((-.246, .42), (-.268, .92), (-.270, 1.0), (-.278, 1.0), (-.279, .96), (-.751, .96), (-.752, 1.0), (-.760, 1.0), (-.762, .92), (-.784, .42))], bevel=0)
mk.tube("steel", bend([(-.300, .420, -.770), (-.312, .425, -.870), (-.349, .588, -1.035), (-.349, .588, -1.385), (-.345, .452, -1.600), (-.340, .470, -1.840),
                       (.330, .470, -1.960), (.560, .450, -2.010), (.590, .400, -2.110)], .07), R_, SM)
tip = [(.590, .4065, -2.097, .0215, .0215), (.590, .392, -2.125, .027, .017), (.590, .366, -2.176, .034, .012), (.590, .354, -2.200, .034, .012)]     # наконечник сплюснут, срез горизонтальный (фото 16)
rows = [[(x + a * math.cos(q), y + b * math.sin(q) * .9, z - b * math.sin(q) * .45 - (.022 * math.sin(q) if i == 3 else 0)) for q in (2 * math.pi * k / (18 if FULL else 12) for k in range(18 if FULL else 12))]
        for i, (x, y, z, a, b) in enumerate(tip)]
c_ = [sum((Vector(q) for q in rows[3]), Vector()) / len(rows[3])][0]
rows += [[tuple(c_ + (Vector(q) - c_) * .90) for q in rows[3]], [tuple(Vector(q) * .5 + Vector(p) * .5) for p, q in zip(rows[1], [tuple(c_ + (Vector(q) - c_) * .8) for q in rows[3]])]]
mk.loft("alu", rows, bevel=0)
for q, a in (((-.300, .420, -.236), (0, 0, 1)), ((-.300, .420, -.794), (0, 0, 1)), ((-.2663, .553, .345), (0, 0, 1)), ((-.349, .588, -1.36), (0, 0, 1)), ((-.344, .456, -1.65), (0, 0, 1))):
    mk.turned("zinc", Vector(q) - Vector(a) * .008, a, ((0, R_ + .004), (.016, R_ + .004)), SM, 0)                 # хомуты
    if FULL:
        mk.tube("zinc", [Vector(q) + Vector((-.012, -.028, 0)), Vector(q) + Vector((.012, -.028, 0))], .004, 6)
for z, y in ((-.31, .478), (-.71, .478), (-1.79, .474)):                                                              # подвесы на резиновых ремнях
    x = rail(z)[0]
    mk.loft("rubber", [[(q[0] + a, q[1] + b * .004, z + s * .011) for a, b, s in ((0, -1, -1), (0, -1, 1), (0, 1, 1), (0, 1, -1))]
                       for q in ((-x + .052, .500), (-.345 if z > -1 else -.349, y - (.018 if z > -1 else .004)))], bevel=0)
mk.loft("zinc", [[(-.300 + (.092 + t) * math.cos(a), .424 + (.070 + t) * math.sin(a), z) for t, a in [(0, math.radians(q)) for q in (28, 60, 90, 120, 152)]
                  + [(.002, math.radians(q)) for q in (152, 120, 90, 60, 28)]] for z in (-.30, -.73)], bevel=0)        # теплоэкран
for z in (-.36, -.67):
    bar("zinc", (-.306, .495, z - .008), (-.294, .604, z + .008), 0)

# --- Трубки, тросы и кронштейны бака: всё ведётся по раме
def clips(pts, sg):
    for q in pts:
        bar("zinc", (q[0] - sg * .004, q[1] - .010, q[2] - .007), (q[0] + sg * .0045, q[1] + .010, q[2] + .007), 0)
PN = 6 if FULL else 4
ZB = (1.30, 1.21, .96, .86, .44, .32, -.12, -.24, -.32, -.96, -1.05)
brake = along(1, ZB, .55)                                                                                              # тормозная: по левому лонжерону
mk.tube("zinc", brake, .0035, PN)
mk.tube("zinc", bend([(.361, .5875, .99), (.361, .5875, 1.03), (.40, .625, 1.045), (.470, .612, 1.03)], .02), .0035, PN)       # отвод к переднему шлангу
clips(along(1, (1.27, .90, .60, .20, -.20, -.50, -.80) if FULL else (.90, .20, -.50), .55), 1)
fuel = along(1, (.12, .32, .44, .86, .96, 1.05), .78)                                      # топливная: от бака к насосу слева на блоке
mk.tube("zinc", bend([(.600, .600, .047), (.560, .608, .06), (.480, .590, .09)] + fuel[:1], .03), .004, PN)
mk.tube("zinc", fuel, .004, PN)
mk.tube("rubber", bend([fuel[-1], (.366, .620, 1.075), (.330, .640, 1.10), (.215, .600, 1.12), (.180, .555, 1.13)], .03), .006, 6)
clips(along(1, (.90, .66, .38, .22) if FULL else (.66, .22), .78), 1)
cable = [(.262, .600, .640), (.262, .565, .580), (.275, .520, .480), (.215, .500, .250), (.020, .525, .060), (-.085, .535, .016)]                   # трос ручника к барабану за раздаткой
mk.tube("black", bend(cable, .06), .0055, 6)
bar("steel", (-.095, .505, .010), (-.075, .548, .018))
for q in (cable[2], cable[3]):                                                                                         # направляющие
    bar("zinc", (q[0] - .003, q[1] - .010, q[2] - .010), (q[0] + .040, q[1] + .010, q[2] - .004), 0)
bar("zinc", (.254, .500, .244), (rail(.248)[0] - .003, .512, .250), 0)
for z in (-.37, .23):                                                                                                  # кронштейны бака: полка снизу и стойка к лонжерону
    x = rail(z)[0]
    mk.loft("frame", [[(a, b, z + s) for a, b in ((x - .002, .575), (x - .002, .500), (.535, .4365), (.876, .4365), (.876, .4425), (.541, .4425), (.541, .560), (.535, .575))]
                      for s in (-.018, .018)], bevel=0)
    bar("frame", (.870, .4425, z - .018), (.876, .520, z + .018))
mk.F[:] = [(f, {"steel": "frame", "zinc": "frame", "chrome": "frame", "alu": "cast"}.get(m, m)) for f, m in mk.F]      # всё железо снизу — в чёрной краске, без блестящих болтов
emit("Frame", "Body")


# --- Днище и ниши колёс: открытые листы, повёрнутые лицом к зрителю снизу (стороны заданы, поэтому fix=False)
def sheet(mat, rows, face, back=None):
    """Лист по рядам точек; face(центр грани) — куда смотрит лицо; back — сдвиг изнанки, если лист виден с двух сторон."""
    if back:
        sheet(mat, [[Vector(p) + Vector(back) for p in r] for r in rows], lambda c: -Vector(face(c - Vector(back))))
    for r0, r1 in zip(rows, rows[1:]):
        for k in range(len(r0) - 1):
            q = []
            for p in (r0[k], r0[k + 1], r1[k + 1], r1[k]):
                p = Vector(p)
                if all((p - w).length > 1e-4 for w in q):
                    q.append(p)
            if len(q) < 3:
                continue
            n = (q[1] - q[0]).cross(q[2] - q[0])
            if len(q) == 4:
                n += (q[2] - q[0]).cross(q[3] - q[0])
            if n.length < 1e-9:
                continue
            if n.dot(Vector(face(sum(q, Vector()) / len(q)))) < 0:
                q.reverse()
            b = len(mk.V)
            mk.V.extend(tuple(p) for p in q)
            mk.F.append((tuple(range(b, b + len(q))), mat))


DOWN = lambda c: (0, -1, 0)
PITCH = .0875 if FULL else .125            # шаг продольных зигов: на виде снизу их 18–20 на ширину; в potato реже


def pan(z0, z1, x0, x1, y0, y1=None):
    """Штампованный лист пола с продольными зигами глубиной 9 мм; концы зигов сходят на нет."""
    y1 = y0 if y1 is None else y1
    z0, z1 = max(z0, z1), min(z0, z1)
    xs, k = [(x0, 0)], math.ceil((x0 + .03) / PITCH)
    while k * PITCH < x1 - .03:
        c = k * PITCH
        xs += [(c - .024, 0), (c - .013, 1), (c + .013, 1), (c + .024, 0)]
        k += 1
    xs.append((x1, 0))
    e = min(.03, (z0 - z1) / 4)
    zs = [(z0, 0), (z0 - .012, 0), (z0 - .012 - e, 1), (z1 + .012 + e, 1), (z1 + .012, 0), (z1, 0)]
    zs[3:3] = [(z, 1) for z in ((BZ + .035 * k for k in range(7, 0, -1)) if FULL else (BZ + .19, BZ + .10)) if z1 + .012 + e < z < z0 - .012 - e and floor_x(z) < IX]      # задний угол
    lim = lambda x, z: max(-floor_x(z) + .003, min(floor_x(z) - .003, x))
    sheet("mastic", [[(lim(x, z), y0 + (y1 - y0) * (z0 - z) / (z0 - z1) - .009 * r * on, z) for x, r in xs] for z, on in zs], DOWN)


STEP_Z = (U.game(U.DOOR_SIDE["x1"], 0)[2] + .03, U.game(U.DOOR_SIDE["x0"], 0)[2] - .03)     # колодец ступеньки справа
TANK = (-.590, .450)                       # бак слева: над ним пол не виден
YP = FLOOR_LOW - .0015
W_ = IX - .003
BEAMS = [(.545, -W_, W_), (.10, -.64, .54), (-.36, -.64, .54), (-.68, -.64, W_), (-1.52, -.600, .600), (-2.05, .003 - floor_x(-2.076), floor_x(-2.076) - .003)]      # поперечные балки пола
for z0, z1, x0, x1 in ((PZ, TANK[1], -W_, W_), (TANK[1], STEP_Z[1], -W_, .543), (STEP_Z[1], TANK[0], -.643, .543), (TANK[0], RZ + .470, -.643, W_),
                       (RZ + .470, RZ - .470, -.6145, .6145), (RZ - .470, BZ + .005, -W_, W_)):
    pan(z0, z1, x0, x1, YP)
for z, x0, x1 in BEAMS:                    # балка-корытце: видны низ и бока
    w = .026
    rows = [[(x, y, z + dz) for dz, y in ((-w - .012, YP - .0005), (-w, YP - .0225), (w, YP - .0225), (w + .012, YP - .0005))] for x in (x0, x1)]
    sheet("mastic", rows, lambda c, z=z: (0, -.3, c.z - z))
    for r, s_ in zip(rows, (-1, 1)):                                     # торцы
        sheet("mastic", [[r[0], r[3]], [r[1], r[2]]], lambda c, s_=s_: (s_, 0, 0))
for sg in (1, -1):                         # щель между полом салона и передней нишей
    sheet("mastic", [[(sg * .302, FLOOR_LOW, z), (sg * W_, FLOOR_LOW, z)] for z in (PZ, PZ + .085)], DOWN)
for sg in (1, -1):                         # пол под ногами водителя и пассажира
    zz = [1.490, 1.55, 1.65, 1.80, 1.89]
    fy = lambda z: T(U.CAB_FLOOR, z) + DY - .0215
    for a, b in zip(zz, zz[1:]):
        for x0, x1 in ((.302, .52), (.52, .74 if b > 1.85 else .86)):
            x0, x1 = sorted((sg * x0, sg * x1))
            sheet("mastic", [[(x, fy(z) - dy, z) for x, dy in ((x0, 0), ((x0 + x1) / 2 - .06, 0), ((x0 + x1) / 2 - .045, .006), ((x0 + x1) / 2 + .045, .006),
                                                                  ((x0 + x1) / 2 + .06, 0), (x1, 0))] for z in (a, b)], DOWN)


def side_in(y):
    """Внутренняя сторона борта на высоте y (лист заходит в толщину стенки на пару миллиметров)."""
    return U.HALF / 1000 * T(U.SECTION, (y - U.YG) * 1000) - WALL / 1000 - (.0015 if y > .55 else .008)


def rim(zc, sg, prof, ext=None):
    """Щека ниши: от выреза арки до листа ниши, изнутри борта. ext — контур наружной стороны щеки."""
    hub = Vector((U.XF - (zc - U.ZF) * 1000, U.AXLE_H))
    push = lambda q: max(0, arch_thin(*q) - 1) / 1000          # у арки стенка тоньше, щека ближе к борту
    nose = lambda q: max(0, T(U.SECTION, q.y) * U.HALF - U.half_outer(*q)) / 1000 if zc > 0 else 0      # к носу кузов уже
    for pr, out, face in ((prof, 0, -sg), (ext or prof, .006, sg)):
        a, b = [], []
        for dz, y in pr:
            q = Vector((hub.x - dz * 1000, (y - U.YG) * 1000))
            lo_, hi_ = 0.0, 1.0
            if arch_gap(*q) > -4:
                for _ in range(20):
                    k = (lo_ + hi_) / 2
                    lo_, hi_ = (k, hi_) if arch_gap(*hub.lerp(q, k)) < -4 else (lo_, k)
            e = hub.lerp(q, hi_)
            ye = U.YG + e.y / 1000
            a.append((sg * (side_in(ye) - .001 + out + push(e) - nose(e)), ye, zc - (e.x - hub.x) / 1000))
            b.append((sg * (side_in(y) + out + push(q) - nose(q)), y, zc + dz))
        sheet("mastic", [a, b], lambda c: (face, 0, 0))


def apron(zc, sg, prof, xi):
    """Изнанка нижних концов ниши: их видно и со стороны днища."""
    for end in (1, -1):
        rows = [[(sg * side_in(y), y, zc + dz + end * .002), (sg * xi(dz, y), y, zc + dz + end * .002)]
                for dz, y in prof if dz * end > .38 and y < ((.66 if end > 0 else .71) if zc > 0 else FLOOR_LOW + .021)]
        sheet("mastic", rows, lambda c: (0, 0, end))


for sg in (1, -1):                         # отверстия в стенках лонжеронов
    for z in (1.42, .70, .52, .20, -.40, -.72, -.90, -1.60, -1.95):
        (x0, t, b), x1 = rail(z - .017), rail(z + .017)[0]
        q = [(sg * ((x0 + x1) / 2 + (x1 - x0) / 2 * math.cos(a) + .0008), (t + b) / 2 + .017 * math.sin(a), z + .017 * math.cos(a))
             for a in (2 * math.pi * k / 10 for k in range(10))]
        b = len(mk.V)
        mk.V.extend(q)
        mk.F.append((tuple(range(b, b + 10))[::-sg], "black"))
for sg in (1, -1):
    # перед: свод под площадкой сиденья (низ 0,835), впереди — под полом кабины (0,683…0,645)
    prof = [(.478, .455), (.470, .540), (.440, .614), (.400, .639), (.360, .654), (.316, .676), (.286, .680), (.281, .829), (.050, .829), (.035, .829),
            (-.235, .829), (-.250, .824), (-.330, .775), (-.400, .700), (-.450, .600), (-.474, .455)]
    def inner(dz, y):
        """Внутренняя стенка: внизу обходит рулевой механизм и рессору."""
        return .462 if y >= .65 else .545 if dz > 0 else .455
    at_ = Vector((sg * .72, U.HUB_Y, U.ZF))
    sheet("mastic", [[(sg * side_in(y), y, U.ZF + dz), (sg * inner(dz, y), y, U.ZF + dz)] for dz, y in prof], lambda c: at_ - c)
    apron(U.ZF, sg, prof, inner)
    # снаружи щека доходит до площадки сиденья и пола: при открытой двери щели не видно
    top_ = U.PLATFORM_Y - .002
    rim(U.ZF, sg, prof, [(dz + .004, y + .012) for dz, y in prof[:5]] + [(U.PLATFORM_Z - U.ZF, .690), (U.PLATFORM_Z - U.ZF, top_), (.05, top_), (-.235, top_), (-.38, top_),
                                                                        (-.478, top_), (-.478, .70), (-.474, .455)])
    rows = []                                                            # порог двери: от пола кабины до низа борта
    for z in (1.522, 1.555, 1.62, 1.70, 1.78, 1.86, 1.90):
        X = U.XF - (z - U.ZF) * 1000
        lo, hi = U.YG + T(U.BOTTOM, X) / 1000 + .012, T(U.CAB_FLOOR, z) + DY - .010
        rows.append([(sg * min(side_in(y), U.half_outer(X, (y - U.YG) * 1000) / 1000 - .072), y, z) for y in (lo, hi)])
    sheet("mastic", rows, lambda c: (-sg, 0, 0), (sg * .009, 0, 0))
    wall = [(dz, y, inner(dz, y)) for dz, y in prof if y >= .65]
    sheet("mastic", [[(sg * x, y, U.ZF + dz), (sg * x, .6455, U.ZF + dz)] for dz, y, x in wall], lambda c: (sg, 0, 0))
    sheet("mastic", [[(sg * x, .6455, U.ZF + dz), (sg * .345, .6400, U.ZF + dz)] for dz, y, x in wall], DOWN)
    # зад: под полом — полка до выреза (±0,34 от оси), выше — изнанка кожуха салона (737 × 222, чертёж 3741); здесь только стенки и щека
    n = 16 if FULL else 10
    f_ = .438 if sg < 0 else .466                                        # справа спереди — колодец ступеньки
    low = [[(f_, .455), (f_, FLOOR_LOW - .002), (.338, FLOOR_LOW - .002), (.338, U.FLOOR_Y)],
           [(-.338, U.FLOOR_Y), (-.338, FLOOR_LOW - .002), (-.466, FLOOR_LOW - .002), (-.474, .520)]]
    vault = [(.3585 * math.cos(math.pi * k / n), U.FLOOR_Y - .002 + .212 * math.sin(math.pi * k / n)) for k in range(n + 1)]
    at_ = Vector((sg * .72, U.HUB_Y, RZ))
    for pr in low:
        sheet("mastic", [[(sg * side_in(y), y, RZ + dz), (sg * .614, y, RZ + dz)] for dz, y in pr], lambda c: at_ - c)
        apron(RZ, sg, pr, lambda dz, y: .614)
    rim(RZ, sg, low[0] + vault[1:-1] + low[1])
parts["Body"].append(mk.done("Under", label="BODY", fix=False))

for o in [body] + list(doors.values()):
    print("BODY %-6s %6d tris" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)))

# ------------------------------------------------------------------ Части для игры: объединение, начала координат, запекание
ob = bpy.data.objects


def clean_inside():
    """Краска изнутри — салонная: внутренняя сторона стенок и торцы проёмов дверей и окон, граница идёт по кромке. Наружная сторона остаётся
    с краской кузова; изнанка борта ниже пола и у арок — чёрная мастика: в нишах колёс обшивки не видно."""
    for o in [body] + list(doors.values()):
        me = o.data
        old = next(i for i, m in enumerate(me.materials) if m == MATS["paint"])
        me.materials.append(MATS["clean"])
        me.materials.append(MATS["mastic"])
        n = 0
        for p in me.polygons:
            if p.material_index != old:
                continue
            _, nor, _, _ = SKIN.find_nearest(p.center)
            dot = nor.dot(p.normal)
            X, H = U.XF + (U.ZF + p.center.y) * 1000, (p.center.z - U.YG) * 1000
            inner, black = dot < -.3, o == body and dot < -.3 and (H < 700 or arch_gap(X, H) < 70 or X < 300 and H < U.GRILLE["h1"] + 30)   # и за решёткой
            if abs(dot) <= .3:                     # торец: идёт сквозь всю стенку
                deep = [SKIN.find_nearest(me.vertices[i].co)[3] for i in p.vertices]
                inner = max(deep) > (.010 if arch_thin(X, H) else .045) and not (o == body and arch_gap(X, H) < 25) and H > 735 and X > 200
                black = o == body and X < 170 and gr["h0"] - 20 < H < gr["h1"] + 10 and abs(p.center.x) < T([(gr["h0"], gr["bottom"] + 12), (gr["h1"], gr["top"] + 12)], H) / 1000     # края проёма решётки
            if o == body and p.center.z > 1.74 and abs(p.normal.z) > .3:
                inner, black = SKIN.find_nearest(p.center)[3] > .02, False     # крыша и потолок — по глубине, а не по нормали: узкие грани на стыке рядов вывернуты
                if (p.normal.z > 0) == inner:
                    p.flip()
            if inner or black:
                p.material_index = len(me.materials) - (1 if black else 2)
                n += 1
        print("BODY %-6s краска внутри: %d граней" % (o.name, n))


def roll_window(o):
    """Передняя дверь изнутри: стенка гладкая, как оболочка, и мягко завальцована только у самого окна — в полосе RIM_IN."""
    me, glass_ = o.data, [Vector(q) for q in rounded(door_glass, glass_r, 8)]
    clean, new = me.materials.find(MATS["clean"].name), [c.vector.copy() for c in me.corner_normals]
    def gap_(co):                                  # до кромки окна, мм: точка стенки возвращается на оболочку
        q = flat_uv(co + skin_normal(co) * SKIN.find_nearest(co)[3], LEFT)
        return min((a.lerp(b, max(0, min(1, (q - a).dot(b - a) / (b - a).length_squared))) - q).length for a, b in zip(glass_, glass_[1:] + glass_[:1]))
    near, rim = {}, {}
    wall = [p for p in me.polygons if p.material_index == clean and p.normal.dot(skin_normal(p.center)) < -.8]
    for p in wall:
        for i in p.vertices:
            near.setdefault(i, gap_(me.vertices[i].co))
    for p in me.polygons:                          # торец окна
        if p.material_index == clean and abs(p.normal.dot(skin_normal(p.center))) <= .3:
            for i in p.vertices:
                if near.get(i, 99) < 5:
                    rim[i] = rim.get(i, Vector()) + p.normal * p.area
    rim = {i: q.normalized() for i, q in rim.items()}
    for p in wall:
        for l in p.loop_indices:
            i = me.loops[l].vertex_index
            co, n = me.vertices[i].co, -skin_normal(me.vertices[i].co)
            if near[i] < RIM_IN:                   # наклон к торцу — по расстоянию до кромки: у стенки есть и свои точки рядом с ней
                w = sum((q * math.exp(-((me.vertices[j].co - co).length * 1000 - near[i]) / 6) for j, q in rim.items()), Vector()).normalized()
                n = (n + w * (0 if near[i] > RIM_IN - 1.5 else 1 - near[i] / RIM_IN)).normalized()
            new[l] = n
    for e in me.edges:                             # граница полосы: potato не должно её растворить
        if all(abs(near.get(i, 99) - RIM_IN) < 4 for i in e.vertices):
            e.use_edge_sharp = True
    me.normals_split_custom_set(new)


def niche_normal(co):
    """Нормаль ниши фонаря в точке кузова — по формуле её поверхности (см. flatten), а не по граням: блик по завальцовке идёт ровно."""
    if SKIN.find_nearest(co)[3] < 2e-4:            # точка не сдвинута: край ниши или её плавный выход к борту
        return skin_normal(co)
    ts, r = U.TAIL_STAMP, 56
    s_, h_ = flat_uv(co, REAR_)
    loc = SKIN.ray_cast(Vector((co.x, 6, co.z)), Vector((0, -1, 0)))[0]
    n = skin_normal(loc)
    def sink(du, dv):
        """Смещение, мм, в du, dv мм от точки; сама оболочка рядом — касательная плоскость."""
        u, v = abs(s_ + du), h_ + dv
        x, y = (abs(q - (lo + hi) / 2) - (hi - lo) / 2 + r for q, lo, hi in ((u, ts["s0"], ts["s1"]), (v, ts["h0"], ts["h1"])))
        t = min(1, max(0, r - math.hypot(max(x, 0), max(y, 0)) - min(max(x, y), 0)) / 20)
        a, b = loc.y * 1000 - (n.x * du + n.z * dv) / n.y, G(T(U.REAR_PROFILE, v) - 18 - ts["deep"], 0).y * 1000
        return (min(a, b) - max(7 - abs(a - b), 0) ** 2 / 28 - a) * t * t * (3 - 2 * t)
    return Vector((n.x / n.y - (sink(1.5, 0) - sink(-1.5, 0)) / 3, 1, n.z / n.y - (sink(0, 1.5) - sink(0, -1.5)) / 3)).normalized()


def smooth_outside(o):
    """Глянец показывает каждую грань после разрезов, поэтому нормали наружных панелей берутся с нетронутой оболочки."""
    from mathutils.interpolate import poly_3d_calc
    me, ref = o.data, skin_ref.data
    low = {i for p in ref.polygons if ref.materials[p.material_index] == MATS["bottom"] for i in p.vertices}      # у дна нормали оболочки завалены вниз
    coat, new, known = me.materials.find(MATS["paint"].name), [c.vector.copy() for c in me.corner_normals], {}
    ts = U.TAIL_STAMP
    for p in me.polygons:
        if p.material_index != coat:
            continue
        s_, h_ = flat_uv(p.center, REAR_)
        lamp = p.normal.y > .15 and ts["s0"] < abs(s_) < ts["s1"] and ts["h0"] < h_ < ts["h1"]
        if not lamp and p.normal.dot(SKIN.find_nearest(p.center)[1]) < .97:
            continue
        for l in p.loop_indices:
            i = me.loops[l].vertex_index
            if lamp:
                new[l] = niche_normal(me.vertices[i].co)
                continue
            if i not in known:
                loc, nor, k, _ = SKIN.find_nearest(me.vertices[i].co)
                vs = ref.polygons[k].vertices
                known[i] = skin_normal(me.vertices[i].co) if low & set(vs) else sum((ref.vertices[j].normal * w for j, w in zip(vs, poly_3d_calc([ref.vertices[j].co for j in vs], loc))), Vector()).normalized()
            if known[i].dot(p.normal) > .9:
                new[l] = known[i]
    me.normals_split_custom_set(new)


def smooth_ceiling(o, spread=.035):
    """Потолок изнутри: где ряды крыши сходятся, грани длинные и узкие, и на глянце их нормали дают складки веером.
    Берём среднюю нормаль потолка вокруг точки; к стенкам и проёмам сглаживание сходит на нет."""
    from mathutils.kdtree import KDTree
    me, slot = o.data, o.data.materials.find(MATS["clean"].name)
    top = [p for p in me.polygons if p.material_index == slot and p.normal.z < -.3 and p.center.z > 1.74]
    dots = []
    for p in top:                                  # точки по всей грани поровну: у длинной середина далеко от углов
        a = me.vertices[p.vertices[0]].co
        for i, j in zip(p.vertices[1:], p.vertices[2:]):
            b, c = me.vertices[i].co, me.vertices[j].co
            m = max(1, math.ceil(max((b - a).length, (c - a).length, (c - b).length) / .012))
            area = (b - a).cross(c - a).length / 2 / (m * m)
            dots += [(a.lerp(b, (u + 1 / 3) / m) + (c - a) * ((v + 1 / 3) / m), p.normal * area) for u in range(m) for v in range(m - u)]
    tree = KDTree(len(dots))
    for k, (co, _) in enumerate(dots):
        tree.insert(co, k)
    tree.balance()
    new, known, n_ = [c.vector.copy() for c in me.corner_normals], {}, 0
    for p in top:
        v = [me.vertices[i].co for i in p.vertices]
        thin = p.area * 2 < .008 * max((a - b).length for a, b in zip(v, v[1:] + v[:1]))
        for l in p.loop_indices:
            i = me.loops[l].vertex_index
            if i not in known:
                known[i] = sum((dots[k][1] * math.exp(-(d / spread) ** 2 / 2) for _, k, d in tree.find_range(me.vertices[i].co, spread * 2.5)), Vector()).normalized()
            t = min(1, max(0, (-known[i].z - .55) / .3))
            if known[i].dot(p.normal) > .93 or thin:
                new[l] = new[l].lerp(known[i], t * t * (3 - 2 * t)).normalized()
                n_ += 1
    print("BODY %-6s потолок: сглажено углов граней %d из %d" % (o.name, n_, sum(len(p.vertices) for p in top)))
    me.normals_split_custom_set(new)


def relay_ceiling(o, x=.36, y0=-1.345, y1=-1.235):
    """Потолок над козырьками переложить ровной сеткой по той же форме: там сходятся ряды крыши, и от десятков граней шириной
    в доли миллиметра на глянце видны складки, а в potato — щёлка."""
    from mathutils.geometry import delaunay_2d_cdt
    me, slot, step = o.data, o.data.materials.find(MATS["clean"].name), .035 if FULL else .08
    old = {}
    for p in me.polygons:
        for l in p.loop_indices:
            old.setdefault(tuple(me.vertices[me.loops[l].vertex_index].co), []).append((p.normal.copy(), me.corner_normals[l].vector.copy()))
    bm = bmesh.new()
    bm.from_mesh(me)
    zone = set()
    for f in bm.faces:
        q = [v.co for v in f.verts]
        if f.material_index == slot and min(c.z for c in q) > 1.86 and min(c.x for c in q) < x and max(c.x for c in q) > -x \
                and min(c.y for c in q) < y1 and max(c.y for c in q) > y0:
            zone.add(f)
    for _ in range(9):                             # где край касается сам себя — расширить участок
        pinch = {v for f in zone for v in f.verts if sum(sum(f in zone for f in e.link_faces) == 1 for e in v.link_edges) > 2}
        if not pinch:
            break
        zone |= {f for v in pinch for f in v.link_faces if f.material_index == slot}
    flat = BVHTree.FromPolygons([v.co for v in bm.verts], [[v.index for v in f.verts] for f in zone])
    rim = [e for e in bm.edges if sum(f in zone for f in e.link_faces) == 1]
    vs = list({v for e in rim for v in e.verts})
    if any(sum(e in v.link_edges for e in rim) != 2 for v in vs):
        raise RuntimeError("потолок: край участка — не простое кольцо")
    at, pts = {v: k for k, v in enumerate(vs)}, [v.co.xy for v in vs]
    lo, hi = [min(q[i] for q in pts) for i in (0, 1)], [max(q[i] for q in pts) for i in (0, 1)]
    ends = [(e.verts[0].co.xy, e.verts[1].co.xy) for e in rim]
    away = lambda q: min((a.lerp(b, max(0, min(1, (q - a).dot(b - a) / max((b - a).length_squared, 1e-12)))) - q).length for a, b in ends)
    grid = [Vector((lo[0] + (i + j % 2 / 2) * step, lo[1] + j * step * .866)) for j in range(int((hi[1] - lo[1]) / step / .866) + 1) for i in range(int((hi[0] - lo[0]) / step) + 1)]
    grid = [q for q in grid if away(q) > step * .45]
    out, _, fs, orig, _, _ = delaunay_2d_cdt(pts + grid, [(at[e.verts[0]], at[e.verts[1]]) for e in rim], [], 1, 1e-7)
    if len(out) != len(pts) + len(grid):
        raise RuntimeError("потолок: края участка пересеклись")
    made = {}
    for k, q in enumerate(out):
        i = orig[k][0]
        if i < len(vs):
            made[k] = vs[i]
        elif any(k in f for f in fs):
            made[k] = bm.verts.new((q.x, q.y, flat.ray_cast(Vector((q.x, q.y, 1.76)), Vector((0, 0, 1)))[0].z))
    n_ = len(zone)
    bmesh.ops.delete(bm, geom=list(zone), context="FACES_ONLY")
    for f in fs:
        g = bm.faces.new([made[k] for k in f])
        g.material_index, g.smooth = slot, True
        g.normal_update()
        if g.normal.z > 0:
            g.normal_flip()
    bmesh.ops.delete(bm, geom=[e for e in bm.edges if not e.link_faces], context="EDGES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    print("BODY %-6s потолок над козырьками: граней было %d, стало %d" % (o.name, n_, len(fs)))
    me.normals_split_custom_set([max(old.get(tuple(me.vertices[me.loops[l].vertex_index].co), [(p.normal, p.normal)]), key=lambda q: q[0].dot(p.normal))[1]
                                 for p in me.polygons for l in p.loop_indices])


def simplify(o, pick, deg):
    """Potato: убрать лишнее деление на почти плоских местах там, где pick(грань, слот). Наружную краску и торцы не трогать:
    на длинных треугольниках запекание и освещение дают пятна."""
    me, old = o.data, {}
    for p in me.polygons:
        for l in p.loop_indices:
            old.setdefault(tuple(me.vertices[me.loops[l].vertex_index].co), []).append((p.normal.copy(), me.corner_normals[l].vector.copy()))
    slot = {m: k for k, m in MATS.items()}
    names = [slot.get(m) for m in me.materials]
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.normal_update()
    was = sum(len(f.verts) - 2 for f in bm.faces)
    ok = {f for f in bm.faces if pick(f, names[f.material_index])}
    es = [e for e in bm.edges if len(e.link_faces) == 2 and all(f in ok for f in e.link_faces)]
    vs = [v for v in bm.verts if v.link_faces and all(f in ok for f in v.link_faces)]
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(deg), verts=vs, edges=es, delimit={"MATERIAL", "SHARP"})
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4], ngon_method="BEAUTY")
    print("BODY %-6s лишнее деление: −%d треугольников" % (o.name, was - sum(len(f.verts) - 2 for f in bm.faces)))
    bm.to_mesh(me)
    bm.free()
    me.normals_split_custom_set([max(old[tuple(me.vertices[me.loops[l].vertex_index].co)], key=lambda q: q[0].dot(p.normal))[1]
                                 for p in me.polygons for l in p.loop_indices])      # освещение прежнее: нормаль той же точки у самой похожей грани


clean_inside()
for dn in ("Door0", "Door1"):
    roll_window(doors[dn])
if not FULL:
    for o_ in [body] + list(doors.values()):
        simplify(o_, lambda f, k: k == "clean" and SKIN.find_nearest(f.calc_center_median())[1].dot(f.normal) < -.3, 3)
relay_ceiling(body)
for o_ in [body] + list(doors.values()):
    smooth_outside(o_)
smooth_ceiling(body)
bpy.data.objects.remove(skin_ref)


# Шарниры дверей (оси игры): точка на оси петель на высоте HINGE_Y; наклон оси — метаданные hinge_axis узла двери в bukhanka.tscn
HINGES, AXES = {}, {}
for dn, kind, sg in (("Door0", "front", 1), ("Door1", "front", -1), ("Door2", "side", -1), ("Door3", "rear", 1), ("Door4", "rear", -1)):
    AXES[dn], HINGES[dn] = U.hinge_axis(kind, sg)[2:]
final = {"Body": join("Body", [body] + parts["Body"] + glass_to["Body"]), "Hood": join("Hood", parts["Hood"])}
pivot = {"Body": Vector((0, 0, 0)), "Hood": Vector((0, U.COVER_TOP, U.LID_Z[0]))}
for dn in doors:
    final[dn] = join(dn, [doors[dn]] + parts[dn] + glass_to[dn])
    pivot[dn] = Vector(HINGES[dn])


SHEER = ("glass", "clear", "amberl", "redl", "taila", "tailm", "tailr", "revg", "numg")       # прозрачные слоты


def drop_buried(o, reach=.10):
    """Грани кузова, от которых ни один луч не уходит дальше reach: внутри стенок и коробов, за обивкой. Двери и кожух
    здесь не считаются преградой: они открываются. Стекло — тоже: сквозь него видно."""
    me = o.data
    see = [m in [MATS[k] for k in SHEER] for m in me.materials]
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons if not see[p.material_index]])
    fan = [Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))) for r, a in ((math.sqrt((k + .5) / 48), k * 2.39996) for k in range(48))]
    bad = set()
    for p in me.polygons:
        if see[p.material_index]:
            continue
        q = p.normal.to_track_quat("Z", "Y")
        at = [p.center] + [me.vertices[i].co.lerp(p.center, .12) for i in p.vertices]
        for i, j in zip(p.vertices, [*p.vertices[1:], p.vertices[0]]):   # длинный край: накладка закрывает углы и середину, а полоска у края видна
            a, b = me.vertices[i].co, me.vertices[j].co
            m = min(40, int((a - b).length / .012))
            at += [a.lerp(b, k / m).lerp(p.center, .05) for k in range(1, m)]
        if not any(tree.ray_cast(c + p.normal * .0008, q @ d, reach)[0] is None for c in at for d in fan):
            bad.add(p.index)
    print("BODY %s: невидимых граней убрано %d, треугольников %d" % (o.name, len(bad), sum(len(me.polygons[k].vertices) - 2 for k in bad)))
    nor = {p.index: [me.corner_normals[l].vector.copy() for l in p.loop_indices] for p in me.polygons if p.index not in bad}
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[k] for k in bad], context="FACES")
    bm.to_mesh(me)
    bm.free()
    me.normals_split_custom_set([n for k in sorted(nor) for n in nor[k]])


def indoors(f, k):
    """Салон и низ, кроме краски, войлока и стёкол."""
    c = f.calc_center_median()
    return k not in ("paint", "felt", "lamp", "amber", "red", "ruby", "reflect", "tailin", "lampin", *SHEER) and (c.z < .66 or abs(c.x) < .86 and -1.75 < c.y < 1.95 and c.z < 1.95)


drop_buried(final["Body"])
if not FULL:
    for o_ in final.values():
        simplify(o_, lambda f, k: k in ("glass", "pane"), .3)
    simplify(final["Body"], indoors, 2)
for name, o in final.items():                                   # начало координат — шарнир, в осях игры
    pv = pivot[name]
    o.data.transform(Matrix.Translation(-Vector((pv.x, -pv.z, pv.y))))
    o.matrix_world = Matrix.Translation(Vector((pv.x, -pv.z, pv.y)))
    print("PIVOT %-6s %.4f %.4f %.4f" % (name, pv.x, pv.y, pv.z) + (" ось %.4f %.4f %.4f" % tuple(AXES[name]) if name in AXES else ""))
for name, (o, pv) in chassis.items():                           # ходовая: оси физики, начало уже на шарнире
    o.matrix_world = Matrix.Translation(Vector((pv.x, -pv.z, pv.y)))
    print("PIVOT %-9s %.4f %.4f %.4f (оси физики)" % (name, pv.x, pv.y, pv.z))

# Краска, ржавчина и грязь запекаются из образцов tools/textures (CC0, Poly Haven), как у кабины и агрегатов.
# Стекло и рассеиватели фонарей — свои простые материалы.
TEX = os.path.join(ROOT, "tools", "textures")
LOOK = {
    "paint": ((.064, .066, .029), .0, .30, .0, .0, (.064, .066, .029), "fabric_leather_02", 1.0),      # краска снаружи: чистая глянцевая тёмная оливка (фото 14–17)
    "bay": ((.071, .073, .032), .0, .60, .0, .0, (.071, .073, .032), "fabric_leather_02", 1.0),        # та же краска в нише горловины (full): без лака — в нём отражалось бы небо, чуть светлее — свет от стенок свода
    "black": ((.018, .018, .019), .05, .60, .05, .7, (.06, .06, .06), "fabric_leather_02", 2.0),
    "chrome": ((.45, .45, .44), .9, .25, .05, .4, (.30, .30, .30), "rusty_metal_sheet", .5),
    "rubber": ((.013, .013, .013), .0, .55, .0, .25, (.030, .030, .030), "fabric_leather_02", 2.0),
    "steel": ((.040, .040, .038), .5, .60, .45, .9, (.12, .10, .08), "rusty_metal_sheet", .7),
    "frame": ((.0135, .0132, .0128), .0, .50, .0, .0, (.030, .030, .029), "fabric_leather_02", 2.0),        # чёрная краска железа снизу, новая
    "cloth": ((.024, .024, .026), .0, .95, .0, .0, (.024, .024, .026), "poly_wool_herringbone", 3.7),
    "cast": ((.0200, .0196, .0190), .0, .55, .0, .0, (.040, .040, .039), "fabric_leather_02", 2.0),          # литьё в чёрной краске: барабаны, мосты, кулаки
    "alu": ((.200, .200, .195), .6, .55, .0, .9, (.30, .30, .30), "rusty_metal_sheet", 1.0),         # картеры коробки и раздатки
    "mastic": ((.0095, .0093, .0090), .0, .90, .0, .0, (.0095, .0093, .0090), "fabric_leather_02", 1.5),     # днище и ниши под чёрной мастикой
    "vinyl": ((.075, .078, .080), .0, .70, .0, .45, (.11, .11, .11), "fabric_leather_02", 3.0),      # обивка салона, серый винил
    "zinc": ((.33, .29, .14), .8, .35, .05, .6, (.38, .36, .32), "rusty_metal_sheet", .5),           # оцинкованный крепёж
    "clean": ((.072, .092, .022), .0, .24, .0, .0, (.072, .092, .022), "fabric_leather_02", 1.0),      # краска внутри: чистая, глянцевая (7.webp)
    "panel": ((.080, .093, .107), .0, .55, .0, .0, (.080, .093, .107), "fabric_leather_02", 6.0),     # серо-синий винил дверей и бортов (7.webp)
    "bright": ((.50, .50, .48) if FULL else (.24, .24, .23), .9, .30, .0, .0, (.60, .60, .58) if FULL else (.24, .24, .23), "fabric_leather_02", 1.0),          # винты, алюминиевый корпус блока
    "label": ((.60, .60, .57), .0, .55, .0, .0, (.60, .60, .57), "fabric_leather_02", 1.0),
}
NEAT = ("bright", "label")   # ровный цвет без рисунка образца
SOLID = {"paint": "BodyCoat", "bay": "BodyBay", "clean": "BodyPaint", "panel": "BodyPanel"}      # краска и винил не запекаются: сжатие текстур и шум дают на гладком пятна
GLOW = {"paint": 0, "clean": .30, "panel": .10}  # в potato отражённого света нет: без слабого свечения потолок изнутри чёрный
GLOSS = ("bright",)                  # в potato карты блеска нет: отдельный материал с той же картинкой
LOW = {k: LOOK["frame"] for k in ("steel", "zinc", "chrome", "black")}      # ходовая: то же железо и крепёж, но в чёрной краске
LOW["alu"] = ((.0650, .0640, .0620), .0, .60, .0, .0, (.0800, .0790, .0770), "fabric_leather_02", 2.0)                        # серые торцы ступиц
LOW["rubber"] = ((.0170, .0167, .0162), .0, .85, .0, .0, (.030, .030, .029), "fabric_leather_02", 2.0)
# Простые материалы: имя, цвет, шероховатость, свечение, металл. Навеска снаружи новая и чистая: ей ровный цвет лучше атласа
PLAIN = {"glass": ("Glass", (.07, .09, .09, .16), .05, 0, 0), "lamp": ("Lamp", (.85, .85, .80, 1), .15, .3, 0),
         "amber": ("Amber", (.72, .155, .006, 1), .30, .05, .2), "red": ("Red", (.55, .02, .01, 1), .2, .3, 0),
         "gloss": ("BodyGlossBlack", (.0065, .0065, .0070, 1), .13, 0, 0), "plastic": ("BodyPlastic", (.022, .022, .023, 1), .50, 0, 0),
         "shiny": ("BodyChrome", (.62, .62, .60, 1), .22, .04, .85), "mirror": ("BodyMirror", (.80, .83, .84, 1), .03, 0, 1),
         "reflect": ("LampReflector", (.80, .82, .82, 1), .42, .05, .45), "clear": ("LensClear", (.80, .88, .88, .20), .04, 0, 0),
         "amberl": ("LensAmber", (.72, .100, .003, .54), .06, .02, 0), "redl": ("LensRed", (.09, .0013, .003, .50), .06, 0, 0),
         "ruby": ("LampRuby", (.28, .004, .008, 1), .30, 0, .5), "brass": ("BodyBrass", (.62, .42, .17, 1), .26, .04, .85),
         "satin": ("BodySatin", (.0095, .0095, .0100, 1), .42, 0, 0),
         "pane": ("Pane", (.012, .016, .016, .50), .04, 0, 0), "seal": ("Seal", (.013, .013, .013, 1), .5, 0, 0),
         # чёрная глянцевая эмаль диска; гайки тёплые, чтобы не синели от неба
         "disc": ("Disc", (.0065, .0064, .0062, 1), .20, 0, 0), "nut": ("Nut", (.52, .45, .36, 1), .32, 0, .85)}
IMG, MEAN = mk.load_textures(TEX, sorted({v[6] for v in LOOK.values()} | {"rust_coarse_01", "rusty_metal_04"}))
SIZE = 4096 if FULL else 2048
# Задний фонарь: материалы секций раздельные, чтобы зажигать по одной; картинки — tools/make_tail.py. Имя, шероховатость, свечение
TAIL_MATS = {"taila": ("TailAmber", .06, .03), "tailm": ("TailMiddle", .06, 0), "tailr": ("TailRed", .06, .03), "tailin": ("TailInside", .60, .08),
             "lampin": ("LampInside", .30, .04)}               # отражатель фары: tools/make_lamp.py
# Фонарь заднего хода и подсветка номера на двери: tools/make_reverse.py. Имя, шероховатость, свечение, картинка, нормали
DOOR_MATS = {"revg": ("ReverseGlass", .08, 0, "reverse.png" if FULL else "reverse_s.png", "reverse_n.png"),
             "revin": ("ReverseInside", .35, .03, "reverse_in.png", None), "numg": ("NumberGlass", .10, 0 if FULL else .05, "number.png", "number_n.png")}
OWN = [*PLAIN, *SOLID, *TAIL_MATS, *DOOR_MATS, "felt", "tire"]   # слоты со своим материалом: в атлас не пекутся
for k in [*PLAIN, *TAIL_MATS, *DOOR_MATS, "felt"]:
    LOOK[k] = ((.2, .2, .2), 0, .5, 0, 0, (.2, .2, .2), "fabric_leather_02")   # только чтобы было куда печь


def neat(slot):
    """Чистые слоты: ровный цвет без рисунка образца."""
    if slot in NEAT:
        return lambda col, h: h["mix"](0.0, LOOK[slot][0], LOOK[slot][0])


FELT_TILE = .25                  # сторона картинки войлока, м


def felt_picture():
    """Войлок: тёмно-серый, из спутанных ворсинок — чёрные и редкие светлые — и мягких комков. Картинка повторяется без швов."""
    import numpy as np
    n, s = (2048, 2) if FULL else (1024, 1)        # s — толщина ворсинки в точках, четверть миллиметра
    rnd = np.random.default_rng(452)
    img = np.full((n, n), .16, np.float32)
    k = 200000
    x, y, a = rnd.random(k) * n, rnd.random(k) * n, rnd.random(k) * 2 * np.pi
    length, turn = rnd.uniform(.0012, .0040, k) * n / FELT_TILE, rnd.normal(0, .05, k) / s
    kind, ink = rnd.random(k), .65 if s == 1 else .45
    tone = np.where(kind < .16, rnd.uniform(.45, .90, k), np.where(kind < .55, rnd.uniform(.02, .08, k), rnd.uniform(.10, .30, k))).astype(np.float32)
    for q in range(int(length.max()) + 1):
        on = q < length
        i, j = y[on].astype(int), x[on].astype(int)
        for d in range(s * s):
            at = (i + d // s) % n, (j + d % s) % n
            img[at] = img[at] * (1 - ink) + tone[on] * ink
        x += np.cos(a); y += np.sin(a); a += turn
    fy, fx = np.fft.fftfreq(n)[:, None] * n, np.fft.rfftfreq(n)[None] * n
    r = np.hypot(fy, fx)
    img = np.fft.irfft2(np.fft.rfft2(img) * np.clip(r / 24, .12, 1), (n, n))       # крупные пятна убрать: иначе на кожухе видно повтор
    lump = np.fft.irfft2(np.fft.rfft2(rnd.standard_normal((n, n))) * np.clip(r / 16, 0, 1) / np.maximum(r, 16) * np.exp(-(r / 200) ** 2), (n, n))
    img = np.clip((img - img.mean()) * .8 + .25, .02, .95) * np.clip(1 + .13 * lump / lump.std(), .5, 1.5)      # комки держат пестроту издали
    img *= .25 / img.mean()
    px = np.ones((n, n, 4), np.float32)
    px[..., :3] = np.clip(img[..., None] * np.array((1.01, 1.0, .98)), 0, 1)
    im = bpy.data.images.new("felt", n, n)
    im.pixels.foreach_set(px.ravel())
    im.update()
    im.pack()
    return im


def felt_uv(objs):
    """Войлоку — своя развёртка в метрах (проекция по нормали). Войлоку, краске и винилу — затенение углов в цвете вершин:
    войлок темнят все детали вокруг, гладкие слоты — только сами себя (чужая рамка на крупной сетке дала бы пятна)."""
    from mathutils.bvhtree import BVHTree
    own = {MATS[k]: k for k in ("felt", *SOLID)}
    pts, fs = [], {k: [] for k in own.values()}
    for o in objs:
        w, b, names = Matrix.Translation(OUT_AT[o.name]), len(pts), [own.get(m) for m in o.data.materials]
        pts += [w @ v.co for v in o.data.vertices]
        for p in o.data.polygons:
            f = tuple(b + i for i in p.vertices)
            fs["felt"].append(f)
            if names[p.material_index] in SOLID:
                fs[names[p.material_index]].append(f)
    trees = {k: BVHTree.FromPolygons(pts, f) for k, f in fs.items()}
    fan = [Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))) for r, a in ((math.sqrt((k + .5) / 40), k * 2.39996) for k in range(40))]
    def wool(at, n, c):
        q = n.to_track_quat("Z", "Y")
        hit = [trees["felt"].ray_cast(at + n * .004, q @ d, .16)[3] or .16 for d in fan]
        e = .30 + .70 * sum(e / .16 for e in hit) / len(fan) * (.30 + .70 * sum(min(1, e / .04) for e in hit) / len(fan))
        x, y, z = c.x, c.z, -c.y                   # выштамповка крышки: стенка мягко темнее (7.webp)
        if n.z > .3 and LZ0 < z < LE and y > cover_top(z, True) - .06:
            e *= 1 - .50 * math.exp(-((dent_in(x, z) - .6) / .45) ** 2)
        return e
    def smooth(slot, c, n):
        q, dark = n.to_track_quat("Z", "Y"), 0.0
        for d in fan:
            h = trees[slot].ray_cast(c + n * .0012, q @ d, .055)[3]
            dark += 0 if h is None else 1 - h / .055
        side = 1.0 if slot != "clean" else .78 + .22 * min(1, max(0, (n.z - .1) / .65))      # отвесное и потолок темнее полок
        return (1 - min(.35, dark / len(fan) * 1.25)) * side
    for o in objs:
        me = o.data
        names = [own.get(m) for m in me.materials]
        if not any(names):
            continue
        uv = me.uv_layers.active.data
        col = me.color_attributes.new("Shade", "FLOAT_COLOR", "CORNER")
        me.color_attributes.active_color = col
        me.color_attributes.render_color_index = me.color_attributes.active_color_index
        col.data.foreach_set("color", [1.0] * (4 * len(me.loops)))
        known, turn = {}, [c.vector.copy() for c in me.corner_normals]
        for p in me.polygons:
            slot = names[p.material_index]
            if slot is None:
                continue
            ax = max(range(3), key=lambda q: abs(p.normal[q]))
            u, v = [q for q in range(3) if q != ax]
            for l in p.loop_indices:
                vi = me.loops[l].vertex_index
                c = me.vertices[vi].co
                n = p.normal if slot == "felt" else turn[l]
                key = (slot, vi, tuple(round(q, 1) for q in n))
                q = OUT_AT[o.name] + c
                if slot == "panel" and n.dot(p.normal) > .8 and at_mm((q.x, q.z, -q.y)) in PANEL_N:
                    known[key] = 1.0               # поле обивки двери само себя не темнит: на частых столбцах выходила полоса
                if key not in known:
                    known[key] = wool(OUT_AT[o.name] + c.lerp(p.center, .08), p.normal, OUT_AT[o.name] + c) if slot == "felt" else smooth(slot, OUT_AT[o.name] + c, n)
                e = known[key]
                if slot == "felt":
                    uv[l].uv = (c[u] / FELT_TILE, c[v] / FELT_TILE)
                col.data[l].color = (e, e, e, 1)


def felt_material(m):
    m.name = "Felt"
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    b, tex = t.nodes.new("ShaderNodeBsdfPrincipled"), t.nodes.new("ShaderNodeTexImage")
    tex.image = felt_picture()
    t.links.new(tex.outputs[0], b.inputs["Base Color"])
    t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    b.inputs["Roughness"].default_value = 1


def tire_material(m):
    """Рисунок шины (tools/make_tire.py): в full с нормалями, в potato только цвет."""
    m.name = "Tire"
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    b = t.nodes.new("ShaderNodeBsdfPrincipled")
    t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    b.inputs["Roughness"].default_value = .78
    def image(file, name):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(TEX, file))
        n.image.name = name
        return n
    t.links.new(image("tire.png" if FULL else "tire_s.png", "tire").outputs[0], b.inputs["Base Color"])
    if FULL:
        n, nm = image("tire_n.png", "tire_normal"), t.nodes.new("ShaderNodeNormalMap")
        n.image.colorspace_settings.name = "Non-Color"
        t.links.new(n.outputs[0], nm.inputs["Color"])
        t.links.new(nm.outputs[0], b.inputs["Normal"])


def tail_material(m, name, rough, glow, file, normal):
    """Стекло или дно заднего фонаря с картинкой; прозрачность включает tools/extract_model.gd."""
    m.name = name
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    b = t.nodes.new("ShaderNodeBsdfPrincipled")
    t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    b.inputs["Roughness"].default_value = rough
    def image(file_):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(os.path.join(TEX, file_), check_existing=True)
        n.image.name = file_[:-4]
        return n
    tex = image(file)
    t.links.new(tex.outputs[0], b.inputs["Base Color"])
    if glow:                                      # с нулевым свечением картинка в glTF попала бы в полную силу
        t.links.new(tex.outputs[0], b.inputs["Emission Color"])
        b.inputs["Emission Strength"].default_value = glow
    if normal:
        t.links.new(tex.outputs[1], b.inputs["Alpha"])
        if FULL:
            n, nm = image(normal), t.nodes.new("ShaderNodeNormalMap")
            n.image.colorspace_settings.name = "Non-Color"
            t.links.new(n.outputs[0], nm.inputs["Color"])
            t.links.new(nm.outputs[0], b.inputs["Normal"])


def tail_uv(o):
    """Картинка фонаря ложится прямо сзади, отражателя фары — прямо спереди; на стенках стекла точки у края вытягиваются в рёбрышки."""
    me, tl = o.data, U.TAIL
    uv = (me.uv_layers.active or me.uv_layers.new(name="UVMap")).data
    own = [MATS[k] for k in TAIL_MATS]
    lamp = MATS["lampin"]
    rear = [(tl[b] - tl[a] + 2 * tl["pad"]) / 1000 for a, b in (("s0", "s1"), ("h0", "h1"))]
    for p in me.polygons:
        if me.materials[p.material_index] in own:
            front = me.materials[p.material_index] == lamp
            c, x, y = (LAMPS if front else TAILS)[0 if p.center.x > 0 else 1]
            size = [U.HEADLAMP["r"] * 2 / 1000] * 2 if front else rear
            for l in p.loop_indices:
                q = me.vertices[me.loops[l].vertex_index].co
                q = Vector((q.x, q.z, -q.y)) - c
                uv[l].uv = (q.dot(x) / size[0] + .5, q.dot(y) / size[1] + .5)


def door_lamps_uv(o, pv):
    """Картинка фонаря заднего хода ложится прямо сзади, стекло подсветки номера разворачивается вдоль корпуса. pv — начало координат двери."""
    me, rv, nl = o.data, U.REVERSE, U.NUMBER_LAMP
    uv = (me.uv_layers.active or me.uv_layers.new(name="UVMap")).data
    for p in me.polygons:
        m = me.materials[p.material_index]
        if m not in (MATS["revg"], MATS["revin"], MATS["numg"]):
            continue
        for l in p.loop_indices:
            q = me.vertices[me.loops[l].vertex_index].co
            q = Vector((q.x, q.z, -q.y)) + pv
            if m == MATS["numg"]:
                c, x, y, n = NUMBER_AT
                a, b, d = ((q - c).dot(w) * 1000 for w in (x, y, n))
                flat_, r = (nl["w"] - nl["high"]) / 2, nl["high"] / 2
                a = max(-flat_, min(flat_, a)) + math.copysign(r * math.atan2(max(0, abs(a) - flat_), -b), a)
                uv[l].uv = a / U.number_strip() + .5, (d - nl["lens"][0]) / (nl["lens"][1] - nl["lens"][0])
            else:
                c, x, y = REVERSE_AT
                uv[l].uv = [(q - c).dot(w) * 1000 / (rv[k] + 2 * rv["pad"]) + .5 for w, k in ((x, "w"), (y, "high"))]


def door_lamps_dirt(o, pv):
    """Слой грязи (dirt_overlay.gdshader) пропускает всё, что повёрнуто к середине машины, и на боках фонаря и подсветки номера
    обрывался бы прямой чертой. Нормали таких граней чуть наклонены назад: грязь ложится и на них, на глаз свет прежний."""
    me, new = o.data, [c.vector.copy() for c in o.data.corner_normals]
    back = lambda q: Vector((q.x, q.z, -q.y))                                                  # оси Blender → игры
    zones = [(REVERSE_AT[:3], U.REVERSE), (NUMBER_AT[:3], U.NUMBER_LAMP)]
    for p in me.polygons:
        q, f = back(p.center) + pv, back(p.normal)
        for (c, x, y), size in zones:
            n = x.cross(y)
            n = n if n.z < 0 else -n
            if abs((q - c).dot(x)) < size["w"] / 2000 + .007 and abs((q - c).dot(y)) < size["high"] / 2000 + .007 and (q - c).dot(n) > -.005 and f.dot(n) > -.3:
                for l in p.loop_indices:
                    v = back(me.vertices[me.loops[l].vertex_index].co) + pv
                    out, w = Vector((v.x, 0, v.z)).normalized(), back(new[l])
                    if w.dot(out) < .04:
                        w = (w + out * (.04 - w.dot(out))).normalized()
                        new[l] = Vector((w.x, -w.z, w.y))
    me.normals_split_custom_set(new)


def skin(name, maps, objs):
    """Запечённый материал на всё, кроме простых слотов."""
    m = mk.skin(name, maps, [])
    keep = [MATS[k] for k in OWN]
    shine, gloss = None, [MATS[k] for k in GLOSS]
    if not FULL and any(q in gloss for o in objs for q in o.data.materials):
        shine = m.copy()
        shine.name = name + "Gloss"
        next(n for n in shine.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Roughness"].default_value = .35
    for o in objs:
        o.location.x = 0
        mats = list(o.data.materials)
        pm = [mats[p.material_index] for p in o.data.polygons]
        if shine and any(q in gloss for q in mats):
            pm = [shine if q in gloss else q for q in pm]
            mats.append(shine)
        kept = [q for q in mats if q in keep or q == shine]
        o.data.materials.clear()
        o.data.materials.append(m)
        for q in kept:
            o.data.materials.append(q)
        for p, q in zip(o.data.polygons, pm):
            p.material_index = 1 + kept.index(q) if q in kept else 0


def uv_density(objs, size, pick=lambda o, p: True):
    """Настоящая плотность текстуры по развёртке, точек на метр."""
    uv_a = area = 0.0
    for o in objs:
        uv = o.data.uv_layers.active.data
        for p in o.data.polygons:
            if pick(o, p):
                q = [uv[i].uv for i in p.loop_indices]
                uv_a += abs(sum(q[i - 1].x * q[i].y - q[i].x * q[i - 1].y for i in range(len(q)))) / 2
                area += p.area
    return size * math.sqrt(uv_a / max(area, 1e-9)), uv_a


OWN.append(fit.SLOT)             # у фурнитуры дверей своя картинка
LOOK[fit.SLOT] = LOOK["felt"]
OUT_AT = {}                      # начало координат частей кузова в осях Blender


def bake(name, objs, size, importance=None, look={}):
    """Общая развёртка и запекание. importance: объект → множитель места в атласе. Закрытым граням (внутри стенок,
    под подушками, за обивкой) места достаётся меньше, наружной обшивке — полностью."""
    places = [o.matrix_world.copy() for o in objs]
    OUT_AT.update((o.name, w.translation.copy()) for o, w in zip(objs, places))
    low = {MATS[k].name for k in ("mastic", "frame")}            # днище и рама: их видно редко
    none = {MATS[k].name for k in OWN}                            # не запекаются: место почти не нужно
    weights = {}
    for o in objs:
        names = [m.name for m in o.data.materials]
        k = (importance or {}).get(o.name, 1.0)
        weights[o.name] = [k * (.42 + .58 * min(1.0, e / .22)) * (.04 if names[p.material_index] in none else .75 if names[p.material_index] in low else 1.0)
                           for e, p in zip(mk.exposure(o), o.data.polygons)]
        o.matrix_world = Matrix.Identity(4)
    mk.unwrap(objs, margin=2.5 / size, shape="CONCAVE", weights=weights)
    nodes = [mk.shade(MATS[q], look.get(q, LOOK[q]), IMG, MEAN, neat(q)) for q in LOOK if any(MATS[q].name in o.data.materials for o in objs)]
    black = (MATS["black"], MATS["rubber"])
    dens = uv_density(objs, size, lambda o, p: o.data.materials[p.material_index] in black)[0]
    maps = mk.bake_maps(nodes, size, name.lower())
    skin(name, maps, objs)
    for o, w in zip(objs, places):
        o.matrix_world = w
    d, used = uv_density(objs, size)
    print("BAKE %s %d: %.1f м2, занято %.0f%% атласа, в среднем %.0f точек на метр" % (name, size, sum(p.area for o in objs for p in o.data.polygons), 100 * used, d))
    if name == "Body":
        print("BAKE чёрная навеска и резина: %.0f точек на метр" % dens)
    felt_uv(objs)
    for o in objs if not FULL else ():              # potato: в нише горловины та же краска, что снаружи, — на вызов отрисовки меньше
        ms = o.data.materials
        if MATS["bay"].name in ms:
            for p in o.data.polygons:
                if ms[p.material_index] == MATS["bay"]:
                    p.material_index = ms.find(MATS["paint"].name)


def flat():
    """Без запекания (NOBAKE=1): ровный цвет слотов, чтобы быстро посмотреть форму."""
    for k, m in MATS.items():
        m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        c = LOOK[k][0] if k in LOOK and k not in PLAIN else (.05, .05, .05)
        b.inputs["Base Color"].default_value = (*[min(1, q * 2.2) for q in c], 1)
        b.inputs["Roughness"].default_value = .6


OUT = os.path.join(ROOT, "godot", "vehicle", "model_ultra" if FULL else "model", "bukhanka.glb")
WORN, LOWER = [*final.values(), chassis["Wheel"][0]], [o for o, _ in chassis.values() if o.name != "Wheel"]
KINDS = wear.slots(WORN + LOWER, MATS)           # запоминаются до запекания: потом слоты сливаются в один материал
if os.environ.get("NOBAKE"):
    flat()
else:
    shocks = [o for n, (o, _) in chassis.items() if n.startswith("Shock")]      # здесь они в осях физики, выше места: верх торчит в пол и даёт пятно
    for o in shocks:
        o.hide_render = True
    bake("Body", list(final.values()), SIZE)
    for o in shocks:
        o.hide_render = False
    bake("Chassis", [o for o, _ in chassis.values() if o.name != "Wheel"], SIZE // 2, {"Hub_FL": 1.2, "Hub_FR": 1.2}, LOW)       # у колеса свои материалы
if not os.environ.get("NOBAKE"):
    felt_material(MATS["felt"])
tire_material(MATS["tire"])
fit.material(MATS[fit.SLOT])
for o in final.values():
    fit.put_uv(o, MATS[fit.SLOT])
tail_uv(final["Body"])
for k, (nm, rough, em) in TAIL_MATS.items():
    tail_material(MATS[k], nm, rough, em, *((k[:4] + "_in.png", None) if k.endswith("in") else ("tail.png" if FULL else "tail_s.png", "tail_n.png")))
door_lamps_uv(final["Door3"], pivot["Door3"])
door_lamps_dirt(final["Door3"], pivot["Door3"])
for k, look_ in DOOR_MATS.items():
    tail_material(MATS[k], *look_)
grain_ = mk.grain("body_grain") if FULL else None                      # одна картинка на пластик, отражатели и цветные вставки
for k, (nm, col, rough, em, metal) in PLAIN.items():                   # простые материалы
    m = MATS[k]
    m.name = nm
    t = m.node_tree
    t.nodes.clear()
    b = t.nodes.new("ShaderNodeBsdfPrincipled")
    t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
    b.inputs["Base Color"].default_value = col
    b.inputs["Alpha"].default_value = col[3]
    b.inputs["Roughness"].default_value = rough
    b.inputs["Emission Color"].default_value = col
    b.inputs["Emission Strength"].default_value = em
    b.inputs["Metallic"].default_value = metal
    if k in ("plastic", "reflect", "amber", "ruby") and FULL:   # зерно литого пластика; в Godot проекция трипланарная: tools/extract_model.gd
        im, nm_ = t.nodes.new("ShaderNodeTexImage"), t.nodes.new("ShaderNodeNormalMap")
        im.image = grain_
        t.links.new(im.outputs[0], nm_.inputs["Color"])
        t.links.new(nm_.outputs[0], b.inputs["Normal"])
    m.use_backface_culling = k == "pane"
if not os.environ.get("NOBAKE"):
    for k, nm in SOLID.items():                                 # гладкие материалы ровного цвета
        m, (col, _, rough) = MATS[k], LOOK[k][:3]
        m.name = nm
        t = m.node_tree
        t.nodes.clear()
        b = t.nodes.new("ShaderNodeBsdfPrincipled")
        t.links.new(b.outputs[0], t.nodes.new("ShaderNodeOutputMaterial").inputs[0])
        b.inputs["Base Color"].default_value = (*col, 1)
        b.inputs["Roughness"].default_value = rough
        if k in GLOW and not FULL:
            b.inputs["Emission Color"].default_value = (*col, 1)
            b.inputs["Emission Strength"].default_value = GLOW[k]
if not os.environ.get("NOBAKE"):                    # маски износа: у кузова, дверей, кожуха и диска — своя развёртка, у ходовой — та же, что у краски
    wear.unwrap(WORN, KINDS, SIZE)
    wear.make(WORN, KINDS, SIZE, "Wear", os.path.join(os.path.dirname(OUT), "wear_body.png"), WORN[-1:], LOWER)
    wear.make(LOWER, KINDS, SIZE // 2, "UVMap", os.path.join(os.path.dirname(OUT), "wear_chassis.png"), LOWER)
for m in list(bpy.data.materials):
    if m.users == 0:
        bpy.data.materials.remove(m)

total = sum(len(p.vertices) - 2 for o in bpy.data.objects for p in o.data.polygons)
print("TOTAL", total)
if os.environ.get("OUT_DIR"):
    OUT = os.path.join(os.environ["OUT_DIR"], "bukhanka.glb")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.environ["OUT_DIR"], "body_test.blend"))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False)
print("SAVED", OUT, os.path.getsize(OUT) // 1024, "KB")
