extends Node3D
## Кадры для проверки ряби и подгрузки. Дальше их сравнивает tools/world/flicker.sh, руками не нужно.
##   shake — камера поворачивается на четверть точки за кадр, ветра нет: на гладкой картинке кадры почти одинаковы, рябь даёт разницу
##   shadow — заметна ли граница теней: печатает, сколько точек меняется, если тени тянуть до 240 м; сравнение — с 42 м
##   ride  — проезд 40 км/ч, 30 кадров в секунду, для просмотра глазами

const SHAKE := 16
const SPOTS := {"wheel": [74.0, 60.0], "climb": [20.0, 2.0], "end": [-62.0, -80.0]}

var main: Node3D
var ground: ForestGround
var cam := Camera3D.new()
var out := ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	main = load("res://world/nature/forest_main.tscn").instantiate()
	add_child(main)
	ground = main.get_node(^"ProvingGround")
	_run.call_deferred(args.slice(1))


func _run(what: PackedStringArray) -> void:
	Net.start_local("")
	await get_tree().physics_frame
	main.get_node(^"HUD").hide()
	Net.local_player.process_mode = Node.PROCESS_MODE_DISABLED
	for bus: Node3D in get_tree().get_nodes_in_group(&"vehicles"):
		bus.hide()
	add_child(cam)
	cam.far = 300.0
	cam.current = true
	for i in 40:
		await get_tree().process_frame
	if "best" in what:  # нижний предел измерителя: тяжёлое сглаживание, в игре так нельзя
		get_viewport().msaa_3d = Viewport.MSAA_8X
		get_viewport().scaling_3d_scale = 2.0
	for word in what:  # пробы сглаживания: msaa=0..3, scale=1.5, notaa
		if word.begins_with("msaa="):
			get_viewport().msaa_3d = int(word.get_slice("=", 1)) as Viewport.MSAA
		elif word == "notaa":
			get_viewport().use_taa = false
		elif word.begins_with("scale="):
			get_viewport().scaling_3d_scale = float(word.get_slice("=", 1))
	if what.is_empty() or "shake" in what:
		Engine.time_scale = 0.0
		for spot: String in SPOTS:
			_look(SPOTS[spot][0], SPOTS[spot][1])
			var pixel := deg_to_rad(cam.fov) / get_window().size.y
			for i in 12:
				await get_tree().process_frame
			for i in SHAKE:
				cam.rotate_y(pixel * 0.25)
				await _snap("%s_%02d" % [spot, i])
		Engine.time_scale = 1.0
	if "shadow" in what:
		await _shadow()
	if "ride" in what:
		var z := 40.0
		var bus: Node3D = get_tree().get_nodes_in_group(&"vehicles")[0]
		if "bus" in what:  # машина едет впереди: видно, тянется ли за ней след
			bus.show()
			bus.process_mode = Node.PROCESS_MODE_DISABLED
		for i in 150:
			_look(z, z - 14.0)
			if "bus" in what:
				var x := ground.road.x_at(z - 11.0)
				bus.global_position = Vector3(x + 0.8 * sin(i * 0.15), ground.height(x, z - 11.0) + 0.6, z - 11.0)
			z = ground.road.z_after(z, 40.0 / 3.6 / 30.0)
			await _snap("ride_%03d" % i)
	get_tree().quit()


func _look(z: float, to: float) -> void:
	var a := Vector3(ground.road.x_at(z), 0, z)
	var b := Vector3(ground.road.x_at(to), 0, to)
	cam.global_position = a + Vector3.UP * (ground.height(a.x, a.z) + 1.7)
	cam.look_at(b + Vector3.UP * (ground.height(b.x, b.z) + 1.4))


func _snap(shot: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(out.path_join(shot + ".jpg"), 0.97)


func _shadow() -> void:
	var sun: DirectionalLight3D = main.find_children("*", "DirectionalLight3D")[0]
	var usual := sun.directional_shadow_max_distance
	Engine.time_scale = 0.0
	get_viewport().use_taa = false
	var changed := {}
	for z in range(70, -71, -10):
		_look(z, z - 14.0)
		var shots := {}
		for far: float in [240.0, usual, 42.0]:
			sun.directional_shadow_max_distance = far
			sun.directional_shadow_split_1 = 22.0 / far
			for i in 4:
				await RenderingServer.frame_post_draw
			var img := get_tree().root.get_texture().get_image()
			img.convert(Image.FORMAT_L8)
			shots[far] = img.get_data()
			if z == 40:
				img.save_png(out.path_join("shadow_%d.png" % far))
		for far: float in [usual, 42.0]:
			var n := 0
			for k in range(0, shots[far].size(), 7):
				if absi(shots[far][k] - shots[240.0][k]) > 6:
					n += 1
			changed[far] = changed.get(far, 0.0) + 100.0 * 7.0 * n / shots[far].size() / 15.0
	for far: float in changed:
		print("тени до %.0f м: против 240 м заметно меняется %.2f %% точек" % [far, changed[far]])
