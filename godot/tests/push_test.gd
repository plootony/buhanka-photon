extends Node3D
## Взаимовыручка: толкать машину, завести мотор с хода, склад запчастей. Настоящая игра в локальном режиме
## и настоящие клавиши; водитель и второй толкающий — подставные игроки, у них заданы только сетевые поля.
##   godot --headless --fixed-fps 120 --path godot tests/push_test.tscn

const P := Bukhanka.Part
const DT := 1.0 / 120.0
const FAR := Vector3(2000, 0, 0) ## Здесь ровная асфальтовая площадка


class Strip extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return ProvingGround.ROAD


## Машина с севшим аккумулятором.
class DeadBattery extends Bukhanka:
	## Та же машина из сцены; смена скрипта сбрасывает её настройки, поэтому возвращаем их.
	static func make() -> Node:
		var car: Node = load("res://vehicle/bukhanka.tscn").instantiate()
		var tuned := [&"wheel_radius", &"max_steer_deg", &"final_drive"].map(func(n: StringName) -> Array: return [n, car.get(n)])
		car.set_script(DeadBattery)
		for it: Array in tuned:
			car.set(it[0], it[1])
		return car

	func starter_refusal() -> String:
		return "Аккумулятор сел"


## Чужой игрок: номер свой, владелец не мы.
class OtherSync extends Node:
	signal spawned
	var id := 0
	func has_authority() -> bool:
		return false
	func get_owner_id() -> int:
		return id


var failed := 0
var main: Node3D
var bus: Bukhanka
var me: NetPlayer


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _start()
	await _push()
	await _no_push()
	await _slope()
	await _mud()
	await _roll()
	await _parts()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _key(key: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _hold(key: Key, seconds: float) -> void:
	_key(key, true)
	await _ticks(roundi(seconds / DT))
	_key(key, false)
	await _ticks(3)


func _look(at: Vector3) -> void:
	var d := at - me.head.global_position
	me.net_yaw = atan2(-d.x, -d.z)
	me.net_pitch = atan2(d.y, Vector2(d.x, d.z).length())
	await _ticks(10)


func _texts() -> Array:
	return me._actions.map(func(a: Dictionary) -> String: return a.blocked if a.blocked else a.text)


func _other(id: int) -> NetPlayer:
	var p: NetPlayer = load("res://player/player.tscn").instantiate()
	var old := p.get_node(^"FusionSharedReplicator")
	p.remove_child(old)
	old.free()
	var sync := OtherSync.new()
	sync.name = "FusionSharedReplicator"
	sync.id = id
	p.add_child(sync)
	main.add_child(p)
	sync.spawned.emit()
	return p


func _start() -> void:
	var strip := Strip.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(100, 1, 1000)
	strip.add_child(shape)
	strip.position = FAR + Vector3(0, -0.5, 0)
	add_child(strip)
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	(main.get_node(^"HUD/Menu/Local") as Button).pressed.emit()
	await _ticks(5)
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer


## Пустая машина на ручнике, turn — куда повёрнута; driver — за рулём подставной водитель.
func _place(at := FAR, turn := 0.0, driver := true) -> void:
	_key(KEY_W, false)
	bus.engine_on = false
	bus.gear = 0
	bus.override_input = Vector3(0, 0, 1)
	bus.net_seats = [7 if driver else 0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	bus.place(Transform3D(Basis(Vector3.UP, turn), at + Vector3.UP * 0.12))
	await _ticks(150)
	if driver:
		bus.override_input = Vector3.ZERO
	else:
		bus.override_input = null  # как в игре: ручник
	await _ticks(20)


var _driver: NetPlayer
var _friend: NetPlayer


## Встать у кормы (side = 1) или у передка (-1) в полушаге от кузова лицом к машине. x — поперёк машины.
func _stand(p: NetPlayer, side: int, x := 0.0, gap := 0.5) -> void:
	var z := bus.PUSH_REAR - 0.3 - gap if side > 0 else bus.PUSH_FRONT + 0.3 + gap
	var at := bus.to_global(Vector3(x, 0.05, z))
	p.global_position = at
	p.net_world_pos = at
	p.velocity = Vector3.ZERO
	var way := bus.global_basis.z * side
	p.net_yaw = atan2(-way.x, -way.z)
	p.net_pitch = 0.0


## Секунды до kmh в сторону side, пока держим W. watch(t) — каждый тик.
func _reach(side: int, kmh: float, limit: float, watch := Callable()) -> float:
	_key(KEY_W, true)
	var t := 0.0
	while bus.speed * side < kmh / 3.6 and t < limit:
		await get_tree().physics_frame
		t += DT
		if watch.is_valid():
			watch.call(t)
	return t


# ---------------------------------------------------------------- Толкать

func _push() -> void:
	_driver = _other(7)
	_driver.net_vehicle_id = bus.net_vid
	_driver.net_seat = 0
	var times := {}
	for side: int in [1, -1]:
		await _place()
		_stand(me, side)
		await _ticks(5)
		check("Подсказка у %s" % ("кормы" if side > 0 else "передка"), await _sees_note(side), str(_texts()))
		_stand(me, side)
		var y := bus.global_position.y
		var up := bus.global_basis.y
		var s := {gap = 0.0, dip = 1.0, off = 0, last = 0.0, jerk = 0.0, tilt = 0.0, lift = 0.0}
		var t := await _reach(side, 6.0, 40.0, func(time: float) -> void:
			if time < 0.6:
				return  # ещё подходит
			var gap := absf(bus.to_local(me.global_position).z - (bus.PUSH_REAR if side > 0 else bus.PUSH_FRONT)) - 0.3
			s.gap = maxf(s.gap, gap)
			s.dip = minf(s.dip, gap)
			s.off += int(me.net_push != side)
			if time > 1.0:
				s.jerk = maxf(s.jerk, absf(gap - s.last))
			s.last = gap
			s.tilt = maxf(s.tilt, rad_to_deg(bus.global_basis.y.angle_to(up)))
			s.lift = maxf(s.lift, absf(bus.global_position.y - y)))
		times[side] = t
		check("Один до 6 км/ч: 8–25 с, %s" % ("вперёд" if side > 0 else "назад"), t >= 8.0 and t <= 25.0, "%.1f с" % t)
		check("Не проваливается, не отстаёт, не дрожит", s.gap < 0.05 and s.dip > -0.02 and s.off == 0 and s.jerk < 0.002,
				"зазор %.3f…%.3f м, за тик до %.4f м, срывов %d" % [s.dip, s.gap, s.jerk, s.off])
		check("Машину не кренит и не поднимает", s.tilt < 0.5 and s.lift < 0.02, "наклон %.2f°, высота %.3f м" % [s.tilt, s.lift])
		_key(KEY_W, false)
		await _ticks(3)
		check("Отпустил W: не толкает", me.net_push == 0)
	_friend = _other(9)
	await _place()
	_stand(me, 1, -0.45)
	_friend.net_push = 1
	var two := await _reach(1, 6.0, 40.0, func(_t: float) -> void: _stand(_friend, 1, 0.45, 0.1))
	check("Вдвоём заметно быстрее", two < times[1] * 0.6, "%.1f с против %.1f с" % [two, times[1]])
	_friend.net_push = 0
	_friend.net_world_pos = FAR + Vector3(30, 0, 0)
	# Косой взгляд и поворот: не сползает
	await _place()
	_stand(me, 1, 0.3)
	me.net_yaw += 0.4
	await _reach(1, 20.0, 1.0)
	var x := bus.to_local(me.global_position).x
	await _reach(1, 20.0, 8.0)
	check("Смотрит на 23° вбок: не сползает", me.net_push == 1 and absf(bus.to_local(me.global_position).x - x) < 0.02, "x %.2f, было %.2f" % [bus.to_local(me.global_position).x, x])
	await _place()
	_stand(me, 1, 0.3)
	bus.override_input = Vector3(0, 1, 0)
	await _reach(1, 20.0, 9.0)
	var turned := rad_to_deg(bus.global_basis.z.angle_to(Vector3.BACK))
	check("Машина поворачивает: он за ней", me.net_push == 1 and turned > 10.0 and absf(bus.to_local(me.global_position).x - 0.3) < 0.05,
			"повернула на %.0f°, x %.2f" % [turned, bus.to_local(me.global_position).x])
	_key(KEY_W, false)
	# Бегом сила пропадает
	await _place()
	_stand(me, 1)
	_key(KEY_SHIFT, true)
	await _reach(1, 30.0, 40.0)
	_key(KEY_SHIFT, false)
	check("Бегом разгоняет не быстрее бега", bus.speed > 2.0 and bus.speed < me.run_speed and me.net_push == 1, "%.1f км/ч" % (bus.speed * 3.6))
	_key(KEY_W, false)


## Заметка видна, когда смотришь под двери или на бампер.
func _sees_note(side: int) -> bool:
	_stand(me, side, 0.6, 1.3)  # вплотную к корме взгляд всегда упирается в дверь
	await _ticks(5)
	await _look(bus.to_global(Vector3(0.6, 0.45, bus.PUSH_REAR if side > 0 else bus.PUSH_FRONT)))
	return "Упритесь и идите — толкать машину" in _texts()


## Держит W seconds секунд и возвращает, на сколько сдвинулась машина.
func _shove(seconds: float) -> float:
	var from := bus.global_position
	_key(KEY_W, true)
	await _ticks(roundi(seconds / DT))
	_key(KEY_W, false)
	return bus.global_position.distance_to(from)


func _no_push() -> void:
	await _place(FAR, 0.0, false)
	_stand(me, 1)
	var from := bus.global_position
	_key(KEY_W, true)
	await _ticks(480)
	check("Без водителя стоит, причина видна", bus.global_position.distance_to(from) < 0.01 and "Толкать: нужен водитель, машина на ручнике" in _texts(), str(_texts()))
	_key(KEY_W, false)
	_friend.net_push = 1
	_stand(_friend, 1)
	await _ticks(120)
	check("И с чужим полем тоже", bus.global_position.distance_to(from) < 0.01)
	await _place()
	from = bus.global_position
	for it: Array in [["сбоку", Vector3(1.6, 0.05, 0.0), 1], ["далеко", Vector3(0, 0.05, -5.0), 1], ["не с той стороны", Vector3(0, 0.05, 2.45), 1]]:
		_friend.net_world_pos = bus.to_global(it[1])
		_friend.net_push = it[2]
		await _ticks(120)
		check("Владелец не верит: %s" % it[0], bus.global_position.distance_to(from) < 0.005)
	# Машина катится на толкающего, а его место приходит с задержкой: у владельца он уже на полметра в кузове
	_friend.net_world_pos = bus.to_global(Vector3(0, 0.05, bus.PUSH_REAR + 0.2))
	_friend.net_push = 1
	await _ticks(120)
	check("Отстал по сети внутрь кузова: толкает", bus.global_position.distance_to(from) > 0.05)
	_friend.net_push = 0
	_friend.net_world_pos = FAR + Vector3(30, 0, 0)
	await _place()  # остановилась
	# Упёрся в борт
	me.global_position = bus.to_global(Vector3(1.4, 0.05, -0.3))
	me.net_yaw = PI / 2 + bus.global_basis.get_euler().y
	var moved := await _shove(3.0)
	check("Упёрся в борт: не едет", moved < 0.005 and me.net_push == 0, "%.4f м" % moved)
	# Прошёл вдоль борта, задевая его плечом, и мимо кормы поперёк
	me.global_position = bus.to_global(Vector3(1.25, 0.05, -3.5))
	me.net_yaw = bus.global_basis.get_euler().y + PI + 0.06
	moved = await _shove(2.0)
	check("Прошёл вдоль борта: не едет", moved < 0.005 and bus.to_local(me.global_position).z > 1.0, "%.4f м" % moved)
	me.global_position = bus.to_global(Vector3(1.6, 0.05, -2.57))
	me.net_yaw = bus.global_basis.get_euler().y + PI / 2
	moved = await _shove(1.0)
	check("Прошёл вплотную за кормой: не едет", moved < 0.005, "%.4f м" % moved)
	# С предметом в руках и присев
	var source := main.get_node(^"BatterySource") as PartSource
	source.perform(me, null, &"take")
	_stand(me, 1)
	moved = await _shove(3.0)
	check("С предметом в руках не толкает", moved < 0.005 and me.net_held != null, "%.4f м" % moved)
	source.perform(me, null, &"return")
	_stand(me, 1)
	await _hold(KEY_C, 0.05)
	moved = await _shove(3.0)
	check("Присев не толкает", moved < 0.005 and me.net_crouch, "%.4f м" % moved)
	await _hold(KEY_C, 0.05)
	bus.net_doors = 1 << 3 | 1 << 4
	_stand(me, 1)
	moved = await _shove(4.0)
	check("С открытыми задними дверями толкает", moved > 0.3, "%.2f м" % moved)
	bus.net_doors = 0


## На подъёме кузов нависает над толкающим, и первой в него упирается голова. То же, когда корма увязла в грязи.
func _slope() -> void:
	var ramp := Strip.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(30, 1, 60)
	ramp.add_child(shape)
	add_child(ramp)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(10.0))
	var at := FAR + Vector3(200, 8, 0)
	ramp.global_transform = Transform3D(tilt, at - tilt.y * 0.5)
	for side: int in [1, -1]:
		bus.override_input = Vector3(0, 0, 1)
		bus.place(Transform3D(tilt * Basis(Vector3.UP, 0.0 if side > 0 else PI), at + tilt.y * 0.12))
		await _ticks(150)
		_stand(me, side)
		me.global_position.y += 0.2
		await _ticks(30)
		_key(KEY_W, true)
		await _ticks(60)
		var pushed := 0
		for i in 120:
			await get_tree().physics_frame
			pushed += int(me.net_push == side)
		_key(KEY_W, false)
		check("Подъём 10°, толкает %s в гору" % ("кормой" if side > 0 else "передком"), pushed == 120 and bus.global_basis.z.y * side > 0.1,
				"%d тиков из 120, нос %.2f" % [pushed, bus.global_basis.z.y])
	ramp.free()


## Своим ходом и с двумя толкающими: куда уехала за одно время из одного места.
func _mud() -> void:
	var mud := get_tree().get_first_node_in_group(&"mud") as MudField
	var at := Vector3(63.0, 0.0, 34.0)
	var way := {}
	for n: int in [0, 1, 2]:
		mud.reset()
		await _place(Vector3(at.x, mud.surface(at.x, at.z), at.z))
		bus.engine_on = true
		bus.gear = 1
		if n > 0:
			_stand(me, 1, -0.4, 0.1)
			_key(KEY_W, true)
		var from := bus.global_position
		bus.override_input = Vector3(0.7, 0, 0)
		for i in 960:
			if n > 1:
				_stand(_friend, 1, 0.45, 0.1)
				_friend.net_push = 1
			await get_tree().physics_frame
		way[n] = bus.global_position.distance_to(from)
		_friend.net_push = 0
		_key(KEY_W, false)
	check("В грязи толкающие помогают", way[1] >= way[0] * 0.98 and way[2] > way[0], "за 8 с: сама %.2f м, один %.2f м, двое %.2f м" % [way[0], way[1], way[2]])


# ---------------------------------------------------------------- Завести с хода

## Катимся со скоростью kmh на передаче gear.
func _coast(kmh: float, gear: int) -> void:
	await _place()
	bus.gear = gear
	bus.linear_velocity = bus.global_basis.z * kmh / 3.6
	for i in 4:
		bus.omega[i] = kmh / 3.6 / bus.wheel_radius
	await _ticks(2)


func _roll() -> void:
	# Подменяем скрипт: сцена и поля те же, только стартер не крутит.
	bus.queue_free()
	await _ticks(3)
	var scene := DeadBattery.make()
	var packed := PackedScene.new()
	packed.pack(scene)
	scene.free()
	main.spawner.add_spawnable_scene(packed)
	bus = main.spawner.spawn(packed)
	check("Подменная машина настроена как настоящая", is_equal_approx(bus.wheel_radius, 0.372) and is_equal_approx(bus.final_drive, 4.9))
	bus.net_vid = 77
	_driver.net_vehicle_id = 77
	await _ticks(3)
	var act := func() -> Dictionary: return bus.driver_actions()[0]
	for it: Array in [[1, 6.0], [2, 6.0], [2, 10.0], [-1, -6.0], [3, 10.0]]:
		await _coast(it[1], it[0])
		var name := "%s на %.0f км/ч" % ["R" if it[0] < 0 else "%d-я" % it[0], absf(it[1])]
		var a: Dictionary = act.call()
		check("%s: предлагает завести с хода" % name, a.key == &"hands" and a.hold == 0.4 and a.blocked == "" and a.text == "завести с хода", str(a))
		var before := absf(bus.speed)
		var rpm := bus.roll_rpm()
		bus.rpc_engine(true, 7)
		check("%s: завёлся с оборотов колёс" % name, bus.engine_on and bus.engine_rpm >= bus.ROLL_RPM and bus.engine_rpm <= rpm + 1.0, "%.0f об/мин" % bus.engine_rpm)
		await _ticks(12)
		var lost := (before - absf(bus.speed)) * 3.6
		var most: float = {1: 4.0, 2: 3.0, -1: 4.5, 3: 2.0}[it[0]]
		check("%s: клюнул, но не встал" % name, lost > 0.6 and lost < most and lost < before * 3.6 * 0.75, "−%.1f км/ч" % lost)
		bus.override_input = Vector3(0.6, 0, 0)
		await _ticks(300)
		check("%s: едет сам" % name, bus.engine_on and absf(bus.speed) > before, "%.1f км/ч" % (bus.speed * 3.6))
	for it: Array in [[0, 20.0, "Аккумулятор сел: включите 2-ю и разгоните машину"], [2, 0.0, "Разгоните машину: ещё 5 км/ч"],
			[2, 3.0, "Разгоните машину: ещё 2 км/ч"], [2, -5.0, "Разгоните машину: ещё 10 км/ч"], [-1, 5.0, "Разгоните машину: ещё 8 км/ч"]]:
		await _coast(it[1], it[0])
		bus.rpc_engine(true, 7)
		check("Передача %d, %.0f км/ч: отказ" % [it[0], it[1]], not bus.engine_on and act.call().blocked == it[2], act.call().blocked)
	await _coast(10.0, 2)
	bus.rpc_engine(true, 1)
	check("Просит не водитель: отказ", not bus.engine_on)
	bus.motor.fuel = 0.0
	bus.rpc_engine(true, 7)
	check("Без бензина с хода не завести", not bus.engine_on and "бензина" in act.call().blocked, act.call().blocked)
	bus.motor.fuel = 28.0
	bus.engine_on = true
	var v := bus.linear_velocity
	bus.rpc_engine(true, 7)
	await _ticks(1)
	check("Мотор уже работает: повторная просьба не тормозит", bus.linear_velocity.distance_to(v) < 0.05)
	# Всё вместе: друг толкает, водитель заводит
	await _place()
	bus.gear = 2
	_stand(me, 1)
	var t := await _reach(1, 5.3, 30.0)
	bus.rpc_engine(true, 7)
	check("Растолкал один и завели на 2-й", bus.engine_on, "%.1f с, %.1f км/ч" % [t, bus.speed * 3.6])
	_key(KEY_W, false)
	# С горки 15°: на полосе горок, на заднюю
	var ground := main.get_node(^"ProvingGround") as ProvingGround
	var x := ProvingGround.LANE_HILLS
	var z := 43.0
	bus.engine_on = false
	bus.override_input = Vector3(0, 0, 1)
	bus.gear = 0
	bus.place(Transform3D(Basis(Vector3.RIGHT, atan(ground.height(x, z - 1.0) - ground.height(x, z + 1.0)) / 2.0), Vector3(x, ground.height(x, z) + 0.2, z)))
	await _ticks(240)
	bus.gear = -1
	bus.override_input = Vector3.ZERO
	for i in 600:
		await get_tree().physics_frame
		if bus.roll_refusal() == "":
			break
	bus.rpc_engine(true, 7)
	check("С горки задним ходом на R", bus.engine_on and bus.speed < 0.0, "%.1f км/ч" % (bus.speed * 3.6))
	await _live_roll()


## Настоящий водитель: ЛКМ удерживать.
func _live_roll() -> void:
	bus.net_seats = [0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	await _place(FAR, 0.0, false)
	bus.override_input = Vector3.ZERO
	me.request_seat(bus, 0)
	await _ticks(60)  # ручник отпущен
	bus.gear = 2
	await _ticks(3)
	check("За рулём видно, чего не хватает", "Разгоните машину: ещё 5 км/ч" in _texts(), str(_texts()))
	bus.linear_velocity = bus.global_basis.z * 8.0 / 3.6
	for i in 4:
		bus.omega[i] = 8.0 / 3.6 / bus.wheel_radius
	await _ticks(3)
	check("И что можно заводить", "завести с хода" in _texts(), str(_texts()))
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await _ticks(60 if down else 3)
	check("Удержал ЛКМ: завёл с хода", bus.engine_on, "%.0f об/мин" % bus.engine_rpm)
	bus.override_input = Vector3(0, 0, 1)
	await _ticks(240)
	me.stand_up()
	await _ticks(3)
	bus.engine_on = false


# ---------------------------------------------------------------- Склад

func _loose() -> Array:
	return get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return i is CarPart and not i.is_queued_for_deletion())


func _parts() -> void:
	await _place(FAR, 0.0, false)
	for it: Array in [["EngineSource", P.ENGINE], ["RadiatorSource", P.RADIATOR], ["BatterySource", P.BATTERY], ["BeltSource", P.BELT], ["ClutchSource", P.CLUTCH]]:
		var source := main.get_node(NodePath(it[0])) as PartSource
		var name: String = Bukhanka.UNITS[Bukhanka.unit_index(it[1])][0]
		var use := source.get_node(^"Use") as Interactable
		var time := Bukhanka.work_time(it[1])
		me.global_position = source.global_position + Vector3(-1.2, 0.05, 0)
		await _ticks(3)
		await _look(use.global_position)
		check("Склад под прицелом: взять %s" % name, me._focus == use and _texts() == ["взять " + name], str(_texts()))
		await _hold(KEY_F, time * 0.7)
		check("Недодержал: ничего", me.net_held == null and _loose().is_empty())
		await _hold(KEY_F, time + 0.1)
		var item := me.net_held as CarPart
		check("Взял новую: %s" % name, item != null and item.net_part == it[1] and item.net_state == (0xFFFF if it[1] == P.ENGINE else 255) and item.net_holder_id == me.player_id()
				and item.sync.has_authority() and item.net_holder == me and _loose().size() == 1)
		if item == null:
			continue
		await _ticks(5)
		await _look(use.global_position)
		check("С ней в руках: сдать", _texts().has("сдать " + item.display_name) and not _texts().has("взять " + name), str(_texts()))
		if it[1] == P.RADIATOR:
			var other := main.get_node(^"BeltSource/Use") as Interactable
			check("У чужой подставки руки заняты", other.get_actions(me)[0].blocked == "Руки заняты")
			other.perform(me, &"return")
			other.perform(me, &"take")
			check("И запоздалые просьбы не проходят", me.net_held == item and _loose().size() == 1)
		await _hold(KEY_F, time + 0.1)
		check("Сдал: руки пусты, предмета нет", me.net_held == null and not is_instance_valid(item) and _loose().is_empty() and not me.is_holding())
	# Мёртвый аккумулятор меняем на новый
	bus.net_parts &= ~(1 << P.BATTERY)
	(main.get_node(^"BatterySource/Use") as Interactable).perform(me, &"take")
	me.global_position = bus.to_global(Vector3(1.8, 0.05, 0.9))
	await _ticks(5)
	bus.net_doors = 1  # он за сиденьем водителя: снаружи ставят через открытую дверь
	me.install_held(bus, P.BATTERY)
	await _ticks(5)
	bus.net_doors = 0
	check("Со склада в машину", bus.has_part(P.BATTERY) and me.net_held == null and _loose().is_empty())
