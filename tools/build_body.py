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
from uaz452 import lerp_table as T

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
WALL = 61                        # (1940 − 1818) / 2
GAP = 4                          # зазор двери, мм
bpy.ops.wm.read_factory_settings(use_empty=True)
MATS = {k: bpy.data.materials.new("Slot_" + k)
        for k in ("paint", "black", "chrome", "glass", "lamp", "amber", "red", "rubber", "steel", "cloth", "felt", "frame", "bottom",
                  "disc", "tire", "cast", "alu", "mastic", "vinyl", "zinc")}
mk.setup(MATS, FULL)
for k, c in (("paint", (.18, .22, .08)), ("black", (.02, .02, .02)), ("chrome", (.7, .7, .7)), ("glass", (.25, .3, .32)),
             ("lamp", (.9, .9, .85)), ("amber", (1, .45, .05)), ("red", (.7, .03, .02)), ("rubber", (.03, .03, .03)), ("steel", (.4, .4, .4)),
             ("cloth", (.03, .03, .03)), ("felt", (.06, .06, .05)), ("frame", (.03, .03, .03)), ("disc", (.5, .5, .5)), ("tire", (.03, .03, .03)),
             ("cast", (.1, .1, .1)), ("alu", (.5, .5, .5)), ("mastic", (.02, .02, .02)), ("vinyl", (.2, .2, .2)), ("zinc", (.6, .55, .3))):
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

# Колёсные арки. Двери вырезаются из заготовки donor с круглыми арками: по ним подогнан их низ. У кузова задняя арка
# своя — трапеция по чертежу, а рельеф, стыки и жёлоб ложатся только на него, поэтому двери от них не меняются.
donor = copy(body, "Donor")
ar = U.ARCH_REAR
rear_arch = rounded([(U.XR - ar["bottom"], ar["h0"]), (U.XR - ar["top"], ar["h1"]), (U.XR + ar["top"], ar["h1"]), (U.XR + ar["bottom"], ar["h0"]),
                     (U.XR + ar["bottom"], 300), (U.XR - ar["bottom"], 300)], ar["r"], 6)
for xc in (U.XF, U.XR):                         # только борта: дно между колёсами остаётся
    for sg in (1, -1):
        c = prism("Arch", [G(xc + U.ARCH_R * math.cos(a), U.AXLE_H + U.ARCH_R * math.sin(a), sg * 950)
                           for a in (2 * math.pi * k / 40 for k in range(40))], (1, 0, 0), .25)
        boolean(donor, c, "DIFFERENCE")
        if xc == U.XR:
            c = prism("Arch", [G(x, h, sg * 950) for x, h in rear_arch], (1, 0, 0), .25)
        boolean(body, c, "DIFFERENCE")

# Двери: контуры в плоскости борта
DF, DS, DR = U.DOOR_FRONT, U.DOOR_SIDE, U.DOOR_REAR
front_poly = ([(DF["x0"], DF["h0"])] + U.DOOR_EDGE + [(DF["x1"], DF["h1"])]
              + [(DF["x1"], h) for h in (900,)] + list(reversed(arch_poly(DF["x0"], DF["x1"], DF["h0"], U.ARCH_R + 25))))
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
    piece = copy(donor, name)
    boolean(piece, prism(name + "_cut", rear_outline(s0, s1, -GAP / 2), (0, 1, 0), .12), "INTERSECT")
    doors[name] = piece
boolean(body, gap, "DIFFERENCE")
bpy.data.objects.remove(donor)

# Окна: боковые насквозь (одинаковые с двух сторон), передние двери, лобовое, задние.
cutters = []
for x0, x1 in U.WINDOWS:
    cutters.append(prism("Win", side_outline([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)], U.WIN_R), (1, 0, 0), 1.2))
fg = U.FRONT_GLASS
door_glass = orient([(fg["lo"], U.WIN_LO), (fg["x1"], U.WIN_LO), (fg["x1"], U.WIN_HI), (fg["hi"], U.WIN_HI)])
cutters.append(prism("WinF", side_outline(door_glass, 45), (1, 0, 0), 1.2))
ws = U.WINDSHIELD
wpoly = orient([(-ws["s"], ws["h0"]), (ws["s"], ws["h0"]), (ws["top"], ws["h1"]), (-ws["top"], ws["h1"])])
cutters.append(prism("WinW", [G(300, h, s) for s, h in rounded(wpoly, ws["r"])], (0, 1, 0), .32))
gr = U.GRILLE
# проём решётки — трапеция: низ шире верха, верхние углы скруглены сильнее (чертёж 3741, фото спереди)
grille_poly = orient(rounded([(-gr["bottom"], gr["h0"]), (-gr["top"], gr["h1"]), (gr["top"], gr["h1"]), (gr["bottom"], gr["h0"])], 42, 5))
cutters.append(prism("WinG", [G(0, h, s) for s, h in grille_poly], (0, 1, 0), .25))
for sg in (1, -1):                               # гнёзда фар: за рассеивателем — чаша отражателя
    cutters.append(prism("WinL", [G(0, U.HEADLAMP["h"] + 101 * math.sin(a), sg * U.HEADLAMP["s"] + 101 * math.cos(a))
                                  for a in (2 * math.pi * k / 24 for k in range(24))], (0, 1, 0), .20))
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

# ------------------------------------------------------------------ Рельеф: зиги крыши, стыки панелей, выштамповки
# Наносится на готовую стенку и только на её наружную сторону: изнутри салона кузов гладкий, проёмы не трогаются.
from mathutils.bvhtree import BVHTree
SKIN = BVHTree.FromObject(skin_ref, bpy.context.evaluated_depsgraph_get())
WALLS = BVHTree.FromPolygons([v.co for v in skin_ref.data.vertices], [p.vertices for p in skin_ref.data.polygons
                             if skin_ref.data.materials[p.material_index] != MATS["bottom"]])      # то же без дна: от стенки до кромки снизу
LEFT, RIGHT, FRONT_, REAR_, ROOF = Vector((1, 0, 0)), Vector((-1, 0, 0)), Vector((0, -1, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))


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


def stamp(bm, shape, view, levels, shift=None):
    """Выштамповка: shape(отступ) — выпуклый контур (мм, против часовой) с одинаковым числом точек, levels — (отступ, глубина)
    от края к середине. shift(точка, глубина) — своё смещение вместо сдвига по нормали."""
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


def bar(u0, u1, v0, v1, r0=0, n=3, r1=None):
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
        if q[1][0] > .006 or q[2][0] < .03:
            continue
        X, H = flat_uv(f.calc_center_median(), LEFT)
        to = min((Vector((0, X_ - X, U.AXLE_H - H)) for X_ in (U.XF, U.XR)), key=lambda q_: q_.length)
        arch = to.length < 460 and abs(f.normal.x) < .5 and f.normal.dot(to) > 0        # кромка смотрит на колесо, а не в проём двери
        if arch or (H < 690 and f.normal.z < -.8 and not 255 < X < 365):          # под передним углом двери полоска тоньше канавки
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
            nf.material_index = mat if k in (1, 2, 3) else base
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


if not os.environ.get("NOTHICK"):
    if MATS["mastic"].name not in body.data.materials:
        body.data.materials.append(MATS["mastic"])
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.normal_update()
    for xr in U.ROOF_RIBS:                       # зиги крыши: ширина 26, глубина 8 мм (фото), от борта до борта
        stamp(bm, bar(xr - 13, xr + 13, -868, 868, 12, 2), ROOF, ((5, 4.5), (10, 8)) if FULL else ((8, 8),))
    for view, xs in ((LEFT, U.SEAMS["left"]), (RIGHT, U.SEAMS["right"])):
        for x_ in xs:                            # стык панелей: канавка 9 мм (фото крыши — видны стыки между окнами)
            stamp(bm, bar(x_ - 4.5, x_ + 4.5, 380, 1893), view, ((3, 5),))
        q0, q1 = U.REAR_QUARTER                  # глухая выштамповка заднего угла
        stamp(bm, bar(q0, q1, U.WIN_LO, U.WIN_HI, U.WIN_R, 6), view, ((5, 4), (12, 7)) if FULL else ((10, 7),))
        fu, w_ = U.FUEL, U.FUEL["w"] / 2         # ниша горловины бака: верх — полукруг
        xf = fu["left"] if view.x > 0 else fu["right"]
        stamp(bm, bar(xf - w_, xf + w_, fu["h0"], fu["h1"], 14, 5, w_ - .5), view, ((3, 2), (12, 32)))
    pl = U.PLATE                                 # выштамповка над решёткой: плоскость в канавке
    stamp(bm, bar(-pl["s"], pl["s"], pl["h0"], pl["h1"], pl["r"], 5), FRONT_, ((4, 4.5), (10, 1.5)))
    ts = U.TAIL_STAMP


    def flatten(p, d):
        """Дно выштамповки фонаря — плоскость поперёк машины: у двери глубина d, к борту она выходит на поверхность."""
        X, H = flat_uv(p, LEFT)
        q = p.copy()
        q.y = min(p.y, G(T(U.REAR_PROFILE, H) - 18 - d, 0).y)
        return q


    for sg in (1, -1):
        s_ = sorted((sg * ts["s0"], sg * ts["s1"]))
        stamp(bm, bar(s_[0], s_[1], ts["h0"], ts["h1"], 34, 4), REAR_, ((5, 4), (14, 14)), flatten)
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


def gasket(at, poly, step=40.0):
    """Уплотнитель окна на кузове: профиль с канавкой под замок. at(u, v) — точка и нормаль. На боковой и задних дверях — прежняя трубка."""
    q = densify(poly, step)
    fr = [(at(*a), (Vector(b) - Vector(z)).normalized()) for z, a, b in zip(q[-1:] + q[:-1], q, q[1:] + q[:1])]
    turn = 1 if sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(q, q[1:] + q[:1])) > 0 else -1
    base = [Vector(at(a[0] + d.y * 5 * turn, a[1] - d.x * 5 * turn)[0]) for a, (_, d) in zip(q, fr)]
    rows = []
    for (p, n), out in zip([f[0] for f in fr], base):
        o = (out - p - n * (out - p).dot(n)).normalized()
        rows.append([p + o * a / 1000 + n * b / 1000 for a, b in
                     (((-15, -22), (-15, 1), (-10, 7), (-3, 7), (-1, 4), (2, 8), (9, 7), (12, -2)) if FULL else ((-15, -22), (-14, 4), (-2, 9), (9, 7), (12, -2)))])
    mk.loft("rubber", rows + rows[:1], caps=False, bevel=0)


for i, (x0, x1) in enumerate(U.WINDOWS):
    poly = orient([(x0, U.WIN_LO), (x1, U.WIN_LO), (x1, U.WIN_HI), (x0, U.WIN_HI)])
    for sg in (1, -1):
        if i == 1 and sg < 0:
            seal([on_side(x_, h_, sg, .002)[0] for x_, h_ in densify(rounded(grow(poly, 6), U.WIN_R))])
        else:
            gasket(lambda u, v: on_side(u, v, sg), rounded(grow(poly, 6), U.WIN_R, 6), 90 if FULL else 200)
        xm = (x0 + x1) / 2                       # сдвижное стекло: средняя стойка и полозья сверху и снизу
        c, n = on_side(xm, (U.WIN_LO + U.WIN_HI) / 2, sg)
        plate_box("black", c - n * .021, n, UP, .024, (U.WIN_HI - U.WIN_LO) / 1000 - .01, .016, .003)
        for h_ in (U.WIN_LO + 14, U.WIN_HI - 14):
            rail = [on_side(x_, h_, sg, -.016)[0] for x_ in range(x0 + 40, x1 - 39, 60)]
            mk.tube("black", rail, .007, 6)
        emit("Seal", "Door2" if (i == 1 and sg < 0) else "Body")
for sg, dn in ((1, "Door0"), (-1, "Door1")):
    gasket(lambda u, v: on_side(u, v, sg), rounded(grow(door_glass, 6), 45, 6), 60 if FULL else 120)
    a_, n = on_side(fg["vent"], U.WIN_LO + 2, sg, -.010)                 # стойка форточки: прямая (3741)
    b_, _ = on_side(fg["vent"], U.WIN_HI - 2, sg, -.010)
    mk.tube("black", [a_, b_], .011, 8)
    emit("Seal", dn)
gasket(on_front, rounded(grow(wpoly, 6), ws["r"], 6), 60 if FULL else 90)
emit("Seal", "Body")
for sg, dn in ((1, "Door3"), (-1, "Door4")):
    p = orient([(sg * rw["s0"], rw["h0"]), (sg * rw["s1"], rw["h0"]), (sg * rw["s1"], rw["h1"]), (sg * rw["s0"], rw["h1"])])
    seal([on_rear(s_, h_, .002)[0] for s_, h_ in densify(rounded(grow(p, 6), rw["r"]))])
    emit("Seal", dn)

# --- Помощники оснастки
SIDE = Vector((1, 0, 0))


def basis(n, up=None):
    n = Vector(n).normalized()
    up = Vector(up if up is not None else UP)
    u = (up - n * up.dot(n)).normalized()
    return n, u, u.cross(n)


def pad(mat, c, n, up, w, h, r, levels, seg=None):
    """Накладка со скруглёнными углами: levels — (наружу, отступ края внутрь), м; w вдоль, h вверх, r — радиус угла."""
    n, u, t = basis(n, up)
    seg = seg or (4 if FULL else 2)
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


def rod(mat, path, r, n):
    """Гнутый пруток в плоскости Y–Z: сечения не скручиваются на вертикальных участках, как у mk.tube."""
    p = [Vector(q) for q in path]
    rows = []
    for i, c in enumerate(p):
        d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
        o, q = d.cross(SIDE), r[i] if isinstance(r, (list, tuple)) else r
        rows.append([c + (SIDE * math.cos(2 * math.pi * k / n) + o * math.sin(2 * math.pi * k / n)) * q for k in range(n)])
    mk.loft(mat, rows, bevel=0)


def dots(mat, points, r=.004, h=.0007):
    """Точечная сварка и заклёпки: полусфера на шесть граней, без дна."""
    for p, n in points:
        b = len(mk.V)
        mk.V.extend(mk.circle(p, n, r, 6) + mk.circle(p + n * h * .75, n, r * .6, 6) + [tuple(p + n * h)])
        for k in range(6):
            j = (k + 1) % 6
            mk.F.append(((b + k, b + j, b + 6 + j, b + 6 + k), mat))
            mk.F.append(((b + 6 + k, b + 6 + j, b + 12), mat))


# --- Водосточный жёлоб: полочка с отбортовкой по всему периметру крыши (оба чертежа, все виды), над проёмами дверей
GUT = 1907                                      # середина полки, мм; низ — 1901, верх проёмов дверей с зазором — 1897
loop = ring(GUT, n=(10, 14, 24, 10, 8) if FULL else (5, 9, 9, 5, 5))[0]
gutter = []
for k, (X, H, S) in enumerate(loop):
    a, b = loop[k - 1], loop[(k + 1) % len(loop)]
    d = G(b[0], GUT, b[2]) - G(a[0], GUT, a[2])
    o = Vector((-d.y, d.x, 0)).normalized()
    p = G(X, GUT, S)
    o = o if o.dot(p - G(2200, GUT, 0)) > 0 else -o
    loc, _ = hit(p + o * .08, -o)
    gutter.append((Vector((loc.x, loc.z, -loc.y)), Vector((o.x, o.z, -o.y)), UP))
sweep("paint", gutter, [(-4, -6), (15, -6), (18, -3), (18, 9), (14, 9), (13, 0), (-4, 0)] if FULL else [(-4, -6), (16, -6), (18, 9), (13, 9), (12, 0), (-4, 0)],
      closed=True)
if FULL:                                        # точки сварки: по полке жёлоба, вдоль стыков, по отбортовке арок и вокруг задних дверей
    weld = []
    for (p, o, _), (q, o2, _) in zip(gutter, gutter[1:] + gutter[:1]):
        m = max(1, round((q - p).length / .05))
        weld += [(p.lerp(q, i / m) + o.lerp(o2, i / m) * .007, UP) for i in range(m)]
    for sg, xs in ((1, U.SEAMS["left"]), (-1, U.SEAMS["right"])):
        for x_ in xs:
            weld += [on_side(x_ + dx, h_, sg) for dx in (-13, 13) for h_ in range(530, 1880, 50)]
        # отбортовка задней арки
        weld += [on_side(x_, h_, sg) for x_, h_ in densify(grow(rear_arch, 11), 50) if h_ > 520]
        weld += [on_rear(sg * 752, h_) for h_ in range(760, 1840, 55) if not 850 < h_ < 1130 and not 1680 < h_ < 1800]
    dots("paint", weld)
emit("Gutter", "Body")

# --- Перед: фары в круглых выштамповках, поворотники, решётка, бампер, буксирные крюки
hl, tn = U.HEADLAMP, U.TURN
NR = 36 if FULL else 20
for sg in (1, -1):
    c = Vector(U.game(20, hl["h"], sg * hl["s"]))                              # плоскость ободка: 26 мм от кузова (вид сбоку)
    R_ = hl["r"] / 1000
    rows = []
    for t in (0, .35, .7, 1):                  # выштамповка: от большого круга на кузове к ободку фары, со сдвигом к борту
        row = []
        for k in range(NR):
            a_ = 2 * math.pi * k / NR
            big = on_front(sg * hl["bowl_s"] + hl["bowl_r"] * math.cos(a_), hl["bowl_h"] + hl["bowl_r"] * math.sin(a_), -.002)[0]
            lit = c + Vector((math.cos(a_), math.sin(a_), 0)) * (R_ + .016) - FWD * .004
            q = big.lerp(lit, t)
            q.z = big.z + (lit.z - big.z) * math.sin(t * math.pi / 2)
            row.append(q)
        rows.append(row)
    rows.append([c + (q - c) * .90 - FWD * .035 for q in rows[-1]])            # загиб под ободок
    mk.loft("paint", rows, caps=False, bevel=0)
    mk.turned("black", c, FWD, ((-.022, R_ + .014), (.004, R_ + .014), (.009, R_ + .010), (.010, R_ + .004), (.004, R_ + .001), (-.022, R_ + .001),
                                (-.022, R_ + .014)), NR, 0, caps=False)        # ободок с тёмной кромкой
    mk.turned("lamp", c, FWD, ((-.058, .020), (-.022, R_ + .003), (.000, R_ + .003), (.000, R_ - .002), (-.020, R_ - .010), (-.036, R_ - .030),
                                 (-.047, R_ - .056), (-.050, .016)), NR, 0)     # чаша отражателя: слот lamp — запечённый хром под стеклом выходит чёрным
    mk.turned("chrome", c, FWD, ((-.051, .015), (-.026, .015), (-.020, .012), (-.018, .004)), 14, 0)                # колпачок лампы
    mk.turned("glass", c, FWD, ((.001, R_), (.007, R_ - .010), (.012, R_ - .032), (.015, R_ - .060), (.016, .004)), NR, 0)
    for k in range(-5, 6) if FULL else range(-3, 4):                           # рёбра рассеивателя
        x_ = k * (.015 if FULL else .024)
        y_ = math.sqrt((R_ - .008) ** 2 - x_ * x_)
        mk.tube("chrome", [c + Vector((x_, yy, .004 + .009 * (1 - (x_ * x_ + yy * yy) / R_ ** 2))) for yy in (-y_, -y_ * .5, 0, y_ * .5, y_)], .0009, 3)
    if FULL:
        mk.bolts("zinc", [c + FWD * .008 + Vector((math.cos(a_), math.sin(a_), 0)) * (R_ + .0075) for a_ in (.5, 2.6, 4.71)], FWD, .0035, .003)
    c, n = on_front(sg * tn["s"], tn["h"])     # поворотник: резиновая прокладка, хромированный ободок, рассеиватель, два винта
    n = (n + FWD).normalized()
    r_ = tn["r"] / 1000
    mk.turned("rubber", c, n, ((-.020, r_ + .015), (.004, r_ + .015), (.008, r_ + .010)), NR, 0)
    mk.turned("chrome", c, n, ((.007, r_ + .010), (.014, r_ + .009), (.017, r_ + .004), (.015, r_ - .002)), NR, 0)
    mk.turned("amber", c, n, ((.014, r_ - .001), (.022, r_ - .004), (.028, r_ - .014), (.031, r_ - .030), (.032, .004)), NR, 0)
    n, u_, t_ = basis(n)
    mk.bolts("zinc", [c + n * .021 + t_ * (r_ - .010) * q for q in (1, -1)], n, .005, .004)
# решётка: резиновая рамка по краю проёма, за ней сетка наискось (чертёж 3741); сквозь неё виден радиатор
frame = []
gp = densify(grille_poly, 45)
for k, (s_, h_) in enumerate(gp):
    p, n = on_front(s_, h_)
    d = Vector(gp[(k + 1) % len(gp)]) - Vector(gp[k - 1])
    o = Vector((-d.y, d.x, 0)).normalized()
    o = o if o.dot(Vector((s_, h_ - 820, 0))) > 0 else -o
    frame.append((p, (o - n * o.dot(n)).normalized(), n))
mm = gr["rim"]
sweep("rubber", frame, [(-3, -34), (-4, 5), (1, 11), (8, 9), (13, 6), (mm - 8, 8), (mm - 3, 6), (mm, -2)] if FULL else [(-3, -34), (-3, 8), (3, 10), (mm - 5, 7), (mm, -2)],
      closed=True)
pitch = 24 if FULL else 44
gd, span = grow(grille_poly, 2), gr["bottom"] + 240
for way in (1, -1):
    for k in range(int(-span / pitch), int(span / pitch) + 1):
        # прямая s·way + (h − 825) = k·pitch·√2 режется контуром проёма
        cut_ = []
        for a, b in zip(gd, gd[1:] + gd[:1]):
            fa, fb = (q[0] * way + q[1] - 825 - k * pitch * 1.414 for q in (a, b))
            if (fa < 0) != (fb < 0):
                cut_.append(Vector(a).lerp(Vector(b), fa / (fa - fb)))
        if len(cut_) == 2 and (cut_[0] - cut_[1]).length > 12:
            a, b = cut_
            mk.tube("black", [on_front(q.x, q.y, -.020 - .003 * way)[0] for q in (a, (a + b) / 2, b)], .0021 if FULL else .0026, 4 if FULL else 3)
# передний бампер: тонкий швеллер, концы загнуты вдоль крыльев (вид сверху 3741, фото спереди)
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


ends_ = arc_s(bf["s"], 735, 10 if FULL else 6)
flatb = [735 * k / (6 if FULL else 3) for k in range(-(6 if FULL else 3) + 1, 6 if FULL else 3)]
sv = [-q for q in reversed(ends_)] + flatb + ends_
f_front = lambda s_: bow(s_, bf["s"], 735, bf["x0"], 36, bf["x1"])
hb = (bf["h1"] - bf["h0"]) / 2
channel = lambda d: [(-d, -hb), (-7, -hb), (-2, -hb + 3), (0, -hb + 9), (0, hb - 9), (-2, hb - 3), (-7, hb), (-d, hb), (-d, hb - 4), (-8, hb - 4), (-5, hb - 10),
                     (-5, -hb + 10), (-8, -hb + 4), (-d, -hb + 4)] if FULL else [(-d, -hb), (-7, -hb), (0, -hb + 9), (0, hb - 9), (-7, hb), (-d, hb), (-d, hb - 4),
                                                                              (-5, hb - 5), (-5, -hb + 5), (-d, -hb + 4)]
sweep("black", bow_frames(sv, (bf["h0"] + bf["h1"]) / 2, f_front, 1), channel(26))
mk.bolts("zinc", [Vector(U.game(f_front(s_) - .5, 640, s_)) for s_ in (-430, -200, 200, 430)], FWD, .011, .008)
for sg in (1, -1):
    mk.box("frame", (sg * .43 - .028, U.YG + .585, U.game(75, 0)[2]), (sg * .43 + .028, U.YG + .685, U.game(20, 0)[2]))           # кронштейн к лонжерону
    if FULL:
        mk.bolts("zinc", [Vector(U.game(f_front(s_) + 16, bf["h1"], sg * s_)) for s_ in (150, 330, 560, 700)], UP, .008, .005)
    # буксирный крюк: лапа под лонжероном на двух болтах, рог загнут вниз и назад (вид сбоку 3741: низ на 496 мм)
    pad("steel", U.game(150, 551, sg * 430), (0, -1, 0), FWD, .055, .15, .012, ((0, 0), (.009, 0), (.012, .003)))
    mk.bolts("zinc", [Vector(U.game(x_, 539, sg * 430)) for x_ in (120, 190)], (0, -1, 0), .011, .009)
    rod("steel", [U.game(x_, h_, sg * 430) for x_, h_ in ((150, 542), (95, 541), (58, 535), (37, 519), (33, 500), (45, 483), (66, 476), (84, 482), (92, 494))],
            [.013, .014, .014, .014, .013, .012, .011, .009, .006], 10 if FULL else 7)
emit("Front", "Body")

# --- Зад: фонари в выштамповках, составной бампер со сцепкой, стоп-сигнал, фиксаторы дверей
tl = U.TAIL
for sg in (1, -1):
    w_, h_ = (tl["s1"] - tl["s0"]) / 1000, (tl["h1"] - tl["h0"]) / 1000
    n, u_, t_ = basis((sg * math.sin(.20), 0, -math.cos(.20)))                 # фонарь слегка развёрнут к борту
    c = Vector(U.game(4298, (tl["h0"] + tl["h1"]) / 2, sg * (tl["s0"] + tl["s1"]) / 2))
    pad("black", c, n, UP, w_ + .012, h_ + .012, .020, ((-.045, 0), (.008, 0), (.011, .003)))
    lens = ((0, 0), (.010, .001), (.017, .005), (.021, .013)) if FULL else ((0, 0), (.012, .002), (.020, .011))
    for f0, f1, m in ((0, .37, "amber"), (.37, .69, "red"), (.69, 1, "red")):   # жёлтая секция сверху, две красные (фото сзади)
        cc = c + UP * (h_ / 2 - h_ * (f0 + f1) / 2) + n * .010
        pad(m, cc, n, UP, w_ - .004, h_ * (f1 - f0) - .003, .014, lens)
        if FULL:                                # рифление рассеивателя
            for k in (-2, -1, 0, 1, 2):
                q = cc + n * .0205 + UP * k * .012
                mk.tube(m, [q - t_ * .032, q + t_ * .032], .0016, 4)
    mk.bolts("zinc", [c + n * .026 + UP * q * (h_ / 2 - .012) for q in (1, -1)], n, .005, .008)
    c, n = on_rear(sg * 832, 1240)              # фиксатор открытой двери: резиновый упор на двух винтах (фото сзади)
    pad("black", c, n, UP, .046, .090, .022, ((-.004, 0), (.006, 0), (.009, .004)))
    mk.turned("rubber", c, n, ((.008, .017), (.022, .015), (.026, .010), (.020, .005)), 12, 0)
    mk.bolts("zinc", [c + n * .008 + UP * q for q in (.034, -.034)], n, .006, .004)
br = U.BUMPER_R
ends_ = arc_s(br["s"], 800, 9 if FULL else 5)
f_rear = lambda s_: bow(s_, br["s"], 800, br["x1"], -26, br["x0"])
hm = (br["h0"] + br["h1"]) / 2
hb = (br["h1"] - br["h0"]) / 2
for sg in (1, -1):                              # угловые секции — швеллер с загнутым концом
    sv = [br["corner"], 560, 690] + ends_
    fr = bow_frames([sg * q for q in sv], hm, f_rear, -1)
    sweep("black", fr, channel(30))
    c = Vector(U.game(f_rear(800), hm + 4, sg * 800))
    n = (fr[3][1] + Vector((0, 0, -.6))).normalized()
    pad("black", c, n, UP, .110, .056, .006, ((-.004, 0), (.004, 0), (.006, .002)))     # катафот на угловой секции
    pad("red", c + n * .005, n, UP, .098, .044, .004, ((0, 0), (.004, .001), (.006, .004)))
    mk.bolts("zinc", [Vector(U.game(f_rear(s_) + .5, hm + 6, sg * s_)) for s_ in (455, 570, 690)], -FWD, .010, .007)
    a, b = br["step"]                           # средняя секция-подножка: закрытый короб со скруглёнными краями
    rows = []
    for s_, k in ((a, .86), (a + 14, 1), (b - 14, 1), (b, .86)):
        rows.append([Vector(U.game(4335 + (x_ - 4335) * k, 640 + (h_ - 640) * k, sg * s_)) for x_, h_ in
                     ((4304, 590), (4352, 590), (4363, 602), (4363, 680), (4352, 692), (4304, 692))])
    mk.loft("black", rows, bevel=.003 if FULL else 0)
    pad("steel", U.game(4332, 692, sg * (a + b) / 2), UP, FWD, .28, .040, .004, ((-.002, 0), (.003, 0)))               # рифлёная накладка
    if FULL:
        for k in range(12):
            mk.tube("steel", [U.game(x_, 695.5, sg * ((a + b) / 2 - 121 + k * 22 + (x_ - 4332) * .5)) for x_ in (4317, 4347)], .0018, 4)
    mk.bolts("zinc", [Vector(U.game(4363, 641, sg * s_)) for s_ in (a + 45, b - 45)], -FWD, .009, .006)
    mk.box("frame", (sg * .43 - .028, U.YG + .580, U.game(4330, 0)[2]), (sg * .43 + .028, U.YG + .632, U.game(4200, 0)[2]))        # к лонжерону
mk.box("frame", (-.45, U.YG + .584, U.game(4332, 0)[2]), (.45, U.YG + .628, U.game(4312, 0)[2]))                                    # поперечина под секциями
for h_ in (605, 662):                           # сцепка: вилка из двух щёк и шкворень с чекой (фото сзади)
    pad("cast", U.game(4352, h_, 0), UP, FWD, .070, .095, .018, ((-.006, .001), (-.004, 0), (.004, 0), (.006, .001)))
mk.box("cast", (-.045, U.YG + .575, U.game(4322, 0)[2]), (.045, U.YG + .690, U.game(4308, 0)[2]))
mk.turned("zinc", U.game(4375, 582, 0), UP, ((0, .007), (.006, .011), (.092, .011), (.093, .018), (.104, .018), (.108, .012)), 12, 0)
rod("zinc", [U.game(4375 + x_, h_, s_) for x_, h_, s_ in ((0, 690, 0), (14, 706, 0), (26, 700, 0), (28, 684, 0))], .003, 5)
sl = Vector(U.game(4300, 1868, 0))              # верхний стоп-сигнал: между проёмом дверей (1842) и жёлобом (1901), фото сзади
pad("black", sl, -FWD, UP, .270, .032, .008, ((-.015, 0), (.014, 0), (.017, .003)))
pad("red", sl - FWD * .016, -FWD, UP, .252, .020, .005, ((0, 0), (.006, .001), (.009, .005)))
emit("Rear", "Body")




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
c, n = on_side(2730, 1265, -1)
handle("Door2", c, n, FWD)
c, n = on_rear(380, 1180)
handle("Door3", c, n, Vector((1, 0, 0)))

# --- Петли на кузове: карта с болтами и ушко с осью. Ответная карта — на двери, а двери не меняются.
def hinge(mat, c, n, away, h, w):
    """c — точка у щели проёма; away — от проёма по кузову; h — высота, w — длина карты."""
    n, u_, _ = basis(n)
    a = (away - n * away.dot(n)).normalized()
    pad(mat, c + a * (w / 2 + .010), n, u_, w, h, .008, ((-.004, 0), (.006, 0), (.008, .002)))
    pad(mat, c + a * .012 + n * .006, n, u_, .030, h * .86, .004, ((0, 0), (.012, .001), (.018, .008)))      # гнутое ушко
    mk.tube("zinc", [c + a * .003 + n * .015 + u_ * h * q for q in (-.60, .60)], .0055, 8)                    # ось
    mk.tube(mat, [c + a * .003 + n * .015 + u_ * h * q for q in (-.44, .44)], .010, 10 if FULL else 8)        # втулка
    mk.bolts(mat if mat == "paint" else "zinc", [c + a * (w - .008) + n * .008 + u_ * h * q for q in (-.27, .27)], n, .007, .005)


for sg in (1, -1):
    for h_ in (752, 1195):                         # передние двери: высоты по чертежам 220695 и 3741
        c, n = on_side(268, h_, sg)
        hinge("black", c, n, FWD, .080, .055)
    for h_ in (978, 1756):                         # задние двери: 3741, вид сзади; на фото они в цвет кузова
        c, n = on_rear(sg * (DR["s"] + 3), h_)
        hinge("paint", c, n, SIDE * sg, .068, .042 if h_ < 1200 else .058)
for h_ in (750, 1765):                             # боковая дверь: list_side.jpg, правый борт
    c, n = on_side(1932, h_, -1)
    hinge("black", c, n, FWD, .085, .055)
emit("Hinge", "Body")

# --- Борта: горловины баков в нишах, жалюзи, габаритные фонари
fu = U.FUEL
for sg, x_ in ((1, fu["left"]), (-1, fu["right"])):
    c, n = on_side(x_, 838, sg, -.032)
    mk.turned("black", c, n, ((-.002, .043), (.012, .043), (.014, .038), (.022, .036), (.024, .030)), 20 if FULL else 14, 0)      # пробка
    pad("black", c + n * .023, n, UP + FWD * .6, .016, .058, .006, ((0, 0), (.007, .001), (.009, .003)))                             # ручка пробки
emit("Flap", "Body")
for k in range(6):                                 # жалюзи справа за передней дверью: штампованные козырьки (list_side.jpg, фото сзади)
    a, n = on_side(1590, 1235 + k * 19, -1)
    b, _ = on_side(1655, 1235 + k * 19, -1)
    mk.loft("paint", [[p + n * o + UP * q for o, q in ((-.002, .009), (.004 * e, .004), (.010 * e, -.005), (.008 * e, -.0065), (-.002, -.005))]
                      for p, e in ((a, .2), (a.lerp(b, .12), 1), (a.lerp(b, .88), 1), (b, .2))], bevel=0)
    pad("black", a.lerp(b, .5) - UP * .0085, n, UP, .054, .005, .002, ((-.002, 0), (.0008, 0)), 1)                                     # щель под козырьком
emit("Vent", "Body")
for sg in (1, -1):                                 # габариты: оранжевый колпак на чёрном основании под жёлобом
    c, n = on_side(*U.ROOF_LIGHT, sg)
    n = (n + SIDE * sg).normalized()
    mk.turned("black", c, n, ((-.008, .027), (.006, .027), (.009, .024)), 18 if FULL else 14, 0)
    mk.turned("amber", c, n, ((.008, .023), (.022, .022), (.032, .017), (.037, .008), (.038, .002)), 18 if FULL else 14, 0)
emit("Lights", "Body")

# --- Зеркала: корпус со скруглёнными углами на двухколенном кронштейне (вид спереди 220695: центр S 1117, H 1520, 199 × 335)
for sg in (1, -1):
    base, n = on_side(322, 1372, sg)
    head = Vector(U.game(318, 1520, sg * 1112))
    knee = Vector(U.game(318, 1470, sg * 985))
    pad("black", base, n, UP, .045, .085, .012, ((-.006, 0), (.008, 0), (.013, .004)))
    mk.bolts("zinc", [base + n * .012 + basis(n)[1] * q for q in (-.030, .030)], n, .007, .005)
    foot = base + n * .022
    mk.turned("black", foot - UP * .020, UP, ((0, .013), (.040, .013), (.044, .008)), 10, 0)
    mk.tube("black", [foot, foot.lerp(knee, .55) + UP * .006, knee], [.011, .010, .010], 10 if FULL else 7)
    mk.turned("black", knee - FWD * .016, FWD, ((0, .015), (.032, .015), (.036, .009)), 10, 0)                  # шарнир колен
    face = Vector((-sg * .22, -.03, -1)).normalized()                                                              # зеркало смотрит на водителя
    neck = head - face * .022 - SIDE * sg * .078 - UP * .030
    mk.tube("black", [knee, knee.lerp(neck, .5) + UP * .004, neck], .009, 10 if FULL else 7)
    pad("black", head, face, UP, .195, .325, .062, ((-.040, .046), (-.034, .022), (-.022, .007), (-.006, 0), (.010, .001), (.012, .004), (.012, .009), (.007, .011)), 6 if FULL else 3)
    pad("chrome", head + face * .0065, face, UP, .177, .307, .053, ((0, 0), (.0015, .0008)), 6 if FULL else 3)
emit("Mirror", "Body")

# --- Дворники: оси по краям стекла, поводки сходятся к середине (3741, вид спереди; фото), щётка с коромыслом и резинкой
for sg in (1, -1):
    piv, n = on_front(sg * 480, 1403)
    n, u_, t_ = basis(n)
    mk.turned("black", piv, n, ((-.004, .017), (.012, .016), (.016, .011), (.024, .011), (.027, .006)), 12, 0)
    mid = on_front(sg * 205, 1466, .012)[0]
    knee = piv + n * .024 + (mid - piv) * .20 + n * .006
    mk.loft("black", [[p + d1 * a + d2 * b for a, b in ((1, .6), (-1, .6), (-1, -.6), (1, -.6))] for p, d1, d2 in           # поводок: плоский, к щётке сужается
                      ((piv + n * .020, u_ * .010, n * .009), (knee, u_ * .009, n * .008), (knee.lerp(mid, .15), u_ * .006, n * .004), (mid, u_ * .004, n * .003))], bevel=0)
    mk.tube("zinc", [knee - u_ * .012, knee + u_ * .012], .003, 6)                                                             # ось шарнира
    blade = [on_front(sg * s_, 1466, 0)[0] for s_ in (35, 90, 147, 205, 262, 320, 375)]
    nb = on_front(sg * 205, 1466)[1]
    mk.tube("black", [blade[1] - nb * .004, blade[2] + nb * .006, mid, blade[4] + nb * .006, blade[5] - nb * .004], [.003, .004, .005, .004, .003], 6)
    if FULL:                                       # малые коромысла
        for a, b in ((0, 2), (4, 6)):
            mk.tube("black", [blade[a] - nb * .008, blade[a + 1] - nb * .003, blade[b] - nb * .008], .0025, 5)
    sweep("rubber", [(q - nb * .012, nb, UP) for q in blade], [(4, 3), (4, -3), (-1, -3), (-7, 0), (-1, 3)])
emit("Wipers", "Body")

# --- Брызговики: резина на стальной полосе. Колесо с ходом ±0,11 и поворотом 26° не достаёт дальше 389 мм от моста, до резины — 45 и больше.
for X, s0, s1, top in ((1440, 615, 900, 545), (3712, 655, 890, 540)):
    for sg in (1, -1):
        rows = []
        for h_, dx in ((top, 0), (top - 110, 2), (top - 220, 9), (240, 20)):                                                # низ отогнут назад
            rows.append([Vector(U.game(X + dx + t, h_, sg * s_)) for t, s_ in ((0, s0), (0, s1), (6, s1), (6, s0))])
        mk.loft("rubber", rows, bevel=0)
        mk.box("frame", tuple(min(p, q) for p, q in zip(U.game(X - .5, top - 26, sg * s0), U.game(X - 4.5, top + 4, sg * s1))),
               tuple(max(p, q) for p, q in zip(U.game(X - .5, top - 26, sg * s0), U.game(X - 4.5, top + 4, sg * s1))))
        mk.bolts("zinc", [Vector(U.game(X - 4.5, top - 11, sg * (s0 + (s1 - s0) * q))) for q in (.12, .5, .88)], FWD, .009, .006)
        # уголок к лонжерону и борту
        mk.box("frame", tuple(min(p, q) for p, q in zip(U.game(X + 7, top + 2, sg * 455), U.game(X + 32, top + 8, sg * s1))),
               tuple(max(p, q) for p, q in zip(U.game(X + 7, top + 2, sg * 455), U.game(X + 32, top + 8, sg * s1))))
emit("Flaps", "Body")


# ------------------------------------------------------------------ Салон: пол, кожухи колёс, лавки, перегородка, кабина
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
        e = [0, R * .12, R * .45, R]
        m = e + [L - q for q in e]
        for q in seams:
            m += [q * L - .007, q * L, q * L + .007]
        return sorted(m)
    def drop(d, L, seams):
        t = 1 - min(1, min(d, L - d) / R)
        return R * (1 - math.sqrt(max(0, 1 - t * t))) + .010 * max([0] + [1 - abs(d - q * L) / .0069 for q in seams])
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


lined = []                                         # что закрыто обивкой: X, H и борт


def lining(sg, X0, X1, H0, H1):
    """Панель обивки борта (винил по ДВП, 9 мм) по внутренней стенке; саморезы по краю, как на фото."""
    e = 9
    xs = [X0, X0 + e] + ([X0 + (X1 - X0) * k / 6 for k in range(1, 6)] if X1 > 4000 else []) + [X1 - e, X1]
    hs = sorted({H0, H0 + e, H1 - e, H1} | {h for h in (800, U.BELT - 20, U.BELT, U.BELT + 20, U.DRIP - 15, 1915, 1935) if H0 + 2 * e < h < H1 - 2 * e})
    def at(x_, h_, d):
        return on_side(x_, h_, sg, -(W0 + d))[0]
    grid("vinyl", [[at(x_, h_, .009 if 0 < i < len(xs) - 1 and 0 < j < len(hs) - 1 else -.003) for j, h_ in enumerate(hs)]
                   for i, x_ in enumerate(xs)], XV * -sg)
    ya, yb = [(at(X0, h_, 0).y - U.YG) * 1000 for h_ in (H0, H1)]           # у скоса крыши лист ниже своей точки снаружи
    lined.append((sg, X0 + 10, X1 - 10, ya + 10, yb - 10))
    if FULL:
        rim = [(x_, H0 + 5) for x_ in xs[1:-1]] + [(X1 - 5, h_) for h_ in hs[1:-1]] + [(x_, H1 - 5) for x_ in xs[-2:0:-1]] + [(X0 + 5, h_) for h_ in hs[-2:0:-1]]
        q = [at(x_, h_, .006) for x_, h_ in rim]           # кант
        sec = [mk.circle(c_, q[(i + 1) % len(q)] - q[i - 1], .004, 4) for i, c_ in enumerate(q)]
        mk.loft("black", sec + [sec[0]], caps=False, bevel=0)
    nx = max(1, round((X1 - X0 - 50) / 230))
    for h_ in (H0 + 25, H1 - 22):
        for k in range(nx + 1):
            c_, n_ = on_side(X0 + 25 + (X1 - X0 - 50) * k / nx, h_, sg, -(W0 + .0088))
            screws("zinc", [c_], -n_)


# --- Пол: резина по фанере; над задними колёсами вырезан, там кожухи
AW, AL, AH, AR = .569, .3685, .222, .085           # кожух: между кожухами 1138, высота 1315 − 1093 (чертёж 3741), длина 737 и скругление — с него же
slab("rubber", (-.615, FY - .025, BZ), (.615, FY, PZ + .0255), "Z")
for sg in (1, -1):
    slab("rubber", (sg * .615, FY - .025, BZ), (sg * IX, FY, RZ - .34), "")
    slab("rubber", (sg * .615, FY - .025, RZ + .34), (sg * IX, FY, PZ + .0255), "Z")
JZ = RZ + .43                                      # стык листов перед кожухами (фото)
slab("alu", (-IX, FY, JZ - .016), (IX, FY + .0025, JZ + .016), "y")
screws("zinc", [(x_ / 10, FY + .0025, JZ) for x_ in range(-8, 9, 2)], YV, .006, .002)
HX, HZ = (-.17, .17), (-.34, -.06)                 # лючок над коробкой передач
slab("steel", (HX[0], FY, HZ[0]), (HX[1], FY + .004, HZ[1]), "y")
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
        for za, zb in ((BZ + .08, RZ - AL - .04), (RZ + AL + .08, HZ[0] - .02 if abs(x_) < .19 else PZ)) if abs(x_) > .52 or abs(x_) < .19 \
                else ((BZ + .08, JZ - .02), (JZ + .02, PZ)):
            bead("rubber", [(x_, FY, za), (x_, FY, zb)], YV, .024, .004)
for z_ in (BZ + .005, BZ + .03, BZ + .055):        # порог задних дверей: рифлёная накладка
    bead("steel", [(-.72, FY + .002, z_), (.72, FY + .002, z_)], YV, .010, .0035)
slab("steel", (-.735, FY - .02, BZ - .012), (.735, FY + .002, BZ + .068), "y")

for sg in (1, -1):
    # кожух заднего колеса: скруглённые бока, отбортовка на пол с винтами
    def arch(d, dx, th=0.0, n=24 if FULL else 12):
        return [Vector((sg * (AW + dx + th), FY - .002 + (AH - d - th) * math.sin(math.pi * k / n), RZ + (AL - d - th) * math.cos(math.pi * k / n))) for k in range(n + 1)]
    na = 6 if FULL else 3
    prof = [(AR * (1 - math.sin(t)), AR * (1 - math.cos(t))) for t in (math.pi / 2 * k / na for k in range(na + 1))] + [(0, IX + .002 - AW)]
    mid = Vector((-sg * .5, 1, 0))
    grid("paint", [arch(d, dx) for d, dx in prof], mid)
    poly("paint", [arch(*prof[0])], XV * -sg)
    grid("mastic", [arch(d, dx, .004, 10) for d, dx in (prof[0], prof[-2], prof[-1])], -mid)       # изнанка — над колесом
    poly("mastic", [arch(*prof[0], .004, 10)], XV * sg)
    foot = [Vector((sg * (AW + dx), 0, d)) for d, dx in prof][::-1]
    foot = [(p.x, FY, RZ + AL - p.z) for p in foot] + [(p.x, FY, RZ - AL + p.z) for p in foot[::-1]]
    cen = Vector((sg * IX, FY, RZ))
    lip = [Vector(p) + (Vector(p) - cen).normalized() * .011 for p in foot]
    lip[0].x = lip[-1].x = sg * IX
    bead("paint", lip, YV, .026, .003)
    screws("zinc", [lip[0].lerp(lip[1], t) for t in (.2, .8)] + [lip[-1].lerp(lip[-2], t) for t in (.2, .8)]
           + [Vector((lip[len(lip) // 2].x, FY, RZ + z_)) for z_ in (-.20, -.07, .07, .20)], YV, .007, .006)

    # продольные лавки по бортам: на них места 4…7. Каркас из труб: ноги с лапами, распорки, крепление к борту
    ZA, ZB = -2.03, -.81
    cushion("cloth", Vector((sg * .50, U.SEAT_Y - .075, ZA)), Vector((0, 0, ZB - ZA)), Vector((sg * .365, 0, 0)), YV, .075, (.25, .5, .75), (.5,))
    slab("frame", (sg * .505, U.SEAT_Y - .085, ZA + .005), (sg * .860, U.SEAT_Y - .075, ZB - .005), "Y")
    ty, nt = U.SEAT_Y - .097, 8 if FULL else 6
    for x_ in (.53, .84):
        pipe("frame", [(sg * x_, ty, ZA + .02), (sg * x_, ty, ZB - .02)], .0125, nt)
    for z_ in (ZA + .05, RZ - .42, ZB - .05):
        pipe("frame", [(sg * .53, FY + .003, z_), (sg * .53, ty, z_)], .0125, nt)
        pipe("frame", [(sg * .53, ty, z_), (sg * (IX - .004), ty, z_)], .010, nt)
        pipe("frame", [(sg * .53, FY + .10, z_), (sg * .80, ty - .006, z_)], .008, nt)                # распорка
        slab("frame", (sg * .500, FY, z_ - .024), (sg * .560, FY + .0055, z_ + .024), "y")                # лапа
        screws("zinc", [(sg * x_, FY + .0055, z_) for x_ in (.509, .551)], YV, .006, .004)
        slab("frame", (sg * (IX - .010), ty - .035, z_ - .022), (sg * IX, ty + .035, z_ + .022), "X" if sg > 0 else "x")
        screws("zinc", [(sg * (IX - .010), ty + q, z_) for q in (-.025, .025)], XV * -sg, .006, .004)
    # спинка ниже окон, на трёх скобах к борту
    cushion("cloth", Vector((sg * .872, U.SEAT_Y + .075, ZA)), Vector((0, 0, ZB - .06 - ZA)), Vector((0, .235, 0)), XV * -sg, .040, (.25, .5, .75), (), .016)
    slab("frame", (sg * .872, U.SEAT_Y + .08, ZA + .005), (sg * .878, U.SEAT_Y + .305, ZB - .065), "x" if sg > 0 else "X")
    for z_ in (ZA + .10, -1.45, ZB - .16):
        slab("frame", (sg * .873, U.SEAT_Y + .20, z_ - .02), (sg * .905, U.SEAT_Y + .325, z_ + .02))
        screws("zinc", [(sg * .873, U.SEAT_Y + .317, z_)], XV * -sg, .006, .004)

    # площадка под передним сиденьем над колесом (лист: под ней стоит аккумулятор) и подступенок
    slab("paint", (sg * U.COVER_X, U.PLATFORM_Y - .007, PZ + .02), (sg * IX, U.PLATFORM_Y, U.PLATFORM_Z))
    slab("paint", (sg * U.COVER_X, U.CAB_FLOOR[0][1] + DY - .02, U.PLATFORM_Z - .010), (sg * IX, U.PLATFORM_Y - .007, U.PLATFORM_Z), "Y")
    slab("alu", (sg * U.COVER_X, U.PLATFORM_Y - .022, U.PLATFORM_Z), (sg * .84, U.PLATFORM_Y + .002, U.PLATFORM_Z + .003), "z")    # уголок по краю
    slab("alu", (sg * U.COVER_X, U.PLATFORM_Y, U.PLATFORM_Z - .022), (sg * .84, U.PLATFORM_Y + .002, U.PLATFORM_Z), "yZ")
    # пол под ногами — как у кабины (её коврики лежат на нём), до передка
    prof = list(U.CAB_FLOOR) + [(1.97, U.CAB_FLOOR[-1][1])]
    prof = sorted(prof + [(z_, T(U.CAB_FLOOR, z_)) for z_ in (1.72, 1.79, 1.85, 1.90, 1.94) if all(abs(z_ - q[0]) > .015 for q in prof)])
    def edge(z_):
        """Край пола у борта: спереди сужается вместе со скруглением носа (план по чертежу, лицо на этой
        высоте на 45 мм глубже), иначе угол выходит над бампером."""
        return max(U.COVER_X + .05, min(IX, T(U.PLAN, U.XF - (z_ - U.ZF) * 1000 - 45) / 1000 - .050))
    rows = []
    for z_, y_ in prof:
        xa, xb = sorted((sg * U.COVER_X, sg * edge(z_)))
        rows.append([(xa, y_ + DY - .02, z_), (xb, y_ + DY - .02, z_), (xb, y_ + DY, z_), (xa, y_ + DY, z_)])
    mk.loft("rubber", rows, bevel=0)
    # щиток передка: закрывает ноги от решётки, края уходят в обшивку носа
    slab("paint", (sg * (U.COVER_X - .006), .60, 1.944), (sg * .76, 1.015, 1.950))

    # обивка: низ бортов до окон, планка над окнами, простенки, задний угол (фото: винил на саморезах)
    low, high = 733, 1402
    lining(sg, 1496, 1919, low, high)                                      # от перегородки до боковой двери
    if sg > 0:                                                             # слева двери нет
        lining(sg, 1927, 2886, low, high)
        for a, b in ((1892, 1976), (2845, 2915)):
            lining(sg, a, b, 1412, 1850)
    lining(sg, 2894, 3852, low, high)
    lining(sg, 3860, 4165, low, high)
    lining(sg, 3862, 4150, 1412, 1850)
    lining(sg, 1496, 1919, 1860, 1965)
    lining(sg, 1927, 2886, 1860 if sg > 0 else 1912, 1965)                 # справа — выше проёма двери
    lining(sg, 2894, 4060, 1860, 1965)
    lining(sg, 1326, 1466, 926, 1396)                                      # стойка за передней дверью

# рамки окон изнутри: выштампованный борт вокруг проёма (фото)
for sg in (1, -1):
    for k, (xa, xb) in enumerate(U.WINDOWS):
        if sg < 0 and k == 1:                      # окно боковой двери
            continue
        q = [on_side(x_, h_, sg, -W0) for x_, h_ in rrect(xa, xb, U.WIN_LO, U.WIN_HI, U.WIN_R, 18)]
        bead("paint", [p for p, _ in q], [-n for _, n in q], .030, .005, True)

# --- Лавка у перегородки, лицом назад: места 2 и 3. Каркас из труб, под ней виден горб кожуха мотора
QZ0, QZ1 = PZ - .425, PZ - .055
cushion("cloth", Vector((-.86, U.SEAT_Y - .085, QZ0)), Vector((1.72, 0, 0)), Vector((0, 0, QZ1 - QZ0)), YV, .085, (.167, .333, .5, .667, .833), (.5,))
slab("frame", (-.855, U.SEAT_Y - .095, QZ0 + .005), (.855, U.SEAT_Y - .085, QZ1 - .005), "Y")
cushion("cloth", Vector((-.86, U.SEAT_Y + .08, PZ - .001)), Vector((1.72, 0, 0)), Vector((0, .30, 0)), Vector((0, 0, -1)), .056, (.167, .333, .5, .667, .833), (), .018)
for z_ in (QZ0 + .03, QZ1 - .05):
    pipe("frame", [(-.85, U.SEAT_Y - .107, z_), (.85, U.SEAT_Y - .107, z_)], .0125, 8 if FULL else 6)
for x_ in (-.82, -.36, .36, .82):
    pipe("frame", [(x_, FY + .003, QZ0 + .03), (x_, U.SEAT_Y - .107, QZ0 + .03), (x_, U.SEAT_Y - .107, PZ)], .0125, 8 if FULL else 6)
    pipe("frame", [(x_, FY + .06, QZ0 + .03), (x_, U.SEAT_Y - .12, PZ - .06)], .008, 6)
    slab("frame", (x_ - .024, FY, QZ0), (x_ + .024, FY + .0055, QZ0 + .06), "y")
    screws("zinc", [(x_, FY + .0055, QZ0 + .010), (x_, FY + .0055, QZ0 + .051)], YV, .006, .004)

# --- Перегородка: верх со скруглённым окном в резине и выштамповками, низ с отбортовкой (фото)
PX = U.XF - (PZ - U.ZF) * 1000
side_ = [on_side(PX, h_, 1, -W0 + .012)[0] for h_ in (760, 1000, U.BELT - 20, U.BELT, U.BELT + 20, 1500, 1700, U.DRIP - 15, 1920, 1945)]
roof_ = [on_roof(PX, s_, -W0 + .012)[0] for s_ in ((820, 760, 660, 540, 400, 200, 0) if FULL else (800, 600, 300, 0))]
half = [(IX, FY - .0255)] + [(p.x, p.y) for p in side_ + roof_]
wall_ = half + [(-x_, y_) for x_, y_ in half[-2::-1]]
WN = (-.40, .40, 1.475, 1.785, .125)               # окно: на фото 470 × 250 мм, здесь шире — чтобы из салона была видна дорога
ZC = PZ + .026
for z_, n_ in ((PZ, -FWD), (ZC, FWD)):
    poly("paint", [[(x_, y_, z_) for x_, y_ in wall_], [(x_, y_, z_) for x_, y_ in rrect(*WN)]], n_)
seal = [(.0, .010), (.020, .0), (.022, -.007), (.004, -.012), (-.014, -.008), (-.016, .013), (-.014, .034), (.004, .038), (.022, .033), (.020, .026)]
grid("rubber", [[(x_, y_, PZ + dz) for x_, y_ in rrect(*WN, d)] for d, dz in seal[1:]], -FWD, True)
mk.loft("glass", [[(x_, y_, PZ + dz) for x_, y_ in rrect(*WN, -.012)] for dz in (.011, .015)], bevel=0)
bead("paint", [(x_, y_, PZ) for x_, y_ in rrect(*WN, .045)], -FWD, .030, .006, True)
bead("paint", [(x_, y_, ZC) for x_, y_ in rrect(-.40, .40, 1.475, 1.785, .125, .038)], FWD, .022, .005, True)
bead("paint", [(x_, y_, PZ) for x_, y_ in rrect(-.66, .66, 1.40, 1.862, .07)], -FWD, .024, .008, True)
for y_ in (1.12, 1.385):                           # поясные рёбра
    bead("paint", [(-.88, y_, PZ), (.88, y_, PZ)], -FWD, .030, .008)
bead("paint", [(-.36, 1.33, ZC), (.36, 1.33, ZC)], FWD, .030, .006)
for sg in (1, -1):
    slab("paint", (sg * .30, FY, PZ - .018), (sg * (IX - .002), FY + .003, PZ), "yZ")                     # отбортовка на пол
    screws("zinc", [(sg * x_, FY + .003, PZ - .010) for x_ in (.42, .55, .68, .80)], YV, .006, .003)
    bead("paint", [(p.x * sg - sg * .022, p.y, PZ) for p in side_[1:-1]], -FWD, .020, .005)               # фланец к борту
    for k in range(4):                             # щели вентиляции внизу
        bead("paint", [(sg * .50, .73 + .035 * k, PZ), (sg * .74, .73 + .035 * k, PZ)], -FWD, .020, .009)
# горб кожуха мотора со стороны салона: 130 мм (чертёж 3741: 2733 и 2603), скруглён сверху и по углам, хомут посередине
def hump(d, y_, n=6 if FULL else 3):
    hw, r = U.COVER_X - d, .11
    c = [(hw - r + r * math.sin(math.pi / 2 * k / n), PZ - .13 + d + r - r * math.cos(math.pi / 2 * k / n)) for k in range(n + 1)]
    return [Vector((-x_, y_, z_)) for x_, z_ in [(hw, PZ)] + c[::-1]] + [Vector((x_, y_, z_)) for x_, z_ in c + [(hw, PZ)]]
HY = .935
rows = [hump(0, FY), hump(0, .79)] + [hump(.05 * (1 - math.cos(t)), HY - .05 + .05 * math.sin(t)) for t in (math.pi / 2 * k / (4 if FULL else 2) for k in range((4 if FULL else 2) + 1))]
grid("paint", rows, -FWD)
poly("paint", [rows[-1]], YV)
for y_ in (.70, .79):
    bead("paint", hump(0, y_), [(p - Vector((p.x * .75, y_, PZ))).normalized() for p in hump(0, y_)], .016, .005)
slab("steel", (-.012, .70, PZ - .134), (.012, HY - .03, PZ - .130), "Z")
mk.turned("steel", (0, HY - .06, PZ - .134), -FWD, ((0, .014), (.008, .013), (.012, .008)), 10, 0)

# --- Потолок: дуги шляпного профиля и продольные рейки, поручни на кронштейнах, петли, плафоны
BOWS = (1000, 1400, 1757, 2262, 2767, 3272, 3777, 4130)
for X in BOWS:
    q = [on_roof(X, s_, -W0) for s_ in range(-840, 841, 70 if FULL else 140)]
    bead("paint", [p for p, _ in q], [-n for _, n in q], .052, .016)
    if FULL:
        for p, n in q[1::3]:
            screws("paint", [p - n * .016], -n, .006, .002)
for s_ in (-430, 430):
    q = [on_roof(x_, s_, -W0) for x_ in (1500, 2800, 4000, 4080, 4130)]
    bead("paint", [p for p, _ in q], [-n for _, n in q], .036, .008)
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
# поручень у боковой двери — на стойке за проёмом (фото)
g0, g1 = [on_side(2904, h_, -1, -W0 - .008)[0] for h_ in (1130, 1560)]
off = Vector((.032, 0, 0))
pipe("chrome", [g0, g0 + off + YV * .02, g0.lerp(g1, .5) + off, g1 + off - YV * .02, g1], .010, 10 if FULL else 6)
for q in (g0, g1):
    mk.turned("chrome", q, XV, ((-.004, .022), (.005, .021), (.008, .014)), 12 if FULL else 8, 0)

# --- Подножка у правой боковой двери: рифлёный лист в нише под полом
z0, z1 = U.game(DS["x1"], 0)[2], U.game(DS["x0"], 0)[2]
bx("rubber", (-IX, FY - .23, z0 + .03), (-IX + .26, FY - .20, z1 - .03), .006)
for k in range(5):
    bead("rubber", [(-IX + .03 + .045 * k, FY - .20, z0 + .06), (-IX + .03 + .045 * k, FY - .20, z1 - .06)], YV, .020, .004)
slab("paint", (-IX + .26, FY - .23, z0 + .03), (-IX + .27, FY - .025, z1 - .03), "Y")
for z_, s_ in ((z0 + .025, "Y"), (z1 - .030, "Y")):
    slab("paint", (-IX, FY - .23, z_), (-IX + .26, FY - .025, z_ + .005), s_)
slab("alu", (-IX - .003, FY - .022, z0 + .02), (-IX, FY + .003, z1 - .02), "X")       # уголок по краю пола
slab("alu", (-IX, FY, z0 + .02), (-IX + .035, FY + .003, z1 - .02), "yx")
screws("zinc", [(-IX + .020, FY + .003, z0 + .08 + .19 * k) for k in range(5)], YV, .006, .002)

# --- Огнетушитель ОП-2 на скобе и аптечка — на перегородке над спинкой, по краям от окна: видны и не мешают
ex, ez, ey = .765, PZ - .058, 1.462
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
ax, ay = -.755, 1.50
mk.soft("vinyl", (ax - .085, ay, PZ - .075), (ax + .085, ay + .19, PZ - .002), .010)
slab("black", (ax - .0855, ay + .128, PZ - .0755), (ax + .0855, ay + .132, PZ - .004), "Z")                   # разъём крышки
for a, b in ((.030, .010), (.010, .030)):
    slab("red", (ax - a, ay + .064 - b, PZ - .0765 - a * .02), (ax + a, ay + .064 + b, PZ - .074), "Z")
slab("steel", (ax - .016, ay + .108, PZ - .081), (ax + .016, ay + .150, PZ - .074), "Z")                      # замок
pipe("black", [(ax - .04, ay + .186, PZ - .038), (ax - .035, ay + .208, PZ - .038), (ax + .035, ay + .208, PZ - .038), (ax + .04, ay + .186, PZ - .038)], .005, 6)

# --- Кожух мотора между сиденьями. Под крышкой — настоящий проём: стенки 8 мм, отбортовка внутрь, резина, на неё ложится крышка
CX, FT, OX = U.COVER_X, U.COVER_TOP - .035, .262   # отбортовка на 5 мм ниже крышки; проём ±262 мм
OZ0, OZ1, SEAL_Y = ZC + .030, U.LID_Z[1] - .030, U.COVER_TOP - .028
for sg in (1, -1):
    mk.loft("felt", [[(sg * CX, .60, z_), (sg * CX, FT, z_), (sg * OX, FT, z_), (sg * OX, FT - .010, z_), (sg * (CX - .008), FT - .010, z_), (sg * (CX - .008), .60, z_)]
                     for z_ in (ZC - .002, OZ1)], bevel=.002 if FULL else 0)
    ins = CX - .008                                # теплоизоляция изнутри: две панели на металле, прижаты шайбами
    zm = (OZ0 + OZ1) / 2
    for za, zb in ((ZC + .012, zm - .012), (zm + .012, OZ1 + .10)):
        grid("steel", [[Vector((sg * ins, y_, z_)) for y_ in (.63, FT - .03)] for z_ in (za, zb)], XV * -sg)
        grid("felt", [[Vector((sg * (ins - (.004 if 0 < i < 3 and 0 < j < 3 else 0)), y_, z_)) for j, y_ in enumerate((.632, .640, FT - .045, FT - .037))]
                      for i, z_ in enumerate((za, za + .008, zb - .008, zb))], XV * -sg)
        screws("zinc", [(sg * (ins - .004), y_, z_) for y_ in (.70, .90) for z_ in (za + .04, zb - .04)], XV * -sg, .012, .0015)
    screws("zinc", [(sg * CX, FT - .022, ZC + .06 + .115 * k) for k in range(6)], XV * sg, .008, .005)       # болты по краю
    for za, zb, s1 in ((OZ0, OZ0 + .09, 1), (OZ1, OZ1 - .09, -1)):                                        # скруглённые углы проёма
        c = [(sg * (OX - .09 + .09 * math.sin(t)), za + s1 * (.09 - .09 * math.cos(t))) for t in (math.pi / 2 * k / (6 if FULL else 3) for k in range((6 if FULL else 3) + 1))]
        o_ = [(sg * OX, za)] + c[::-1]
        poly("felt", [[(x_, FT - .010, z_) for x_, z_ in o_]], -YV)
        grid("felt", [[(x_, y_, z_) for y_ in (FT, FT - .010)] for x_, z_ in c], Vector((-sg, 0, s1)))
slab("felt", (-OX, FT - .010, ZC - .002), (OX, FT, OZ0), "xXz")
slab("felt", (-CX + .02, .62, ZC), (CX - .02, FT - .03, ZC + .005), "z")
loop = rrect(-OX, OX, OZ0, OZ1, .09, .012)
poly("paint", [[(-.279, FT + .0015, ZC), (.279, FT + .0015, ZC), (.279, FT + .0015, OZ1 + .018), (-.279, FT + .0015, OZ1 + .018)],
               [(x_, FT + .0015, z_) for x_, z_ in rrect(-OX, OX, OZ0, OZ1, .09)]], YV)                       # крашеный рант проёма
bead("rubber", [(x_, FT, z_) for x_, z_ in loop], YV, .016, SEAL_Y - FT, True)
# перед крышкой кожух закрыт: лист 10 мм сверху и с боков, спуск к радиатору (верх радиатора 0,90 — под листом)
prof = ((OZ1, FT), (U.LID_Z[1], FT), (1.40, U.COVER_TOP - .01), (1.56, .905), (1.70, .917), (1.95, .917))
mk.loft("felt", [[(-CX, .60, z_), (-CX, y_, z_), (CX, y_, z_), (CX, .60, z_), (CX - .008, .60, z_), (CX - .008, y_ - .010, z_), (-CX + .008, y_ - .010, z_), (-CX + .008, .60, z_)]
                 for z_, y_ in prof], bevel=.006)
parts["Body"].append(mk.done("Interior", label="BODY", fix=False))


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


for sg, dn in ((1, "Door0"), (-1, "Door1")):     # низ (H 890) выше выреза под арку: его верх на H 845;
    c, n = on_side(850, 1110, sg)                # перед (X 450) и верх (H 1330) — до скругления борта к носу, иначе плоская панель выходит наружу
    door_card(dn, c, n, .80, .44, UP * .02 + FWD * -.10, FWD * .25 + UP * .14)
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


# --- Колесо 225/75R16 на стальном диске 6½J×16: снаружи — +x, ось вращения x, начало — центр ступицы.
# Всё дальше 0,220 м от оси — покрышка, всё ближе 0,215 — диск: между ними TireLook.RIM_CUT режет колесо до голого диска.
RT = .3765                                 # радиус по шашкам: 744 / 2 (225/75R16) + неизношенный протектор; физика допускает 0,372…0,377
SEG = 72 if FULL else 48                   # окружность шины: спущенную сплющивает шейдер, на редкой сетке углы
STUD_R = .06985                            # разболтовка 5×139,7 (справочник)
STUD_A = [2 * math.pi * k / 5 for k in range(5)]    # шпилька сверху: углы одинаковы на правых и на развёрнутых левых колёсах
MOUNT = .040                               # вылет ET40: привалочная плоскость диска (подпись к фото диска)


def rap(x, r, a):
    """Точка тела вращения вокруг x: a — угол от верха."""
    return (x, r * math.cos(a), r * math.sin(a))


WUV = {}                                   # номер грани колеса → её развёртка, м: крупные куски вместо сотен лоскутов в 3–4 точки


def mesh(mat, pts, faces, uv=None):
    """Готовые грани; обход — против часовой, если смотреть снаружи. uv — развёртка углов каждой грани."""
    b = len(mk.V)
    if uv:
        g = len(mk.F)
        WUV.update((g + i, (g, q)) for i, q in enumerate(uv))
    mk.V.extend(pts)
    mk.F.extend((tuple(b + i for i in f), mat) for f in faces)


def arcs(prof):
    """Длина профиля от начала до каждой точки."""
    s = [0]
    for p, q in zip(prof, prof[1:]):
        s.append(s[-1] + math.dist(p, q))
    return s


def rev(mat, prof, n, closed=False):
    """Поверхность вращения вокруг x по профилю (x, r). Профиль идёт к +x — видна снаружи, к −x — изнутри."""
    m, s = len(prof), arcs(prof + prof[:1])
    w = 2 * math.pi / n * max(r for _, r in prof) * .85
    at = [(k, i) for k in range(n) for i in range(m if closed else m - 1)]
    mesh(mat, [rap(x, r, 2 * math.pi * k / n) for k in range(n) for x, r in prof],
         [(k * m + i, (k + 1) % n * m + i, (k + 1) % n * m + (i + 1) % m, k * m + (i + 1) % m) for k, i in at],
         [((k * w, s[i]), (k * w + w, s[i]), (k * w + w, s[i + 1]), (k * w, s[i + 1])) for k, i in at])


def unwrap(objs, angle=62, margin=.0015, shape="AABB", weights=None, plain=mk.unwrap):
    """Общая развёртка, но у колеса — своя (WUV), в том же масштабе; потом всё упаковывается заново."""
    plain(objs, angle, margin, shape, weights)
    o = chassis["Wheel"][0]
    if o not in objs:
        return
    lay = o.data.uv_layers.active.data
    def size(p):
        q = [lay[l].uv for l in p.loop_indices]
        return abs(sum(a.x * b.y - b.x * a.y for a, b in zip(q, q[1:] + q[:1]))) / 2
    free = [p for p in o.data.polygons if p.index not in WUV]
    k = math.sqrt(sum(size(p) for p in free) / sum(p.area for p in free))
    step = {g: (i % 24 * .6, i // 24 * .6) for i, g in enumerate(sorted({g for g, _ in WUV.values()}))}       # куски — порознь
    for i, (g, q) in WUV.items():
        for l, (u, v) in zip(o.data.polygons[i].loop_indices, q):
            lay[l].uv = (u * k + step[g][0], v * k + step[g][1])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="ADD", margin=margin, shape_method=shape)
    bpy.ops.object.mode_set(mode="OBJECT")


mk.unwrap = unwrap


# Шина: каркас от борта до борта. Боковина — по фото Камы-219: защитный буртик у обода, кольцевые рёбра, поясок под плечом.
side = [(.0820, .2200), (.0905, .2212), (.0985, .2285), (.1007, .2350), (.0992, .2385), (.1090, .2690), (.1138, .3010), (.1118, .3230),
        (.1055, .3430), (.0940, .3600), (.0400, .3660)]
if FULL:                                   # гуще профиль, рёбрышко над буртиком и поясок под плечом
    side = [(.0820, .2200), (.0905, .2212), (.0985, .2285), (.1008, .2350), (.0992, .2385), (.1012, .2440), (.1026, .2448), (.1030, .2482),
            (.1096, .2710), (.1136, .3010), (.1124, .3075), (.1136, .3090), (.1118, .3230), (.1075, .3390), (.1005, .3530), (.0900, .3620), (.0400, .3660)]
rev("tire", [(-x, r) for x, r in side] + [(0, .3665)] + side[::-1], SEG)
n = SEG // 8                               # донце борта: сегменты-хорды закрывают щель 5 мм между бортом (0,220) и закраиной (0,215)
for sx in (1, -1):
    for k in range(0, SEG, n // 2):
        x_ = sx * (.0815 - (.0006 if k // (n // 2) % 2 else 0))
        f = [rap(x_, .2200, 2 * math.pi * (k + i) / SEG) for i in range(n + 1)]
        mesh("tire", f if sx > 0 else f[::-1], [tuple(range(n + 1))])

# Протектор в духе Камы-219 (фото): пять рядов, косые поперечные канавки, плечевые шашки заходят на боковину; снизу и сверху узор
# одинаков (центральная симметрия). Шаг ≈ 51 мм, канавки 7–8 мм, глубина 10 мм.
PITCH = 2 * math.pi / 46


def slant(x):
    """Сдвиг канавки по окружности на ширине x, м: в середине круто, к плечам почти поперёк."""
    return math.copysign(min(abs(x), .057) * .42 + max(abs(x) - .057, 0) * .12, x)


def block(a0, top, base, cuts):
    """Шашка: top и base — точки (x, r) поперёк ряда, a0 — её начало; стенки наклонные, низ утоплен в каркас. cuts — ламели (доли длины)."""
    st = [(0, 0)] + [(c + d, h) for c in cuts for d, h in ((-.028, 0), (0, .0045), (.028, 0))] + [(1, 0)]
    m, long, sl = len(top), PITCH - .0074 / RT, .0016 / RT
    if top[0][0] > top[-1][0]:             # левый ряд задан зеркально: обход нужен по возрастанию x
        top, base = top[::-1], base[::-1]
    P = [rap(x, r - (h if r > .36 else 0), a0 + slant(x) / RT + long * s) for s, h in st for x, r in top]
    N = len(P)
    P += [rap(x, r, a0 + slant(x) / RT + e) for e in (-sl, long + sl) for x, r in base]
    J = len(st)
    q = [(j * m + i, (j + 1) * m + i, (j + 1) * m + i + 1, j * m + i + 1) for j in range(J - 1) for i in range(m - 1)]
    q += [(N + i, i, i + 1, N + i + 1) for i in range(m - 1)]
    q += [(N + m + i + 1, (J - 1) * m + i + 1, (J - 1) * m + i, N + m + i) for i in range(m - 1)]
    sy, su = arcs(top), RT * long          # развёртка: верх, стенки отогнуты наружу
    U_ = [(s * su, y) for s, _ in st for y in sy] + [(u, y) for u in (-.011, su + .011) for y in sy]
    uv = [[U_[i] for i in f] for f in q]
    for i, y in ((0, -.011), (m - 1, sy[-1] + .011)):                                # продольные стенки; у плеча внешний край сходит на нет
        if abs(top[i][0]) < .1:
            w = [N + i, N + m + i] + [j * m + i for j in reversed(range(J))]
            t = [(0, y), (su, y)] + [U_[c] for c in w[2:]]
            q.append(tuple(w if i == 0 else w[::-1]))
            uv.append(t if i == 0 else t[::-1])
    mesh("tire", P, q, uv)


for k in range(round(2 * math.pi / PITCH)):
    a0 = PITCH * k
    two, one = ((.33, .67), (.5,)) if FULL else ((), ())
    block(a0, [(-.0165, RT - .0002), (.0165, RT - .0002)], [(-.0185, .3645), (.0185, .3645)], one)
    for sx in (1, -1):
        block(a0 + PITCH * .5, [(sx * .0215, RT), (sx * .0535, RT - .0008)], [(sx * .0195, .3645), (sx * .0555, .3635)], two)
        block(a0 + PITCH * sx * .22, [(sx * x, r) for x, r in ([(.0605, RT - .0012), (.0915, .3728), (.1050, .3610), (.1114, .3260)] if FULL else
                                                             [(.0605, RT - .0012), (.0940, .3722), (.1092, .3470), (.1112, .3240)])],
              [(sx * x, r) for x, r in ([(.0585, .3630), (.0890, .3600), (.0975, .3510), (.1090, .3260)] if FULL else
                                        [(.0585, .3630), (.0905, .3590), (.1000, .3470), (.1090, .3240)])], one)

# Обод 6½J×16: закраины до 0,215, посадочные полки ∅406, ручей; лист 3,5 мм, замкнутый профиль — виден с обеих сторон.
out_ = [(-.0935, .2085), (-.0928, .2132), (-.0885, .2150), (-.0845, .2128), (-.0826, .2060), (-.0800, .2032), (-.0560, .2008), (-.0300, .1990),
        (-.0120, .1862), (.0400, .1862), (.0520, .1995), (.0790, .2032), (.0826, .2060), (.0845, .2128), (.0885, .2150), (.0928, .2132), (.0935, .2085)]
in_ = [(.0905, .2085), (.0868, .2095), (.0850, .2030), (.0800, .1995), (.0545, .1962), (.0420, .1826), (-.0135, .1826), (-.0310, .1955),
       (-.0800, .1995), (-.0850, .2030), (-.0868, .2095), (-.0905, .2085)]
if not FULL:                               # potato: без перегибов, которых с двух метров не видно
    out_ = [q for q in out_ if abs(q[0]) not in (.0935, .0826) and q[0] != -.0560]
    in_ = [q for q in in_ if abs(q[0]) not in (.0868,)]
rev("disc", out_ + in_, 48 if FULL else 38, True)

# Диск (фото disc_big): десять окон-трапеций у обода, выпуклое кольцо, вогнутый центр с пятью выштамповками между гайками.
# Ступица в игре не крутится вместе с колесом, поэтому лицевая сторона центра вынесена на 14 мм: неподвижные шпильки
# (до 0,053) остаются за ней при любом угле, а не ходят между гайками.
NUT_X = MOUNT + .014
W0, W1 = math.radians(10.0), math.radians(7.2)      # полуширина окна у обода и у кольца
cols = []                                  # столбцы сетки: (период 36°, доля полуширины окна или None — середина перемычки)
for k in range(10):
    cols += [(k, u) for u in ((-1, -.72, 0, .72, 1, None) if FULL else (-1, -.7, .7, 1, None))]
face = [(.0180, .1835), (.0470, .1832), (.0530, .1800), (.0565, .1740), (.0595, .1655), (.0660, .1400), (.0690, .1290), (.0690, .1190), (.0660, .1090),
        (.0590, .0985), (NUT_X, .0920), (NUT_X, .0870), (NUT_X, .0610), (NUT_X, .0545)]
back = [(MOUNT, .0545), (MOUNT, .0940), (.0480, .1005), (.0600, .1110), (.0650, .1240), (.0622, .1400), (.0558, .1655), (.0490, .1775), (.0140, .1832)]
if not FULL:
    face = [q for q in face if q[1] not in (.1800, .1290, .0920)]
    back = [q for q in back if q[1] != .1110]


def disc_ring(x, r):
    row = []
    for k, u in cols:
        rr, xx = r, x
        w = W0 if r > .150 else W1
        if u is None:
            a = math.pi / 10
        else:
            a = u * (w if .13 < r < .17 else math.radians(8.5))
            if abs(u) == 1:                # скруглённые углы окна
                rr += -.0050 if r == .1655 else .0050 if r == .1400 else 0
        a += k * math.pi / 5
        d = abs((a + math.pi / 5) % (2 * math.pi / 5) - math.pi / 5)               # угол до ближайшей гайки
        if x == NUT_X and .058 < r < .090:                # выштамповка между гайками приподнята на 9 мм
            xx += .0090 * min(1, max(0, (math.degrees(d) - 10) / 9))
        row.append(rap(xx, rr, a))
    return row


def disc_side(prof):
    n, b, uv, sy = len(cols), [], [], arcs(prof)
    P = [disc_ring(*q) for q in prof]
    back = prof[0][1] < .1
    for i in range(len(prof) - 1):
        for j in range(n):
            if {prof[i][1], prof[i + 1][1]} == {.1655, .1400} and cols[j][1] is not None and cols[(j + 1) % n][1] is not None:
                continue                   # окно
            b.append((i * n + j, i * n + (j + 1) % n, (i + 1) * n + (j + 1) % n, (i + 1) * n + j))
            if max(prof[i][1], prof[i + 1][1]) > .176 and min(prof[i][1], prof[i + 1][1]) > .17:              # поясок у обода — лентой
                w = 2 * math.pi * .18 / n
                uv.append([(1 + (j + e) * w, sy[i + d]) for e, d in ((0, 0), (1, 0), (1, 1), (0, 1))])
            else:                          # лицо и изнанка — плоско
                uv.append([(-p[2] if back else p[2], p[1]) for p in (P[c // n][c % n] for c in b[-1])])
    mesh("disc", [p for q in P for p in q], b, uv)


disc_side(face)
disc_side(back)
n = len(cols)
f0, f1, b0, b1 = (disc_ring(*next(q for q in s if q[1] == r)) for s in (face, back) for r in (.1655, .1400))
for k in range(10):                        # стенки окон
    j = [i for i, c in enumerate(cols) if c[0] == k and c[1] is not None]
    fr, bk = [f0[i] for i in j] + [f1[i] for i in reversed(j)], [b0[i] for i in j] + [b1[i] for i in reversed(j)]
    m = len(fr)
    mesh("disc", fr + bk, [(i, (i + 1) % m, m + (i + 1) % m, m + i) for i in range(m)],
         [((i * .018, 0), (i * .018 + .018, 0), (i * .018 + .018, .012), (i * .018, .012)) for i in range(m)])
# Глухие гайки M14 на 22
for a in STUD_A:
    c = Vector(rap(NUT_X, STUD_R, a))
    mk.turned("chrome", c, (1, 0, 0), ((-.001, .0150), (.0035, .0142), (.0035, .0120)), 12 if FULL else 8, 0, False)       # конус-шайба
    mk.turned("chrome", c, (1, 0, 0), ((.0030, .0127), (.0180, .0127), (.0205, .0112)), 6, 0, False)
    mk.turned("chrome", c, (1, 0, 0), ((.0200, .0112), (.0260, .0098), (.0295, .0050)), 12 if FULL else 6, 0)
# Колпак центра (отверстие ∅108,6): вид ступицы с фланцем полуоси, накрывает её с зазором 2,5 мм. Изнутри виден на снятом колесе.
cap = [(.0545, .0595), (.0575, .0590), (.0585, .0548), (.0880, .0540), (.0895, .0560), (.0980, .0560), (.1010, .0535), (.1045, .0515), (.1050, .0240), (.1085, .0220), (.1090, .0001)]
if not FULL:
    cap = [(.0545, .0590), (.0585, .0550), (.0980, .0550), (.1045, .0515), (.1050, .0240), (.1090, .0200), (.1090, .0001)]
rev("cast", cap, 28 if FULL else 20)
rev("cast", [(.1026, .0001), (.1026, .0525), (.0402, .0525), (.0402, .0550)], 14 if FULL else 12)
mk.bolts("steel", [Vector(rap(.1045, .0385, 2 * math.pi * (k + .5) / 6)) for k in range(6)], (1, 0, 0), .0092, .0060)
a = math.pi * .3                           # вентиль: в полке обода между окнами
mk.tube("black", [rap(.0600, .1985, a), rap(.0700, .1925, a), rap(.0880, .1895, a)], [.0065, .0045, .0040], 8 if FULL else 5)
mk.tube("chrome", [rap(.0860, .1897, a), rap(.0960, .1880, a)], .0050, 8 if FULL else 5)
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
    if front:                              # передняя: короткая ступица и муфта отключения с колпаком
        ring("cast", ((.0370, .0535, 1), (.0400, .0500), (.0660, .0495), (.0670, .0470), (.0680, .0470, 1), (.0685, .0500), (.0750, .0500), (.0760, .0330)), S2)
        ring("black", ((.0745, .0350), (.0900, .0345), (.0930, .0310), (.0935, .0200), (.0985, .0185), (.0995, .0150, 1)), 20 if FULL else 12, True)
        bolts("steel", 6, .0755, .0420, .0065, .0055)
        for k in range(18 if FULL else 0):                                             # накатка муфты
            a = 2 * math.pi * k / 18
            t = Vector((0, -math.sin(a), math.cos(a))) * .0022
            p = [at(.0765, .0345, a) - t, at(.0765, .0372, a), at(.0765, .0345, a) + t, at(.0885, .0340, a) - t, at(.0885, .0367, a), at(.0885, .0340, a) + t]
            mesh("black", [tuple(v) for v in p], [(0, 1, 4, 3), (1, 2, 5, 4), (3, 4, 5)])
    else:                                  # задняя: длинный цилиндр, фланец полуоси на шести болтах
        ring("cast", ((.0370, .0535, 1), (.0400, .0500), (.0820, .0495), (.0830, .0475), (.0840, .0475, 1), (.0845, .0498), (.0915, .0498), (.0935, .0480),
                      (.0935, .0240, 1), (.0965, .0210, 1), (.0970, .0060, 1), (.0945, .0050, 1)), S2, True)
        bolts("steel", 6, .0935, .0385, .0085, .0060)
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
RAIL = [(2.0226, .460, .631, .491), (1.900, .460, .631, .491), (1.850, .438, .631, .491), (1.780, .385, .631, .491), (1.735, .360, .631, .491),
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
for z, top, low, w in ((1.9526, .625, .497, .080), (1.70, .585, .497, .070), (-.564, .588, .545, .080), (-1.74, .588, .497, .070), (-2.1174, .588, .497, .080)):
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
mk.tube("steel", bend([(-.300, .420, -.770), (-.312, .425, -.870), (-.349, .588, -1.035), (-.349, .588, -1.385), (-.345, .452, -1.600), (-.350, .448, -1.900),
                       (-.500, .446, -2.130), (-.520, .440, -2.290)], .07), R_, SM)
for q, a in (((-.300, .420, -.236), (0, 0, 1)), ((-.300, .420, -.794), (0, 0, 1)), ((-.2663, .553, .345), (0, 0, 1)), ((-.349, .588, -1.36), (0, 0, 1)), ((-.349, .449, -1.79), (0, 0, 1))):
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
    mk.loft("frame", [[(a, b, z + s) for a, b in ((x - .002, .575), (x - .002, .500), (.535, .4365), (.905, .4365), (.905, .4425), (.541, .4425), (.541, .560), (.535, .575))]
                      for s in (-.018, .018)], bevel=0)
    bar("frame", (.899, .4425, z - .018), (.905, .520, z + .018))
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
    sheet("mastic", [[(x, y0 + (y1 - y0) * (z0 - z) / (z0 - z1) - .009 * r * on, z) for x, r in xs]
                     for z, on in ((z0, 0), (z0 - .012, 0), (z0 - .012 - e, 1), (z1 + .012 + e, 1), (z1 + .012, 0), (z1, 0))], DOWN)


STEP_Z = (U.game(U.DOOR_SIDE["x1"], 0)[2] + .03, U.game(U.DOOR_SIDE["x0"], 0)[2] - .03)     # колодец ступеньки справа
TANK = (-.590, .450)                       # бак слева: над ним пол не виден
YP = FLOOR_LOW - .0015
W_ = IX - .003
BEAMS = [(.545, -W_, W_), (.10, -.64, .54), (-.36, -.64, .54), (-.68, -.64, W_), (-1.52, -.600, .600), (-2.05, -W_, W_)]      # поперечные балки пола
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
    zz = [1.490, 1.55, 1.65, 1.80, 1.93]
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
    """Щека ниши: от выреза арки (радиус 440) до листа ниши, изнутри борта. ext — контур наружной стороны щеки."""
    for pr, out, face in ((prof, 0, -sg), (ext or prof, .006, sg)):
        a, b = [], []
        for dz, y in pr:
            k = min(1.0, (U.ARCH_R / 1000 - .004) / math.hypot(dz, y - U.HUB_Y))
            a.append((sg * (side_in(y) - .001 + out), U.HUB_Y + (y - U.HUB_Y) * k, zc + dz * k))
            b.append((sg * (side_in(y) + out), y, zc + dz))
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
        """Внутренняя стенка: слева обходит аккумулятор (x до 0,575), внизу — рулевой механизм и рессору."""
        if y < .65:
            return .545 if dz > 0 else .455
        return .585 if sg > 0 and -.24 < dz < .04 else .462
    at_ = Vector((sg * .72, U.HUB_Y, U.ZF))
    sheet("mastic", [[(sg * side_in(y), y, U.ZF + dz), (sg * inner(dz, y), y, U.ZF + dz)] for dz, y in prof], lambda c: at_ - c)
    apron(U.ZF, sg, prof, inner)
    # снаружи щека доходит до площадки сиденья и пола: при открытой двери щели не видно
    top_ = U.PLATFORM_Y - .002
    rim(U.ZF, sg, prof, [(dz + .004, y + .012) for dz, y in prof[:5]] + [(U.PLATFORM_Z - U.ZF, .690), (U.PLATFORM_Z - U.ZF, top_), (.05, top_), (-.235, top_), (-.38, top_),
                                                                        (-.478, top_), (-.478, .70), (-.474, .455)])
    rows = []                                                            # порог двери: от пола кабины до низа борта
    for z in (1.522, 1.555, 1.62, 1.70, 1.78, 1.86, 1.93):
        X = U.XF - (z - U.ZF) * 1000
        lo, hi = U.YG + T(U.BOTTOM, X) / 1000 + .012, T(U.CAB_FLOOR, z) + DY - .010
        rows.append([(sg * min(side_in(y), T(U.PLAN, X) / 1000 - .075), y, z) for y in (lo, hi)])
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
    "disc": ((.205, .210, .200), .25, .50, .12, .8, (.12, .10, .08), "green_metal_rust", 1.5),        # эмаль колёсного диска
    "tire": ((.020, .020, .021), .0, .90, .0, .9, (.050, .050, .048), "fabric_leather_02", 3.0),     # покрышка
    "cast": ((.050, .048, .046), .45, .65, .30, .8, (.14, .12, .10), "rusty_metal_sheet", 1.2),      # литьё: барабаны, мосты, кулаки
    "alu": ((.200, .200, .195), .6, .55, .0, .9, (.30, .30, .30), "rusty_metal_sheet", 1.0),         # картеры коробки и раздатки
    "mastic": ((.022, .021, .019), .0, .95, .08, .9, (.05, .045, .04), "fabric_leather_02", 1.5),    # днище под мастикой
    "vinyl": ((.075, .078, .080), .0, .70, .0, .45, (.11, .11, .11), "fabric_leather_02", 3.0),      # обивка салона, серый винил
    "zinc": ((.33, .29, .14), .8, .35, .05, .6, (.38, .36, .32), "rusty_metal_sheet", .5),           # оцинкованный крепёж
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


def outer(o, p):
    """Наружная обшивка: то, что видно снаружи с 2–10 м (борта, крыша, перед и зад). Оси Blender, объекты сдвинуты по x."""
    c, n = p.center + OUT_AT[o.name], p.normal
    return ((abs(c.x) > .83 and n.x * c.x > 0 and abs(n.x) > .6 and c.z > .45) or (c.z > 1.8 and n.z > .5)
            or (c.y < -1.95 and n.y < -.5 and c.z > .5) or (c.y > 2.12 and n.y > .5 and c.z > .6)) and o.name != "Hood"


OUT_AT = {}                      # начало координат частей кузова в осях Blender


def bake(name, objs, size, importance=None):
    """Общая развёртка и запекание. importance: объект → множитель места в атласе. Закрытым граням (внутри стенок,
    под подушками, за обивкой) места достаётся меньше, наружной обшивке — полностью."""
    places = [o.matrix_world.copy() for o in objs]
    OUT_AT.update((o.name, w.translation.copy()) for o, w in zip(objs, places))
    low = {MATS[k].name for k in ("mastic", "frame")}            # днище и рама: их видно редко
    weights = {}
    for o in objs:
        names = [m.name for m in o.data.materials]
        k = (importance or {}).get(o.name, 1.0)
        weights[o.name] = [k * (.42 + .58 * min(1.0, e / .22)) * (.75 if names[p.material_index] in low else 1.0)
                           for e, p in zip(mk.exposure(o), o.data.polygons)]
        o.matrix_world = Matrix.Identity(4)
    mk.unwrap(objs, margin=2.5 / size, shape="CONCAVE", weights=weights)
    nodes = [mk.shade(MATS[q], LOOK[q], IMG, MEAN) for q in LOOK if any(MATS[q].name in o.data.materials for o in objs)]
    maps = mk.bake_maps(nodes, size, name.lower())
    skin(name, maps, objs)
    for o, w in zip(objs, places):
        o.matrix_world = w
    d, used = uv_density(objs, size)
    print("BAKE %s %d: %.1f м2, занято %.0f%% атласа, в среднем %.0f точек на метр" % (name, size, sum(p.area for o in objs for p in o.data.polygons), 100 * used, d))
    if name == "Body":
        print("BAKE наружная обшивка: %.0f точек на метр" % uv_density(objs, size, outer)[0])
    else:
        print("BAKE колесо: %.0f точек на метр" % uv_density([o for o in objs if o.name == "Wheel"], size)[0])


def flat(objs):
    """Без запекания (NOBAKE=1): ровный цвет слотов, чтобы быстро посмотреть форму."""
    for k, m in MATS.items():
        m.use_nodes = True
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        c = LOOK[k][0] if k in LOOK and k not in PLAIN else (.05, .05, .05)
        b.inputs["Base Color"].default_value = (*[min(1, q * 2.2) for q in c], 1)
        b.inputs["Roughness"].default_value = .6


if os.environ.get("NOBAKE"):
    flat(final)
else:
    bake("Body", list(final.values()), SIZE)
    bake("Chassis", [o for o, _ in chassis.values()], SIZE // 2, {"Wheel": 1.5, "Hub_FL": 1.2, "Hub_FR": 1.2})   # колёса видно всегда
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
