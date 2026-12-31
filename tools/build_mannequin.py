"""Делает из MODELS/Ch36_nonPBR.fbx (Mixamo) персонажа для игры.

  blender -b --factory-startup -P tools/build_mannequin.py -- potato | full

В игре — potato, сглаженный godot/player/build/smooth.py и одетый dress.gd рядом с ним.
"""
import bpy, sys, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "godot", "player", "model", "mannequin.glb")
POTATO = sys.argv[-1] != "full"
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(ROOT, "MODELS", "Ch36_nonPBR.fbx"))
for a in list(bpy.data.actions):
    bpy.data.actions.remove(a)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
arm.animation_data_clear()
arm.name = "Armature"
mesh = next(o for o in bpy.data.objects if o.type == "MESH")
mesh.name = "Body"
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
mesh.select_set(True)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for b in arm.data.bones:  # «mixamorig1:Hips» -> «Hips»
    b.name = b.name.split(":")[-1]
if POTATO:
    bpy.context.view_layer.objects.active = mesh
    md = mesh.modifiers.new("d", "DECIMATE")
    md.ratio = 0.3
    while mesh.modifiers[0] != md:
        bpy.ops.object.modifier_move_up(modifier="d")
    bpy.ops.object.modifier_apply(modifier="d")
    for m in bpy.data.materials:
        nt = m.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for l in list(nt.links):
            if l.to_node == bsdf and l.to_socket.identifier != "Base Color":
                nt.links.remove(l)
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.8
        bsdf.inputs["Alpha"].default_value = 1.0
    for im in bpy.data.images:
        if im.size[0] > 512:
            im.scale(512, 512)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_animations=False)
print("SAVED", len(mesh.data.polygons), os.path.getsize(OUT) // 1024, "KB")
