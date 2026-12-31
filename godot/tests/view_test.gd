extends "res://tests/base_test.gd"
## Проверки вида на дороге: плавность езды, камеры, прицел, Mood.inside, экран, график fps. Без сети, в настоящем времени.
##   godot --headless --path godot tests/view_test.tscn            (всё)
##   godot --headless --path godot tests/view_test.tscn -- ride    (только плавность, с числами)

const FpsGraph := preload("res://game/fps_graph.gd")
const RIDE := 4.0 ## Сколько меряем каждую езду, с

var main: Node
var bus: Bukhanka
var me: NetPlayer
var pilot := RoadPilot.new()
var riding := false
var frames := [] ## [время кадра, машина, камера, колесо в машине]
var measuring := false
var held: Node3D ## Что ещё пишем в frames
var aims := [0, 0] ## Шагов физики: всего и с козырьком под прицелом
var aiming: Interactable


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	process_priority = 2000 # после всех, кто двигает камеру
	super()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _run() -> void:
	main = load("res://game/road.tscn").instantiate()
	add_child(main)
	check("Меню: вид на дорогу, мышь свободна", get_viewport().get_camera_3d() == main.get_node(^"Start/MenuView") and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	await _graph("в меню")
	Net.start_local("")
	await _wait(0.3)
	bus = get_tree().get_first_node_in_group(&"vehicles")
	me = Net.local_player
	check("Пешком: не внутри, видно далеко", not Mood.inside and me.camera.current and me.camera.far == 4000.0)
	bus.net_doors = 1
	me.request_seat(bus, 0)
	await _wait(0.3)
	bus.net_doors = 0
	bus.engine_on = true
	bus.handbrake = 0.0
	await _rides()
	if not "ride" in OS.get_cmdline_user_args():
		await _aim()
		await _places()
		await _help()
		await _graph("за рулём")
		await _items()


func _physics_process(delta: float) -> void:
	if riding:
		pilot.drive(bus, delta)
	if aiming:
		aims[0] += 1
		aims[1] += int(me._focus == aiming)


func _process(delta: float) -> void:
	if measuring:
		frames.append([delta, Mood.car_at(), me.camera.global_transform, held.global_transform if held else Transform3D()])


# ---------------------------------------------------------------- Плавность

func _rides() -> void:
	for third: bool in [false, true]:
		for fps: int in [250, 80]:
			Engine.max_fps = fps
			me._third_person = third
			RoadPilot.put(bus, 300.0, 50.0)
			riding = true
			await _wait(1.5)
			frames.clear()
			measuring = true
			await _wait(RIDE)
			measuring = false
			_smooth("%s, предел %d к/с" % ["за машиной" if third else "из глаз", fps], third)
	riding = false
	Engine.max_fps = 0


## Сдвиг машины за кадр сравниваем с её скоростью: рывок — это кадр, где она стояла или прыгнула.
func _smooth(title: String, third: bool) -> void:
	var worst := 0.0   # наибольшая ошибка сдвига за кадр, мм
	var sum := 0.0
	var still := 0     # кадров, где машина не сдвинулась
	var shake := 0.0   # наибольший сдвиг машины относительно камеры за кадр, мм
	var time := 0.0
	for i in range(1, frames.size()):
		var a: Transform3D = frames[i - 1][1]
		var b: Transform3D = frames[i][1]
		var dt: float = frames[i][0]
		time += dt
		var way := a.origin.distance_to(b.origin)
		var err := absf(way / dt - _speed_near(i)) * dt * 1000.0
		worst = maxf(worst, err)
		sum += err
		still += int(way < 0.001)
		var was := (frames[i - 1][2] as Transform3D).affine_inverse() * a.origin
		var now := (frames[i][2] as Transform3D).affine_inverse() * b.origin
		shake = maxf(shake, was.distance_to(now) * 1000.0)
	var n := frames.size() - 1
	var info := "%.0f к/с, %.0f км/ч: ошибка сдвига за кадр в среднем %.1f, худшая %.1f мм; стояла %d из %d кадров; в кадре камеры до %.1f мм" \
			% [n / time, _speed_near(n / 2) * 3.6, sum / n, worst, still, n, shake]
	check("Плавно: " + title, still == 0 and sum / n < 1.5 and worst < 10.0 and shake < (25.0 if third else 8.0), info)


## Средняя скорость за полсекунды вокруг кадра i, м/с.
func _speed_near(i: int) -> float:
	var way := 0.0
	var time := 0.0
	for k in range(maxi(i - 20, 1), mini(i + 21, frames.size())):
		way += (frames[k - 1][1] as Transform3D).origin.distance_to((frames[k][1] as Transform3D).origin)
		time += frames[k][0]
	return way / time


# ---------------------------------------------------------------- Прицел и Mood.inside

## Повернуть голову так, чтобы середина экрана смотрела на узел.
func _look(at: Node3D) -> void:
	for i in 6:
		me._idle = 0.0
		var d := (bus.seen().affine_inverse() * me.camera.global_transform).affine_inverse() * (bus.global_transform.affine_inverse() * at.global_position)
		me.net_yaw = wrapf(me.net_yaw + atan2(-d.x, -d.z), -PI, PI)
		me.net_pitch = clampf(me.net_pitch + atan2(d.y, Vector2(d.x, d.z).length()), -1.4, 1.4)
		await get_tree().process_frame
		await get_tree().process_frame


func _aim() -> void:
	me._third_person = false
	RoadPilot.put(bus, 300.0, 50.0)
	riding = true
	await _wait(1.0)
	check("Из глаз водителя: Mood.inside, FOV 70", Mood.inside and me.camera.fov == 70.0 and me.camera.near < 0.04)
	var off := me.ray.global_basis.z.angle_to(me.camera.global_basis.z)
	check("Луч идёт из камеры по центру экрана", off < 0.0001 and me.ray.global_position.distance_to(me.camera.global_position) < 0.0005, "%.4f°" % rad_to_deg(off))
	for it: Array in [["козырёк", bus.get_node(^"Cab/Visor0/Use")], ["своя дверь", bus.door_uses.get_child(0)]]:
		aims = [0, 0]
		await _look(it[1])
		aiming = it[1]
		for i in 40:
			me._idle = 0.0
			await get_tree().process_frame
		aiming = null
		check("На ходу под прицелом %s, не мигает" % it[0], aims[0] > 10 and aims[1] == aims[0], "%d из %d шагов" % [aims[1], aims[0]])
	me.net_yaw = 0.5
	me.net_pitch = 0.4
	me._idle = 0.0
	await _wait(1.0)
	var still := is_equal_approx(me.net_yaw, 0.5)
	await _wait(3.5)
	var rest := me._rest()
	check("Мышь молчит на ходу: взгляд вернулся вперёд", still and absf(angle_difference(me.net_yaw, rest.x)) < 0.05 and absf(me.net_pitch - rest.y) < 0.03)
	me._third_person = true
	await _wait(0.1)
	check("За машиной: не внутри, FOV 55", not Mood.inside and me.camera.fov == 55.0)
	me._third_person = false
	me.free_camera = true
	await _wait(0.1)
	check("Свободная камера: не внутри", not Mood.inside)
	me.free_camera = false


# ---------------------------------------------------------------- Камера за машиной в местах

func _places() -> void:
	me._third_person = true
	for p: Dictionary in Places.ALL:
		RoadPilot.put(bus, p.s - 20.0, 50.0)
		await _wait(0.5)
		var low := INF
		for turn: Vector2 in [Vector2(0, 0), Vector2(1.5, 0.7), Vector2(PI, 0.7), Vector2(-1.5, 0.7), Vector2(0.5, -1.0)]:
			me.net_yaw = wrapf(me._rest().x + turn.x, -PI, PI)
			me.net_pitch = me._rest().y + turn.y
			me._idle = 0.0
			for i in 20:
				await get_tree().process_frame
				var c := me.camera.global_position
				low = minf(low, c.y - Land.height(c.x, c.z))
		check("%s: камера над землёй" % p.name, low > 0.3, "ниже всего %.2f м" % low)
	riding = false


# ---------------------------------------------------------------- Клавиши водителя

func _help() -> void:
	var hud: Node = get_tree().get_first_node_in_group(&"hud")
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	me._wheel_time = 0.0
	await _wait(0.1)
	var first: bool = hud.help_label.text != ""
	me._wheel_time = NetPlayer.HELP_TIME
	await _wait(0.1)
	var hidden: bool = hud.help_label.text == "" and "Tab клавиши" in hud.keys_label.text and "км/ч" in hud.prompt_label.text
	tab.pressed = true
	Input.parse_input_event(tab)
	await _wait(0.1)
	var shown: bool = "[Q, E] передача" in hud.help_label.text
	tab = tab.duplicate()
	tab.pressed = false
	Input.parse_input_event(tab)
	await _wait(0.1)
	check("Клавиши водителя: первые 14 с и по Tab, приборы остаются", first and hidden and shown and hud.help_label.text == "")


# ---------------------------------------------------------------- График fps

func _graph(where: String) -> void:
	var hud: Node = get_tree().get_first_node_in_group(&"hud")
	var graph: FpsGraph = hud.get_children().filter(func(n: Node) -> bool: return n is FpsGraph)[0]
	check("F3 %s: подписана, график скрыт и ничего не считает" % where, "F3 график fps" in hud.keys_label.text and not graph.visible and not graph.is_processing(), hud.keys_label.text)
	_tap(KEY_F3)
	await _wait(0.2) # первые кадры в счёт не берём
	var from := Time.get_ticks_usec()
	var n := 0
	while Time.get_ticks_usec() - from < 2000000:
		await get_tree().process_frame
		n += 1
	var fps := n * 1000000.0 / (Time.get_ticks_usec() - from)
	check("F3 %s: открыт, среднее сходится со счётом кадров" % where, graph.visible and absf(graph.average / fps - 1.0) < 0.15 and graph.low <= graph.average and graph.worst >= 1000.0 / graph.average,
			"%.1f против %.1f; худшие %.1f, кадр %.1f мс" % [graph.average, fps, graph.low, graph.worst])
	var again := FpsGraph.new()
	add_child(again)
	check("F3 %s: новая карта открывает его сама" % where, again.visible)
	again.free()
	_tap(KEY_F3)
	check("F3 %s: закрыт" % where, not graph.visible and not graph.is_processing())


# ---------------------------------------------------------------- Предметы

## Канистра в руке не дрожит относительно камеры, а в салоне — относительно машины.
func _items() -> void:
	me._third_person = false
	bus.net_doors = 1
	bus.linear_velocity = Vector3.ZERO
	me.stand_up()
	me.net_yaw = 0.0
	var can: Canister
	for i in get_tree().get_nodes_in_group(&"items"):
		if i is Canister:
			can = i
			break
	can.perform(me, null, &"take")
	await _wait(0.3)
	check("Вышел: не внутри, канистра в руках", me.net_vehicle_id == 0 and not Mood.inside and me.net_held == can)
	held = can
	frames.clear()
	Input.action_press(&"move_forward")
	measuring = true
	await _wait(1.0)
	measuring = false
	Input.action_release(&"move_forward")
	var way := (frames[0][2] as Transform3D).origin.distance_to((frames[-1][2] as Transform3D).origin)
	check("Идёт с канистрой: в руке не дрожит", way > 2.0 and _drift(2) < 0.001, "%.2f м, дрожь %.2f мм" % [way, _drift(2) * 1000.0])
	me.enter_vehicle(bus, bus.seat_stand_local(2))
	await _wait(0.2)
	check("Стоя в салоне: внутри", Mood.inside)
	can.drop(me)
	RoadPilot.put(bus, 600.0, 50.0)
	riding = true
	await _wait(0.5)
	frames.clear()
	measuring = true
	await _wait(1.0)
	measuring = false
	riding = false
	check("Едет в салоне: стоит на полу ровно", can.net_vehicle == bus and _drift(1) < 0.001, "%.2f мм" % (_drift(1) * 1000.0))


## Наибольший сдвиг предмета за кадр относительно машины (1) или камеры (2), м.
func _drift(to: int) -> float:
	var worst := 0.0
	for i in range(1, frames.size()):
		var was := (frames[i - 1][to] as Transform3D).affine_inverse() * (frames[i - 1][3] as Transform3D).origin
		worst = maxf(worst, was.distance_to((frames[i][to] as Transform3D).affine_inverse() * (frames[i][3] as Transform3D).origin))
	return worst
