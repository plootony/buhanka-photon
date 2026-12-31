"""Модели дорожного обустройства → props/models/*.glb.
  blender -b --factory-startup -P props/build/models.py
Оси Blender: x вправо, y вперёд по дороге, z вверх; в Godot вперёд — -Z. Начало — на уровне земли (у отбойника — полотна).
Цвет вершин: R — ржавчина и грязь, G — затенение. Материалы раздаёт props.gd по именам."""
import bpy, json, math, os, random
from math import cos, sin, pi, tau

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "models")
os.makedirs(OUT, exist_ok=True)


class Model:
    def __init__(self, name):
        self.name, self.v, self.f, self.uv, self.col, self.mat, self.mats, self.flat = name, [], [], [], [], [], [], []

    def slot(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def face(self, idx, uv, m, flat=False):
        self.f.append(idx); self.uv.append(uv); self.mat.append(self.slot(m)); self.flat.append(flat)

    def vert(self, p, rust=0.0, ao=1.0):
        self.v.append(p); self.col.append((rust, ao, 0.0, 1.0))
        return len(self.v) - 1

    def loft(self, rings, m, us=1.0, vs=1.0, cap=(False, False), closed=True, rust=lambda p: 0.0, ao=lambda p: 1.0, flat=False):
        """Труба по кольцам точек. UV: u — вдоль обвода, v — по длине, в метрах × us, vs."""
        n = len(rings[0])
        ids = [[self.vert(p, rust(p), ao(p)) for p in r] for r in rings]
        seg = [math.dist(rings[0][i], rings[0][(i + 1) % n]) for i in range(n)]
        per = sum(seg) if closed else 1.0
        k = max(round(per * us), 1) / per if closed else us  # целое число повторов вокруг — без шва
        u = [0.0]
        for s in seg: u.append(u[-1] + s * k)
        long = 0.0
        for j in range(len(rings) - 1):
            step = math.dist(rings[j][0], rings[j + 1][0]) * vs
            for i in range(n if closed else n - 1):
                b = (i + 1) % n
                self.face([ids[j][i], ids[j][b], ids[j + 1][b], ids[j + 1][i]], [(u[i], long), (u[i + 1], long), (u[i + 1], long + step), (u[i], long + step)], m, flat)
            long += step
        for end, on in ((0, cap[0]), (-1, cap[1])):
            if on:
                r = rings[end]
                q = [self.vert(p, rust(p), ao(p)) for p in r]
                order = list(range(n)) if end else list(range(n))[::-1]
                self.face([q[i] for i in order], [(r[i][0] * us, r[i][1] * us + r[i][2] * us) for i in order], m, True)

    def box(self, a, b, m, us=1.0, rust=lambda p: 0.0, ao=lambda p: 1.0, bevel=0.0, along=2):
        """Брусок между углами a и b, along — ось волокна."""
        ax = [i for i in range(3) if i != along]
        if along == 1: ax = [2, 0]
        if along == 0: ax = [1, 2]
        lo, hi = [a[i] for i in ax], [b[i] for i in ax]
        w = bevel
        pts = [(lo[0] + w, lo[1]), (hi[0] - w, lo[1]), (hi[0], lo[1] + w), (hi[0], hi[1] - w), (hi[0] - w, hi[1]), (lo[0] + w, hi[1]), (lo[0], hi[1] - w), (lo[0], lo[1] + w)] if w else [(lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])]
        rings = []
        for t in (a[along], b[along]):
            r = []
            for p in pts:
                q = [0, 0, 0]; q[ax[0]], q[ax[1]], q[along] = p[0], p[1], t
                r.append(tuple(q))
            rings.append(r)
        self.loft(rings, m, us, us, (True, True), rust=rust, ao=ao, flat=True)

    def tube(self, path, r, m, n=8, us=1.0, vs=1.0, cap=(True, True), **kw):
        """Круглый прут по ломаной; r — число или список."""
        import mathutils as mu
        P = [mu.Vector(p) for p in path]
        R = r if isinstance(r, (list, tuple)) else [r] * len(P)
        rings = []
        t0 = (P[1] - P[0]).normalized()
        side = t0.orthogonal().normalized()
        for i, p in enumerate(P):
            t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            side = (side - t * side.dot(t)).normalized()
            up = t.cross(side)
            rings.append([tuple(p + side * cos(k * tau / n) * R[i] + up * sin(k * tau / n) * R[i]) for k in range(n)])
        self.loft(rings, m, us, vs, cap, **kw)

    def lathe(self, at, prof, m, n=10, **kw):
        """Тело вращения вокруг вертикали: prof — (радиус, высота)."""
        self.loft([[(at[0] + r * cos(k * tau / n), at[1] + r * sin(k * tau / n), at[2] + h) for k in range(n)] for r, h in prof], m, **kw)

    def quad(self, p, uv, m):
        self.face([self.vert(q) for q in p], uv, m, True)

    def save(self):
        me = bpy.data.meshes.new(self.name)
        me.from_pydata(self.v, [], self.f)
        for m in self.mats:
            me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
        lay = me.uv_layers.new(name="UVMap")
        for poly, uv, mi, fl in zip(me.polygons, self.uv, self.mat, self.flat):
            poly.material_index = mi
            poly.use_smooth = not fl
            for li, c in zip(poly.loop_indices, uv):
                lay.data[li].uv = c
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        for i, c in enumerate(self.col):
            ca.data[i].color = c
        me.color_attributes.active_color = ca
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        bpy.ops.object.select_all(action="DESELECT")
        ob.select_set(True); bpy.context.view_layer.objects.active = ob
        bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, self.name + ".glb"), export_format="GLB", use_selection=True, export_apply=True,
                                  export_materials="EXPORT", export_vertex_color="ACTIVE", export_tangents=True, export_animations=False)
        print(self.name, len(me.polygons), "граней")


def trunk(m, rng, r0, r1, z0, z1, x=0.0, bend=0.04, n=14, rows=12):
    """Кривоватый растрескавшийся ствол с косым верхом; возвращает середину на высоте z."""
    ph = [rng.uniform(0, tau) for _ in range(6)]
    mid = lambda z: (x + bend * sin(z * 0.45 + ph[0]) - bend * sin(ph[0]), bend * sin(z * 0.38 + ph[1]) - bend * sin(ph[1]))
    rings = []
    for j in range(rows + 1):
        t = j / rows
        z = z0 + (z1 - z0) * t
        r = r0 + (r1 - r0) * t + 0.035 * math.exp(-max(z, 0) * 3.0)
        cx, cy = mid(z)
        ring = []
        for k in range(n):
            a = k * tau / n
            q = r * (1 + 0.035 * sin(3 * a + ph[2] + z * 0.3) + 0.025 * sin(5 * a + ph[3] - z * 0.5) + rng.uniform(-0.012, 0.012))
            ring.append((cx + q * cos(a), cy + q * sin(a), z + (0.09 * cos(a + ph[4]) if j == rows else 0)))
        rings.append(ring)
    m.loft(rings, "wood", 1.0, 0.5, (False, True), rust=lambda p: max(0.0, 1 - p[2] / 1.4) * 0.8, ao=lambda p: 0.55 + 0.45 * min(max(p[2], 0) / 0.7, 1))
    return mid


PINS_AT = {}  # модель столба → точки крепления проводов в осях Godot


def insulator(m, x, y, z, wire=True):
    """Штыревой изолятор: крюк и стеклянный колокол, провод ложится на шейку."""
    m.lathe((x, y, z), [(0.012, -0.10), (0.012, 0.02)], "steel", 6, rust=lambda p: 0.8)
    m.lathe((x, y, z), [(0.028, 0.0), (0.052, 0.0), (0.056, 0.03), (0.036, 0.05), (0.046, 0.065), (0.044, 0.085), (0.024, 0.10), (0.032, 0.115), (0.03, 0.14), (0.001, 0.15)], "glass", 10)
    if wire:
        PINS_AT.setdefault(m.name, []).append([round(x, 3), round(z + 0.105, 3), round(-y, 3)])


ARM = 8.35
PINS = [-0.80, -0.34, 0.42, 0.80]


def arm(m, rng, z, half, y, mid):
    cx, cy = mid(z)
    m.box((cx - half, cy + y, z - 0.055), (cx + half, cy + y + 0.10, z + 0.055), "wood", rust=lambda p: 0.15, ao=lambda p: 0.85, bevel=0.008, along=0)
    for s in (-1, 1):  # подкосы
        m.tube([(cx + s * half * 0.62, cy + y + 0.05, z - 0.05), (cx + s * 0.05, cy + y - 0.03, z - 0.66)], 0.017, "steel", 6, rust=lambda p: 0.9)
    m.tube([(cx, cy + y + 0.13, z), (cx, cy - 0.17, z)], 0.02, "steel", 6, rust=lambda p: 0.9)


def pole(name, seed, stub=False, double=False, band=True):
    rng = random.Random(seed)
    m = Model(name)
    r0, r1 = (0.165, 0.105) if stub else (0.185, 0.115)
    top = 8.95
    mid = trunk(m, rng, r0, r1, 0.35 if stub else -1.0, top, 0.0, 0.05 if stub else 0.07)
    if stub:  # железобетонный пасынок и два бандажа
        y0 = 0.155
        m.box((-0.10, y0, -1.0), (0.10, y0 + 0.21, 2.75), "concrete", 0.8, rust=lambda p: max(0, 1 - p[2]) * 0.7, ao=lambda p: 0.6 + 0.4 * min(max(p[2], 0), 1), bevel=0.018)
        for z in (1.05, 2.25):
            for k in range(7):
                zz = z + k * 0.013
                path = []
                for a in range(16):
                    t = a * tau / 16
                    dx, dy = cos(t), sin(t)
                    path.append((dx * (0.175 if dy < 0.2 else 0.135), dy * 0.175 if dy < 0 else dy * (y0 + 0.225), zz))
                m.tube(path + path[:2], 0.0065, "steel", 4, cap=(False, False), rust=lambda p: 1.0)
    if band:  # чёрная полоса внизу
        cx, cy = mid(1.0)
        z0, w = (0.62, 0.26) if stub else (0.92, 0.24)
        m.loft([[(cx + (r0 + 0.02) * cos(k * tau / 14), cy + (r0 + 0.02) * sin(k * tau / 14), z) for k in range(14)] for z in (z0, z0 + w)], "tar", ao=lambda p: 0.8)
    arm(m, rng, ARM, 0.95, r1 + 0.01, mid)
    cx, cy = mid(ARM)
    for x in PINS:
        insulator(m, cx + x, cy + r1 + 0.06, ARM + 0.15)
    # Пятый провод — на крюке сбоку ствола
    lx, ly = mid(7.45)
    m.tube([(lx - 0.09, ly, 7.38), (lx - 0.22, ly, 7.38), (lx - 0.27, ly, 7.41), (lx - 0.27, ly, 7.50)], 0.011, "steel", 6, rust=lambda p: 0.9)
    insulator(m, lx - 0.27, ly, 7.52)
    if double:
        arm(m, rng, ARM - 0.55, 0.62, r1 + 0.015, mid)
        for x in (-0.5, 0.5):
            insulator(m, mid(ARM - 0.55)[0] + x, mid(ARM - 0.55)[1] + r1 + 0.065, ARM - 0.40, False)
    # Заземление по стволу
    m.tube([(mid(z)[0] + (r0 + (r1 - r0) * z / top) * 0.98, mid(z)[1] - 0.05, z) for z in (0.4, 2, 4, 6, 8.2)], 0.006, "steel", 4, cap=(False, False), rust=lambda p: 1.0)
    m.save()


# --- Отбойник. Балка смотрит в -x (стоит справа от дороги), начало секции — y = 0, полотно — z = 0
L = 4.0
TOP, LAP, POST = 0.76, 0.32, 2.0
PROF = [(0.0, -0.170), (-0.014, -0.166), (-0.050, -0.140), (-0.078, -0.112), (-0.088, -0.085), (-0.078, -0.058), (-0.048, -0.034), (-0.014, -0.014), (-0.006, 0.0),
        (-0.014, 0.014), (-0.048, 0.034), (-0.078, 0.058), (-0.088, 0.085), (-0.078, 0.112), (-0.050, 0.140), (-0.014, 0.166), (0.0, 0.170)]


def rail(name, seed, dents=2, bend=None, refl=True, posts=(0.16, 0.16 + POST)):
    """bend(y) → (вбок, вниз) — для опущенных концов."""
    rng = random.Random(seed)
    m = Model(name)
    bend = bend or (lambda y: (0.0, 0.0))
    hits = [(rng.uniform(0.7, L - 0.5), rng.choice((-0.085, 0.085, 0.0)), rng.uniform(0.02, 0.05), rng.uniform(0.12, 0.35)) for _ in range(dents)]
    zc = TOP - 0.17
    ys = [0, 0.06, 0.16, 0.34, 0.6] + [0.6 + 0.2 * k for k in range(1, 17)] + [4.0, 4.16, L + LAP - 0.06, L + LAP]
    if not dents and bend(L) == (0.0, 0.0):
        ys = [0, 0.16, 0.34, 1.3, 2.3, 3.3, 4.0, 4.16, L + LAP]
    rings = []
    for y in ys:
        bx, bz = bend(y)
        lap = -0.006 if y > L else 0.0  # нахлёст: конец секции лежит поверх начала следующей
        ring = []
        for x, z in PROF:
            d = sum(k * math.exp(-((y - hy) / w) ** 2 - ((z - hz) / 0.09) ** 2) for hy, hz, k, w in hits)
            ring.append((x + lap + bx + d, y, zc + z + bz - d * 0.25))
        rings.append(ring)
    joint = lambda y: max(math.exp(-((y - 0.1) / 0.22) ** 2), math.exp(-((y - 4.2) / 0.22) ** 2))
    rust = lambda p: min(1.0, 0.02 + 0.62 * joint(p[1]) + 0.30 * max(0, 1 - (p[2] - (zc - 0.17)) / 0.10) + sum(0.25 * math.exp(-((p[1] - h[0]) / 0.2) ** 2) for h in hits))
    m.loft(rings, "zinc", 1.0, 1.0, closed=False, rust=rust, ao=lambda p: 1.0)
    for y in (0.08, 0.24):  # болты стыка — на конце предыдущей секции
        for z in (-0.125, -0.045, 0.045, 0.125):
            x = -0.060 - 0.008
            bx, bz = bend(y)
            m.tube([(x + bx + 0.012, y, zc + z + bz), (x + bx - 0.006, y, zc + z + bz), (x + bx - 0.011, y, zc + z + bz)], [0.017, 0.017, 0.009], "steel", 6, rust=lambda p: 0.85)
    for y in posts:
        bx, bz = bend(y)
        j = rng.uniform(-0.02, 0.02)
        h = TOP + 0.05 + rng.uniform(-0.02, 0.03) + bz
        m.box((0.10 + bx, y - 0.09, -1.1), (0.28 + bx, y + 0.09, h), "post", 1.0, rust=lambda p: max(0, 0.6 - p[2]), ao=lambda p: 0.45 + 0.55 * min(max(p[2] + 0.1, 0) / 0.6, 1), bevel=0.012)
        m.box((0.0 + bx, y - 0.05, zc - 0.15 + bz), (0.11 + bx, y + 0.05, zc + 0.15 + bz), "steel", rust=lambda p: 0.6)
        m.tube([(0.0 + bx, y, zc + bz), (-0.018 + bx, y, zc + bz), (-0.024 + bx, y, zc + bz)], [0.022, 0.022, 0.012], "steel", 6, rust=lambda p: 0.7)
    if refl:  # световозвращатель на скобе в жёлобе балки: лицом к едущему справа (назад, -y), с тыла белый
        bx, bz = bend(0.45)
        x0, x1, z0, z1, y = -0.135, -0.055, zc - 0.075, zc + 0.075, 0.45
        m.box((x0 + bx, y, z0 + bz), (x1 + bx, y + 0.012, z1 + bz), "steel", rust=lambda p: 0.3)
        m.box((x1 + bx - 0.02, y, zc - 0.02 + bz), (0.0 + bx, y + 0.012, zc + 0.02 + bz), "steel", rust=lambda p: 0.6)
        e = 0.006
        X0, X1, Z0, Z1 = x0 + e + bx, x1 - e + bx, z0 + e + bz, z1 - e + bz
        m.quad([(X0, y - 0.003, Z0), (X1, y - 0.003, Z0), (X1, y - 0.003, Z1), (X0, y - 0.003, Z1)], [(0, 0), (1, 0), (1, 2), (0, 2)], "reflect_red")
        m.quad([(X1, y + 0.015, Z0), (X0, y + 0.015, Z0), (X0, y + 0.015, Z1), (X1, y + 0.015, Z1)], [(0, 0), (1, 0), (1, 2), (0, 2)], "reflect_white")
    m.save()


def fence(name, seed, old=False):
    """Пролёт деревянной ограды 3 м: два столба (второй — начало следующего) и две жерди."""
    rng = random.Random(seed)
    m = Model(name)
    h = 1.05 + rng.uniform(-0.05, 0.05)
    lean = rng.uniform(-0.06, 0.06) * (3 if old else 1)
    m.tube([(0.02, 0, -0.8), (0.02, 0, 0), (lean * 0.5, rng.uniform(-0.02, 0.02), h * 0.5), (lean, 0, h)], [0.075, 0.075, 0.07, 0.062], "wood", 9, us=1.0, vs=0.5, rust=lambda p: max(0, 0.7 - p[2]), ao=lambda p: 0.5 + 0.5 * min(max(p[2], 0) / 0.5, 1))
    for z in (0.92, 0.5):
        if old and rng.random() < 0.35:
            path = [(-0.1, -0.05, z), (-0.14, 1.4, z * 0.55), (-0.25, 2.8, 0.05)]  # сорвалась одним концом
        else:
            path = [(-0.07, -0.16, z + rng.uniform(-0.03, 0.03)), (-0.08 + rng.uniform(-0.03, 0.03), 1.4, z + rng.uniform(-0.05, 0.02)), (-0.07, 3.12, z + rng.uniform(-0.03, 0.03))]
        r = rng.uniform(0.04, 0.05)
        m.tube(path, [r * 1.1, r, r * 0.85], "wood", 8, us=1.0, vs=0.5, rust=lambda p: 0.1, ao=lambda p: 0.9)
    m.save()


def marker():
    """Сигнальный столбик: белый, чёрная косая полоса, спереди (к едущему, -y) красный возвращатель, сзади белый."""
    m = Model("marker")
    w, d = 0.06, 0.045
    def ring(z, k=1.0, skew=0.0):
        p = [(-w, -d * 0.3), (-w * 0.6, -d), (w * 0.6, -d), (w, -d * 0.3), (w, d * 0.3), (w * 0.6, d), (-w * 0.6, d), (-w, d * 0.3)]
        return [(x * k, y * k, z + skew * x) for x, y in p]
    dirt = lambda p: max(0.12, 0.95 - p[2] * 2.0)
    ao = lambda p: 0.6 + 0.4 * min(max(p[2], 0) / 0.3, 1)
    m.loft([ring(-0.5), ring(0.0), ring(0.3), ring(0.56, 1, 0.35)], "white", rust=dirt, ao=ao, flat=True)
    m.loft([ring(0.56, 1.0, 0.35), ring(0.80, 1.0, 0.35)], "tar", flat=True)
    m.loft([ring(0.80, 1, 0.35), ring(0.88, 1, 0.2), ring(0.905, 0.8, 0.2)], "white", cap=(False, True), rust=lambda p: 0.15, flat=True)
    for s, name in ((-1, "reflect_red"), (1, "reflect_white")):
        y = s * (d + 0.004)
        q = [(-0.024 * -s, y, 0.625), (0.024 * -s, y, 0.625), (0.024 * -s, y, 0.735), (-0.024 * -s, y, 0.735)]
        m.quad(q, [(0, 0), (1, 0), (1, 2), (0, 2)], name)
    m.save()


def post(m, x, y, h, r=0.035):
    m.tube([(x, y, -0.8), (x, y, 0.0), (x, y, h)], r, "zinc", 10, rust=lambda p: max(0.15, 0.8 - p[2] * 1.2), ao=lambda p: 0.6 + 0.4 * min(max(p[2], 0) / 0.5, 1))


def plate(m, pts, uvs, z, y=-0.055):
    """Щит: лицо к едущему (-y), оборот с отбортовкой. pts — обход против часовой, если смотреть спереди."""
    m.quad([(x, y, z + h) for x, h in pts], uvs, "sign")
    m.quad([(x, y + 0.003, z + h) for x, h in pts][::-1], [(x, h) for x, h in pts][::-1], "back")
    rim = pts + pts[:1]
    for (x0, h0), (x1, h1) in zip(rim, rim[1:]):
        m.quad([(x0, y, z + h0), (x0, y + 0.025, z + h0), (x1, y + 0.025, z + h1), (x1, y, z + h1)], [(0, 0), (0.03, 0), (0.03, 1), (0, 1)], "zinc")


def px(x, y):
    return (x / 2048, 1 - y / 2048)


def welcome():
    m = Model("sign_welcome")
    W, H, Z = 2.2, 1.607, 0.95
    for x in (-1.5, 1.5):
        post(m, x, 0.0, Z + H - 0.1, 0.05)
        for z in (Z + 0.35, Z + H - 0.35):
            m.box((x - 0.09, -0.052, z - 0.03), (x + 0.09, 0.055, z + 0.03), "steel", rust=lambda p: 0.5)
    for z in (0.22, H * 0.5, H - 0.22):  # рёбра на обороте
        m.box((-W + 0.06, -0.05, Z + z - 0.03), (W - 0.06, -0.012, Z + z + 0.03), "steel", rust=lambda p: 0.45, along=0)
    plate(m, [(-W, 0), (W, 0), (W, H), (-W, H)], [px(0, 748), px(2048, 748), px(2048, 0), px(0, 0)], Z)
    m.save()


def small(name, ox, kind):
    """Обычный знак на одной стойке: tri — треугольник 0,9 м, round — круг 0,7 м, km — табличка."""
    m = Model(name)
    if kind == "km":
        post(m, 0, 0, 1.55)
        plate(m, [(-0.24, 0), (0.24, 0), (0.24, 0.3), (-0.24, 0.3)], [px(ox, 1490), px(ox + 320, 1490), px(ox + 320, 1290), px(ox, 1290)], 1.2)
    elif kind == "round":
        post(m, 0, 0, 2.75)
        c = [(cos(k * tau / 28 - pi / 2), sin(k * tau / 28 - pi / 2)) for k in range(28)]
        plate(m, [(x * 0.35, 0.35 + y * 0.35) for x, y in c], [px(1792 + x * 238, 1010 - y * 238) for x, y in c], 2.05)
    else:
        post(m, 0, 0, 2.8)
        q = [(-250, 450), (250, 450), (0, 14)]
        tri, uv = [], []
        for i, (x, y) in enumerate(q):  # скруглённые углы
            for t in (-1, 0, 1):
                ox2, oy2 = q[(i + (1 if t > 0 else -1)) % 3]
                k = 0.07 if t else 0.0
                X, Y = (x + (ox2 - x) * k, y + (oy2 - y) * k) if t else (x * 0.955, y + (300 - y) * 0.045)
                tri.append((X / 500 * 0.9, (450 - Y) / 500 * 0.9)); uv.append(px(ox + 256 + X, 768 + Y))
        plate(m, tri, uv, 2.0)
    m.save()


def lamp():
    """Фонарь: железобетонная стойка, гнутая консоль над дорогой (-x), плоский светильник."""
    m = Model("lamp")
    n = 12
    rows = [(-1.0, 0.125), (0.0, 0.12), (1.0, 0.114), (3.0, 0.103), (5.5, 0.09), (7.6, 0.08)]
    m.loft([[(r * cos(k * tau / n), r * sin(k * tau / n), z) for k in range(n)] for z, r in rows], "concrete", 1.0, 0.5, (False, True), rust=lambda p: max(0, 0.9 - p[2] * 0.7), ao=lambda p: 0.6 + 0.4 * min(max(p[2], 0) / 0.6, 1))
    path = [(0, 0, 7.2), (0, 0, 7.75), (-0.06, 0, 8.1), (-0.3, 0, 8.4), (-0.8, 0, 8.58), (-1.5, 0, 8.68), (-1.75, 0, 8.7)]
    m.tube(path, 0.028, "zinc", 8, rust=lambda p: 0.35)
    for z in (7.3, 7.52):
        m.lathe((0, 0, z), [(0.092, 0), (0.092, 0.05)], "steel", 12, rust=lambda p: 0.8)
    # Светильник: сплюснутая капля, дно — плоское стекло
    rings = []
    for x, w, h in [(-1.62, 0.045, 0.045), (-1.72, 0.07, 0.06), (-1.86, 0.12, 0.09), (-2.10, 0.15, 0.10), (-2.32, 0.13, 0.085), (-2.44, 0.07, 0.05)]:
        rings.append([(x, w * cos(k * pi / 8), 8.68 + h * sin(k * pi / 8)) for k in range(9)][::-1])
    m.loft(rings, "zinc", rust=lambda p: 0.2, cap=(True, True))
    m.quad([(-1.86, -0.105, 8.672), (-1.86, 0.105, 8.672), (-2.36, 0.105, 8.672), (-2.36, -0.105, 8.672)][::-1], [(0, 0), (1, 0), (1, 1), (0, 1)], "bulb")
    m.quad([(-1.6, -0.12, 8.68), (-1.6, 0.12, 8.68), (-2.44, 0.10, 8.68), (-2.44, -0.10, 8.68)][::-1], [(0, 0), (1, 0), (1, 1), (0, 1)], "steel")
    m.save()


for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
pole("pole_a", 3)
pole("pole_b", 11, stub=True, band=False)
pole("pole_c", 23, stub=True, double=True)
pole("pole_d", 31, double=True)
rail("rail_a", 1, 0, refl=False)
rail("rail_b", 2, 2, refl=False)
rail("rail_c", 5, 4, refl=False)
rail("rail_mark", 9, 1)  # со световозвращателем
drop = lambda t: 0.72 * (t * t * (3 - 2 * t))
rail("rail_end", 7, 0, lambda y: (0.55 * (y / L) ** 2, -drop(min(max(y / 4.1, 0), 1))), refl=False)
rail("rail_start", 8, 0, lambda y: (0.55 * (1 - y / L) ** 2 if y < L else 0.0, -drop(min(max(1 - (y + 0.1) / 4.1, 0), 1))), refl=False)
fence("fence_a", 4)
fence("fence_b", 9)
fence("fence_old", 6, True)
marker()
welcome()
small("sign_right", 0, "tri")
small("sign_left", 512, "tri")
small("sign_steep", 1024, "tri")
small("sign_50", 0, "round")
for i in range(4):
    small("km_%d" % i, i * 336, "km")
lamp()
json.dump(PINS_AT, open(os.path.join(OUT, "pins.json"), "w"))
