extends "res://tests/dash_test.gd"
## Огни машины: круг фар, дальний, поворотники, аварийка, стоп и задний ход, плафоны, аккумулятор и расход заряда,
## снятая и открытая дверь, забытый свет, чужая копия. Картинку тест не проверяет.
##   godot --headless --fixed-fps 120 --path godot tests/lights_test.tscn

const L := preload("res://vehicle/car_lights.gd")

var lights: CarLights


func _run() -> void:
	Net.offline = true  # мы — игрок 1, он же водитель
	car = await _car(true, Dry)
	lights = car.lights
	_keys_free()
	await _switches()
	await _blinkers()
	await _pedals()
	await _dome()
	await _power()
	_drain()
	await _doors()
	await _forgotten()
	await _spray()
	await _far_lights()
	car.free()


func _fresh() -> void:
	_healthy()
	car.net_lights = 0
	car.net_doors = 0
	car.net_brake = 0.0
	car.net_drive = 1
	car.gear = 1
	car.steer = 0.0
	car.speed = 0.0


func _press(action: StringName) -> void:
	var e := InputEventAction.new()
	e.action = action
	e.pressed = true
	car._unhandled_input(e)


## Что на самом деле светит: настоящие лампы.
func _shining(who := car) -> Array:
	var l := who.lights
	var out := []
	for it: Array in [["фары", l._heads[0]], ["фары", l._heads[1]], ["зад", l._tails[0]], ["зад", l._tails[1]], ["левый", l._turns[0]], ["левый", l._turns[2]],
			["правый", l._turns[1]], ["правый", l._turns[3]], ["ход", l._back], ["плафон", l._domes[0]]]:
		if (it[1] as Light3D).is_visible_in_tree() and not it[0] in out:
			out.append(it[0])
	return out


func _shines(want: Array, title: String, who := car) -> void:
	await _wait(0.2)
	var got := _shining(who)
	check(title, got == want, str(got))


func _glass(id: StringName, who := car) -> Vector4:
	return (who.lights._mats[id] as ShaderMaterial).get_shader_parameter(&"levels")


func _lamp_on(id: String, who := car) -> bool:
	return (who.get_node("Cab/SpeedGauge/" + id) as Node3D).visible


# ---------------------------------------------------------------- Клавиши и переключатели

## Клавиши огней не заняты ничем другим.
func _keys_free() -> void:
	var mine: Array[StringName] = [&"lights", &"high_beam", &"turn_left", &"turn_right", &"hazard"]
	var clash := []
	for a: StringName in InputMap.get_actions():
		if a.begins_with("ui_"):
			continue
		for b in mine:
			if a != b and InputMap.action_get_events(a).any(func(e: InputEvent) -> bool: return e.is_match(InputMap.action_get_events(b)[0])):
				clash.append([a, b])
	check("Клавиши огней свободны", clash.is_empty(), str(clash))


func _switches() -> void:
	_fresh()
	await _shines([], "Всё выключено: темно")
	check("Стёкла не светятся", _glass(&"tailred") == Vector4.ZERO and _glass(&"lensclear") == Vector4.ZERO and not car.tail_lit())
	_press(&"lights")
	await _shines(["зад"], "L: габариты")
	check("Спереди горят только подфарники", _glass(&"lensclear").x == 0.0 and _glass(&"lensclear").z > 0.0)
	check("Дорога сзади красная, лампа габаритов горит", car.tail_lit() and _lamp_on("SideLamp") and not _lamp_on("HighLamp"))
	_press(&"lights")
	await _shines(["фары", "зад"], "L ещё раз: фары")
	var low := lights._heads[0].light_energy
	_press(&"high_beam")
	await _shines(["фары", "зад"], "K: дальний")
	check("Дальний ярче и с лампой на щитке", lights._heads[0].light_energy > low and _lamp_on("HighLamp"))
	_press(&"high_beam")
	await _wait(0.1)
	check("K ещё раз: ближний", not _lamp_on("HighLamp") and lights.mode() == L.Mode.HEAD)
	_press(&"high_beam")
	_press(&"lights")
	await _shines([], "L с дальним: выключено")
	check("Дальний не остался", car.net_lights == 0)
	_press(&"high_beam")
	check("K при выключенных: сразу дальний", lights.is_high())
	car.net_seats[0] = 0
	_press(&"lights")
	check("Без водителя клавиши молчат", lights.is_high())


func _blinkers() -> void:
	_fresh()
	var clicks := [0]
	var count := func(_on: bool) -> void: clicks[0] += 1
	lights.relay.connect(count)
	_press(&"turn_left")
	await _shines(["левый"], "Левый поворотник")
	check("Стрелка на щитке", _lamp_on("TurnLeft") and not _lamp_on("TurnRight"))
	check("Стекло горит только слева", _glass(&"tailamber").x > 0.0 and _glass(&"tailamber").y == 0.0)
	await _wait(0.3)
	check("Мигает", _shining().is_empty() and not _lamp_on("TurnLeft"))
	await _wait(1.5)
	check("Реле щёлкает дважды за период", clicks[0] >= 5 and clicks[0] <= 7, str(clicks[0]))
	lights.relay.disconnect(count)
	_press(&"turn_right")
	check("Правый гасит левый", lights.turn() == 1)
	car.steer = -0.3
	lights.cancel_turn()
	car.steer = 0.0
	lights.cancel_turn()
	check("Руль в другую сторону: горит дальше", lights.turn() == 1)
	car.steer = 0.3
	lights.cancel_turn()
	check("Руль повёрнут: ещё горит", lights.turn() == 1)
	car.steer = 0.01
	lights.cancel_turn()
	check("Руль вернулся: погас сам", lights.turn() == 0)
	_press(&"turn_left")
	_press(&"turn_left")
	check("Второе нажатие гасит", lights.turn() == 0)
	_press(&"hazard")
	await _shines(["левый", "правый"], "Аварийка: оба борта")
	check("и обе стрелки", _lamp_on("TurnLeft") and _lamp_on("TurnRight"))
	car.steer = 0.3
	lights.cancel_turn()
	car.steer = 0.0
	lights.cancel_turn()
	check("Аварийку руль не гасит", lights.is_hazard())


func _pedals() -> void:
	_fresh()
	car.net_brake = 1.0
	await _shines(["зад"], "Тормоз: стоп-сигнал без габаритов")
	check("Верхний стоп-сигнал и дорога красные", _glass(&"lensred").x > 0.0 and car.tail_lit())
	car.handbrake = 1.0
	await _shines([], "Ручник стоп-сигнал не зажигает")
	_fresh()
	car.gear = -1
	await _shines(["ход"], "Задний ход")
	car.engine_on = false
	car.net_seats[0] = 0
	await _shines([], "Оставили на задней и вышли: не горит")


func _dome() -> void:
	_fresh()
	var me := Rider.new()
	var use := car.get_node(^"DomeUse") as Interactable
	for seat: int in [-1, 0, 1, 2]:
		me.net_seat = seat
		var got := car.get_actions(me, use)
		check("Свет в салоне включает место %d" % seat, got.size() == 1 and got[0].id == &"light" and got[0].blocked == "")
	car.perform(me, use, &"light")
	await _shines(["плафон"], "Плафоны горят")
	check("и двери не тронуты", car.net_doors == 1 << Bukhanka.DOME)
	check("Теперь выключить", car.get_actions(me, use)[0].id == &"dark")
	car.perform(me, use, &"dark")
	await _shines([], "Плафоны погасли")
	car.motor.charge = 0.0
	check("Без тока — причина", car.get_actions(me, use)[0].blocked != "")
	me.inside = false
	check("Снаружи не достать", car.get_actions(me, use).is_empty())
	me.free()


## Пассажир: только то, что машина спрашивает у игрока.
class Rider extends Node:
	var net_seat := -1
	var net_held: Node = null
	var inside := true

	func is_in_vehicle(_bus: Node = null) -> bool:
		return inside


# ---------------------------------------------------------------- Ток

func _all_on() -> void:
	_fresh()
	car.net_lights = L.Mode.HEAD | L.HIGH_BEAM | L.HAZARD
	car.net_doors = 1 << Bukhanka.DOME
	car.net_brake = 1.0
	car.gear = -1


func _power() -> void:
	_all_on()
	await _shines(["фары", "зад", "левый", "правый", "ход", "плафон"], "Всё сразу")
	car.motor.charge = 0.0
	await _shines([], "Аккумулятор пуст: темно")
	check("и щиток тоже", not ["TurnLeft", "TurnRight", "HighLamp", "SideLamp"].any(_lamp_on) and not car.tail_lit())
	check("и шкала", car.lights._mats.cabinface.get_shader_parameter(&"light") == 0.0 and car.lights._mats.cabinicon.get_shader_parameter(&"light") == 0.0)
	car.motor.charge = 1.0
	car.net_parts &= ~(1 << P.BATTERY)
	await _shines([], "Аккумулятор сняли: темно")
	car.net_parts = Bukhanka.ALL_PARTS
	await _shines(["фары", "зад", "левый", "правый", "ход", "плафон"], "Поставили: снова горит")


## Сколько минут хватает полного заряда.
func _minutes(bits: int, running := false) -> float:
	_fresh()
	car.net_lights = bits
	var s := EngineState.new()
	for i in 600:
		s.use_lamps(0.1, running, lights.load_share())
	return 1.0 / maxf(1.0 - s.charge, 1e-9)


func _drain() -> void:
	var head := _minutes(L.Mode.HEAD)
	var side := _minutes(L.Mode.SIDE)
	var blink := _minutes(L.HAZARD)
	check("Фары: полного заряда на полчаса", absf(head - 30.0) < 0.5, "%.1f мин" % head)
	check("Габариты: втрое дольше", absf(side / head - 3.0) < 0.05, "%.1f мин" % side)
	check("Аварийка: чуть", blink > 200.0, "%.0f мин" % blink)
	check("Мотор работает: не тратится", _minutes(L.Mode.HEAD, true) > 1e6 and _minutes(0) > 1e6)
	_fresh()
	car.engine_on = false
	car.net_lights = L.Mode.HEAD
	for i in 120:
		car._heat_tick(0.5)
	check("Машина считает так же: минута фар", absf(1.0 - car.motor.charge - 1.0 / 30.0) < 0.001, "%.4f" % car.motor.charge)


# ---------------------------------------------------------------- Двери

func _doors() -> void:
	_all_on()
	await _wait(1.0)
	var shut := lights._back.global_position
	car.net_doors |= 1 << 3
	await _wait(1.0)
	check("Дверь открыта: фонарь заднего хода уехал с ней", lights._back.global_position.distance_to(shut) > 0.3 and lights._back.is_visible_in_tree())
	car.net_parts &= ~(1 << P.DOOR_3)
	car._apply_parts()
	await _shines(["фары", "зад", "левый", "правый", "плафон"], "Дверь сняли: заднего хода нет, остальное на кузове")
	var part: CarPart = load("res://parts/car_part.tscn").instantiate()
	part.net_part = P.DOOR_3
	add_child(part)
	var mesh := part.get_node(^"Mesh") as MeshInstance3D
	var dark := true
	var glass := 0
	for s in mesh.mesh.get_surface_count():
		var m := mesh.get_active_material(s) as ShaderMaterial
		if m and m.shader.resource_path.ends_with("lamp.gdshader"):
			glass += 1
			var v: Variant = m.get_shader_parameter(&"levels")
			dark = dark and (v == null or v == Vector4.ZERO)
	check("Снятая дверь не горит, а на машине горит", glass == 1 and dark and _glass(&"reverseglass").x > 0.0)
	part.free()


## Ушёл из-за руля с включённым светом.
func _forgotten() -> void:
	var hud := Toasts.new()
	hud.add_to_group(&"hud")
	add_child(hud)
	for it: Array in [[L.Mode.SIDE, false, 1.0, true], [L.Mode.SIDE, true, 1.0, false], [0, false, 1.0, false], [L.Mode.HEAD, false, 0.0, false]]:
		_fresh()
		car.net_lights = it[0]
		car.engine_on = it[1]
		car.motor.charge = it[2]
		hud.last = ""
		car.rpc_seat(-1, 1)
		check("Ушёл: огни %d, мотор %s, заряд %.0f — «Свет включён»: %s" % it, (hud.last == "Свет включён") == it[3], hud.last)
	_fresh()
	car.engine_on = false
	car.net_lights = 1
	hud.last = ""
	car.rpc_seat(0, 1)
	check("Остался за рулём: молчит", hud.last == "")
	hud.free()


class Toasts extends Node:
	var last := ""

	func toast(text: String) -> void:
		last = text


# ---------------------------------------------------------------- Брызги и шины

func _spray() -> void:
	_fresh()
	var spray := car.get_node(^"Spray") as CarSpray
	var on := func() -> Array: return spray._mist.map(func(p: GPUParticles3D) -> bool: return p.emitting)
	Mood.live = true
	car.speed = 15.0
	for i in 4:
		car.on_ground[i] = 1
		car.sink[i] = 0.0
	await _wait(0.1)
	check("Мокрая дорога: пыль за обоими колёсами", on.call() == [true, true], str(on.call()))
	check("Зеркала её не рисуют", spray._mist.all(func(p: GPUParticles3D) -> bool: return p.layers == Mirror.HIDDEN))
	car.sink[2] = 0.1
	await _wait(0.1)
	check("Колесо в грязи: пыли нет", on.call() == [false, true], str(on.call()))
	car.sink[2] = 0.0
	car.net_parts &= ~(1 << P.WHEEL_RR)
	await _wait(0.1)
	check("Без колеса: пыли нет", on.call() == [true, false], str(on.call()))
	car.net_parts = Bukhanka.ALL_PARTS
	Mood.live = false
	await _wait(0.1)
	check("Полигон сухой", on.call() == [false, false], str(on.call()))
	car.speed = 0.0


# ---------------------------------------------------------------- Чужая копия

func _far_lights() -> void:
	var far := await _car(false, Dry)
	_fresh()
	car.net_lights = L.Mode.HEAD | L.LEFT
	car.brake = 1.0
	_send(far)
	far.net_lights = car.net_lights
	await _shines(["фары", "зад", "левый"], "Чужая копия: фары, стоп, поворотник", far)
	check("Стоп-сигнал и там", far.lights.is_stopping() and _glass(&"lensred", far).x > 0.0)
	check("Стёкла у машин свои", far.lights._mats.tailred != car.lights._mats.tailred)
	car.motor.charge = 0.0
	_send(far)
	await _shines([], "Аккумулятор сел: темно и там", far)
	far.free()
	var cfg: Resource = load("res://vehicle/bukhanka_sync.tres")
	check("net_lights идёт в сеть", cfg.find_property_index(NodePath(".:net_lights")) >= 0)
