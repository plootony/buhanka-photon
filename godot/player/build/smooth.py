"""Сглаживает манекен: одно разбиение поверхности, веса костей сохраняются. Вблизи (руки на руле) грани не видны.
Второй шаг, после tools/build_mannequin.py; дальше импорт и dress.gd. Исходный и новый файл могут быть одним.
blender -b --factory-startup -P player/build/smooth.py -- исходный.glb player/model/mannequin.glb"""
import bpy, sys
src, dst = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
me = next(o for o in bpy.data.objects if o.type == "MESH" and o.find_armature())
for o in list(bpy.data.objects):
    if o.type == "MESH" and o != me:
        bpy.data.objects.remove(o)
bpy.context.view_layer.objects.active = me
me.select_set(True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.mesh.remove_doubles(threshold=1e-5)
bpy.ops.mesh.tris_convert_to_quads(face_threshold=1.0, shape_threshold=1.0)
bpy.ops.object.mode_set(mode="OBJECT")
m = me.modifiers.new("Smooth", "SUBSURF")
m.levels = 1
bpy.ops.object.modifier_move_to_index(modifier=m.name, index=0)
bpy.ops.object.modifier_apply(modifier=m.name)
bpy.ops.object.shade_smooth()
print("вершин:", len(me.data.vertices))
bpy.ops.export_scene.gltf(filepath=dst, export_format="GLB", export_animations=False, export_skins=True)
