"""Режет исходную модель УАЗ-452 на части для игры и сохраняет один GLB.

  blender -b --factory-startup -P tools/build_bukhanka.py -- potato   (слабый ПК)
  blender -b --factory-startup -P tools/build_bukhanka.py -- full     (исходное качество, для ultra)

Части в GLB: Body, Hood, Wheel, Door0..Door4 и ходовая (мосты, ступицы, рессоры, карданы).
Панель приборов, руль, сиденья водителя и пассажира и рычаги — новые, их строит tools/build_cabin.py (cabin.glb);
прежние отсюда убираются (CABIN_REPLACED). Кожух мотора обтянут войлоком (материал Felt, в Godot — трипланарный).
Центр машины — X=0, вперёд — +Z (оси Godot). У дверей начало координат на петлях,
у колеса и руля — в центре вращения.
Ходовая — в осях физики из vehicle/uaz_body.gd: вперёд — -Z, кузов поднят над мостами на LIFT.
"""
import bpy, bmesh, sys, os, math
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "MODELS", "uaz_452_bukhanka.glb")
MODE = sys.argv[-1] if sys.argv[-1] in ("potato", "full") else "potato"
POTATO = MODE == "potato"
# Полная модель лежит отдельно от лёгкой: её берёт только графика ultra (autoload/gfx.gd), в git её нет.
OUT = os.path.join(ROOT, "godot", "vehicle", "model" if POTATO else "model_ultra", "bukhanka.glb")
CX = -0.77  # центр исходной модели по X

# Здесь оси Blender: X — влево, Y — назад, Z — вверх, X уже отцентрован.
# Дверь: точка петель и область, внутри которой мелкие детали считаются её частью.
DOORS = {
    0: dict(hinge=(0.95, -1.78, 0.58), lo=(0.78, -1.82, 0.56), hi=(1.30, -0.74, 2.04)),    # водитель
    1: dict(hinge=(-0.95, -1.78, 0.58), lo=(-1.30, -1.82, 0.56), hi=(-0.78, -0.74, 2.04)), # пассажир
    2: dict(hinge=(-0.95, -0.22, 0.49), lo=(-1.30, -0.24, 0.47), hi=(-0.80, 0.82, 2.04)),  # боковая
    3: dict(hinge=(0.77, 2.33, 0.78), lo=(0.0, 2.22, 0.76), hi=(0.80, 2.60, 1.99)),        # задняя левая
    4: dict(hinge=(-0.77, 2.33, 0.78), lo=(-0.80, 2.22, 0.76), hi=(0.0, 2.60, 1.99)),      # задняя правая
}
# Откуда брать детали дверей (имена узлов исходника). Петли остаются на кузове.
DOOR_SOURCES = ("dor_F.L", "dor_B_1.L", "dor_B_2.L", "panel_3.L", "door.002", "door.003",
                "door.004", "Windshield.L.", "Rearview", "Staircase.L", "Rear", "Body", "Forkop.L")

# Ходовая. Числа физики — из uaz_body.gd: колея, высота и вылет ступиц, радиус шины.
WX, HUB_Y, HUB_F, HUB_R, RADIUS = 0.76, 0.377, -1.222, 1.262, 0.397
RAW_HUB, RAW_F, RAW_R, RAW_RADIUS = 0.404, -1.098, 1.405, 0.4305   # то же в исходном файле
FRAME_Y, FRAME_Z = 0.0561, -0.1324      # где в осях физики начало координат кузова
EYE, LEAF_LOW = 0.576, 0.4415           # высота ушек рессоры и её нижнего листа
CHASSIS_SOURCES = ("Chassis1.L", "Chassis.L", "Chassis2.L", "Chassis16.L", "Chassis11.L",
                   "Chassis6.L", "Chassis5.L", "Chassis4.L")

# Из кожуха мотора вырезаем верх: это крышка, её передний край поднимается, шарнир сзади.
# Борта проёма и полка с рычагами остаются на кузове.
HOOD_SOURCE = "engine"
FELT_SOURCES = ("engine", "engine.001")        # кожух мотора и его задняя часть между сиденьями
# Старая кабина: приборы, тумблеры, замок, подрулевые рычаги, колонка, руль, бардачок, передние сиденья, рычаги.
CABIN_REPLACED = ("Dashboard.L", "Toggle", "Toggle.001", "Keys.L", "Turn.001", "Turn.002", "steering", "steering.001",
                  "Glove", "seat_F.L", "Gearshift.L", "Lever_1.L", "Lever_2.L")
# Границы крышки в осях игры: z спереди (за ремнём и вентилятором), z сзади, высота бортов.
HOOD_CUT, HOOD_BACK, HOOD_LOW = 1.46, 0.715, 0.98
TANK_SOURCES = ("Chassis15.L", "Chassis14.L")
HOOD_HINGE = Vector((0.0, -HOOD_BACK, 1.12))   # задний верхний край крышки
# Проёмы в полу под кожухом (x от, x до, z от, z до в осях игры): мотор и радиатор.
FLOOR_HOLES = ((-0.26, 0.26, 0.74, 1.47), (-0.26, 0.26, 1.83, 1.955))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
shift = Matrix.Translation((-CX, 0, 0))
objs = []
for o in [o for o in bpy.data.objects if o.type == "MESH"]:
    src = o.parent.name
    m = shift @ o.matrix_world
    o.parent = None
    o.matrix_world = Matrix.Identity(4)
    o.data.transform(m)
    if m.determinant() < 0:
        o.data.flip_normals()
    o["src"] = src
    objs.append(o)
for o in [o for o in bpy.data.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)


def select(lst):
    bpy.ops.object.select_all(action="DESELECT")
    for o in lst:
        o.select_set(True)
    bpy.context.view_layer.objects.active = lst[0]


def bounds(o):
    v = [w.co for w in o.data.vertices]
    return (Vector([min(c[k] for c in v) for k in range(3)]),
            Vector([max(c[k] for c in v) for k in range(3)]))


def split(o):
    """Разрезать на несвязанные куски (сначала склеив совпадающие вершины)."""
    select([o])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0001)
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")
    return list(bpy.context.selected_objects)


# В исходнике прозрачен весь материал кузова. Стёклам делаем свой материал,
# остальное — непрозрачное: быстрее рисуется и нет ошибок сортировки.
for o in objs:
    if o["src"] == "Windshield.L.":
        glass = o.data.materials[0].copy()
        glass.name = "Glass"
        o.data.materials[0] = glass
for m in bpy.data.materials:
    if m.name != "Glass" and m.node_tree:
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        for l in list(bsdf.inputs["Alpha"].links):
            m.node_tree.links.remove(l)
        bsdf.inputs["Alpha"].default_value = 1.0
        m.surface_render_method = "DITHERED"

def cut_floor(o):
    """Вырезает из пола моторный отсек: в исходнике пол под кожухом сплошной."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    for x0, x1, z0, z1 in FLOOR_HOLES:
        for co, no in (((x0, 0, 0), (1, 0, 0)), ((x1, 0, 0), (1, 0, 0)), ((0, -z0, 0), (0, 1, 0)), ((0, -z1, 0), (0, 1, 0))):
            near = [f for f in bm.faces if x0 - 1 < f.calc_center_median().x < x1 + 1]
            geom = near + list({e for f in near for e in f.edges}) + list({v for f in near for v in f.verts})
            bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no, dist=1e-5)
        inside = [f for f in bm.faces if x0 < f.calc_center_median().x < x1 and z0 < -f.calc_center_median().y < z1]
        bmesh.ops.delete(bm, geom=inside, context="FACES")
    bm.to_mesh(o.data)
    bm.free()


def cut_hood(o):
    """Вырезает из кожуха крышку над мотором и возвращает (крышка, остальное)."""
    rest = o.copy()
    rest.data = o.data.copy()
    bpy.context.collection.objects.link(rest)
    for part, lid in ((o, True), (rest, False)):
        bm = bmesh.new()
        bm.from_mesh(part.data)
        for co, no in (((0, -HOOD_CUT, 0), (0, 1, 0)), ((0, -HOOD_BACK, 0), (0, 1, 0)), ((0, 0, HOOD_LOW), (0, 0, 1))):
            bmesh.ops.bisect_plane(bm, geom=bm.faces[:] + bm.edges[:] + bm.verts[:], plane_co=co, plane_no=no, dist=1e-5)
        def in_lid(f):
            c = f.calc_center_median()
            return HOOD_BACK < -c.y < HOOD_CUT and c.z > HOOD_LOW
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if in_lid(f) != lid], context="FACES")
        # Изнанка: материал односторонний, а поднятую крышку видно с обеих сторон.
        back = bmesh.ops.duplicate(bm, geom=bm.faces[:])["geom"]
        bmesh.ops.reverse_faces(bm, faces=[g for g in back if isinstance(g, bmesh.types.BMFace)])
        bm.to_mesh(part.data)
        bm.free()
        part["whole"] = True                     # не упрощать: иначе разойдётся шов
    return o, rest


felt = bpy.data.materials.new("Felt")             # войлок: картинка повторяется, развёртка не нужна
felt.use_nodes = True
_t = felt.node_tree
_im = _t.nodes.new("ShaderNodeTexImage")
_im.image = bpy.data.images.load(os.path.join(ROOT, "tools", "textures", "felt.jpg"))
_t.links.new(_im.outputs[0], next(n for n in _t.nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"])
for o in objs:
    if o["src"] in FELT_SOURCES:
        o.data.materials.clear()
        o.data.materials.append(felt)

groups = {"Body": [], "Wheel": [], "Hood": []}
CHASSIS = ("Axle_F", "Axle_R", "Hub_FL", "Hub_FR", "SpringF_L", "SpringF_R", "LeafR_L", "LeafR_R", "PropF", "PropR")
groups.update({n: [] for n in CHASSIS})
groups.update({"Door%d" % i: [] for i in DOORS})
for o in objs:
    src = o["src"]
    if src == "glass.L" or src in CABIN_REPLACED:   # стекло прибора висит в воздухе над рулём; старая кабина
        bpy.data.objects.remove(o)
    elif src == "Wheel":
        for p in split(o):
            lo, hi = bounds(p)
            c = (lo + hi) / 2
            side = "L" if c.x > 0 else "R"
            if abs(c.x) > 0.7:            # шина с диском: берём одну, переднюю левую; остальные — её копии
                if c.x > 0 and c.y < 0:
                    groups["Wheel"].append(p)
                else:
                    bpy.data.objects.remove(p)
            elif abs(c.y - 1.4064) < 0.0012:
                bpy.data.objects.remove(p)
            else:                         # барабаны: передние поворачиваются, задние — часть моста
                groups["Hub_F" + side if c.y < 0 else "Axle_R"].append(p)
    elif src in CHASSIS_SOURCES:
        for p in split(o):
            lo, hi = bounds(p)
            c, d = (lo + hi) / 2, hi - lo
            side = "L" if c.x > 0 else "R"
            to = "Body"
            if src in ("Chassis1.L", "Chassis.L", "Chassis2.L", "Chassis16.L"):
                to = "Axle_F" if c.y < 0 else "Axle_R"
            elif src == "Chassis11.L" and d.z > 0.092 and d.x <= 0.11:
                to = ("SpringF_" if c.y < 0 else "LeafR_") + side
            elif src in ("Chassis6.L", "Chassis5.L"):
                to = "PropF" if src == "Chassis6.L" else "PropR"
            elif src == "Chassis4.L":
                to = "PropF" if c.y < -0.1 else "PropR"
            groups[to].append(p)
    elif src == HOOD_SOURCE:
        lid, rest = cut_hood(o)
        groups["Hood"].append(lid)
        groups["Body"].append(rest)
    elif src in TANK_SOURCES:
        bpy.data.objects.remove(o)               # бак по чертежу делает build_units.py
    elif src == "Flor.L":
        cut_floor(o)
        groups["Body"].append(o)
    elif src in DOOR_SOURCES:
        for p in split(o):
            lo, hi = bounds(p)
            for i, d in DOORS.items():
                if all(lo[k] >= d["lo"][k] - 0.01 and hi[k] <= d["hi"][k] + 0.01 for k in range(3)):
                    groups["Door%d" % i].append(p)
                    break
            else:
                groups["Body"].append(p)
    else:
        groups["Body"].append(o)


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def to_physics(name, lst):
    """Переносит ходовую в оси физики и возвращает точку вращения детали."""
    front = name in ("Axle_F", "Hub_FL", "Hub_FR", "SpringF_L", "SpringF_R", "PropF")
    dy = HUB_Y - RAW_HUB                                       # мост ниже кузова на LIFT
    lift = FRAME_Y - dy
    dz = (HUB_F - RAW_F) if front else (HUB_R - RAW_R)
    if name.startswith("Prop"):
        dz = FRAME_Z
    turn = Matrix.Translation((0, -dz, dy)) @ Matrix.Rotation(math.pi, 4, "Z")
    for o in lst:
        o.data.transform(turn)
    verts = [v.co for o in lst for v in o.data.vertices]
    if name.startswith(("Spring", "Leaf")):                    # ушки на раме, середина ходит с мостом
        low, eye = LEAF_LOW + dy, EYE + dy
        for v in verts:
            v.z += lift * (v.z - low) / (eye - low)
        c = sum(verts, Vector()) / len(verts)
        return Vector((c.x, (min(v.y for v in verts) + max(v.y for v in verts)) / 2, eye + lift))
    if name.startswith("Prop"):                                # ближний конец на раздатке, дальний на мосту
        near, far = (-0.215, -0.90) if front else (0.03, 1.21)
        a, b = -(near + dz), -(far + dz)
        for v in verts:
            v.z += lift * min(max(1 - (v.y - a) / (b - a), 0), 1)
        return Vector((0.146, a, 0.459 + dy + lift))
    hub = -HUB_F if front else -HUB_R
    return Vector((0 if name[0] == "A" else WX if name[-1] == "R" else -WX, hub, HUB_Y))


pivots = {"Body": Vector((0, 0, 0)), "Hood": HOOD_HINGE}
pivots.update({"Door%d" % i: Vector(d["hinge"]) for i, d in DOORS.items()})
total = 0
for name in CHASSIS:
    pivots[name] = to_physics(name, groups[name])
for name, lst in groups.items():
    print("GROUP", name, len(lst), sorted({p["src"] for p in lst}) if name != "Body" else "")
    if POTATO:
        for p in lst:
            n = tris(p)
            # Крупным панелям оставляем больше, мелочь (болты, тумблеры) режем сильно.
            lo, hi = bounds(p)
            size = (hi - lo).length
            keep = 1.0 if n < 60 or "whole" in p else max(0.06, min(1.0, 0.45 if size > 1.0 else 0.15 if size > 0.3 else 0.08))
            if keep < 1.0:
                md = p.modifiers.new("d", "DECIMATE")
                md.ratio = keep
                select([p])
                bpy.ops.object.modifier_apply(modifier="d")
    select(lst)
    if len(lst) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    if name not in pivots:
        lo, hi = bounds(o)
        pivots[name] = (lo + hi) / 2
    pv = pivots[name]
    o.data.transform(Matrix.Translation(-pv))
    if name == "Wheel":
        o.data.transform(Matrix.Scale(RADIUS / RAW_RADIUS, 4))
    o.matrix_world = Matrix.Translation(pv)
    o.name = o.data.name = name
    lo, hi = bounds(o)
    total += tris(o)
    print("PART %s tris=%d pivot_godot=(%.3f, %.3f, %.3f) lo=%s hi=%s" % (
        name, tris(o), pv.x, pv.z, -pv.y,
        [round(v, 2) for v in (lo.x, lo.z, -hi.y)], [round(v, 2) for v in (hi.x, hi.z, -lo.y)]))
print("TOTAL", total)

for m in bpy.data.materials:
    print("MAT", m.name, getattr(m, "surface_render_method", ""), [n.type for n in m.node_tree.nodes])
    if POTATO:  # только цвет: без карт нормалей и металла
        nt = m.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for l in list(nt.links):
            if l.to_node == bsdf and l.to_socket.identifier not in ("Base Color", "Alpha"):
                nt.links.remove(l)
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.8
if POTATO:
    for im in bpy.data.images:
        if im.size[0] > 512:
            im.scale(512, 512)

os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False)
print("SAVED", OUT, os.path.getsize(OUT) // 1024, "KB")
