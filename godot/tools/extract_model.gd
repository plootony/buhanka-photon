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
				if key in ["Glass", "Pane", "LensClear", "LensAmber", "LensRed", "TailAmber", "TailMiddle", "TailRed", "NumberGlass"]:
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				if key == "ReverseGlass":  # то же, но стекло даёт тень: без неё под фонарём на двери лежит тонкий контур вместо тени
					m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
				if key in ["CabinPlastic", "BodyPlastic", "LampReflector", "Amber", "LampRuby"] and m.normal_texture:  # зерно пластика, отражателей и цветных вставок: образец 5,5 см, по форме детали
					m.uv1_triplanar = true
					m.uv1_scale = Vector3.ONE * 18.0
				if key in ["ReverseGlass", "NumberGlass"]:  # пишет глубину: грязь с отражателя не ложится поверх стекла, видна только та, что на стекле
					m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
				if key == "Chassis":  # чёрное железо в тени не должно синеть от неба
					m.metallic_specular = 0.2
				if key == "Disc":  # чёрная эмаль не должна синеть; в potato небо отражается и там, куда не заглядывает
					m.metallic_specular = 0.12 if dir == DIRS[0] else 0.3
				if key == "Tire":  # матовая резина: иначе отражение неба светлее рисунка; рисунок виден и под острым углом
					m.metallic_specular = 0.15
					m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				if key.begins_with("Tail") or key in ["ReverseGlass", "NumberGlass"]:  # сетка призмочек фонарей не должна рябить под острым углом
					m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				if m.transparency and (key.begins_with("Tail") or key.begins_with("Lens") or key in ["ReverseGlass", "NumberGlass"]):  # слой грязи тоже прозрачный: стекло рисуется раньше него, иначе грязь то пропадает, то появляется
					m.render_priority = -1
				if file == "bukhanka.glb":  # затенение углов в цвете вершин есть только у этих, остальным он не нужен
					m.vertex_color_use_as_albedo = key in ["Felt", "BodyCoat", "BodyPaint", "BodyPanel"]
				if key == "BodyCoat" and "ultra" in dir:  # лак поверх краски: блик даёт он, сама краска под ним почти матовая
					m.roughness = 0.4
					m.metallic_specular = 0.25
					m.clearcoat_enabled = true
					m.clearcoat = 1.0
					m.clearcoat_roughness = 0.04
				if key == "Seal":  # матовая резина: в щелях дверей не отсвечивает небом
					m.metallic_specular = 0.2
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
