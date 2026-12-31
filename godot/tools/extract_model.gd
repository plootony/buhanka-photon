extends SceneTree
## Достаёт из bukhanka.glb, units.glb (агрегаты) и cabin.glb (кабина) меши и материалы в отдельные файлы, на которые ссылаются сцены.
## Запускать после tools/build_body.py (и build_units, build_cabin), импорта проекта и tools/repaint.py:
##   godot --headless --path godot -s res://tools/extract_model.gd

## Лёгкие модели (potato) и полные (ultra). Полных может не быть.
const DIRS: Array[String] = ["res://vehicle/model/", "res://vehicle/model_ultra/"]

## Поверхности, у которых есть износ (PartLook).
const WORN: Array[String] = ["BodyCoat", "BodyBay", "BodyPaint", "BodyGlossBlack", "BodySatin", "Disc", "Body", "Felt", "Chassis", "Units"]
const PAINTED: Array[String] = ["BodyCoat", "BodyBay"] ## Краска кузова: под ней грунт, на ней налёт. Баллончиком красят её и диски
## Заводская краска: в .glb она ещё зелёная. В ultra кузов и двери красит paint.gdshader, цвет у них один
const PAINT := {"BodyCoat": Color(0.325, 0.075, 0.125), "BodyPaint": Color(0.325, 0.075, 0.125), "BodyBay": Color(0.22, 0.055, 0.115), "CabinPaint": Color(0.20, 0.055, 0.115)}
## Материалы, правленные руками, и все, что на своих шейдерах (paint, glass, lamp…): их пересборка не трогает ни в полной модели, ни в лёгкой.
const OWN: Array[String] = ["BodyBay", "Amber", "Red", "Lamp", "LampReflector", "LampRuby", "ReverseInside", "TailInside", "CabinNeedle"]
## Настоящая погрешность упрощённой обшивки полного кузова, м. Godot пишет 0,8 мм: треугольник поперёк угла ниши бака лежит в плоскости борта и ошибкой не считается, и угол срезало уже в метре от машины
const COAT_ERROR := 0.0102
const FULL_WEAR := {"BodyCoat": "paint", "BodyPaint": "paint", "BodyGlossBlack": "shiny"} ## Под каким износом в ultra лежит эмаль и глянец, который отражает мир


func _init() -> void:
	for dir in DIRS:
		for file: String in ["bukhanka.glb", "units.glb", "cabin.glb"]:
			if ResourceLoader.exists(dir + file):
				_extract(dir, file)
	quit()


func _extract(dir: String, file: String) -> void:
	var root := (load(dir + file) as PackedScene).instantiate()
	var mats := {}
	var plain := {} ## Они же до своих шейдеров: по ним делается износ
	var worn := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D"):
		var mesh := mi.mesh.duplicate() as ArrayMesh
		var wear := []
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
				if PAINT.has(key):
					if m.emission_enabled:  # слабое свечение внутри (potato) — той же краской
						m.emission = PAINT[key] * (m.emission.g / m.albedo_color.g)
					m.albedo_color = PAINT[key]
				if key == "Seal":  # матовая резина: в щелях дверей не отсвечивает небом
					m.metallic_specular = 0.2
				if m.normal_texture == null:  # потато-сборка: только цвет
					m.ao_enabled = false
					m.ao_texture = null
				if not (ResourceLoader.exists(path) and (key in OWN or load(path) is ShaderMaterial)):
					ResourceSaver.save(m, path)
				mats[key] = load(path)
				plain[key] = m
			mesh.surface_set_material(s, mats[key])
			wear.append(_wear(dir, file, plain[key], mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_TEX_UV2, worn) if key in WORN else null)
		if mi.name == &"Body" and dir == DIRS[1]:
			for s in mesh.get_surface_count():
				if mesh.surface_get_material(s) == mats.get("BodyCoat"):
					_coarse(mesh, s, COAT_ERROR)
		if wear.any(func(m: Material) -> bool: return m != null):
			mesh.set_meta(&"wear", wear)
			mesh.set_meta(&"at", mi.position)
		var out := dir + "%s.res" % String(mi.name).to_lower()
		var err := ResourceSaver.save(mesh, out)
		print(out, " err=", err, " aabb=", mesh.get_aabb())
	root.free()


## Упрощённые уровни поверхности s — не ближе, чем разрешает погрешность least, м.
func _coarse(mesh: ArrayMesh, s: int, least: float) -> void:
	var surfaces: Array = mesh.get("_surfaces")
	var lods: Array = surfaces[s].get("lods", [])
	for k in range(0, lods.size(), 2):
		lods[k] = maxf(lods[k], least + k * 0.0001) # уровни идут по возрастанию
	surfaces[s]["lods"] = lods
	mesh.set("_surfaces", surfaces)


## Материал износа: повторяет обычный и поверх показывает ржавчину, царапины и пятна (vehicle/wear.gdshaderinc).
func _wear(dir: String, file: String, base: StandardMaterial3D, own_uv: bool, made: Dictionary) -> ShaderMaterial:
	var key := "wear_%s%s" % [base.resource_name.to_lower(), "" if own_uv or file == "units.glb" else "_low"]
	if made.has(key):
		return made[key]
	var full := dir == DIRS[1]
	var m := ShaderMaterial.new()
	var kind: String = "maps" if base.albedo_texture else "solid"
	if full and FULL_WEAR.has(base.resource_name):
		kind = FULL_WEAR[base.resource_name]
	m.shader = load("res://vehicle/wear_%s%s.gdshader" % [kind, "_full" if full else ""])
	m.set_shader_parameter(&"wear_map", load(dir + ("wear_body.png" if own_uv else "wear_units.png" if file == "units.glb" else "wear_chassis.png")))
	m.set_shader_parameter(&"rust_map", load("res://vehicle/wear_rust.png"))
	m.set_shader_parameter(&"tile_map", load("res://vehicle/wear_tile.png"))
	m.set_shader_parameter(&"own_uv", own_uv)
	m.set_shader_parameter(&"tile", 14.0 if own_uv else 8.0)
	m.set_shader_parameter(&"base", base.albedo_color)
	m.set_shader_parameter(&"rough", base.roughness)
	m.set_shader_parameter(&"shine", base.metallic_specular)
	m.set_shader_parameter(&"metal", base.metallic)
	m.set_shader_parameter(&"shade", 1.0 if base.vertex_color_use_as_albedo else 0.0)
	m.set_shader_parameter(&"paintable", base.resource_name in PAINTED + ["Disc"])
	m.set_shader_parameter(&"moss", 1.0 if base.resource_name in PAINTED else 0.0)
	if not base.resource_name in PAINTED + ["BodyPaint"]:  # под чёрной краской навески и дисков — тёмное железо, а не грунт
		m.set_shader_parameter(&"primer", Color(0.30, 0.29, 0.275))
	if base.emission_enabled:
		m.set_shader_parameter(&"glow", base.emission.g * base.emission_energy_multiplier / base.albedo_color.g)
	if base.albedo_texture:
		m.set_shader_parameter(&"albedo_map", base.albedo_texture)
		if full and base.normal_texture:
			m.set_shader_parameter(&"normal_map", base.normal_texture)
			m.set_shader_parameter(&"orm_map", base.roughness_texture)
	ResourceSaver.save(m, dir + key + ".tres")
	made[key] = load(dir + key + ".tres")
	return made[key]
