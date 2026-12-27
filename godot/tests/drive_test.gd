extends Node3D
## Автотесты езды без сети: физика машины, полигон и грязь. Перенесены из прошлого проекта.
## Передачи переключает робот (game/robot_driver.gd), механика без него — tests/gear_test.gd.
##   godot --headless --fixed-fps 120 --path godot tests/drive_test.tscn            (все подряд)
##   godot --headless --fixed-fps 120 --path godot tests/drive_test.tscn -- mud     (одна группа)
## Группы: road, hills, twist, bumps, mud, deep, deep2, dig, slope, wheels, wear,
## modes_engine (снят аккумулятор, мотор заглушен), modes_missing и modes_one (нет колёс), modes_rims (голые диски),
## modes_kick (раскрученная ступица), modes_switch, modes_switch2, modes_switch3 (щёлканье режимами), modes_whole (целая машина).

const GROUPS := {
	"road": ["_collision_matches", "_settle", "_launch_and_brake", "_turn"],
	"hills": ["_hills", "_hold_on_slope"], "twist": ["_twist"], "bumps": ["_bumps", "_steps"],
	"mud": ["_mud"], "deep": ["_deep_stuck"], "deep2": ["_deep"], "dig": ["_dig"], "slope": ["_side_slope"],
	"wheels": ["_wheel_states"], "wear": ["_wheel_wear"],
	"modes_engine": ["_engine_needs", "_dead_engine"], "modes_missing": ["_missing_pairs"], "modes_one": ["_missing_one"],
	"modes_rims": ["_bare_rims"], "modes_kick": ["_hub_kick"],
	"modes_switch": ["_switch_missing"], "modes_switch2": ["_switch_one"], "modes_switch3": ["_switch_rims"],
	"modes_whole": ["_whole_modes"],
}

const MUD_FMT := "выехал=%s за %.1f с, z=%.1f, глубина %.2f м, на мостах %.0f Н"

var car: Bukhanka
var ground: ProvingGround
var robot := RobotDriver.new() ## Переключает передачи за водителя
var order := Vector3.ZERO ## Что просит drive()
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
	get_tree().physics_frame.connect(func() -> void:
		robot.drive(car, order, 1.0 / 120.0)
		car._simulate(1.0 / 120.0))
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
	order = Vector3(x, y, hand)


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


## Поставить колёсам состояния: Tire по порядку ПЛ, ПП, ЗЛ, ЗП
func set_tires(states: Array) -> void:
	car.net_parts = car.ALL_PARTS
	car.net_tires = 0
	for i in 4:
		if states[i] == UazBody.Tire.NONE:
			car.net_parts &= ~(1 << (Bukhanka.Part.WHEEL_FL + i))
		else:
			car._set_tire(i, states[i])


## Разгон по дороге. x — максимум, км/ч; y — увод без руля за первые 3 с, м; z — посадка кузова, м
func _run_on(states: Array, awd := false) -> Vector3:
	set_tires(states)
	await put(0, 85, 0.0, awd)
	var height := car.frame().origin.y - ground.height(car.frame().origin.x, car.frame().origin.z)
	var pull := 0.0
	for i in 360:
		drive(0.6)
		await get_tree().physics_frame
	pull = car.frame().origin.x
	set_tires(states)
	await put(0, 85, 0.0, awd)
	var top := 0.0
	for i in 1500:
		drive(1.0, steer_to(0.0))
		await get_tree().physics_frame
		top = maxf(top, car.speed)
		if car.frame().origin.z < -70.0:
			break
	return Vector3(top * 3.6, pull, height)


func _wheel_states() -> void:
	const O := UazBody.Tire.OK
	const F := UazBody.Tire.FLAT
	const R := UazBody.Tire.RIM
	const N := UazBody.Tire.NONE
	car.flat_life = 1.0e9  # здесь меряем езду, а не износ
	var res := {}
	for it: Array in [["целые", [O, O, O, O]], ["спущено ПЛ", [F, O, O, O]], ["диск ПЛ", [R, O, O, O]], ["нет ПЛ", [N, O, O, O]],
			["спущен перед", [F, F, O, O]], ["перед на дисках", [R, R, O, O]], ["нет передних", [N, N, O, O]],
			["спущено ЗЛ", [O, O, F, O]], ["диск ЗЛ", [O, O, R, O]], ["нет ЗЛ", [O, O, N, O]]]:
		var r: Vector3 = await _run_on(it[1])
		res[it[0]] = r
		print("     %-16s макс %.0f км/ч, увод %+.2f м, высота %.3f м" % [it[0], r.x, r.y, r.z])
	var ok: float = res["целые"].x
	check("Без передних колёс быстро не поедешь", res["нет передних"].x < 12.0, "%.0f км/ч" % res["нет передних"].x)
	check("Чем хуже перед, тем медленнее", ok > res["спущен перед"].x + 3.0 and res["спущен перед"].x > res["перед на дисках"].x
		and res["перед на дисках"].x > res["нет передних"].x + 3.0, "%.0f > %.0f > %.0f > %.0f" % [ok, res["спущен перед"].x, res["перед на дисках"].x, res["нет передних"].x])
	check("На спущенном ехать можно", res["спущено ПЛ"].x > 25.0, "%.0f км/ч" % res["спущено ПЛ"].x)
	check("Без ведущего колеса машина не едет", res["нет ЗЛ"].x < 5.0, "%.0f км/ч" % res["нет ЗЛ"].x)
	check("Целую не уводит", absf(res["целые"].y) < 0.3, "%.2f м" % res["целые"].y)
	check("Уводит в сторону битого колеса", res["спущено ПЛ"].y < -0.1 and res["нет ПЛ"].y < -0.05, "%.2f / %.2f м" % [res["спущено ПЛ"].y, res["нет ПЛ"].y])
	check("Кузов садится", res["спущен перед"].z < res["целые"].z - 0.02 and res["нет передних"].z < res["спущен перед"].z, "%.3f > %.3f > %.3f м" % [res["целые"].z, res["спущен перед"].z, res["нет передних"].z])
	set_tires([N, N, N, N])
	await put(0, 85)
	var p := car.frame().origin
	await _ticks(480)
	check("Без колёс лежит спокойно", car.frame().origin.distance_to(p) < 0.02, "сдвиг %.4f м" % car.frame().origin.distance_to(p))
	car.flat_life = 600.0


func _wheel_wear() -> void:
	set_tires([UazBody.Tire.FLAT, 0, 0, 0])
	await put(0, 85)
	var start := car.frame().origin
	var run := 0.0
	for i in 6000:
		drive(0.35 if car.speed < 6.0 else 0.0, steer_to(0.0))
		await get_tree().physics_frame
		run = car.frame().origin.distance_to(start)
		if car.tire_state(0) == UazBody.Tire.RIM or car.frame().origin.z < -70.0:
			break
	var worn := car._tire_wear[0]
	check("Спущенная покрышка стирается на ходу", car.tire_state(0) == UazBody.Tire.RIM or worn > 0.1, "%.0f м, износ %.2f" % [run, worn])
	car._wear_tire(0, 1.0)
	check("Стёртая становится голым диском", car.tire_state(0) == UazBody.Tire.RIM and car.tire_state(1) == UazBody.Tire.OK, "")
	set_tires([0, 0, 0, 0])
	# Прокол: слабая кромка шину не берёт, сильная пробивает, грунт не пробивает никогда
	var hit: Array[bool] = []
	for it: Array in [[false, 20000.0, 8.0], [false, 36000.0, 8.0], [false, 36000.0, 3.0], [true, 36000.0, 8.0]]:
		var c := UazBody.Contact.new()
		c.terrain = it[0]
		c.load = it[1]
		c.v_long = it[2]
		set_tires([0, 0, 0, 0])
		car._damage_tires([c, null, null, null], 1.0 / 120.0)
		hit.append(car.tire_state(0) == UazBody.Tire.FLAT)
	check("Пробивает только сильный удар о кромку на скорости", hit == [false, true, false, false], str(hit))
	set_tires([0, 0, 0, 0])

# --- режимы езды на неисправной машине --------------------------------------
# Жалоба: машина без шин и без ремня разгонялась, стоило пощёлкать 4×4, пониженной и блокировкой.

## Режимы [название, 4×4, пониженная, блокировка]
const MODES: Array = [["4×2", false, false, false], ["4×4", true, false, false],
	["4×4+пониж", true, true, false], ["4×4+пониж+блок", true, true, true]]
const SWITCHES: Array[String] = ["4×4", "пониженная", "блокировка"]


## Скорость машины по земле, км/ч: в любую сторону, без подскоков
func ground_kmh() -> float:
	return Vector2(car.linear_velocity.x, car.linear_velocity.z).length() * 3.6


## Щёлкает переключатель так же, как клавиша водителя: пониженная на ходу может отказать
func flip(what: String) -> void:
	match what:
		"4×4": car.four_wheel_drive = not car.four_wheel_drive
		"пониженная": car.set_low_range(not car.low_range)
		"блокировка": car.diff_lock = not car.diff_lock


## Мотор решает, работать ли ему, по тем же деталям, что и в игре (_physics_process без сети не идёт)
func engine_by_parts() -> void:
	car.engine_on = car.missing_for_engine().is_empty()


func whole_again() -> void:
	set_tires([0, 0, 0, 0])
	car.engine_on = true
	car.flat_life = 600.0
	drive(0.0)


## Полный газ по дороге. Возвращает наибольшую скорость, км/ч.
## period > 0 — каждые period секунд щёлкаем следующим переключателем из keys.
func top_speed(states: Array, awd: bool, low: bool, lock: bool, keys: Array = [], period := 0.0, seconds := 15.0) -> float:
	set_tires(states)
	await put(0, 85, 0.0, awd, low, lock)
	var top := 0.0
	var every := roundi(period * 120.0)
	for i in roundi(seconds * 120.0):
		drive(1.0, steer_to(0.0))
		if every > 0 and i % every == every - 1:
			flip(keys[(i / every) % keys.size()])
		await get_tree().physics_frame
		top = maxf(top, ground_kmh())
		if car.frame().origin.z < -70.0:
			break
	return top


func _engine_needs() -> void:
	set_tires([0, 0, 0, 0])
	check("Всё на месте: мотору всего хватает", car.missing_for_engine() == "", car.dash_text())
	for it: Array in [[Bukhanka.Part.ENGINE, "двигателя"],
			[Bukhanka.Part.BATTERY, "аккумулятора"], [Bukhanka.Part.FUEL_TANK, "бензобака"]]:
		car.net_parts = car.ALL_PARTS & ~(1 << it[0])
		check("Без %s мотор не работает" % it[1], car.missing_for_engine() != "" and it[1] in car.dash_text(), car.dash_text())
	for it: Array in [[Bukhanka.Part.RADIATOR, "радиатора"], [Bukhanka.Part.BELT, "ремня"]]:
		car.net_parts = car.ALL_PARTS & ~(1 << it[0])
		check("Без %s мотор работает" % it[1], car.missing_for_engine() == "", car.dash_text())
	whole_again()


## Аккумулятор снят, газ в пол, водитель щёлкает режимами: ехать не на чем
func _dead_engine() -> void:
	const N := UazBody.Tire.NONE
	const R := UazBody.Tire.RIM
	car.flat_life = 1.0e9
	for it: Array in [["целая", [0, 0, 0, 0]], ["на дисках", [R, R, R, R]], ["нет задних", [0, 0, N, N]], ["без колёс", [N, N, N, N]]]:
		set_tires(it[1])
		await put(0, 85)
		car.net_parts &= ~(1 << Bukhanka.Part.BATTERY)
		engine_by_parts()
		drive(0.0)
		await _ticks(60)  # ручник отпущен, машина успокоилась
		var from := car.frame().origin
		var shift := 0.0
		for i in 120 * 8:
			drive(1.0)
			if i % 40 == 39:
				flip(SWITCHES[(i / 40) % 3])
			await get_tree().physics_frame
			shift = maxf(shift, car.frame().origin.distance_to(from))
		check("Без аккумулятора стоит (%s)" % it[0], shift < 0.05, "сдвиг %.3f м за 8 с, мотор %s" % [shift, "работает" if car.engine_on else "заглушен"])
	# Мотор заглох на ходу. На 9 км/ч уже включается и пониженная
	for it: Array in [["целая", [0, 0, 0, 0], 20.0], ["целая", [0, 0, 0, 0], 9.0], ["на дисках", [R, R, R, R], 20.0], ["нет задних", [0, 0, N, N], 20.0]]:
		set_tires(it[1])
		await put(0, 85)
		car.engine_on = false
		drive(0.0)
		await _ticks(60)
		car.linear_velocity = car.frame().basis * Vector3.FORWARD * float(it[2]) / 3.6
		for k in 4:
			car.omega[k] = float(it[2]) / 3.6 / car._radius(k)
		var slowest := 999.0
		var gain := 0.0
		for i in 120 * 10:
			drive(1.0, steer_to(0.0))
			if i % 40 == 39:
				flip(SWITCHES[(i / 40) % 3])
			await get_tree().physics_frame
			slowest = minf(slowest, ground_kmh())
			gain = maxf(gain, ground_kmh() - slowest)
		check("Заглушенная не ускоряется (%s, %.0f км/ч)" % [it[0], it[2]], gain < 0.3 and slowest < it[2],
			"прибавка %.2f км/ч, в конце %.1f км/ч" % [gain, ground_kmh()])
	whole_again()


## Во всех режимах подряд: не быстрее limit; на 4×4 не медленнее least
func _limit_all(title: String, states: Array, limit: float, least := -1.0) -> void:
	for m: Array in MODES:
		var v: float = await top_speed(states, m[1], m[2], m[3])
		check("%s, %s: не быстрее %.0f км/ч" % [title, m[0], limit], v <= limit, "%.1f км/ч" % v)
		if least > 0.0 and m[0] == "4×4":
			check("%s, 4×4: всё же едет" % title, v > least, "%.1f км/ч" % v)


func _missing_pairs() -> void:
	const N := UazBody.Tire.NONE
	await _limit_all("Нет обоих задних", [0, 0, N, N], 8.0)
	await _limit_all("Нет обоих передних", [N, N, 0, 0], 10.0)
	await _limit_all("Нет трёх, целое ПЛ", [0, N, N, N], 2.0)
	await _limit_all("Нет трёх, целое ЗП", [N, N, N, 0], 2.0)
	whole_again()


func _missing_one() -> void:
	const N := UazBody.Tire.NONE
	await _limit_all("Нет ЗЛ", [0, 0, N, 0], 15.0, 3.0)
	await _limit_all("Нет ПЛ", [N, 0, 0, 0], 15.0)
	await _limit_all("Нет всех колёс", [N, N, N, N], 2.0)
	whole_again()


func _bare_rims() -> void:
	const R := UazBody.Tire.RIM
	var states := [R, R, R, R]
	var base: float = await top_speed(states, false, false, false)
	check("Четыре голых диска, 4×2: не быстрее 17 км/ч", base <= 17.0, "%.1f км/ч" % base)
	for m: Array in [["4×4", true, false, false], ["4×2+пониж", false, true, false], ["4×2+блок", false, false, true],
			["4×4+пониж", true, true, false], ["4×4+пониж+блок", true, true, true]]:
		var v: float = await top_speed(states, m[1], m[2], m[3])
		check("Четыре голых диска, %s: не быстрее 17 км/ч и без прибавки к 4×2" % m[0], v <= 17.0 and v <= base + 1.0, "%.1f при %.1f на 4×2" % [v, base])
	whole_again()


## Раскрученная впустую ступица не должна выстрелить машиной, когда её подключают к целым колёсам
func _hub_kick() -> void:
	const N := UazBody.Tire.NONE
	for it: Array in [["нет задних, 4×4", [0, 0, N, N], "4×4", true], ["нет ЗЛ, блокировка", [0, 0, N, 0], "блокировка", true],
			["нет ЗП, блокировка", [0, 0, 0, N], "блокировка", true], ["нет задних, 4×4, аккумулятор снят", [0, 0, N, N], "4×4", false],
			["нет ЗЛ, блокировка, аккумулятор снят", [0, 0, N, 0], "блокировка", false]]:
		set_tires(it[1])
		await put(0, 85)
		for i in 480:
			drive(1.0, steer_to(0.0))
			await get_tree().physics_frame
		var hub := maxf(absf(car.omega[2]), absf(car.omega[3]))
		if not it[3]:
			car.net_parts &= ~(1 << Bukhanka.Part.BATTERY)
			engine_by_parts()
		drive(0.0)
		flip(it[2])
		var top := 0.0
		for i in 480:
			await get_tree().physics_frame
			top = maxf(top, ground_kmh())
		check("Нет рывка от ступицы (%s)" % it[0], top <= 1.5, "%.2f км/ч после включения, ступица крутилась %.0f рад/с" % [top, hub])
		car.engine_on = true
	whole_again()


## Щёлканье режимами не должно быть выгоднее, чем ехать в лучшем из них
func _switching(cases: Array) -> void:
	car.flat_life = 1.0e9
	for it: Array in cases:
		var best := 0.0
		var best_mode := ""
		for m: Array in MODES + [["4×2+блок", false, false, true], ["4×4+блок", true, false, true]]:
			var v: float = await top_speed(it[1], m[1], m[2], m[3])
			if v > best:
				best = v
				best_mode = m[0]
		for s: Array in [["4×4", ["4×4"], 0.25], ["4×4", ["4×4"], 0.5], ["всё по очереди", SWITCHES, 0.25], ["всё по очереди", SWITCHES, 0.5]]:
			var v: float = await top_speed(it[1], false, false, false, s[1], s[2])
			check("%s: щёлкать %s раз в %.2f с не выгоднее" % [it[0], s[0], s[2]], v <= best + 1.0,
				"%.1f км/ч, лучший режим %s — %.1f" % [v, best_mode, best])
	whole_again()


func _switch_missing() -> void:
	const N := UazBody.Tire.NONE
	await _switching([["Нет задних", [0, 0, N, N]], ["Нет передних", [N, N, 0, 0]]])


func _switch_one() -> void:
	const N := UazBody.Tire.NONE
	await _switching([["Нет ЗЛ", [0, 0, N, 0]], ["Без колёс", [N, N, N, N]]])


func _switch_rims() -> void:
	const R := UazBody.Tire.RIM
	await _switching([["На дисках", [R, R, R, R]], ["Зад на дисках", [0, 0, R, R]]])


## Скорость целой машины по тикам. На at-м тике щёлкаем what ("" — ничего), потом ещё 2 с
func _trace(gas: float, what: String, start := 40.0) -> PackedFloat32Array:
	set_tires([0, 0, 0, 0])
	await put(0, 85)
	for i in 120 * 12:
		drive(1.0, steer_to(0.0))
		await get_tree().physics_frame
		if car.speed * 3.6 > start:
			break
	drive(gas, steer_to(0.0))
	await _ticks(60)
	if what != "":
		flip(what)
	var out := PackedFloat32Array()
	for i in 240:
		out.append(ground_kmh())
		drive(gas, steer_to(0.0))
		await get_tree().physics_frame
	return out


## Наибольшее изменение скорости за четверть секунды, км/ч
func _jerk(v: PackedFloat32Array) -> float:
	var worst := 0.0
	for i in v.size() - 30:
		worst = maxf(worst, absf(v[i + 30] - v[i]))
	return worst


func _whole_modes() -> void:
	for start: float in [15.0, 40.0]:
		for gas: float in [0.0, 1.0]:
			var plain := _jerk(await _trace(gas, "", start))
			for what: String in ["4×4", "блокировка"]:
				var j := _jerk(await _trace(gas, what, start))
				check("Целая на %.0f км/ч, газ %.0f: %s без рывка" % [start, gas, what], j <= plain + 1.0, "%.2f км/ч за 0.25 с, без переключения %.2f" % [j, plain])
	for m: Array in [["4×2", false, false, false], ["4×4", true, false, false], ["4×4+блок", true, false, true]]:
		var v: float = await top_speed([0, 0, 0, 0], m[1], m[2], m[3])
		check("Целая, %s: разгоняется выше 50 км/ч" % m[0], v > 50.0, "%.0f км/ч" % v)
	whole_again()
