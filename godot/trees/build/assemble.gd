extends SceneTree
## Собирает из *.raw и *.bin готовое в trees/data: наборы текстур, модели, съёмку дальних картинок.
##   godot --path godot -s res://trees/build/assemble.gd -- <папка исходников> tex|mesh|shoot|far

const OUT := "res://trees/data"
const VIEWS := 8
const CELL := 1024

var src := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	src = args[0]
	for i in 3:
		await process_frame
	DirAccess.make_dir_recursive_absolute(OUT)
	match args[1]:
		"tex":
			pack("leaf_color", ["birch", "broad", "spruce", "pine"] as Array[String], "_c", 2048, true)
			pack("leaf_bump", ["birch", "broad", "spruce", "pine"], "_n", 2048, false)
			pack("bark_color", ["bark_birch", "bark_broad", "bark_spruce", "bark_pine"], "_c", 1024, true)
			pack("bark_bump", ["bark_birch", "bark_broad", "bark_spruce", "bark_pine"], "_n", 1024, false)
			quit()
		"mesh":
			meshes()
			quit()
		"shoot":
			await shoot()
			quit()
		"far":
			for k: String in ["c", "n"]:
				var img := Image.create_from_data(2048, 4096, true, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(src + "/out/far_%s.raw" % k))
				img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB if k == "c" else Image.COMPRESS_SOURCE_GENERIC)
				ResourceSaver.save(ImageTexture.create_from_image(img), OUT + "/far_%s.res" % ("color" if k == "c" else "bump"), ResourceSaver.FLAG_COMPRESS)
			quit()


func pack(to: String, names: Array[String], suffix: String, size: int, srgb: bool) -> void:
	var list: Array[Image] = []
	for n in names:
		var img := Image.create_from_data(size, size, true, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes("%s/out/%s%s.raw" % [src, n, suffix]))
		img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB if srgb else Image.COMPRESS_SOURCE_GENERIC)
		list.append(img)
	var t := Texture2DArray.new()
	t.create_from_images(list)
	print(to, " ", ResourceSaver.save(t, "%s/%s.res" % [OUT, to], ResourceSaver.FLAG_COMPRESS), " ", list[0].get_format(), " ", list[0].has_mipmaps())


func names() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(src + "/mesh/trees.json"))


func meshes() -> void:
	DirAccess.copy_absolute(src + "/mesh/trees.json", OUT + "/trees.json")
	for row: Dictionary in names():
		for lod in 3:
			var f := FileAccess.open("%s/mesh/%s_%d.bin" % [src, row.name, lod], FileAccess.READ)
			var mesh := ArrayMesh.new()
			for i in 2:
				var n := f.get_32()
				var m := f.get_32()
				var a := []
				a.resize(Mesh.ARRAY_MAX)
				a[Mesh.ARRAY_VERTEX] = f.get_buffer(n * 12).to_vector3_array()
				a[Mesh.ARRAY_NORMAL] = f.get_buffer(n * 12).to_vector3_array()
				a[Mesh.ARRAY_TEX_UV] = f.get_buffer(n * 8).to_vector2_array()
				a[Mesh.ARRAY_TEX_UV2] = f.get_buffer(n * 8).to_vector2_array()
				a[Mesh.ARRAY_COLOR] = f.get_buffer(n * 16).to_color_array()
				a[Mesh.ARRAY_INDEX] = f.get_buffer(m * 4).to_int32_array()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			mesh.custom_aabb = mesh.get_aabb().grow(0.8)
			ResourceSaver.save(mesh, "%s/%s_%d.res" % [OUT, row.name, lod], ResourceSaver.FLAG_COMPRESS)


func shoot() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.use_hdr_2d = false
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.far = 200.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	cam.environment = env
	vp.add_child(cam)
	var mi := MeshInstance3D.new()
	vp.add_child(mi)
	var mats: Array[ShaderMaterial] = []
	for k: String in ["bark", "leaf"]:
		var m := ShaderMaterial.new()
		m.shader = load("res://trees/%s.gdshader" % k)
		m.set_shader_parameter(&"color_map", load(OUT + "/%s_color.res" % k))
		m.set_shader_parameter(&"bump_map", load(OUT + "/%s_bump.res" % k))
		mats.append(m)
	var list := names()
	for v in list.size():
		var row: Dictionary = list[v]
		var size: float = frame(row)
		mi.mesh = load("%s/%s_0.res" % [OUT, row.name])
		for i in 2:
			mi.set_surface_override_material(i, mats[i])
		cam.size = size
		for mode: int in [1, 2]:
			for m in mats:
				m.set_shader_parameter(&"bake", mode)
			for q in VIEWS:
				var a := TAU * q / VIEWS
				cam.position = Vector3(sin(a), 0, cos(a)) * 60.0 + Vector3(0, size * 0.5 - 0.4, 0)
				cam.look_at(Vector3(0, size * 0.5 - 0.4, 0))
				for w in 3:
					await process_frame
				await RenderingServer.frame_post_draw
				var img := vp.get_texture().get_image()
				img.convert(Image.FORMAT_RGBA8)
				FileAccess.open("%s/shoot/%d_%d_%d.raw" % [src, v, mode, q], FileAccess.WRITE).store_buffer(img.get_data())
	print("снято")


## Сторона квадрата картинки, м: то же считает trees.gd.
static func frame(row: Dictionary) -> float:
	return maxf(row.height + 0.8, row.reach * 2.0 + 0.4)
