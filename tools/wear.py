"""Маски износа: где деталь проступает ржавчиной, царапинами и пятнами и в каком порядке.

Одна картинка на все стадии. R — ржавчина, G — царапины и сколы, B — пятна, A — рыжие подтёки от ржавчины: 1 — проступит первым, 0 — никогда.
Шейдер godot/vehicle/wear.gdshaderinc сравнивает её с уровнем детали, мелкая фактура лежит в плитках wear_rust.png и wear_tile.png
(их рисует tools/make_wear.py). Крупный рисунок считается по месту точки на машине: низ, арки, стыки, жёлоб, петли, рамки окон,
поэтому он не рвётся на швах развёртки, а левый и правый борт не повторяют друг друга.

feel() и unwrap() работают в Blender (зовут build_body.py и build_units.py), compose() — чистый numpy. Чтобы подбирать рисунок без сборки:
WEAR_KEEP=папка при сборке сохранит точки, потом python3 tools/wear.py <файл.npz> <картинка.png>.
"""
import math, os, sys, struct, zlib
from concurrent.futures import ThreadPoolExecutor
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import uaz452 as U

# Слот → род поверхности: краска снаружи, краска внутри, чёрная навеска, диск, железо снизу, мастика, войлок
KIND = {"paint": 1, "bay": 1, "clean": 2, "gloss": 3, "satin": 3, "disc": 4, "black": 3, "steel": 5, "frame": 5, "cast": 5, "chrome": 5, "iron": 5,
        "cover": 5, "red": 5, "lead": 5, "rust": 5,
        "mastic": 6, "felt": 7, "alu": 8, "zinc": 8, "copper": 8, "brass": 8}
PLACE = {1: 1.0, 2: .45, 3: .9, 4: 1.1, 5: .32, 6: .22, 7: .3, 8: .3}     # сколько места в общей развёртке; остальному — .05
# Уровень (доля от 15) → доля площади, где дефект уже виден. По фото брошенной машины: краска цела на 85–90 %, ржавчина — редкие крупные очаги.
# Строка с 1.25 — запас за последним уровнем: он нужен полям вокруг очага (шлифовка и шпаклёвка шире ржавчины).
SHARE = {"body": [(0, 0), (.2, .0006), (1 / 3, .0025), (.4, .0070), (8 / 15, .0130), (10 / 15, .029), (11 / 15, .038), (13 / 15, .060), (1, .110), (1.25, .17)],
         "hang": [(0, 0), (1 / 3, .001), (10 / 15, .010), (1, .035), (1.25, .06)],                      # бамперы, решётка: чёрные, потёртые
         "disc": [(0, 0), (1 / 3, .03), (10 / 15, .20), (1, .50), (1.25, .60)],
         "iron": [(0, 0), (1 / 3, .06), (10 / 15, .28), (1, .62), (1.25, .75)],
         "peel": [(0, 0), (.2, .003), (1 / 3, .009), (8 / 15, .027), (10 / 15, .046), (1, .110), (1.25, .16)],
         "stain": [(0, 0), (.2, .015), (1 / 3, .05), (8 / 15, .15), (10 / 15, .25), (1, .45), (1.25, .55)]}
SPAN = .8                        # уровень t виден, где маска больше 1 − SPAN·t (так же в wear.gdshaderinc)


# ------------------------------------------------------------------ Blender: развёртка и точки поверхности
def slots(objs, mats):
    """Род каждой грани, пока материалы ещё не запечены. Железо внутри салона (каркасы сидений, канты) не ржавеет."""
    own = {m.name: k for k, m in mats.items()}
    def kind(o, p):
        k = KIND.get(own.get(o.data.materials[p.material_index].name), 0)
        if k in (5, 6, 8) and o.name == "Body":
            c = o.matrix_world @ p.center                                    # оси Blender: вперёд −y, вверх z
            if abs(c.x) < .90 and -2.0 < c.y < 2.02 and c.z > .665:
                return 0
        return k
    return {o.name: [kind(o, p) for p in o.data.polygons] for o in objs}


def unwrap(objs, kinds, size):
    """Вторая развёртка, общая на кузов, двери, кожух и диск: у гладких слотов своего места в атласе почти нет.
    Место получают только поверхности, у которых бывает износ."""
    import bpy, meshkit as mk
    places = [o.matrix_world.copy() for o in objs]
    bpy.ops.object.select_all(action="DESELECT")
    for k, o in enumerate(objs):
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
        layer = o.data.uv_layers.new(name="Wear")
        o.data.uv_layers.active = layer
        layer.data.foreach_set("uv", [0.0] * (2 * len(o.data.loops)))
        o.data.polygons.foreach_set("select", [q > 0 for q in kinds[o.name]])
        o.matrix_world = o.matrix_world.Translation((3.0 * k, 0, 0))
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    def edit(work):
        bpy.context.tool_settings.mesh_select_mode = (False, False, True)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.uv.select_all(action="SELECT")                               # видны только выделенные грани: остальные остаются в нуле
        work()
        bpy.ops.object.mode_set(mode="OBJECT")
    def first():
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0, area_weight=.3, scale_to_bounds=False)
        bpy.ops.uv.average_islands_scale()
    edit(first)
    for o in objs:
        mk.scale_islands(o, [PLACE.get(k, 0) for k in kinds[o.name]])
    edit(lambda: bpy.ops.uv.pack_islands(rotate=True, margin_method="ADD", margin=2 / size, shape_method="CONCAVE"))
    for o, w in zip(objs, places):
        o.matrix_world = w
        o.data.uv_layers.active_index = 0
        o.data.uv_layers[0].active_render = True


def feel(objs, kinds, size, layer, apart=(), hide=()):
    """Точка, нормаль, род и закрытость поверхности для каждой точки картинки. apart — кого отодвинуть, чтобы не затенял остальных."""
    import bpy
    sc = bpy.context.scene
    sc.render.engine, sc.cycles.device, sc.cycles.use_denoising, sc.render.bake.margin = "CYCLES", "CPU", False, 0
    mats, kept, shift = {}, [], {}
    for k in sorted({q for o in objs for q in kinds[o.name]}):
        m = mats[k] = bpy.data.materials.new("Wear%d" % k)
        m.use_nodes = True
        t = m.node_tree
        t.nodes.clear()
        new = lambda kind, **kw: [n := t.nodes.new("ShaderNode" + kind), [setattr(n, a, b) for a, b in kw.items()]][0]
        geo, em, out, goal = new("NewGeometry"), new("Emission"), new("OutputMaterial"), new("TexImage")
        t.links.new(em.outputs[0], out.inputs[0])
        t.nodes.active = goal
        sp, cn = new("SeparateXYZ"), new("CombineXYZ")                       # нормаль: x, y и род со знаком z
        t.links.new(geo.outputs["Normal"], sp.inputs[0])
        t.links.new(sp.outputs[0], cn.inputs[0]); t.links.new(sp.outputs[1], cn.inputs[1])
        up = new("Math", operation="GREATER_THAN"); t.links.new(sp.outputs[2], up.inputs[0]); up.inputs[1].default_value = 0
        kind = new("Math", operation="MULTIPLY_ADD"); t.links.new(up.outputs[0], kind.inputs[0]); kind.inputs[1].default_value = .5; kind.inputs[2].default_value = k + 1
        t.links.new(kind.outputs[0], cn.inputs[2])
        ca = new("CombineXYZ")
        for i, d in enumerate((.030, .13)):
            ao = new("AmbientOcclusion", samples=16); ao.inputs["Distance"].default_value = d
            t.links.new(ao.outputs["AO"], ca.inputs[i])
        bev, dot = new("Bevel", samples=8), new("VectorMath", operation="DOT_PRODUCT")
        bev.inputs["Radius"].default_value = .008
        t.links.new(bev.outputs[0], dot.inputs[0]); t.links.new(geo.outputs["True Normal"], dot.inputs[1]); t.links.new(dot.outputs["Value"], ca.inputs[2])
        mats[k] = (m, t, em, goal, dict(pos=geo.outputs["Position"], nor=cn.outputs[0], dark=ca.outputs[0]))
    order = list(mats)
    for o in objs:
        me = o.data
        kept.append((o, list(me.materials), [p.material_index for p in me.polygons], me.uv_layers.active_index))
        me.materials.clear()
        for k in order:
            me.materials.append(mats[k][0])
        for p, k in zip(me.polygons, kinds[o.name]):
            p.material_index = order.index(k)
        me.uv_layers.active = me.uv_layers[layer]
    for i, o in enumerate(apart):
        shift[o.name] = 8.0 + 3.0 * i
        o.location.x += shift[o.name]
    hidden = [o for o in hide if not o.hide_render]
    for o in hidden:
        o.hide_render = True
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    got = {}
    for what in ("pos", "nor", "dark"):
        im = bpy.data.images.new("wear_" + what, size, size, float_buffer=True, alpha=True)
        im.colorspace_settings.name = "Non-Color"
        sc.cycles.samples = 6 if what == "dark" else 1
        for m, t, em, goal, outs in mats.values():
            goal.image = im
            t.links.new(outs[what], em.inputs[0])
        bpy.ops.object.bake(type="EMIT")
        px = np.empty(size * size * 4, np.float32)
        im.pixels.foreach_get(px)
        got[what] = px.reshape(size, size, 4)[..., :3].copy()
        bpy.data.images.remove(im)
    for o, ms, index, active in kept:
        o.data.materials.clear()
        for m in ms:
            o.data.materials.append(m)
        for p, k in zip(o.data.polygons, index):
            p.material_index = k
        o.data.uv_layers.active_index = active
    for o in apart:
        o.location.x -= shift[o.name]
    for o in hidden:
        o.hide_render = False
    for m, *_ in mats.values():
        bpy.data.materials.remove(m)
    code = got["nor"][..., 2]
    on = code > .9
    for step in ((0, 1), (0, -1), (1, 0), (-1, 0)) * 3:                        # поля вокруг островков: точки соседа, а не среднее — род поверхности дробным не бывает
        new = np.roll(on, step, (0, 1)) & ~on
        for v in got.values():
            v[new] = np.roll(v, step, (0, 1))[new]
        on |= new
    kind = np.where(on, np.floor(code + .01) - 1, 0).astype(np.int8)
    n = got["nor"][..., :2]
    nz = np.sqrt(np.clip(1 - n[..., 0] ** 2 - n[..., 1] ** 2, 0, 1)) * np.where(code - np.floor(code + .01) > .25, 1, -1)
    p = got["pos"]
    return dict(on=on, kind=kind, pos=np.dstack([p[..., 0], p[..., 2], -p[..., 1]]).astype(np.float32),      # дальше — оси игры
                nor=np.dstack([n[..., 0], nz, -n[..., 1]]).astype(np.float32), dark=got["dark"].astype(np.float32))


def make(objs, kinds, size, layer, path, apart=(), hide=()):
    d = feel(objs, kinds, size, layer, apart, hide)
    if os.environ.get("WEAR_KEEP"):
        np.savez(os.path.join(os.environ["WEAR_KEEP"], os.path.basename(path)[:-4] + "_%d.npz" % size), **d)
    save(path, compose(d))
    print("WEAR %s %d: занято %.0f%% картинки" % (os.path.basename(path), size, 100 * d["on"].mean()))


# ------------------------------------------------------------------ Рисунок
def soft(v, a, b):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def near(d, r):
    return np.exp(-np.abs(d) / r)


def noise(p, step, seed):
    """Гладкий шум со средним 0,5 по точкам p (N × 3); step — размер пятна, м."""
    lat = np.random.default_rng(seed).random((32, 32, 32), np.float32)
    def part(q):
        q = q / step + seed * 7.31
        i = np.floor(q).astype(np.int32)
        f = (q - i).astype(np.float32)
        f = f * f * (3 - 2 * f)
        a, b = i & 31, (i + 1) & 31
        g = 1 - f
        x0, x1, y0, y1, z0, z1 = a[:, 0], b[:, 0], a[:, 1], b[:, 1], a[:, 2], b[:, 2]
        return ((lat[x0, y0, z0] * g[:, 0] + lat[x1, y0, z0] * f[:, 0]) * g[:, 1] + (lat[x0, y1, z0] * g[:, 0] + lat[x1, y1, z0] * f[:, 0]) * f[:, 1]) * g[:, 2] \
            + ((lat[x0, y0, z1] * g[:, 0] + lat[x1, y0, z1] * f[:, 0]) * g[:, 1] + (lat[x0, y1, z1] * g[:, 0] + lat[x1, y1, z1] * f[:, 0]) * f[:, 1]) * f[:, 2]
    with ThreadPoolExecutor(12) as run:
        return np.concatenate(list(run.map(part, np.array_split(p, max(1, len(p) // 200000)))))


def cloud(p, step, seed, octaves=3):
    """Сумма шумов, растянутая до размаха примерно 0…1."""
    s = sum(noise(p, step / 2.1 ** k, seed + k) * .55 ** k for k in range(octaves)) / sum(.55 ** k for k in range(octaves))
    return np.clip((s - .5) * 2.1 + .5, 0, 1)


STEP = .0025                     # шаг карт-проекций, м


class Plane:
    """Карта одной стороны машины: сверху вниз по ней ложатся стыки, подтёки, царапины. a — вдоль стороны, b — высота (у крыши — поперёк)."""
    def __init__(self, a0, a1, b0, b1, seed):
        self.a0, self.b0 = a0, b0
        self.n, self.m = int((a1 - a0) / STEP), int((b1 - b0) / STEP)
        self.b, self.a = [q.astype(np.float32) for q in np.mgrid[0:self.m, 0:self.n]]
        self.a, self.b = self.a * STEP + a0, self.b * STEP + b0
        self.rust, self.scuff, self.stain, self.wet, self.run = (np.zeros((self.m, self.n), np.float32) for _ in range(5))
        self.rust -= 3
        self.scuff -= 3
        self.line_ = np.zeros_like(self.rust)                                    # царапины и мелкие сколы: у них свой порог
        self.rnd = np.random.default_rng(seed)

    def patch(self, what, a, b, ra, rb, power):
        """Очаг: растёт от середины к краям; у кого power больше, тот проступает раньше и вырастает крупнее."""
        i0, i1 = [int(np.clip((b + q * 4 * rb - self.b0) / STEP, 0, self.m)) for q in (-1, 1)]
        j0, j1 = [int(np.clip((a + q * 4 * ra - self.a0) / STEP, 0, self.n)) for q in (-1, 1)]
        s = np.s_[i0:i1, j0:j1]
        what[s] = np.maximum(what[s], power - np.hypot((self.a[s] - a) / ra, (self.b[s] - b) / rb))

    def along(self, what, pts, many, long, wide, power):
        """Очаги вдоль ломаной в случайных местах; long и wide — размеры от и до."""
        r = self.rnd
        size = [math.dist(p, q) for p, q in zip(pts, pts[1:])]
        for _ in range(many):
            k = r.choice(len(size), p=np.array(size) / sum(size))
            t, (x0, y0), (x1, y1) = r.random(), pts[k], pts[k + 1]
            l, w = r.uniform(*long), r.uniform(*wide)
            flat = abs(x1 - x0) / max(size[k], 1e-9)                            # очаг вытянут вдоль кромки
            self.patch(what, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, w + (l - w) * flat, l + (w - l) * flat, r.uniform(*power))

    def chips(self, many, r0, r1, a, b, power=(.1, 1.0)):
        """Одиночные сколы на середине панели."""
        r = self.rnd
        for _ in range(many):
            q = r0 * (r1 / r0) ** r.random()
            self.patch(self.rust if r.random() < .6 else self.scuff, r.uniform(*a), r.uniform(*b), q * r.uniform(.8, 1.6), q, r.uniform(*power))

    def bleed(self):
        """Рыжие подтёки в 5–15 см вниз от очагов; краска вокруг очага отстала вместе с ним."""
        self.wet[:] = np.clip(fit(self.rust, self.rust[::3, ::3].ravel(), SHARE["body"]) * 1.15, 0, 1)
        self.run += self.drip()
        self.scuff[:] = np.maximum(self.scuff, self.rust - .45)

    def drip(self):
        """Подтёки: каждая струйка своей длины и ширины."""
        r, out, now = self.rnd, np.zeros_like(self.wet), np.zeros(self.n, np.float32)
        wave = lambda k: np.convolve(r.random(self.n + k - 1), np.hanning(k) / np.hanning(k).sum(), "valid")
        k = wave(9)
        thick = wave(161)                                                                    # местами струек много, местами нет
        run = soft(k + 1.6 * (thick - .5), *np.quantile(k, (.55, .985))).astype(np.float32)
        length = (.015 + .16 * soft(wave(15), .38, .72) * soft(wave(61), .40, .62)).astype(np.float32)
        fall = np.exp(-STEP / length)
        for q in range(self.m - 1, -1, -1):
            now = np.maximum(now * fall, self.wet[q] * run)
            out[q] = now
        return out

    def scratch(self, a, b, length, tilt, wide, when, bend=0.0):
        """Царапина: when — на каком уровне появится (0…1). Поперёк гладкий скат: порог даёт ровную тонкую черту при любой картинке."""
        n = max(3, int(length / .03))
        t = np.linspace(0, 1, n)
        x = a + t * length * math.cos(tilt)
        y = b + t * length * math.sin(tilt) + bend * t * (1 - t) * 4 + np.cumsum(self.rnd.normal(0, .0004, n))
        i0, i1 = [int(np.clip((q - self.b0) / STEP, 0, self.m)) for q in (y.min() - .012, y.max() + .012)]
        j0, j1 = [int(np.clip((q - self.a0) / STEP, 0, self.n)) for q in (x.min() - .012, x.max() + .012)]
        if i1 - i0 < 2 or j1 - j0 < 2:
            return
        A, B = self.a[i0:i1, j0:j1], self.b[i0:i1, j0:j1]
        best = np.zeros_like(A)
        for k in range(n - 1):
            dx, dy = x[k + 1] - x[k], y[k + 1] - y[k]
            u = np.clip(((A - x[k]) * dx + (B - y[k]) * dy) / max(dx * dx + dy * dy, 1e-12), 0, 1)
            d = np.hypot(A - x[k] - u * dx, B - y[k] - u * dy)
            fade = 1 - .35 * abs(2 * (k + u) / (n - 1) - 1) ** 3                       # к концам царапина мельче
            best = np.maximum(best, (1 - when) * fade * (1 - .3 * d / wide) * np.clip((wide - d) / STEP + .5, 0, 1))
        s = self.line_[i0:i1, j0:j1]
        np.maximum(s, best, out=s)

    def at(self, a, b, what):
        """Значение карты в точках (линейно)."""
        x, y = np.clip((a - self.a0) / STEP, 0, self.n - 1.01), np.clip((b - self.b0) / STEP, 0, self.m - 1.01)
        i, j = y.astype(np.int32), x.astype(np.int32)
        u, v = x - j, y - i
        return (what[i, j] * (1 - u) + what[i, j + 1] * u) * (1 - v) + (what[i + 1, j] * (1 - u) + what[i + 1, j + 1] * u) * v


def Z(X):
    return U.game(X, 0)[2]


def Y(H):
    return U.game(0, H)[1]


BOTTOM = [(Z(x), Y(h)) for x, h in U.BOTTOM][::-1]


def low_of(z):
    """Низ кузова по длине."""
    return np.interp(z, [q[0] for q in BOTTOM], [q[1] for q in BOTTOM])


def sill(z0, z1):
    return [(float(z), float(low_of(z)) + .012) for z in np.linspace(z0, z1, 8)]


def streaks(p, top, length, power):
    """Размытые вертикальные полосы налёта вниз от высоты top."""
    r = p.rnd
    wave = lambda k: np.convolve(r.random(p.n + k - 1), np.hanning(k) / np.hanning(k).sum(), "valid")
    col = soft(wave(41) + 1.2 * (wave(141) - .5), .42, .66).astype(np.float32)
    far = length * (.35 + 1.3 * soft(wave(61), .38, .62)).astype(np.float32)
    down = top - p.b
    return power * col * np.exp(-np.maximum(down, 0) / far) * soft(down, -.02, .01)


def side(sg):
    """Борт: sg 1 — левый, −1 — правый. a — z машины."""
    p = Plane(-2.36, 2.14, .30, 2.10, 11 if sg > 0 else 23)
    r = p.rnd
    arches = [[(Z(x), Y(h)) for x, h in t[:-2]] for t in (U.ARCH_FRONT, U.ARCH_REAR)]
    windows = [(Z(b), Z(a), Y(U.WIN_LO), Y(U.WIN_HI)) for a, b in U.WINDOWS]
    drip = Y(U.DRIP - 8)
    rise = p.b - low_of(p.a)
    fuel = Z(U.FUEL["left" if sg > 0 else "right"])
    # ржавчина: водосток, петли, углы окон, стойка за дверью, стык заднего угла, арки, нижняя кромка
    p.along(p.rust, [(-2.10, drip), (1.36, drip)], 8, (.081, .297), (.022, .046), (.15, 1.0))
    for X, H in ((371, 1251), (328, 709)):
        p.patch(p.rust, Z(X), Y(H), .055, .070, r.uniform(.45, .9))
    for a0, a1, b0, b1 in windows:
        for a in (a0 + .01, a1 - .01):
            p.patch(p.rust, a, b0 - .005, r.uniform(.035, .07), r.uniform(.03, .055), r.uniform(.25, 1.0))
            p.patch(p.rust, a, b1, .035, .04, r.uniform(.05, .6))
    p.patch(p.rust, Z(1345), Y(1395), .085, .105, 1.15 if sg > 0 else .95)
    p.patch(p.rust, Z(1330), Y(1720), .022, .110, .55)
    p.along(p.rust, [(Z(3873), Y(560)), (Z(3873), drip)], 3, (.108, .270), (.024, .046), (.2, .9))
    p.along(p.rust, [(Z(1935), Y(500)), (Z(1935), drip)], 2 if sg > 0 else 5, (.068, .189), (.019, .038), (.1, .8))
    p.patch(p.rust, Z(4215), Y(1350), .075, .085, .95)
    p.patch(p.rust, Z(4200), Y(655), .110, .075, 1.0)
    for t in arches:
        p.along(p.rust, t, 6, (.068, .203), (.030, .074), (.1, 1.0))
    p.along(p.rust, sill(1.55, 1.95), 2, (.068, .162), (.034, .061), (.3, .9))
    p.along(p.rust, sill(-.76, .62), 4, (.081, .297), (.030, .061), (.1, .95))
    p.along(p.rust, [(Z(x), Y(h)) for x, h in U.DOOR_LOW], 2, (.054, .162), (.024, .047), (.1, .9))
    if sg < 0:
        for X, H in ((1920, 1741), (1920, 766)):
            p.patch(p.rust, Z(X), Y(H), .045, .075, r.uniform(.5, .95))
        p.along(p.rust, [(Z(2878), Y(490)), (Z(1935), Y(490))], 2, (.081, .270), (.027, .054), (.2, .9))
    p.patch(p.rust, fuel, Y(U.FUEL["h0"]), .045, .025, .5)
    p.chips(16, .006, .026, (-2.1, 1.9), (Y(700), Y(1330)))
    # краска отстала до грунта: низ двери у арки, у ручки, под окнами, пятна на панелях
    p.patch(p.scuff, Z(640), Y(760), .080, .110, 1.0 if sg > 0 else .5)
    p.patch(p.scuff, Z(U.HANDLE["front"] - 90), Y(1235), .055, .050, .95 if sg > 0 else .6)
    p.along(p.scuff, [(Z(1290), Y(U.WIN_LO - 40)), (Z(760), Y(U.WIN_LO - 40))], 4, (.05, .13), (.014, .022), (.3, .9))
    for a0, a1, b0, b1 in windows:
        p.along(p.scuff, [(a0, b0 - .035), (a1, b0 - .035)], 3, (.05, .15), (.012, .022), (.1, .9))
    p.along(p.scuff, [(-2.1, Y(850)), (1.7, Y(850))], 6, (.015, .12), (.012, .07), (.0, .9))
    p.along(p.scuff, [(-2.1, Y(1180)), (1.7, Y(1180))], 4, (.012, .08), (.010, .05), (.0, .8))
    p.along(p.scuff, [(-2.1, drip - .04), (1.3, drip - .04)], 7, (.05, .16), (.014, .03), (.1, .8))
    p.bleed()
    for _ in range(20):                                                         # пучок от одной ветки
        a, b, tilt, when = r.uniform(-2.2, 1.6), r.uniform(.75, 1.50), r.normal(0, .10), r.uniform(.10, 1.1)
        for _ in range(r.integers(1, 5)):
            p.scratch(a + r.normal(0, .12), b + r.normal(0, .035), r.uniform(.06, .50), tilt + r.normal(0, .05), r.uniform(.0009, .0019), when + r.uniform(0, .3), r.normal(0, .02))
    for x in [U.HANDLE["front"]] + ([U.HANDLE["side"]] if sg < 0 else []):         # ногти и ключи у ручек
        for _ in range(14):
            p.scratch(Z(x) + r.uniform(-.02, .24), Y(U.HANDLE["h"]) + r.normal(-.02, .035), r.uniform(.015, .07), r.uniform(-1.2, 1.2), .0011, r.uniform(.12, 1.1))
    # налёт: полка под окнами, стойка за дверью, полосы вниз; у самого низа, у швов и у горловины — грязь
    shelf = p.b - Y(U.BELT + 30)
    p.stain += .75 * np.exp(-(shelf / .045) ** 2) + streaks(p, Y(U.BELT + 40), .42, 1.15) + .45 * streaks(p, drip, .35, 1.0)
    p.stain += 1.10 * soft(-np.abs(p.a - Z(1625)) + .31, 0, .10) * soft(p.b, Y(1330), Y(1500)) * soft(-p.b, -drip, -drip + .1)
    p.stain += .40 * near(p.b - drip, .03) + .75 * np.exp(-np.maximum(rise, 0) / .075) + .30 * near(p.a - Z(3873), .012)
    p.stain += .7 * np.exp(-((p.a - fuel) / .05) ** 2 - (np.maximum(np.abs(p.b - Y(U.FUEL["h0"]) + .05) - .05, 0) / .04) ** 2)
    return p


def end(sg):
    """Перёд (1) и зад (−1). a — x машины."""
    p = Plane(-1.0, 1.0, .30, 2.10, 37 if sg > 0 else 41)
    r = p.rnd
    b0 = Y(575 if sg > 0 else 606)
    rise = p.b - b0
    if sg > 0:
        low = Y(U.WINDSHIELD["h0"])
        p.patch(p.rust, .690, low - .050, .150, .070, 1.25)                      # угол под лобовым: самый большой очаг
        p.patch(p.rust, -.700, low - .035, .070, .040, .65)
        p.along(p.rust, [(-.60, low - .006), (.55, low - .006)], 3, (.041, .121), (.014, .027), (.1, .7))
        for q in (-1, 1):
            p.patch(p.rust, q * .669, Y(809 - 60), .045, .030, r.uniform(.4, .85))
            p.patch(p.rust, q * .80, Y(620), .070, .045, r.uniform(.5, .9))
            p.patch(p.rust, q * .45, Y(915), .030, .035, r.uniform(.1, .5))
        p.along(p.rust, [(-.85, b0 + .01), (.85, b0 + .01)], 3, (.068, .189), (.027, .047), (.1, .9))
        p.chips(14, .005, .020, (-.75, .75), (Y(700), Y(1330)))
        p.along(p.scuff, [(-.75, Y(1290)), (.75, Y(1290))], 6, (.03, .11), (.02, .045), (.0, .9))
        p.along(p.scuff, [(-.80, Y(760)), (.80, Y(760))], 6, (.03, .08), (.02, .05), (.0, .9))
    else:
        d, w = U.DOOR_REAR, U.REAR_WINDOWS
        foot, top = Y(d["h0"]), Y(d["h1"])
        for q, power in ((1, 1.0), (-1, .75)):
            p.patch(p.rust, q * .835, Y(1700), .028, .190, power)
            p.patch(p.rust, q * .810, Y(1350), .120, .050, power)
            p.patch(p.rust, q * .850, Y(690), .080, .065, power + .05)
            p.patch(p.rust, q * w["s1"] / 1000, Y(w["h0"]), .050, .040, r.uniform(.3, .9))
            p.patch(p.rust, q * w["s0"] / 1000, Y(w["h0"]), .035, .030, r.uniform(.1, .7))
            for h in U.HINGE_H["rear"]:
                p.patch(p.rust, q * .745, Y(h), .050, .050, r.uniform(.3, .85))
        p.along(p.rust, [(-.73, foot), (.73, foot)], 5, (.068, .243), (.030, .061), (.1, 1.0))
        p.along(p.rust, [(-.75, top + .02), (.75, top + .02)], 3, (.068, .216), (.019, .035), (.2, .9))
        p.along(p.rust, [(0, foot), (0, top)], 2, (.054, .135), (.016, .027), (.0, .6))
        p.chips(14, .005, .020, (-.8, .8), (Y(760), Y(1330)))
        p.along(p.scuff, [(-.80, Y(1360)), (.80, Y(1360))], 6, (.04, .12), (.018, .035), (.1, .9))
        p.along(p.scuff, [(-.80, Y(900)), (.80, Y(900))], 5, (.015, .11), (.012, .07), (.0, .9))
    p.bleed()
    for _ in range(16):
        a, b, tilt, when = r.uniform(-.8, .6), r.uniform(.6, 1.35), r.uniform(-.5, .5), r.uniform(.12, 1.1)
        for _ in range(r.integers(1, 4)):
            p.scratch(a + r.normal(0, .06), b + r.normal(0, .03), r.uniform(.05, .30), tilt + r.normal(0, .08), r.uniform(.0009, .0019), when + r.uniform(0, .3))
    if sg > 0:                                                                  # верхняя грань носа зарастает первой, вниз — полосы
        p.stain += .80 * soft(p.b, Y(1120), Y(1330)) + streaks(p, Y(1330), .28, .75)
    else:
        p.stain += .45 * np.exp(-((p.b - Y(U.BELT)) / .05) ** 2) + streaks(p, Y(U.BELT + 40), .25, .60) + .25 * near(p.b - Y(1890), .04)
    p.stain += .70 * np.exp(-np.maximum(rise, 0) / .08)
    return p


def roof():
    """Крыша: a — z машины, b — x. Ржавеет кромка у водостока, середина зарастает налётом."""
    p = Plane(-2.36, 1.75, -.95, .95, 53)
    r = p.rnd
    for q in (-1, 1):
        p.along(p.rust, [(-2.05, q * .865), (1.40, q * .865)], 7, (.095, .324), (.024, .054), (.1, 1.0))
        p.along(p.scuff, [(-2.05, q * .80), (1.40, q * .80)], 9, (.06, .20), (.025, .06), (.0, 1.0))
    p.along(p.rust, [(1.53, -.65), (1.53, .65)], 3, (.068, .216), (.027, .061), (.1, .9))
    p.along(p.rust, [(-2.12, -.70), (-2.12, .70)], 3, (.068, .216), (.027, .054), (.1, .9))
    for x in U.ROOF_RIBS:
        p.along(p.rust, [(Z(x), -.8), (Z(x), .8)], 1, (.054, .135), (.016, .027), (.0, .45))
    p.along(p.scuff, [(-1.9, 0), (1.3, 0)], 7, (.04, .12), (.03, .08), (-.2, .7))
    p.chips(10, .006, .018, (-2.0, 1.4), (-.75, .75), (.0, .7))
    for _ in range(18):                                                         # ветки сверху — вдоль машины
        a, b, when = r.uniform(-2.0, 1.0), r.uniform(-.8, .8), r.uniform(.15, 1.1)
        for _ in range(r.integers(1, 4)):
            p.scratch(a + r.normal(0, .15), b + r.normal(0, .04), r.uniform(.15, .7), r.normal(0, .07), r.uniform(.0009, .0019), when + r.uniform(0, .3), r.normal(0, .03))
    rib = np.minimum.reduce([np.abs(p.a - Z(x)) for x in U.ROOF_RIBS])
    p.stain += .38 + .20 * near(rib, .03) + .25 * soft(np.abs(p.b), .5, .85) + .15 * soft(p.a, .6, 1.5)
    p.scuff[:] = np.maximum(p.scuff, p.rust - .45)
    return p


def fit(v, sample, share):
    """Переложить «насколько склонна» в «на каком уровне проступит»: доля площади на каждом уровне — как в share."""
    s = np.sort(sample)
    t, part = np.linspace(0, 1.25, 321), np.array(share, np.float64).T
    cut = s[np.clip(((1 - np.interp(t, *part)) * (len(s) - 1)).astype(int), 0, len(s) - 1)]
    cut = cut - np.arange(321) * 1e-6
    return np.interp(-v, -cut, 1 - SPAN * t, right=0).astype(np.float32)


def compose(d):
    """Картинка R, G, B, A (0…1) по точкам поверхности; A — подтёки."""
    on = d["on"] & (d["kind"] > 0)
    p, n, kind = d["pos"][on], d["nor"][on], d["kind"][on]
    tight, wide, edge = d["dark"][on].T
    tight, wide = 1 - np.clip(tight, 0, 1), 1 - np.clip(wide, 0, 1)
    edge = soft(1 - edge, .01, .12)
    big, mid, small, tiny = cloud(p, .55, 1), cloud(p, .11, 5), cloud(p, .024, 9), noise(p, .0045, 13)
    P, S, G, D, L = (np.zeros(len(p), np.float32) for _ in range(5))
    car = np.isin(kind, (1, 2, 3))
    if (kind == 1).any():
        maps = [side(1), side(-1), end(1), end(-1), roof()]
        q, w = p[car], np.abs(n[car]) ** 5
        w /= w.sum(1, keepdims=True)
        for name, to in (("rust", P), ("scuff", S), ("stain", G), ("run", D), ("line_", L)):
            get = lambda m, a, b: m.at(a, b, getattr(m, name))
            x, y, z = q.T
            got = [np.where(x > 0, get(maps[0], z, y), get(maps[1], z, y)), get(maps[4], z, x), np.where(z > 0, get(maps[2], x, y), get(maps[3], x, y))]
            if name in ("rust", "scuff"):                                          # очаг на углу кузова переходит с грани на грань целиком
                to[car] = np.maximum.reduce([v - .6 * (1 - w[:, k]) for k, v in enumerate(got)])
            else:
                to[car] = sum(v * w[:, k] for k, v in enumerate(got))
    outer, inside, hang, disc, iron, under = kind == 1, kind == 2, kind == 3, kind == 4, np.isin(kind, (5, 8)), kind == 6
    corner, open_ = soft(tight, .10, .75), soft(wide, .15, .8)
    rag = .62 * (mid - .5) + .50 * (small - .5) + .18 * (tiny - .5)                # рваный край очага
    rough = 1.15 * (mid - .5) + .75 * (small - .5) + .40 * (big - .5) + .30 * (tiny - .5)
    R, A, S1, B = (np.zeros(len(p), np.float32) for _ in range(4))
    def put(to, who, v, share, sample=None):
        if who.any():
            to[who] = fit(v[who], v[who if sample is None else sample], SHARE[share])
    put(R, outer, P + rag + .22 * corner + .10 * edge, "body")
    put(R, inside, rough + .9 * corner + .4 * open_ + .2 * edge + .6 * np.exp(-np.maximum(p[:, 1] - .62, 0) / .10), "hang")
    put(R, hang, rough + .5 * corner + .5 * edge, "hang")
    r = np.hypot(p[:, 1], p[:, 2])
    put(R, disc, rough + .7 * corner + .5 * edge + .4 * near(r - .205, .010) + .3 * near(r - .085, .03), "disc")
    put(R, iron | under, rough * 1.2 + .5 * corner + .5 * edge - .55 * (kind == 8) - .35 * under, "iron")
    # отслоение до грунта, царапины и стёртые рёбра
    grit = noise(p, .010, 31) * .6 + noise(p, .0045, 33) * .4
    put(S1, outer, S + .75 * (mid - .5) + .60 * (small - .5) + .12 * (tiny - .5), "peel")
    put(S1, inside | hang | disc, rough + .9 * edge, "peel")
    put(S1, iron, rough + .9 * edge, "peel")
    lines = np.where(L > 0, 1 - SPAN * (1 - L * (.90 + .10 * grit)), 0)
    chip = soft(edge * (.25 + .9 * mid + .3 * big) + .8 * (grit - .5), .45, 1.45)
    S1 = np.maximum(S1, np.where(outer | inside, np.maximum(lines, np.where(chip > .02, .15 + .75 * chip, 0)), np.where(hang | disc, .15 + .7 * chip, 0) * (chip > .02)))
    put(S1, outer, S1, "peel")                                                    # вместе с царапинами — снова в ту же долю
    # налёт на краске, масло и грязь на остальном
    grown = G * (.45 + .70 * mid) + .55 * (small - .5) + .55 * (big - .5) + .30 * (tiny - .5) + .45 * np.clip(n[:, 1], 0, 1) + .30 * corner
    put(B, outer, grown, "stain")
    dirt = 1.0 * (mid - .5) + .7 * (big - .5) + .35 * (small - .5) + .85 * soft(tight, .06, .7) + .50 * soft(wide, .1, .8)
    put(B, inside, dirt + .5 * np.exp(-np.maximum(p[:, 1] - .70, 0) / .15), "stain")
    for who in (hang, disc, iron | under, kind == 7):
        put(B, who, dirt, "stain")
    A[outer] = np.clip(D * (1.05 + .5 * small), 0, 1)[outer]
    out = np.zeros((*d["on"].shape, 4), np.float32)
    out[on] = np.stack([R, S1, B, A], 1)
    main = outer if outer.any() else iron
    print("WEAR доля площади на 5, 8, 10, 13, 15: " + "; ".join("%s %s" % (name, " ".join("%.3f" % (v[main] > 1 - SPAN * k / 15).mean() for k in (5, 8, 10, 13, 15)))
                                                                  for name, v in (("ржавчина", R), ("до грунта", S1), ("налёт", B))))
    return out


def save(path, img):
    """PNG без сторонних библиотек. Первая строка массива — низ картинки, как в Blender. При первой записи рядом кладутся настройки ввоза."""
    px = (np.clip(img[::-1], 0, 1) * 255 + .5).astype(np.uint8)
    h, w, c = px.shape
    raw = np.concatenate([np.zeros((h, 1), np.uint8), px.reshape(h, w * c)], 1).tobytes()
    chunk = lambda k, b: struct.pack(">I", len(b)) + k + b + struct.pack(">I", zlib.crc32(k + b))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, {3: 2, 4: 6}[c], 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
    if not os.path.exists(path + ".import"):                                      # сжатие видеокарты (BC7) и уменьшенные копии: иначе картинка займёт вчетверо больше
        with open(path + ".import", "w") as f:
            f.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\ncompress/mode=2\ncompress/high_quality=true\n'
                    "compress/normal_map=2\nmipmaps/generate=true\nprocess/fix_alpha_border=false\ndetect_3d/compress_to=0\n")


if __name__ == "__main__":
    save(sys.argv[2], compose(dict(np.load(sys.argv[1]))))
