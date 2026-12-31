"""План городка: дома, проезды, мелочь, лампы, деревья. Строит сетки, маску земли и town/data/plan.json (его читает town/town.gd).
  blender -b --factory-startup -P town/build/plan.py -- <папка для *.bin> [что: all|ground|props|houses]
  затем godot --path . -s res://town/build/assemble.gd -- <папка> mesh
Координаты мировые: x вправо, едем в −Z; R(z, d) — точка в d метрах от оси дороги."""
import json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.dont_write_bytecode = True
from kit import *
import house, props

args = sys.argv[sys.argv.index("--") + 1:]; OUT = args[0]; WHAT = args[1] if len(args) > 1 else "all"; os.makedirs(OUT, exist_ok=True)
ROOT = os.path.join(HERE, "..", ".."); DATA = os.path.join(HERE, "..", "data")
land = json.load(open(f"{ROOT}/land/land.json")); road = np.array(land["road"]); HM = np.fromfile(f"{ROOT}/land/height.bin", "<f4").reshape(land["nz"], land["nx"])
order = np.argsort(road[:, 2]); rx = lambda z: np.interp(z, road[order, 2], road[order, 0]); ry = lambda z: np.interp(z, road[order, 2], road[order, 1])
R = lambda z, d: (float(rx(z) + d), z)
Y0 = 8.78  # верх дворового покрытия
RECT = (-80.0, -3560.0, 315.0, 450.0); PX = 0.5; NX, NZ = int(RECT[2] / PX), int(RECT[3] / PX)
ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(v, float) - a) / (b - a), 0, 1))


def land_h(x, z):
    u, v = np.clip((np.asarray(x, float) - land["x0"]) / 2, 0, land["nx"] - 1.001), np.clip((np.asarray(z, float) - land["z0"]) / 2, 0, land["nz"] - 1.001); i, j = u.astype(int), v.astype(int); f, g = u - i, v - j
    return (HM[j, i] * (1 - f) + HM[j, i + 1] * f) * (1 - g) + (HM[j + 1, i] * (1 - f) + HM[j + 1, i + 1] * f) * g


# ---------- дома: имя, вид, x, z, поворот (0 — подъездами к въезжающим, 90 — вправо, −90 — влево), подъездов, облик
G, C, K = GRAVEL, CONC, PEEL
HOUSES = [
    ("a", 5, 57.0, -3249.0, 93, 3, dict(lay=G, tint=(.235, .225, .205), base=(.17, .16, .145), door=(.10, .05, .035), accent=(.20, .215, .20)), "no0"),
    ("b", 5, 30.0, -3331.0, -5, 4, dict(lay=C, tint=(.255, .24, .21), base=(.15, .145, .135), door=(.06, .08, .075), accent=(.24, .19, .14)), "no1"),
    ("c", 5, 129.0, -3287.0, -80, 3, dict(lay=C, tint=(.21, .22, .215), base=(.14, .14, .135), door=(.08, .06, .045), vent=1, end=(.225, .215, .20)), "no2"),
    ("d", 9, 172.0, -3402.0, 12, 2, dict(lay=G, tint=(.25, .245, .235), base=(.16, .155, .145), door=(.07, .07, .07), accent=(.17, .20, .215)), "no4"),
    ("e", 9, 2.0, -3470.0, -14, 2, dict(lay=C, tint=(.24, .225, .20), base=(.15, .145, .13), door=(.09, .05, .035)), "no5"),
    ("f", 5, 57.0, -3418.0, 86, 4, dict(lay=G, tint=(.245, .235, .22), base=(.16, .15, .135), door=(.05, .07, .085)), "no3"),
    ("g", 5, 128.0, -3484.0, -98, 3, dict(lay=C, tint=(.25, .225, .185), base=(.16, .15, .135), door=(.09, .05, .035)), "no3"),
]
size = lambda h: (h[5] * sum(house.BAYS9 if h[1] == 9 else house.BAYS5), house.F0 + h[1] * house.H + .3, house.D9 if h[1] == 9 else house.D5)

# ---------- проезды (ломаная, ширина) и тропинки
ROADS = [([R(-3209, 5), (74, -3209), (14, -3206)], 5.0), ([(72.0, -3209), (71.0, -3262), (69.5, -3318)], 4.6), ([R(-3318, 5), (66, -3318), (-6, -3314)], 5.0),
         ([R(-3254, 5), (118, -3256), (119.0, -3312)], 4.6), ([R(-3366, 5), (140, -3372), (192, -3388)], 5.0), ([R(-3372, 5), (72, -3376), (70, -3450), (40, -3456), (-22, -3449)], 4.6), ([R(-3452, 5), (112, -3454), (114, -3508)], 4.6)]
PATHS = [([R(-3226, 6), (116, -3249)], 1.3), ([(60, -3275), (46, -3293), (36, -3314)], 1.2), ([R(-3284, -6), (72, -3292), (50, -3296)], 1.3), ([(119, -3312), (150, -3352), (168, -3384)], 1.2), ([(40, -3209), (34, -3250), (28, -3290), (24, -3314)], 1.1),
         ([R(-3150, 6), (128, -3176), (150, -3240)], 1.0), ([R(-3342, 6), (122, -3330)], 1.2), ([(40, -3345), (46, -3372), (50, -3385)], 1.1), ([R(-3420, 6), (113, -3440)], 1.1),
         ([(70, -3240), (58, -3222), (44, -3209)], 1.0), ([(66, -3318), (54, -3345), (42, -3352), (8, -3353)], 1.1), ([R(-3300, 6), (104, -3312), (117, -3322), (137, -3322)], 1.0), ([(163, -3270), (171, -3279)], 1.4), ([(119, -3275), (142, -3262)], .9), ([R(-3400, -6), (74, -3408), (66, -3424)], 1.0), ([(-6, -3314), (4, -3353)], 1.0), ([(55, -3290), (62, -3300), (68, -3318)], .9)]
DIRT = [(48, -3296, 11, 9), (14, -3228, 13, 7), R(-3240, 11) + (7, 9), (138, -3322, 6, 4), (40, -3199, 24, 6), (20, -3303, 6, 4), (76, -3262, 3, 14), (118, -3240, 6, 5)]
CROSS = [-3209, -3318, -3372], [-3254, -3366, -3452]  # съезды слева и справа

# ---------- мелочь по кучкам: (что, x, z, поворот, выше двора)
SW = .30  # тротуар над двором
r0 = np.random.default_rng(11)
def at_house(h, i, lx, lz):
    """Точка у подъезда i: lx вдоль фасада от двери, lz — от стены наружу."""
    L = sum(house.BAYS9 if h[1] == 9 else house.BAYS5); D = size(h)[2]; q = rot_y(h[4]) @ v3((i + .5) * L - h[5] * L / 2 + lx, 0, D / 2 + lz); return h[2] + q[0], h[3] + q[2]
def doors(h, extra=True):
    out = []
    for i in range(h[5]):
        for s in (-1, 1):
            if r0.random() < .8: x, z = at_house(h, i, s * 2.6, 2.0); out.append((props.bench, x, z, h[4] - s * 90 * (r0.random() < .4), 0))
        x, z = at_house(h, i, 1.75, .8); out.append((lambda l: (lambda m: (props.urn(m, 0, 0, l), m)[1])(Mesh()), x, z, 0, 0.15))
        if extra:
            for k in range(5): x, z = at_house(h, i, 4.0 + k * .75, 2.7); out.append((props.tyre, x, z, h[4] + r0.uniform(-8, 8), 0))
            for k in range(2): x, z = at_house(h, i, -6.6 + k * 2, 3.0); out.append((props.grave_fence, x, z, h[4], 0))
    return out
A, B, CH, DH, E_, FH, GH = HOUSES
rel = lambda z, d, yaw, y=SW: R(z, d) + (yaw, y)
CLUSTERS = {
    "stop": [(props.stop,) + rel(-3223, 8.0, -90), (props.bus_sign,) + rel(-3216.5, 5.2, 0, SW), (lambda l: props.kiosk(l, True),) + rel(-3234, 9.6, -84, .06), (lambda l: props.kiosk(l, False),) + rel(-3240.5, 10.4, -98, .02), (props.board,) + rel(-3229, 8.4, -80, .1), (props.bollard,) + rel(-3231, 7.2, 10, .22), (props.bollard,) + rel(-3237, 7.3, 20, .22),
             (lambda l: (lambda m: (props.urn(m, 0, 0, l), m)[1])(Mesh()),) + rel(-3231.8, 8.3, 0, .1)],
    "garA": [(lambda l: props.brick_garages(np.random.default_rng(3), 10, l), 26, -3197.0, 178, 0), (props.slab, 66, -3196, 20, 0), (props.garage_back, -8.1, -3195.17, -2, 0)],
    "garB": [(lambda l, i=i: props.garage(l, i), 6 + i * 3.7 + .3 * (i % 2), -3223 - .4 * (i % 3), [2, -3, 1, 0, 5, -2][i], 0) for i in range(6)] + [(props.slab, 1, -3215, 70, 0)],
    "play": [(props.rocket, 44, -3300, 0, 0), (props.slide, 52, -3301, 200, 0), (props.swing, 55, -3293, 80, 0), (props.bars, 40, -3290, 30, 0), (props.sandbox, 48, -3292, 12, 0), (props.bench, 49, -3287, 190, 0), (props.bench, 58, -3298, -80, 0), (props.laundry, 33, -3299, 20, 0), (props.carousel, 47.5, -3304, 0, 0), (props.arc, 53.5, -3305.5, 35, 0)] + [(props.tyre, 41 + k * .8, -3306.5 + .15 * k, 12, 0) for k in range(7)],
    "doorA": doors(A), "doorB1": doors(B)[:18], "doorB2": doors(B)[18:], "doorC": doors(CH), "doorF1": doors(FH, False), "doorG": doors(GH, False), "doorD": doors(DH, False), "doorE": doors(E_, False),
    "binsA": [(props.bins, 20, -3304, 170, 0)], "binsC": [(props.bins, 137, -3322, -30, 0), (props.laundry, 146, -3300, 95, 0), (props.laundry, 147, -3290, 80, 0)],
    "boiler": [(props.boiler, 181, -3282, -70, 0)], "sheds": [((lambda l, i=i: props.shed(l, i)), 0 + i * 3.45, -3357.5 - .3 * (i % 2), [-2, 3, 0, -4, 1][i], 0) for i in range(5)], "sheds2": [((lambda l, i=i: props.shed(l, i + 1)), 145 + .4 * i, -3262 + i * 3.5, [92, 88, 95][i], 0) for i in range(3)],
    "hut": [(props.hut,) + (127, -3244, -60, 0)], "hutF": [(props.hut, 84.5 - 8, -3462, 80, 0), (props.bins, 62, -3462, 10, 0)],
}
# теплотрасса справа: вдоль дороги, поворот к домам, «П» над проездом
PIPE = [(*R(-3104, 21)[:1], .75, -3104), (R(-3140, 20)[0], .75, -3140), (R(-3196, 20)[0], .75, -3196), (150, .75, -3206), (163, .75, -3262), (163, .75, -3299), (163.4, 4.9, -3299.4), (165.6, 4.9, -3308.6), (166, .75, -3309), (172, .75, -3350), (174, .75, -3392)]
FENCES = [(R(-3118, -15), R(-3190, -15)), (R(-3118, -15), (18, -3121)), ((18, -3121), (14, -3186)), ((196, -3420), (190, -3520)), ((190, -3520), (146, -3530)), ((86, -3560 + 14), (30, -3540)), ((14, -3334 + 14 - 40), (-24, -3352 + 90)), (R(-3392, 18), R(-3440, 17))]
FENCES = [f for i, f in enumerate(FENCES) if i != 6]
# фонари: z, сторона, горит ли (1 — настоящая лампа, 0 — темнота)
LAMPS = [(-3136, 1, 1), (-3172, -1, 1), (-3215, 1, 1), (-3246, -1, 0), (-3282, 1, 1), (-3322, -1, 1), (-3358, 1, 0), (-3398, -1, 1), (-3436, 1, 1), (-3476, -1, 0), (-3514, 1, 1)]
YARD_LAMPS = [(67.5, -3278, 60, 1), (24, -3310, 170, 1), (122.5, -3308, -60, 1), (64, -3452, 100, 0), (140, -3376, 190, 0)]
# деревья: порода, x, z, размер
T = """birch_b 72.4 -3232 .8;birch_bare 73.6 -3243 .85;birch_a 74.4 -3256 .8;young_a 76.5 -3270 1.3;birch_c 65.5 -3281 .72;broad_b 38 -3264 .85;broad_c 26 -3262 .8;birch_bare 30 -3282 .9;young_c 58 -3306 1.2;birch_b 74 -3334 .8;broad_a 78 -3346 .8;birch_a 68 -3352 .85;
birch_bare 104 -3270 .85;birch_c 106 -3284 .8;birch_b 105 -3299 .75;young_b 108 -3312 1.3;broad_b 110 -3334 .85;birch_a 118 -3342 .9;birch_bare 126 -3352 .85;spruce_young 99 -3262 1.0;broad_c 142 -3260 .85;birch_b 150 -3276 .9;spruce_b 152 -3322 .8;birch_c 158 -3338 .85;broad_a 146 -3384 .8;
broad_b 118 -3196 .8;young_c 106 -3182 1.4;birch_a 124 -3166 .9;birch_bare 132 -3214 .9;spruce_a 146 -3186 .85;birch_b 112 -3150 .85;young_a 104 -3134 1.3;broad_c 140 -3140 .9;spruce_b 160 -3160 .9;spruce_c 158 -3224 .75;birch_c 182 -3250 .95;birch_a 190 -3282 .9;pine_a 186 -3320 .9;birch_bare 196 -3344 .95;
young_c 77 -3140 1.2;birch_c 78.5 -3160 .75;broad_a 8 -3150 .95;spruce_a -8 -3180 .9;birch_b -14 -3214 .95;spruce_b -20 -3246 .9;broad_b -10 -3280 .9;birch_a -26 -3300 .95;pine_b -36 -3330 .95;birch_bare 10 -3246 .9;birch_c -12 -3352 .9;broad_c 6 -3360 .9;birch_a 18 -3384 .9;spruce_c 28 -3400 .8;birch_b 34 -3430 .9;
birch_a 78 -3394 .8;birch_bare 77 -3412 .85;birch_b 76 -3428 .8;broad_b 78 -3444 .8;young_b 103 -3398 1.3;birch_c 106 -3414 .85;birch_a 112 -3428 .85;broad_a 150 -3424 .85;birch_b 104 -3470 .8;birch_bare 105 -3488 .85;broad_c 104 -3504 .8;spruce_a 150 -3462 .9;birch_c 160 -3490 .9;pine_a 172 -3474 .95;
birch_a 76 -3478 .85;spruce_b 72 -3494 .85;broad_b 62 -3506 .9;birch_b 48 -3490 .9;birch_bare 40 -3512 .9;spruce_a 26 -3522 .95;birch_c 74 -3522 .9;young_a 100 -3530 1.3;birch_b 108 -3538 .9;broad_a 124 -3532 .9;spruce_c 116 -3548 .85;birch_a -28 -3420 .95;broad_c -30 -3386 .95;spruce_b -44 -3452 1;birch_b -20 -3504 .95;pine_a 0 -3516 .95;birch_a 206 -3400 .95;spruce_a 214 -3440 .95;birch_bare 202 -3478 .95;broad_a 174 -3540 .95;birch_c 200 -3530 .95"""
TREES = [(p[0], float(p[1]), float(p[2]), float(p[3])) for p in (q.split() for q in T.replace("\n", "").split(";"))]

rt = np.random.default_rng(77); _placed = [(t[1], t[2]) for t in TREES]
def _free(x, z, gap):
    if min(math.hypot(x - a, z - b) for a, b in _placed) < gap or abs(x - rx(z)) < 13.5 or min(seg_d(p, np.array(x), np.array(z)) - w / 2 for p, w in ROADS + PATHS) < 1.6: return False
    for h in HOUSES:
        w, _, d = size(h); q = rot_y(-h[4]) @ v3(x - h[2], 0, z - h[3])
        if abs(q[0]) < w / 2 + 4.5 and abs(q[2]) < d / 2 + 5.5: return False
    return all(math.hypot(x - i[1], z - i[2]) > (19 if c.startswith("garA") else 9 if c == "boiler" else 5) for c, l in CLUSTERS.items() for i in l) and min(seg_d([a, b], np.array(x), np.array(z)) for a, b in FENCES) > 1.5 and min(seg_d([(a[0], a[2]), (b[0], b[2])], np.array(x), np.array(z)) for a, b in zip(PIPE[:-1], PIPE[1:])) > 2.2 and not (math.hypot(x - 9, z + 3197) < 21)
def seg_d(pts, x, z):
    best = np.full(np.shape(x), 1e9)
    for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
        dx, dz = bx - ax, bz - az; t = np.clip(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1); best = np.minimum(best, np.hypot(x - ax - dx * t, z - az - dz * t))
    return best
for _ in range(900):
    x, z = rt.uniform(-76, 230), rt.uniform(-3556, -3114); e = max(0.0, -10 - x, x - 185, -3500 - z, z + 3150) / 40  # к краям гуще
    if len(TREES) > 235 or rt.random() > .22 + e: continue
    k = rt.choice(["young_a", "young_b", "young_c", "birch_bare", "birch_a", "birch_b", "birch_c", "broad_b", "broad_c", "spruce_young", "spruce_b"], p=[.13, .13, .15, .13, .09, .09, .08, .05, .05, .05, .05])
    if _free(x, z, 3.5 if k.startswith("young") else 6.5): TREES.append((k, x, z, float(rt.uniform(.72, 1.0) * (1.25 if k.startswith("young") else 1)))); _placed.append((x, z))
# аллея вдоль тротуаров
for side, z0 in ((-1, -3140), (1, -3146)):
    for z in np.arange(z0, -3545, -17.0):
        x, z = R(z + rt.uniform(-3, 3), side * rt.uniform(12.2, 13.4)); 
        if min(math.hypot(x - a, z - b) for a, b in _placed) > 6 and min(seg_d(p, np.array(x), np.array(z)) - w / 2 for p, w in ROADS + PATHS) > 1.5 and not (side > 0 and -3245 < z < -3216) and rt.random() < .6: TREES.append((str(rt.choice(["birch_bare", "birch_a", "birch_c", "broad_c"])), x, z, float(rt.uniform(.62, .8)))); _placed.append((x, z))

plan = dict(rect=RECT, y=Y0, far_lights=json.load(open(f"{DATA}/plan.json")).get("far_lights", []), houses=[], clusters=[], many=[], boxes=[], lamps=[], halos=[], trees=[], ground=[])
rnd = lambda *a: [round(float(q), 3) for q in a]
mask = np.zeros((NZ, NX, 4)); mx, mz = np.meshgrid(RECT[0] + (np.arange(NX) + .5) * PX, RECT[1] + (np.arange(NZ) + .5) * PX); md = mx - rx(mz)


def seg_d(pts, x, z):
    best = np.full(np.shape(x), 1e9)
    for (ax, az), (bx, bz) in zip(pts[:-1], pts[1:]):
        dx, dz = bx - ax, bz - az; t = np.clip(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1); best = np.minimum(best, np.hypot(x - ax - dx * t, z - az - dz * t))
    return best


def rect_d(cx, cz, w, d, yaw):
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw)); dx, dz = mx - cx, mz - cz; u, v = np.abs(dx * c - dz * s) - w / 2, np.abs(dx * s + dz * c) - d / 2
    return np.hypot(np.maximum(u, 0), np.maximum(v, 0)) + np.minimum(np.maximum(u, v), 0)


def paint(ch, d, soft=.5, k=1.0): mask[..., ch] = np.maximum(mask[..., ch], k * (1 - ss(-soft, soft, d)))
def stamp(x, z, w, d, yaw, tall, y=0.0): plan["boxes"].append(rnd(x, Y0 + y + tall / 2, z, w, tall, d, yaw))


# ---------- маска
for p, w in ROADS: paint(0, seg_d(p, mx, mz) - w / 2); paint(1, seg_d(p, mx, mz) - w / 2 - .9, .9, .85); paint(2, seg_d(p, mx, mz) - w / 2 - .5, .6)
for p, w in PATHS: d = seg_d(p, mx, mz); paint(1, d - w / 2, .55); paint(2, d - w / 2, .5)
for x, z, a, b in DIRT: d = (np.hypot((mx - x) / a, (mz - z) / b) - 1) * min(a, b); paint(1, d, 2.0, .9); paint(2, d + .4, 1.6, .95)
for h in HOUSES:
    w, t, dd = size(h); d = rect_d(h[2], h[3], w, dd, h[4]); paint(0, d - 1.1, .35, .9); paint(1, d - 2.2, 1.2, .8); paint(2, d - 1.6, .7)
    for i in range(h[5]): x, z = at_house(h, i, 0, 3.0); x2, z2 = at_house(h, i, 0, 7.5); d = seg_d([(x, z), (x2, z2)], mx, mz); paint(0, d - 1.5); paint(2, d - 1.8)
inz = ss(-3126, -3130, mz) * ss(-3554, -3550, mz); ad = np.abs(md)
mask[..., 0] = np.maximum(mask[..., 0], inz * (ad > 4.0) * (1 - ss(6.35, 6.75, ad))); mask[..., 1] = np.maximum(mask[..., 1], inz * (ad > 6.0) * (1 - ss(8.2, 9.6, ad)) * .9); mask[..., 2] = np.maximum(mask[..., 2], inz * (1 - ss(8.4, 9.4, ad)))


# ---------- высота покрытия
def top_h(x, z):
    x, z = np.asarray(x, float), np.asarray(z, float); d = x - rx(z); a = np.abs(d); y = ry(z); g = land_h(x, z) + .03; on = ss(-3126, -3130, z) * ss(-3554, -3550, z)
    dip = 1.0
    for s, zs in zip((-1, 1), CROSS):
        for c in zs:
            w = np.abs(z - c); same = d * s > 0; dip = np.where(same, np.minimum(dip, ss(2.7, 4.3, w)), dip)
            ramp = y - .02 + (8.80 - y + .02) * ss(6.0, 15.0, a) - np.maximum(w - 2.9, 0) * .5; g = np.where(same & (a > 4) & (a < 26), np.maximum(g, ramp), g)
    side = y - .02 + .10 * dip - np.maximum(a - 6.6, 0) * .45; return np.where((a < 14) & (on > .5), np.maximum(g, side), g)


SHADOW, BOXES = [], []
t0 = time.time()
for h in HOUSES:
    w, t, dd = size(h); nine = h[1] == 9; L = w / h[5]; rot = rot_y(h[4]); P = []; rg = np.random.default_rng(abs(hash(("abcdefg".index(h[0]) + 3) * 7919)))
    house_mesh = Mesh(); far = []
    lits = [1.0 if rg.random() < .72 else 0.0 for _ in range(h[5])]
    if h[0] in "abc": lits[0] = 1.0
    for i in range(h[5]):
        bays = house.BAYS9 if nine else house.BAYS5; n = len(bays); J = {0, 4} if nine else ({0, 4} if rg.random() < .7 else {1, 4})
        pl = (house.plan_facade(rg, bays, h[1], J, 2, nine), house.plan_facade(rg, bays, h[1], {0, 4} if nine else {0, 1, 4} if i % 2 else {0, 3, 4}, -1, nine))
        first, last = i == 0, i == h[5] - 1; off = rot @ v3(i * L - w / 2, 0, 0)
        entry = dict(name=f"{h[0]}{i}", at=rnd(h[2] + off[0], Y0 - .03, h[3] + off[2]), yaw=h[4], lods=[])
        if WHAT in ("all", "houses"):
            for lod in ((1, 2) if nine else (0, 1, 2)):
                m = house.section(rg, h[6], lod, first, last, pl, h[1], nine, lits[i], h[7], ladder=(i == 0 and h[0] in "bcg"), num=i); 
                if lod < 2: m.bake(rays=28 if lod == 0 else 20)
                if lod == 2:
                    m.bake(rays=12); house_mesh.push((i * L - w / 2, 0, 0)); house_mesh.add(m); house_mesh.pop()
                else: tr = m.write(f"{OUT}/h_{h[0]}{i}_{lod}.bin"); print("дом", h[0], i, "lod", lod, tr, "%.0f c" % (time.time() - t0), flush=True)
        entry["lods"] = [1] if nine else [0, 1]; plan["houses"].append(entry)
        for s, k in ((lits[i], i),):
            if s: x, z = at_house(h, i, 0, .42); plan["halos"].append(rnd(x, Y0 + 2.33, z, .55, 1)); x, z = at_house(h, i, 0, 1.0); d2 = (mx - x) ** 2 + (mz - z) ** 2; mask[..., 3] = np.maximum(mask[..., 3], np.sqrt(np.clip(2.6 * 2.3 / (d2 + 2.3 ** 2) ** 1.5 * 2.3 / 4 * (rect_d(h[2], h[3], w, dd, h[4]) > -.6), 0, 1)))
    if WHAT in ("all", "houses"): print("дом", h[0], "даль", house_mesh.write(f"{OUT}/h_{h[0]}_2.bin"))
    plan["ground"].append(dict(name=f"h_{h[0]}_2", at=rnd(h[2], Y0 - .03, h[3]), yaw=h[4]))
    BOXES.append((h, w, t, dd)); SHADOW.append((v3(h[2], Y0 + t / 2 - .5, h[3]), (w - .1, t + .9, dd - .1), h[4]))
    stamp(h[2], h[3], w, dd, h[4], t)
json.dump([h[0] for h in HOUSES], open(f"{OUT}/names.json", "w"))

# ---------- мелочь
SOLID = {props.stop: (5.4, 2.4, 2.0), props.hut: (4.6, 4, 4.4), props.bins: (6, 1.4, 2.6), props.rocket: (1.8, 4, 1.8), props.bench: (1.9, .8, .5), props.slab: (2.8, .3, 1.4), props.board: (1.7, 2, .2), props.bollard: (.3, .45, .3)}
for name, items in CLUSTERS.items():
    cx, cz = np.mean([q[1] for q in items]), np.mean([q[2] for q in items]); rad = 0
    for lod in (0, 1):
        m = Mesh()
        for k, (f, x, z, yaw, y) in enumerate(items):
            m.push((x - cx, y, z - cz), rot_y(yaw)); q = f(lod); m.add(q); m.pop(); rad = max(rad, math.hypot(x - cx, z - cz) + 3)
        if WHAT in ("all", "props"): m.bake(rays=24 if lod == 0 else 16, reach=2.5); print("кучка", name, lod, m.write(f"{OUT}/p_{name}_{lod}.bin"), "%.0f c" % (time.time() - t0), flush=True)
    plan["clusters"].append(dict(name=f"p_{name}", at=rnd(cx, Y0 - .03, cz), radius=round(rad, 1)))
    for f, x, z, yaw, y in items:
        if f in SOLID: w, t, d = SOLID[f]; stamp(x, z, w, d, yaw, t, y)
for z, d in ((-3234, 9.6), (-3240.5, 10.4)): x, _ = R(z, d); stamp(x, z, 3.3, 2.5, -88, 2.9); SHADOW.append((v3(x, Y0 + 1.4, z), (3.2, 2.7, 2.4), -88)); paint(2, rect_d(x, z, 3.4, 2.6, -88) - .3, .4)
x, _ = R(-3223, 8.0); SHADOW += [(v3(x + .9, Y0 + 1.5, -3223), (.2, 2.4, 5.2), 0), (v3(x, Y0 + 2.75, -3223), (2.6, .2, 5.9), 0)]
stamp(26 - 17 + 0, -3197, 34, 6.2, 178, 2.9); SHADOW.append((v3(9, Y0 + 1.4, -3197), (33.9, 2.7, 6), 178)); paint(2, rect_d(9, -3197, 34, 6.4, 178) - .3)
for i in range(6): x, z = 6 + i * 3.7 + .3 * (i % 2), -3223 - .4 * (i % 3); stamp(x, z, 3.0, 5.6, [2, -3, 1, 0, 5, -2][i], 2.1); SHADOW.append((v3(x, Y0 + 1, z), (2.7, 2, 5.5), [2, -3, 1, 0, 5, -2][i])); paint(2, rect_d(x, z, 3.0, 5.6, 0) - .3)
stamp(181, -3282, 12, 9, -70, 5.6); SHADOW.append((v3(181, Y0 + 2.8, -3282), (11.8, 5.6, 8.8), -70)); paint(2, rect_d(181, -3282, 15, 13, -70) - .5); paint(1, rect_d(181, -3282, 16, 14, -70) - .5, 1.5); stamp(7, -3357.6, 17, 3, 0, 2.2); stamp(145.4, -3258.5, 3, 10, 0, 2.2); paint(2, rect_d(7, -3357.6, 17.4, 3.4, 0)); paint(2, rect_d(145.4, -3258.5, 3.4, 10.4, 0))
for x, z, yaw in ((127, -3244, -60), (76.5, -3462, 80)): SHADOW.append((v3(x, Y0 + 2, z), (4.3, 3.9, 4.1), yaw)); paint(2, rect_d(x, z, 4.6, 4.4, yaw) - .3)
kx, _ = R(-3234, 7.6); mask[..., 3] = np.maximum(mask[..., 3], np.sqrt(np.clip(1.5 * 5 / ((mx - kx) ** 2 + (mz + 3234) ** 2 + 4) ** 1.5, 0, 1)))

# ---------- теплотрасса, заборы, фонари, бордюры
if WHAT in ("all", "props"):
    for lod in (0, 1):
        for k, (a, b) in enumerate(((0, 4), (3, 9), (8, 11))):
            q = PIPE[a:b]; c = np.mean([(p[0], p[2]) for p in q], 0); m = props.pipes(lod, [(p[0] - c[0], p[1], p[2] - c[1]) for p in q]); m.bake(rays=16, reach=2.0); print("трубы", k, lod, m.write(f"{OUT}/p_pipe{k}_{lod}.bin"), flush=True)
for k, (a, b) in enumerate(((0, 4), (3, 9), (8, 11))):
    q = PIPE[a:b]; c = np.mean([(p[0], p[2]) for p in q], 0); plan["clusters"].append(dict(name=f"p_pipe{k}", at=rnd(c[0], Y0 - .03, c[1]), radius=round(max(math.hypot(p[0] - c[0], p[2] - c[1]) for p in q), 1)))
for p, q in zip(PIPE[:-1], PIPE[1:]):
    if p[1] < 2 and q[1] < 2: L = math.hypot(q[0] - p[0], q[2] - p[2]); stamp((p[0] + q[0]) / 2, (p[2] + q[2]) / 2, L, 1.4, math.degrees(math.atan2(-(q[2] - p[2]), q[0] - p[0])), 1.1)
many = {}
def put(kind, x, y, z, yaw, tilt=(0, 0)): many.setdefault(kind, []).append(rnd(x, y, z, yaw, *tilt))
for k, (a, b) in enumerate(FENCES):
    L = math.hypot(b[0] - a[0], b[1] - a[1]); n = int(L / 3); yaw = math.degrees(math.atan2(-(b[1] - a[1]), b[0] - a[0]))
    for i in range(n):
        if r0.random() < (.05 if k else .02): continue
        t = i / n; x, z = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t; put(f"fence{r0.integers(3)}", x, float(land_h(x, z)) + .05, z, yaw + r0.normal(0, .6), (r0.normal(0, 1.2), r0.normal(0, .5)))
    x, z = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2; stamp(x, z, L, .2, yaw, 2.3); SHADOW.append((v3(x, float(land_h(x, z)) + 1.2, z), (L, 2.3, .08), yaw)); paint(2, seg_d([a, b], mx, mz) - .15, .3)
for z, s, on in LAMPS:
    x, _ = R(z, s * 7.15); y = float(top_h(x, z)) - .05; yaw = -90 * s; put("lamp", x, y, z, yaw, (r0.normal(0, .5), r0.normal(0, .5))); stamp(x, z, .3, .3, 0, 5)
    if on: plan["lamps"].append(rnd(x - s * 1.98, y + 8.33, z, 1)); plan["halos"].append(rnd(x - s * 1.98, y + 8.33, z, 1, 0))
for x, z, yaw, on in YARD_LAMPS:
    y = float(top_h(x, z)) - .05; q = rot_y(yaw) @ v3(0, 0, 1.98); put("lamp", x, y, z, yaw); stamp(x, z, .3, .3, 0, 5)
    if on: plan["lamps"].append(rnd(x + q[0], y + 8.33, z + q[2], 0)); plan["halos"].append(rnd(x + q[0], y + 8.33, z + q[2], 1, 0))
# люки, провода между домами, вороны
for x, z in ((73.2, -3232), (70.8, -3290), (58, -3207.6), (26, -3207.2), (40, -3316.6), (8, -3315.6), (118.6, -3284), (130, -3370), (72, -3400), (113, -3478), R(-3268, 5.7), R(-3344, -5.7), R(-3425, 5.7)): put("hatch", x, float(top_h(x, z)) + .012, z, r0.uniform(0, 90))
crow = lambda x, y, z, yaw: put("crow", x, y, z, yaw + r0.normal(0, 25))
WIRES = [((58, 16.2, -3270), (124, 16.0, -3300), 2.2, 2), ((54, 16.2, -3265), (40, 16.2, -3326), 1.6, 2), ((26, 16.2, -3336), (56, 16.2, -3392), 1.5, 1), ((60, 16.2, -3440), (124, 16.2, -3476), 2.0, 2), ((133, 16.2, -3300), (163, 26.5, -3398), 2.4, 1), ((127, 4.4, -3246), (131, 15.2, -3266), .5, 2)]
for k, (a, b, sag, n) in enumerate(WIRES):
    a, b = v3(*a), v3(*b); a[1] += Y0; b[1] += Y0; L = math.hypot(b[0] - a[0], b[2] - a[2]); yaw = math.degrees(math.atan2(-(b[2] - a[2]), b[0] - a[0])); name = f"p_wire{k}"
    if WHAT in ("all", "props"):
        for lod in (0, 1): m = Mesh(); m.push(((a - b) * (.5, 0, .5)), rot_y(yaw)); m.add(props.wire(lod, L, a[1] - b[1], sag, n)); m.pop(); m.write(f"{OUT}/{name}_{lod}.bin")
    c = (a + b) / 2; plan["clusters"].append(dict(name=name, at=rnd(c[0], a[1], c[2]), radius=round(L / 2, 1)))
    for t in sorted(r0.normal(r0.uniform(.3, .7), 2.2 / L, [6, 4, 2, 7, 0, 1][k])): crow(*(a + (b - a) * t - (0, 4 * sag * t * (1 - t) - .01, 0)), yaw + r0.choice([0, 180]) )
for h, n in ((A, 3), (CH, 2), (FH, 4)):
    for _ in range(n): q = rot_y(h[4]) @ v3(r0.uniform(-15, 15), 0, size(h)[2] / 2 + .25); crow(h[2] + q[0], Y0 + size(h)[1] + .02, h[3] + q[2], h[4])
for s, zs in zip((-1, 1), CROSS):
    z = -3130.0
    while z > -3550:
        gap = min(abs(z - .5 - c) for c in zs)
        if gap > 3.4 and r0.random() > .015:
            x, _ = R(z, s * 4.36); x2, _ = R(z - 1, s * 4.36); white = (-3246 < z < -3214 and s > 0) and int(-z) % 2; put("curbw" if white else "curb", x, float(ry(z)) + r0.normal(-.012, .012), z, 90 + math.degrees(math.atan2(x2 - x, 1.0)) * -1 + r0.normal(0, .5), (r0.normal(0, 1.0), r0.normal(0, .4)))
        z -= 1.0
if WHAT in ("all", "props"):
    for kind, f in dict(lamp=props.lamp, curb=props.curb, curbw=lambda l: props.curb(l, True), fence0=lambda l: props.fence(l, 0), fence1=lambda l: props.fence(l, 1), fence2=lambda l: props.fence(l, 2), hatch=props.hatch, crow=props.crow).items():
        for lod in ((0,) if "curb" in kind or kind == "hatch" else (0, 1)): m = f(lod); m.bake(rays=24, reach=1.5); print(kind, lod, m.write(f"{OUT}/m_{kind}_{lod}.bin"))
plan["many"] = [dict(name=f"m_{k}", items=v) for k, v in many.items()]
for k, x, z, s in TREES: plan["trees"].append([k] + rnd(x, float(land_h(x, z)), z, s))
rb = np.random.default_rng(8); B = []
def bush(x, z, a=.6, b=1.1): B.append(rnd(x, z, rb.integers(6), rb.uniform(a, b)))
for h in HOUSES:  # палисадники и под окнами
    for i in range(h[5]):
        for lx in rb.uniform(3, 12, 5): bush(*at_house(h, i, lx, rb.uniform(2.6, 6.5)))
        for lx in rb.uniform(-7, 7, 4): x, z = at_house(h, i, lx, 0); q = rot_y(h[4]) @ v3(0, 0, -size(h)[2] - rb.uniform(2.6, 7)); bush(x + q[0], z + q[2])
for a, b in FENCES:
    for t in rb.random(int(math.dist(a, b) / 3.5)): bush(a[0] + (b[0] - a[0]) * t + rb.normal(0, 1.2), a[1] + (b[1] - a[1]) * t + rb.normal(0, 1.2), .7, 1.4)
for z in rb.uniform(-3550, -3115, 110): bush(*R(z, rb.choice([-1, 1]) * rb.uniform(10, 19)), .5, 1.1)
for p, _ in ROADS + PATHS:
    for a, b in zip(p[:-1], p[1:]):
        for t in rb.random(int(math.dist(a, b) / 7)): bush(a[0] + (b[0] - a[0]) * t + rb.normal(0, 5), a[1] + (b[1] - a[1]) * t + rb.normal(0, 5), .5, 1.2)
for _ in range(14):  # куртины на пустыре
    cx, cz = rb.uniform(-60, 220), rb.uniform(-3540, -3125)
    for _ in range(9): bush(cx + rb.normal(0, 4), cz + rb.normal(0, 4), .7, 1.4)
plan["bushes"] = B
write_shadow(f"{OUT}/shadow.bin", SHADOW)

# ---------- даль: коробки и те окна, что светятся, одной сеткой
if WHAT in ("all", "houses"):
    m = Mesh(); cx, cz = 90.0, -3335.0; far_lights = []
    for h, w, t, dd in BOXES:
        m.push((h[2] - cx, 0, h[3] - cz), rot_y(h[4])); m.seed = .5; m.box((-w / 2, 0, -dd / 2), (w / 2, t, dd / 2), h[6]["lay"], tuple(.8 * q for q in h[6]["tint"]), "xXYzZ"); rg = np.random.default_rng(ord(h[0]))
        o = {5: 1.0, 9: 1.4}[h[1]]
        for k in range(h[5]): q = -w / 2 + (k + .5) * w / h[5]; m.box((q - 1.4 * o, t, -1.5), (q + 1.4 * o, t + 1.9 * o, 1.5), CONC, (.15, .145, .14), "xXYzZ")
        for _ in range(2 if h[1] == 9 else 1): far_lights.append(rnd(h[2] + rg.uniform(-.35, .35) * w * math.cos(math.radians(h[4])), Y0 + house.F0 + (rg.integers(1, h[1]) + .55) * house.H, h[3] + max(w * abs(math.sin(math.radians(h[4]))), dd) / 2 + 2, rg.uniform(.5, 1)))
        m.pop()
    m.tube([(181 - cx + 1.5, 0, -3282 - cz - 5.9), (181 - cx + 1.5, 27, -3282 - cz - 5.9)], .6, METAL, (.10, .085, .07), 5); plan["far_lights"] = far_lights
    print("даль", m.write(f"{OUT}/far.bin"))

# ---------- земля: полоса у дороги со своим профилем и сетка дворов
def ground_mesh(P, idx, name):
    """P: (n, 3) мировые точки."""
    used = np.unique(idx); re = np.full(len(P), -1); re[used] = np.arange(len(used)); P = P[used]; idx = re[idx]; c = np.array([P[:, 0].mean(), 0, P[:, 2].mean()]); e = .25
    n = np.stack([top_h(P[:, 0] - e, P[:, 2]) - top_h(P[:, 0] + e, P[:, 2]), 0 * P[:, 0] + 2 * e, top_h(P[:, 0], P[:, 2] - e) - top_h(P[:, 0], P[:, 2] + e)], -1); n /= np.linalg.norm(n, axis=1, keepdims=True)
    m = Mesh(); m.raw(P - c, n, X, P[:, [0, 2]], idx, 0, (0, 0, 0)); tr = m.write(f"{OUT}/{name}.bin"); plan["ground"].append(dict(name=name, at=rnd(*c), yaw=0, ground=1)); return tr


def solid_at(x, z):
    u, v = np.clip(((x - RECT[0]) / PX).astype(int), 0, NX - 1), np.clip(((z - RECT[1]) / PX).astype(int), 0, NZ - 1); return np.maximum(mask[v, u, 0], mask[v, u, 1])


total = 0; D = np.array([4.42, 5.4, 6.55, 7.2, 8.0, 9.0, 10.5, 12.0, 14.0]); Zs = np.arange(-3554.0, -3125.9, 1.0)
for s in (-1, 1):
    for a in range(0, len(Zs) - 1, 107):
        zz = Zs[a:a + 108]; zg, dg = np.meshgrid(zz, D, indexing="ij"); xg = rx(zg) + s * dg; P = np.stack([xg, top_h(xg, zg), zg], -1).reshape(-1, 3); nd = len(D); I = []
        for i in range(len(zz) - 1):
            for j in range(nd - 1):
                k = i * nd + j; q = [k, k + 1, k + nd, k + nd + 1]; w = solid_at(np.linspace(P[q[0], 0], P[q[1], 0], 4), np.full(4, zz[i] + .5)).max()
                if w > .02: I += [k, k + 1, k + nd, k + 1, k + nd + 1, k + nd] if s > 0 else [k, k + nd, k + 1, k + 1, k + nd, k + nd + 1]
        I = np.array(I).reshape(-1, 3); f = np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]])[:, 1] > 0; I[f] = I[f][:, ::-1]  # лицом вверх: в Godot обход по часовой
        if len(I): total += ground_mesh(P, I.ravel(), f"g_road{'lr'[s > 0]}{a // 107}")
St = 2.0; gx = np.arange(RECT[0], RECT[0] + RECT[2] + .1, St); gz = np.arange(RECT[1], RECT[1] + RECT[3] + .1, St)
for bx in range(0, len(gx) - 1, 53):
    for bz in range(0, len(gz) - 1, 57):
        xs, zs = gx[bx:bx + 54], gz[bz:bz + 58]; I = []; zg, xg = np.meshgrid(zs, xs, indexing="ij")
        dd = xg - rx(zg); xg = np.where((np.abs(dd) < 14) & (np.abs(dd) > 11), rx(zg) + 13.98 * np.sign(dd), xg); P = np.stack([xg, top_h(xg, zg), zg], -1).reshape(-1, 3); nx = len(xs)
        for i in range(len(zs) - 1):
            for j in range(nx - 1):
                k = i * nx + j; q = np.array([k, k + 1, k + nx, k + nx + 1]); c = P[q].mean(0)
                if abs(c[0] - rx(c[2])) < 14: continue
                u, v = np.meshgrid(np.linspace(xs[j], xs[j + 1], 5), np.linspace(zs[i], zs[i + 1], 5))
                if solid_at(u, v).max() > .02 and not any(abs(rot_y(-h[4]) @ v3(c[0] - h[2], 0, c[2] - h[3]))[0] < w / 2 - 2 and abs(rot_y(-h[4]) @ v3(c[0] - h[2], 0, c[2] - h[3]))[2] < d2 / 2 - 2 for h, w, _, d2 in BOXES): I += [k, k + 1, k + nx, k + 1, k + nx + 1, k + nx]
        if I: I = np.array(I).reshape(-1, 3); f = np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]])[:, 1] > 0; I[f] = I[f][:, ::-1]; total += ground_mesh(P, I.ravel(), f"g_yard{bx // 53}{bz // 57}")
print("земля, треугольников", total)
open(f"{OUT}/mask.raw", "wb").write((np.clip(mask, 0, 1) * 255 + .5).astype("u1").tobytes()); plan["mask"] = [NX, NZ]
json.dump(plan, open(f"{DATA}/plan.json", "w"), ensure_ascii=False, separators=(",", ":"))
print("готово %.0f c" % (time.time() - t0), "ламп", len(plan["lamps"]), "деревьев", len(TREES))
