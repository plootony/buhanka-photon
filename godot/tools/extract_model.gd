extends SceneTree
## Достаёт из bukhanka.glb и units.glb (агрегаты) меши и материалы в отдельные файлы, на которые ссылаются сцены.
## Запускать после tools/build_bukhanka.py и импорта проекта:
##   godot --headless --path godot -s res://tools/extract_model.gd

## Лёгкие модели (potato) и полные (ultra). Полных может не быть.
const DIRS: Array[String] = ["res://vehicle/model/", "res://vehicle/model_ultra/"]


func _init() -> void:
	for dir in DIRS:
		for file: String in ["bukhanka.glb", "units.glb"]:
			if ResourceLoader.exists(dir + file):
				_extract(dir, file)
	quit()


func _extract(dir: String, file: String) -> void:
	var root := (load(dir + file) as PackedScene).instantiate()
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D"):
		var mesh := mi.mesh.duplicate() as ArrayMesh
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			var key := src.resource_name
			if not mats.has(key):
				var path := dir + "mat_%s.tres" % key.to_lower()
				var m := src.duplicate() as StandardMaterial3D
				if key == "Glass":
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				if m.normal_texture == null:  # потато-сборка: только цвет
					m.ao_enabled = false
					m.ao_texture = null
				ResourceSaver.save(m, path)
				mats[key] = load(path)
			mesh.surface_set_material(s, mats[key])
		var out := dir + "%s.res" % String(mi.name).to_lower()
		var err := ResourceSaver.save(mesh, out)
		print(out, " err=", err, " aabb=", mesh.get_aabb())
	root.free()
