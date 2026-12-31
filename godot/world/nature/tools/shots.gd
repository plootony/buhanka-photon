extends Node3D
## Снимки леса с одних и тех же мест, в той графике, что выбрана (override.cfg). Числа скорости здесь не меряются.
##   godot --path godot res://world/nature/tools/shots.tscn -- <папка> [начало имени снимка ...]

var main: Node3D
var ground: ForestGround
var cam := Camera3D.new()
var out := "user://forest"
var only: PackedStringArray = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
		only = args.slice(1)
	DirAccess.make_dir_recursive_absolute(out)
	var from := Time.get_ticks_msec()
	main = load("res://game/polygon.tscn").instantiate()
	add_child(main)
	print("Сцена собрана за %d мс" % (Time.get_ticks_msec() - from))
	ground = main.get_node(^"Ground")
	_run.call_deferred()


func _run() -> void:
	Net.start_local("")
	await get_tree().physics_frame
	main.get_node(^"HUD").hide()
	var bus: Node3D = get_tree().get_first_node_in_group(&"vehicles")
	Net.local_player.process_mode = Node.PROCESS_MODE_DISABLED  # иначе игрок каждый кадр возвращает свою камеру
	add_child(cam)
	cam.far = 300.0
	cam.current = true
	for i in 60:
		await get_tree().process_frame
	await _road("start", 95.0, 1.7, 80.0, 1.2)
	await _road("wheel", 74.0, 1.65, 60.0, 1.3)
	await _road("mud", 50.0, 1.7, 36.0, 0.2)
	await _road("climb", 20.0, 1.7, 2.0, 3.0)
	await _road("top", -20.0, 1.7, -36.0, 1.0)
	await _road("end", -62.0, 1.7, -80.0, 1.0)
	await _spot("verge", Vector3(ground.road.x_at(0.0) + 4.5, 1.6, 0.0), Vector3(ground.road.x_at(-14.0), 1.0, -14.0))
	await _spot("thick", Vector3(-45, 1.7, -20), Vector3(-60, 1.7, -34))
	await _spot("edge", Vector3(ground.road.x_at(-91.0), 1.7, -91.0), Vector3(ground.road.x_at(-91.0) + 6.0, 1.7, -110.0))
	var view: ForestView = ground.get_node(^"View")
	view.weather(1.0, 0.0)
	await _road("wet", 20.0, 1.7, 2.0, 3.0)
	view.weather(0.0, 1.0)
	await _road("snow", 20.0, 1.7, 2.0, 3.0)
	view.weather(0.0, 0.0)
	for kind: ForestPlants.Kind in [ForestPlants.Kind.LOG, ForestPlants.Kind.ROCK, ForestPlants.Kind.STUMP]:
		var at := _nearest(kind)
		await _spot("low_" + ForestPlants.title(kind, 0).get_slice("_", 0), at + Vector3(2.2, 1.5, 2.8), at + Vector3(0, 0.2, 0))
	await _spot("above", Vector3(-10, 30, 60), Vector3(-6, 0, 5))
	await _yard()
	if bus:
		var at := bus.global_position
		await _snap("bus", at + Vector3(4.5, 1.6, -6.0), at + Vector3(0, 1.0, 0))
	get_tree().quit()


## Просека и поляна полигона.
func _yard() -> void:
	var spur := ground.spur
	await _spot("fork", Vector3(-1, 1.7, 80), Vector3(16, 1.5, 79))
	await _spot("spur", Vector3(24, 1.7, spur.x_at(24)), Vector3(40, 1.3, spur.x_at(40)))
	await _spot("yard_in", Vector3(72, 1.7, spur.x_at(72)), Vector3(110, 1.0, 60))
	await _lane("yard_edge", Vector3(-73, 1.7, 20), Vector3(0, 0.5, 0))
	await _lane("yard_road", Vector3(-0.45, 1.65, 70), Vector3(0, 1.2, 40))
	await _lane("yard_dirt", Vector3(-38, 1.7, 70), Vector3(-30, 0.0, 40))
	await _lane("yard_logs", Vector3(-18, 1.5, 37), Vector3(-15.5, 0.0, 31))
	await _lane("yard_steps", Vector3(-20, 1.7, 22), Vector3(-15, 0.0, 5))
	await _lane("yard_jump", Vector3(-23, 1.7, -29), Vector3(-16, 0.4, -20))
	await _lane("yard_hills", Vector3(20, 1.7, 62), Vector3(32, 1.0, 30))
	await _lane("yard_steep", Vector3(20, 1.7, -30), Vector3(32, 1.0, -48))
	await _lane("yard_pit", Vector3(52, 2.5, 68), Vector3(63, -0.3, 45))
	await _lane("yard_slope", Vector3(52, 1.7, 0), Vector3(66, 1.0, -30))
	await _lane("yard_comb", Vector3(-38, 1.7, 52), Vector3(-31, 0.0, 34))
	await _lane("yard_top", Vector3(32, 1.7, -50), Vector3(-40, 0.0, 10))
	await _lane("yard_east", Vector3(-10, 1.7, -20), Vector3(80, 1.0, 10))
	await _lane("yard_north", Vector3(0, 1.7, -60), Vector3(-60, 3.0, -92))
	await _lane("yard_above", Vector3(-95, 60, 95), Vector3(5, 0, -5))
	await _lane("yard_plan", Vector3(0, 130, 40), Vector3(0, 0, 0))


## Точки от бетонки полигона.
func _lane(shot: String, from: Vector3, to: Vector3) -> void:
	await _spot(shot, from + ProvingLanes.AT, to + ProvingLanes.AT)


## Ближайший к середине дороги предмет этого вида.
func _nearest(kind: ForestPlants.Kind) -> Vector3:
	var best := Vector3(1e6, 0, 0)
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			if item.kind == kind and item.at.origin.length() < best.length():
				best = item.at.origin
	return Vector3(best.x, 0, best.z)


func _road(shot: String, z: float, up: float, to_z: float, to_up: float) -> void:
	await _spot(shot, Vector3(ground.road.x_at(z), up, z), Vector3(ground.road.x_at(to_z), to_up, to_z))


## Высоты — от земли.
func _spot(shot: String, from: Vector3, to: Vector3) -> void:
	await _snap(shot, from + Vector3.UP * ground.height(from.x, from.z), to + Vector3.UP * ground.height(to.x, to.z))


func _snap(shot: String, from: Vector3, to: Vector3) -> void:
	if not only.is_empty() and not Array(only).any(func(p: String) -> bool: return shot.begins_with(p)):
		return
	cam.current = true
	cam.global_position = from
	cam.look_at(to)
	for i in 20:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(out.path_join(shot + ".png"))
	var with := _count()
	ground.get_node(^"View").hide()
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var bare := _count()
	ground.get_node(^"View").show()
	print("СНИМОК %-6s лес добавляет: вызовов %d, треугольников %d тыс." % [shot, with.x - bare.x, (with.y - bare.y) / 1000])


## Сколько нарисовано за кадр: вызовы и треугольники. На скорость компьютера это не опирается.
func _count() -> Vector2i:
	return Vector2i(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
