extends "res://tests/fx_test.gd"
## Контрольные лампы и экран щитка, дым горелого сцепления: условия каждой лампы, щиток без тока, чужая копия машины, сила дыма.
## Картинку тест не проверяет.
##   godot --headless --fixed-fps 120 --path godot tests/dash_test.tscn

const Lamps := preload("res://vehicle/dash_lamps.gd")
const ALL := ["FuelLamp", "TempLamp", "OilLamp", "BatteryLamp", "EngineLamp", "ParkLamp"]
const CHECKED := ["BrakeLamp", "SideLamp"] ## Горят только при проверке ламп после пуска


## Машина, у которой давление масла задаёт тест.
class Dry extends Bukhanka:
	var fake_oil_low := false

	func oil_pressure_low() -> bool:
		return fake_oil_low


var car: Dry


func _run() -> void:
	_conditions()
	_clutch_power()
	car = await _car(true, Dry)
	await _lamps()
	await _self_check()
	_screen()
	await _needle()
	await _no_power()
	await _clutch_smoke()
	await _far_copy()


## Исправная машина с водителем, мотор работает: не горит ничего.
func _healthy() -> void:
	car.motor = EngineState.new()
	car.motor.temp = 85.0
	car.net_parts = Bukhanka.ALL_PARTS
	car.net_seats = [1, 0, 0, 0] as Array[int]
	car.engine_on = true
	car.dash_lamps._was_on = true  # уже работал: проверка ламп после пуска — отдельно, в _self_check
	car.handbrake = 0.0
	car.fake_oil_low = false


func _lit(want: Array, title: String, who := car) -> void:
	await _wait(0.05)
	var got := (ALL + CHECKED).filter(func(id: String) -> bool: return (who.get_node("Cab/SpeedGauge/" + id) as Node3D).is_visible_in_tree())
	check(title, got == want, str(got))


# ---------------------------------------------------------------- Чистые функции

func _conditions() -> void:
	check("Топливо: ниже 0,1 бака", Lamps.fuel_lit(0.09) and not Lamps.fuel_lit(0.1))
	check("Температура: выше 105 °C", Lamps.temp_lit(105.5) and not Lamps.temp_lit(105.0))
	# мотор работает, за рулём кто-то есть, давления нет -> горит
	for it: Array in [[true, true, true, true], [true, false, true, true], [true, true, false, false],
			[false, true, false, true], [false, true, true, true], [false, false, true, false], [false, false, false, false]]:
		check("Масло: мотор %s, водитель %s, давления нет %s" % it.slice(0, 3), Lamps.oil_lit(it[0], it[1], it[2]) == it[3])
	# мотор работает, водитель, ремень, заряд -> горит
	for it: Array in [[true, true, true, 1.0, false], [true, true, false, 1.0, true], [true, false, false, 1.0, true],
			[true, true, true, 0.2, false], [true, true, true, 0.19, true], [false, true, true, 1.0, true],
			[false, false, false, 1.0, false], [false, false, true, 0.19, true]]:
		check("Аккумулятор: мотор %s, водитель %s, ремень %s, заряд %.2f" % it.slice(0, 4),
				Lamps.battery_lit(it[0], it[1], it[2], it[3]) == it[4])
	check("Двигатель: ресурс ниже 0,6 и заклинивший", Lamps.engine_lit(0.59) and Lamps.engine_lit(0.0)
			and not Lamps.engine_lit(0.6) and not Lamps.engine_lit(1.0))


func _clutch_power() -> void:
	check("Дым сцепления: до 0,5 нет", Smoke.clutch_power(0.0) == 0.0 and Smoke.clutch_power(0.49) == 0.0)
	check("с 0,5 лёгкий, у 1,0 полный", Smoke.clutch_power(0.5) > 0.0 and Smoke.clutch_power(0.5) <= 0.2 and is_equal_approx(Smoke.clutch_power(1.0), 1.0))
	var grows := true
	for i in 8:
		grows = grows and Smoke.clutch_power(0.6 + i * 0.05) < Smoke.clutch_power(0.65 + i * 0.05)
	check("и густеет с нагревом", grows)


# ---------------------------------------------------------------- Лампы на машине

func _lamps() -> void:
	_healthy()
	await _lit([], "Исправная на ходу: щиток тёмный")
	car.motor.fuel = 3.0
	await _lit(["FuelLamp"], "Мало бензина")
	_healthy()
	car.motor.temp = 110.0
	await _lit(["TempLamp"], "Перегрев")
	_healthy()
	car.fake_oil_low = true
	await _lit(["OilLamp"], "Нет давления масла")
	_healthy()
	car.net_parts &= ~(1 << P.BELT)
	await _lit(["BatteryLamp"], "Нет ремня: нет зарядки")
	_healthy()
	car.motor.charge = 0.15
	await _lit(["BatteryLamp"], "Аккумулятор почти сел")
	_healthy()
	car.motor.health = 0.5
	await _lit(["EngineLamp"], "Мотор изношен")
	car.net_parts &= ~(1 << P.ENGINE)
	car.engine_on = false
	car.net_seats[0] = 0
	await _lit([], "Изношенный двигатель сняли")
	_healthy()
	car.handbrake = 1.0
	await _lit(["ParkLamp"], "Ручник затянут")
	_healthy()
	car.engine_on = false
	await _lit(["OilLamp", "BatteryLamp"], "Сел за руль, мотор заглушен: масло и аккумулятор")
	car.net_seats = [0, 1, 0, 0] as Array[int]
	await _lit([], "Только пассажир: не горят")
	car.motor.health = 0.0
	await _lit(["EngineLamp"], "Мотор заклинил")


## Мотор завёлся — пару секунд горит всё, потом только то, что положено.
func _self_check() -> void:
	_healthy()
	car.engine_on = false
	car.net_seats[0] = 0
	await _lit([], "Заглушен, за рулём никого")
	car.engine_on = true
	await _lit(ALL + CHECKED, "Завёлся: горят все восемь")
	car.motor.charge = 0.0
	await _lit([], "Проверка без тока: тёмный")
	car.motor.charge = 1.0
	await _wait(1.7)
	await _lit(ALL + CHECKED, "Почти две секунды: ещё горят")
	await _wait(0.4)
	await _lit([], "Проверка кончилась")
	car.engine_on = false
	await _wait(0.05)
	car.engine_on = true
	await _wait(0.05)
	car.engine_on = false
	car.net_seats[0] = 1
	await _lit(["OilLamp", "BatteryLamp"], "Тут же заглох: проверка прервана")
	await _wait(2.0)


## Пробег копится из сдвига машины, телепорт не считается; экран получает те же числа, что и машина.
func _screen() -> void:
	_healthy()
	car.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # двигаем её между шагами физики
	var shown := func(id: StringName) -> Variant: return car._screen.get_shader_parameter(id)
	car._animate(0.01)
	var from := car.trip_km
	for i in 100:
		car.global_position.x += 0.5  # 50 м/с
		car._animate(0.01)
	check("Пробег: 50 м", absf(car.trip_km - from - 0.05) < 0.0005, "%.4f" % (car.trip_km - from))
	car.global_position.x -= 50.0
	car._animate(0.01)
	check("Телепорт в пробег не идёт", absf(car.trip_km - from - 0.05) < 0.0005, "%.4f" % (car.trip_km - from))
	car.trip_km = 12.7
	car._show_gauges(100.0, 0.25, 100.0)
	check("Экран: топливо, температура, пробег", is_equal_approx(shown.call(&"fuel"), 0.25) and is_equal_approx(shown.call(&"temp"), 0.75)
			and shown.call(&"odometer") == 847 and shown.call(&"trip") == 12 and shown.call(&"power"))
	car.trip_km = 0.0
	car.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT


## Кадров вдвое больше, чем шагов физики, как на экране 240 Гц.
func _needle() -> void:
	_healthy()
	var ticks := Engine.physics_ticks_per_second
	Engine.physics_ticks_per_second = 60
	var from := car.trip_km
	for i in 180:
		car.global_position.x += 100.0 / 3.6 / 60.0
		await get_tree().physics_frame
	var kmh := (105.0 - rad_to_deg(car.speed_needle.rotation.z)) / 210.0 * 160.0
	check("Кадров вдвое больше, чем шагов: на спидометре те же 100 км/ч", absf(kmh - 100.0) < 2.0, "%.0f км/ч" % kmh)
	check("и пробег верный", absf(car.trip_km - from - 100.0 * 3.0 / 3600.0) < 0.002, "%.4f км" % (car.trip_km - from))
	Engine.physics_ticks_per_second = ticks


func _no_power() -> void:
	_healthy()
	car.engine_on = false
	car.handbrake = 1.0
	car.motor.fuel = 0.0
	car.motor.temp = 120.0
	car.motor.health = 0.0
	await _lit(ALL, "Всё плохо: горят все шесть")
	car.motor.charge = 0.0
	await _wait(2.0)
	await _lit([], "Аккумулятор пуст: щиток тёмный")
	check("и экран погас, столбики пустые", car.fuel_bar < 0.01 and car.temp_bar < 0.01 and not car._screen.get_shader_parameter(&"power"))
	car.motor.charge = 1.0
	car.net_parts &= ~(1 << P.BATTERY)
	await _lit([], "Аккумулятор сняли: щиток тёмный")


# ---------------------------------------------------------------- Дым сцепления

func _clutch_smoke() -> void:
	_healthy()
	var sides: Array = car.get_node(^"EngineSmoke").get("_clutch")
	var state := func() -> Array: return sides.map(func(p: GPUParticles3D) -> float: return p.amount_ratio if p.emitting else 0.0)
	var seen := []
	for heat: float in [0.45, 0.6, 1.0, 0.3]:
		car.motor.clutch_heat = heat
		await _wait(0.05)
		seen.append(state.call())
	check("Сцепление: холодное без дыма, с 0,5 дымит с обоих бортов, остыло — перестало", sides.size() == 2 and seen[0] == [0.0, 0.0]
			and seen[1].min() > 0.0 and seen[2].min() > 3.0 * seen[1].max() and seen[3] == [0.0, 0.0], str(seen))
	check("Дым ниже пола", sides.all(func(p: GPUParticles3D) -> bool: return p.position.y < 0.5))


# ---------------------------------------------------------------- Чужая копия

## Чужая копия получает только net_-поля хозяйской.
func _send(far: Dry) -> void:
	car._publish()
	for field: StringName in [&"net_drive", &"net_engine", &"net_wear", &"net_extra", &"net_brake", &"net_parts", &"net_seats"]:
		far.set(field, car.get(field))
	far._receive(1.0 / 120.0)


func _far_copy() -> void:
	var far := await _car(false, Dry)
	_healthy()
	_send(far)
	await _lit(ALL + CHECKED, "Хозяин завёл мотор: у чужой копии тоже проверка ламп", far)
	await _wait(2.0)
	await _lit([], "Чужая копия исправной: щиток тёмный", far)
	check("Экран у чужой копии свой и показывает то же", far._screen != car._screen and absf(far.fuel_bar - car.fuel_bar) < 0.01
			and absf(far.temp_bar - car.temp_bar) < 0.01 and far.fuel_bar > 0.1, "%.3f %.3f" % [far.fuel_bar, car.fuel_bar])
	car.brake = 1.0
	_send(far)
	await _lit([], "Хозяин жмёт тормоз: ручник не горит", far)
	car.brake = 0.0
	car.handbrake = 1.0
	_send(far)
	check("Ручник не задел остальные биты", far.gear == car.gear and far.engine_on and not far.four_wheel_drive and not far.diff_lock)
	await _lit(["ParkLamp"], "Хозяин затянул ручник", far)
	car.handbrake = 0.0
	car.motor.health = 0.5
	car.motor.charge = 0.1
	car.motor.clutch_heat = 0.8
	_send(far)
	await _lit(["BatteryLamp", "EngineLamp"], "Ручник отпущен, мотор изношен, заряда мало", far)
	check("Дым сцепления виден и здесь", (far.get_node(^"EngineSmoke").get("_clutch") as Array).all(func(p: GPUParticles3D) -> bool: return p.emitting))
	car.engine_on = false
	_send(far)
	await _lit(["OilLamp", "BatteryLamp", "EngineLamp"], "Хозяин заглушил и сидит за рулём", far)
	car.motor.charge = 0.0
	_send(far)
	await _lit([], "Аккумулятор пуст: тёмный и у чужой копии", far)
	far.free()
