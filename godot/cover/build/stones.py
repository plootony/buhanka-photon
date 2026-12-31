# Камни и коряги из сканов Poly Haven (CC0): упростить, поставить на ноль, собрать в cover/models/debris.glb.
# blender -b --factory-startup -P stones.py -- <папка ph> <куда.glb>
import bpy, sys, mathutils
src, out = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
done = []
for kind, sets, tris in (("stone", ["rock_moss_set_01", "rock_moss_set_02"], (900, 160)), ("log", ["tree_stump_01", "dead_tree_trunk", "dead_tree_trunk_02"], (3500, 500))):
    n = 0
    for s in sets:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=f"{src}/{s}/m.gltf")
        for o in sorted((o for o in set(bpy.data.objects) - before if o.type == "MESH"), key=lambda o: o.name):
            o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
            v = [x.co for x in o.data.vertices]
            lo = [min(c[i] for c in v) for i in range(3)]; hi = [max(c[i] for c in v) for i in range(3)]
            o.data.transform(mathutils.Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))
            print(kind, n, s, o.name, [round(hi[i] - lo[i], 2) for i in range(3)], len(o.data.polygons))
            for lod, t in enumerate(tris):
                c = o.copy(); c.data = o.data.copy(); bpy.context.collection.objects.link(c)
                c.name = c.data.name = f"{kind}_{n}_{lod}"
                m = c.modifiers.new("d", "DECIMATE"); m.ratio = min(1, t / len(c.data.polygons))
                bpy.context.view_layer.objects.active = c
                bpy.ops.object.modifier_apply(modifier="d")
                done.append(c)
            n += 1
bpy.ops.object.select_all(action="DESELECT")
for c in done: c.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_image_format="JPEG", export_jpeg_quality=88, export_tangents=True)
