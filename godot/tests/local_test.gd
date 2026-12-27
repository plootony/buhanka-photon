extends Node3D
## Проверки локального теста: настоящая game/main.tscn без Photon, один игрок проходит всё подряд.
## Зовём публичные функции, а не клавиши, поэтому раскладка на проверки не влияет.
##   godot --headless --fixed-fps 120 --path godot tests/local_test.tscn

const P := Bukhanka.Part

var failed := 0
var main: Node3D
var bus: Bukhanka
var me: NetPlayer
var _statuses := []  # любые шаги подключения Fusion


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _start()
	if bus and me:
		await _drive()
		await _wheel()
		await _full_hands()
		await _battery()
		await _canister()
		await _pour()
		await _storage()
		await _lean()
		await _doors()
		await _tire()
		await _rescue()
	check("Fusion не подключался", _statuses.is_empty() and not Fusion.is_connected_to_photon() and not Fusion.is_in_room(), str(_statuses))
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Ждёт условия не дольше seconds, возвращает, дождались ли.
func _until(done: Callable, seconds := 1.0) -> bool:
	for i in roundi(seconds * 120.0):
		if done.call():
			return true
		await get_tree().physics_frame
	return done.call()


## Встать рядом с машиной, at — в её осях.
func _go(at: Vector3) -> void:
	me.global_position = bus.to_global(at)
	me.velocity = Vector3.ZERO
	await _ticks(3)


func _parts() -> Array:
	return get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return i is CarPart and not i.is_queued_for_deletion())


# ---------------------------------------------------------------- Проверки

func _start() -> void:
	Fusion.connection_status_changed.connect(func(s: Variant = null) -> void: _statuses.append(s))
	main = load("res://game/main.tscn").instantiate()
	add_child(main)
	await _ticks(2)
	check("В меню никто не появился", get_tree().get_nodes_in_group(&"players").is_empty() and main.menu.visible)
	(main.get_node(^"HUD/Menu/Local") as Button).pressed.emit()
	await _ticks(5)
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer
	check("Кнопка запустила игру", Net.offline and not main.menu.visible)
	check("Своя машина и персонаж", bus != null and me != null and Net.vehicle_by_id(bus.net_vid) == bus and Net.player_by_id(Net.local_id()) == me)
	check("Спавнер один", get_tree().get_nodes_in_group(&"spawner").size() == 1)
	if bus == null or me == null:
		return
	var barrels := main.get_children().filter(func(n: Node) -> bool: return n is Barrel).size()
	var points: int = (main.get_node(^"ProvingGround") as ProvingGround).barrel_points().size()
	check("Канистры и бочки", get_tree().get_nodes_in_group(&"items").size() == 4 and barrels == points and points > 0, "бочек %d" % barrels)
	var spawn: Vector3 = main.spawn_points.get_child(Net.local_id()).global_position
	check("Персонаж на своей точке", me.global_position.distance_to(spawn) < 0.5 and me.net_world_pos.distance_to(spawn) < 0.5, str(me.net_world_pos))
	check("Камера своя", me.camera.current)
	await _ticks(120)
	check("Машина стоит на колёсах", bus.global_basis.y.y > 0.99 and bus.global_position.distance_to(main.bus_spawn.global_position) < 1.0)


func _sit() -> bool:
	me.request_seat(bus, 0)
	return await _until(func() -> bool: return me.net_seat == 0)


func _drive() -> void:
	check("Сел за руль, место подтверждено", await _sit() and bus.net_seats[0] == Net.local_id() and me.vehicle() == bus)
	bus.request_engine(true)
	check("Мотор завёлся", bus.engine_on)
	bus.override_input = Vector3.ZERO
	check("Новая машина на нейтрали, первая включилась", bus.gear == 0 and bus.shift(1) == "" and bus.gear == 1)
	await _ticks(100)
	var from := bus.global_position
	bus.override_input = Vector3(0.8, 0.0, 0.0)
	await _ticks(360)
	check("Машина поехала", bus.global_position.distance_to(from) > 5.0, "%.1f м, %.0f км/ч" % [bus.global_position.distance_to(from), bus.speed * 3.6])
	check("Водитель едет с машиной", me.visual.global_position.distance_to(bus.seat_marker(0).global_position) < 0.3)
	await _brake()
	bus.request_engine(false)
	check("Мотор заглушен", not bus.engine_on)
	me.stand_up()
	await _ticks(3)
	check("Встал и вышел", me.net_seat < 0 and me.vehicle() == null and bus.net_seats[0] == 0 and me.global_position.distance_to(bus.global_position) < 4.0)
	bus.override_input = null


func _brake() -> void:
	bus.override_input = Vector3(0.0, 0.0, 1.0)
	check("Остановилась", await _until(func() -> bool: return bus.linear_velocity.length() < 0.2, 6.0))


func _wheel() -> void:
	await _go(Vector3(-1.8, 0.2, 1.2))
	bus.request_detach(P.WHEEL_FL, me.player_id())
	await _ticks(2)
	var item := me.net_held as CarPart
	check("Снял колесо, оно в руках", not bus.has_part(P.WHEEL_FL) and item != null and item.net_part == P.WHEEL_FL and item.net_holder == me)
	if item == null:
		return
	await _ticks(30)
	me.install_held(bus, P.WHEEL_FL)
	await _ticks(3)
	check("Поставил обратно: предмет исчез, колесо на месте", bus.has_part(P.WHEEL_FL) and me.net_held == null and not is_instance_valid(item) and _parts().is_empty())
	await _ticks(60)


func _full_hands() -> void:
	bus.request_detach(P.WHEEL_FL, me.player_id())
	await _ticks(2)
	bus.request_detach(P.WHEEL_RL, me.player_id())
	await _ticks(2)
	var free := _parts().filter(func(i: CarPart) -> bool: return i.net_holder == null)
	check("Снял с занятыми руками: второе колесо рядом", _parts().size() == 2 and free.size() == 1 and free[0].net_part == P.WHEEL_RL
			and me.net_held != null and me.net_held.net_part == P.WHEEL_FL and free[0].global_position.distance_to(bus.global_position) < 4.0)
	me.install_held(bus, P.WHEEL_FL)
	await _ticks(3)
	if free.size() == 1:
		free[0].perform(me, free[0].use_area, &"take")
		check("Поднял колесо с земли", me.net_held == free[0])
		me.install_held(bus, P.WHEEL_RL)
		await _ticks(3)
	check("Все колёса на месте", bus.net_parts == Bukhanka.ALL_PARTS and _parts().is_empty() and me.net_held == null)


func _canister() -> void:
	var item := get_tree().get_first_node_in_group(&"items") as PickupItem
	me.global_position = item.global_position + Vector3(0.0, 0.3, 1.0)
	await _ticks(3)
	item.perform(me, item.use_area, &"take")
	await _ticks(10)
	check("Канистра в руках", me.net_held == item and item.net_holder == me and item.freeze and me.is_holding())
	item.drop(me)
	await _ticks(12)
	check("Бросил канистру: летит сама", me.net_held == null and item.net_holder == null and not item.freeze and item.linear_velocity.y < -0.5, str(item.linear_velocity))
	check("Канистра упала на землю", await _until(func() -> bool: return item.linear_velocity.length() < 0.05, 5.0) and item.global_position.y > -0.5, str(item.global_position))
	item.perform(me, item.use_area, &"take")
	me.enter_vehicle(bus, bus.door_inside_local(2))
	await _ticks(10)
	item.drop(me)
	await _ticks(3)
	check("Положил канистру в салон", item.net_vehicle == bus and item.freeze and bus.cargo_bounds.grow(0.05).has_point(bus.to_local(item.global_position)))
	check("Канистра стоит на полу", absf(item.net_local_pos.y - 0.225 - Bukhanka.FLOOR_Y) < 0.01, str(item.net_local_pos))
	item.perform(me, item.use_area, &"take")
	await _ticks(10)
	me.net_pitch = -1.2
	await _ticks(3)
	item.drop(me)
	await _ticks(3)
	check("Положил, глядя вниз: стоит ровно", (Basis(item.net_local_rot).y).dot(Vector3.UP) > 0.999, str(item.net_local_rot))
	me.net_pitch = 0.0
	me.exit_vehicle(bus.door_outside_world(2))
	await _ticks(3)
	check("Вышел из салона через боковую дверь", me.vehicle() == null)


## Аккумулятор стоит за сиденьем водителя: его снимают и ставят из салона или через открытую дверь.
func _battery() -> void:
	me.enter_vehicle(bus, Vector3(0.45, 0.68, -0.35))
	await _ticks(10)
	bus.request_detach(P.BATTERY, me.player_id())
	await _ticks(3)
	var item := me.net_held as CarPart
	check("Снял аккумулятор из салона, он в руках", not bus.has_part(P.BATTERY) and item != null and item.net_part == P.BATTERY)
	me.exit_vehicle(bus.door_outside_world(0))
	await _ticks(3)
	if item == null:
		return
	me.install_held(bus, P.BATTERY)
	await _ticks(3)
	check("Сквозь закрытый борт на место не поставить", not bus.has_part(P.BATTERY) and me.net_held == item)
	me.enter_vehicle(bus, Vector3(0.45, 0.68, -0.35))
	await _ticks(3)
	me.install_held(bus, P.BATTERY)
	await _ticks(3)
	check("Поставил обратно из салона", bus.net_parts == Bukhanka.ALL_PARTS and _parts().is_empty() and me.net_held == null)
	me.exit_vehicle(bus.door_outside_world(0))
	bus.net_doors |= 1
	await _ticks(3)
	bus.request_detach(P.BATTERY, me.player_id())
	await _ticks(3)
	item = me.net_held as CarPart
	check("Снял через открытую дверь водителя", item != null and item.net_part == P.BATTERY)
	if item == null:
		return
	item.drop(me)
	check("Положил на землю, и он лежит", await _until(func() -> bool: return item.linear_velocity.length() < 0.05, 5.0) and absf(bus.to_local(item.global_position).x) > 1.1)
	item.perform(me, item.use_area, &"take")
	await _ticks(300)  # пауза между установками
	me.install_held(bus, P.BATTERY)
	await _ticks(3)
	check("И поставил", bus.net_parts == Bukhanka.ALL_PARTS and me.net_held == null)
	bus.net_doors = 0


func _look(at: Vector3) -> void:
	var d := at - me.head.global_position
	me.net_yaw = atan2(-d.x, -d.z)
	me.net_pitch = atan2(d.y, Vector2(d.x, d.z).length())
	await _ticks(10)


func _hold(key: Key, seconds: float) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await _ticks(roundi(seconds * 120.0) if down else 3)


func _texts() -> Array:
	return me._actions.map(func(a: Dictionary) -> String: return a.blocked if a.blocked else a.text)


## Настоящими клавишами: обе горловины, бочка у старта, радиатор.
func _pour() -> void:
	var can := get_tree().get_nodes_in_group(&"items")[1] as Canister
	can.perform(me, can.use_area, &"take")
	bus.motor.fuel = 40.0
	await _go(Vector3(2.2, 0.0, -0.1))
	var left := bus.filler_uses.get_child(0) as Interactable
	await _look(left.global_position)
	check("Горловина под прицелом", me._focus == left and "залить бензин" in _texts() and "Бензин 40 л из 56" in _texts(), str(_texts()))
	await _hold(KEY_F, 2.0)
	check("Отпустил F раньше: не залилось", bus.motor.fuel == 40.0 and can.net_amount == 20.0)
	await _hold(KEY_F, 3.2)
	check("Залил: полный бак, 4 л осталось", is_equal_approx(bus.motor.fuel, 56.0) and is_equal_approx(can.net_amount, 4.0) and me.net_held == can, can.display_name)
	check("Больше не влезает, причина видна", "Бак полный" in _texts(), str(_texts()))
	await _look(bus.unit_uses.get_child(4).global_position)
	check("Бак под прицелом: та же заливка", me._focus == bus.unit_uses.get_child(4) and "Бак полный" in _texts(), str(_texts()))
	await _around(left, [["дверь водителя", Vector3(1.0, 1.0, 0.85), bus.door_uses.get_child(0)], ["бак", Vector3(1.0, 0.6, -0.1), bus.unit_uses.get_child(4)],
			["переднее колесо", Vector3(0.9, 0.35, 1.0), bus.get_node(^"WheelUses/WheelUse0")], ["заднее колесо", Vector3(0.9, 0.35, -1.1), bus.get_node(^"WheelUses/WheelUse2")]])
	var right := bus.filler_uses.get_child(1) as Interactable
	bus.motor.fuel = 50.0
	await _go(Vector3(-2.2, 0.0, 0.4))
	await _look(right.global_position)
	check("Правая горловина под прицелом", me._focus == right and "залить бензин" in _texts() and "Бензин 50 л из 56" in _texts(), str(_texts()))
	await _hold(KEY_F, 3.2)
	check("Залил справа в тот же бак", is_equal_approx(bus.motor.fuel, 54.0) and can.net_amount == 0.0 and me.net_held == can, "%.1f л, %s" % [bus.motor.fuel, can.display_name])
	await _around(right, [["боковая дверь", Vector3(-1.0, 1.0, 0.1), bus.door_uses.get_child(2)], ["боковая дверь у нижней петли", Vector3(-1.0, 0.72, 0.13), bus.door_uses.get_child(2)],
			["верхняя петля боковой двери", Vector3(-0.95, 1.68, 0.14), bus.door_uses.get_child(2)], ["дверь пассажира", Vector3(-1.0, 1.0, 0.85), bus.door_uses.get_child(1)],
			["переднее колесо", Vector3(-0.9, 0.35, 1.0), bus.get_node(^"WheelUses/WheelUse1")]])
	var drum := main.get_node(^"FuelSource") as FluidSource
	me.global_position = drum.global_position + Vector3(-1.2, 0.1, 0.0)
	await _ticks(3)
	await _look(drum.global_position + Vector3.UP * 0.6)
	await _hold(KEY_F, 3.2)
	check("Наполнил из бочки", can.net_amount == 20.0, str(_texts()))
	can.drop(me)
	bus.motor.radiator = 0.5
	bus.motor.water = 6.5
	await _go(Vector3(0.0, 0.0, 3.4))
	await _look(bus.unit_uses.get_child(1).global_position)
	check("Радиатор под прицелом: вода и пайка", "Вода 50 %, пробит" in _texts() and "запаять радиатор" in _texts(), str(_texts()))
	await _hold(KEY_R, 4.2)
	check("Запаял", bus.motor.radiator == 1.0 and "запаять радиатор" not in _texts(), str(_texts()))


## Горловина ловит прицел по всей нише и не отбирает его у соседей: стоя напротив, ближе к носу и ближе к корме.
func _around(filler: Interactable, near: Array) -> void:
	var side := signf(filler.position.x)
	for z: float in [-0.8, 0.0, 0.8]:
		await _go(Vector3(side * 2.2, 0.0, filler.position.z + z))
		var lost := []
		for at: Vector2 in [Vector2(-0.065, -0.09), Vector2(0.065, -0.09), Vector2(0.0, 0.08)]:  # края проёма: вдоль борта и по высоте
			await _look(bus.to_global(filler.position + Vector3(side * 0.02, at.y, at.x)))
			if me._focus != filler:
				lost.append([at, me._focus])
		for spot: Array in near:
			await _look(bus.to_global(spot[1]))
			if me._focus != spot[2]:
				lost.append([spot[0], me._focus])
		check("Горловина %s и соседи под прицелом, сдвиг %.1f м" % ["слева" if side > 0.0 else "справа", z], lost.is_empty(), str(lost))


## Склад у старта: взять новую деталь и сдать такую же.
func _storage() -> void:
	var source := main.get_node(^"BeltSource") as PartSource
	me.global_position = source.global_position + Vector3(-1.2, 0.1, 0.0)
	await _ticks(3)
	await _look(source.global_position + Vector3.UP * 0.6)
	await _hold(KEY_F, 1.7)
	var item := me.net_held as CarPart
	check("Взял со склада ремень", item != null and item.net_part == P.BELT and item.net_state == 255 and item.net_holder_id == me.player_id() and item.sync.has_authority(), str(_texts()))
	await _look(source.global_position + Vector3.UP * 0.6)
	await _hold(KEY_F, 1.7)
	check("Сдал обратно", me.net_held == null and _parts().is_empty() and not is_instance_valid(item), str(_texts()))


## Один в игре машину не сдвинет: за рулём никого.
func _lean() -> void:
	await _go(Vector3(0.4, 0.1, -3.2))
	await _look(bus.to_global(Vector3(0.4, 1.4, 0.0)))
	var from := bus.global_position
	await _hold(KEY_W, 2.0)
	check("Упёрся в корму без водителя: стоит", bus.global_position.distance_to(from) < 0.01 and me.net_push == 0)


## Ось каждой двери — общая ось ушек двери и пальцев кузова в обеих петлях: вершины тех и других лежат на своих цилиндрах
## вокруг неё, поэтому половины не разойдутся при любом угле. Высоты петель — HINGE_H в tools/uaz452.py.
func _hinges() -> void:
	const HEIGHTS := [[1.192, 0.651], [1.192, 0.651], [1.681, 0.707], [1.6285, 0.9], [1.6285, 0.9]]  # высоты пальцев, оси машины
	# Радиусы из tools/build_body.py (knuckles, cap, leaf_hinge), м: ушко двери у каждой петли и палец кузова.
	const EYES := [[0.007, 0.0085], [0.007, 0.0085], [0.008, 0.008], [0.007, 0.007], [0.007, 0.007]]
	const PINS := [0.0035, 0.0035, 0.0035, 0.006, 0.006]
	var shell: Mesh = load("res://vehicle/model/body.res")
	for i in Bukhanka.DOOR_COUNT:
		var hinge := bus.doors.get_child(i) as Node3D
		var axis: Vector3 = hinge.get_meta(&"hinge_axis", Vector3.UP)
		var base: Transform3D = bus._door_base[i]
		var out := []
		for k in 2:
			var h: float = HEIGHTS[i][k]
			var pin := base * (axis * ((h - base.origin.y) / axis.y))
			for part: Array in [[CarPart.DOOR_MESHES[i], base, EYES[i][k]], [shell, Transform3D.IDENTITY, PINS[i]]]:
				out.append(_on_ring(part[0], part[1], pin, base.basis * axis, part[2]))
		check("Дверь %d: обе половины обеих петель на оси" % i, out.min() >= 16, "вершин: %s" % str(out))
		bus._door_amount[i] = 1.0
		bus.net_doors |= 1 << i
		bus._animate(0.0)
		var far := _pin_drift(hinge, base, axis)
		check("Дверь %d открыта: ось на месте" % i, far < 0.001 and hinge.basis.get_rotation_quaternion().get_angle() > 1.0, "%.4f м" % far)
		bus._door_amount[i] = 0.0
		bus.net_doors &= ~(1 << i)


## Насколько ушла верхняя точка оси при повороте двери, м.
func _pin_drift(hinge: Node3D, base: Transform3D, axis: Vector3) -> float:
	return (hinge.transform * (axis * 1.2)).distance_to(base * (axis * 1.2))


## Сколько вершин детали лежит на цилиндре радиуса radius вокруг оси петли в пределах её высоты.
func _on_ring(mesh: Mesh, xf: Transform3D, pin: Vector3, axis: Vector3, radius: float) -> int:
	axis = axis.normalized()
	var count := 0
	for s in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			var d := xf * v - pin
			if absf(d.dot(axis)) < 0.05 and absf(d.cross(axis).length() - radius) < 0.00025:
				count += 1
	return count


func _doors() -> void:
	_hinges()
	for i: int in [0, 3, Bukhanka.HOOD]:
		bus.request_door(i, true)
		var opened := bus.net_doors & (1 << i) != 0
		bus.request_door(i, false)
		check("Дверь %d открылась и закрылась" % i, opened and bus.net_doors & (1 << i) == 0)


func _tire() -> void:
	bus.request_tire(1, me.player_id())
	check("Спустил колесо", bus.tire_state(1) == UazBody.Tire.FLAT)
	bus.request_tire(1, me.player_id())
	check("Накачал колесо", bus.tire_state(1) == UazBody.Tire.OK)


func _rescue() -> void:
	var mud := get_tree().get_first_node_in_group(&"mud") as MudField
	var at := Vector3(58.5, 0.0, 40.0)
	bus.place(Transform3D(Basis.IDENTITY, Vector3(at.x, mud.surface(at.x, at.z) + 0.6, at.z)))
	await _ticks(60)
	await _sit()
	bus.request_engine(true)
	bus.override_input = Vector3(0.6, 0.0, 0.0)
	await _ticks(360)
	var effects := bus.get_node(^"MudEffects")
	check("В котловане грязь мнётся и налипает", not mud.touched_tiles().is_empty() and effects.wheel_dirt[2] > 0.0, "плиток %d" % mud.touched_tiles().size())
	bus.override_input = Vector3(0.0, 0.0, 1.0)
	bus.perform_driver(&"reset_mud")
	check("Сброс грязи: ровно и чисто", mud.touched_tiles().is_empty() and effects.body_dirt == 0.0 and effects.wheel_dirt[2] == 0.0)
	bus.place(Transform3D(Basis(Vector3.BACK, PI), Vector3(0.0, 2.5, 40.0)))
	await _ticks(120)
	var lying := bus.global_basis.y.y
	bus.perform_driver(&"respawn")
	await _ticks(180)
	check("Респавн поставил на колёса", lying < 0.4 and bus.global_basis.y.y > 0.95, "было %.2f, стало %.2f" % [lying, bus.global_basis.y.y])
	bus.override_input = null
