"""Своя буханка с нуля: кузов, двери, стёкла и оснастка по заводскому чертежу УАЗ-220695 и фото.

    blender -b --factory-startup -P tools/build_body.py -- potato
    blender -b --factory-startup -P tools/build_body.py -- full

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
from uaz452 import lerp_table as T

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
WALL = 61                        # (1940 − 1818) / 2
GAP = 4                          # зазор двери, мм
bpy.ops.wm.read_factory_settings(use_empty=True)
MATS = {k: bpy.data.materials.new("Slot_" + k)
        for k in ("paint", "black", "chrome", "glass", "lamp", "amber", "red", "rubber", "steel", "cloth", "felt", "frame", "bottom")}
mk.setup(MATS, FULL)
for k, c in (("paint", (.18, .22, .08)), ("black", (.02, .02, .02)), ("chrome", (.7, .7, .7)), ("glass", (.25, .3, .32)),
             ("lamp", (.9, .9, .85)), ("amber", (1, .45, .05)), ("red", (.7, .03, .02)), ("rubber", (.03, .03, .03)), ("steel", (.4, .4, .4)),
             ("cloth", (.03, .03, .03)), ("felt", (.06, .06, .05)), ("frame", (.03, .03, .03))):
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
    Hf = actual_h(hn, T(U.FRONT, hn))
    Hr = actual_h(hn, T(U.REAR_PROFILE, hn))
    xf, xr = T(U.FRONT, Hf), T(U.REAR_PROFILE, Hr)
    W = half_width(hn if hn >= LOW_TOP else (Hf + Hr) / 2, roof_a)
    cf, cr = U.CORNER_FRONT, U.CORNER_REAR
    asf, asr = min(cf["as_"], W * .9), min(cr["as_"], W * .9)
    axf = min(cf["ax"], (xr - xf) * .35)
    axr = min(cr["ax"], (xr - xf) * .25)
    sf, sr = W - asf, W - asr                     # ширина плоской части переда и зада
    pts = []
    for k in range(nf):                           # перед: чуть выпуклый, середина впереди
        t = k / nf
        S = sf * t
        pts.append((xf + cf["bulge"] * t * t, S))
    for k in range(nc):                           # передний угол — четверть эллипса
        a = math.pi / 2 * k / nc
        pts.append((xf + cf["bulge"] + axf * (1 - math.cos(a)), sf + asf * math.sin(a)))
    x0, x1 = xf + cf["bulge"] + axf, xr - cr["bulge"] - axr
    for k in range(ns):                           # борт
        pts.append((x0 + (x1 - x0) * k / ns, W))
    for k in range(ncr):                          # задний угол
        a = math.pi / 2 * k / ncr
        pts.append((x1 + axr * math.sin(a), W - asr * (1 - math.cos(a))))
    for k in range(nr + 1):                       # зад: от угла к середине
        t = 1 - k / nr
        pts.append((xr - cr["bulge"] * t * t, sr * t))
    out = [(X, actual_h(hn, X), S) for X, S in pts]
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


def shell():
    n = (14, 22, 80, 14, 10) if FULL else (8, 12, 44, 8, 6)
    hs = [U.SILL, 560, 630, 700]
    h = LOW_TOP
    step = 40 if FULL else 75
    while h < U.DRIP - 15:
        hs.append(h)
        h += step
    keys = [U.BELT - 20, U.BELT - 6, U.BELT, U.BELT + 6, U.BELT + 20, 1405, U.WIN_LO, U.DRIP - 15]   # рёбра — точно в пояс
    hs = sorted(set(round(q) for q in hs + keys))
    hs = [q for k, q in enumerate(hs) if k == 0 or q - hs[k - 1] > 4]
    rings = [ring(q, n=n)[0] for q in hs]
    nr = 16 if FULL else 9
    for k in range(1, nr + 1):                    # скат крыши от жёлоба к середине
        a = math.pi / 2 * k / (nr + 1)
        hh = U.DRIP + U.ROOF_DROP * math.sin(a) ** .55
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
    """Скругляет углы плоского многоугольника (пары u, v) радиусом r."""
    out = []
    m = len(pts2)
    for k in range(m):
        p0, p1, p2 = Vector(pts2[k - 1]), Vector(pts2[k]), Vector(pts2[(k + 1) % m])
        a, b = (p0 - p1), (p2 - p1)
        la, lb = a.length, b.length
        rr = min(r, la / 2.05, lb / 2.05)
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


def arch_poly(x0, x1, h_low, r):
    """Контур двери, низ которой обходит арку колеса (центр — передний мост)."""
    cx, ch = U.XF, U.AXLE_H
    pts = []
    for k in range(25):
        a = math.pi - math.pi * k / 24
        x, h = cx + r * math.cos(a), ch + r * math.sin(a)
        if x0 <= x <= x1:
            pts.append((x, max(h, h_low)))
    return pts


# ------------------------------------------------------------------ Сборка кузова
body = shell()
skin_ref = copy(body, "SkinRef")                 # нетронутая оболочка: по ней ложатся стёкла
skin_ref.hide_render = True


def thicken(o, t=WALL):
    """Толщина стенки внутрь; кромки проёмов получаются сами."""
    md = o.modifiers.new("s", "SOLIDIFY")
    md.thickness = t / 1000
    md.offset = -1
    md.use_even_offset = False             # «ровная» толщина на узких клиньях после разрезов даёт иглы
    md.use_quality_normals = True
    md.use_rim = True
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier="s")

# Колёсные арки
for xc in (U.XF, U.XR):                         # только борта: дно между колёсами остаётся
    for sg in (1, -1):
        c = prism("Arch", [G(xc + U.ARCH_R * math.cos(a), U.AXLE_H + U.ARCH_R * math.sin(a), sg * 950)
                           for a in (2 * math.pi * k / 40 for k in range(40))], (1, 0, 0), .25)
        boolean(body, c, "DIFFERENCE")

# Двери: контуры в плоскости борта
DF, DS, DR = U.DOOR_FRONT, U.DOOR_SIDE, U.DOOR_REAR
front_poly = ([(DF["x0"], DF["h0"]), (DF["x0"], 1300), (375, 1420), (560, DF["h1"]), (DF["x1"], DF["h1"])]
              + [(DF["x1"], h) for h in (900,)] + list(reversed(arch_poly(DF["x0"], DF["x1"], DF["h0"], U.ARCH_R + 25))))
side_poly = [(DS["x0"], DS["h0"]), (DS["x0"], DS["h1"]), (DS["x1"], DS["h1"]), (DS["x1"], DS["h0"])]
doors = {}


def cut_door(name, outline, axis, depth, side_s):
    """Вырезает дверь из кузова. side_s — с какой стороны (знак S) брать кусок."""
    big = prism(name + "_gap", outline(GAP / 2), axis, depth)
    small = prism(name + "_cut", outline(-GAP / 2), axis, depth)
    piece = copy(body, name)
    boolean(piece, small, "INTERSECT")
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
# Передние двери: призма поперёк машины на одну сторону (S > 0 — водитель, S < 0 — пассажир).
for name, sgn in (("Door0", 1), ("Door1", -1)):     # призма только на толщину борта: S 0,80…1,10 м
    cut_door(name, lambda d, p=front_poly, s=sgn: [q + Vector((s * .95, 0, 0)) for q in side_outline(grow(p, d), 8)],
             (1, 0, 0), .15, sgn)
cut_door("Door2", lambda d: [q + Vector((-.95, 0, 0)) for q in side_outline(grow(side_poly, d), 10)], (1, 0, 0), .15, -1)
# Задние двери: общий проём, потом две створки с зазором посередине (контур в плоскости S, H)
def rear_outline(s0, s1, d):
    rp = orient([(s0, DR["h0"]), (s1, DR["h0"]), (s1, DR["h1"]), (s0, DR["h1"])])
    return [G(4300, h, s) for s, h in rounded(grow(rp, d), 12)]
gap = prism("Rear_gap", rear_outline(-DR["s"], DR["s"], GAP / 2), (0, 1, 0), .12)
for name, s0, s1 in (("Door3", GAP / 2, DR["s"]), ("Door4", -DR["s"], -GAP / 2)):
    piece = copy(body, name)
    boolean(piece, prism(name + "_cut", rear_outline(s0, s1, -GAP / 2), (0, 1, 0), .12), "INTERSECT")
    doors[name] = piece
boolean(body, gap, "DIFFERENCE")

# Окна: боковые насквозь (одинаковые с двух сторон), передние двери, лобовое, задние.
cutters = []
for x0, x1 in U.WINDOWS:
    cutters.append(prism("Win", side_outline([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)], U.WIN_R), (1, 0, 0), 1.2))
fg = U.FRONT_GLASS
door_glass = orient([(430, U.WIN_LO), (fg["x1"], U.WIN_LO), (fg["x1"], U.WIN_HI), (575, U.WIN_HI)])
cutters.append(prism("WinF", side_outline(door_glass, 45), (1, 0, 0), 1.2))
ws = U.WINDSHIELD
wpoly = orient([(-ws["s"], ws["h0"]), (ws["s"], ws["h0"]), (ws["s"], ws["h1"]), (-ws["s"], ws["h1"])])
cutters.append(prism("WinW", [G(300, h, s) for s, h in rounded(wpoly, ws["r"])], (0, 1, 0), .32))
gr = U.GRILLE
# проём решётки — арка: бока прямые, верх — полуэллипс высотой 130 мм
grille_poly = [(-gr["bottom"], gr["h0"] + 20)] + [(gr["bottom"] * -math.cos(math.pi * k / 24), gr["h1"] - 130 + 130 * math.sin(math.pi * k / 24))
                                                for k in range(25)] + [(gr["bottom"], gr["h0"] + 20), (gr["bottom"] - 20, gr["h0"]), (-gr["bottom"] + 20, gr["h0"])]
grille_poly = orient(grille_poly)
cutters.append(prism("WinG", [G(0, h, s) for s, h in grille_poly], (0, 1, 0), .25))
rw = U.REAR_WINDOWS
for sg in (1, -1):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    cutters.append(prism("WinR", [G(4300, h, s) for s, h in rounded(p, rw["r"])], (0, 1, 0), .35))
for part in [body] + list(doors.values()):
    for c in cutters:
        boolean(part, c, "DIFFERENCE")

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
    if not os.environ.get("NOTHICK"):
        thicken(o)
for o in list(bpy.data.objects):
    if o.hide_render and o.name != "SkinRef" and not os.environ.get("KEEP"):
        bpy.data.objects.remove(o)

# ------------------------------------------------------------------ Стёкла: плоский контур, прижатый к нетронутой оболочке
from mathutils.bvhtree import BVHTree
SKIN = BVHTree.FromObject(skin_ref, bpy.context.evaluated_depsgraph_get())


def hit(origin, direction):
    """Точка на наружной поверхности кузова: луч снаружи. Мимо — пробует на 5 мм ниже."""
    d = Vector(direction).normalized()
    for k in range(8):
        loc, nor, _, _ = SKIN.ray_cast(Vector(origin) - Vector((0, 0, .005 * k)), d)
        if loc is not None:
            return loc, nor
    raise RuntimeError("луч мимо кузова из %s" % (tuple(round(q, 3) for q in origin),))


def glass(name, outline, axis, depth=.35, side=None, inset=.020):
    """Стекло — кусок нетронутой оболочки по контуру окна (точки Blender, призма вдоль axis), утопленный внутрь.
    Так оно повторяет изгиб кузова без граней. side — оставить только этот борт (знак x)."""
    g = copy(skin_ref, name)
    g.hide_render = False
    cutter = prism(name + "_c", outline, axis, depth)
    boolean(g, cutter, "INTERSECT")
    bpy.data.objects.remove(cutter)
    bm = bmesh.new()
    bm.from_mesh(g.data)
    if side is not None:
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.x * side < 0], context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for v in bm.verts:
        v.co -= v.normal * inset
    bm.to_mesh(g.data)
    bm.free()
    g.data.materials.clear()
    g.data.materials.append(MATS["glass"])
    for p in g.data.polygons:
        p.material_index = 0
    return g


glass_to = {k: [] for k in ["Body"] + list(doors)}
for i, (x0, x1) in enumerate(U.WINDOWS):
    poly = orient([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)])
    for sgn in (1, -1):
        g = glass("Glass", side_outline(grow(poly, 14), U.WIN_R), (1, 0, 0), 1.2, sgn)
        glass_to["Door2" if (i == 1 and sgn < 0) else "Body"].append(g)
for sgn, dn in ((1, "Door0"), (-1, "Door1")):
    glass_to[dn].append(glass("Glass", side_outline(grow(door_glass, 14), 45), (1, 0, 0), 1.2, sgn))
glass_to["Body"].append(glass("Glass", [G(300, h, s) for s, h in rounded(grow(wpoly, 14), ws["r"])], (0, 1, 0), .32))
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


def seal(pts):
    """Резиновый уплотнитель — замкнутая трубка по поверхности кузова."""
    mk.tube("rubber", pts + pts[:1], .0085, 8 if FULL else 6)


for i, (x0, x1) in enumerate(U.WINDOWS):
    poly = orient([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)])
    for sg in (1, -1):
        seal([on_side(x_, h_, sg, .002)[0] for x_, h_ in densify(rounded(grow(poly, 6), U.WIN_R))])
        xm = (x0 + x1) / 2                       # сдвижное стекло: средняя стойка и полозья сверху и снизу
        c, n = on_side(xm, (U.WIN_LO + U.WIN_HI) / 2, sg)
        plate_box("black", c - n * .021, n, UP, .024, (U.WIN_HI - U.WIN_LO) / 1000 - .01, .016, .003)
        for h_ in (U.WIN_LO + 14, U.WIN_HI - 14):
            rail = [on_side(x_, h_, sg, -.016)[0] for x_ in range(x0 + 40, x1 - 39, 60)]
            mk.tube("black", rail, .007, 6)
        emit("Seal", "Door2" if (i == 1 and sg < 0) else "Body")
for sg, dn in ((1, "Door0"), (-1, "Door1")):
    seal([on_side(x_, h_, sg, .002)[0] for x_, h_ in densify(rounded(grow(door_glass, 6), 45))])
    a_, n = on_side(690, U.WIN_LO + 10, sg, -.010)                       # стойка форточки
    b_, _ = on_side(640, U.WIN_HI - 10, sg, -.010)
    mk.tube("black", [a_, b_], .011, 8)
    emit("Seal", dn)
seal([on_front(s_, h_, .002)[0] for s_, h_ in densify(rounded(grow(wpoly, 6), ws["r"]), 50)])
emit("Seal", "Body")
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    seal([on_rear(s_, h_, .002)[0] for s_, h_ in densify(rounded(grow(p, 6), rw["r"]))])
    emit("Seal", dn)

# --- Перед: фары в выпуклых гнёздах, повторители, решётка, табличка, бампер, буксирные проушины
hl, tn = U.HEADLAMP, U.TURN
for sg in (1, -1):
    c, n = on_front(sg * hl["s"], hl["h"])
    mk.turned("paint", c - n * .02, n, ((0, hl["bezel"] / 1000 + .012), (.032, hl["bezel"] / 1000 + .006),
                                        (.046, hl["bezel"] / 1000 - .004), (.050, hl["bezel"] / 1000 - .012)), 28 if FULL else 18, .004)
    mk.turned("chrome", c + n * .048, n, ((0, hl["r"] / 1000 + .022), (.010, hl["r"] / 1000 + .018),
                                          (.014, hl["r"] / 1000 + .004), (.008, hl["r"] / 1000)), 28 if FULL else 18, .002)
    R_ = hl["r"] / 1000
    lens = [(0, R_)]
    for k in range(1, 7):                       # концентрические пояски рассеивателя
        r_ = R_ * (1 - k / 7)
        dz = .030 * (1 - (r_ / R_) ** 2)
        lens += [(dz, r_ + .003), (dz + .0015, r_)]
    mk.turned("lamp", c + n * .050, n, tuple(lens + [(.031, .001)]), 32 if FULL else 18, 0)
    up_ = (UP - n * UP.dot(n)).normalized()
    rt_ = up_.cross(n)
    mk.bolts("chrome", [c + n * .063 + (up_ * math.cos(a_) + rt_ * math.sin(a_)) * (R_ + .013) for a_ in (0, 2.1, 4.2)], n, .005, .004)
    c, n = on_front(sg * tn["s"], tn["h"])
    mk.turned("chrome", c - n * .01, n, ((0, tn["r"] / 1000 + .012), (.022, tn["r"] / 1000 + .010), (.026, tn["r"] / 1000)), 20, .002)
    mk.turned("amber", c + n * .024, n, ((0, tn["r"] / 1000), (.012, tn["r"] / 1000 * .85), (.018, .002)), 20, 0)
gr = U.GRILLE
# решётка: арка с прямыми боками, рамка по краю, за ней мелкая сетка; сквозь неё виден радиатор
frame = [on_front(s_, h_, .003)[0] for s_, h_ in densify(grille_poly, 30)]
mk.tube("black", frame + frame[:1], .011, 8 if FULL else 6)
pitch = 26 if FULL else 40
ARCH_H = gr["h1"] - 130


def arch_top(s_):
    """Верх арки решётки на этом S."""
    return ARCH_H + 130 * math.sqrt(max(0.0, 1 - (s_ / gr["bottom"]) ** 2))


h_ = gr["h0"] + pitch / 2
while h_ < gr["h1"] - 8:
    w = gr["bottom"] if h_ <= ARCH_H else gr["bottom"] * math.sqrt(max(0.0, 1 - ((h_ - ARCH_H) / 130) ** 2))
    if w > 30:
        mk.tube("black", [on_front(s_, h_, -.028)[0] for s_ in (-w + 6, 0, w - 6)], .0028, 5)
    h_ += pitch
s_ = -gr["bottom"] + pitch / 2
while s_ < gr["bottom"] - 8:
    mk.tube("black", [on_front(s_, h_, -.028)[0] for h_ in (gr["h0"] + 6, (gr["h0"] + arch_top(s_)) / 2, arch_top(s_) - 6)], .0028, 5)
    s_ += pitch
pl = U.PLATE
c, n = on_front(0, (pl["h0"] + pl["h1"]) / 2)
plate_box("paint", c - n * .004, n, UP, pl["s"] * 2 / 1000, (pl["h1"] - pl["h0"]) / 1000, .008, .010)   # выштамповка
bf = U.BUMPER_F
bump = []                                       # бампер: короб с загнутыми концами и торцевыми заглушками
for s_ in [x * bf["s"] / (20 if FULL else 12) for x in range(-(20 if FULL else 12), (20 if FULL else 12) + 1)]:
    bend = max(0.0, abs(s_) - 760) / 160        # концы загибаются назад на 90 мм
    xf = bf["x0"] + 90 * bend ** 2
    sec = [(xf, bf["h0"] + 12), (xf, bf["h1"] - 12), (xf + 12, bf["h1"]), (bf["x1"], bf["h1"]), (bf["x1"], bf["h0"]), (xf + 12, bf["h0"])]
    bump.append([U.game(x_, h_, s_) for x_, h_ in sec])
mk.loft("black", bump, caps=True, bevel=.004)
mk.bolts("steel", [Vector(U.game(bf["x0"] - 1, (bf["h0"] + bf["h1"]) / 2, s_)) for s_ in (-640, -220, 220, 640)], (0, 0, 1), .011, .008)
for sg in (1, -1):
    a_ = U.game(bf["x1"], 600, sg * 600)
    mk.box("black", (sg * .6 - .03, U.YG + .50, a_[2] - .02), (sg * .6 + .03, U.YG + .58, a_[2] + .14))      # кронштейн бампера
    mk.tube("black", [U.game(-5, 520, sg * 520), U.game(-55, 500, sg * 520), U.game(-60, 450, sg * 520), U.game(-20, 430, sg * 520)], .012, 8)
emit("Front", "Body")

# --- Зад: фонари на углах, бампер, номерная площадка
tl = U.TAIL
for sg in (1, -1):
    s_m = sg * (tl["s0"] + tl["s1"]) / 2
    c, n = on_rear(s_m, (tl["h0"] + tl["h1"]) / 2)
    w_, h_ = (tl["s1"] - tl["s0"]) / 1000, (tl["h1"] - tl["h0"]) / 1000
    plate_box("black", c, n, UP, w_ + .02, h_ + .02, .018, .004)
    for (f0, f1), m in (((0, .42), "red"), ((.42, .70), "amber"), ((.70, .82), "lamp"), ((.82, 1.0), "red")):
        cc = c + UP * (h_ / 2 - h_ * (f0 + f1) / 2) + n * .018
        plate_box(m, cc, n, UP, w_ - .012, h_ * (f1 - f0) - .006, .008, .002)
br = U.BUMPER_R
sec = [(br["x0"], br["h0"]), (br["x0"], br["h1"]), (br["x1"] - 15, br["h1"]), (br["x1"], br["h1"] - 15), (br["x1"], br["h0"])]
mk.loft("black", [[U.game(x_, h_, s_) for x_, h_ in sec] for s_ in (-br["s"], -40, 40, br["s"])], caps=True, bevel=.004)
for sg in (1, -1):
    c = Vector(U.game(br["x1"] + 1, 622, sg * 870))
    plate_box("red", c, -FWD, UP, .08, .035, .004, .001)                        # катафоты
    c, n = on_rear(sg * (tl["s0"] + tl["s1"]) / 2, tl["h0"] - 45)              # круглый катафот под фонарём
    mk.turned("black", c, n, ((0, .032), (.010, .032), (.012, .028)), 18, .002)
    mk.turned("red", c + n * .010, n, ((0, .026), (.006, .022), (.008, .002)), 18, 0)
mk.bolts("steel", [Vector(U.game(br["x1"] + 1, (br["h0"] + br["h1"]) / 2, s_)) for s_ in (-760, -420, 420, 760)], (0, 0, -1), .011, .008)
hitch = U.game(br["x1"] + 60, br["h0"] + 10, 0)                               # тягово-сцепное: крюк в коробке
mk.box("black", (-.09, U.YG + br["h0"] / 1000 - .06, U.game(br["x1"], 0)[2] - .10), (.09, U.YG + br["h0"] / 1000 + .02, U.game(br["x1"], 0)[2] + .02), .008)
mk.turned("steel", (0, hitch[1], hitch[2]), (0, 0, -1), ((0, .025), (.05, .025), (.07, .035), (.09, .030), (.10, .012)), 14, .002)
for sg in (1, -1):                                                              # ступени на бампере
    plate_box("steel", Vector(U.game(br["x0"] + 60, br["h1"] + 1, sg * 400)), UP, -FWD, .32, .10, .004, .002)
emit("Rear", "Body")

# --- Борта: жёлоб над окнами, ребро по поясу, рёбра крыши, ручки, петли, лючки, жалюзи, фонари
for sg in (1, -1):
    gut = [on_side(x_, U.DRIP + 5, sg, .010)[0] for x_ in range(520, 4280, 120 if FULL else 240)]
    mk.tube("paint", gut, .011, 8 if FULL else 6)
    belt = [on_side(x_, U.BELT, sg, .002)[0] for x_ in range(380, 4280, 120 if FULL else 240)]
    mk.tube("paint", belt, .007, 6)
for xr in U.ROOF_RIBS:
    rib = [on_roof(xr, s_, .004)[0] for s_ in range(-860, 861, 60 if FULL else 120)]
    mk.tube("paint", rib, .014, 8 if FULL else 6)
for sg in (1, -1):                              # габаритные фонари на краю крыши, повторители на крыльях
    c, n = on_roof(1400, sg * 870)
    mk.turned("amber", c, n, ((0, .028), (.016, .024), (.026, .010), (.030, .002)), 14, 0)
    c, n = on_side(420, 1150, sg)
    mk.turned("amber", c, n, ((0, .020), (.010, .016), (.014, .002)), 12, 0)
emit("Trim", "Body")


def handle(group, c, n, along):
    """Ручка двери: чёрное основание и скоба."""
    plate_box("black", c, n, UP, .17, .055, .010, .004)
    a = along.normalized()
    mk.tube("steel", [c + n * .010 - a * .06, c + n * .028 - a * .045, c + n * .030 + a * .045, c + n * .012 + a * .06], .009, 8)
    mk.turned("chrome", c + n * .010 + a * .105, n, ((0, .013), (.008, .012), (.010, .009)), 14, .001)     # личинка замка
    mk.box("black", tuple(min(p, q) for p, q in zip(c + n * .0195 + a * .105 - Vector((.002, .002, .002)), c + n * .0195 + a * .105 + Vector((.002, .002, .002)))),
           tuple(max(p, q) for p, q in zip(c + n * .0195 + a * .105 - Vector((.002, .002, .002)), c + n * .0195 + a * .105 + Vector((.002, .002, .002)))))
    emit("Handle", group)


for sg, dn in ((1, "Door0"), (-1, "Door1")):
    c, n = on_side(1205, 1265, sg)
    handle(dn, c, n, FWD)
    for h_ in (770, 1290):                         # наружные петли спереди двери
        c, n = on_side(295, h_, sg)
        plate_box("black", c, n, UP, .05, .09, .028, .006)
        mk.tube("steel", [c + n * .028 + UP * .06, c + n * .028 - UP * .06], .008, 8)
        emit("Hinge", "Body")
c, n = on_side(2730, 1265, -1)
handle("Door2", c, n, FWD)
for h_ in (640, 1700):
    c, n = on_side(1945, h_, -1)
    plate_box("black", c, n, UP, .05, .10, .026, .006)
    emit("Hinge", "Body")
for sg in (1, -1):                                 # лючки бензобаков
    c, n = on_side(1700, 820, sg)
    plate_box("paint", c, n, UP, .10, .16, .004, .02)
    emit("Flap", "Body")
for k in range(6):                                 # жалюзи вентиляции справа
    c, n = on_side(1620, 1235 + k * 18, -1)
    plate_box("black", c, n, UP, .065, .008, .006, .001)
emit("Vent", "Body")

# Задние двери: петли по краям, ручка, номерная площадка
dr = U.DOOR_REAR
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    for h_ in (900, 1650):
        c, n = on_rear(sg * (dr["s"] + 15), h_)
        plate_box("black", c, n, UP, .045, .10, .024, .005)
        emit("Hinge", "Body")
c, n = on_rear(380, 1180)
handle("Door3", c, n, Vector((1, 0, 0)))
c, n = on_rear(230, 850)
plate_box("lamp", c, n, UP, .52, .112, .006, .003)
emit("Plate", "Door3")

# Зеркала: два прутка от передней стойки, корпус со скруглёнными краями, стекло
for sg in (1, -1):
    base, n = on_side(400, 1440, sg)
    base2, _ = on_side(330, 1120, sg)
    head = base + Vector((sg * .20, .10, -.03))
    mk.tube("black", [base, base + Vector((sg * .08, .03, .01)), head + Vector((-sg * .02, -.08, 0))], .010, 8)
    mk.tube("black", [base2, base2 + Vector((sg * .10, .08, 0)), head + Vector((-sg * .02, -.13, 0))], .008, 8)
    for b_ in (base, base2):
        plate_box("black", b_, n, UP, .03, .05, .012, .004)
    rows = []
    for k, (w_, t_) in enumerate(((.15, 0), (.17, .008), (.17, .036), (.14, .050))):
        rows.append([head + Vector((sg * x_ * w_ / .17, y_ * (w_ + .11) / .28, -t_)) for x_, y_ in
                     ((-.085, -.14), (.085, -.14), (.085, .14), (-.085, .14))])
    mk.loft("black", rows, caps=True, bevel=.006)
    plate_box("glass", head + Vector((0, 0, .001)), Vector((0, 0, 1)), UP, .15, .26, .003, .008)
    emit("Mirror", "Body")
# Дворники: ось у нижней кромки стекла, поводок и щётка с резинкой
for s0, s1 in ((300, -120), (-480, -900 + 80)):
    piv, n = on_front(s0, 1418, .012)
    b0, _ = on_front(s0 - 70 if s1 < s0 else s0 + 70, 1460, .022)
    tip, _ = on_front(s1, 1470, .022)
    mk.turned("black", piv - n * .012, n, ((0, .016), (.018, .014), (.026, .008), (.030, .002)), 12, .002)
    mk.tube("black", [piv + n * .010, b0, b0.lerp(tip, .5) + n * .006], .0055, 6)
    blade = [b0.lerp(tip, t) for t in (0, .5, 1)]
    mk.tube("black", [q + n * .004 for q in blade], .006, 6)
    mk.tube("rubber", [q - n * .004 for q in blade], .003, 5)
emit("Wipers", "Body")


# ------------------------------------------------------------------ Салон: пол, кожухи колёс, лавки, перегородка, кабина
def bx(mat, a, b_, r=0.0):
    """Брусок по двум любым углам (оси игры); r — скругление рёбер."""
    lo = tuple(min(p, q) for p, q in zip(a, b_))
    hi = tuple(max(p, q) for p, q in zip(a, b_))
    (mk.soft(mat, lo, hi, r) if r else mk.box(mat, lo, hi))


FY, IX, PZ, BZ, DY = U.FLOOR_Y, U.INNER_X - .004, U.PARTITION_Z, U.BACK_IN_Z, U.CAB_DY
RZ = U.game(U.XR, 0)[2]
bx("rubber", (-IX, FY - .025, BZ), (IX, FY, PZ))                     # пол салона: резина по фанере
for sg in (1, -1):
    # кожух заднего колеса — полуцилиндр над колесом с ходом подвески
    mk.loft("paint", [[(sg * x_, FY - .002 + .20 * math.sin(math.pi * k / 16), RZ + .48 * math.cos(math.pi * k / 16))
                       for k in range(17)] for x_ in (IX - .30, IX)], bevel=.006)
    # продольные лавки по бортам: на них места 4…7
    x0, x1 = sg * .50, sg * (IX - .01)
    bx("cloth", (x0, U.SEAT_Y - .09, -2.03), (x1 - sg * .04, U.SEAT_Y, -.81), .025)
    bx("cloth", (x1 - sg * .05, U.SEAT_Y + .10, -2.03), (x1, U.SEAT_Y + .52, -.81), .02)
    bx("frame", (x0 + sg * .02, U.SEAT_Y - .12, -2.02), (x1, U.SEAT_Y - .09, -.82))
    for z_ in (-1.98, -1.42, -.86):
        mk.tube("frame", [(sg * .54, FY, z_), (sg * .54, U.SEAT_Y - .10, z_)], .014, 8)
    # площадка под передним сиденьем над колесом и подступенок
    bx("paint", (sg * U.COVER_X, U.PLATFORM_Y - .025, PZ + .03), (sg * IX, U.PLATFORM_Y, U.PLATFORM_Z), .005)
    bx("paint", (sg * U.COVER_X, U.CAB_FLOOR[0][1] + DY - .02, U.PLATFORM_Z - .025), (sg * IX, U.PLATFORM_Y, U.PLATFORM_Z), .005)
    # пол под ногами — как у кабины (её коврики лежат на нём), до передка
    prof = list(U.CAB_FLOOR) + [(1.97, U.CAB_FLOOR[-1][1])]
    xa, xb = sorted((sg * U.COVER_X, sg * IX))
    mk.loft("rubber", [[(xa, y_ + DY - .02, z_), (xb, y_ + DY - .02, z_), (xb, y_ + DY, z_), (xa, y_ + DY, z_)]
                       for z_, y_ in prof], bevel=0)
# лавка у перегородки, лицом назад: места 2 и 3
bx("paint", (-.86, FY, PZ - .40), (.86, U.SEAT_Y - .09, PZ - .01))
bx("cloth", (-.86, U.SEAT_Y - .09, PZ - .46), (.86, U.SEAT_Y, PZ - .05), .025)
bx("cloth", (-.86, U.SEAT_Y + .08, PZ - .06), (.86, U.SEAT_Y + .55, PZ - .01), .02)
# перегородка: внизу сплошная, наверху окно
WIN_Y0, WIN_Y1 = 1.36, 1.80
bx("paint", (-IX, FY, PZ), (IX, WIN_Y0, PZ + .03))
bx("paint", (-IX, WIN_Y1, PZ), (IX, U.ROOF_IN_Y + .02, PZ + .03))
for sg in (1, -1):
    bx("paint", (sg * .55, WIN_Y0, PZ), (sg * IX, WIN_Y1, PZ + .03))
bx("rubber", (-.56, WIN_Y0 - .01, PZ + .005), (.56, WIN_Y1 + .01, PZ + .025))
bx("glass", (-.55, WIN_Y0, PZ + .012), (.55, WIN_Y1, PZ + .018))
# поручень под потолком вдоль салона
for sg in (1, -1):
    mk.tube("chrome", [(sg * .62, U.ROOF_IN_Y - .03, BZ + .15), (sg * .62, U.ROOF_IN_Y - .09, BZ + .20),
                       (sg * .62, U.ROOF_IN_Y - .09, PZ - .20), (sg * .62, U.ROOF_IN_Y - .03, PZ - .15)], .013, 8)
# дуги потолка, плафоны, рифление пола
for X in [1000 + k * 400 for k in range(9)]:
    pts = []
    for s_ in range(-880, 881, 80 if FULL else 160):
        q, n = on_roof(X, s_)
        pts.append(q - n * (WALL / 1000 + .012))
    mk.tube("paint", pts, .012, 6)
for z_ in (PZ - .45, -1.55):
    mk.turned("lamp", (0, U.ROOF_IN_Y - .004, z_), (0, -1, 0), ((0, .075), (.012, .072), (.030, .050), (.036, .002)), 18, 0)
    mk.turned("chrome", (0, U.ROOF_IN_Y + .002, z_), (0, -1, 0), ((0, .082), (.008, .080), (.010, .072)), 18, 0)
for k in range(13):
    x_ = -IX + .08 + k * (2 * IX - .16) / 12
    bx("rubber", (x_ - .012, FY, BZ + .05), (x_ + .012, FY + .005, PZ - .05))
# ступенька у правой боковой двери и порог задних дверей
z0, z1 = U.game(DS["x1"], 0)[2], U.game(DS["x0"], 0)[2]
bx("rubber", (-IX, FY - .23, z0 + .03), (-IX + .26, FY - .20, z1 - .03), .006)
bx("paint", (-IX + .26, FY - .23, z0 + .03), (-IX + .28, FY, z1 - .03))
bx("steel", (-.74, FY - .002, BZ - .01), (.74, FY + .006, BZ + .06))
# огнетушитель и аптечка на перегородке
mk.turned("red", (.70, FY + .05, PZ - .07), (0, 1, 0), ((0, .055), (.33, .055), (.37, .035), (.40, .012)), 16, .004)
mk.tube("black", [(.70, FY + .45, PZ - .07), (.75, FY + .47, PZ - .07)], .008, 6)
bx("frame", (-.78, 1.10, PZ - .08), (-.52, 1.28, PZ - .01), .01)
bx("red", (-.67, 1.16, PZ - .081), (-.63, 1.22, PZ - .079))
bx("red", (-.68, 1.18, PZ - .081), (-.62, 1.20, PZ - .079))
# кожух мотора между сиденьями: войлок, сверху съёмная крышка, спереди спуск к радиатору
cz = [U.LID_Z[0], U.LID_Z[1]] + [z_ for z_, _ in U.COVER_FRONT[1:]]
cy = [U.COVER_TOP - .03, U.COVER_TOP - .03] + [y_ for _, y_ in U.COVER_FRONT[1:]]
mk.loft("felt", [[(-U.COVER_X, .60, z_), (U.COVER_X, .60, z_), (U.COVER_X, y_, z_), (-U.COVER_X, y_, z_)]
                 for z_, y_ in zip(cz, cy)], bevel=.012)
emit("Interior", "Body")


def door_card(group, pts_out, n_out, w, h, crank=None, pull=None):
    """Обшивка двери изнутри: панель с окантовкой, ручка стеклоподъёмника и внутренняя ручка."""
    n = -n_out
    c = pts_out - n_out * (WALL / 1000 + .002)
    plate_box("cloth", c, n, UP, w, h, .010, .012)
    for dh in (-.22, .22):                      # канты
        plate_box("frame", c + UP * dh * h / .6, n, UP, w - .02, .010, .014, .003)
    if crank is not None:
        q = c + n * .012 + crank
        mk.turned("steel", q, n, ((0, .028), (.012, .022), (.016, .010)), 14, .002)
        arm = (UP.cross(n)).normalized()
        mk.tube("steel", [q + n * .016, q + n * .022 + arm * .09], .007, 6)
        mk.turned("black", q + n * .022 + arm * .09, n, ((0, .012), (.045, .011)), 10, .002)
    if pull is not None:
        q = c + n * .012 + pull
        plate_box("chrome", q, n, UP, .10, .03, .010, .004)
    emit("Card", group)


for sg, dn in ((1, "Door0"), (-1, "Door1")):
    c, n = on_side(800, 980, sg)
    door_card(dn, c, n, .90, .55, UP * .05 + FWD * -.15, FWD * .30 + UP * .20)
c, n = on_side(2405, 1000, -1)
door_card("Door2", c, n, .82, .62, None, FWD * -.30 + UP * .22)
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    c, n = on_rear(sg * 370, 1030)
    door_card(dn, c, n, .58, .55, None, Vector((-sg * .20, .18, 0)) if sg > 0 else None)
mk.soft("felt", (-.285, U.COVER_TOP - .03, U.LID_Z[0]), (.285, U.COVER_TOP, U.LID_Z[1] - .005), .012)
mk.tube("black", [(-.08, U.COVER_TOP, U.LID_Z[1] - .06), (-.07, U.COVER_TOP + .03, U.LID_Z[1] - .06),
                  (.07, U.COVER_TOP + .03, U.LID_Z[1] - .06), (.08, U.COVER_TOP, U.LID_Z[1] - .06)], .008, 8)
for x_ in (-.20, .20):                                               # петли сзади
    mk.turned("steel", (x_ - .03, U.COVER_TOP - .01, U.LID_Z[0] + .01), (1, 0, 0), ((0, .008), (.06, .008)), 8, 0)
emit("Lid", "Hood")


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


# --- Колесо 225/75R16 на стальном диске 6½J×16: снаружи — +x. Протектор — грунтовые шашки, как на фото.
R, Wt, Rr = U.TYRE_R / 1000, U.TYRE_W / 1000, .216
seg = 64 if FULL else 40
prof = [(-.090, Rr - .004), (-.104, .232), (-.111, .262), (-.114, .300), (-.112, .330), (-.106, R - .030), (-.098, R - .014),
        (-.080, R - .006), (-.060, R - .008), (.060, R - .008), (.080, R - .006), (.098, R - .014), (.106, R - .030),
        (.112, .330), (.114, .300), (.111, .262), (.104, .232), (.090, Rr - .004)]
mk.loft("rubber", [[(x_, r_ * math.sin(2 * math.pi * k / seg), r_ * math.cos(2 * math.pi * k / seg)) for x_, r_ in prof]
                   for k in range(seg + 1)], caps=False, bevel=0)
for sx in (1, -1):                           # поясок на боковине и ободок у закраины
    mk.turned("rubber", (sx * .110, 0, 0), (sx, 0, 0), ((-.004, .302), (.003, .300), (.003, .286), (-.004, .284)), seg, 0, False)
    mk.turned("rubber", (sx * .100, 0, 0), (sx, 0, 0), ((-.006, .230), (.004, .228), (.004, .222), (-.006, .220)), seg, 0, False)
blocks = 34 if FULL else 24


def lug(a0, da, x0, x1, h, skew):
    """Шашка протектора: трапеция по дуге, выступ h, сдвиг skew по окружности на внешнем краю."""
    pts = []
    for dh in (-.005, h):
        for aa, xx in ((a0, x0), (a0 + da, x0), (a0 + da + skew, x1), (a0 + skew, x1)):
            rr = tread_r(xx) + dh
            pts.append((xx, rr * math.sin(aa), rr * math.cos(aa)))
    mk.loft("rubber", [pts[:4], pts[4:]], caps=True, bevel=0)


TREAD = [q for q in prof if q[1] > .32]


def tread_r(x):
    """Радиус шины на ширине x — по профилю беговой дорожки."""
    x = max(TREAD[0][0], min(TREAD[-1][0], x))
    for (x0, r0), (x1, r1) in zip(TREAD, TREAD[1:]):
        if x0 <= x <= x1:
            return r0 + (r1 - r0) * (x - x0) / (x1 - x0)
    return R


step_a = 2 * math.pi / blocks
for k in range(blocks):
    a0 = step_a * k
    for sx in (1, -1):                       # плечевые шашки заходят на боковину, средние — ёлочкой
        lug(a0 + (step_a / 2 if sx < 0 else 0), step_a * .52, sx * .028, sx * .098, .013, sx * step_a * .12)
        lug(a0 + (step_a / 2 if sx < 0 else 0) + step_a * .08, step_a * .40, sx * .098, sx * .109, .008, sx * step_a * .03)
    lug(a0 + step_a * .25, step_a * .45, -.022, .022, .011, 0)
# диск: обод с закраинами, полка, вогнутый центр, окна, колпак со шпильками, вентиль
mk.turned("steel", (0, 0, 0), (1, 0, 0), ((-.085, .200), (-.090, .214), (-.088, .219), (-.083, .216), (-.072, .203),
                                            (-.030, .192), (.040, .192), (.072, .203), (.083, .216), (.088, .219),
                                            (.090, .214), (.085, .200)), seg, 0, False)
mk.turned("steel", (0, 0, 0), (1, 0, 0), ((.040, .192), (.044, .176), (.048, .168), (.052, .120), (.056, .100),
                                            (.058, .085), (.060, .060)), seg, 0, False)
for k in range(8):                           # круглые окна в диске с отбортовкой
    a0 = 2 * math.pi * (k + .5) / 8
    c = Vector((.0505, .145 * math.sin(a0), .145 * math.cos(a0)))
    mk.turned("steel", c, (1, 0, 0), ((0, .025), (.003, .023), (.003, .020)), 16, 0)
    mk.turned("black", c + Vector((.0035, 0, 0)), (1, 0, 0), ((0, .020), (.001, .0005)), 16, 0)
mk.turned("steel", (.060, 0, 0), (1, 0, 0), ((0, .062), (.010, .060), (.020, .054), (.030, .040), (.035, .020), (.037, .002)), 24, .002)
mk.bolts("chrome", [Vector((.058, .082 * math.sin(2 * math.pi * (k + .5) / 5), .082 * math.cos(2 * math.pi * (k + .5) / 5)))
                    for k in range(5)], (1, 0, 0), .012, .018)
mk.tube("black", [(.070, .185, .020), (.085, .175, .021)], .004, 6)          # вентиль
part("Wheel", (0, 0, 0))

# --- Передний мост: балка с редуктором справа, шаровые опоры, рулевые тяги. Барабаны — на поворотных кулаках.
mk.tube("steel", [(-WX + .14, HUB, ZFp), (DIFF_X - .12, HUB, ZFp)], .045, 14)
mk.tube("steel", [(DIFF_X + .12, HUB, ZFp), (WX - .14, HUB, ZFp)], .045, 14)
mk.turned("steel", (DIFF_X - .12, HUB, ZFp), (1, 0, 0), ((0, .06), (.05, .14), (.15, .14), (.22, .07), (.24, .05)), 24, .004)
mk.turned("steel", (DIFF_X, HUB, ZFp + .02), (0, 0, 1), ((0, .125), (.03, .13), (.05, .11), (.06, .04)), 24, .003)  # крышка редуктора
mk.bolts("steel", [Vector((DIFF_X + .118 * math.sin(2 * math.pi * k / 10), HUB + .118 * math.cos(2 * math.pi * k / 10), ZFp + .05))
                   for k in range(10)], (0, 0, 1), .008, .008)
mk.turned("steel", (DIFF_X, HUB, ZFp - .05), (0, 0, -1), ((0, .07), (.12, .05), (.16, .035)), 16, .003)      # хвостовик
mk.turned("steel", (DIFF_X, HUB, ZFp - .21), (0, 0, -1), ((0, .055), (.02, .055)), 6, 0)                       # фланец
mk.tube("steel", [(DIFF_X + .06, HUB + .13, ZFp), (DIFF_X + .06, HUB + .17, ZFp + .01)], .005, 6)               # сапун
mk.tube("steel", [(-WX + .10, HUB - .06, ZFp + .16), (WX - .10, HUB - .06, ZFp + .16)], .016, 10)             # поперечная тяга
for sg in (1, -1):
    for e in (-WX + .10, WX - .10):
        mk.turned("steel", (e, HUB - .08, ZFp + .16), (0, 1, 0), ((0, .022), (.04, .022)), 10, .002)
    mk.box("steel", (sg * .40 - .06, HUB + .045, ZFp - .07), (sg * .40 + .06, HUB + .065, ZFp + .07))       # площадки рессор
    for dz in (-.035, .035):                 # стремянки рессор
        for dx in (-.035, .035):
            mk.tube("steel", [(sg * .40 + dx, HUB - .05, ZFp + dz), (sg * .40 + dx, HUB + .11, ZFp + dz)], .007, 6)
    mk.box("steel", (sg * .40 - .05, HUB - .065, ZFp - .05), (sg * .40 + .05, HUB - .045, ZFp + .05))
    c = (sg * (WX - .14), HUB, ZFp)          # шкворневой шар
    mk.turned("steel", (c[0] - sg * .02, c[1], c[2]), (sg, 0, 0), ((0, .06), (.03, .085), (.07, .09), (.10, .07)), 20, .003)
    mk.box("steel", (sg * .50 - .04, HUB + .02, ZFp + .06), (sg * .50 + .04, HUB + .05, ZFp + .12))         # кронштейн амортизатора
part("Axle_F", (0, HUB, ZFp))
for nm, sg in (("Hub_FL", -1), ("Hub_FR", 1)):
    c = Vector((sg * WX, HUB, ZFp))
    mk.turned("steel", c - Vector((sg * .13, 0, 0)), (sg, 0, 0), ((0, .085), (.05, .10), (.07, .095), (.09, .07)), 24, .004)
    mk.turned("black", c - Vector((sg * .07, 0, 0)), (sg, 0, 0),           # тормозной барабан с рёбрами
              ((0, .145), (.01, .150), (.02, .145), (.03, .150), (.04, .145), (.05, .14), (.055, .06), (.075, .05)), 32, .003)
    mk.turned("steel", c - Vector((sg * .075, 0, 0)), (sg, 0, 0), ((0, .155), (.006, .155), (.008, .04)), 32, 0)   # щит
    mk.tube("steel", [c + Vector((-sg * .09, -.04, .02)), c + Vector((-sg * .09, -.06, .16))], .014, 8)       # рычаг тяги
    mk.tube("black", [c + Vector((-sg * .10, .12, -.02)), c + Vector((-sg * .16, .20, -.05)), c + Vector((-sg * .30, .25, -.05))], .005, 6)
    part(nm, c)
# сошка и продольная тяга от рулевого механизма слева на раме
mk.tube("steel", [(-WX + .09, HUB - .02, ZFp + .02), (-WX + .12, HUB + .10, ZFp - .25), (-.55, .56, ZFp - .45)], .014, 8)
mk.turned("steel", (-.55, .56, ZFp - .45), (1, 0, 0), ((-.02, .02), (.02, .02)), 10, 0)
part("ArmF", (-.55, .56, ZFp - .45))

# --- Задний мост: «банджо» с редуктором, крышкой и барабанами на концах
mk.tube("steel", [(-WX + .07, HUB, ZRp), (WX - .07, HUB, ZRp)], .048, 14)
mk.turned("steel", (DIFF_X, HUB, ZRp), (0, 0, 1), ((-.10, .05), (-.08, .15), (.02, .17), (.06, .16), (.08, .12), (.10, .05)), 28, .004)
mk.bolts("steel", [Vector((DIFF_X + .15 * math.sin(2 * math.pi * k / 12), HUB + .15 * math.cos(2 * math.pi * k / 12), ZRp + .045))
                   for k in range(12)], (0, 0, 1), .008, .008)
mk.turned("steel", (DIFF_X, HUB, ZRp - .08), (0, 0, -1), ((0, .07), (.12, .05), (.16, .035)), 16, .003)
mk.turned("steel", (DIFF_X, HUB, ZRp - .24), (0, 0, -1), ((0, .055), (.02, .055)), 6, 0)
mk.turned("steel", (DIFF_X, HUB - .10, ZRp + .09), (0, 0, 1), ((0, .016), (.01, .016)), 6, 0)                  # пробка
for sg in (1, -1):
    c = Vector((sg * WX, HUB, ZRp))
    mk.turned("black", c - Vector((sg * .07, 0, 0)), (sg, 0, 0),
              ((0, .145), (.01, .150), (.02, .145), (.03, .150), (.04, .145), (.05, .14), (.055, .06), (.075, .05)), 32, .003)
    mk.turned("steel", c - Vector((sg * .075, 0, 0)), (sg, 0, 0), ((0, .155), (.006, .155), (.008, .04)), 32, 0)
    mk.box("steel", (sg * .545 - .06, HUB + .045, ZRp - .07), (sg * .545 + .06, HUB + .065, ZRp + .07))
    for dz in (-.035, .035):
        for dx in (-.035, .035):
            mk.tube("steel", [(sg * .545 + dx, HUB - .05, ZRp + dz), (sg * .545 + dx, HUB + .11, ZRp + dz)], .007, 6)
    mk.box("steel", (sg * .545 - .05, HUB - .065, ZRp - .05), (sg * .545 + .05, HUB - .045, ZRp + .05))
    mk.box("steel", (sg * .495 - .03, HUB - .075, ZRp - .15), (sg * .495 + .03, HUB - .045, ZRp - .09))      # кронштейн амортизатора
mk.tube("black", [(-WX + .10, HUB + .05, ZRp + .03), (DIFF_X, HUB + .06, ZRp + .05), (WX - .10, HUB + .05, ZRp + .03)], .004, 6)
part("Axle_R", (0, HUB, ZRp))

# --- Рессоры: 1200 мм, ушки на раме (0,632), середина на мосту. Сжатие — растяжением по y в игре.
EYE = .632
for nm, x_, z_ in (("SpringF_L", -.40, ZFp), ("SpringF_R", .40, ZFp), ("LeafR_L", -.545, ZRp), ("LeafR_R", .545, ZRp)):
    leaves = 8 if FULL else 6
    for k in range(leaves):
        half = .60 - k * .068
        pts = []
        for i in range(13):
            t = -1 + 2 * i / 12
            sag = .205 * (1 - t * t) + k * .0125
            pts.append((x_, EYE - sag - k * .0015 - .012, z_ + t * half))
        rings = [[(x_ - .0225, q[1] + .004, q[2]), (x_ + .0225, q[1] + .004, q[2]), (x_ + .0225, q[1] - .0065, q[2]),
                  (x_ - .0225, q[1] - .0065, q[2])] for q in pts]
        mk.loft("steel", rings, caps=True, bevel=0)
        if k in (2, 4):                      # хомуты
            for t in (-.55, .55):
                zz = z_ + t * half
                yy = EYE - .205 * (1 - (zz - z_) ** 2 / half ** 2) - .012
                mk.box("steel", (x_ - .028, yy - .045, zz - .012), (x_ + .028, yy + .008, zz + .012))
    for t in (-1, 1):                        # ушки с сайлентблоками
        mk.turned("steel", (x_ - .03, EYE - .012, z_ + t * .60), (1, 0, 0), ((0, .024), (.06, .024)), 14, 0)
        mk.turned("rubber", (x_ - .032, EYE - .012, z_ + t * .60), (1, 0, 0), ((0, .013), (.064, .013)), 10, 0)
    for sx in (-.032, .032):                 # серьга на заднем ушке
        mk.box("steel", (x_ + sx - .004, EYE - .025, z_ + .60 - .015), (x_ + sx + .004, EYE + .065, z_ + .60 + .015))
    mk.turned("steel", (x_, EYE - .225, z_), (0, 1, 0), ((0, .010), (.012, .010)), 6, 0)                      # центровой болт
    part(nm, (x_, EYE, z_))

# --- Амортизаторы: верх на раме, низ на мосту; в игре сжимаются по y, как рессоры
for nm, x_, z_, top in (("ShockF_L", -.50, ZFp + .09, .68), ("ShockF_R", .50, ZFp + .09, .68),
                        ("ShockR_L", -.495, ZRp - .12, .68), ("ShockR_R", .495, ZRp - .12, .68)):
    bot = HUB + .03 if nm[5] == "F" else HUB - .06
    mk.turned("steel", (x_, top, z_), (0, -1, 0), ((0, .022), (.02, .022), (.03, .032), (.15, .032), (.16, .02)), 14, .002)
    mk.tube("chrome", [(x_, top - .16, z_), (x_, top - .20, z_)], .009, 8)
    mk.turned("black", (x_, top - .20, z_), (0, -1, 0), ((0, .026), (.01, .027), (top - bot - .23, .027), (top - bot - .21, .02)), 14, .002)
    for e in (top, bot):
        mk.turned("rubber", (x_ - .025, e, z_), (1, 0, 0), ((0, .018), (.05, .018)), 10, 0)
    part(nm, (x_, top, z_))

# --- Карданы: от раздатки к мостам, крестовины и шлицевое соединение
for nm, piv, to in (("PropF", Vector((DIFF_X, .5151, -.3474)), Vector((DIFF_X, HUB + .01, ZFp + .21))),
                    ("PropR", Vector((DIFF_X, .5151, -.1024)), Vector((DIFF_X, HUB + .01, ZRp - .25)))):
    d = (to - piv).normalized()
    L = (to - piv).length
    mk.tube("steel", [piv + d * .09, to - d * .09], .032, 14)
    mk.turned("steel", piv + d * .09, d, ((0, .040), (.18, .040), (.20, .034)), 14, .002)            # шлицевая втулка
    sd = Vector((1, 0, 0))
    up = d.cross(sd).normalized()
    for e, s_ in ((piv, 1), (to, -1)):
        c = e + d * s_ * .045
        for ax in (sd, up):                  # крестовина
            mk.tube("steel", [c - ax * .038, c + ax * .038], .010, 8)
        for k, ax in enumerate((sd, up)):    # вилки
            for sgn in (1, -1):
                mk.box("steel", tuple(min(a, b) for a, b in zip(c + ax * sgn * .035 - Vector((.008, .008, .008)), c + ax * sgn * .045 + d * s_ * .05 + Vector((.008, .008, .008)))),
                       tuple(max(a, b) for a, b in zip(c + ax * sgn * .035 - Vector((.008, .008, .008)), c + ax * sgn * .045 + d * s_ * .05 + Vector((.008, .008, .008)))))
        mk.turned("steel", e - d * s_ * .005, d * s_, ((0, .055), (.012, .055)), 6, 0)
    part(nm, piv)

# --- Рама из швеллера, поперечины, кронштейны рессор; коробка и раздатка, выпуск — неподвижны (оси игры)
zs = [U.game(X, 0)[2] for X in (60, 1400, 3300, 4280)]
for sg in (1, -1):                           # швеллер 140×60: стенка снаружи, полки внутрь
    o_, i_ = sg * .46, sg * .40
    sec = [(o_, 690), (i_, 690), (i_, 684), (o_ - sg * .006, 684), (o_ - sg * .006, 556), (i_, 556), (i_, 550), (o_, 550)]
    if sg < 0:
        sec = sec[::-1]
    mk.loft("frame", [[(sx, U.YG + h / 1000, z_) for sx, h in sec] for z_ in zs], caps=True, bevel=0)
    for k in range(9):                       # отверстия в стенке
        z_ = zs[0] - .25 - k * .45
        mk.turned("black", (o_ + sg * .0005, U.YG + .62, z_), (sg, 0, 0), ((0, .018), (.001, .001)), 10, 0)
    eye_h = U.YG + .632 - .0561                           # ушко рессоры в осях игры
    for z_ in (U.game(U.XF, 0)[2] + .60, U.game(U.XF, 0)[2] - .60):   # передние: щёки по бокам ушка
        for dx in (-.036, .036):
            mk.box("frame", (sg * .40 + dx - .004, eye_h - .045, z_ - .035), (sg * .40 + dx + .004, U.YG + .56, z_ + .035))
    for z_ in (U.game(U.XR, 0)[2] + .60, U.game(U.XR, 0)[2] - .60):   # задние: рессора снаружи рамы, кронштейн-консоль
        mk.box("frame", tuple(min(a, b) for a, b in ((sg * .46, sg * .58), (eye_h - .04, U.YG + .67), (z_ - .035, z_ + .035))),
               tuple(max(a, b) for a, b in ((sg * .46, sg * .58), (eye_h - .04, U.YG + .67), (z_ - .035, z_ + .035))))
    for z_ in (U.game(U.XF, 0)[2] - .09, U.game(U.XR, 0)[2] + .12):   # кронштейны амортизаторов
        xx = .50 if z_ > 0 else .495
        mk.box("frame", tuple(min(a, b) for a, b in ((sg * .46, sg * (xx + .03)), (U.YG + .60, U.YG + .66), (z_ - .03, z_ + .03))),
               tuple(max(a, b) for a, b in ((sg * .46, sg * (xx + .03)), (U.YG + .60, U.YG + .66), (z_ - .03, z_ + .03))))
for X in (130, 1450, 2650, 4200):            # поперечины — тоже швеллер
    z_ = U.game(X, 0)[2]
    sec = [(z_ - .04, 680), (z_ + .04, 680), (z_ + .04, 674), (z_ - .034, 674), (z_ - .034, 576), (z_ + .04, 576),
           (z_ + .04, 570), (z_ - .04, 570)]
    mk.loft("frame", [[(x_, U.YG + h / 1000, zz) for zz, h in sec] for x_ in (-.40, .40)], caps=True, bevel=0)
    for sg in (1, -1):                       # косынки
        mk.box("frame", (sg * .40 - (.06 if sg > 0 else 0), U.YG + .58, z_ - .042), (sg * .40 + (.06 if sg < 0 else 0), U.YG + .67, z_ - .036))
mk.soft("black", (-.20, U.YG + .32, .45), (.10, U.YG + .55, .95), .025)                  # коробка передач
mk.bolts("steel", [Vector((-.20 - .001, U.YG + .35 + .05 * k, .55 + .1 * j)) for k in range(4) for j in range(4)], (-1, 0, 0), .006, .005)
mk.soft("black", (-.30, U.YG + .30, .05), (.05, U.YG + .56, .40), .03)                   # раздатка
mk.tube("black", [(-.10, U.YG + .55, .25), (-.10, U.YG + .75, .45)], .010, 6)          # рычаги
mk.tube("black", [(-.18, U.YG + .55, .30), (-.18, U.YG + .75, .50)], .010, 6)
mk.box("steel", (-.70, U.YG + .45, .10), (-.46, U.YG + .60, .12))                      # кронштейн бака
mk.box("black", (.46, U.YG + .50, 1.55), (.56, U.YG + .65, 1.75), .015)                  # рулевой механизм на лонжероне
mk.tube("steel", [(-.25, U.YG + .30, 1.3), (-.30, U.YG + .28, .4), (-.55, U.YG + .30, -.6), (-.55, U.YG + .30, -1.75),
                  (-.62, U.YG + .28, -2.05), (-.64, U.YG + .30, -2.15)], .024, 10)
mk.turned("steel", (-.55, U.YG + .30, -.95), (0, 0, -1), ((0, .03), (.03, .11), (.05, .115), (.43, .115), (.45, .11), (.48, .03)), 20, .004)   # глушитель
for zz in (-.55, -1.60):                     # подвесы выпуска на резинках
    mk.tube("rubber", [(-.55, U.YG + .31, zz), (-.50, U.YG + .40, zz)], .008, 6)
mk.tube("black", [(.30, U.YG + .30, 1.4), (.30, U.YG + .32, -1.0), (.20, U.YG + .40, -1.1)], .005, 6)   # тормозная трубка
mk.tube("black", [(-.30, U.YG + .29, .2), (-.30, U.YG + .29, -1.5), (-.50, U.YG + .32, -1.9)], .006, 6)   # трос ручника
emit("Frame", "Body")
for o in [body] + list(doors.values()):
    print("BODY %-6s %6d tris" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)))

# ------------------------------------------------------------------ Части для игры: объединение, начала координат, запекание
ob = bpy.data.objects
bpy.data.objects.remove(skin_ref)


def bounds_game(o):
    pts = [o.matrix_world @ v.co for v in o.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.z for p in pts), min(-p.y for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.z for p in pts), max(-p.y for p in pts)))
    return lo, hi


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


# Шарниры дверей (оси игры): передние — по переднему краю проёма, боковая — так же, задние — по наружным краям
HINGES = {"Door0": (U.HALF / 1000, U.YG + U.DOOR_FRONT["h0"] / 1000, U.game(U.DOOR_FRONT["x0"], 0)[2]),
          "Door1": (-U.HALF / 1000, U.YG + U.DOOR_FRONT["h0"] / 1000, U.game(U.DOOR_FRONT["x0"], 0)[2]),
          "Door2": (-U.HALF / 1000, U.YG + U.DOOR_SIDE["h0"] / 1000, U.game(U.DOOR_SIDE["x0"], 0)[2]),
          "Door3": (U.DOOR_REAR["s"] / 1000, U.YG + U.DOOR_REAR["h0"] / 1000, U.game(4318, 0)[2]),
          "Door4": (-U.DOOR_REAR["s"] / 1000, U.YG + U.DOOR_REAR["h0"] / 1000, U.game(4318, 0)[2])}
final = {"Body": join("Body", [body] + parts["Body"] + glass_to["Body"]), "Hood": join("Hood", parts["Hood"])}
pivot = {"Body": Vector((0, 0, 0)), "Hood": Vector((0, U.COVER_TOP, U.LID_Z[0]))}
for dn in doors:
    final[dn] = join(dn, [doors[dn]] + parts[dn] + glass_to[dn])
    pivot[dn] = Vector(HINGES[dn])
for name, o in final.items():                                   # начало координат — шарнир, в осях игры
    pv = pivot[name]
    o.data.transform(Matrix.Translation(-Vector((pv.x, -pv.z, pv.y))))
    o.matrix_world = Matrix.Translation(Vector((pv.x, -pv.z, pv.y)))
    print("PIVOT %-6s %.4f %.4f %.4f" % (name, pv.x, pv.y, pv.z))
for name, (o, pv) in chassis.items():                           # ходовая: оси физики, начало уже на шарнире
    o.matrix_world = Matrix.Translation(Vector((pv.x, -pv.z, pv.y)))
    print("PIVOT %-9s %.4f %.4f %.4f (оси физики)" % (name, pv.x, pv.y, pv.z))

# Краска, ржавчина и грязь запекаются из образцов tools/textures (CC0, Poly Haven), как у кабины и агрегатов.
# Стекло и рассеиватели фонарей — свои простые материалы.
TEX = os.path.join(ROOT, "tools", "textures")
LOOK = {
    "paint": ((.110, .113, .038), .15, .50, .0, .50, (.15, .14, .12), "green_metal_rust", 1.0),
    "black": ((.018, .018, .019), .05, .60, .05, .7, (.06, .06, .06), "fabric_leather_02", 2.0),
    "chrome": ((.45, .45, .44), .9, .25, .05, .4, (.30, .30, .30), "rusty_metal_sheet", .5),
    "rubber": ((.017, .017, .017), .0, .85, .0, 1.0, (.045, .045, .045), "fabric_leather_02", 2.0),
    "steel": ((.040, .040, .038), .5, .60, .45, .9, (.12, .10, .08), "rusty_metal_sheet", .7),
    "frame": ((.020, .020, .020), .3, .65, .40, 1.0, (.10, .07, .05), "rusty_metal_sheet", .7),
    "cloth": ((.024, .024, .026), .0, .95, .0, .45, (.075, .075, .08), "poly_wool_herringbone", 3.7),
    "felt": ((.055, .052, .045), .0, 1.0, .0, .6, (.08, .07, .06), "felt", 1.7),
}
PLAIN = {"glass": ("Glass", (.20, .25, .27, .32), .05, 0), "lamp": ("Lamp", (.85, .85, .80, 1), .15, .3),
         "amber": ("Amber", (.95, .40, .03, 1), .2, .3), "red": ("Red", (.55, .02, .01, 1), .2, .3)}
IMG, MEAN = mk.load_textures(TEX, sorted({v[6] for v in LOOK.values()} | {"rust_coarse_01", "rusty_metal_04"}))
SIZE = 4096 if FULL else 2048
for k in PLAIN:
    LOOK[k] = ((.2, .2, .2), 0, .5, 0, 0, (.2, .2, .2), "fabric_leather_02")   # только чтобы было куда печь


def skin(name, maps, objs):
    """Запечённый материал на всё, кроме простых слотов."""
    m = mk.skin(name, maps, [])
    keep = [MATS[k] for k in PLAIN]
    for o in objs:
        o.location.x = 0
        mats = list(o.data.materials)
        pm = [mats[p.material_index] for p in o.data.polygons]
        kept = [q for q in mats if q in keep]
        o.data.materials.clear()
        o.data.materials.append(m)
        for q in kept:
            o.data.materials.append(q)
        for p, q in zip(o.data.polygons, pm):
            p.material_index = 1 + kept.index(q) if q in kept else 0


def bake(name, objs, size):
    places = [o.matrix_world.copy() for o in objs]
    for o in objs:
        o.matrix_world = Matrix.Identity(4)
    mk.unwrap(objs, margin=.003)
    nodes = [mk.shade(MATS[q], LOOK[q], IMG, MEAN) for q in LOOK if any(MATS[q].name in o.data.materials for o in objs)]
    maps = mk.bake_maps(nodes, size, name.lower())
    skin(name, maps, objs)
    for o, w in zip(objs, places):
        o.matrix_world = w
    used = sum(p.area for o in objs for p in o.data.polygons)
    print("BAKE %s %d: %.1f м2, %.0f точек на метр" % (name, size, used, size / math.sqrt(used * 1.35)))


bake("Body", list(final.values()), SIZE)
bake("Chassis", [o for o, _ in chassis.values()], SIZE // 2)
for k, (nm, col, rough, em) in PLAIN.items():                   # простые материалы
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
for m in list(bpy.data.materials):
    if m.users == 0:
        bpy.data.materials.remove(m)

total = sum(len(p.vertices) - 2 for o in bpy.data.objects for p in o.data.polygons)
print("TOTAL", total)
OUT = os.path.join(ROOT, "godot", "vehicle", "model_ultra" if FULL else "model", "bukhanka.glb")
if os.environ.get("OUT_DIR"):
    OUT = os.path.join(os.environ["OUT_DIR"], "bukhanka.glb")
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(os.environ["OUT_DIR"], "body_test.blend"))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False)
print("SAVED", OUT, os.path.getsize(OUT) // 1024, "KB")
