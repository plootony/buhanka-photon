extends SceneTree
## Сырьё sky.py -> текстуры. godot --headless --path . -s mood/build/pack.gd -- <папка с сырьём>

func _init() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	_save(dir + "/clouds.raw", 4096, 1024, Image.FORMAT_RH, "res://mood/clouds.res", true)
	_save(dir + "/ridges.raw", 4096, 1, Image.FORMAT_RGBAH, "res://mood/ridges.res", false)
	quit()


func _save(from: String, w: int, h: int, format: Image.Format, to: String, mips: bool) -> void:
	if not FileAccess.file_exists(from):
		return
	var img := Image.create_from_data(w, h, false, format, FileAccess.get_file_as_bytes(from))
	if mips:
		img.generate_mipmaps()
	print(to, " ", error_string(ResourceSaver.save(ImageTexture.create_from_image(img), to, ResourceSaver.FLAG_COMPRESS)))
