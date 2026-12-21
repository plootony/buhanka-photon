"""Агрегаты по чертежам: двигатель УМЗ-451М, вентилятор, ремень, радиатор, аккумулятор, бензобак.
    blender -b --factory-startup -P tools/build_units.py -- potato [картинка.png]   (слабый ПК: одна текстура 1024)
    blender -b --factory-startup -P tools/build_units.py -- full   [картинка.png]   (2048, нормали и блеск)
Размеры и источники: DOCS/Агрегаты УАЗ-452.md. Краска, ржавчина и грязь запекаются из tools/textures (CC0) в одну текстуру.
Свои модели: положите в godot/vehicle/model/units.glb объекты с теми же именами (Engine, Fan, Belt, Radiator, Battery,
FuelTank), начало координат как здесь, вперёд по ходу машины — +Z в Godot (−Y в Blender). Затем импорт и extract_model.gd.
"""
import bpy, bmesh, os, sys, math
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = os.path.join(ROOT, "tools", "textures")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
OUT = os.path.join(ROOT, "godot", "vehicle", "model_ultra" if FULL else "model", "units.glb")  # полная — для графики ultra
SIZE = 2048 if FULL else 1024
PICTURE = next((x for x in ARGS if x.endswith(".png")), None)
bpy.ops.wm.read_factory_settings(use_empty=True)
# Слот: цвет, металл, шероховатость, сколько ржавчины, сколько грязи, что видно в сколах, рисунок поверхности.
STEEL = (.16, .15, .14)
LOOK = {
    "iron": ((.050, .047, .044), .6, .60, .55, .9, STEEL, "rusty_metal_sheet"),
    "alu": ((.135, .128, .115), .5, .55, .10, 1.0, (.25, .24, .22), "rusty_metal_sheet"),
    "black": ((.017, .016, .015), .1, .60, .22, .8, (.07, .065, .06), "green_metal_rust"),
    "cover": ((.030, .058, .048), .1, .55, .32, .9, (.11, .07, .045), "green_metal_rust"),
    "copper": ((.055, .036, .022), .4, .65, .0, 1.0, (.13, .075, .04), "rusty_metal_sheet"),
    "red": ((.120, .016, .012), .1, .60, .38, .8, (.10, .06, .04), "green_metal_rust"),
    "lead": ((.120, .118, .115), .6, .60, .0, .9, (.24, .24, .24), "rusty_metal_sheet"),
    "rust": ((.075, .040, .022), .1, .85, 1.0, .7, (.15, .08, .04), "rust_coarse_01"),
    "rubber": ((.016, .015, .014), .0, .85, .0, 1.0, (.035, .032, .028), "green_metal_rust"),
}
MATS = {k: bpy.data.materials.new("Slot_" + k) for k in LOOK}
MATS["belt"] = bpy.data.materials.new("Unit_belt")
MATS["belt"].use_nodes = True
next(n for n in MATS["belt"].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.018, .017, .016, 1)
SLOTS = list(MATS)
V, F = [], []          # вершины в осях игры (x влево, y вверх, z вперёд), грани (индексы, материал)


def loft(mat, rings, caps=True, bevel=.004):
    """Оболочка по одинаковым сечениям. Острые рёбра снимаются фаской bevel."""
    n = len(rings[0])
    bm = bmesh.new()
    vs = [[bm.verts.new(q) for q in r] for r in rings]
    for i in range(len(rings) - 1):
        for k in range(n):
            j = (k + 1) % n
            bm.faces.new((vs[i][k], vs[i][j], vs[i + 1][j], vs[i + 1][k]))
    if caps:
        bm.faces.new(vs[0][::-1])
        bm.faces.new(vs[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if bevel:
        sharp = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0) > math.radians(40)]
        if sharp:
            bmesh.ops.bevel(bm, geom=sharp, offset=bevel, segments=2 if FULL else 1, profile=.6, affect="EDGES", clamp_overlap=True)
    bm.verts.index_update()
    b = len(V)
    V.extend(tuple(v.co) for v in bm.verts)
    F.extend((tuple(b + v.index for v in f.verts), mat) for f in bm.faces)
    bm.free()


def circle(c, axis, r, n):
    a = Vector(axis).normalized()
    u = a.cross(Vector((0, 1, 0)) if abs(a.y) < .9 else Vector((0, 0, 1))).normalized()
    w = a.cross(u)
    return [tuple(Vector(c) + (u * math.cos(t) + w * math.sin(t)) * r) for t in (2 * math.pi * k / n for k in range(n))]


def tube(mat, path, r, n=12, bevel=0):
    """Труба по точкам; r — число или список радиусов."""
    p = [Vector(q) for q in path]
    rs = r if isinstance(r, (list, tuple)) else [r] * len(p)
    rings = []
    for i in range(len(p)):
        d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)])
        if d.length < 1e-6:
            d = p[-1] - p[0]
        rings.append(circle(p[i], d, rs[i], n))
    loft(mat, rings, bevel=bevel)


def turned(mat, c, axis, steps, n=18, bevel=.0025):
    """Тело вращения: steps — (сдвиг вдоль оси, радиус)."""
    a = Vector(axis).normalized()
    loft(mat, [circle(Vector(c) + a * d, a, r, n) for d, r in steps], bevel=bevel)


def bolts(mat, points, axis, r=.0085, h=.008):
    """Шестигранные головки: дно не видно, поэтому его нет."""
    for c in points:
        a = Vector(axis).normalized()
        b = len(V)
        V.extend(circle(c, a, r, 6) + circle(Vector(c) + a * h, a, r * .92, 6))
        F.extend(((b + k, b + (k + 1) % 6, b + 6 + (k + 1) % 6, b + 6 + k), mat) for k in range(6))
        F.append((tuple(range(b + 6, b + 12)), mat))


def box(mat, lo, hi, b=0.0):
    """Брусок; b — фаска по рёбрам вдоль Z."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    pr = [(x0 + b, y0), (x1 - b, y0), (x1, y0 + b), (x1, y1 - b), (x1 - b, y1), (x0 + b, y1), (x0, y1 - b), (x0, y0 + b)] if b \
        else [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
    loft(mat, [[(x, y, z) for x, y in pr] for z in (z0, z1)])


def soft(mat, lo, hi, b):
    """Брусок со скруглением по всем рёбрам."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    def ring(z, s):
        a, c, d, e = x0 + s, x1 - s, y0 + s, y1 - s
        return [(a + b, d, z), (c - b, d, z), (c, d + b, z), (c, e - b, z), (c - b, e, z), (a + b, e, z), (a, e - b, z), (a, d + b, z)]
    loft(mat, [ring(z0, b * .8), ring(z0 + b * .6, b * .15), ring(z0 + b * 1.3, 0), ring(z1 - b * 1.3, 0), ring(z1 - b * .6, b * .15), ring(z1, b * .8)])


def done(name, origin=(0, 0, 0), uv=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x - origin[0], -(z - origin[2]), y - origin[1]) for x, y, z in V], [], [f for f, _ in F])
    used = [s for s in SLOTS if any(m == s for _, m in F)]
    for s in used:
        me.materials.append(MATS[s])
    for p, (_, m) in zip(me.polygons, F):
        p.material_index = used.index(m)
    if uv:
        layer = me.uv_layers.new(name="UVMap")
        for l, q in zip(layer.data, uv):
            l.uv = q
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(50))
    md = o.modifiers.new("n", "WEIGHTED_NORMAL")
    md.keep_sharp = True
    bpy.ops.object.modifier_apply(modifier="n")
    c = [Vector(q) for q in o.bound_box]
    d = o.dimensions
    print("UNIT %-9s %5d tris  ширина %.3f высота %.3f длина %.3f" % (name, sum(len(p.vertices) - 2 for p in me.polygons), d.x, d.z, d.y))
    V.clear()
    F.clear()
    return o


# ------------------------------------------------------------------ Двигатель УМЗ-451М
# Начало отсчёта — ось коленвала на переднем торце блока. По чертежу: блок 509, всего 862, вверх 539, вниз 224.
Z = -.509
prof = [(-.115, .29), (-.115, .13), (-.165, .09), (-.165, .0), (.165, .0), (.165, .09), (.12, .13), (.12, .29)]
loft("alu", [[(x, y, z) for x, y in prof] for z in (Z, 0)])
box("alu", (-.19, -.008, Z), (.19, .008, .0))                                  # фланец картера
for k in range(5):                                                             # рёбра блока справа
    box("alu", (-.128, .10, -.03 - k * .11), (-.10, .285, -.018 - k * .11))
box("alu", (.115, .12, -.42), (.135, .25, -.10), .01)                          # крышка толкателей слева
# поддон: спереди мелкий, сзади глубокий
low = ((0.0, -.06), (-.10, -.075), (-.235, -.13), (-.34, -.214), (-.40, -.224), (-.47, -.215), (Z, -.18))
loft("alu", [[(-.139, 0, z), (.139, 0, z), (.139, y + .03, z), (.11, y, z), (-.11, y, z), (-.139, y + .03, z)] for z, y in low])
# головка и клапанная крышка
box("alu", (-.115, .29, Z), (.115, .385, 0), .008)
box("iron", (-.12, .284, Z), (.12, .291, 0))
pr = [(-.10, .385), (.10, .385), (.10, .45), (.075, .485), (-.075, .485), (-.10, .45)]
loft("cover", [[(x * s, .385 + (y - .385) * t, z) for x, y in pr] for z, s, t in ((Z + .005, .94, .75), (Z + .03, 1, 1), (-.04, 1, 1), (-.01, .94, .75))])
box("cover", (-.112, .383, Z), (.112, .392, -.002))
bolts("iron", [(x, .392, z) for x in (-.106, .106) for z in (-.03, -.18, -.33, -.48)], (0, 1, 0))
bolts("iron", [(s_ * .182, .008, -.03 - k * .09) for s_ in (-1, 1) for k in range(6)], (0, 1, 0))
bolts("iron", [(-.115, .30 + .07 * (k % 2), -.03 - k * .056) for k in range(9)], (-1, 0, 0), .007, .006)
for k in range(4):                                                             # колодцы свечей и отливы слева
    turned("alu", (.108, .333, -.07 - k * .12), (1, .25, 0), ((0, .024), (.012, .021)), 16)
for z in (-.13, -.38):                                                         # заглушки рубашки
    turned("iron", (-.126, .20, z), (-1, 0, 0), ((0, .024), (.013, .024), (.010, .017)), 16)
bolts("iron", [(.135, y, z) for y in (.135, .235) for z in (-.12, -.26, -.40)], (1, 0, 0), .007, .006)
turned("iron", (0, .48, -.075), (0, 1, 0), ((0, .028), (.014, .028)), 16)      # маслозаливная пробка
# картер сцепления 197 мм: сверху скошен, снизу юбка
def bell(z, top, low, w):
    out = []
    for k in range(24):
        a = 2 * math.pi * k / 24
        c, d = math.cos(a), math.sin(a)
        out.append((w * math.copysign(abs(c) ** .75, c), math.copysign(abs(d) ** .85, d) * (top if d > 0 else -low), z))
    return out
loft("alu", [bell(Z, .225, -.17, .19), bell(Z - .05, .22, -.19, .19), bell(Z - .15, .12, -.12, .165), bell(Z - .197, .09, -.065, .15)])
loft("alu", [bell(Z + .002, .236, -.18, .20), bell(Z - .014, .236, -.18, .20)])     # фланец картера
bolts("iron", [q for k, q in enumerate(bell(Z + .002, .224, -.168, .19)) if k % 3 == 1], (0, 0, 1))
for s_ in (-1, 1):                                                             # рёбра на картере
    for y in (-.02, .06):
        loft("alu", [[(s_ * (.175 if z < -.6 else .195), y - .004, z), (s_ * .14, y - .004, z), (s_ * .14, y + .004, z), (s_ * (.175 if z < -.6 else .195), y + .004, z)] for z in (Z - .01, Z - .13)], bevel=0)
# перед: крышка распределительных шестерён, помпа, генератор, шкивы (плоскость ремня +0,088)
B = .088
loft("alu", [[(-.11, -.055, z), (.11, -.055, z), (.12, .05, z), (.09, .19, z), (.04, .22, z), (-.04, .22, z), (-.09, .19, z), (-.12, .05, z)] for z in (0, .035)])
bolts("iron", [(x, y, .035) for x, y in ((-.10, -.04), (.10, -.04), (-.105, .05), (.105, .05), (-.08, .18), (.08, .18))], (0, 0, 1))
PUMP, CRANK, GEN = (0, .255, .072), (0, 0, .068), (-.14, .196, .045)
def pulley(c, r, z=B, mat="iron"):
    turned(mat, (c[0], c[1], z), (0, 0, 1), ((-.014, r + .005), (-.006, r - .006), (.006, r - .006), (.014, r + .005)), 24)
turned("iron", (0, 0, .03), (0, 0, 1), ((0, .045), (.045, .045)), 16)
pulley(CRANK, CRANK[2])
turned("iron", (0, 0, B + .014), (0, 0, 1), ((0, .03), (.026, .022)), 12)       # храповик
turned("alu", (0, .255, 0), (0, 0, 1), ((0, .062), (.04, .058), (.055, .03), (.075, .03)), 20)
turned("iron", (0, .255, .07), (0, 0, 1), ((0, .02), (.086, .02)), 12)          # вал помпы, конец +0,156
tube("alu", [(-.03, .23, .03), (-.10, .17, .05), (-.12, .10, .05)], .022)      # подвод воды снизу
turned("alu", (GEN[0], GEN[1], -.075), (0, 0, 1), ((0, .045), (.012, .062), (.135, .062), (.148, .045)), 20)
turned("iron", (GEN[0], GEN[1], -.03), (0, 0, 1), ((0, .064), (.055, .064)), 20)
for k in range(10):                                                            # окна генератора
    t = k * math.pi / 5
    turned("rubber", (GEN[0] + .038 * math.cos(t), GEN[1] + .038 * math.sin(t), -.076), (0, 0, 1), ((0, .007), (.004, .007)), 6, 0)
for k in range(12):                                                            # крыльчатка
    t = k * math.pi / 6
    c_, s_ = math.cos(t), math.sin(t)
    loft("iron", [[(GEN[0] + q * c_ - h * s_, GEN[1] + q * s_ + h * c_, z) for q, h in ((.02, -.0015), (.058, -.0015), (.058, .0015), (.02, .0015))] for z in (.073, .080)], bevel=0)
pulley(GEN, GEN[2])
box("iron", (-.15, .10, .0), (-.08, .15, .03))
tube("iron", [(-.10, .29, .03), (-.15, .275, .035), (-.19, .235, .035)], .008, 4)
# термостат и верхний патрубок: 174 мм вправо от оси
turned("alu", (-.05, .30, .035), (0, 1, 0), ((0, .035), (.09, .035)), 16)
tube("alu", [(-.05, .385, .045), (-.08, .44, .055), (-.13, .475, .065), (-.174, .485, .065)], [.036, .03, .024, .021], 16)
tube("rubber", [(-.105, .462, .0615), (-.13, .475, .065), (-.176, .486, .065)], [.027, .0255, .0255], 16)
for q, d in (((-.112, .466, .0625), (-.8, .45, .1)), ((-.152, .4805, .065), (-1, .23, 0))):
    turned("iron", q, d, ((0, .0285), (.008, .0285)), 16, 0)
# справа: выпускной коллектор «пауком», впускная труба, карбюратор 539 мм над осью
for z in (-.04, -.18, -.33, -.469):
    tube("rust", [(-.112, .335, z), (-.155, .325, z), (-.165, .29, z + (-.255 - z) * .45), (-.168, .225, -.255)], [.024, .023, .024, .027])
tube("rust", [(-.168, .245, -.255), (-.17, .19, -.265), (-.178, .15, -.275)], [.032, .03, .03])
box("rust", (-.225, .135, -.32), (-.135, .15, -.23))
bolts("iron", [(x, .15, z) for x in (-.217, -.143) for z in (-.312, -.238)], (0, 1, 0))
for z in (-.04, -.18, -.33, -.469):                                            # фланцы коллектора
    box("rust", (-.128, .305, z - .036), (-.114, .365, z + .036))
soft("alu", (-.175, .355, -.41), (-.105, .40, -.09), .014)
box("alu", (-.18, .395, -.28), (-.10, .41, -.195))
turned("alu", (-.14, .41, -.238), (0, 1, 0), ((0, .036), (.035, .036), (.038, .046), (.082, .046), (.09, .034), (.105, .034), (.107, .038), (.129, .038)), 20)
box("alu", (-.18, .435, -.30), (-.11, .485, -.24), .008)
tube("iron", [(-.12, .40, -.30), (-.09, .41, -.36), (.02, .50, -.40), (.10, .47, -.44)], .005, 4)
# справа внизу: масляный фильтр, 284 мм от оси
turned("alu", (-.15, .072, -.185), (-1, 0, 0), ((0, .035), (.03, .035)), 16)
turned("iron", (-.18, .072, -.185), (-1, 0, 0), ((0, .05), (.09, .05), (.104, .038)), 20)
# слева: свечи с проводами, трамблёр, бензонасос, стартер, щуп
D = (.16, .235, -.27)
turned("iron", (.13, .10, -.27), (.25, 1, 0), ((0, .018), (.08, .018), (.082, .034), (.125, .034)), 16)
turned("black", (D[0], D[1] - .012, D[2]), (.25, 1, 0), ((0, .036), (.03, .034), (.045, .018)), 16)
for k, z in enumerate((-.07, -.19, -.31, -.43)):
    turned("black", (.112, .335, z), (1, .25, 0), ((0, .012), (.05, .009)), 6)
    tube("black", [(.158, .347, z), (.19, .35 + .01 * k, z + (D[2] - z) * .35), (.175, .30, D[2] + (z - D[2]) * .15), (D[0] + .008, D[1] + .028, D[2])], .0045, 4)
turned("alu", (.15, .09, -.13), (.3, 1, 0), ((0, .03), (.03, .038), (.05, .038), (.065, .026), (.095, .024), (.10, .012)), 16)
turned("black", (.205, .062, -.51), (0, 0, 1), ((0, .05), (.17, .05), (.18, .035), (.20, .035)), 16)
turned("iron", (.185, .135, -.50), (0, 0, 1), ((0, .025), (.10, .025)), 12)
tube("iron", [(.165, .02, -.36), (.20, .10, -.38), (.21, .18, -.385)], .005, 4)
for s in (-1, 1):                                                             # опоры, 119 мм от торца
    box("cover", (min(s * .16, s * .235), .012, -.165), (max(s * .16, s * .235), .03, -.075))
    box("cover", (min(s * .16, s * .172), .012, -.155), (max(s * .16, s * .172), .085, -.085))
CENTER = (0, (.539 - .224) / 2, (.156 + Z - .197) / 2)
done("Engine", CENTER)

# Вентилятор с шкивом помпы — отдельно, чтобы крутился. Начало координат на оси помпы в плоскости ремня.
turned("iron", (0, 0, 0), (0, 0, 1), ((-.014, .077), (-.006, .066), (.006, .066), (.014, .077)), 24)
turned("red", (0, 0, .014), (0, 0, 1), ((0, .045), (.058, .045)), 16)
for k in range(6):                                                             # лопасти
    a = k * math.pi / 3
    u, w = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
    rings = []
    for r, half, tw in ((.035, .02, .012), (.09, .034, .014), (.18, .04, .010)):
        a1, a2 = u * r - w * half, u * r + w * half
        rings.append([tuple(a1 + Vector((0, 0, .062 - tw))), tuple(a2 + Vector((0, 0, .062 + tw))), tuple(a2 + Vector((0, 0, .065 + tw))), tuple(a1 + Vector((0, 0, .065 - tw)))])
    loft("red", rings)
done("Fan")

# Ремень: выпуклая оболочка трёх шкивов. U — метры вдоль ремня, по ним шейдер гонит рисунок.
pts = []
for x, y, r in (PUMP, CRANK, GEN):
    pts += [(x + r * math.cos(a * math.pi / 12), y + r * math.sin(a * math.pi / 12)) for a in range(24)]
pts = sorted(set((round(x, 6), round(y, 6)) for x, y in pts))
def half(seq):
    h = []
    for p in seq:
        while len(h) > 1 and (h[-1][0] - h[-2][0]) * (p[1] - h[-2][1]) - (h[-1][1] - h[-2][1]) * (p[0] - h[-2][0]) <= 1e-9:
            h.pop()
        h.append(p)
    return h[:-1]
hull = half(pts) + half(pts[::-1])
n, run, uv = len(hull), [0.0], []
for k in range(n):
    run.append(run[-1] + math.dist(hull[k], hull[(k + 1) % n]))
print("Длина ремня по шкивам %.0f мм (настоящий 1030)" % (run[-1] * 1000))
for grow, w in ((-.004, .0045), (.005, .0065)):
    for s in (-1, 1):
        for k, (x, y) in enumerate(hull):
            a, b = hull[k - 1], hull[(k + 1) % n]
            d = math.dist(a, b)
            V.append((x + (b[1] - a[1]) / d * grow, y - (b[0] - a[0]) / d * grow, B + s * w))
for k in range(n):
    j = (k + 1) % n
    for p, q, v in ((0, 1, .1), (3, 2, .9), (2, 0, .5), (1, 3, .5)):
        F.append(((p * n + k, p * n + j, q * n + j, q * n + k), "belt"))
        uv += [(run[k], v), (run[k + 1], v), (run[k + 1], v), (run[k], v)]
BELT = (-.06, .13, B)
done("Belt", BELT, uv)

# ------------------------------------------------------------------ Радиатор 571×566×136, сердцевина 516×357
box("copper", (-.258, -.160, -.028), (.258, .197, .028))
top = [(-.262, .197), (.262, .197), (.262, .218), (.21, .258), (-.21, .258), (-.262, .218)]
loft("black", [[(x, y, z) for x, y in top] for z in (-.034, .034)])
bot = [(-.262, -.160), (-.262, -.20), (-.235, -.216), (-.13, -.216), (-.07, -.187), (.07, -.187), (.13, -.216), (.235, -.216), (.262, -.20), (.262, -.160)]
loft("black", [[(x, y, z) for x, y in bot] for z in (-.034, .034)])
for s in (-1, 1):
    box("black", (min(s * .256, s * .270), -.165, -.034), (max(s * .256, s * .270), .20, .034))
    for y in (-.09, .03, .15):
        box("black", (min(s * .270, s * .2855), y - .015, -.012), (max(s * .270, s * .2855), y + .015, .012))
    box("black", (s * .11 - .027, -.283, -.025), (s * .11 + .027, -.195, .025), .008)
turned("black", (0, .25, 0), (0, 1, 0), ((0, .024), (.018, .024)), 16)
turned("lead", (0, .266, 0), (0, 1, 0), ((0, .032), (.012, .032), (.017, .022)), 16)
tube("black", [(-.145, .228, -.03), (-.145, .228, -.102)], .019, 16)           # верхний патрубок 38
tube("black", [(.215, -.188, -.03), (.215, -.188, -.102)], .022, 16)           # нижний 44
turned("lead", (.215, -.188, .03), (0, 0, 1), ((0, .012), (.012, .012)), 6)
done("Radiator")

# ------------------------------------------------------------------ Аккумулятор 6СТ-60: 242×175×190, длинной стороной вдоль машины
box("rubber", (-.082, -.095, -.116), (.082, .045, .116))
box("rubber", (-.0875, .035, -.121), (.0875, .062, .121))
box("rubber", (-.0875, -.095, -.121), (.0875, -.083, .121))
for k in range(5):
    for s in (-1, 1):
        box("rubber", (min(s * .080, s * .0865), -.085, -.0815 + k * .04), (max(s * .080, s * .0865), .037, -.0755 + k * .04))
for k in range(6):
    z = -.10 + k * .04
    turned("lead", (0, .06, z), (0, 1, 0), ((0, .013), (.012, .013), (.016, .008)), 12)
for k in range(5):                                                             # свинцовые перемычки
    x = .048 if k % 2 else -.048
    soft("lead", (x - .013, .058, -.096 + k * .04), (x + .013, .073, -.064 + k * .04), .005)
for z, m in ((-.10, "red"), (.10, "lead")):
    turned("lead", (.055, .06, z), (0, 1, 0), ((0, .011), (.035, .009)), 12)
    turned(m, (.055, .068, z), (0, 1, 0), ((0, .016), (.012, .016)), 12)
done("Battery")

# ------------------------------------------------------------------ Бензобак 56 л: 1025×340×165
soft("black", (-.158, -.0825, -.50), (.158, .0825, .50), .035)
loft("black", [[(x * s, y, z * s2) for x, z in ((-.17, -.48), (-.14, -.5125), (.14, -.5125), (.17, -.48), (.17, .48), (.14, .5125), (-.14, .5125), (-.17, .48))]
               for y, s, s2 in ((-.004, 1, 1), (.004, 1, 1))])                 # сварной шов
for x in (-.085, 0, .085):                                                     # выштамповки
    for z0, z1 in ((-.27, -.03), (.12, .27)) if x == 0 else ((-.27, .27),):
        soft("black", (x - .014, .06, z0), (x + .014, .0865, z1), .008)
bolts("iron", [(.032 * math.cos(k * 1.257), .09, .05 + .032 * math.sin(k * 1.257)) for k in range(5)], (0, 1, 0), .005, .004)
for z in (-.30, .30):
    box("iron", (-.162, -.0855, z - .02), (.162, .0855, z + .02), .03)
turned("iron", (0, .076, .05), (0, 1, 0), ((0, .04), (.014, .04)), 16)         # датчик уровня
tube("black", [(.10, .045, -.12), (.15, .055, -.12), (.185, .056, -.12)], .024, 16)
tube("iron", [(.180, .055, -.12), (.200, .055, -.12)], .028, 16)
done("FuelTank")

# ------------------------------------------------------------------ Краска, ржавчина и грязь: запекание в одну текстуру
import numpy as np
IMG, MEAN = {}, {}
for q in ("rust_coarse_01", "rusty_metal_04", "rusty_metal_sheet", "green_metal_rust"):
    im = IMG[q] = bpy.data.images.load(os.path.join(TEX, q + ".jpg"))
    px = np.empty(len(im.pixels), np.float32)
    im.pixels.foreach_get(px)
    px = px.reshape(-1, 4)[:, :3]
    lin = np.where(px > .04045, ((px + .055) / 1.055) ** 2.4, px / 12.92)
    MEAN[q] = float(lin.mean(0) @ (.2126, .7152, .0722))


def shade(slot):
    """Узлы слота. Возвращает выходы: цвет, упаковка (затенение, шероховатость, металл), нормаль."""
    color, metal, rough, rust, dirt, bare, pic = LOOK[slot]
    m = MATS[slot]
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    L = t.links.new
    def node(kind, **kw):
        n = t.nodes.new("ShaderNode" + kind)
        for k, v in kw.items():
            setattr(n, k, v)
        return n
    def put(sock, v):
        if hasattr(v, "is_output"):
            L(v, sock)
        else:
            sock.default_value = (*v, 1) if isinstance(v, tuple) and len(v) == 3 and sock.type == "RGBA" else v
    def calc(op, a, b=0.0, c=0.0):
        n = node("Math", operation=op)
        for k, v in enumerate((a, b, c)):
            put(n.inputs[k], v)
        return n.outputs[0]
    def ramp(v, a, b):
        n = node("MapRange", interpolation_type="SMOOTHSTEP")
        for k, q in enumerate((v, a, b, 0.0, 1.0)):
            put(n.inputs[k], q)
        return n.outputs[0]
    def mix(f, a, b, how="MIX"):
        n = node("Mix", data_type="RGBA", blend_type=how)
        put(n.inputs[0], f); put(n.inputs[6], a); put(n.inputs[7], b)
        return n.outputs[2]
    at = node("TexCoord").outputs["Object"]
    def tex(q, scale, shift=0.0):
        mp = node("Mapping")
        L(at, mp.inputs[0])
        mp.inputs["Scale"].default_value = (scale,) * 3
        mp.inputs["Location"].default_value = (shift, shift * 1.7, shift * .6)
        n = node("TexImage", image=IMG[q], projection="BOX", projection_blend=.25)
        L(mp.outputs[0], n.inputs[0])
        return n.outputs[0]
    def noise(scale, detail=4.0):
        n = node("TexNoise")
        L(at, n.inputs["Vector"])
        n.inputs["Scale"].default_value = scale
        n.inputs["Detail"].default_value = detail
        return n.outputs[0]
    ao = node("AmbientOcclusion", samples=8 if FULL else 16)
    ao.inputs["Distance"].default_value = .07
    ao = ao.outputs["AO"]
    # ребро: насколько скруглённая нормаль отличается от настоящей
    bev = node("Bevel", samples=4 if FULL else 8)
    bev.inputs["Radius"].default_value = .006
    dot = node("VectorMath", operation="DOT_PRODUCT")
    L(bev.outputs[0], dot.inputs[0]); L(node("NewGeometry").outputs["True Normal"], dot.inputs[1])
    edge = ramp(calc("SUBTRACT", 1.0, dot.outputs["Value"]), .005, .10)
    fine, big = noise(90.0), noise(9.0)
    bw = node("RGBToBW")
    L(tex(pic, 2.2), bw.inputs[0])
    lum = calc("DIVIDE", bw.outputs[0], MEAN[pic])
    col = mix(1.0, color, calc("ADD", calc("MULTIPLY", lum, .8), .2), "MULTIPLY")
    if slot == "copper":                                       # трубки и пластины сердцевины
        sep = node("SeparateXYZ")
        L(at, sep.inputs[0])
        bar = calc("PINGPONG", calc("ADD", sep.outputs[0], 1.0), .0075)
        col = mix(ramp(bar, .0022, .0036), (.012, .010, .008), col)
        fin = calc("PINGPONG", calc("ADD", sep.outputs[2], 1.0), .003)
        col = mix(ramp(fin, .0004, .0016), mix(1.0, col, (.45, .45, .45), "MULTIPLY"), col)
    rusty = mix(1.0, tex("rust_coarse_01", 2.5), (.75, .72, .70), "MULTIPLY")
    flake = node("SeparateColor")
    L(tex("rusty_metal_04", 1.7, .3), flake.inputs[0])
    spots = calc("MULTIPLY", ramp(flake.outputs[2], .22, .08), ramp(big, .62 - .30 * rust, .74 - .30 * rust))
    spots = calc("MULTIPLY", spots, 1.0 if rust > 0 else 0.0)
    if slot == "rust":
        col = mix(.8, col, rusty)
        spots = calc("MULTIPLY", spots, .5)
    col = mix(spots, col, rusty)
    worn = calc("MULTIPLY", edge, ramp(fine, .42, .62))
    col = mix(calc("MULTIPLY", worn, .85), col, mix(.55 if rust > .15 else 0.0, bare, rusty))
    # масло и пыль: в углах и пятнами
    corner = ramp(calc("ADD", ao, calc("MULTIPLY", calc("SUBTRACT", fine, .5), .35)), .92, .45)
    film = calc("MULTIPLY", ramp(big, .42, .72), .45)
    grime = calc("MULTIPLY", calc("MAXIMUM", corner, film), dirt * .85)
    col = mix(grime, col, mix(ramp(fine, .35, .65), (.012, .0085, .006), (.040, .028, .018)))
    col = mix(1.0, col, calc("ADD", calc("MULTIPLY", ao, .65), .35), "MULTIPLY")
    r_ = calc("ADD", rough, calc("ADD", calc("MULTIPLY", spots, .3), calc("MULTIPLY", grime, .25)), 0.0)
    me_ = calc("MULTIPLY", metal, calc("SUBTRACT", 1.0, calc("MAXIMUM", spots, grime)))
    orm = node("CombineColor")
    L(ao, orm.inputs[0]); L(calc("MINIMUM", r_, 1.0), orm.inputs[1]); L(me_, orm.inputs[2])
    bump = node("Bump")
    bump.inputs["Strength"].default_value = .25
    bump.inputs["Distance"].default_value = .002
    L(calc("SUBTRACT", lum, spots), bump.inputs["Height"]); L(bev.outputs[0], bump.inputs["Normal"])
    em, bsdf, out = node("Emission"), node("BsdfDiffuse"), node("OutputMaterial")
    L(bump.outputs[0], bsdf.inputs["Normal"])
    goal = node("TexImage")
    t.nodes.active = goal
    return dict(tree=t, em=em, bsdf=bsdf, out=out, goal=goal, col=col, orm=orm.outputs[0])


SKIN = [bpy.data.objects[q] for q in ("Engine", "Fan", "Radiator", "Battery", "FuelTank")]
bpy.ops.object.select_all(action="DESELECT")
for k, o in enumerate(SKIN):
    o.location.x = 3.0 * k                                      # врозь, чтобы не затеняли друг друга
    o.select_set(True)
bpy.context.view_layer.objects.active = SKIN[0]
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(62), island_margin=.0, area_weight=.3, scale_to_bounds=False)
bpy.ops.uv.select_all(action="SELECT")
bpy.ops.uv.average_islands_scale()
bpy.ops.uv.pack_islands(rotate=True, margin_method="ADD", margin=.0015, shape_method="AABB")
bpy.ops.object.mode_set(mode="OBJECT")
NODES = [shade(q) for q in LOOK]
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 8 if FULL else 16
sc.cycles.use_denoising = False
sc.render.bake.margin = 6
def bake(name, what):
    im = bpy.data.images.new(name, SIZE, SIZE)
    if what != "col":
        im.colorspace_settings.name = "Non-Color"
    for n in NODES:
        n["goal"].image = im
        if what == "nor":
            n["tree"].links.new(n["bsdf"].outputs[0], n["out"].inputs[0])
        else:
            n["tree"].links.new(n[what], n["em"].inputs[0])
            n["tree"].links.new(n["em"].outputs[0], n["out"].inputs[0])
    bpy.ops.object.bake(type="NORMAL" if what == "nor" else "EMIT")
    im.pack()
    return im
MAPS = {"col": bake("units_color", "col")}
if FULL:
    MAPS.update(orm=bake("units_orm", "orm"), nor=bake("units_normal", "nor"))
SKINMAT = bpy.data.materials.new("Units")
SKINMAT.use_nodes = True
t = SKINMAT.node_tree
b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
b.inputs["Roughness"].default_value = .8
def image(im):
    n = t.nodes.new("ShaderNodeTexImage")
    n.image = im
    return n.outputs[0]
t.links.new(image(MAPS["col"]), b.inputs["Base Color"])
if FULL:
    sp, nm = t.nodes.new("ShaderNodeSeparateColor"), t.nodes.new("ShaderNodeNormalMap")
    t.links.new(image(MAPS["orm"]), sp.inputs[0])
    t.links.new(sp.outputs[1], b.inputs["Roughness"]); t.links.new(sp.outputs[2], b.inputs["Metallic"])
    t.links.new(image(MAPS["nor"]), nm.inputs["Color"]); t.links.new(nm.outputs[0], b.inputs["Normal"])
for o in SKIN:
    o.location.x = 0
    o.data.materials.clear()
    o.data.materials.append(SKINMAT)
    for p in o.data.polygons:
        p.material_index = 0
used = sum(p.area for o in SKIN for p in o.data.polygons)
print("Текстура", SIZE, "поверхность %.2f м2" % used)

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False)

# Картинка всех деталей для проверки
if PICTURE:
    sc = bpy.context.scene
    ob = bpy.data.objects
    ob["Fan"].location = (0, -(B - CENTER[2]), .255 - CENTER[1])
    ob["Belt"].location = (BELT[0], -(B - CENTER[2]), BELT[1] - CENTER[1])
    def copy(names, at, turn):
        for q in names:
            c = ob[q].copy()
            sc.collection.objects.link(c)
            c.matrix_world = Matrix.Translation(at) @ Matrix.Rotation(turn, 4, "Z") @ ob[q].matrix_basis
    E3 = ("Engine", "Fan", "Belt")
    copy(E3, (-1.6, 0, 1.0), math.pi / 2); copy(E3, (0, 0, 1.0), -math.pi / 2); copy(E3, (1.3, 0, 1.0), 0); copy(E3, (2.6, 0, 1.0), .6)
    copy(("Radiator",), (-1.6, 0, 0), math.pi + .35); copy(("Battery",), (-.6, -.3, 0), 1.0); copy(("FuelTank",), (.6, 0, 0), 1.1); copy(("Belt",), (1.6, 0, -.05), .3); copy(E3, (2.6, 0, -.05), 2.5)
    for q in ("Engine", "Fan", "Belt", "Radiator", "Battery", "FuelTank"):
        ob[q].hide_render = True
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.type = "ORTHO"; cam.data.ortho_scale = 5.4
    cam.location = (.5, -6, 2.0); cam.rotation_euler = (math.radians(76), 0, 0)
    sc.cycles.samples = 24
    sc.view_settings.view_transform = "Standard"
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN")); sc.collection.objects.link(sun)
    sun.data.energy = 4.0; sun.rotation_euler = (math.radians(50), 0, math.radians(-30))
    sc.render.resolution_x, sc.render.resolution_y = 1900, 850
    sc.world = bpy.data.worlds.new("W")
    sc.world.use_nodes = True
    next(n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND").inputs[0].default_value = (.6, .62, .65, 1)
    sc.render.filepath = PICTURE
    bpy.ops.render.render(write_still=True)
