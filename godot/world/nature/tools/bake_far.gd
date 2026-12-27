extends Node
## Снимает дальние картинки деревьев с готовых моделей: столбец — дерево, ряд — сторона. Нужна видеокарта, поэтому не headless.
## Запускает tools/world/build.sh, руками не нужно.

const Mips := preload("res://world/nature/tools/cutout_mips.gd")
const CELL := {"potato": Vector2i(256, 512), "ultra": Vector2i(512, 1024)}
const SHOT := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2DArray color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying flat float layer;
void vertex() { layer = floor(COLOR.a * 255.0 + 0.5); }
void fragment() {
	vec4 c = texture(color_map, vec3(UV, layer));
	if (c.a < 0.43) discard;
	ALBEDO = c.rgb * 4.0 * COLOR.rgb * COLOR.rgb * 0.5;
}"""


func _ready() -> void:
	var trees := ForestPlants.trees()
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SHOT
	mat.set_shader_parameter("color_map", ForestPlants.layers("color_ultra"))
	var big := SubViewport.new()
	big.transparent_bg = true
	big.own_world_3d = true
	big.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	big.size = Vector2i(1024, 2048)
	add_child(big)
	var node := MeshInstance3D.new()
	node.material_override = mat
	big.add_child(node)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	big.add_child(cam)
	var sizes := PackedFloat32Array()
	var sheets := {}
	for mode: String in CELL:
		sheets[mode] = Image.create(CELL[mode].x * trees.size(), CELL[mode].y * ForestPlants.SIDES, false, Image.FORMAT_RGBA8)
	for i in trees.size():
		node.mesh = ForestPlants.mesh(trees[i].x, trees[i].y, 0)
		var box := node.mesh.get_aabb()
		var wide := 2.0 * maxf(maxf(-box.position.x, box.end.x), maxf(-box.position.z, box.end.z))
		var size := maxf(box.end.y + ForestPlants.SINK, wide * 2.0) * 1.02
		sizes.append(size)
		cam.size = size
		for k in ForestPlants.SIDES:
			var a := TAU * k / ForestPlants.SIDES
			cam.position = Vector3(sin(a) * 40.0, size * 0.5 - ForestPlants.SINK, cos(a) * 40.0)
			cam.rotation = Vector3(0, a, 0)
			for _f in 2:
				await RenderingServer.frame_post_draw
			var shot := big.get_texture().get_image()
			shot.convert(Image.FORMAT_RGBA8)
			# Пустые точки закрашиваем средним цветом дерева, чтобы по краям не было тёмной каймы
			var full := Image.create(shot.get_width(), shot.get_height(), false, Image.FORMAT_RGBA8)
			full.fill(_average(shot))
			full.blend_rect(shot, Rect2i(Vector2i.ZERO, shot.get_size()), Vector2i.ZERO)
			for mode: String in ["ultra", "potato"]:
				var cell: Vector2i = CELL[mode]
				while shot.get_width() > cell.x:
					shot.resize(shot.get_width() / 2, shot.get_height() / 2, Image.INTERPOLATE_BILINEAR)
					full.resize(full.get_width() / 2, full.get_height() / 2, Image.INTERPOLATE_BILINEAR)
				var alpha := shot.get_data()
				var data := full.get_data()
				for j in range(3, data.size(), 4):
					data[j] = alpha[j]
				(sheets[mode] as Image).blit_rect(Image.create_from_data(cell.x, cell.y, false, Image.FORMAT_RGBA8, data), Rect2i(Vector2i.ZERO, cell), Vector2i(i, k) * cell)
	for mode: String in CELL:
		var img := Mips.make(sheets[mode])
		img.compress_from_channels(Image.COMPRESS_S3TC, Image.USED_CHANNELS_RGBA)
		var pack := Resource.new()
		pack.set_meta(&"image", img)
		pack.set_meta(&"sizes", sizes)
		print("Дальние картинки ", mode, " ", img.get_size(), " ошибка ", ResourceSaver.save(pack, ForestPlants.MODELS + "far_%s.res" % mode, ResourceSaver.FLAG_COMPRESS))
	get_tree().quit()


func _average(shot: Image) -> Color:
	var img := shot.duplicate() as Image
	img.resize(64, 128, Image.INTERPOLATE_NEAREST)
	var sum := Vector3.ZERO
	var n := 0
	for y in 128:
		for x in 64:
			var c := img.get_pixel(x, y)
			if c.a > 0.5:
				sum += Vector3(c.r, c.g, c.b)
				n += 1
	sum /= maxi(n, 1)
	return Color(sum.x, sum.y, sum.z)
