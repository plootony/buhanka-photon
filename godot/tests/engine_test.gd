extends "res://tests/drive_test.gd"
## Топливо, вода и температура двигателя, удары по радиатору, канистры.
## Сначала машина едет без сети и меряем мощность мотора, по ней отдельно и быстро считаем нагрев (EngineState).
## Потом настоящая игра в локальном режиме: детали, канистры, заливка, ремонт.
##   godot --headless --fixed-fps 120 --path godot tests/engine_test.tscn

const P := Bukhanka.Part
const FUEL := Canister.Fluid.FUEL
const WATER := Canister.Fluid.WATER
const OIL := Canister.Fluid.OIL
const DT := 1.0 / 120.0
const FAR := Vector3(2000, 0, 0) ## Здесь ровная бесконечная дорога


class Strip extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return ProvingGround.ROAD


## Режим езды: средние мощность (Вт), обороты и скорость (м/с).
class Ride:
	var power := 0.0
	var rpm := 800.0
	var speed := 0.0


var bus: Bukhanka
var me: NetPlayer


func _run() -> void:
	await _ticks(2)
	_packing()
	await _heat()
	await _crash()
	await _no_false_hits()
	await _start_game()
	if bus and me:
		_front_hits()
		_stalls()
		await _tank()
		await _radiator()
		await _pouring()
		await _filling()
		await _solder()
		await _owner()
		await _coolant_lack()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


# ---------------------------------------------------------------- Расчёт

func _packing() -> void:
	var s := EngineState.new()
	check("Старт: 28 л, полная вода, холодный, цел", s.fuel == 28.0 and s.water_share() == 1.0 and s.temp == 20.0 and s.radiator == 1.0 and not s.overheated)
	var worst := Vector4.ZERO
	var stable := true
	for i in 500:
		s.fuel = randf() * EngineState.TANK
		s.water = randf() * EngineState.SYSTEM
		s.temp = randf_range(20.0, 131.0)
		s.radiator = randf()
		s.overheated = randf() < 0.5
		var t := EngineState.new()
		t.unpack(s.pack())
		worst = worst.max(Vector4(absf(t.fuel - s.fuel) / EngineState.TANK, absf(t.water_share() - s.water_share()), absf(t.temp - s.temp), absf(t.radiator - s.radiator)))
		stable = stable and t.overheated == s.overheated and t.pack() == s.pack()
	check("Упаковка туда и обратно", worst.x < 0.005 and worst.y < 0.005 and worst.z <= 0.51 and worst.w < 0.005 and stable, "погрешность топлива %.4f, воды %.4f, %.2f °C, радиатора %.4f" % [worst.x, worst.y, worst.z, worst.w])
	s.fuel = 0.001
	var full := EngineState.new()
	full.unpack(full.pack())
	var few := EngineState.new()
	few.unpack(s.pack())
	s.fuel = 0.0
	s.unpack(s.pack())
	check("Ноль — только пустой бак, целый остаётся целым", few.fuel > 0.0 and s.fuel == 0.0 and full.radiator == 1.0 and full.water_share() == 1.0)


## Считает режим ride seconds секунд, keep — каждый шаг возвращает воду к этой доле (меньше 0 — не трогать).
## stop — до какой температуры ждать. Возвращает время.
func _hold(s: EngineState, ride: Ride, seconds: float, stop := INF, keep := -1.0, has_radiator := true, running := true) -> float:
	var up := stop > s.temp
	var t := 0.0
	while t < seconds and (s.temp < stop) == up:
		s.fuel = 28.0
		if keep >= 0.0:
			s.water = keep * EngineState.SYSTEM
		s.step(DT, running, ride.power * s.strength(), ride.rpm, ride.speed, has_radiator)
		t += DT
	return t


func _at(temp: float, radiator := 1.0, water := 1.0) -> EngineState:
	var s := EngineState.new()
	s.temp = temp
	s.radiator = radiator
	s.water = water * EngineState.SYSTEM
	return s


func _heat() -> void:
	var strip := Strip.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	(col.shape as BoxShape3D).size = Vector3(400, 1, 6000)
	strip.add_child(col)
	strip.position = FAR + Vector3.DOWN * 0.5
	add_child(strip)
	robot.on = false  # передачу выбирает тест
	var driver := car.seat_marker(0).position
	var man := Vector4(driver.x, driver.y, driver.z, 75)
	car.set_load([man, Vector4(-man.x, man.y, man.z, 75), Vector4(car.CARGO_POS.x, car.CARGO_POS.y, car.CARGO_POS.z, 800)] as Array[Vector4])
	var loaded := await _ride(50.0, 4)
	var s := EngineState.new()
	var hour := EngineState.new()
	hour.fuel = 1000.0
	for i in 3600:
		hour.step(1.0, true, loaded.power, loaded.rpm, loaded.speed, true, 1.0)
	var per_100 := (1000.0 - hour.fuel) / (loaded.speed * 3.6) * 100.0
	check("Расход на 50 км/ч с полной нагрузкой: 11–17 л/100 км", per_100 > 11.0 and per_100 < 17.0 and absf(loaded.speed * 3.6 - 50.0) < 1.5, "%.1f л/100 км на %.0f км/ч, мотор %.1f кВт" % [per_100, loaded.speed * 3.6, loaded.power / 1000.0])
	car.set_load([man] as Array[Vector4])
	var calm := await _ride(45.0, 4)
	var fast := await _ride(200.0, 4)
	var idle := Ride.new()
	var stuck := await _stuck_ride()
	for it: Array in [["спокойно", calm], ["с грузом 50 км/ч", loaded], ["полный газ", fast], ["в грязи на месте", stuck]]:
		print("     %s: %.1f кВт, %.0f об/мин, %.0f км/ч" % [it[0], it[1].power / 1000.0, it[1].rpm, it[1].speed * 3.6])

	var t := _hold(s, idle, 600.0, 80.0)
	check("а) Прогрев на холостых до 80 °C: 1,5–3 мин", t > 90.0 and t < 180.0, "%.0f с" % t)
	for it: Array in [["холостые", idle], ["спокойно", calm], ["с грузом", loaded]]:
		s = _at(20.0)
		_hold(s, it[1], 1200.0)
		check("а) Рабочая 80–95 °C, %s" % it[0], s.temp >= 80.0 and s.temp <= 95.0, "%.1f °C" % s.temp)
	s = _at(85.0)
	_hold(s, fast, 1200.0)
	check("а) Полный газ на прямой: до 100 °C", s.temp <= 100.0, "%.1f °C" % s.temp)
	s = _at(85.0)
	_hold(s, stuck, 300.0)
	check("а) Пять минут полного газа в грязи на месте: до 105 °C", s.temp <= 105.0 and s.water_share() == 1.0, "%.1f °C" % s.temp)
	var hottest := 0.0
	for rpm in range(1000, 4301, 100):  # любые обороты с полным газом и без ветра
		var full := Ride.new()
		full.rpm = rpm
		full.power = car.engine_torque(rpm) * rpm / UazBody.RAD_TO_RPM
		s = _at(85.0)
		_hold(s, full, 300.0)
		hottest = maxf(hottest, s.temp)
	check("а) То же на любых оборотах", hottest <= 105.0, "%.1f °C" % hottest)

	for it: Array in [["воды нет", true], ["радиатор снят", false]]:
		t = _hold(_at(85.0, 1.0, 0.0), calm, 600.0, 120.0, -1.0, it[1])
		check("б) %s, спокойная езда: 85–120 °C за 40–80 с" % it[0], t >= 40.0 and t <= 80.0, "%.0f с" % t)
		t = _hold(_at(85.0, 1.0, 0.0), idle, 600.0, 120.0, -1.0, it[1])
		check("б) %s, холостые: за 2–4 мин" % it[0], t >= 120.0 and t <= 240.0, "%.0f с" % t)
	t = _hold(_at(85.0, 1.0, 0.0), loaded, 600.0, 120.0)
	print("     то же с полным грузом на 50 км/ч: %.0f с" % t)
	s = _at(85.0, 0.5)
	_hold(s, calm, 900.0, INF, 1.0)
	check("в) Радиатор 50 %, спокойная езда: до 105 °C", s.temp <= 105.0, "%.1f °C" % s.temp)
	s = _at(85.0, 0.5)
	t = _hold(s, fast, 900.0, 115.0, 1.0)
	check("в) Радиатор 50 %, долгий полный газ: от 115 °C", s.temp >= 115.0, "за %.0f с" % t)

	s = _at(85.0)
	_hold(s, calm, 300.0, INF, 0.6)
	var at_60 := s.temp
	_hold(s, calm, 600.0, INF, 0.1)
	check("Воды 60 % хватает, на 10 % радиатор не работает", at_60 < 95.0 and s.temp > 120.0, "%.1f и %.1f °C" % [at_60, s.temp])
	s = _at(130.0)
	s.overheated = true
	t = _hold(s, idle, 600.0, 100.0, -1.0, true, false)
	check("Остывает от 130 до 100 °C за 40–90 с", t >= 40.0 and t <= 90.0, "%.0f с" % t)
	s.step(DT, false, 0.0, 0.0, 0.0, true)
	check("И снова заводится", not s.overheated and s.temp < 100.0)
	s = _at(129.9, 1.0, 0.0)
	_hold(s, calm, 5.0, 130.0)
	check("На 130 °C глохнет", s.overheated)
	s = _at(101.0)
	s.overheated = true
	s.step(DT, false, 0.0, 0.0, 0.0, true)
	check("Выше 100 °C ещё не заводится", s.overheated)
	check("Мощность: на 112 °C вся, на 125 °C половина", _at(20.0).strength() == 1.0 and _at(112.0).strength() == 1.0 and is_equal_approx(_at(125.0).strength(), 0.5) and _at(130.0).strength() == 0.5)

	var lost := func(temp: float, radiator: float, seconds: float) -> float:
		var e := _at(temp, radiator)
		for i in roundi(seconds / DT):
			e.temp = temp
			e.step(DT, false, 0.0, 0.0, 0.0, true)
		return EngineState.SYSTEM - e.water
	check("До 103 °C вода не выкипает, дальше — чем горячее, тем быстрее", lost.call(102.0, 1.0, 60.0) == 0.0 and lost.call(108.0, 1.0, 60.0) > 0.5 and lost.call(120.0, 1.0, 60.0) > 2.0 * lost.call(108.0, 1.0, 60.0), "108 °C: %.1f л/мин, 120 °C: %.1f" % [lost.call(108.0, 1.0, 60.0), lost.call(120.0, 1.0, 60.0)])
	check("Течь: 6 л/мин у разбитого, 3 у половины, помятый не течёт", absf(lost.call(20.0, 0.0, 60.0) - 6.0) < 0.05 and absf(lost.call(20.0, 0.5, 60.0) - 3.0) < 0.05 and lost.call(20.0, 0.92, 60.0) == 0.0)


## Держит скорость на заданной передаче на ровной дороге (kmh больше возможного — полный газ) и меряет мотор.
func _ride(kmh: float, gear: int) -> Ride:
	drive(0.0)
	car.four_wheel_drive = false
	car.low_range = false
	car.diff_lock = false
	car.place(Transform3D(Basis(), FAR + Vector3(0, 0.45, 2900)))
	car.gear = gear
	var v := minf(kmh, 95.0) / 3.6
	car.linear_velocity = Vector3.FORWARD * v
	for i in 4:
		car.omega[i] = v / car.wheel_radius
	car.engine_rpm = v / car.wheel_radius * car.total_ratio(gear) * UazBody.RAD_TO_RPM
	return await _measure(1200, 600, func() -> float: return clampf(0.25 + (kmh / 3.6 - car.speed) * 0.5, 0.0, 1.0))


func _stuck_ride() -> Ride:
	await put(65.0, 40.0, 0.0, true, true, true)
	car.gear = 1
	return await _measure(1800, 600, func() -> float: return 1.0)


func _measure(ticks: int, last: int, gas: Callable) -> Ride:
	var r := Ride.new()
	r.rpm = 0.0
	for i in ticks:
		drive(gas.call())
		await get_tree().physics_frame
		if i >= ticks - last:
			r.power += car.engine_power / last
			r.rpm += car.engine_rpm / last
			r.speed += absf(car.speed) / last
	return r


# ---------------------------------------------------------------- Удары

func _crash() -> void:
	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	(col.shape as BoxShape3D).size = Vector3(8, 4, 1)
	wall.add_child(col)
	wall.position = FAR + Vector3(0, 2, 0)
	add_child(wall)
	var left := []
	for kmh: float in [5.0, 15.0, 20.0, 30.0]:
		car.motor.radiator = 1.0
		await _hit_wall(kmh, 1.0)
		left.append(car.motor.radiator)
		print("     в стену на %.0f км/ч: радиатор %.0f %%" % [kmh, car.motor.radiator * 100.0])
	check("В стену на 5 км/ч: цел", left[0] == 1.0)
	check("На 15–30 км/ч: чем быстрее, тем хуже", left[1] < 0.9 and left[2] < left[1] and left[3] < left[2] and left[3] < 0.2)
	car.motor.radiator = 1.0
	drive(1.0)
	await _ticks(600)
	check("Упёрся в стену с полным газом: цел", car.motor.radiator == 1.0 and absf(car.speed) < 0.3)
	await _hit_wall(25.0, -1.0)
	check("Задом в стену: цел", car.motor.radiator == 1.0)
	wall.collision_layer = Net.LAYER_BORDER
	await _hit_wall(30.0, 1.0)
	check("Невидимая стена по краю полигона держит, но радиатор цел", car.motor.radiator == 1.0 and absf(car.speed) < 1.0 and car.global_position.z > FAR.z, "%.1f м/с" % car.speed)
	wall.collision_layer = Net.LAYER_WORLD
	car.net_parts &= ~(1 << P.RADIATOR)
	await _hit_wall(25.0, 1.0)
	check("Радиатора нет: бить нечего", car.motor.radiator == 1.0)
	car.net_parts = Bukhanka.ALL_PARTS
	wall.free()


## way = 1 — передком, -1 — кормой.
func _hit_wall(kmh: float, way: float) -> void:
	drive(0.0)
	car.gear = 0
	car.place(Transform3D(Basis(Vector3.UP, 0.0 if way > 0.0 else PI), FAR + Vector3(0, 0.45, 5.0)))
	await _ticks(60)
	car.linear_velocity = Vector3.FORWARD * kmh / 3.6
	for i in 4:
		car.omega[i] = way * kmh / 3.6 / car.wheel_radius
	await _ticks(360)
	car.gear = 1


func _no_false_hits() -> void:
	robot.on = true
	for it: Array in [["Гребёнка и ямы", _bumps], ["Брёвна, ступени, трамплин", _steps], ["Вывешивание", _twist]]:
		car.motor.radiator = 1.0
		await it[1].call()
		check("%s: радиатор цел" % it[0], car.motor.radiator == 1.0, "%.2f" % car.motor.radiator)
	for z: float in [14.0, -38.0]:  # съезд с горок 25° и 35° передком в землю
		car.motor.radiator = 1.0
		await _climb(z, z - 25.0, true, true)
		check("Горка от z=%.0f: радиатор цел" % z, car.motor.radiator == 1.0, "%.2f" % car.motor.radiator)


# ---------------------------------------------------------------- Игра в локальном режиме

func _start_game() -> void:
	for c: Dictionary in get_tree().physics_frame.get_connections():
		if c.callable.get_object() == self and c.callable.is_custom():
			get_tree().physics_frame.disconnect(c.callable)  # такт прежней машины
	for c in get_children():
		c.free()
	var main: Node3D = load("res://game/main.tscn").instantiate()
	add_child(main)
	await _ticks(2)
	(main.get_node(^"HUD/Menu/Local") as Button).pressed.emit()
	await _ticks(60)
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer
	var fluids := _cans().map(func(c: Canister) -> int: return c.net_fluid)
	check("На старте две канистры бензина, одна воды и одна масла, по 20 л", fluids == [FUEL, FUEL, WATER, OIL] and _cans().all(func(c: Canister) -> bool: return c.net_amount == 20.0), str(fluids))
	check("Вес и имя", _cans()[0].mass == 18.0 and _cans()[2].mass == 23.0 and _cans()[0].display_name == "канистру с бензином (20 л)", _cans()[2].display_name)


func _cans() -> Array:
	return get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return i is Canister)


func _beside(at: Vector3) -> void:
	me.global_position = bus.to_global(at)
	me.velocity = Vector3.ZERO
	await _ticks(3)


func _take(can: PickupItem) -> void:
	if me.net_held:
		me.net_held.drop(me)
	can.perform(me, can.use_area, &"take")


func _front_hits() -> void:
	bus.motor.radiator = 1.0
	bus._front_hit(5.0, DT)
	var once := bus.motor.radiator
	for i in 60:
		bus._front_hit(0.0, DT)
	bus._front_hit(5.0, DT)
	check("Удары складываются", absf(once - 0.53) < 0.04 and absf(bus.motor.radiator - (2.0 * once - 1.0)) < 0.01, "%.2f, потом %.2f" % [once, bus.motor.radiator])
	for i in 60:
		bus._front_hit(0.0, DT)
	bus.motor.radiator = 1.0
	for i in 5:
		bus._front_hit(1.0, DT)
	check("Один удар, растянутый на пять тиков, — тот же", absf(bus.motor.radiator - once) < 0.13, "%.2f" % bus.motor.radiator)
	bus.motor.radiator = 1.0
	bus.motor.water = EngineState.SYSTEM


func _stalls() -> void:
	bus.net_seats = [me.player_id(), 0, 0, 0] as Array[int]
	bus.request_engine(true)
	check("С бензином заводится", bus.engine_on)
	bus.motor.fuel = 0.0
	bus._engine_tick()
	check("Бензин кончился: заглох", not bus.engine_on and bus.missing_for_engine() == "бензина", bus.dash_text())
	bus.request_engine(true)
	check("И не заводится", not bus.engine_on and bus.driver_actions()[0].blocked == "Мотор не заведётся: нет бензина", bus.driver_actions()[0].blocked)
	bus.motor.fuel = 28.0
	bus.request_engine(true)
	bus.motor.temp = 131.0
	bus._heat_tick(DT)
	bus._engine_tick()
	check("Перегрелся: заглох и ослаб", not bus.engine_on and is_equal_approx(bus.engine_strength, 0.5) and bus.engine_torque(2250.0) < 84.0)
	bus.motor.temp = 101.0
	bus._heat_tick(DT)
	bus.request_engine(true)
	check("На 101 °C не заводится", not bus.engine_on and bus.driver_actions()[0].blocked == "Мотор перегрет, дайте остыть")
	bus.motor.temp = 99.0
	bus._heat_tick(DT)
	bus.request_engine(true)
	check("На 99 °C заводится", bus.engine_on)
	bus.request_engine(false)
	# Самая длинная строка приборов должна влезать в экран.
	bus.motor.temp = 129.0
	bus.motor.fuel = 5.0
	bus.motor.radiator = 0.0
	bus.engine_on = true
	bus.low_range = true
	bus.diff_lock = true
	bus.four_wheel_drive = true
	bus.net_tires = 0x02020202
	var label := get_tree().get_first_node_in_group(&"hud").prompt_label as Label
	var wide := 0.0
	for line: String in bus.dash_text().split("\n"):
		wide = maxf(wide, label.get_theme_font(&"font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x)
	check("Строка приборов со всеми бедами уже 1280", wide < 1260.0, "%.0f px: %s" % [wide, bus.dash_text()])
	bus.engine_on = false
	bus.low_range = false
	bus.diff_lock = false
	bus.net_tires = 0
	bus.net_seats = [0, 0, 0, 0] as Array[int]
	bus.motor = EngineState.new()


func _tank() -> void:
	bus.motor.fuel = 20.0
	await _beside(Vector3(2.0, 0.0, -0.1))
	bus.request_detach(P.FUEL_TANK, me.player_id())
	await _ticks(2)
	check("Снял бак: бензин уехал с ним", bus.motor.fuel == 0.0 and me.net_held is CarPart and me.net_held.net_state == 92, str(me.net_held.net_state))
	me.install_held(bus, P.FUEL_TANK)
	await _ticks(2)
	check("Поставил: бензин вернулся", absf(bus.motor.fuel - 20.0) < 0.25 and bus.has_part(P.FUEL_TANK), "%.2f л" % bus.motor.fuel)
	var once := bus.motor.fuel
	for i in 5:
		bus.request_detach(P.FUEL_TANK, me.player_id())
		await _ticks(2)
		me.install_held(bus, P.FUEL_TANK)
		await _ticks(2)
	check("Ещё пять раз: не прибавилось и не убавилось", is_equal_approx(bus.motor.fuel, once), "%.2f л" % bus.motor.fuel)


func _radiator() -> void:
	bus.motor.radiator = 0.4
	await _beside(Vector3(0.0, 0.0, 3.0))
	bus.request_detach(P.RADIATOR, me.player_id())
	await _ticks(2)
	check("Снял радиатор: вода вылилась, деталь пробита", bus.motor.water == 0.0 and me.net_held.display_name == "пробитый радиатор", me.net_held.display_name)
	bus.motor.radiator = 1.0
	me.install_held(bus, P.RADIATOR)
	await _ticks(2)
	check("Поставил: такой же пробитый и пустой", absf(bus.motor.radiator - 0.4) < 0.005 and bus.motor.water == 0.0)


func _pouring() -> void:
	bus.motor = EngineState.new()
	bus.motor.fuel = 10.0
	var cans := _cans()
	await _beside(Vector3(2.0, 0.0, -0.1))
	_take(cans[0])
	me.pour_held(bus, P.FUEL_TANK)
	check("Залил 20 л: бак 30, канистра пуста", is_equal_approx(bus.motor.fuel, 30.0) and cans[0].net_amount == 0.0 and cans[0].net_fluid == Canister.Fluid.NONE and cans[0].mass == 3.0, cans[0].display_name)
	bus.motor.fuel = 50.0
	_take(cans[1])
	me.pour_held(bus, P.FUEL_TANK)
	check("Влезло 6 л, 14 осталось", is_equal_approx(bus.motor.fuel, 56.0) and is_equal_approx(cans[1].net_amount, 14.0), cans[1].display_name)
	me.pour_held(bus, P.FUEL_TANK)
	check("Полный бак больше не берёт", is_equal_approx(bus.motor.fuel, 56.0) and is_equal_approx(cans[1].net_amount, 14.0))
	bus.motor.fuel = 0.0
	bus.engine_on = true
	me.pour_held(bus, P.FUEL_TANK)
	check("При работающем моторе владелец не примет", bus.motor.fuel == 0.0 and is_equal_approx(cans[1].net_amount, 14.0) and me._pour.is_empty())
	bus.engine_on = false
	me.pour_held(bus, P.RADIATOR)
	check("Бензин в радиатор не примет", bus.motor.water == EngineState.SYSTEM and is_equal_approx(cans[1].net_amount, 14.0))
	await _beside(Vector3(9.0, 0.0, 0.0))
	me.pour_held(bus, P.FUEL_TANK)
	check("Издалека не примет", bus.motor.fuel == 0.0 and is_equal_approx(cans[1].net_amount, 14.0))
	me.enter_vehicle(bus, bus.door_inside_local(2))
	await _ticks(3)
	me.pour_held(bus, P.FUEL_TANK)
	check("Из салона не примет", bus.motor.fuel == 0.0 and is_equal_approx(cans[1].net_amount, 14.0))
	me.exit_vehicle(bus.door_outside_world(2))
	await _ticks(3)
	# До правой горловины отсюда 2,5 м, до самого бака — больше REACH.
	await _beside(Vector3(-3.35, 0.0, 0.376))
	me.pour_held(bus, P.FUEL_TANK)
	check("Справа, у горловины: примет", is_equal_approx(bus.motor.fuel, 14.0) and cans[1].net_amount == 0.0, "%.1f л" % bus.motor.fuel)
	bus.motor.fuel = 0.0
	cans[1].fill(FUEL)
	cans[1].leave(14.0)
	await _beside(Vector3(2.0, 0.0, -0.1))

	# Ответ потерялся, просьба пришла второй раз.
	var id := me.player_id()
	bus._accept_pour(P.FUEL_TANK, 14.0, 77, id)
	bus.request_pour(P.FUEL_TANK, 14.0, 77, id)
	check("Повторная просьба не наливает второй раз", is_equal_approx(bus.motor.fuel, 14.0), "%.1f л" % bus.motor.fuel)
	bus._publish()
	bus._take_over()
	bus.request_pour(P.FUEL_TANK, 14.0, 77, id)
	check("И у нового владельца тоже", absf(bus.motor.fuel - 14.0) < 0.25 and bus._poured[id][1] == 14.0, "%.1f л" % bus.motor.fuel)
	me._pour = [bus, P.FUEL_TANK, 77]
	me._install_timer = DT
	await _ticks(3)
	check("Держатель без ответа спросил ещё раз и убавил канистру один раз", me._pour.is_empty() and cans[1].net_amount == 0.0 and absf(bus.motor.fuel - 14.0) < 0.25)
	bus._pours_tick()
	check("Канистра убавлена: следить больше не за чем", bus._pours.is_empty())
	# Державший вышел, не убавив канистру.
	cans[1].fill(FUEL)
	bus._pours.append([cans[1], 99, 5.0])
	bus._pours_tick()
	await _ticks(60)
	check("Вышел, не убавив: убавляет владелец машины", is_equal_approx(cans[1].net_amount, 5.0) and bus._pours.is_empty(), cans[1].display_name)

	await _beside(Vector3(0.0, 0.0, 3.0))
	_take(cans[2])
	bus.motor.water = 1.0
	me.pour_held(bus, P.RADIATOR)
	check("Долил воду: влезло 12 л", is_equal_approx(bus.motor.water, EngineState.SYSTEM) and is_equal_approx(cans[2].net_amount, 8.0), cans[2].display_name)


func _filling() -> void:
	var fuel := get_node(^"Main/FuelSource") as FluidSource
	var water := get_node(^"Main/WaterSource") as FluidSource
	var use := fuel.get_node(^"Use") as Interactable
	var cans := _cans()
	var text := func(source: FluidSource) -> String:
		var a: Dictionary = source.get_actions(me, use)[0]
		return a.blocked if a.blocked else a.text
	check("Вода у меня: из бочки с бензином нельзя", text.call(fuel) == "Канистра занята: в ней не бензин", text.call(fuel))
	fuel.perform(me, use, &"fill")
	check("И не налилось", cans[2].net_fluid == WATER and is_equal_approx(cans[2].net_amount, 8.0))
	check("Водой — можно", text.call(water) == "наполнить канистру водой", text.call(water))
	water.perform(me, use, &"fill")
	check("Полная вода, вес 23 кг", cans[2].net_amount == 20.0 and cans[2].mass == 23.0 and text.call(water) == "Канистра полная")
	_take(cans[0])
	check("Пустую — любой", text.call(water) == "наполнить канистру водой" and text.call(fuel) == "наполнить канистру бензином")
	fuel.perform(me, use, &"fill")
	check("Налил бензин", cans[0].net_fluid == FUEL and cans[0].net_amount == 20.0 and cans[0].mass == 18.0)
	cans[0].drop(me)
	await _ticks(2)
	check("Без канистры бочка подсказывает", text.call(fuel) == "Бочка с бензином, нужна канистра")
	check("Бочки стоят на земле рядом со стартом", fuel.global_position.distance_to(bus.global_position) < 10.0 and absf(fuel.global_position.y - (get_node(^"Main/ProvingGround") as ProvingGround).height(6.0, 85.0)) < 0.1)


func _solder() -> void:
	bus.motor.radiator = 0.4
	await _beside(Vector3(0.0, 0.0, 3.0))
	bus.engine_on = true
	bus.request_solder(me.player_id())
	check("Мотор работает: не запаять", is_equal_approx(bus.motor.radiator, 0.4))
	bus.engine_on = false
	bus.request_solder(me.player_id())
	check("Запаял: 100 %", bus.motor.radiator == 1.0)


func _owner() -> void:
	bus.motor.fuel = 17.0
	bus.motor.water = 6.0
	bus.motor.temp = 118.0
	bus.motor.radiator = 0.6
	bus.motor.overheated = true
	bus._publish()
	bus.motor = EngineState.new()
	bus._receive(DT)
	check("Чужая копия видит то же", absf(bus.fuel_share() - 17.0 / 56.0) < 0.005 and bus.engine_temp() == 118.0 and bus.radiator_flaw() == "пробит" and bus.engine_refusal() == "Мотор перегрет, дайте остыть")
	bus.motor = EngineState.new()
	bus._take_over()
	check("Новый владелец продолжает с тех же чисел", absf(bus.motor.fuel - 17.0) < 0.25 and absf(bus.motor.water - 6.0) < 0.06 and bus.motor.temp == 118.0 and absf(bus.motor.radiator - 0.6) < 0.005 and bus.motor.overheated)


## Чего не хватает охлаждению: строка всегда, сообщение — раз за пуск.
func _coolant_lack() -> void:
	var toast := get_tree().get_first_node_in_group(&"hud").toast_label as Label
	bus.net_seats = [me.player_id(), 0, 0, 0] as Array[int]
	for it: Array in [[1.0, true, "", ""], [0.7, true, "", ""], [0.5, true, "мало воды", "Мало воды"], [0.05, true, "нет воды", "Нет воды"], [0.0, false, "нет радиатора", "Нет радиатора"]]:
		bus.net_parts = Bukhanka.ALL_PARTS if it[1] else Bukhanka.ALL_PARTS & ~(1 << Bukhanka.Part.RADIATOR)
		bus.motor = EngineState.new()
		bus.motor.water = EngineState.SYSTEM * it[0]
		bus.engine_on = false
		toast.text = ""
		bus._heat_tick(DT)
		var silent := toast.text == ""
		bus.engine_on = true
		bus._heat_tick(DT)
		var said := toast.text
		toast.text = ""
		bus._heat_tick(DT)
		var line := bus.engine_text()
		check("Вода %d %%, радиатор %s: строка и одно сообщение при пуске" % [it[0] * 100, "есть" if it[1] else "снят"], silent and toast.text == ""
				and (it[2] in line if it[2] else "вод" not in line and "радиатор" not in line) and (said.begins_with(it[3]) if it[3] else said == ""), "%s | %s" % [line, said])
		# Чужая копия видит то же, а став владельцем, не повторяет
		bus._publish()
		bus.motor = EngineState.new()
		bus._lack = 0
		bus._receive(DT)
		var far := bus.engine_text()
		bus._take_over()
		bus._heat_tick(DT)
		check("И у чужой копии", far == line and toast.text == "", far)
	bus.net_parts = Bukhanka.ALL_PARTS
	bus.motor = EngineState.new()
	bus.motor.water = 5.0
	bus.motor.radiator = 0.5
	check("Пробит и воды мало: обе беды", "мало воды, течёт" in bus.engine_text(), bus.engine_text())
	bus.motor = EngineState.new()
	bus.engine_on = false
	bus.net_seats = [0, 0, 0, 0] as Array[int]
