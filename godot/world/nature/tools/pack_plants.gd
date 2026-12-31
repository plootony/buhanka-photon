extends SceneTree
## Упаковка сырья от tools/world/build_plants.mjs: сетки в ArrayMesh, текстуры всей природы в два общих набора слоёв.
##   godot --headless --path godot -s res://world/nature/tools/pack_plants.gd -- <папка с сырьём>
## Запускает tools/world/build.sh, руками не нужно.

const Mips := preload("res://world/nature/tools/cutout_mips.gd")
const TO := "res://world/nature/plants/"
const SIDE := {"potato": 512, "ultra": 1024}


func _init() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TO))
	var layers := {}  # имя -> сведения
	var files: Array[Dictionary] = []
	for file in DirAccess.get_files_at(from):
		if file.ends_with(".json"):
			var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from.path_join(file)))
			files.append(info)
			for l: Dictionary in info.layers:
				layers[l.name] = l  # слой общий для нескольких рецептов: берём из последнего по алфавиту
	var names := layers.keys()
	names.sort()
	for info in files:
		for plant: Dictionary in info.plants:
			for k: int in plant.levels.size():
				_mesh(from, plant, k, info.layers.map(func(l: Dictionary) -> int: return names.find(l.name)))
	for mode: String in SIDE:
		_textures(from, names.map(func(n: String) -> Dictionary: return layers[n]), mode)
	print("Слои: ", ", ".join(names))
	quit()


func _mesh(from: String, plant: Dictionary, k: int, ids: Array) -> void:
	var raw := FileAccess.get_file_as_bytes(from.path_join("%s_%d.bin" % [plant.name, k]))
	var n := int(plant.levels[k].vertices)
	var at := [0]
	var take := func(bytes: int) -> PackedByteArray:
		at[0] += bytes
		return raw.slice(at[0] - bytes, at[0])
	var p: PackedFloat32Array = take.call(n * 12).to_float32_array()
	var nor: PackedFloat32Array = take.call(n * 12).to_float32_array()
	var c: PackedFloat32Array = take.call(n * 12).to_float32_array()
	var uv: PackedFloat32Array = take.call(n * 8).to_float32_array()
	var w: PackedFloat32Array = take.call(n * 8).to_float32_array()
	var l: PackedInt32Array = take.call(n * 4).to_int32_array()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv1 := PackedVector2Array()
	var uv2 := PackedVector2Array()
	for i in n:
		verts.append(Vector3(p[i * 3], p[i * 3 + 1], p[i * 3 + 2]))
		normals.append(Vector3(nor[i * 3], nor[i * 3 + 1], nor[i * 3 + 2]))
		# Цвет вершины линейный, до 4 (рыжий верх сосны ярче своей текстуры), в 8 битах тёмное ступенчато: храним корень из четверти. Номер слоя — в прозрачности
		var layer: int = ids[l[i]] if not ids.is_empty() else 0
		colors.append(Color(sqrt(clampf(c[i * 3] / 4.0, 0, 1)), sqrt(clampf(c[i * 3 + 1] / 4.0, 0, 1)), sqrt(clampf(c[i * 3 + 2] / 4.0, 0, 1)), layer / 255.0))
		uv1.append(Vector2(uv[i * 2], uv[i * 2 + 1]))
		uv2.append(Vector2(w[i * 2], w[i * 2 + 1]))
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv1
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = (take.call(int(plant.levels[k].indices) * 4) as PackedByteArray).to_int32_array()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	ResourceSaver.save(mesh, "%s%s_%d.res" % [TO, plant.name, k], ResourceSaver.FLAG_COMPRESS)


func _textures(from: String, layers: Array, mode: String) -> void:
	var side: int = SIDE[mode]
	var color: Array[Image] = []
	var bump: Array[Image] = []
	for l: Dictionary in layers:
		var n := int(l.side)
		var read := func(map: String) -> Image:
			return Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(from.path_join("%s.%s" % [l.file, map])))
		var img: Image = read.call("albedo")
		var orm: Image = read.call("orm")
		# Щели коры затеняем прямо в цвете: отдельной карты затенения нет
		var a := img.get_data()
		var o := orm.get_data()
		for i in range(0, a.size(), 4):
			var ao := 0.45 + 0.55 * o[i] / 255.0
			a[i] = int(a[i] * ao)
			a[i + 1] = int(a[i + 1] * ao)
			a[i + 2] = int(a[i + 2] * ao)
			if not l.cutout:
				a[i + 3] = 255
		img = Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, a)
		if l.cutout:
			img.fix_alpha_edges()
		color.append(_shrink(img, side, l.cutout))
		if mode == "ultra":
			# R, G — наклон, B — шероховатость
			var nor: Image = read.call("normal")
			var b := nor.get_data()
			for i in range(0, b.size(), 4):
				b[i + 2] = o[i + 1]
				b[i + 3] = 255
			nor = Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, b)
			bump.append(_shrink(nor, side, false))
	_save_layers(color, "color_" + mode)
	if not bump.is_empty():
		_save_layers(bump, "bump_" + mode)


func _shrink(img: Image, side: int, cutout: bool) -> Image:
	if img.get_width() != side:
		img.resize(side, side, Image.INTERPOLATE_LANCZOS)
	if cutout:
		return Mips.make(img)
	img.generate_mipmaps()
	return img


func _save_layers(images: Array[Image], title: String) -> void:
	for img in images:
		img.compress_from_channels(Image.COMPRESS_S3TC, Image.USED_CHANNELS_RGBA)
	# Без окна Godot не хранит содержимое Texture2DArray, поэтому кладём картинки, а набор собирает ForestPlants.layers()
	var pack := Resource.new()
	pack.set_meta(&"images", images)
	var err := ResourceSaver.save(pack, TO + title + ".res", ResourceSaver.FLAG_COMPRESS)
	print(title, " ", images[0].get_width(), " формат ", images[0].get_format(), " ошибка ", err)
