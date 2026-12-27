"""Кабина буханки по фото поздних машин: здесь — панель со щитком приборов, магнитолой и клавишами, бардачок.
Руль, колонка, сиденья, рычаги, педали, коврики, козырьки, зеркало и поручень — tools/cabin_trim.py, отсюда он вызывается.

    blender -b --factory-startup -P tools/build_cabin.py -- potato   (слабый ПК: текстура 2048)
    blender -b --factory-startup -P tools/build_cabin.py -- full     (4096, нормали и блеск)

Окраска — в зелёный цвет салона. Ткань, пластик, резина и металл запекаются из tools/textures (CC0) в одну текстуру.
Лицевые детали (щиток, приборы, магнитола, клавиши) — картинка tools/textures/cabin_face.png, её рисует
tools/make_cabin_face.py, где что лежит — tools/face_map.py; она же светится, как подсветка.
Объекты в cabin.glb:
  Cabin          всё неподвижное, начало координат — начало машины;
  SteeringWheel  руль, начало координат там же, где у прежнего руля (узел Cab/SteeringColumn в bukhanka.tscn);
  Visor0/Visor1  козырьки водителя и пассажира, опущенные; начало координат — на штанге, вокруг неё их и поднимают;
  SpeedNeedle    стрелка спидометра в осях щитка: x — вправо от водителя, y — вверх по щитку, z — к водителю;
  FuelLamp, TempLamp, OilLamp, BatteryLamp, EngineLamp, ParkLamp, BrakeLamp, SideLamp  горящие лампы щитка в осях щитка:
                 накладки поверх погашенных значков, их включает dash_lamps.gd.
Зелёный экран щитка — квадрат в сцене (Cab/SpeedGauge/Screen), здесь под него только рамка.
Всё в прежних осях кабины: в сцене узел Cab опускает её
на U.CAB_DY под кузов из tools/build_body.py. Размеры — DOCS/Салон УАЗ-452.md и DOCS/Кузов УАЗ-452.md.
"""
import bpy, os, sys, math
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = os.path.join(ROOT, "tools", "textures")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
FULL = "full" in ARGS
OUT = os.path.join(ROOT, "godot", "vehicle", "model_ultra" if FULL else "model", "cabin.glb")
SIZE = 4096 if FULL else 2048
bpy.ops.wm.read_factory_settings(use_empty=True)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import meshkit as mk
import face_map as FM
import uaz452 as U
from meshkit import V, loft, tube, turned, box, decal, done

# Слот: цвет, металл, шероховатость, ржавчина, грязь, цвет скола, рисунок, повторов рисунка на метр.
# Краска — чистая зелёная эмаль, цвет снят с 7.webp; рисунки — по настоящему размеру образцов Poly Haven,
# кроме вставки сидений: её узор (1,7 см) увеличен почти вдвое, иначе в текстуре 1024 он сливается в ровный серый.
LOOK = {
    "paint": ((.072, .092, .022), .0, .24, .0, .0, (.072, .092, .022), "fabric_leather_02", .0),
    "black": ((.020, .020, .021), .0, .60, .0, .5, (.055, .055, .055), "fabric_leather_02", 4.0),
    "cloth": ((.024, .024, .026), .0, .95, .0, .45, (.075, .075, .08), "poly_wool_herringbone", 3.7),
    "insert": ((.105, .105, .11), .0, .95, .0, .4, (.16, .16, .16), "quatrefoil_jacquard_fabric", 2.0),
    "rubber": ((.017, .017, .017), .0, .85, .0, 1.0, (.045, .045, .045), "fabric_leather_02", 2.0),
    "zinc": ((.33, .29, .14), .8, .35, .05, .6, (.38, .36, .32), "rusty_metal_sheet", .5),
    "steel": ((.22, .22, .22), .9, .35, .02, .5, (.30, .30, .30), "rusty_metal_sheet", .5),
    # панель и всё под ней: пластик с зерном, чёрная эмаль печки, гладкая резина, мутный бачок, медь, хомуты, провода, винил щитка передка
    "plastic": ((.026, .025, .024), .0, .46 if FULL else .62, .0, .0, (.026, .025, .024), "fabric_leather_02", .0),
    "gloss": ((.006, .006, .007), .0, .16, .0, .0, (.006, .006, .007), "fabric_leather_02", .0),
    "hose": ((.010, .010, .011), .0, .55, .0, .0, (.016, .016, .016), "fabric_leather_02", .0),
    "tank": ((.19, .20, .195), .0, .45, .0, .1, (.19, .20, .195), "fabric_leather_02", .0),
    "copper": ((.36, .13, .055), .85, .32, .0, .1, (.40, .16, .07), "rusty_metal_sheet", .5),
    "bright": ((.55, .55, .54) if FULL else (.24, .24, .24), .95, .24, .0, .0, (.60, .60, .60) if FULL else (.24, .24, .24), "rusty_metal_sheet", .5),
    "yellow": ((.60, .40, .02), .0, .45, .0, .0, (.60, .40, .02), "fabric_leather_02", .0),
    "red": ((.45, .015, .010), .0, .45, .0, .0, (.45, .015, .010), "fabric_leather_02", .0),
    "teal": ((.015, .16, .14), .0, .35, .0, .0, (.015, .16, .14), "fabric_leather_02", .0),        # кольцо прикуривателя
    "vinyl": ((.016, .017, .018), .0, .50, .0, .1, (.022, .022, .022), "fabric_leather_02", 2.5),
}
MATS = {k: bpy.data.materials.new("Slot_" + k) for k in LOOK}
FACE = bpy.data.materials.new("CabinFace")
MATS["face"] = FACE
ICON = bpy.data.materials.new("CabinIcon")                  # та же картинка с прозрачным фоном: значки клавиш и горящие лампы
MATS["icon"] = ICON
MATS["needle"] = bpy.data.materials.new("CabinNeedle")        # стрелка светится сама, ей текстура не нужна
mk.setup(MATS, FULL)
import cabin_trim as trim                       # руль, колонка, сиденья, рычаги, педали, коврики, козырьки, зеркало, поручень
trim.setup(FULL, TEX)

def face_uv(name):
    x0, y0, x1, y1 = (q / FM.SIZE for q in FM.FACE_PX[name])
    return [(x0, 1 - y1), (x1, 1 - y1), (x1, 1 - y0), (x0, 1 - y0)]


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


def plate(name, x0, x1, y0, y1, z, mat="face"):
    """Наклейка в плоскости z, лицом к +z; x растёт влево у водителя, поэтому левый нижний угол — x1."""
    decal(mat, [(x1, y0, z), (x0, y0, z), (x0, y1, z), (x1, y1, z)], face_uv(name))


def sign(name, x, y, z, size):
    """Значок клавиши: прозрачный фон, поэтому лежит прямо на пластике."""
    plate(name, x - size / 2, x + size / 2, y - size / 2, y + size / 2, z, "icon")


# ------------------------------------------------------------------ Панель приборов
# Замер по 9.jpg и 7.webp: масштаб по магнитоле 1DIN (188 мм) и ширине кабины. Блок от аварийки до прикуривателя
# увеличен на 10 % против фото, чтобы щиток читался с места водителя; пропорции внутри блока — как на фото.
# Оси панели: x как у машины, v — вверх по лицевой части от её нижнего края, h — к водителю.
_A = math.radians(9)                            # лицевая часть откинута верхом от водителя
DASH = frame((0, 1.283, 1.578), (1, 0, 0), (0, math.cos(_A), math.sin(_A)), (0, math.sin(_A), -math.cos(_A)))
SPEEDO = (0, .0755, .0030)                      # ось стрелки на шкале
FACE_TOP = .152                                 # высота лицевой части до губы
RADIO = (.131, .417, .009, .096)                # выштампованное углубление магнитолы: x от, до; v от, до
GLOVE = (-.757, -.488, -.030, .1455)            # проём бардачка: снизу до самого края
SEAM = .0070 if FULL else .0095                 # конец перехода к накладке у стойки; на редкой сетке резкий переход чернеет
LIGHTER = (-.156, .038)
HAZARD = (.393, .128)


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def rr_dist(x, y, x0, x1, y0, y1, r):
    """Расстояние до прямоугольника со скруглёнными углами: внутри — меньше нуля."""
    a, b = abs(x - (x0 + x1) / 2) - (x1 - x0) / 2 + r, abs(y - (y0 + y1) / 2) - (y1 - y0) / 2 + r
    return math.hypot(max(a, 0), max(b, 0)) + min(max(a, b), 0) - r


def half_inner(z, y, wall=66):
    """Половина ширины кузова изнутри в точке z, y (оси кабины). Над поясом перед отступает назад, и на той же длине кузов уже:
    форма — uaz452.half_outer, та же, что у оболочки, минус стенка по нормали."""
    outer = U.half_outer
    X, H = U.XF - (z - U.ZF) * 1000, (y + U.CAB_DY - U.YG) * 1000
    s = outer(X, H)
    slope = math.hypot((outer(X + 5, H) - outer(X - 5, H)) / 10, (outer(X, H + 5) - outer(X, H - 5)) / 10)
    return (s - wall * math.sqrt(1 + min(slope, 2) ** 2)) / 1000


def nose(x, y, wall):
    """z передней стенки кузова на отступе wall мм от наружной поверхности."""
    H = (y + U.CAB_DY - U.YG) * 1000
    z = U.game(U.lerp_table(U.FRONT, H) + U.front_bow(abs(x) * 1000 / (U.lerp_table(U.SECTION, H) * U.HALF), H) + wall, 0)[2]
    if half_inner(z, y, wall) < abs(x):                         # дальше от середины — скругление угла
        lo, hi = 1.20, z
        for _ in range(18):
            z = (lo + hi) / 2
            lo, hi = (z, hi) if half_inner(z, y, wall) > abs(x) else (lo, z)
    return z


def smooth_path(path, step):
    """Точки ломаной — плавной кривой Катмулла — Рома с шагом step."""
    p = [Vector(q) for q in path]
    p = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
    out = []
    for a, b, c, d in zip(p, p[1:], p[2:], p[3:]):
        n = max(1, round((c - b).length / step))
        for t in (k / n for k in range(n)):
            out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return out + [p[-2]]


RIB = 4 if FULL else 2                         # точек на ребро гофра


def cable(mat, path, r, n=8, step=.02, ribs=None):
    """Провод, трубка или шланг по плавной кривой, без перекрута. ribs — глубина гофра: каждые RIB точек — ребро."""
    p = smooth_path(path, step)
    u, rings = None, []
    for i, c in enumerate(p):
        d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
        if u is None:
            u = d.orthogonal()
        u = (u - d * u.dot(d)).normalized()
        w, q = d.cross(u), r - (ribs if ribs and i % RIB >= RIB / 2 else 0)
        rings.append([tuple(c + (u * math.cos(t) + w * math.sin(t)) * q) for t in (2 * math.pi * k / n for k in range(n))])
    loft(mat, rings, bevel=0)


def P(full, potato):
    return full if FULL else potato


def bolt(mat, c, axis, r=.0055, h=.004):
    turned(mat, c, axis, ((0, r), (h * .6, r), (h, r * .6)), 10 if FULL else 6, 0)


def marks(lo, hi, step, dense, fine, reach=.011):
    """Деления сетки: шаг step, а у каждого края из dense — fine на расстоянии reach."""
    q = [lo + (hi - lo) * k / max(1, round((hi - lo) / step)) for k in range(round((hi - lo) / step) + 1)]
    for e in dense:
        n = round(reach / fine)
        q = [t for t in q if abs(t - e) > reach + fine * .6] + [e + fine * k for k in range(-n, n + 1)]
    q = sorted(t for t in q if lo <= t <= hi)
    return [t for k, t in enumerate(q) if k == 0 or t - q[k - 1] > fine * .45]


def dent(x, v):
    """Штамповка лицевой части: насколько она утоплена в точке."""
    d = .0100 * smooth(.0045, -.0055, rr_dist(x, v, *RADIO, .013))
    d = max(d, .0140 * smooth(.0008, -.0008, rr_dist(x, v, *GLOVE, .001)))
    d = max(d, .0022 * smooth(.034, .027, math.hypot(x - LIGHTER[0], v - LIGHTER[1])))
    d = max(d, .0030 * smooth(.004, -.002, rr_dist(x, v, HAZARD[0] - .021, HAZARD[0] + .021, HAZARD[1] - .021, HAZARD[1] + .021, .007)))
    d -= .0025 * smooth(GLOVE[0] - .0055, GLOVE[0] - SEAM, x)               # концевая накладка у стойки чуть выше (10.jpg)
    return d


def bow(x, v):
    """Выпуклость лицевой части у бардачка (10.jpg)."""
    return .006 * math.sin(math.pi * max(0, min(1, v / FACE_TOP))) * smooth(.20, .45, -x)


def flare(x, y):
    """Книзу концы панели шире — вслед за бортом; у полки ширина прежняя."""
    if abs(x) <= .770:
        return x
    low = (DASH @ Vector((0, FACE_TOP, 0))).y - y                            # насколько точка ниже полки
    end = DASH_END + max(0, min(.030, half_inner(1.578, y, 58) - DASH_END)) * smooth(0, .030, low)
    return math.copysign(.770 + (abs(x) - .770) * (end - .770) / (DASH_END - .770), x)


def body_section(x, vs):
    """Сечение корпуса панели: полка от стекла, губа, лицевая часть, отогнутый низ — и то же с изнанки."""
    lift = .009 * smooth(.20, .44, x)                                       # у водителя губа чуть выше (9.jpg)
    e = min(.0446, max(0, abs(x) - (DASH_END - .0413)))
    back = .045 - math.sqrt(.045 ** 2 - e * e)                              # концы закруглены к стойкам
    def at(v, h):
        q = DASH @ Vector((x, v, h - back))
        return (q.y, q.z)
    top = FACE_TOP + lift
    # губа: посередине полка перетекает в лицевую часть мягким перегибом, к водителю и к бардачку проявляется валик
    w = max(smooth(.18, .42, x), smooth(-.30, -.50, x))
    r, p = .020 - .0095 * w, .0008 + .0087 * w                                # радиус и выступ валика
    a0, a1 = math.radians(67), -math.acos(1 - p / r)
    m = 8 if FULL else 4
    lip = [at(top + .0005 + r * (math.sin(a) - math.sin(a1)), p - r + r * math.cos(a)) for a in (a0 + (a1 - a0) * k / m for k in range(m + 1))]
    y1, z1 = lip[0]
    y2 = 1.499 - .020 * smooth(.45, DASH_END, abs(x))
    z2 = max(z1 + .004, nose(x, y2, 40))
    n = 14 if FULL else 7
    shelf = [(y1 + (y2 - y1) * (1 - (1 - t) ** 1.7), z1 + (z2 - z1) * t) for t in (1 - k / n for k in range(n))]
    edge = dent(x, 0)
    face = [at(v if v < FACE_TOP - .001 else top, bow(x, v) - dent(x, v)) for v in vs[::-1]]
    low = [at(.007 - .007 * math.sin(math.radians(a)), -.007 + .007 * math.cos(math.radians(a)) - edge) for a in ((30, 60, 90) if FULL else (45, 90))]
    low.append(at(0, -.026 - edge))
    out = shelf + lip + face + low
    inner = []                                                              # изнанка — на 4 мм внутрь по нормали
    for k, (y, z) in enumerate(out):
        a, b = out[max(k - 1, 0)], out[min(k + 1, len(out) - 1)]
        ty, tz = b[0] - a[0], b[1] - a[1]
        q = math.hypot(ty, tz) or 1
        inner.append((y + tz / q * .004, z - ty / q * .004))
    if not FULL:                                                            # изнанку почти не видно: пять точек, за самой глубокой штамповкой
        inner = [inner[0], inner[n // 2], inner[n], at(.140, -.0185), at(.012, -.0185), inner[-1]]
    return [(flare(x, y), y, z) for y, z in out + inner[::-1]]


DASH_END = half_inner((DASH @ Vector((0, .15, 0))).z, (DASH @ Vector((0, .15, 0))).y, 58)
_f = .0015 if FULL else .0035
_vs = marks(.007, FACE_TOP, .010 if FULL else .020, (RADIO[2], RADIO[3], HAZARD[1] - .021, GLOVE[3]) if FULL else (RADIO[2], RADIO[3], GLOVE[3]), _f, .009)
_e = [DASH_END - q for q in ((0, .003, .007, .012, .018, .025, .033, .042, .052, .064, .078, .094) if FULL else (0, .005, .013, .024, .040, .060, .085))]
_xs = [-q for q in _e] + _e[::-1] + marks(-DASH_END + (.106 if FULL else .11), DASH_END - (.106 if FULL else .11), .012 if FULL else .030, (RADIO[0], RADIO[1], GLOVE[0], GLOVE[1], LIGHTER[0] - .030, LIGHTER[0] + .030, HAZARD[0] - .021), _f, .009)
_k = [GLOVE[0] + q for q in (-SEAM, -.0055, -.0012, 0, .0012)]               # кромка проёма и шов концевой накладки
_xs = sorted([x for x in set(_xs) if all(abs(x - q) > _f * .45 for q in _k)] + _k)
loft("paint", [body_section(x, _vs) for x in _xs], bevel=0)


def on_shelf(x, share):
    """Точка полки (share: 0 — у губы, 1 — у стекла) и нормаль."""
    s = body_section(x, [.01, FACE_TOP])
    n = 14 if FULL else 7
    k = min(n - 1, max(1, round((1 - share) * n)))
    a, b = Vector(s[k - 1]), Vector(s[k + 1])
    d = (b - a).normalized()
    return Vector(s[k]), Vector((0, -d.z, d.y)) if d.z < 0 else Vector((0, d.z, -d.y))


def stadium(hx, hy, r, n):
    """Прямоугольник со скруглёнными углами вокруг нуля."""
    return [(cx + r * math.cos(math.radians(a0 + 90 * k / n)), cy + r * math.sin(math.radians(a0 + 90 * k / n)))
            for cx, cy, a0 in ((hx - r, -hy + r, -90), (hx - r, hy - r, 0), (-hx + r, hy - r, 90), (-hx + r, -hy + r, 180)) for k in range(n + 1)]


def slab_rr(mat, x, y, hx, hy, r, levels, n=0):
    """Накладка со скруглёнными углами: levels — (отступ внутрь, высота)."""
    n = n or (6 if FULL else 3)
    loft(mat, [[(x + a, y + b, h) for a, b in stadium(hx - i, hy - i, max(r - i, .0004), n)] for i, h in levels], bevel=0)


# дефлекторы обдува стекла: козырёк-желобок, открытый к стеклу, внутри два винта
for xc in (.470, -.440):
    p, up = on_shelf(xc, .60)
    m = frame(p, (-1, 0, 0), up, Vector((-1, 0, 0)).cross(up))              # x вдоль панели, y вверх, z к водителю
    with On(m):
        n, nl = (8, 13) if FULL else (4, 6)
        line = [(-.082 - .006 * math.sin(t), .004 - .010 * math.cos(t)) for t in (math.pi * k / n for k in range(n))] \
            + [(x, .0165 - .0025 * (x / .076) ** 2) for x in (-.076 + .152 * k / nl for k in range(nl + 1))] \
            + [(.082 + .006 * math.sin(t), .004 + .010 * math.cos(t)) for t in (math.pi * k / n for k in range(1, n + 1))]
        rows = []
        for k, (x, z) in enumerate(line):                                   # стенка: снаружи наклонна, край завальцован
            tall = (.0145 * smooth(-.010, .006, z) + .0040) * max(.35, math.sqrt(max(0, 1 - max(0, (abs(x) - .045) / .043) ** 2)))     # концы сходят к полке
            inn = Vector((-x * .45, 0, -(z + .012))).normalized()
            def q(d, y):
                return tuple(Vector((x, y, z)) + inn * d)
            rows.append([q(-.004, -.009), q(0, tall * .55), q(.0025, tall * .9), q(.005, tall), q(.0065, tall * .92), q(.0045, tall * .5), q(.003, -.004)])
        loft("paint", rows, bevel=0)
        loft("gloss", [[(-.046, y, -.012), (.046, y, -.012), (.046, y, .008), (-.046, y, .008)] for y in (-.003, .0008)], bevel=0)     # тёмная щель
        for x in (-.030, .046):
            bolt("bright", (x, .0005, -.004), (0, 1, 0), .0055, .005)
p, up = on_shelf(0, .86)
turned("plastic", p - up * .002, up, ((0, .020), (.004, .0205), (.009, .0185), (.012, .012)), 28 if FULL else 14, 0)     # крышка-грибок у стекла

# --- щиток: сверху дуга, книзу шире. Контур снят с 9.jpg, мм от оси стрелки
_half = ((0, -69.5), (26, -69.5), (49, -69.3), (66, -67.0), (77.5, -59.5), (83.3, -47.5), (84.3, -34), (83.3, -17), (80.3, 3),
         (76.2, 21), (71.6, 35), (65.5, 45), (54.5, 51.8), (38, 57.3), (19, 61.0))
_ring = [Vector((x / 1000, y / 1000, 0)) for x, y in _half + ((0, 62.0),) + tuple((-x, y) for x, y in _half[:0:-1])]
_ring = smooth_path(_ring + _ring[:1], .004 if FULL else .012)[:-1]


def shield(inset):
    n = len(_ring)
    out = []
    for k in range(n):
        d = (_ring[(k + 1) % n] - _ring[k - 1]).normalized()
        out.append((SPEEDO[0] + _ring[k].x - d.y * inset, SPEEDO[1] + _ring[k].y + d.x * inset))
    return out


with On(DASH):
    steps = ((0, -.002), (0, .0085), (.0008, .0112), (.0028, .0135), (.0052, .0140), (.0072, .0128), (.0084, .0100), (.0092, .0086), (.0106, .0082), (.0114, .0070), (.0122, .0030))
    loft("plastic", [[(x, y, h) for x, y in shield(i)] for i, h in (steps if FULL else steps[:2] + steps[3:7:2] + steps[7:])], caps=False, bevel=0)
    turned("plastic", SPEEDO, (0, 0, 1), ((0, .0092), (.0072, .0090), (.0086, .0076), (.0088, .003)), 32 if FULL else 18, 0)      # колпачок стрелки
    turned("bright", (SPEEDO[0] + .0395, SPEEDO[1] - .0480, SPEEDO[2]), (0, 0, 1), ((0, .0036), (.0045, .0034), (.0050, .0026)), 14, 0)    # кнопка сброса пробега
    turned("gloss", (SPEEDO[0] + .0395, SPEEDO[1] - .0480, SPEEDO[2] + .0045), (0, 0, 1), ((0, .0022), (.0060, .0022), (.0066, .0016)), 12, 0)

    # --- магнитола 1DIN и кнопки подогрева сидений в углублении
    slab_rr("plastic", .3065, .0505, .1030, .0325, .004, ((0, -.012), (0, -.002), (.0015, .0010), (.0040, .0020), (.0072, .0020), (.0084, .0001)))
    slab_rr("gloss", .3065, .0505, .0945, .0280, .004, ((0, -.002), (0, .0004)))        # чёрная плита под картинкой
    knob = KNOB = (.3065 + .094 - .0199, .0505 + .028 - .0340)                    # ручка — где она на картинке (face_map, radio)
    ns = 40 if FULL else 20
    turned("bright", (*knob, 0), (0, 0, 1), ((0, .0183), (.0050, .0183), (.0060, .0174), (.0060, .0160)), ns, 0)
    turned("gloss", (*knob, 0), (0, 0, 1), ((.0040, .0165), (.0067, .0165), (.0072, .0160)), ns, 0)     # плоская шайба, на ней наклейка
    slab_rr("plastic", .1722, .0560, .0262, .0295, .003, ((0, -.012), (0, .0010), (.0012, .0026)))
    for x in (.1845, .1600):                                                # овальные клавиши: гнездо и сама клавиша с перегибом
        slab_rr("gloss", x, .0525, .0092, .0198, .0092, ((0, .0020), (0, .0032), (.0010, .0036)), 8 if FULL else 4)
        slab_rr("plastic", x, .0525, .0080, .0186, .0080, ((0, .0030), (.0006, .0052), (.0022, .0060)), 8 if FULL else 4)
    # --- аварийка
    slab_rr("plastic", *HAZARD, .0180, .0180, .0035, ((0, -.004), (0, .0035), (.0012, .0050), (.0040, .0050), (.0052, .0030)))
    slab_rr("gloss", *HAZARD, .0112, .0112, .0028, ((0, .002), (0, .0080), (.0012, .0092)))
    # --- чёрная коробочка с крышкой у колонки (13.jpg)
    slab_rr("plastic", .480, .0850, .0315, .0530, .008, ((0, -.010), (0, .0170), (.0020, .0200)))
    slab_rr("plastic", .480, .1130, .0325, .0265, .008, ((0, .0040), (0, .0210), (.0025, .0245), (.0060, .0255)))
    bolt("bright", (.480, .0930, .0250), (0, 0, 1), .0028, .002)
    # --- прикуриватель с крышкой на петле
    c = (*LIGHTER, -.006)
    turned("gloss", c, (0, 0, 1), ((0, .0245), (.0060, .0245), (.0085, .0225), (.0085, .0205)), ns, 0)
    turned("teal", c, (0, 0, 1), ((.0040, .0220), (.0098, .0220), (.0104, .0214), (.0104, .0200)), ns, 0)
    turned("plastic", c, (0, 0, 1), ((.004, .0205), (.0150, .0205), (.0172, .0190), (.0176, .004)), ns, 0)
    slab_rr("plastic", LIGHTER[0], LIGHTER[1] + .0225, .0060, .0050, .0015, ((0, -.002), (0, .0095), (.001, .0105)))
    turned("plastic", (LIGHTER[0] - .0065, LIGHTER[1] + .0262, .0085), (1, 0, 0), ((0, .0024), (.013, .0024)), 10, 0)

    # --- бардачок: крышка с П-образной рамкой вокруг ручки и длинным ребром ниже (10.jpg)
    gx0, gx1, gv0, gv1 = GLOVE[0] + .0022, GLOVE[1] - .0022, .0005, GLOVE[3] - .0022
    gc = (gx0 + gx1) / 2
    def relief(x, v):
        d = abs(rr_dist(x, v, gx0 + .026, gx1 - .026, .056, .1235, .010))
        ridge = smooth(.0050, .0004, d) * (1 if v < .10 else smooth(.024, .034, abs(x - gc)))
        ridge = max(ridge, smooth(.0055, .0004, math.hypot(max(abs(x - gc) - (gx1 - gx0) / 2 + .034, 0), v - .031)))
        rim = min(x - gx0, gx1 - x, v - gv0, gv1 - v)
        return .0002 + .0026 * ridge - .0018 * smooth(.0020, 0, rim) + .0010 * math.sin(math.pi * v / gv1) + bow(x, v)
    g = .0024 if FULL else .0055
    gvs, gxs = marks(gv0, gv1, g, (), g), marks(gx0, gx1, g, (), g)
    loft("paint", [[(x, gv0, -.010)] + [(x, v, relief(x, v)) for v in gvs] + [(x, gv1, -.010)] for x in gxs], bevel=0)
    turned("plastic", (gc, .1200, .001), (0, 0, 1), ((0, .0165), (.003, .0145), (.014, .0140), (.0165, .0190), (.0195, .0200), (.0225, .0185), (.0232, .0125), (.0222, .0120), (.0222, .003)), ns, 0)

# --- блок клавиш под щитком: трапеция с валиком по краю, повёрнута лицом к водителю
_B = math.radians(14)
KEYS = DASH @ frame((0, -.0005, -.0050), (1, 0, 0), (0, math.cos(_B), -math.sin(_B)), (0, math.sin(_B), math.cos(_B)))
KEY_X = (.0920, .0580, .0230, -.0150, -.0500, -.0840)                         # слева направо от водителя
with On(KEYS):
    edge = [Vector(q) for q in ((.1390, 0, 0), (.1270, -.0230, 0), (.1165, -.0430, 0), (.1075, -.0540, 0), (.0950, -.0598, 0), (.0780, -.0606, 0))]
    edge = smooth_path(edge + [Vector((-q.x, q.y, 0)) for q in edge[::-1]], .006 if FULL else .014)
    loft("plastic", [[(q.x, q.y, h) for q in edge] for h in (-.030, 0)], bevel=0)
    cable("plastic", [(q.x, q.y + .0015, -.0005) for q in edge], .0048, 12 if FULL else 7, .01)
    for k, x in enumerate(KEY_X):
        big = k in (0, 4, 5)
        if k == 1:                                                           # глухая заглушка
            slab_rr("gloss", x, -.0290, .0150, .0200, .002, ((0, -.002), (0, .0030), (.001, .0038)))
            continue
        y, hx, hy = -.0290 if big else -.0250, .0138 if big else .0150, .0200 if big else .0148
        slab_rr("plastic", x, y, hx, hy, .003, ((0, -.002), (0, .0022), (.0008, .0030), (.0026, .0030), (.0034, .0006)))
        if k == 2:
            slab_rr("plastic", x, y, .0112, .0112, .002, ((0, 0), (0, .0032), (.001, .0040)))
        elif k == 3:                                                         # кнопка заднего тумана
            slab_rr("gloss", x, y - .001, .0110, .0105, .002, ((0, 0), (0, .0016), (.0004, .0018)))
            slab_rr("plastic", x, y - .002, .0088, .0085, .0025, ((0, 0), (0, .0100), (.0018, .0118)))
        else:                                                                # перекидная клавиша: верх утоплен и плоский, низ — клин (12.jpg)
            side = ((-.0163, .0000), (-.0163, .0055), (-.0115, .0142), (-.0100, .0146), (.0005, .0050), (.0018, .0042), (.0163, .0030), (.0163, .0000))
            loft("plastic", [[(x + s * .0100, y + a, h) for a, h in side] for s in (-1, 1)], bevel=.0007)

# --- корректор фар: коробочка с ручкой под магнитолой
LEVEL = DASH @ frame((.378, -.0265, -.004), (1, 0, 0), (0, math.cos(_B / 2), -math.sin(_B / 2)), (0, math.sin(_B / 2), math.cos(_B / 2)))
with On(LEVEL):
    slab_rr("plastic", 0, 0, .0340, .0255, .003, ((0, -.030), (0, .0060), (.0012, .0074)))
    turned("plastic", (.0010, -.0010, .0070), (0, 0, 1), ((0, .0190), (.0030, .0186), (.0036, .0176)), ns, 0)
    with On(Matrix.Translation((.0010, -.0010, 0)) @ Matrix.Rotation(math.radians(-28), 4, "Z")):
        slab_rr("plastic", 0, 0, .0172, .0062, .003, ((0, .0095), (.0010, .0165), (.0022, .0180)))
        box("bright", (-.0135, -.0007, .0170), (-.0030, .0007, .0183))         # белая риска
_low = lambda x, dy, dz: tuple(DASH @ Vector((x, dy, -dz)))                 # точка под нижним краем панели

# ------------------------------------------------------------------ Под панелью
FELT = 1.057                                                               # верх кожуха мотора под печкой (build_body: 0,917 м + 0,14)
HEAT = Vector((0, 1.150, 1.690))
# печка: чёрный корпус, спереди диск с мотором вентилятора
with On(frame(HEAT, (1, 0, 0), (0, .985, .174), (0, .174, -.985))):
    slab_rr("gloss", 0, .010, .150, .085, .020, ((0, -.170), (0, -.012), (.006, -.004)))
    turned("gloss", (0, 0, -.006), (0, 0, 1), ((0, .0800), (.012, .0790), (.016, .0740), (.012, .0690), (.010, .0600), (.012, .0560)), ns, 0)
    turned("gloss", (0, 0, .004), (0, 0, 1), ((0, .0480), (.022, .0470), (.028, .0420), (.029, .0350), (.044, .0340), (.048, .0290), (.049, .0190), (.053, .0180), (.055, .0140), (.053, .0100), (.053, .001)), ns, 0)
    for a in (35, 145, 215, 325):
        bolt("bright", (.070 * math.cos(math.radians(a)), .070 * math.sin(math.radians(a)), .006), (0, 0, 1), .0060, .005)
    slab_rr("gloss", 0, -.088, .125, .012, .002, ((0, -.030), (0, .012), (.002, .014)))      # полка крепления с ребром
    slab_rr("gloss", 0, -.086, .090, .0030, .003, ((0, .012), (.001, .0165)))
for s in (1, -1):
    a, b = Vector((s * .083, 1.128, 1.690)), Vector((s * .118, 1.097, 1.640))
    cable("gloss", [a + Vector((-s * .02, .012, .03)), a, b], .0270, 20 if FULL else 10, P(.015, .03))       # чёрный патрубок печки
    end = [b - (b - a).normalized() * .012, b + (b - a).normalized() * .010, (s * .160, FELT + .036, 1.612), (s * .210, FELT + .033, 1.606), (s * .285, FELT + .036, 1.616)]
    cable("hose", end, .0315, 28 if FULL else 12, P(.012, .02))
    tip = Vector(end[-1]) - Vector(end[-2])
    turned("gloss", Vector(end[-1]) + tip.normalized() * .0005, tip, ((0, .0265), (.0004, .001)), 16, 0)                              # тёмное нутро
    d = (b - a).normalized()
    turned("bright", b - d * .002, d, ((0, .0322), (0, .0333), (.0110, .0333), (.0110, .0322)), 28 if FULL else 14, 0)                # хомут
    side_ = d.cross(Vector((0, 0, 1))).normalized() * -s
    lug = b + d * .0035 + (Vector((0, .6, -.8)) - d * d.dot(Vector((0, .6, -.8)))).normalized() * .036
    turned("bright", lug - side_ * .013, side_, ((0, .0050), (.022, .0050), (.022, .0036), (.028, .0036)), 8, 0)                        # винт хомута

# гофрированные рукава обдува: влево к колонке, вправо к пассажиру
_g = dict(n=24 if FULL else 9, step=.0021 if FULL else .0060, ribs=.0042)
cable("hose", [(.070, 1.232, 1.700), (.135, 1.238, 1.655), (.230, 1.232, 1.645), (.330, 1.222, 1.650), (.430, 1.232, 1.665), (.505, 1.262, 1.690), (.530, 1.330, 1.730)], .0255, **_g)
cable("hose", [(-.070, 1.232, 1.700), (-.140, 1.236, 1.660), (-.230, 1.212, 1.640), (-.330, 1.172, 1.645), (-.450, 1.140, 1.665), (-.570, 1.140, 1.700), (-.680, 1.190, 1.720), (-.735, 1.320, 1.715)], .0265, **_g)
for q, r in (((.140, 1.238, 1.6545), .0275), ((-.146, 1.235, 1.6575), .0285)):
    turned("bright", q, (1, 0, 0), ((-.005, r - .001), (-.005, r), (.005, r), (.005, r - .001)), 24 if FULL else 12, 0)
# лапка крепления блока клавиш с болтом (12.jpg)
box("zinc", (.146, 1.250, 1.606), (.166, 1.286, 1.609))
bolt("bright", (.156, 1.263, 1.606), (0, 0, -1), .0062, .006)
# провода: жгут за клавишами, белая колодка, жёлтые и красный проводки
cable("hose", [(.150, 1.262, 1.625), (.128, 1.215, 1.612), (.095, 1.180, 1.618), (.074, 1.160, 1.640)], .0055, P(8, 6), P(.02, .035))
cable("hose", [(.330, 1.285, 1.640), (.260, 1.200, 1.668), (.175, 1.165, 1.672), (.120, 1.175, 1.690)], .0075, P(8, 6), P(.02, .035))
box("tank", (.166, 1.226, 1.612), (.186, 1.248, 1.626), .002)
cable("red", [(.170, 1.226, 1.618), (.150, 1.196, 1.612), (.112, 1.190, 1.616), (.070, 1.206, 1.640)], .0016, P(6, 4), P(.012, .016))
cable("hose", [(.180, 1.226, 1.618), (.168, 1.180, 1.616), (.130, 1.168, 1.625), (.090, 1.185, 1.650)], .0016, P(6, 4), P(.012, .016))
cable("yellow", [(.176, 1.248, 1.620), (.215, 1.196, 1.608), (.262, 1.190, 1.622), (.290, 1.235, 1.670)], .0014, P(6, 4), P(.012, .016))
cable("yellow", [(.250, 1.275, 1.640), (.232, 1.180, 1.640), (.205, 1.120, 1.690)], .0014, P(6, 4), P(.012, .016))
# медная трубка: из-под губы у колонки мимо корректора к кожуху
cable("copper", [(.470, 1.288, 1.612), (.478, 1.262, 1.604), (.458, 1.240, 1.604), (.405, 1.236, 1.612), (.300, 1.246, 1.625), (.225, 1.235, 1.668), (.215, 1.150, 1.700), (.200, 1.070, 1.710)], .0038, P(10, 6), P(.012, .018))
turned("bright", (.476, 1.278, 1.608), (0, -1, -.2), ((0, .0070), (.010, .0070)), 6, 0)
# бачок омывателя у пассажира (7.webp): коробка со скошенными рёбрами, под ней ступень к пассажиру и водителю; сверху ремень
with On(Matrix.Translation((-.380, 1.195, 1.745))):
    def tank(x, z, hx, hz, c, levels):
        loft("tank", [[(x + a, y, z + b) for a, b in stadium(hx - i, hz - i, c, 2 if FULL else 1)] for y, i in levels], bevel=0)
    tank(0, 0, .078, .050, .012, ((-.070, .010), (-.066, .004), (-.058, 0), (.050, 0), (.057, .003), (.060, .009)))
    tank(-.024, -.012, .052, .050, .016, ((-.135, .013), (-.131, .008), (-.122, .005), (-.040, 0), (-.033, .003), (-.030, .009)))
    turned("tank", (.030, .056, 0), (0, 1, 0), ((0, .030), (.046, .030), (.050, .026)), 20, 0)
    loft("vinyl", [[(a, y, b) for a, b in stadium(.0796, .0516, .0125, 2 if FULL else 1)] for y in (.022, .040)], bevel=0)
# моторчик правее бачка: чёрный круглый корпус
turned("hose", (-.545, 1.115, 1.860), (0, 1, 0), ((0, .018), (.004, .034), (.012, .047), (.026, .0545), (.040, .055), (.066, .055), (.080, .052), (.092, .042), (.098, .028), (.100, .012)), 32 if FULL else 14, 0)
cable("hose", [(-.350, 1.120, 1.750), (-.300, 1.100, 1.750), (-.250, 1.160, 1.780), (-.180, 1.200, 1.800)], .0045, P(8, 6), P(.02, .035))

# щиток передка: винил от панели до пола и до кожуха мотора; без него из-под открытой панели виден нос изнутри и улица
for x0, x1, foot in ((-.80, -.300, .780), (-.310, .310, FELT - .012), (.300, .80, .780)):
    nx, ny = (16, 14) if FULL else (8, 8)
    rows = []
    for x in (x0 + (x1 - x0) * k / nx for k in range(nx + 1)):
        ys = [foot + (1.360 - foot) * k / ny for k in range(ny + 1)]
        z_ = [min(1.905, nose(x, y, 88)) + .0025 * math.sin(x * 47 + y * 13) * math.sin(y * 29 - x * 11) for y in ys]    # складки
        back = list(zip(ys, z_))[::P(-1, -ny)]                              # potato: сзади не видно, хватит двух точек — позади самой глубокой складки
        gap = .006 + P(0, max(z - z_[0] - (z_[-1] - z_[0]) * k / ny for k, z in enumerate(z_)))
        rows.append([(x, y, z) for y, z in zip(ys, z_)] + [(x, y, z + gap) for y, z in back])
    loft("vinyl", rows, bevel=0)
box("gloss", (.600, 1.120, 1.640), (.800, 1.262, 1.700), .006)                # кронштейн подвесных педалей


def dash_decals():
    """Наклейки панели: щиток, магнитола, значки."""
    with On(DASH):
        w, h = FM.SPEEDO_W / 2000, FM.SPEEDO_H / 2000
        c = SPEEDO[1] - FM.HUB_UP / 1000
        (u0, v0), _, (u1, v1), _ = face_uv("speedo")
        edge = shield(.0118)                                                # по рамке: углы прямоугольника вышли бы наружу
        k = len(V)
        V.extend((x, y, SPEEDO[2]) for x, y in edge)
        mk.FUV[len(mk.F)] = [(u0 + (w - x) / (2 * w) * (u1 - u0), v0 + (y - c + h) / (2 * h) * (v1 - v0)) for x, y in edge]
        mk.F.append((tuple(range(k, k + len(edge))), "face"))
        plate("radio", .3065 - .0945, .3065 + .0945, .0505 - .0280, .0505 + .0280, .0007)
        plate("knob", KNOB[0] - .0160, KNOB[0] + .0160, KNOB[1] - .0160, KNOB[1] + .0160, .0074, "icon")
        sign("hazard", *HAZARD, .0094, .0150)
        for x in (.1845, .1600):
            sign("seat", x, .0440, .0062, .0118)
    with On(KEYS):
        for k, name in ((0, "light"), (4, "fan"), (5, "fan")):
            with On(Matrix.Translation((KEY_X[k], -.0290 - .0047, .0098)) @ Matrix.Rotation(-math.atan2(.0096, .0105), 4, "X")):     # грань клина
                sign(name, 0, 0, .0003, .0100)
        sign("fog", KEY_X[3], -.0270, .0120, .0125)
    with On(LEVEL):
        plate("level", -.034, .034, -.0255, .0255, .0076, "icon")

# ------------------------------------------------------------------ Ось руля
# Ось колонки — как у узла Cab/SteeringColumn: проходит через (0,609; 1,474; 1,439), к водителю — N.
N = Vector((0, .8046, -.5938))                  # ось руля, к водителю
UP = Vector((0, .5938, .8046))                  # «вверх» в плоскости руля
RIGHT = Vector((-1, 0, 0))                      # вправо от водителя
AXIS = Vector((.609, 1.474, 1.439))
HUB = AXIS - N * .0118                          # центр руля на оси, у прежнего руля центр в 0,6095; 1,459; 1,4385
WHEEL_ORIGIN = (.6095, 1.459, 1.4385)           # начало координат меша руля, как у прежнего (на это рассчитан узел Mesh)
COL = frame(HUB, RIGHT, UP, N)                  # оси руля: a — вправо, b — вверх, c — к водителю

trim.handrail(lambda kind, *a: getattr(mk, kind)("paint", *a, 0))     # поручень — той же краской, что панель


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

# ------------------------------------------------------------------ Отделка: tools/cabin_trim.py, в общее запекание не идёт
trim.column(COL)
trim.seat(.619, 1)
trim.seat(-.616, -1)
trim.levers()
trim.pedals()
trim.roof()
TRIM = trim.done("TrimStatic")                  # после запекания войдёт в Cabin
for k, sg in enumerate((1, -1)):                # козырьки — отдельно, их поднимает vehicle/bukhanka.gd
    trim.visor(sg)
    trim.occlude(trim.done("Visor%d" % k, (sg * trim.VISOR[0], *trim.VISOR[1:])), reach=.02)
trim.wheel(COL)
trim.occlude(trim.done("SteeringWheel", WHEEL_ORIGIN), reach=.05)

# ------------------------------------------------------------------ Стрелка спидометра (в осях щитка)
loft("needle", [[(-w, y, .0040), (w, y, .0040), (w * .6, y, .0058), (-w * .6, y, .0058)] for y, w in ((.006, .0021), (.030, .0018), (.0465, .0012))], bevel=0)
done("SpeedNeedle", label="CABIN")

# ------------------------------------------------------------------ Наклейки
dash_decals()
done("CabinFace", label="CABIN", fix=False)

# Контрольные лампы: горящий значок со свечением точно поверх погашенного. Оси щитка: x — вправо от водителя.
for name, (face, x, y) in FM.LAMPS.items():
    x, y, w, h = x / 1000, y / 1000, FM.LAMP_W / 2000, FM.LAMP_H / 2000
    decal("icon", [(x - w, y - h, .0008), (x + w, y - h, .0008), (x + w, y + h, .0008), (x - w, y + h, .0008)], face_uv(face))
    done(name, label="CABIN", fix=False)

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
SKIN = [ob["Cabin"]]
# Краска, чёрный пластик и чёрная эмаль — свои материалы ровного цвета: сжатие текстур на видеокарте даёт на гладкой эмали пятна, а зерно пластика мельче точки атласа.
SOLID = {q: {o.name: [p.index for p in o.data.polygons if o.data.materials[p.material_index] == MATS[q]] for o in SKIN} for q in ("paint", "plastic", "gloss")}
SPACE = {}                                      # место в атласе им почти не нужно
for o in SKIN:
    SPACE[o.name] = [1.0] * len(o.data.polygons)
    for q in SOLID.values():
        for k in q[o.name]:
            SPACE[o.name][k] = .04
mk.unwrap(SKIN, margin=.004, weights=SPACE)                    # поля шире, чем у агрегатов: рядом красная стрелка и чёрный пластик
NODES = [mk.shade(MATS[q], LOOK[q], IMG, MEAN, {"rubber": ribs, "insert": pattern}.get(q)) for q in LOOK]
MAPS = mk.bake_maps(NODES, SIZE, "cabin")
mk.skin("Cabin", MAPS, SKIN)


def shade_corners(o, faces, rays=48, reach=.055, side=1.0):
    """Затенение углов и щелей в цвете вершин: доля неба над точкой, близкая преграда темнит сильнее дальней.
    side — яркость отвесных граней против полки: на 7.webp лицевая часть под губой заметно темнее."""
    from mathutils.bvhtree import BVHTree
    me = o.data
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [me.polygons[k].vertices for k in faces])
    fan = [Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))) for r, a in ((math.sqrt((k + .5) / rays), k * 2.39996) for k in range(rays))]
    near = {}
    for k in faces:
        p = me.polygons[k]
        for v in p.vertices:
            near.setdefault(v, Vector())
            near[v] += p.normal * p.area
    layer = me.color_attributes["Shade"]
    for v, n in near.items():
        n = n.normalized()
        q, c, dark = n.to_track_quat("Z", "Y"), me.vertices[v].co + n * .0012, 0.0
        for d in fan:
            hit = tree.ray_cast(c, q @ d, reach)[3]
            dark += 0 if hit is None else 1 - hit / reach
        dark = min(1, dark / rays * 1.25)
        if side < 1 and not FULL and n.z > .75:                              # полка на редкой сетке: одна точка под дефлектором чернила бы пол-ладони вокруг
            dark = min(dark, .25)
        k = (1 - .80 * dark) * (side + (1 - side) * smooth(.1, .75, n.z))
        layer.data[v].color = (k, k, k, 1)


for o in SKIN:
    if any(q[o.name] for q in SOLID.values()):
        c = o.data.color_attributes.new("Shade", "FLOAT_COLOR", "POINT")
        c.data.foreach_set("color", [1.0] * 4 * len(o.data.vertices))
        for m, q in SOLID.items():                # каждый материал затеняет сам себя: чужая рамка на крупной сетке дала бы пятна
            if q[o.name]:
                shade_corners(o, q[o.name], side=.62 if m == "paint" else 1.0)
for q, faces in SOLID.items():
    m = bpy.data.materials.new("Cabin" + q.capitalize())
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*LOOK[q][0], 1)
    b.inputs["Roughness"].default_value = LOOK[q][2]
    if q == "plastic" and FULL:                 # в Godot у этой карты трипланарная проекция: tools/extract_model.gd
        im, nm = m.node_tree.nodes.new("ShaderNodeTexImage"), m.node_tree.nodes.new("ShaderNodeNormalMap")
        im.image = mk.grain("cabin_grain")
        m.node_tree.links.new(im.outputs[0], nm.inputs["Color"])
        m.node_tree.links.new(nm.outputs[0], b.inputs["Normal"])
    for o in SKIN:
        if faces[o.name]:
            o.data.materials.append(m)
            for k in faces[o.name]:
                o.data.polygons[k].material_index = len(o.data.materials) - 1
used = sum(p.area for o in SKIN for p in o.data.polygons)
print("Текстура", SIZE, "поверхность %.2f м2, %.0f точек на метр" % (used, SIZE / math.sqrt(used * 1.35)))

# Лицевые детали: своя картинка, подсветка приборов — свечение той же картинкой
picture = bpy.data.images.load(os.path.join(TEX, "cabin_face.png"))
picture.pack()
for m in (FACE, ICON):
    m.use_nodes = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    im = t.nodes.new("ShaderNodeTexImage")
    im.image = picture
    if m == FACE:
        t.links.new(im.outputs[0], b.inputs["Base Color"])
    else:                                                   # у значков почти только свечение: на солнце красный иначе выгорает в розовый
        b.inputs["Base Color"].default_value = (.02, .02, .02, 1)
    t.links.new(im.outputs[0], b.inputs["Emission Color"])
    b.inputs["Emission Strength"].default_value = .6
    b.inputs["Roughness"].default_value = .3
    if m == ICON:
        t.links.new(im.outputs[1], b.inputs["Alpha"])
        m.surface_render_method = "BLENDED"
m = MATS["needle"]
m.use_nodes = True
b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
b.inputs["Base Color"].default_value = (.30, .005, .008, 1)
b.inputs["Emission Color"].default_value = (1, .012, .022, 1)
b.inputs["Emission Strength"].default_value = .55
b.inputs["Roughness"].default_value = .4
trim.occlude(TRIM, [ob["Cabin"]])
for o in (ob["Cabin"], ob["CabinFace"]):
    trim.white(o)
for decals, into in (("CabinFace", "Cabin"), ("TrimStatic", "Cabin")):
    bpy.ops.object.select_all(action="DESELECT")
    ob[decals].select_set(True)
    ob[into].select_set(True)
    bpy.context.view_layer.objects.active = ob[into]
    bpy.ops.object.join()
m = DASH @ Matrix.Translation(SPEEDO) @ Matrix.Diagonal((-1, 1, 1, 1))      # узел Cab/SpeedGauge; его x — вправо от водителя
print("CABIN_PIVOT speedo", " ".join("%.5f" % q for row in m.to_3x3() for q in row), "%.4f %.4f %.4f" % tuple(m.translation))
print("Всего треугольников", sum(len(p.vertices) - 2 for o in bpy.data.objects for p in o.data.polygons))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False)
print("SAVED", OUT, os.path.getsize(OUT) // 1024, "KB")
