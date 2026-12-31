extends Node3D
## Замеры скорости. Графика — какая выбрана (override.cfg). Мерить, когда компьютер ничем не занят.
##   godot --path godot res://world/nature/tools/fps.tscn              лес
##   godot --path godot res://world/nature/tools/fps.tscn -- polygon   то же на поляне полигона
##   ... -- ride            только проезд;   ... -- ride noprobe   он же без отражений мира в лаке (ultra)
##   ... -- smooth          сколько стоит сглаживание: MSAA и TAA в разных сочетаниях на двух тяжёлых видах
## Печатает таблицу для DOCS/Мир/Замеры.md. В столбцах «природа» — разница с тем же видом, где природа спрятана.

const WARM := 2.5 ## Прогрев, с
const HOLD := 2.0 ## Замер одного вида, с
const RIDE := 40.0 / 3.6 ## Скорость проезда, м/с
const STAND := 0.06 ## Высота корня машины над землёй

var main: Node3D
var ground: ForestGround
var bus: Bukhanka
var cam := Camera3D.new()
var forest := true
var _view: Node3D


func _ready() -> void:
	forest = "polygon" not in OS.get_cmdline_user_args()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var from := Time.get_ticks_msec()
	main = load("res://game/polygon.tscn").instantiate()
	add_child(main)
	print("Видеокарта: %s, графика %s, окно %s" % [RenderingServer.get_video_adapter_name(), "ultra" if Gfx.ultra else "potato", get_window().size])
	print("Сцена собрана за %.1f с" % ((Time.get_ticks_msec() - from) * 0.001))
	_run.call_deferred()


func _run() -> void:
	Net.start_local("")
	await get_tree().physics_frame
	ground = main.get_node(^"Ground")
	_view = ground.get_node(^"View")
	bus = get_tree().get_first_node_in_group(&"vehicles")
	Net.local_player.process_mode = Node.PROCESS_MODE_DISABLED
	bus.set_physics_process(false)
	bus.freeze = true
	var args := OS.get_cmdline_user_args()
	if "noprobe" in args:
		for probe: ReflectionProbe in bus.find_children("*", "ReflectionProbe", true, false):
			probe.hide()
	add_child(cam)
	cam.far = 300.0
	cam.near = 0.05
	print("| Вид | к/с | средний кадр, мс | худший, мс | вызовов | треугольников | видеопамять, МБ | природа: вызовов | природа: треугольников |")
	print("|---|---|---|---|---|---|---|---|---|")
	var thick := _thickest() if forest else 0.0
	_park(thick)
	await _look(Vector3(0.45, 1.62, 0.95), Vector3(0.45, 1.45, 10.0))
	await get_tree().create_timer(WARM).timeout
	if "smooth" in args:
		for turn in 2:
			for taa: bool in [true, false] if Gfx.ultra else [false]:
				for msaa in 3:
					get_viewport().use_taa = taa
					get_viewport().msaa_3d = msaa as Viewport.MSAA
					var title := "MSAA %d×, TAA %s, " % [1 << msaa, "да" if taa else "нет"]
					await _measure(title + "спереди", Vector3(2.2, 1.7, 6.5), Vector3(0, 1.0, 0))
					await _measure(title + "просека", Vector3(0, 1.7, -9.0), Vector3(0, 1.5, 30.0))
		get_tree().quit()
		return
	if "ride" in args:
		await _ride()
		get_tree().quit()
		return
	await _measure("из-за руля", Vector3(0.45, 1.62, 0.95), Vector3(0.45, 1.45, 10.0))
	await _measure("снаружи спереди", Vector3(2.2, 1.7, 6.5), Vector3(0, 1.0, 0))
	await _measure("снаружи сзади", Vector3(-2.2, 2.0, -7.0), Vector3(0, 1.0, 0))
	await _measure("вдоль просеки", Vector3(0, 1.7, -9.0), Vector3(0, 1.5, 30.0))
	await _measure("пешком в гуще", Vector3(16.0, 1.7, -4.0), Vector3(0, 1.0, 0))
	await _measure("сверху с 30 м", Vector3(0, 30.0, -25.0), Vector3(0, 0, 10.0))
	if not forest:
		await _measure("через всю поляну", Vector3(72.0, 1.7, -80.0), Vector3(-50.0, 0, 60.0))
	else:
		await _ride()
		var used := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
		_view.free()
		for i in 10:
			await get_tree().process_frame
		print("Видеопамяти занимает сам лес: %.0f МБ" % ((used - RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576.0))
	get_tree().quit()


## Место на дороге, где вокруг больше всего деревьев.
func _thickest() -> float:
	var g := ground as ForestGround
	var best := 0.0
	var most := -1
	for z in range(-60, 61, 5):
		var at := Vector2(g.road.x_at(z), z)
		var n := 0
		for items: Array in g.layout.tiles.values():
			for item: ForestLayout.Item in items:
				if ForestPlants.is_tree(item.kind) and Vector2(item.at.origin.x, item.at.origin.z).distance_to(at) < 40.0:
					n += 1
		if n > most:
			most = n
			best = z
	print("Самое густое место: z = %.0f, деревьев в 40 м: %d" % [best, most])
	return best


## Поставить машину на дорогу (или на бетонку полигона) носом к финишу. У корня машины нос смотрит в +Z.
func _park(z: float) -> void:
	var x := ProvingLanes.AT.x
	var way := Vector3.FORWARD
	if forest:
		var road := (ground as ForestGround).road
		x = road.x_at(z)
		way = Vector3(road.heading(z).x, 0, road.heading(z).y)
	var a := Vector3(x, 0, z) + way * 1.2
	var b := Vector3(x, 0, z) - way * 1.2
	a.y = ground.height(a.x, a.z)
	b.y = ground.height(b.x, b.z)
	bus.global_transform = Transform3D(Basis.looking_at(b - a), (a + b) * 0.5 + Vector3.UP * STAND)


func _look(from: Vector3, to: Vector3) -> void:
	cam.current = true
	cam.global_position = bus.global_transform * from
	cam.look_at(bus.global_transform * to)
	await get_tree().process_frame


func _measure(title: String, from: Vector3, to: Vector3) -> void:
	await _look(from, to)
	await get_tree().create_timer(0.4).timeout
	var frames := await _frames(HOLD, func(_t: float) -> bool: return true)
	var with := _scene_load()
	var without := with
	if _view:
		_view.hide()
		for i in 4:
			await get_tree().process_frame
		without = _scene_load()
		_view.show()
		for i in 4:
			await get_tree().process_frame
	_row(title, frames, with, without)


func _scene_load() -> Vector2i:
	return Vector2i(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))


## Длительности кадров, мс, пока step(секунд с начала) возвращает true, но не дольше seconds.
func _frames(seconds: float, step: Callable) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var begin := Time.get_ticks_usec()
	var last := begin
	while true:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		out.append((now - last) * 0.001)
		last = now
		if now - begin > seconds * 1e6 or not step.call((now - begin) * 1e-6):
			return out
	return out


func _row(title: String, frames: PackedFloat32Array, with: Vector2i, without: Vector2i) -> void:
	var sum := 0.0
	var worst := 0.0
	for f in frames:
		sum += f
		worst = maxf(worst, f)
	var mean := sum / frames.size()
	print("| %s | %.0f | %.2f | %.2f | %d | %d | %.0f | %d | %d |" % [title, 1000.0 / mean, mean, worst, with.x, with.y,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, with.x - without.x, with.y - without.y])


## Проезд всей дороги за рулём на 40 км/ч. Машину ведём по оси сами: в поворотах и в грязи она так быстро не едет.
func _ride() -> void:
	var road := (ground as ForestGround).road
	var spot := {z = 80.0, way = 0.0, calls = Vector2i.ZERO}
	_park(80.0)
	await _look(Vector3(0.45, 1.62, 0.95), Vector3(0.45, 1.45, 10.0))
	await get_tree().create_timer(0.5).timeout
	var frames := await _frames(60.0, func(t: float) -> bool:
		spot.z = road.z_after(spot.z, t * RIDE - spot.way)
		spot.way = road.way_at(spot.z) - road.way_at(80.0)
		_park(spot.z)
		cam.global_position = bus.global_transform * Vector3(0.45, 1.62, 0.95)
		cam.look_at(bus.global_transform * Vector3(0.45, 1.45, 10.0))
		spot.calls = Vector2i(maxi(spot.calls.x, _scene_load().x), maxi(spot.calls.y, _scene_load().y))
		return spot.z > -80.0)
	_row("проезд 40 км/ч (вызовы и треугольники — наибольшие)", frames, spot.calls, spot.calls)
	var sorted := frames.duplicate()
	sorted.sort()
	print("Проезд: кадров %d, 99-й процентиль %.2f мс" % [frames.size(), sorted[int(frames.size() * 0.99)]])
