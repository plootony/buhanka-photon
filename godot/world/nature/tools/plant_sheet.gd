extends Node3D
## Все растения в ряд, чтобы посмотреть рецепты. Рядом с деревьями столб 2 м.
##   godot --path godot res://world/nature/tools/plant_sheet.tscn -- <папка>

func _ready() -> void:
	var out := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.64, 0.66)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.73, 0.78)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.6, 0.8, 0)
	sun.light_energy = 0.6
	add_child(sun)
	var cam := Camera3D.new()
	add_child(cam)
	cam.current = true
	var mat := ForestPlants.material()
	var k := ForestPlants.Kind
	for level in 2:
		await _row(cam, mat, out + "/trees_%d.png" % level, [[k.BIRCH, 0], [k.BIRCH, 1], [k.BIRCH, 2], [k.PINE, 0], [k.PINE, 1], [k.PINE, 2], [k.SPRUCE, 0], [k.SPRUCE, 1]], level, 7.0, 25.0)
		await _row(cam, mat, out + "/small_%d.png" % level, [[k.YOUNG, 0], [k.YOUNG, 1], [k.BUSH, 0], [k.BUSH, 1]], level, 2.4, 3.2)
		await _row(cam, mat, out + "/low_%d.png" % level, [[k.STUMP, 0], [k.STUMP, 1], [k.ROCK, 0], [k.ROCK, 1], [k.ROCK, 2], [k.LOG, 0]], level, 1.5, 1.0)
	get_tree().quit()


func _row(cam: Camera3D, mat: Material, file: String, list: Array, level: int, step: float, tall: float) -> void:
	var row := Node3D.new()
	add_child(row)
	for i in list.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true  # без него в Compatibility цвет вершины умножается на ноль
		mm.mesh = ForestPlants.mesh(list[i][0], list[i][1], level)
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D())
		mm.set_instance_color(0, Color.WHITE)
		mm.set_instance_custom_data(0, Color(0.5, 0, 0))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = mat
		node.position.x = i * step
		row.add_child(node)
	var post := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.1, 2, 0.1)
	post.mesh = box
	post.position = Vector3(-step * 0.5, 1, 0)
	row.add_child(post)
	cam.fov = 30.0
	cam.position = Vector3((list.size() - 1) * step * 0.5, tall * 0.5, maxf(tall, list.size() * step * 0.5625) * 0.5 / tan(deg_to_rad(15.0)) * 1.05)
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(file)
	row.queue_free()
