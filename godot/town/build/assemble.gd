extends SceneTree
## Собирает из *.raw и *.bin готовое в town/data.
##   godot --path godot -s res://town/build/assemble.gd -- <папка> tex|sign|mesh

const OUT := "res://town/data"
var src := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	src = args[0]
	DirAccess.make_dir_recursive_absolute(OUT)
	if args[1] == "tex":
		_pack("color", "c", 12, true)
		_pack("bump", "n", 12, false)
		var img := _image("n12")
		img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)
		ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "/dirt.res", ResourceSaver.FLAG_COMPRESS)
	elif args[1] == "sign":
		_repaint("color", "c10", true)
		_repaint("bump", "n10", false)
	else:
		for f in DirAccess.get_files_at(src):
			if f.ends_with(".bin"):
				_mesh(f.get_basename())
		var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OUT + "/plan.json"))
		var img := Image.create_from_data(int(plan.mask[0]), int(plan.mask[1]), false, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(src + "/mask.raw"))
		ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "/mask.res", ResourceSaver.FLAG_COMPRESS)
	quit()


func _image(name: String) -> Image:
	return Image.create_from_data(1024, 1024, true, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes("%s/%s.raw" % [src, name]))


func _pack(to: String, prefix: String, count: int, srgb: bool) -> void:
	var list: Array[Image] = []
	for i in count:
		var img := _image(prefix + str(i))
		img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
		list.append(img)
	var t := Texture2DArray.new()
	t.create_from_images(list)
	print(to, " ", ResourceSaver.save(t, "%s/%s.res" % [OUT, to], ResourceSaver.FLAG_COMPRESS))


## Заменить только лист вывесок (слой 10).
func _repaint(to: String, from: String, srgb: bool) -> void:
	var old: Texture2DArray = load("%s/%s.res" % [OUT, to])
	var list: Array[Image] = []
	for i in old.get_layers():
		list.append(old.get_layer_data(i))
	list[10] = _image(from)
	list[10].compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
	var t := Texture2DArray.new()
	print(to, " ", t.create_from_images(list), " ", ResourceSaver.save(t, "%s/%s.res" % [OUT, to], ResourceSaver.FLAG_COMPRESS))


## Файл: число поверхностей; у каждой — вид (0 стена, 1 стекло, 2 тень), вершины, индексы.
func _mesh(name: String) -> void:
	var f := FileAccess.open("%s/%s.bin" % [src, name], FileAccess.READ)
	var mesh := ArrayMesh.new()
	for i in f.get_32():
		var kind := f.get_32()
		var n := f.get_32()
		var m := f.get_32()
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = f.get_buffer(n * 12).to_vector3_array()
		var flags := 0
		if kind < 2:
			a[Mesh.ARRAY_NORMAL] = f.get_buffer(n * 12).to_vector3_array()
			a[Mesh.ARRAY_TANGENT] = f.get_buffer(n * 16).to_float32_array()
			a[Mesh.ARRAY_TEX_UV] = f.get_buffer(n * 8).to_vector2_array()
			a[Mesh.ARRAY_COLOR] = f.get_buffer(n * 16).to_color_array()
			a[Mesh.ARRAY_CUSTOM0] = f.get_buffer(n * 8)
			a[Mesh.ARRAY_CUSTOM1] = f.get_buffer(n * 4)
			flags = Mesh.ARRAY_CUSTOM_RGBA_HALF << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT | Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		a[Mesh.ARRAY_INDEX] = f.get_buffer(m * 4).to_int32_array()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, flags)
		mesh.surface_set_name(mesh.get_surface_count() - 1, ["wall", "glass", "shadow"][kind])
	ResourceSaver.save(mesh, "%s/%s.res" % [OUT, name], ResourceSaver.FLAG_COMPRESS)
