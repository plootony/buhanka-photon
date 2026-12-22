extends SceneTree
## Достаёт из bukhanka.glb, units.glb (агрегаты) и cabin.glb (кабина) меши и материалы в отдельные файлы, на которые ссылаются сцены.
## Запускать после tools/build_body.py (и build_units, build_cabin) и импорта проекта:
##   godot --headless --path godot -s res://tools/extract_model.gd

## Лёгкие модели (potato) и полные (ultra). Полных может не быть.
const DIRS: Array[String] = ["res://vehicle/model/", "res://vehicle/model_ultra/"]


func _init() -> void:
	for dir in DIRS:
		for file: String in ["bukhanka.glb", "units.glb", "cabin.glb"]:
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
				if key == "Felt":  # войлок кожуха: картинка повторяется по форме, развёртка исходника ему не подходит
					m.uv1_triplanar = true
					m.uv1_scale = Vector3.ONE * 1.7  # образец 60 см
					m.roughness = 1.0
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
