extends "res://tests/drive_test.gd"
## Сверка с заводскими данными УАЗ-452 на ровной бесконечной дороге. Источники — DOCS/УАЗ-452 паспорт и физика.md
##   godot --headless --fixed-fps 120 --path godot tests/spec_test.tscn

class Strip extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return ProvingGround.ROAD


var strip: Strip


func line(loaded: bool) -> void:
	var people := car.seat_marker(0).position
	var items: Array[Vector4] = [Vector4(people.x, people.y, people.z, 75)]
	if loaded:
		items.append(Vector4(-people.x, people.y, people.z, 75))
		items.append(Vector4(car.CARGO_POS.x, car.CARGO_POS.y, car.CARGO_POS.z, 800))
	car.set_load(items)
	drive(0.0, 0.0, 1.0)
	car.four_wheel_drive = false
	car.low_range = false
	car.diff_lock = false
	car.automatic = true
	car._set_gear(1)
	car.place(Transform3D(Basis(), strip.position + Vector3(0, 0.62, 2900)))
	await _ticks(300)


func axles() -> Vector2:
	return Vector2(car.load_n[0] + car.load_n[1], car.load_n[2] + car.load_n[3]) / 9.81


func reach(kmh: float, limit := 90.0) -> float:
	var t := 0.0
	while car.speed < kmh / 3.6 and t < limit:
		drive(1.0)
		await get_tree().physics_frame
		t += 1.0 / 120.0
	return t


func brake_from(kmh: float) -> float:
	await reach(kmh)
	var z := car.frame().origin.z
	while car.speed > 0.2:
		drive(-1.0)
		await get_tree().physics_frame
		if car.gear < 0:
			break
	return z - car.frame().origin.z


func fact(title: String, real: String, ok: bool, now: String) -> void:
	check(title, ok, "в игре %s, по паспорту %s" % [now, real])


func _run() -> void:
	strip = Strip.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 6000)
	col.shape = box
	strip.add_child(col)
	strip.position = Vector3(2000, -0.5, 0)
	add_child(strip)
	await _ticks(2)

	await line(false)
	car.set_load([])
	await _ticks(300)
	var a := axles()
	fact("Пустая, по осям", "990 / 730 кг", absf(a.x - 990) < 25 and absf(a.y - 730) < 25, "%.0f / %.0f кг" % [a.x, a.y])
	var empty_f := car.travel[0]
	var empty_r := car.travel[2]
	await line(true)
	a = axles()
	fact("Полная, по осям", "1260 / 1410 кг", absf(a.x - 1260) < 30 and absf(a.y - 1410) < 30, "%.0f / %.0f кг" % [a.x, a.y])
	print("     под грузом рессоры сели на %.0f мм спереди и %.0f мм сзади" % [(car.travel[0] - empty_f) * 1000, (car.travel[2] - empty_r) * 1000])

	var peak := 0.0
	for rpm in range(800, 4001, 50):
		peak = maxf(peak, car.engine_torque(rpm))
	var hp := car.engine_torque(4000.0) * 4000.0 / 9549.0 * 1.3596
	fact("Мотор", "166,7 Н·м и 75 л.с. при 4000 об/мин", absf(peak - 166.7) < 2 and absf(hp - 75) < 3, "%.0f Н·м и %.0f л.с." % [peak, hp])

	var t60 := await reach(60)
	fact("Разгон до 60 км/ч, полная", "20 с (УАЗ-2206)", absf(t60 - 20) < 3, "%.1f с" % t60)
	for i in 120 * 70:
		drive(1.0)
		await get_tree().physics_frame
	fact("Максимальная скорость", "95 км/ч", absf(car.speed * 3.6 - 95) < 5, "%.0f км/ч на %d-й, %.0f об/мин" % [car.speed * 3.6, car.gear, car.engine_rpm])

	await line(true)
	var d := await brake_from(60)
	fact("Торможение с 60 км/ч, полная", "32,1 м (УАЗ-2206)", absf(d - 32.1) < 4, "%.1f м" % d)
	await line(true)
	d = await brake_from(70)
	print("     торможение с 70 км/ч, полная: %.1f м (по паспорту 53 м, видимо с реакцией водителя)" % d)
	await line(false)
	print("     с одним водителем: разгон до 60 за %.1f с" % await reach(60))

	await line(true)
	await reach(50)
	car.automatic = false
	car._set_gear(0)
	var z0 := car.frame().origin.z
	while car.speed > 0.1:
		drive(0.0)
		await get_tree().physics_frame
	fact("Выбег с 50 км/ч", "400 м (УАЗ-2206)", absf(z0 - car.frame().origin.z - 400) < 60, "%.0f м" % (z0 - car.frame().origin.z))

	await line(false)
	var lo := INF
	var hi := -INF
	for i in 120 * 40:
		drive(0.25 if car.speed < 1.5 else 0.0, 1.0)
		await get_tree().physics_frame
		if i > 120 * 8:
			var p: Vector3 = car.frame() * car._hub[0]
			lo = minf(lo, p.x)
			hi = maxf(hi, p.x)
	fact("Радиус поворота по внешнему колесу", "6,0 м", absf((hi - lo) * 0.5 - 6.0) < 0.4, "%.1f м" % ((hi - lo) * 0.5))
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)
