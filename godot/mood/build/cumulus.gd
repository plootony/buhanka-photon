extends SceneTree
## Облака ясного дня → mood/cumulus.res. Нужна видеокарта: godot --path . -s mood/build/cumulus.gd [-- <снимок.png>]

const SIZE := Vector2i(4096, 1024)
const COVER := 0.645 ## Больше — облаков меньше


func _init() -> void:
	var rd := RenderingServer.create_local_rendering_device()
	var src := RDShaderSource.new()
	src.source_compute = FileAccess.get_file_as_string("res://mood/build/cumulus.glsl")
	var code := rd.shader_compile_spirv_from_source(src)
	print(code.compile_error_compute)
	var shader := rd.shader_create_from_spirv(code)
	var pipe := rd.compute_pipeline_create(shader)
	var f := RDTextureFormat.new()
	f.width = SIZE.x
	f.height = SIZE.y
	f.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	var tex := rd.texture_create(f, RDTextureView.new())
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(tex)
	var set_ := rd.uniform_set_create([u], shader, 0)
	for y in range(0, SIZE.y, 32): # полосами: долгую работу видеокарта обрывает
		var push := PackedInt32Array([SIZE.x, SIZE.y, y]).to_byte_array()
		push.append_array(PackedFloat32Array([COVER]).to_byte_array())
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, pipe)
		rd.compute_list_bind_uniform_set(list, set_, 0)
		rd.compute_list_set_push_constant(list, push, push.size())
		rd.compute_list_dispatch(list, SIZE.x / 8, 4, 1)
		rd.compute_list_end()
		rd.submit()
		rd.sync()
	var img := Image.create_from_data(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8, rd.texture_get_data(tex, 0))
	for path in OS.get_cmdline_user_args():
		img.save_png(path)
	img.generate_mipmaps()
	print(error_string(ResourceSaver.save(ImageTexture.create_from_image(img), "res://mood/cumulus.res", ResourceSaver.FLAG_COMPRESS)))
	quit()
