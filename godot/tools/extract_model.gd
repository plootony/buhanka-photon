extends SceneTree
## Достаёт из bukhanka.glb и units.glb (агрегаты) меши и материалы в отдельные файлы, на которые ссылаются сцены.
## Запускать после tools/build_bukhanka.py и импорта проекта:
##   godot --headless --path godot -s res://tools/extract_model.gd

const DIR := "res://vehicle/model/"


func _init() -> void:
	for file: String in ["bukhanka.glb", "units.glb"]:
		_extract(file)
	quit()


func _extract(file: String) -> void:
	var root := (load(DIR + file) as PackedScene).instantiate()
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D"):
		var mesh := mi.mesh.duplicate() as ArrayMesh
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			var key := src.resource_name
			if not mats.has(key):
				var path := DIR + "mat_%s.tres" % key.to_lower()
				var m := src.duplicate() as StandardMaterial3D
				if key == "Glass":
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				if m.normal_texture == null:  # потато-сборка: только цвет
					m.ao_enabled = false
					m.ao_texture = null
				ResourceSaver.save(m, path)
				mats[key] = load(path)
			mesh.surface_set_material(s, mats[key])
		var out := DIR + "%s.res" % String(mi.name).to_lower()
		var err := ResourceSaver.save(mesh, out)
		print(out, " err=", err, " aabb=", mesh.get_aabb())
	root.free()
