extends Node3D
## Автотесты езды без сети: физика машины, полигон и грязь. Перенесены из прошлого проекта.
##   godot --headless --fixed-fps 120 --path godot tests/drive_test.tscn            (все подряд)
##   godot --headless --fixed-fps 120 --path godot tests/drive_test.tscn -- mud     (одна группа)
## Группы: road, hills, twist, bumps, mud, deep, deep2, dig, slope.

const GROUPS := {
	"road": ["_collision_matches", "_settle", "_launch_and_brake", "_turn"],
	"hills": ["_hills", "_hold_on_slope"], "twist": ["_twist"], "bumps": ["_bumps", "_steps"],
	"mud": ["_mud"], "deep": ["_deep_stuck"], "deep2": ["_deep"], "dig": ["_dig"], "slope": ["_side_slope"],
}

const MUD_FMT := "выехал=%s за %.1f с, z=%.1f, глубина %.2f м, на мостах %.0f Н"

var car: Bukhanka
var ground: ProvingGround
var failed := 0


func _ready() -> void:
	var world := self
	ground = ProvingGround.new()
	ground.name = "ProvingGround"
	world.add_child(ground)
	var mud := MudField.new()
	mud.name = "Mud"
	mud.position = Vector3(62, 0, 35)
	world.add_child(mud)
	car = load("res://vehicle/bukhanka.tscn").instantiate()
	world.add_child(car)
	# Сети здесь нет, поэтому тик физики зовём сами
	car.set_physics_process(false)
	car.get_node("MudEffects").set_physics_process(false)
	car.engine_on = true
	get_tree().physics_frame.connect(func() -> void: car._simulate(1.0 / 120.0))
	_run.call_deferred()


func _run() -> void:
	await _ticks(2)
	var wanted := OS.get_cmdline_user_args()
	for g: String in GROUPS:
		if wanted.is_empty() or g in wanted:
			for f: String in GROUPS[g]:
				await call(f)
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _ticks(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame


func drive(x: float, y := 0.0, hand := 0.0) -> void:
	car.override_input = Vector3(x, y, hand)


func put(x: float, z: float, yaw := 0.0, awd := false, low := false, lock := false) -> void:
	drive(0.0, 0.0, 1.0)
	car.four_wheel_drive = awd
	car.low_range = low
	car.diff_lock = lock
	car._set_gear(1)
	car.engine_rpm = car.idle_rpm
	var y := ground.height(x, z)
	var b := Basis(Vector3.UP, yaw)
	var f := b * Vector3.FORWARD
	var pitch := atan((ground.height(x + f.x * 1.2, z + f.z * 1.2) - ground.height(x - f.x * 1.2, z - f.z * 1.2)) / 2.4)
	car.place(Transform3D(b * Basis(Vector3.RIGHT, pitch), Vector3(x, y + 0.12, z)))
	await _ticks(240)


func tilt() -> float:
	return rad_to_deg(car.global_basis.y.angle_to(Vector3.UP))


## Удерживает полосу: подруливает к x = lane
func steer_to(lane: float) -> float:
	var err := car.frame().origin.x - lane
	var yaw := car.frame().basis.get_euler().y
	return clampf(yaw * 2.5 - err * 0.25, -1.0, 1.0)


func _collision_matches() -> void:
	var worst := 0.0
	var space := car.get_world_3d().direct_space_state
	for p in [Vector2(0, 0), Vector2(32.3, -5.2), Vector2(62, 35), Vector2(-64.8, -20.1), Vector2(66, -40), Vector2(-33.2, -6)]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 40, p.y), Vector3(p.x, -40, p.y), 1, [car.get_rid()])
		var hit := space.intersect_ray(q)
		worst = maxf(worst, 99.0 if hit.is_empty() else absf(hit.position.y - ground.height(p.x, p.y)))
	check("Коллизия совпадает с рельефом", worst < 0.06, "расхождение %.3f м" % worst)


func _settle() -> void:
	await put(0, 85)
	var t := car.travel
	check("Стоит ровно", tilt() < 0.5 and absf(t[0]) < 0.02 and absf(t[2]) < 0.02,
		"наклон %.2f°, ход %.3f/%.3f/%.3f/%.3f" % [tilt(), t[0], t[1], t[2], t[3]])
	var total := car.load_n[0] + car.load_n[1] + car.load_n[2] + car.load_n[3]
	check("Колёса держат весь вес", absf(total / ((car.mass + 4.0 * car.unsprung_mass) * 9.81) - 1.0) < 0.02, "%.0f Н" % total)
	var p := car.frame().origin
	await _ticks(600)
	check("Не дрожит и не ползёт", car.frame().origin.distance_to(p) < 0.005, "сдвиг %.4f м за 5 с" % car.frame().origin.distance_to(p))
	# раскачка: сбрасываем с 25 см и считаем, сколько раз кузов качнулся
	car.position.y += 0.25
	var base := p.y
	var swings := 0
	var last := 1.0
	var settle := 0.0
	for i in 480:
		await get_tree().physics_frame
		var d := car.frame().origin.y - base
		if absf(d) > 0.006:
			settle = i / 120.0
			if signf(d) != last:
				swings += 1
				last = signf(d)
	check("Раскачка гаснет", settle < 2.0 and swings >= 1 and swings <= 5, "%d качка(и), %.2f с" % [swings, settle])


func _launch_and_brake() -> void:
	await put(0, 88)
	var t60 := -1.0
	var pitch_max := 0.0
	var gear_max := 1
	for i in 120 * 14:
		drive(1.0, steer_to(0))
		await get_tree().physics_frame
		pitch_max = maxf(pitch_max, rad_to_deg(car.frame().basis.get_euler().x))
		gear_max = maxi(gear_max, car.gear)
		if t60 < 0 and car.speed > 50 / 3.6:
			t60 = i / 120.0
		if car.frame().origin.z < -35:
			break
	var v := car.speed * 3.6
	check("Разгон 0–50", t60 > 5.0 and t60 < 14.0, "%.1f с, в конце прямой %.0f км/ч на %d-й" % [t60, v, gear_max])
	check("При разгоне приседает на корму", pitch_max > 0.3, "%.1f°" % pitch_max)
	var z := car.frame().origin.z
	var dive := 0.0
	var ticks := 0
	while car.speed > 0.3 and ticks < 1200:
		drive(-1.0, steer_to(0))
		await get_tree().physics_frame
		dive = minf(dive, rad_to_deg(car.frame().basis.get_euler().x))
		ticks += 1
	var dist := z - car.frame().origin.z
	var g := (v / 3.6) ** 2 / (2.0 * dist) / 9.81
	check("Тормозит и клюёт носом", g > 0.5 and g < 0.95 and dive < -0.8, "%.1f м с %.0f км/ч (%.2f g), клевок %.1f°" % [dist, v, g, dive])
	for i in 360:
		drive(-1.0)
		await get_tree().physics_frame
	check("Задний ход", car.speed < -2.0 and car.gear == -1, "%.1f км/ч" % (car.speed * 3.6))


func _turn() -> void:
	await put(0, 78, PI / 2)
	var lean := 0.0
	var lat := 0.0
	for i in 120 * 7:
		drive(0.8 if car.speed < 8.0 else 0.0, 1.0 if i > 240 else 0.0)
		await get_tree().physics_frame
		lean = maxf(lean, absf(rad_to_deg(car.frame().basis.get_euler().z)))
		lat = maxf(lat, absf(car.speed * car.angular_velocity.y / 9.81))
	check("Кренится в повороте, не падает", lean > 1.0 and lean < 12.0 and tilt() < 12.0, "крен %.1f° при %.2f g" % [lean, lat])
	# Резкий руль на скорости
	await put(0, 88)
	var peak := 0.0
	for i in 120 * 14:
		var fast := car.speed > 16.0
		if fast:
			break
		drive(1.0, steer_to(0))
		await get_tree().physics_frame
	for i in 360:
		drive(0.0, 1.0 if i < 100 else -1.0)
		await get_tree().physics_frame
		peak = maxf(peak, tilt())
	check("Переставка на 58 км/ч", peak < 35.0, "макс. наклон %.1f°" % peak)


func _climb(z0: float, z1: float, awd: bool, low: bool) -> Array:
	await put(ProvingGround.LANE_HILLS, z0, 0.0, awd, low)
	for i in 120 * 25:
		drive(1.0, steer_to(ProvingGround.LANE_HILLS))
		await get_tree().physics_frame
		if car.frame().origin.z < z1:
			return [true, i / 120.0, car.speed * 3.6]
	return [false, car.frame().origin.z, car.speed * 3.6]


func _hills() -> void:
	var r: Array = await _climb(53, 35, false, false)
	check("15° на заднем приводе", r[0], str(r))
	r = await _climb(14, -5, true, true)
	check("25° на 4×4 с пониженной", r[0], str(r))
	r = await _climb(11.5, -5, false, false)
	print("     25° на 4×2 без разгона: ", r)
	r = await _climb(-38, -50, true, true)
	print("     35° на 4×4 с пониженной: ", r)


func _hold_on_slope() -> void:
	await put(ProvingGround.LANE_HILLS, 42.5)
	drive(0.0, 0.0, 1.0)
	var p := car.frame().origin
	await _ticks(600)
	var d := car.frame().origin.distance_to(p)
	check("Ручник держит на 15°", d < 0.03, "сдвиг %.3f м за 5 с, тангаж %.1f°" % [d, rad_to_deg(car.frame().basis.get_euler().x)])


func _twist_run(lock: bool) -> Array:
	await put(ProvingGround.LANE_TWIST, 54, 0.0, true, true, lock)
	var airborne := 0
	var range_f := 0.0
	var spread := 0.0
	var i := 0
	while i < 120 * 60 and car.frame().origin.z > -50.0:
		drive(0.55 if car.speed < 2.5 else 0.0, steer_to(ProvingGround.LANE_TWIST))
		await get_tree().physics_frame
		i += 1
		range_f = maxf(range_f, absf(car.travel[0] - car.travel[1]))
		for a in 4:
			if not car.on_ground[a]:
				airborne += 1
		spread = maxf(spread, absf(car.omega[2] - car.omega[3]))
	return [car.frame().origin.z < -49.0, i / 120.0, range_f, airborne / 120.0, spread, car.frame().origin.z]


func _twist() -> void:
	var r: Array = await _twist_run(false)
	print("     открытые дифференциалы: доехал=%s, %.1f с, перекос моста %.2f м, вывешивание %.1f с, разница оборотов %.1f, z=%.1f" % r)
	var l: Array = await _twist_run(true)
	check("Вывешивание с блокировкой", l[0] and l[2] > 0.12, "%.1f с, перекос моста %.2f м, вывешивание %.1f с, разница оборотов %.1f" % [l[1], l[2], l[3], l[4]])


func _bumps() -> void:
	await put(ProvingGround.LANE_BUMPS, 56)
	var body := 0.0
	var wheel := 0.0
	var min_y := 99.0
	var max_y := -99.0
	var top := 0.0
	for i in 120 * 40:
		drive(0.5 if car.speed < 8.0 else 0.0, steer_to(ProvingGround.LANE_BUMPS))
		await get_tree().physics_frame
		var z := car.frame().origin.z
		if z < 42 and z > 16:
			min_y = minf(min_y, car.frame().origin.y)
			max_y = maxf(max_y, car.frame().origin.y)
			wheel = maxf(wheel, absf(car.travel[0]))
		top = maxf(top, tilt())
		if z < -45:
			break
	body = max_y - min_y
	# Пустая УАЗ на родных рессорах жёсткая: на гребёнке её честно трясёт
	check("Гребёнка: трясёт, но не швыряет", body < 0.16 and wheel > 0.03, "кузов %.3f м при волне 0.100 м, ход колеса %.3f м" % [body, wheel])
	check("Ямы пройдены", car.frame().origin.z < -45 and top < 20, "макс. наклон %.1f°" % top)


func _steps() -> void:
	await put(ProvingGround.LANE_STEPS, 58, 0.0, true)
	var top := 0.0
	for i in 120 * 40:
		drive(0.6 if car.speed < 3.5 else 0.0, steer_to(ProvingGround.LANE_STEPS))
		await get_tree().physics_frame
		top = maxf(top, tilt())
		if car.frame().origin.z < -8:
			break
	check("Брёвна и ступени до 22 см", car.frame().origin.z < -8 and top < 25, "z=%.1f, макс. наклон %.1f°" % [car.frame().origin.z, top])
	var air := 0
	for i in 120 * 8:
		drive(1.0 if i < 400 else -1.0 if car.speed > 0.5 else 0.0, steer_to(ProvingGround.LANE_STEPS))
		await get_tree().physics_frame
		top = maxf(top, tilt())
		if not (car.on_ground[0] or car.on_ground[1] or car.on_ground[2] or car.on_ground[3]):
			air += 1
	check("Прыжок с трамплина", tilt() < 15, "в воздухе %.2f с, наклон в конце %.1f°" % [air / 120.0, tilt()])


## Проезд котлована. Возвращает: выехал ли, время, где остановился, макс. глубина, макс. вес на мостах
func cross_mud(x: float, awd: bool, low: bool, lock: bool, gas := 1.0, limit := 60.0) -> Array:
	car.mud.reset()
	await put(x, 66, 0.0, awd, low, lock)
	var deep := 0.0
	var axle := 0.0
	var i := 0
	var idle := 0
	while i < 120 * limit and car.frame().origin.z > 7.0 and idle < 240:
		drive(gas if car.speed < 3.5 else 0.0, steer_to(x))
		await get_tree().physics_frame
		i += 1
		idle = idle + 1 if absf(car.speed) < 0.12 and i > 240 else 0
		deep = maxf(deep, maxf(car.sink[0], car.sink[2]))
		axle = maxf(axle, car.axle_load[0] + car.axle_load[1])
	return [car.frame().origin.z <= 7.0, i / 120.0, car.frame().origin.z, deep, axle]


func _mud() -> void:
	var mud := car.mud
	mud.reset()
	var before := mud.volume()
	var r: Array = await cross_mud(57.5, true, true, false)
	check("Мелко: 4×4 с пониженной", r[0], MUD_FMT % r)
	# Колея: поперечный срез на середине пути
	var rest := mud.rest(56.75, 35)
	var rut := 1.0
	var berm := -1.0
	for k in 60:
		var x := 55.0 + k * 0.05
		var d := mud.surface(x, 35) - mud.rest(x, 35)
		rut = minf(rut, d)
		berm = maxf(berm, d)
	check("Колея и валики остаются", rut < -0.10 and berm > 0.02, "колея %.2f м, валик +%.2f м" % [rut, berm])
	var after := mud.volume()
	check("Грязь не берётся из воздуха", after <= before + 0.01 and after > before * 0.9, "%.1f -> %.1f м³" % [before, after])
	r = await cross_mud(57.5, false, false, false)
	print("     мелко, 4×2: ", MUD_FMT % r)
	r = await cross_mud(57.5, true, false, false)
	print("     мелко, 4×4: ", MUD_FMT % r)


func _deep_stuck() -> void:
	var mud := car.mud
	var two: Array = await cross_mud(66.5, false, false, false)
	check("Глубоко: 4×2 застревает", not two[0], MUD_FMT % two)
	# Начали вязнуть на заднем приводе и вовремя бросили газ: включаем всё и сдаём назад внатяг
	mud.reset()
	await put(66.5, 66)
	var left := 3000
	while left > 0 and (car.frame().origin.z > 60.0 or car.speed > 0.5):
		drive(1.0 if car.speed < 3.5 else 0.0, steer_to(66.5))
		await get_tree().physics_frame
		left -= 1
	drive(0.0)
	await _ticks(60)
	print("     начали вязнуть: z=%.1f, глубина %.2f, на мостах %.0f Н" % [car.frame().origin.z, car.sink[2], car.axle_load[0] + car.axle_load[1]])
	var stuck_z := car.frame().origin.z
	car.four_wheel_drive = true
	car.set_low_range(true)
	car.diff_lock = true
	for k in 120 * 15:
		drive(-0.5, 0.0)
		await get_tree().physics_frame
	print("     после закапывания на 4×2 сама отъехала назад на %.1f м" % (car.frame().origin.z - stuck_z))
	# А вот если остановиться посреди грязи, не закапываясь, тронуться и назад, и вперёд можно
	await cross_mud(66.5, true, true, true, 0.5, 12.0)
	var mid_z := car.frame().origin.z
	drive(0.0)
	await _ticks(240)
	for k in 120 * 12:
		drive(-0.5, 0.0)
		await get_tree().physics_frame
	check("Глубоко: остановка и задний ход внатяг", car.frame().origin.z > mid_z + 4.0, "от z=%.1f отъехала на %.1f м" % [mid_z, car.frame().origin.z - mid_z])


func _deep() -> void:
	var open: Array = await cross_mud(66.5, true, false, false)
	print("     глубоко, 4×4: ", MUD_FMT % open)
	open = await cross_mud(66.5, true, true, false)
	print("     глубоко, 4×4 пониж: ", MUD_FMT % open)
	for g: float in [1.0, 0.6, 0.4]:
		open = await cross_mud(66.5, true, true, true, g)
		print("     глубоко, 4×4 пониж блок, газ %.2f: " % g, MUD_FMT % open)
	open = await cross_mud(66.5, true, true, false, 0.5)
	print("     глубоко, 4×4 пониж, газ 0.50: ", MUD_FMT % open)
	var best: Array = await cross_mud(66.5, true, true, true, 0.5)
	check("Глубоко: 4×4, пониженная и блокировка", best[0], MUD_FMT % best)


func _dig() -> void:
	var mud := car.mud
	mud.reset()
	await put(66.5, 35)
	drive(0.0, 0.0, 1.0)
	await _ticks(240)
	var still := maxf(car.sink[2], car.sink[3])
	for i in 600:
		drive(1.0)
		await get_tree().physics_frame
	var dug := maxf(car.sink[2], car.sink[3])
	check("Буксование закапывает", dug > still + 0.05 and absf(car.speed) < 0.5, "%.2f -> %.2f м, на мостах %.0f Н" % [still, dug, car.axle_load[0] + car.axle_load[1]])


func _side_slope() -> void:
	await put(62, -5, 0.0, true)
	var roll := 0.0
	for i in 120 * 25:
		drive(0.5 if car.speed < 4.0 else 0.0, steer_to(62))
		await get_tree().physics_frame
		roll = maxf(roll, absf(rad_to_deg(car.frame().basis.get_euler().z)))
		if car.frame().origin.z < -62:
			break
	check("Косогор 20° без переворота", roll > 12 and roll < 35 and car.frame().origin.z < -62, "крен %.1f°, z=%.1f" % [roll, car.frame().origin.z])
