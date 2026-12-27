extends "res://tests/drive_test.gd"
## Механическая коробка без робота, как у живого водителя: порядок передач, отказы, нейтраль, торможение двигателем.
##   godot --headless --fixed-fps 120 --path godot tests/gear_test.tscn

const DT := 1.0 / 120.0


class Strip extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return ProvingGround.ROAD


func _run() -> void:
	var strip := Strip.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(100, 1, 4000)
	strip.add_child(shape)
	strip.position = Vector3(2000, -0.5, 0)
	add_child(strip)
	robot.on = false
	check("Новая машина на нейтрали", car.gear == 0)
	await _ticks(2)
	await _order()
	await _refusals()
	await _from_neutral()
	await _down()
	await _neutral()
	await _double_press()
	await _reverse()
	await _launch()
	await _by_hand()
	await _engine_brake()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


## Стоим на ровной дороге с отпущенным ручником, передача gear уже включена.
func _start(gear := 0) -> void:
	drive(0.0, 0.0, 1.0)
	car._set_gear(gear)
	car.place(Transform3D(Basis(), Vector3(2000, 0.62, 1800)))
	await _ticks(180)
	drive(0.0)
	await _ticks(30)


## Катимся со скоростью kmh на передаче gear, сцепление уже отпущено.
func _roll(kmh: float, gear: int) -> void:
	await _start(gear)
	car.linear_velocity = car.frame().basis * Vector3.FORWARD * kmh / 3.6
	for i in 4:
		car.omega[i] = kmh / 3.6 / car.wheel_radius
	car.engine_rpm = maxf(absf(kmh / 3.6 / car.wheel_radius * car.total_ratio(gear)) * car.RAD_TO_RPM, car.idle_rpm)
	await _ticks(2)


func _order() -> void:
	await _start()
	var seen := []
	for step: int in [1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1]:
		check("Стоя отказов нет", car.shift(step) == "")
		seen.append(car.gear)
	check("По одной за нажатие, упоры R и 4", seen == [1, 2, 3, 4, 4, 3, 2, 1, 0, -1, -1], str(seen))


func _refusals() -> void:
	for it: Array in [["R на 5 км/ч вперёд", 5.0, 0, -1, false], ["R на 2 км/ч вперёд", 2.0, 0, -1, true], ["R на ходу назад", -8.0, 0, -1, true],
			["1-я на 5 км/ч назад", -5.0, 0, 1, false], ["1-я на 2 км/ч назад", -2.0, 0, 1, true], ["1-я на ходу вперёд", 15.0, 0, 1, true],
			["N с 1-й на ходу", 25.0, 1, -1, true], ["N с задней на ходу назад", -8.0, -1, 1, true],
			["2-я на 60 км/ч", 60.0, 3, -1, false], ["2-я на 40 км/ч", 40.0, 3, -1, true], ["1-я на 40 км/ч", 40.0, 2, -1, false],
			["3-я на 85 км/ч", 85.0, 4, -1, true]]:
		await _roll(it[1], it[2])
		var why := car.shift(it[3])
		check("%s: %s" % [it[0], "можно" if it[4] else "отказ"], (why == "") == it[4] and car.gear == it[2] + (it[3] if it[4] else 0), why)
	await _roll(60.0, 3)
	check("Причина понятна", car.shift(-1) == "Слишком быстро для 2-й")


## Обороты, которые дала бы нынешняя скорость колёс на включённой передаче.
func _wheel_rpm() -> float:
	return car.speed / car.wheel_radius * car.total_ratio(car.gear) * car.RAD_TO_RPM


## 300 тиков без газа. Возвращает наибольшие обороты.
func _coast() -> float:
	drive(0.0)
	var top := car.engine_rpm
	for i in 300:
		await get_tree().physics_frame
		top = maxf(top, car.engine_rpm)
	return top


## E с нейтрали: передача по скорости, мотор подхватывается и не перекручивается.
func _from_neutral() -> void:
	for it: Array in [[0.0, false, 1], [20.0, false, 1], [40.0, false, 2], [60.0, false, 3], [85.0, false, 3], [90.0, false, 4], [40.0, true, 3]]:
		car.low_range = it[1]
		await _roll(it[0], 0)
		var why := car.shift(1)
		var what := "N+E на %.0f км/ч%s" % [it[0], ", пониженная" if it[1] else ""]
		check("%s: %d-я" % [what, it[2]], why == "" and car.gear == it[2], "%d-я %s" % [car.gear, why])
		var top := await _coast()
		check("%s: мотор не перекручен" % what, top <= car.max_rpm * 1.1, "до %.0f об/мин" % top)
		if it[0] >= 40.0 and not it[1]:
			check("%s: мотор подхватился" % what, absf(car.engine_rpm / _wheel_rpm() - 1.0) < 0.15,
					"%.0f об/мин, по колёсам %.0f" % [car.engine_rpm, _wheel_rpm()])
	car.low_range = true
	await _roll(90.0, 0)
	var no := car.shift(1)
	check("N+E на 90 км/ч, пониженная: отказ", no == "Слишком быстро для 4-й" and car.gear == 0, "%s, передача %d" % [no, car.gear])
	car.low_range = false


func _down() -> void:
	await _roll(40.0, 3)
	var why := car.shift(-1)
	var top := await _coast()
	check("С 3-й на 2-ю на 40 км/ч: мотор подхватился", why == "" and car.gear == 2 and absf(car.engine_rpm / _wheel_rpm() - 1.0) < 0.15,
			"%.0f об/мин, по колёсам %.0f" % [car.engine_rpm, _wheel_rpm()])
	check("С 3-й на 2-ю на 40 км/ч: мотор не перекручен", top <= car.max_rpm * 1.1, "до %.0f об/мин" % top)


func _neutral() -> void:
	await _start()
	var from := car.frame().origin
	drive(0.8)
	await _ticks(240)
	check("Нейтраль: мотор крутится, машина стоит", car.engine_rpm > 3000.0 and car.frame().origin.distance_to(from) < 0.02,
			"%.0f об/мин, сдвиг %.3f м" % [car.engine_rpm, car.frame().origin.distance_to(from)])
	drive(0.0)
	await _ticks(360)
	check("Отпустил газ: холостые", absf(car.engine_rpm - car.idle_rpm) < 150.0, "%.0f об/мин" % car.engine_rpm)
	car.engine_on = false
	drive(1.0)
	await _ticks(240)
	check("Заглушенный от педали не крутится", car.engine_rpm < 10.0, "%.0f об/мин" % car.engine_rpm)
	car.engine_on = true
	await _roll(20.0, 1)
	drive(1.0)
	await _ticks(60)
	car.shift(-1)
	var v := car.speed
	await _ticks(60)
	check("С газом в нейтраль: тяги сразу нет, газ жив", car.speed < v and car.engine_rpm > 3500.0, "%.1f -> %.1f км/ч, %.0f об/мин" % [v * 3.6, car.speed * 3.6, car.engine_rpm])


func _double_press() -> void:
	await _start(-1)
	car.shift(1)
	await _ticks(60)
	car.shift(1)
	check("R–N–1 двумя нажатиями подряд", car.gear == 1)
	drive(1.0)
	# С первого нажатия прошло бы уже 1,25 с, со второго — только 0,75
	await _ticks(90)
	var early := car.speed
	await _ticks(60)
	check("Тяга — через shift_time после последнего", absf(early) < 0.02 and car.speed > 0.1, "%.2f, потом %.2f м/с" % [early, car.speed])


func _reverse() -> void:
	await _start(-1)
	drive(0.8)
	await _ticks(300)
	check("Газ на R: едет назад", car.speed < -1.5 and car.gear == -1, "%.1f км/ч" % (car.speed * 3.6))
	drive(-1.0)
	await _ticks(240)
	var at := car.frame().origin
	await _ticks(240)
	check("S на R: тормозит и стоит", absf(car.speed) < 0.05 and car.gear == -1 and car.frame().origin.distance_to(at) < 0.05, "%.2f м/с" % car.speed)
	await _roll(20.0, 2)
	drive(-1.0)
	await _ticks(480)
	at = car.frame().origin
	await _ticks(360)
	check("S вперёд: остановилась, назад не едет, передача та же", absf(car.speed) < 0.05 and car.gear == 2 and car.frame().origin.distance_to(at) < 0.05,
			"сдвиг за 3 с %.3f м" % car.frame().origin.distance_to(at))


## Секунды до kmh. Передачу переключает pick, если задан.
func _reach(kmh: float, pick := Callable(), limit := 60.0) -> float:
	var t := 0.0
	while car.speed < kmh / 3.6 and t < limit:
		drive(1.0)
		if pick.is_valid():
			pick.call()
		await get_tree().physics_frame
		t += DT
	return t


func _launch() -> void:
	await _start(1)
	var first := await _reach(15.0)
	await _start(4)
	var fourth := await _reach(15.0)
	check("С места на 4-й вяло, но едет", fourth > first * 2.0 and fourth < 60.0 and car.engine_on, "до 15 км/ч: на 1-й %.1f с, на 4-й %.1f с" % [first, fourth])


## На 3500 об/мин, как робот на полном газу, время должно почти совпасть.
## Раньше времени (2500 и 3000) — грубо и без 60 км/ч: там робот ещё на 3-й, а водитель уже потерял время на 4-ю.
func _by_hand() -> void:
	for kmh: float in [40.0, 60.0, 75.0]:
		await _start(1)
		robot.on = true
		var auto := await _reach(kmh)
		robot.on = false
		for at: float in ([3500.0] if kmh == 60.0 else [2500.0, 3000.0, 3500.0]):
			await _start(1)
			var wait := [0.0]
			var hand := await _reach(kmh, func() -> void:
				wait[0] -= DT
				if wait[0] <= 0.0 and car.engine_rpm > at and car.gear < 4:
					car.shift(1)
					wait[0] = 1.5)
			check("Разгон до %.0f руками, переключая на %.0f об/мин" % [kmh, at], absf(hand / auto - 1.0) < (0.08 if at == 3500.0 else 0.25), "%.1f с, робот %.1f с, в конце %d-я" % [hand, auto, car.gear])


func _engine_brake() -> void:
	var lost := {}
	for gear: int in [0, 1, 2, 3]:
		await _roll(25.0, gear)
		var v := car.speed
		await _ticks(240)
		lost[gear] = (v - car.speed) * 3.6
	check("Двигатель тормозит, чем ниже передача, тем сильнее", lost[2] > lost[0] * 1.5 and lost[1] > lost[2] and lost[2] > lost[3],
			"с 25 км/ч за 2 с: N −%.1f, 3-я −%.1f, 2-я −%.1f, 1-я −%.1f км/ч" % [lost[0], lost[3], lost[2], lost[1]])
