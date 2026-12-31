"""Агрегаты по чертежам: двигатель УМЗ-451М, вентилятор, ремень, радиатор, аккумулятор, бензобак, диск сцепления.
    blender -b --factory-startup -P tools/build_units.py -- potato [картинка.png]   (слабый ПК: одна текстура 1024)
    blender -b --factory-startup -P tools/build_units.py -- full   [картинка.png]   (2048, нормали и блеск)
Размеры и источники: DOCS/Агрегаты УАЗ-452.md. Краска, ржавчина и грязь запекаются из tools/textures (CC0) в одну текстуру.
Свои модели: положите в godot/vehicle/model/units.glb объекты с теми же именами (Engine, Fan, Belt, Radiator, Battery,
FuelTank, Clutch), начало координат как здесь, вперёд по ходу машины — +Z в Godot (−Y в Blender). Затем импорт и extract_model.gd.
"""
import bpy, os, sys, math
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
    "plastic": ((.080, .082, .085), .0, .45, .0, .18, (.12, .12, .125), "rusty_metal_sheet"),       # корпус аккумулятора: серый (13.jpg)
    "bright": ((.42, .42, .40), .8, .35, .0, .2, (.5, .5, .48), "rusty_metal_sheet"),
    "label": ((.58, .58, .55), .0, .5, .0, .1, (.58, .58, .55), "rusty_metal_sheet"),
    "orange": ((.62, .17, .02), .0, .5, .0, .1, (.62, .17, .02), "rusty_metal_sheet"),
}
MATS = {k: bpy.data.materials.new("Slot_" + k) for k in LOOK}
MATS["belt"] = bpy.data.materials.new("Unit_belt")
MATS["belt"].use_nodes = True
next(n for n in MATS["belt"].node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (.018, .017, .016, 1)
for q, color, metal, rough in (("steel", (.20, .19, .18), .35, .5), ("lining", (.105, .076, .052), 0, .85), ("spring", (.07, .085, .115), .3, .45)):
    m = MATS["clutch_" + q] = bpy.data.materials.new("Unit_clutch_" + q)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED").inputs
    b["Base Color"].default_value, b["Metallic"].default_value, b["Roughness"].default_value = (*color, 1), metal, rough
SLOTS = list(MATS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meshkit as mk
import wear
from meshkit import V, F, loft, tube, turned, bolts, box, soft, done
mk.setup(MATS, FULL)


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
    box("black", (s * .11 - .027, -.222, -.025), (s * .11 + .027, -.195, .025), .008)
turned("black", (0, .25, 0), (0, 1, 0), ((0, .024), (.018, .024)), 16)
turned("lead", (0, .266, 0), (0, 1, 0), ((0, .032), (.012, .032), (.017, .022)), 16)
tube("black", [(-.145, .228, -.03), (-.145, .228, -.102)], .019, 16)           # верхний патрубок 38
tube("black", [(.215, -.188, -.03), (.215, -.188, -.102)], .022, 16)           # нижний 44
turned("lead", (.215, -.188, .03), (0, 0, 1), ((0, .012), (.012, .012)), 6)
done("Radiator")

# ------------------------------------------------------------------ Аккумулятор 6СТ-60: 242×175×190, клеммы вдоль стороны x > 0
# Серый пластиковый корпус (13.jpg): книзу уже, крышка с отбортовкой и шестью пробками, наклейка, прижим за бурт у дна.
def tub(y, dx, dz, r=.008):
    """Скруглённый прямоугольник на высоте y: полуширины dx и dz."""
    n = 4 if FULL else 2
    return [(sx * (dx - r) + r * math.cos(a), y, sz * (dz - r) + r * math.sin(a))
            for sx, sz, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)) for a in (math.radians(a0 + 90 * k / n) for k in range(n + 1))]
loft("plastic", [tub(-.095, .082, .1145), tub(-.080, .082, .1145), tub(-.079, .0775, .110), tub(.038, .081, .1145)], bevel=.001 if FULL else 0)
loft("plastic", [tub(.030, .0855, .119), tub(.044, .0855, .119), tub(.046, .0835, .117), tub(.064, .0825, .116), tub(.070, .078, .1115)], bevel=.001 if FULL else 0)   # крышка
loft("plastic", [tub(.069, .034, .106, .006), tub(.0735, .032, .104, .006)], bevel=0)                          # площадка пробок
for k in range(6):
    z = -.0875 + k * .035
    turned("plastic", (0, .0725, z), (0, 1, 0), ((0, .0135), (.0025, .0135), (.0035, .0115), (.0022, .0105)), 20 if FULL else 8, 0)
    for a, b in ((.007, .0014), (.0014, .007)):                                # крестовой шлиц
        box("rubber", (-a, .0745, z - b), (a, .0757, z + b))
for k in range(7 if FULL else 0):                                                             # рёбра по бокам
    for s in (-1, 1):
        box("plastic", (min(s * .078, s * .0835), -.076, -.0915 + k * .030), (max(s * .078, s * .0835), .028, -.0885 + k * .030))
box("label", (-.071, .0700, -.050), (-.037, .0708, .012))
box("orange", (-.071, .0702, -.050), (-.037, .0711, -.034))
for k, w in enumerate((.040, .034, .022)):                                     # строчки на наклейке, без марок
    box("rubber", (-.045 - .008 * k, .0705, .008 - w), (-.0435 - .008 * k, .0712, .008))
for z, m in ((-.10, "bright"), (.10, "red")):                                   # клеммы: минус у борта, плюс ближе к проходу
    loft("plastic", [tub(q, .013, .013, .004) for q in (.066, .074)], bevel=0)
    V[-len(tub(0, .1, .1)) * 2:] = [(x + .055, y, w + z) for x, y, w in V[-len(tub(0, .1, .1)) * 2:]]
    turned("lead", (.055, .072, z), (0, 1, 0), ((0, .0095), (.018, .0085)), 14)
    turned(m, (.055, .073, z), (0, 1, 0), ((0, .0125), (.003, .0125)), 14)
for s in (-1, 1):                                                              # прижим: планка поперёк крышки и шпильки до дна
    tube("bright", [(s * .092, -.088, .078), (s * .092, .078, .078)], .003, 8)
    turned("bright", (s * .092, .076, .078), (0, 1, 0), ((0, .007), (.006, .007)), 6)
box("black", (-.098, .0705, .068), (.098, .0755, .088))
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
IMG, MEAN = mk.load_textures(TEX, ("rust_coarse_01", "rusty_metal_04", "rusty_metal_sheet", "green_metal_rust"))


def copper(col, h):
    """Трубки и пластины сердцевины радиатора."""
    sep = h["node"]("SeparateXYZ")
    sep.id_data.links.new(h["at"], sep.inputs[0])
    calc, ramp, mix = h["calc"], h["ramp"], h["mix"]
    bar = calc("PINGPONG", calc("ADD", sep.outputs[0], 1.0), .0075)
    col = mix(ramp(bar, .0022, .0036), (.012, .010, .008), col)
    fin = calc("PINGPONG", calc("ADD", sep.outputs[2], 1.0), .003)
    return mix(ramp(fin, .0004, .0016), mix(1.0, col, (.45, .45, .45), "MULTIPLY"), col)


SKIN = [bpy.data.objects[q] for q in ("Engine", "Fan", "Radiator", "Battery", "FuelTank")]
KINDS = wear.slots(SKIN, MATS)
mk.unwrap(SKIN)
NODES = [mk.shade(MATS[q], LOOK[q], IMG, MEAN, copper if q == "copper" else None) for q in LOOK]
MAPS = mk.bake_maps(NODES, SIZE, "units")
mk.skin("Units", MAPS, SKIN)
used = sum(p.area for o in SKIN for p in o.data.polygons)
print("Текстура", SIZE, "поверхность %.2f м2" % used)

wear.make(SKIN, KINDS, SIZE, SKIN[0].data.uv_layers[0].name, os.path.join(os.path.dirname(OUT), "wear_units.png"), SKIN)      # маска износа, развёртка та же

# ------------------------------------------------------------------ Диск сцепления 225×150, ось — Z
# Без общей текстуры и только после запекания: иначе он затенил бы двигатель и весь атлас стал бы другим.
def ring(mat, r0, r1, z0, z1, n, bevel=0):
    turned(mat, (0, 0, 0), (0, 0, 1), ((z0, r0), (z0, r1), (z1, r1), (z1, r0), (z0, r0)), n, bevel, caps=False)
def around(r, n, shift=0.0):
    return [(r * math.cos(a), r * math.sin(a), a) for a in ((k + shift) * 2 * math.pi / n for k in range(n))]
N = 64 if FULL else 28
ring("clutch_steel", .030, .1115, -.0009, .0009, N)
for s in (-1, 1):
    if FULL:                                                                   # накладка с канавками
        for _, _, a in around(1, 16):
            arc = [a + math.radians(.7 + 21.1 * k / 4) for k in range(5)]
            loft("clutch_lining", [[(q * math.cos(t), q * math.sin(t), s * z) for q, z in ((.075, .0009), (.1125, .0009), (.1125, .0045), (.075, .0045))] for t in arc], bevel=0)
    else:
        ring("clutch_lining", .075, .1125, *sorted((s * .0009, s * .0045)), N)
    for q in (.085, .102) if FULL else ():                                     # заклёпки утоплены в накладку
        bolts("clutch_steel", [(x, y, s * .0042) for x, y, _ in around(q, 16, .5)], (0, 0, s), .0028, .0005)
    ring("clutch_steel", .018, .062, *sorted((s * .0045, s * .0065)), N, .0005)  # пластины гасителя
    bolts("clutch_steel", [(x, y, s * .0065) for x, y, _ in around(.040, 6)], (0, 0, s), .005, .002)
ring("clutch_steel", .0145, .022, -.020, .024, 32 if FULL else 16, .001)       # ступица
if FULL:                                                                       # шлицы
    for x, y, a in around(.0140, 10):
        c_, s_ = math.cos(a), math.sin(a)
        loft("clutch_steel", [[(x + q * c_ - h * s_, y + q * s_ + h * c_, z) for q, h in ((-.0018, -.0015), (.001, -.002), (.001, .002), (-.0018, .0015))] for z in (-.019, .023)], bevel=0)
for x, y, a in around(.047, 6, .5):                                            # пружины в окнах
    u = Vector((-math.sin(a), math.cos(a), 0))
    c = Vector((x, y, 0))
    if FULL:
        o = Vector((math.cos(a), math.sin(a), 0))
        coil = [c + u * (.026 * (k / 40 - .5)) + (o * math.cos(k * .942) + Vector((0, 0, math.sin(k * .942)))) * .0078 for k in range(41)]
        tube("clutch_spring", coil, .0016, 5)
    else:
        turned("clutch_spring", c - u * .013, u, ((0, .0088), (.026, .0088)), 8, 0)
done("Clutch", smooth=35)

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
    copy(("Clutch",), (1.6, 0, -.5), .5)
    for q in ("Engine", "Fan", "Belt", "Radiator", "Battery", "FuelTank", "Clutch"):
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
