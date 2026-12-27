"""Общие инструменты моделей, построенных кодом: оболочки, трубы, болты и запекание краски, износа и грязи.

Используют tools/build_units.py (агрегаты) и tools/build_cabin.py (салон).
Координаты — оси игры: x влево, y вверх, z вперёд. В Blender их переводит done().
Перед первой деталью вызвать setup(): материалы слотов и режим (full — с фасками в два сегмента).
"""
import bpy, bmesh, math, os
from mathutils import Vector

FULL = False
MATS = {}      # слот → материал Blender
SLOTS = []     # порядок слотов
V, F = [], []  # вершины, грани (индексы, слот)
FUV = {}       # номер грани → развёртка её углов, если она задана явно (наклейки)


def setup(mats, full):
    global FULL
    FULL = full
    MATS.clear()
    MATS.update(mats)
    SLOTS[:] = list(mats)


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


def turned(mat, c, axis, steps, n=18, bevel=.0025, caps=True):
    """Тело вращения: steps — (сдвиг вдоль оси, радиус). caps=False — открытое (обод, кольцо)."""
    a = Vector(axis).normalized()
    loft(mat, [circle(Vector(c) + a * d, a, r, n) for d, r in steps], caps=caps, bevel=bevel)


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


def decal(mat, corners, uv):
    """Плоская наклейка (циферблат, кнопка) со своей развёрткой: corners и uv — по четыре угла."""
    b = len(V)
    V.extend(tuple(c) for c in corners)
    FUV[len(F)] = uv
    F.append(((b, b + 1, b + 2, b + 3), mat))


def done(name, origin=(0, 0, 0), uv=None, label="UNIT", smooth=50, fix=True):
    """Собрать накопленное в объект Blender. origin — его начало координат в осях игры.
    fix=False — не разворачивать нормали: у отдельных наклеек «наружу» не определено, их сторону задаёт обход углов."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x - origin[0], -(z - origin[2]), y - origin[1]) for x, y, z in V], [], [f for f, _ in F])
    used = [s for s in SLOTS if any(m == s for _, m in F)]
    for s in used:
        me.materials.append(MATS[s])
    for p, (_, m) in zip(me.polygons, F):
        p.material_index = used.index(m)
    if uv or FUV:
        layer = me.uv_layers.new(name="UVMap")
        if uv:
            for l, q in zip(layer.data, uv):
                l.uv = q
        for i, q in FUV.items():
            for l, w in zip(me.polygons[i].loop_indices, q):
                layer.data[l].uv = w
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    if fix:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.normals_make_consistent(inside=False)
        bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(smooth))
    md = o.modifiers.new("n", "WEIGHTED_NORMAL")
    md.keep_sharp = True
    bpy.ops.object.modifier_apply(modifier="n")
    d = o.dimensions
    print("%s %-9s %5d tris  ширина %.3f высота %.3f длина %.3f" % (label, name, sum(len(p.vertices) - 2 for p in me.polygons), d.x, d.z, d.y))
    V.clear()
    F.clear()
    FUV.clear()
    return o


# ------------------------------------------------------------------ Запекание
def load_textures(folder, names):
    """Картинки и их средняя яркость: рисунок берётся как множитель к цвету слота."""
    import numpy as np
    img, mean = {}, {}
    for q in names:
        im = img[q] = bpy.data.images.load(os.path.join(folder, q + ".jpg"))
        px = np.empty(len(im.pixels), np.float32)
        im.pixels.foreach_get(px)
        px = px.reshape(-1, 4)[:, :3]
        lin = np.where(px > .04045, ((px + .055) / 1.055) ** 2.4, px / 12.92)
        mean[q] = float(lin.mean(0) @ (.2126, .7152, .0722))
    return img, mean


def shade(m, look, img, mean, extra=None):
    """Узлы слота. look: цвет, металл, шероховатость, ржавчина, грязь, цвет скола, рисунок[, его масштаб].
    extra(col, h) может дорисовать своё к цвету: h — помощники (node, calc, ramp, mix, at).
    Возвращает выходы: цвет, упаковка (затенение, шероховатость, металл), нормаль."""
    color, metal, rough, rust, dirt, bare, pic = look[:7]
    scale = look[7] if len(look) > 7 else 2.2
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
        n = node("TexImage", image=img[q], projection="BOX", projection_blend=.25)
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
    L(tex(pic, scale), bw.inputs[0])
    lum = calc("DIVIDE", bw.outputs[0], mean[pic])
    col = mix(1.0, color, calc("ADD", calc("MULTIPLY", lum, .8), .2), "MULTIPLY")
    if extra:
        col = extra(col, dict(node=node, calc=calc, ramp=ramp, mix=mix, at=at, lum=lum, edge=edge))
    rusty = mix(1.0, tex("rust_coarse_01", 2.5), (.75, .72, .70), "MULTIPLY")
    flake = node("SeparateColor")
    L(tex("rusty_metal_04", 1.7, .3), flake.inputs[0])
    spots = calc("MULTIPLY", ramp(flake.outputs[2], .22, .08), ramp(big, .62 - .30 * rust, .74 - .30 * rust))
    spots = calc("MULTIPLY", spots, 1.0 if rust > 0 else 0.0)
    if rust >= 1.0:                                            # сплошь ржавая деталь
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


def exposure(o, reach=.25, rays=20):
    """Насколько открыта каждая грань объекта: доля лучей наружу, которые за reach метров ни во что не упёрлись."""
    from mathutils.bvhtree import BVHTree
    me = o.data
    tree = BVHTree.FromPolygons([v.co for v in me.vertices], [p.vertices for p in me.polygons])
    fan = []                                        # лучи полусферы вокруг +z, по косинусу
    for k in range(rays):
        r, a = math.sqrt((k + .5) / rays), k * 2.39996
        fan.append(Vector((r * math.cos(a), r * math.sin(a), math.sqrt(1 - r * r))))
    out = []
    for p in me.polygons:
        q = p.normal.to_track_quat("Z", "Y")
        c = p.center + p.normal * .0015
        out.append(sum(tree.ray_cast(c, q @ d, reach)[0] is None for d in fan) / rays)
    return out


def scale_islands(o, weight):
    """Масштаб каждого островка развёртки — среднее weight его граней (по площади)."""
    me = o.data
    uv = me.uv_layers.active.data
    root = list(range(len(me.polygons)))
    def find(k):
        while root[k] != k:
            root[k] = root[root[k]]
            k = root[k]
        return k
    seen = {}
    for p in me.polygons:
        for l in p.loop_indices:
            key = (me.loops[l].vertex_index, round(uv[l].uv.x, 5), round(uv[l].uv.y, 5))
            other = seen.setdefault(key, p.index)
            if other != p.index:
                root[find(p.index)] = find(other)
    acc = {}
    for p in me.polygons:
        a = acc.setdefault(find(p.index), [0.0, 1e-12])
        a[0] += weight[p.index] * p.area
        a[1] += p.area
    for p in me.polygons:
        a = acc[find(p.index)]
        for l in p.loop_indices:
            uv[l].uv = uv[l].uv * (a[0] / a[1])


def unwrap(objs, angle=62, margin=.0015, shape="AABB", weights=None):
    """Общая развёртка для запекания. Объекты на время раздвигаются, чтобы не затеняли друг друга.
    weights: имя объекта → вес каждой грани. Чем больше вес, тем больше места в атласе; без него плотность одинаковая."""
    bpy.ops.object.select_all(action="DESELECT")
    for k, o in enumerate(objs):
        o.location.x = 3.0 * k
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle), island_margin=.0, area_weight=.3, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    if weights:
        bpy.ops.object.mode_set(mode="OBJECT")
        for o in objs:
            if o.name in weights:
                scale_islands(o, weights[o.name])
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="ADD", margin=margin, shape_method=shape)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_maps(nodes, size, prefix):
    """Цвет, а в режиме full ещё затенение-шероховатость-металл и нормали. Возвращает словарь картинок."""
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 8 if FULL else 16
    sc.cycles.use_denoising = False
    sc.render.bake.margin = 6
    def bake(name, what):
        im = bpy.data.images.new(name, size, size)
        if what != "col":
            im.colorspace_settings.name = "Non-Color"
        for n in nodes:
            n["goal"].image = im
            if what == "nor":
                n["tree"].links.new(n["bsdf"].outputs[0], n["out"].inputs[0])
            else:
                n["tree"].links.new(n[what], n["em"].inputs[0])
                n["tree"].links.new(n["em"].outputs[0], n["out"].inputs[0])
        bpy.ops.object.bake(type="NORMAL" if what == "nor" else "EMIT")
        im.pack()
        return im
    maps = {"col": bake(prefix + "_color", "col")}
    if FULL:
        maps.update(orm=bake(prefix + "_orm", "orm"), nor=bake(prefix + "_normal", "nor"))
    return maps


def skin(name, maps, objs):
    """Один материал из запечённых карт на все объекты; раздвинутые объекты возвращаются на место."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Roughness"].default_value = .8
    def image(im):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = im
        return n.outputs[0]
    t.links.new(image(maps["col"]), b.inputs["Base Color"])
    if "orm" in maps:
        sp, nm = t.nodes.new("ShaderNodeSeparateColor"), t.nodes.new("ShaderNodeNormalMap")
        t.links.new(image(maps["orm"]), sp.inputs[0])
        t.links.new(sp.outputs[1], b.inputs["Roughness"]); t.links.new(sp.outputs[2], b.inputs["Metallic"])
        t.links.new(image(maps["nor"]), nm.inputs["Color"]); t.links.new(nm.outputs[0], b.inputs["Normal"])
    for o in objs:
        o.location.x = 0
        o.data.materials.clear()
        o.data.materials.append(m)
        for p in o.data.polygons:
            p.material_index = 0
    return m


def grain(name, size=256, cell=.055):
    """Карта нормалей зерна литого пластика, бесшовная; size точек на cell метров."""
    import numpy as np
    rng = np.random.default_rng(452)
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(size) * size, np.fft.fftfreq(size) * size))
    h = np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * np.exp(-((f - 52) / 22) ** 2)).real
    h = np.tanh(h / h.std() * .9)
    dx, dy = (np.roll(h, -1, k) - np.roll(h, 1, k) for k in (1, 0))
    n = np.dstack([-dx * .22, -dy * .22, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    im = bpy.data.images.new(name, size, size)
    im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(np.dstack([n * .5 + .5, np.ones((size, size))]).astype(np.float32).ravel())
    im.pack()
    return im
