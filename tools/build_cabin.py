"""Кабина буханки по фото поздних машин: панель со щитком приборов, магнитолой и клавишами, бардачок,
двухспицевый руль с подрулевыми рычагами, сиденья с узорчатой вставкой, резиновые коврики, рычаги КПП и раздатки, ручник.

    blender -b --factory-startup -P tools/build_cabin.py -- potato   (слабый ПК: текстура 1024)
    blender -b --factory-startup -P tools/build_cabin.py -- full     (2048, нормали и блеск)

Окраска — в зелёный цвет салона. Ткань, пластик, резина и металл запекаются из tools/textures (CC0) в одну текстуру.
Лицевые детали (щиток, магнитола, клавиши, ступица руля) — картинка tools/textures/cabin_face.png, её рисует
tools/make_cabin_face.py; на ней же подсветка.
Объекты в cabin.glb:
  Cabin          всё неподвижное, начало координат — начало машины;
  SteeringWheel  руль, начало координат там же, где у прежнего руля (узел Cab/SteeringColumn в bukhanka.tscn);
  SpeedNeedle    стрелка спидометра в осях щитка: x — вправо от водителя, y — вверх по щитку, z — к водителю.
Корпус панели, педали, козырьки и зеркало — тоже здесь. Всё в прежних осях кабины: в сцене узел Cab опускает её
на U.CAB_DY под кузов из tools/build_body.py. Размеры — DOCS/Салон УАЗ-452.md и DOCS/Кузов УАЗ-452.md.
"""
import bpy, os, sys, math
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = os.path.join(ROOT, "tools", "textures")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
OUT = os.path.join(ROOT, "godot", "vehicle", "model_ultra" if FULL else "model", "cabin.glb")
SIZE = 2048 if FULL else 1024
bpy.ops.wm.read_factory_settings(use_empty=True)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meshkit as mk
from meshkit import V, loft, tube, turned, box, decal, done

# Слот: цвет, металл, шероховатость, ржавчина, грязь, цвет скола, рисунок, повторов рисунка на метр.
# Краска — как на стенках салона (снята с текстуры исходной модели), рисунки — по настоящему размеру образцов Poly Haven,
# кроме вставки сидений: её узор (1,7 см) увеличен почти вдвое, иначе в текстуре 1024 он сливается в ровный серый.
LOOK = {
    "paint": ((.110, .113, .038), .15, .55, .12, .7, (.15, .14, .12), "green_metal_rust", 1.0),
    "black": ((.020, .020, .021), .0, .60, .0, .5, (.055, .055, .055), "fabric_leather_02", 4.0),
    "cloth": ((.024, .024, .026), .0, .95, .0, .45, (.075, .075, .08), "poly_wool_herringbone", 3.7),
    "insert": ((.105, .105, .11), .0, .95, .0, .4, (.16, .16, .16), "quatrefoil_jacquard_fabric", 2.0),
    "rubber": ((.017, .017, .017), .0, .85, .0, 1.0, (.045, .045, .045), "fabric_leather_02", 2.0),
    "zinc": ((.33, .29, .14), .8, .35, .05, .6, (.38, .36, .32), "rusty_metal_sheet", .5),
    "steel": ((.22, .22, .22), .9, .35, .02, .5, (.30, .30, .30), "rusty_metal_sheet", .5),
    "needle": ((.65, .06, .02), .0, .45, .0, .0, (.65, .06, .02), "fabric_leather_02", 4.0),
}
MATS = {k: bpy.data.materials.new("Slot_" + k) for k in LOOK}
FACE = bpy.data.materials.new("CabinFace")
MATS["face"] = FACE
mk.setup(MATS, FULL)

# Картинка лицевых деталей 1024×512: область в пикселях → развёртка
FACE_PX = {
    "speedo": (0, 0, 640, 512), "radio": (640, 0, 1024, 107), "hazard": (640, 128, 704, 192),
    "heat0": (704, 128, 752, 224), "heat1": (752, 128, 800, 224), "heater": (640, 384, 768, 512),
    "badge": (768, 384, 1024, 512),
}
FACE_PX.update({"key%d" % k: (640 + 64 * k, 256, 704 + 64 * k, 352) for k in range(6)})


def face_uv(name):
    x0, y0, x1, y1 = FACE_PX[name]
    u0, u1, v0, v1 = x0 / 1024, x1 / 1024, 1 - y1 / 512, 1 - y0 / 512
    return [(u0, v0), (u1, v0), (u1, v1), (u0, v1)]


def frame(o, x, y, z):
    """Матрица из начала и осей (оси игры)."""
    return Matrix(((x[0], y[0], z[0], o[0]), (x[1], y[1], z[1], o[1]), (x[2], y[2], z[2], o[2]), (0, 0, 0, 1)))


def soft(mat, lo, hi, b):
    """Как mk.soft, но на тонких брусках (тоньше 2,6 b) скругление по толщине меньше: иначе сечения идут внахлёст
    и по краю видна изнанка."""
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    c = min(b, (z1 - z0) / 2.8)
    def ring(z, s):
        a, e, d, h = x0 + s, x1 - s, y0 + s, y1 - s
        return [(a + b, d, z), (e - b, d, z), (e, d + b, z), (e, h - b, z), (e - b, h, z), (a + b, h, z), (a, h - b, z), (a, d + b, z)]
    loft(mat, [ring(z0, c * .8), ring(z0 + c * .6, c * .15), ring(z0 + c * 1.3, 0), ring(z1 - c * 1.3, 0), ring(z1 - c * .6, c * .15), ring(z1, c * .8)])


class On:
    """Всё построенное внутри with переносится матрицей: детали строятся в своих осях."""
    def __init__(self, m):
        self.m = m
    def __enter__(self):
        self.k = len(V)
    def __exit__(self, *a):
        V[self.k:] = [tuple(self.m @ Vector(p)) for p in V[self.k:]]


def plate(name, x0, x1, y0, y1, z):
    """Наклейка в плоскости z, лицом к +z; x растёт влево у водителя, поэтому левый нижний угол — x1."""
    decal("face", [(x1, y0, z), (x0, y0, z), (x0, y1, z), (x1, y1, z)], face_uv(name))


# ------------------------------------------------------------------ Панель приборов
# Лицевая часть панели (замер по исходной модели): на высоте 1,30 м она в 1,600 м от начала машины,
# выше уходит вперёд на 0,30 м на метр и чуть выгнута к водителю (к верху на 19 мм). Новые детали стоят
# на плоской накладке, положенной по этому выгибу. Оси панели: x как у машины, v — вверх по накладке, h — к водителю.
_Y, _Z = Vector((0, .958, .287)), Vector((0, .287, -.958))
DASH = frame(Vector((0, 1.30, 1.600)) + _Z * .0045, (1, 0, 0), (_Y + _Z * .106).normalized(), (_Z - _Y * .106).normalized())
SPEEDO_X, SPEEDO_V = -.015, .085                # центр щитка
SPEEDO_FACE = .030                              # циферблат утоплен в рамку


def shield(inset):
    """Контур щитка: сверху шире, углы скруглены. Как на фото: 185 мм по верху, 180 мм высотой."""
    top, low, h, r = .1085 - inset, .100 - inset, .090 - inset, .022
    pts = []
    for cx, cy, a0 in ((low - r, -h + r, -90), (top - r, h - r, 0), (-top + r, h - r, 90), (-low + r, -h + r, 180)):
        for k in range(5):
            a = math.radians(a0 + 22.5 * k)
            pts.append((SPEEDO_X + cx + r * math.cos(a), SPEEDO_V + cy + r * math.sin(a)))
    return pts


with On(DASH):
    # накладка от бардачка до левой стойки: закрывает следы старых приборов
    soft("paint", (-.476, .004, -.012), (.770, .172, .0), .004)          # до борта: на этой высоте кузов внутри ±0,78
    # щиток: рамка с бортиком, внутри утопленный циферблат
    rings = [(0, -.004), (0, .040), (.008, .046), (.014, .040), (.014, SPEEDO_FACE)]
    loft("black", [[(x, y, h) for x, y in shield(i)] for i, h in rings], caps=False, bevel=0)
    turned("black", (SPEEDO_X, SPEEDO_V, SPEEDO_FACE), (0, 0, 1), ((0, .011), (.006, .010), (.008, .006)), 16, 0)   # колпачок стрелки
    # магнитола в рамке с кнопками подогрева, над ней — аварийка
    soft("black", (.140, .052, -.004), (.400, .136, .010), .006)
    box("black", (.425, .118, -.004), (.455, .148, .012))
    # гнездо прикуривателя с крышкой
    turned("black", (-.190, .090, -.004), (0, 0, 1), ((0, .021), (.008, .021), (.008, .016), (.016, .015), (.019, .011)), 18, .0015)
    # блок клавиш под щитком и регулятор печки под магнитолой: висят под краем панели
    soft("black", (-.125, -.080, -.035), (.115, .004, .012), .006)
    for k in range(6):
        x = .074 - .037 * k                                                     # слева направо от водителя
        box("black", (x + .002, -.066, .010), (x + .035, -.014, .020))
    soft("black", (.225, -.092, -.035), (.335, .004, .012), .006)
    turned("black", (.280, -.045, .012), (0, 0, 1), ((0, .018), (.012, .017), (.022, .013), (.026, .010)), 18, .002)
    box("steel", (.2785, -.034, .0375), (.2815, -.023, .0385))                 # риска на ручке печки
    # бардачок: крышка с выштамповкой и ручкой (на месте прежней крышки)
    soft("paint", (-.770, .006, -.006), (-.482, .158, .008), .006)
    soft("paint", (-.742, .030, .004), (-.510, .134, .013), .008)
    turned("black", (-.626, .128, .012), (0, 0, 1), ((0, .006), (.010, .006), (.012, .013), (.020, .013), (.024, .010)), 16, .002)

# ручка на верхней полке панели, над бардачком
tube("black", [(-.230, 1.476, 1.70), (-.255, 1.512, 1.70), (-.280, 1.518, 1.70), (-.600, 1.518, 1.70), (-.625, 1.512, 1.70), (-.650, 1.476, 1.70)], .011, 12)
for x in (-.230, -.650):
    soft("black", (x - .022, 1.468, 1.675), (x + .022, 1.482, 1.725), .006)

# ------------------------------------------------------------------ Рулевая колонка и подрулевые рычаги
# Ось колонки — как у узла Cab/SteeringColumn: проходит через (0,609; 1,474; 1,439), к водителю — N.
N = Vector((0, .8046, -.5938))                  # ось руля, к водителю
UP = Vector((0, .5938, .8046))                  # «вверх» в плоскости руля
RIGHT = Vector((-1, 0, 0))                      # вправо от водителя
AXIS = Vector((.609, 1.474, 1.439))
HUB = AXIS - N * .0118                          # центр руля на оси, у прежнего руля центр в 0,6095; 1,459; 1,4385
WHEEL_ORIGIN = (.6095, 1.459, 1.4385)           # начало координат меша руля, как у прежнего (на это рассчитан узел Mesh)
COL = frame(HUB, RIGHT, UP, N)                  # оси руля: a — вправо, b — вверх, c — к водителю

with On(COL):
    soft("black", (-.044, -.046, -.300), (.044, .036, -.078), .016)          # кожух колонки
    soft("black", (-.040, -.042, -.090), (.040, .032, -.070), .010)          # торец кожуха у руля
    for s in (-1, 1):                                                         # слева — поворотники, справа — дворники
        tube("black", [(s * .040, -.004, -.110), (s * .095, .004, -.104), (s * .150, .012, -.098)], [.0075, .0065, .0055], 10)
        turned("black", (s * .150, .012, -.098), (s, .15, .1), ((0, .0075), (.030, .0075), (.036, .005)), 10, .001)
    turned("steel", (.044, -.020, -.170), (1, 0, 0), ((0, .013), (.010, .013), (.012, .010)), 16, .001)    # замок зажигания
    box("steel", (.054, -.0245, -.176), (.060, -.0155, -.164))
    box("black", (.060, -.032, -.178), (.068, -.008, -.162))                 # головка ключа

# ------------------------------------------------------------------ Сиденья: высокая спинка, узорчатая вставка
# Как у прежних: подушка над площадкой пола (1,0 м) в x 0,41…0,83, z 0,81…1,32; спинка от 0,86 м назад с наклоном.
CUSH = [(-.250, 0), (.250, 0), (.256, .060), (.250, .108), (.234, .133), (.204, .140), (.175, .126), (.150, .106),
        (.130, .100), (-.130, .100), (-.150, .106), (-.175, .126), (-.204, .140), (-.234, .133), (-.250, .108), (-.256, .060)]
BACK = [(-.250, 0), (.250, 0), (.256, .070), (.246, .128), (.222, .150), (.186, .150), (.160, .126), (.136, .110),
        (-.136, .110), (-.160, .126), (-.186, .150), (-.222, .150), (-.246, .128), (-.256, .070)]
TILT = math.radians(11)


def seat(xc, side):
    """Сиденье с центром xc; side — +1 у водителя (рычаг наклона снаружи, у двери), −1 у пассажира."""
    y0 = 1.075                                                              # низ подушки
    rows = ((.800, .62, .55), (.812, .95, .92), (.840, 1, 1), (1.250, 1, 1), (1.292, .97, .93), (1.312, .80, .62))
    loft("cloth", [[(xc + x * sx, y0 + y * sy, z) for x, y in CUSH] for z, sx, sy in rows], bevel=0)
    soft("insert", (xc - .126, y0 + .094, .870), (xc + .126, y0 + .106, 1.235), .005)
    for s in (-1, 1):                                                       # салазки и ножки
        box("black", (xc + s * .205 - .016, 1.000, .830), (xc + s * .205 + .016, y0 + .004, 1.280), .004)
    soft("black", (xc - .19, 1.040, .86), (xc + .19, y0 + .01, 1.24), .01)
    turned("black", (xc - .05, 1.064, 1.318), (1, 0, 0), ((0, .007), (.10, .007)), 8, 0)    # ручка сдвига
    # спинка: строится стоя у начала координат, потом наклоняется назад
    back = frame((xc, 1.180, .758), (1, 0, 0), (0, math.cos(TILT), -math.sin(TILT)), (0, math.sin(TILT), math.cos(TILT)))
    with On(back):
        rows = ((.000, .96, .70), (.020, 1, 1), (.440, 1, 1), (.500, .94, .97), (.560, .72, .92), (.620, .66, .88),
                (.665, .60, .80), (.688, .44, .55))
        loft("cloth", [[(x * sx, y, z * sz) for x, z in BACK] for y, sx, sz in rows], bevel=0)
        soft("insert", (-.130, .090, .101), (.130, .430, .113), .005)
        soft("insert", (-.105, .512, .085), (.105, .640, .097), .005)       # вставка подголовника
        turned("black", (side * .256, .040, .060), (side, 0, 0), ((0, .028), (.010, .028), (.018, .020)), 16, .002)
        box("black", (side * .262 - .004, -.010, .048), (side * .262 + .004, .052, .072))


seat(.619, 1)
seat(-.616, -1)

# ------------------------------------------------------------------ Коврики: резина с продольными рёбрами
# Пол под ногами (замер): у края площадки 0,843 м, дальше вперёд опускается до 0,787 м.
FLOOR = ((1.405, .843), (1.45, .822), (1.50, .805), (1.60, .795), (1.70, .789), (1.80, .787), (1.88, .787))
for x0, x1 in ((.400, .800), (-.800, -.400)):
    loft("rubber", [[(x0, y + .002, z), (x1, y + .002, z), (x1, y + .010, z), (x0, y + .010, z)] for z, y in FLOOR], bevel=.003)

# ------------------------------------------------------------------ Рычаги: КПП, раздатка, ручник
def lever(base, top, r, ball, boot=.030, rod="zinc"):
    a = Vector(top) - Vector(base)
    tube(rod, [base, top], r, 10)
    turned("black", base, a, ((-.004, boot), (.025, boot * .72), (.050, boot * .36), (.060, r * 1.4)), 14, 0)
    turned("black", Vector(top) + a.normalized() * ball * .25, a,
           [(ball * math.sin(t) * -1.0, ball * math.cos(t) * .98 + .0005) for t in (math.radians(q) for q in (-90, -60, -30, 0, 30, 60, 90))][::-1], 16, 0)


lever((.190, 1.012, 1.530), (.190, 1.300, 1.458), .0065, .023)              # коробка передач
lever((-.088, 1.015, 1.552), (-.084, 1.248, 1.468), .0055, .018, .022)      # раздатка: передний мост
lever((-.176, 1.015, 1.552), (-.170, 1.226, 1.474), .0055, .018, .022)      # раздатка: понижающая
box("black", (.364, .790, 1.600), (.384, .815, 1.660))                      # ручник: основание
loft("black", [[(.367 + q * .016, y + p, z) for q, p in ((0, 0), (1, 0), (1, .022), (0, .022))]
               for y, z in ((.800, 1.630), (.95, 1.575), (1.06, 1.528))], bevel=.002)
tube("black", [(.375, 1.050, 1.532), (.375, 1.100, 1.508), (.375, 1.140, 1.486)], .0145, 14)
turned("steel", (.375, 1.140, 1.486), (0, .44, -.24), ((0, .0075), (.012, .0075)), 10, .001)

# ------------------------------------------------------------------ Панель, педали, козырьки, зеркало
# Корпус панели от лицевой части (накладка выше) до лобового стекла и передка. Кузов — tools/build_body.py:
# всё здесь в прежних осях кабины, в сцене узел Cab опускает её на U.CAB_DY.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uaz452 as U


def half_inner(z, y):
    """Половина ширины кузова изнутри в точке z, y (оси кабины). Над поясом перед отступает назад, и на той же длине кузов уже:
    форма — как у пояса в build_body.ring, минус стенка 66 мм по нормали."""
    def outer(X, H):
        W, c = U.lerp_table(U.SECTION, H) * U.HALF, U.CORNER_FRONT
        t = (X - U.lerp_table(U.FRONT, H) - c["bulge"]) / c["ax"]
        return W - c["as_"] + c["as_"] * math.sqrt(max(0, 1 - (1 - max(0, min(1, t))) ** 2))
    X, H = U.XF - (z - U.ZF) * 1000, (y + U.CAB_DY - U.YG) * 1000
    s = outer(X, H)
    slope = math.hypot((outer(X + 5, H) - outer(X - 5, H)) / 10, (outer(X, H + 5) - outer(X, H - 5)) / 10)
    return (s - 66 * math.sqrt(1 + min(slope, 2) ** 2)) / 1000


def dash_top(z):
    face0, face1 = DASH @ Vector((0, -.150, -.012)), DASH @ Vector((0, .180, -.012))
    if z <= face1.z:
        return face0.y + (face1.y - face0.y) * (z - face0.z) / (face1.z - face0.z)
    return U.lerp_table([(face1.z, face1.y), (1.78, 1.484), (1.86, 1.36), (1.95, 1.16)], z)


z0 = (DASH @ Vector((0, -.150, -.012))).z + .004
rings = []
for z in [z0] + [z0 + (1.95 - z0) * k / 10 for k in range(1, 11)]:
    low = (DASH @ Vector((0, -.150, -.012))).y
    top = max(dash_top(z), low + .004)
    side = [(half_inner(z, y), y, z) for y in (low + (top - low) * k / 4 for k in range(5))]       # бок повторяет изгиб борта
    rings.append([(-w, y, q) for w, y, q in side[:1]] + side + [(-w, y, q) for w, y, q in side[:0:-1]])
loft("paint", rings, bevel=.006)
for x, h in ((.765, .00), (.640, .00)):                                  # сцепление и тормоз: подвесные
    tube("steel", [(x, 1.150, 1.660), (x, 1.030, 1.640), (x, .925, 1.600)], .009, 8)
    soft("rubber", (x - .040, .900, 1.585), (x + .040, .965, 1.610), .006)
tube("steel", [(.470, 1.100, 1.700), (.470, .960, 1.690)], .006, 8)        # газ
soft("rubber", (.445, .820, 1.640), (.495, .960, 1.660), .006)
for sg in (1, -1):                                                       # козырьки над стеклом
    tube("steel", [(sg * .15, 1.935, 1.520), (sg * .625, 1.935, 1.520)], .006, 8)
    soft("black", (.165 if sg > 0 else -.61, 1.770, 1.512), (.61 if sg > 0 else -.165, 1.930, 1.528), .010)
tube("black", [(0, 1.945, 1.53), (0, 1.900, 1.55)], .007, 8)              # салонное зеркало
soft("black", (-.13, 1.840, 1.535), (.13, 1.900, 1.560), .012)
soft("steel", (-.122, 1.846, 1.531), (.122, 1.894, 1.536), .006)


def outward():
    """Оболочки — лицом наружу, по знаку объёма от своей середины: плоские бруски (козырьки, зеркало, подушка водителя,
    крышка бардачка) Blender выворачивал, и в игре вместо лицевой стороны была видна изнанка."""
    root = list(range(len(mk.V)))
    def top(a):
        while root[a] != a:
            root[a] = root[root[a]]
            a = root[a]
        return a
    for f, _ in mk.F:
        for q in f[1:]:
            root[top(q)] = top(f[0])
    pts, vol = {}, {}
    for k, v in enumerate(mk.V):
        pts.setdefault(top(k), []).append(Vector(v))
    mid = {k: sum(p, Vector()) / len(p) for k, p in pts.items()}
    for f, _ in mk.F:
        k = top(f[0])
        p = [Vector(mk.V[q]) - mid[k] for q in f]
        vol[k] = vol.get(k, 0) + sum(p[0].cross(p[i]).dot(p[i + 1]) for i in range(1, len(p) - 1))
    mk.F[:] = [(f[::-1] if vol[top(f[0])] < 0 else f, m) for f, m in mk.F]


outward()
done("Cabin", label="CABIN", fix=False)

# ------------------------------------------------------------------ Руль: две спицы, обод, большая ступица
RIM_R, RIM_T = .200, .0165                      # прежний руль 430 мм по внешнему краю
with On(COL):
    ring = [(RIM_R * math.cos(t), RIM_R * math.sin(t), 0) for t in (2 * math.pi * k / (56 if FULL else 40) for k in range(56 if FULL else 40))]
    sec = []
    for k, p in enumerate(ring):
        c = Vector(p)
        out = c.normalized()
        sec.append([tuple(c + (out * math.cos(t) * 1.0 + Vector((0, 0, 1)) * math.sin(t) * 1.12) * RIM_T)
                    for t in (2 * math.pi * j / 12 for j in range(12))])
    loft("black", sec + [sec[0]], caps=False, bevel=0)
    for s in (-1, 1):                                                         # спицы вниз под 20°, плоские и широкие
        a = math.radians(-20) if s > 0 else math.radians(200)
        d = Vector((math.cos(a), math.sin(a), 0))
        n = Vector((-d.y, d.x, 0))
        rows = []
        for t, w, th, c in ((.060, .062, .020, .010), (.120, .052, .017, .004), (.186, .044, .015, .0)):
            m = d * t + Vector((0, 0, c))
            rows.append([tuple(m + n * w / 2 * q + Vector((0, 0, th / 2 * p))) for q, p in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        loft("black", rows, bevel=.004)

    def hub(inset):
        top, low, h, r = .088 - inset, .072 - inset, .066 - inset, .030 - inset * .5
        pts = []
        for cx, cy, a0 in ((low - r, -h + r - .010, -90), (top - r, h - r, 0), (-top + r, h - r, 90), (-low + r, -h + r - .010, 180)):
            for k in range(5):
                a = math.radians(a0 + 22.5 * k)
                pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        return pts
    loft("black", [[(x, y, c) for x, y in hub(i)] for i, c in ((.016, -.030), (0, -.008), (0, .036), (.006, .050), (.020, .056))], bevel=0)
    turned("black", (0, 0, -.030), (0, 0, -1), ((0, .040), (.040, .028)), 16, 0)
done("SteeringWheel", origin=WHEEL_ORIGIN, label="CABIN")

# ------------------------------------------------------------------ Стрелка спидометра (в осях щитка)
loft("needle", [[(-w, y, .0035), (w, y, .0035), (w, y, .0060), (-w, y, .0060)] for y, w in ((-.014, .0028), (.010, .0022), (.056, .0008))], bevel=0)
done("SpeedNeedle", label="CABIN")
SPEEDO_PIVOT = DASH @ Vector((SPEEDO_X, SPEEDO_V, SPEEDO_FACE))

# ------------------------------------------------------------------ Наклейки: циферблат, магнитола, кнопки
with On(DASH):
    plate("speedo", SPEEDO_X - .0925, SPEEDO_X + .0925, SPEEDO_V - .074, SPEEDO_V + .074, SPEEDO_FACE + .0003)
    plate("radio", .205, .385, .070, .120, .0105)
    plate("heat0", .150, .1725, .070, .116, .0105)
    plate("heat1", .175, .1975, .070, .116, .0105)
    plate("hazard", .425, .455, .118, .148, .0125)
    for k in range(6):
        x = .074 - .037 * k
        plate("key%d" % k, x + .002, x + .035, -.066, -.014, .0205)
    plate("heater", .245, .315, -.080, -.010, .0125)
done("CabinFace", label="CABIN", fix=False)
with On(COL):
    plate("badge", .045, -.045, -.016, .029, .0565)     # в осях руля x уже смотрит вправо, поэтому края переставлены
done("WheelFace", origin=WHEEL_ORIGIN, label="CABIN", fix=False)

# ------------------------------------------------------------------ Запекание и материалы
IMG, MEAN = mk.load_textures(TEX, ("rust_coarse_01", "rusty_metal_04", "rusty_metal_sheet", "green_metal_rust",
                                   "fabric_leather_02", "poly_wool_herringbone", "quatrefoil_jacquard_fabric"))


def pattern(col, h):
    """Вставка сиденья: рисунок жаккарда контрастнее, чем даёт сама картинка."""
    c = h["ramp"](h["lum"], .93, 1.07)                 # у образца узор отличается по яркости всего на несколько процентов
    return h["mix"](c, h["mix"](1.0, col, (.45, .45, .45), "MULTIPLY"), h["mix"](1.0, col, (1.45, 1.45, 1.45), "MULTIPLY"))


def ribs(col, h):
    """Рёбра коврика вдоль машины: тёмные канавки каждые 12 мм."""
    sep = h["node"]("SeparateXYZ")
    sep.id_data.links.new(h["at"], sep.inputs[0])
    groove = h["ramp"](h["calc"]("PINGPONG", h["calc"]("ADD", sep.outputs[0], 2.0), .006), .0012, .0028)
    return h["mix"](groove, h["mix"](1.0, col, (.35, .35, .35), "MULTIPLY"), col)


ob = bpy.data.objects
SKIN = [ob["Cabin"], ob["SteeringWheel"], ob["SpeedNeedle"]]
mk.unwrap(SKIN, margin=.004)                    # поля шире, чем у агрегатов: рядом красная стрелка и чёрный пластик
NODES = [mk.shade(MATS[q], LOOK[q], IMG, MEAN, {"rubber": ribs, "insert": pattern}.get(q)) for q in LOOK]
MAPS = mk.bake_maps(NODES, SIZE, "cabin")
mk.skin("Cabin", MAPS, SKIN)
used = sum(p.area for o in SKIN for p in o.data.polygons)
print("Текстура", SIZE, "поверхность %.2f м2, %.0f точек на метр" % (used, SIZE / math.sqrt(used * 1.35)))

# Лицевые детали: своя картинка, подсветка приборов — свечение той же картинкой
FACE.use_nodes = True
t = FACE.node_tree
b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
im = t.nodes.new("ShaderNodeTexImage")
im.image = bpy.data.images.load(os.path.join(TEX, "cabin_face.png"))
im.image.pack()
t.links.new(im.outputs[0], b.inputs["Base Color"])
t.links.new(im.outputs[0], b.inputs["Emission Color"])
b.inputs["Emission Strength"].default_value = .6
b.inputs["Roughness"].default_value = .35
for decals, into in (("CabinFace", "Cabin"), ("WheelFace", "SteeringWheel")):
    bpy.ops.object.select_all(action="DESELECT")
    ob[decals].select_set(True)
    ob[into].select_set(True)
    bpy.context.view_layer.objects.active = ob[into]
    bpy.ops.object.join()
print("CABIN_PIVOT speedo %.4f %.4f %.4f" % tuple(SPEEDO_PIVOT))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False)
print("SAVED", OUT, os.path.getsize(OUT) // 1024, "KB")
