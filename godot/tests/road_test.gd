extends "res://tests/base_test.gd"
## Проверки карты «Дорога»: настоящая game/road.tscn в локальном тесте, без окна, до минуты.
##   godot --headless --fixed-fps 120 --path godot tests/road_test.tscn
## Стоянка и склад, езда по полосе на семи участках, удар об отбойник, пешком по всей карте, твёрдые предметы, озеро и край, время суток, панель F1.

const Props := preload("res://props/props.gd")

var main: Node3D
var bus: Bukhanka
var me: NetPlayer


func _run() -> void:
	main = load("res://game/road.tscn").instantiate()
	add_child(main)
	main.menu.play_alone()
	await _wait(2.5)
	bus = get_tree().get_first_node_in_group(&"vehicles")
	me = Net.local_player
	check("Машина и игрок появились", bus != null and me != null)
	if bus and me:
		_maps()
		_ground()
		_start()
		await _sky()
		await _panel()
		await _walk()
		_solid()
		await _lost()
		await _respawn()
		await _drive()
		await _rail()


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 120.0):
		await get_tree().physics_frame


## Точка в осях дороги: путь и сколько метров вправо, высота по земле или полотну.
func _at(s: float, x: float, up := 0.0) -> Vector3:
	return Props.ground(s, x) + Vector3.UP * up if absf(x) > Land.ROAD_HALF else Land.road_at(s) * Vector3(x, 0.03 + up, 0)


## Где точка поперёк дороги: плюс — вправо от оси.
func _side(p: Vector3) -> float:
	var t := Land.road_at(Land.road_s(p))
	return (p - t.origin).dot(t.basis.x)


# ---------------------------------------------------------------- Проверки

## Твёрдая земля есть везде, куда можно дойти, и там же, где нарисована.
func _ground() -> void:
	var r := Land.rect()
	var q := PhysicsRayQueryParameters3D.new()
	q.collision_mask = Net.LAYER_WORLD
	var holes: Array[Vector2] = []
	var count := 0
	for z in range(int(r.position.y) + 1, int(r.end.y), 7):
		for x in range(int(r.position.x) + 1, int(r.end.x), 7):
			var h := Land.height(x, z)
			var road := Land.road_at(Land.road_s(Vector3(x, h, z))).origin
			if Vector2(road.x - x, road.z - z).length() > 205.0: # стены в 200 м от дороги, ступеньками
				continue
			q.from = Vector3(x, h + 0.9, z)
			q.to = Vector3(x, h - 0.3, z)
			count += 1
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				holes.append(Vector2(x, z))
	check("Под ногами везде твёрдо", count > 10000 and holes.is_empty(), "точек %d, дыр %d %s" % [count, holes.size(), holes.slice(0, 5)])



func _maps() -> void:
	var there := Maps.ALL.all(func(m: Dictionary) -> bool: return ResourceLoader.exists(m.scene))
	check("Карты в меню: дорога первой, обе сцены на месте", there and Maps.ALL[0].key == "road" and Maps.ALL[1].key == "polygon" and main.menu.here == 0)
	var early: Node = load("res://autoload/gfx.gd").new() # главная сцена создаётся до _ready автолоадов, цветокор уже тогда спрашивает про ultra
	check("Графика известна до запуска сцены", early.ultra == ProjectSettings.get_setting("graphics/ultra", false))
	early.free()
	check("Главная сцена — дорога", ProjectSettings.get_setting("application/run/main_scene") == Maps.ALL[0].scene)


func _start() -> void:
	check("Машина стоит в правой полосе на колёсах", absf(_side(bus.global_position) - RoadPilot.LANE) < 0.3 and bus.global_basis.y.y > 0.99 and absf(bus.speed) < 0.1,
			"%.2f м от оси, наклон %.3f" % [_side(bus.global_position), bus.global_basis.y.y])
	check("Игрок на земле рядом", me.is_on_floor() and me.global_position.distance_to(bus.global_position) < 5.0, "%.1f м" % me.global_position.distance_to(bus.global_position))
	var worst := 0.0
	var near := INF
	var n := 0
	for it: Node3D in main.get_node(^"Start").get_children():
		if it is FluidSource or it is PartSource:
			n += 1
			worst = maxf(worst, absf(it.global_position.y - Land.height(it.global_position.x, it.global_position.z)))
			near = minf(near, _side(it.global_position))
	check("Бочки и подставки стоят на земле", n == 8 and worst < 0.05, "%d шт., до %.0f мм" % [n, worst * 1000.0])
	var things := get_tree().get_nodes_in_group(&"items")
	var gap := 0.0
	var calm := true
	for it: PickupItem in things:
		var c := it.to_global(it.center_of_mass)
		var low: float = (it.global_transform * it.rest_box()).position.y - Land.height(c.x, c.z) # низ предмета над землёй
		gap = maxf(gap, absf(low))
		calm = calm and it.linear_velocity.length() < 0.05
		near = minf(near, _side(c))
	check("Канистры и двери лежат спокойно", things.size() == 6 and gap < 0.06 and calm, "%d шт., низ до %.2f м от земли" % [things.size(), gap])
	check("Проезду ничего не мешает", near > Land.ROAD_HALF + Land.SHOULDER, "ближайшее в %.1f м от оси" % near)
	var bald := things.all(func(i: Node3D) -> bool: return Land.lot(i.global_position.x, i.global_position.z) > 0.9)
	check("Склад на стоянке, где нет травы", bald)


func _sky() -> void:
	var clock := main.get_node_or_null(^"SkyClock") as SkyClock
	check("Часы комнаты появились", clock != null)
	if clock == null:
		return
	Mood.go(1.0, true)
	await _wait(0.1)
	check("Хозяин меняет время", is_equal_approx(clock.net_time, 1.0))
	# Чужая копия часов: владения нет, число приходит само
	clock.set_process(false)
	var other: SkyClock = load("res://game/sky_clock.tscn").instantiate()
	var old := other.get_node(^"FusionSharedReplicator")
	other.remove_child(old)
	old.free()
	var sync := Foreign.new()
	sync.name = &"FusionSharedReplicator"
	other.add_child(sync)
	add_child(other)
	await _wait(0.1)
	check("Пока ничего не пришло, время прежнее", is_equal_approx(Mood.time, 1.0))
	other.net_time = 2.0
	await _wait(0.1)
	check("Опоздавший сразу видит нужное время", is_equal_approx(Mood.time, 2.0), "%.2f" % Mood.time)
	other.net_time = 0.0
	await _wait(0.5)
	check("Дальше время меняется плавно", Mood.time < 1.95 and Mood.time > 1.0, "через полсекунды %.2f" % Mood.time)
	other.net_time = 5.0
	other.net_clear = 1.0
	await _wait(3.1)
	check("Ясность приходит из сети вместе со временем", Mood.time == 5.0 and Mood.clear == 1.0 and Mood.sunny() == 1.0, "%.2f, ясность %.2f" % [Mood.time, Mood.clear])
	other._known = false
	other.net_clear = 0.0
	await _wait(0.1)
	check("Опоздавший сразу видит нужную погоду", Mood.clear == 0.0, "%.2f" % Mood.clear)
	other.free()
	clock.set_process(true)
	Mood.go(5.0, true, 1.0)
	await _wait(0.1)
	check("Хозяин меняет ясность", clock.net_clear == 1.0 and clock.net_time == 5.0)
	var config: FusionReplicationConfig = load("res://game/sky_clock_sync.tres")
	check("Время и ясность идут по сети", config.find_property_index(^".:net_time") >= 0 and config.find_property_index(^".:net_clear") >= 0)
	await _clear_day()
	await _round()
	Mood.go(0.0, true)


## Круг суток: замкнут, идёт кратчайшим путём не дольше трёх секунд, без скачков.
func _round() -> void:
	Mood.go(6.0, true)
	check("Шесть — снова вечер", Mood.time == 0.0 and Mood.goal() == 0.0 and Mood.clock() == "16:30", Mood.clock())
	var bad := PackedStringArray()
	for from in 6:
		for to in 6:
			Mood.go(from, true)
			Mood.go(to)
			var gone := 0.0
			var jump := 0.0
			var turn := 0.0
			var ticks := 0
			var was := Mood.time
			var sky := main.get_node(^"Atmosphere") as Atmosphere
			var sun := sky.sun_dir()
			while Mood.time != Mood.goal() and ticks < 600:
				await get_tree().process_frame
				ticks += 1
				var by := absf(Mood.way(was, Mood.time))
				gone += by
				jump = maxf(jump, by)
				if sky.sun.visible:
					turn = maxf(turn, rad_to_deg(sun.angle_to(sky.sun_dir())))
				was = Mood.time
				sun = sky.sun_dir()
			var short := mini(absi(to - from), 6 - absi(to - from))
			if ticks > 3.1 * 120 or absf(gone - short) > 0.02 or jump > 0.02 or turn > 1.0:
				bad.append("%d→%d: %.1f с, путь %.2f, шаг %.3f, солнце до %.1f°" % [from, to, ticks / 120.0, gone, jump, turn])
	check("Любой переход — кратчайшим путём, до 3 с, солнце не прыгает", bad.is_empty(), "; ".join(bad))
	Mood.go(5.0, true)
	Mood.go(1.0)
	check("День → сумерки через вечер, ночь → день через рассвет", Mood.way(Mood.time, 1.0) == 2.0 and Mood.way(1.0, 5.0) == -2.0 and Mood.way(2.0, 5.0) == 3.0)
	var nights: Array[float] = []
	var days: Array[float] = []
	for t in 6:
		Mood.go(t, true)
		nights.append(Mood.night())
		days.append(Mood.day())
	check("night(): вечер 0, ночь 1, на рассвете горят фонари, утром и днём 0", nights[0] == 0.0 and nights[2] == 1.0 and nights[3] > 0.35 and nights[3] < 0.6 and nights[4] == 0.0 and nights[5] == 0.0, str(nights))
	check("day(): до рассвета 0, утром половина, днём 1", days == [0.0, 0.0, 0.0, 0.0, 0.5, 1.0], str(days))
	var even := true
	for i in 600:
		Mood.go(i * 0.01, true)
		var n := Mood.night()
		var d := Mood.day()
		Mood.go(i * 0.01 + 0.01, true)
		even = even and absf(Mood.night() - n) < 0.03 and absf(Mood.day() - d) < 0.03
	check("night() и day() без ступенек по всему кругу", even)
	for table: Dictionary in [Atmosphere.LOOK, Atmosphere.PHOTO]:
		check("В таблице вида по шесть столбцов", Atmosphere.LOOK.has_all(table.keys()) and table.values().all(func(row: Array) -> bool: return row.size() == 6))


## Ясный день лежит поверх круга времени: при нуле таблица прежняя, вдали от дня его нет, всё без ступенек.
func _clear_day() -> void:
	var sky := main.get_node(^"Atmosphere") as Atmosphere
	check("Ясный день: по числу на каждый ключ таблицы", Atmosphere.CLEAR.keys() == Atmosphere.LOOK.keys())
	var same := true
	for t in 6:
		Mood.go(t, true)
		same = same and Mood.sunny() == 0.0 and Mood.bright() == Mood.day() and sky.sky.get_shader_parameter(&"clear") == 0.0 and not sky._sharp
		for key: StringName in Atmosphere.LOOK:
			same = same and sky.look(key) == Atmosphere.LOOK[key][t]
	check("Без ясности все шесть времён прежние", same)
	var away := true
	for t: float in [0.0, 1.0, 2.0, 3.0, 4.0]:
		Mood.go(t, true, 1.0)
		away = away and Mood.sunny() == 0.0 and sky.look(&"sun_energy") == Atmosphere.LOOK.sun_energy[int(t)]
	Mood.go(3.5, true, 1.0)
	away = away and Mood.sunny() == 0.0
	check("Вдали от дня ясность ничего не весит", away)
	Mood.go(5.0, true, 1.0)
	var full := Atmosphere.CLEAR.keys().all(func(key: StringName) -> bool: return sky.look(key).is_equal_approx(Atmosphere.CLEAR[key]) if Atmosphere.CLEAR[key] is Vector3 else is_equal_approx(sky.look(key), Atmosphere.CLEAR[key]))
	var high := rad_to_deg(asin(sky.sun_dir().y))
	check("В полдень таблица ясная, тени чёткие, солнце невысоко", full and sky._sharp == Gfx.ultra and high > 20.0 and high < 28.0, "%.0f°" % high)
	check("Блика солнца на дороге нет", sky.sun.light_specular == 0.0)
	var jump := 0.0
	for i in 201: # от утра до вечера
		Mood.go(4.0 + i * 0.01, true, 1.0)
		var was := Mood.sunny()
		Mood.go(4.01 + i * 0.01, true, 1.0)
		jump = maxf(jump, absf(Mood.sunny() - was))
	check("По кругу времени ясность без ступенек", jump < 0.02, "до %.3f" % jump)
	var slow := PackedStringArray()
	for way: Array in [[5.0, 0.0, 5.0, 1.0], [5.0, 1.0, 5.0, 0.0], [0.0, 0.0, 5.0, 1.0], [5.0, 1.0, 0.0, 0.0], [2.0, 0.0, 5.0, 1.0], [5.0, 1.0, 2.0, 0.0]]:
		Mood.go(way[0], true, way[1])
		Mood.go(way[2], false, way[3])
		var ticks := 0
		var step := 0.0
		while (Mood.time != Mood.goal() or Mood.clear != Mood.clear_goal()) and ticks < 600:
			var was := Mood.sunny()
			await get_tree().process_frame
			ticks += 1
			step = maxf(step, absf(Mood.sunny() - was))
		if ticks > 3.1 * 120 or step > 0.03:
			slow.append("%s: %.1f с, шаг %.3f" % [way, ticks / 120.0, step])
	check("Ясность приходит и уходит плавно, до 3 с", slow.is_empty(), "; ".join(slow))
	Mood.go(5.0, true, 1.0)
	sky.grade.blend(sky.grade.values, MoodGrade.preset("Как на кадрах"), 1.0)
	check("«Как на кадрах» ясный день не ломает", is_equal_approx(sky.look(&"sun_energy"), Atmosphere.CLEAR.sun_energy))
	sky.grade.blend(sky.grade.values, MoodGrade.defaults(), 1.0)
	Mood.go(0.0, true)
	check("Вечером тени снова прежние", not sky._sharp and Mood.clear == 0.0)


func _panel() -> void:
	var sky := main.get_node(^"Atmosphere") as Atmosphere
	var yaw := me.net_yaw
	_tap(KEY_F1)
	await _wait(0.1)
	check("F1 открывает панель и отпускает мышь", sky.is_panel_open() and not me._mouse_grabbed)
	await _time_buttons(sky._panel)
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(200, 50)
	Input.parse_input_event(move)
	_tap(KEY_C)
	Input.flush_buffered_events()
	await _wait(0.1)
	check("Пока она открыта, взгляд и действия стоят", is_equal_approx(me.net_yaw, yaw) and not me.net_crouch and not me._mouse_grabbed)
	_tap(KEY_F1)
	await _wait(0.1)
	check("F1 закрывает и возвращает мышь", not sky.is_panel_open() and me._mouse_grabbed)
	var keys: String = main.get_node(^"HUD").keys_label.text
	check("F1 подписана", "F1" in keys, keys)
	check("Сохранённые ручки в пробе сцены не читаются", sky.owner != get_tree().current_scene and sky.grade.values == MoodGrade.defaults())


func _time_buttons(panel: MoodPanel) -> void:
	var names := panel._times.map(func(b: Button) -> String: return b.text)
	check("Пять кнопок времени и «Ясно»", names == ["Рассвет", "Утро", "День", "Ясно", "Вечер", "Ночь"], ", ".join(names))
	var shown := PackedStringArray()
	var ok := true
	for i in 6:
		var b: Button = panel._times[i]
		Mood.go(1.0, true)
		ok = ok and panel._times.all(func(x: Button) -> bool: return not x.button_pressed) # в сумерках не горит ни одна
		b.button_pressed = true
		b.pressed.emit()
		ok = ok and is_equal_approx(Mood.goal(), MoodPanel.TIMES[i]) and Mood.clear_goal() == float(i == MoodPanel.CLEAR) and not b.button_pressed # ещё не дошли
		Mood.go(Mood.goal(), true, Mood.clear_goal())
		ok = ok and b.button_pressed and panel._times.filter(func(x: Button) -> bool: return x.button_pressed).size() == 1
		ok = ok and is_equal_approx(panel._time.value, [0.0, 1.0, 2.0, 2.0, 3.0, 5.0][i])
		shown.append(panel._time_text.text)
	check("Кнопка ведёт к своему времени и горит, когда дошли", ok, ", ".join(shown))
	check("Время часами", shown == PackedStringArray(["07:20", "09:00", "12:30", "12:30", "16:30", "23:00"]))
	for i in 6: # с ясного дня любая другая кнопка возвращает пасмурную погоду
		Mood.go(5.0, true, 1.0)
		panel._times[i].pressed.emit()
		ok = ok and Mood.clear_goal() == float(i == MoodPanel.CLEAR)
	check("Другая кнопка снимает ясность", ok)
	Mood.go(5.0, true, 1.0)
	panel._time.value = 2.5
	ok = Mood.clear == 1.0 and Mood.sunny() > 0.4 and Mood.sunny() < 0.6
	panel._time.value = 2.0
	check("Ползунок времени погоду не меняет", ok and Mood.sunny() == 1.0 and panel._times[MoodPanel.CLEAR].button_pressed)
	panel._time.value = 4.0
	check("На ползунке между вечером и ночью — сумерки", is_equal_approx(Mood.time, 1.0) and panel._time_text.text == "17:30", panel._time_text.text)
	var frame := panel.get_child(0) as Control
	check("Панель не шире положенного", frame.size.x <= MoodPanel.WIDTH + 0.5, "%.0f" % frame.size.x)
	Mood.go(0.0, true)
	await _wait(0.05)


func _walk() -> void:
	var bad := PackedStringArray()
	var spots: Array[Vector2] = [Vector2(75, 0), Vector2(400, 4.2), Vector2(300, 8), Vector2(700, -60), Vector2(1200, -150), Vector2(1440, 3), Vector2(2010, 30),
			Vector2(2100, -120), Vector2(2800, 190), Vector2(3000, -190), Vector2(3600, 5), Vector2(3700, 14), Vector2(4200, 40), Vector2(4250, -100)]
	for p in spots:
		me.global_position = _at(p.x, p.y, 0.3)
		me.velocity = Vector3.ZERO
		await _wait(0.4)
		var from := me.global_position
		var ok := me.is_on_floor() and absf(from.y - _floor(from)) < 0.1
		Input.action_press(&"move_forward")
		await _wait(0.8)
		Input.action_release(&"move_forward")
		await _wait(0.1)
		var to := me.global_position
		if not (ok and me.is_on_floor() and absf(to.y - _floor(to)) < 0.1):
			bad.append("s=%.0f x=%.0f" % [p.x, p.y])
	check("Пешком: стоит и идёт по дороге, полю, лесу и городу", bad.is_empty(), "мест %d %s" % [spots.size(), ", ".join(bad)])


## Верх земли или полотна под точкой.
func _floor(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.DOWN * 3.0, Net.LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit else -INF


## Тело игрока, проведённое сквозь предмет, должно упереться.
func _solid() -> void:
	var trees: Array = JSON.parse_string(FileAccess.get_file_as_string("res://trees/data/forest.json")).near
	var data := FileAccess.get_file_as_bytes("res://trees/data/forest.bin").to_float32_array()
	var through := 0
	var tried := 0
	for i in range(0, trees.size(), 97):
		var o := int(trees[i][0]) * 16
		var p := Vector3(data[o + 3], data[o + 7], data[o + 11])
		tried += 1
		if not (_stops(p + Vector3(-2, 0, 0), p + Vector3(2, 0, 0)) or _stops(p + Vector3(0, 0, -2), p + Vector3(0, 0, 2))): # рядом бывает второе дерево
			through += 1
	check("Сквозь деревья не пройти", through == 0, "проверено %d, пропустили %d" % [tried, through])
	var poles := Props.poles()
	through = poles.filter(func(t: Transform3D) -> bool: return not _stops(t.origin - t.basis.z * 2.0, t.origin + t.basis.z * 2.0)).size()
	check("Сквозь столбы линии не пройти", through == 0, "столбов %d, пропустили %d" % [poles.size(), through])
	check("Сквозь фонарь не пройти", _stops(_at(Props.LAMPS[0] - 2.0, Props.LAMP_X), _at(Props.LAMPS[0] + 2.0, Props.LAMP_X)))
	check("Сквозь отбойник не пройти", _stops(_at(1200.0, 4.0), _at(1200.0, 6.5)))
	check("Сквозь ограду спуска не пройти", _stops(_at(2300.0, 4.0), _at(2300.0, 7.5)))
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://town/data/plan.json"))
	var houses := 0
	through = 0
	for b: Array in plan.boxes:
		if minf(b[3], b[5]) < 5.0 or b[4] < 4.0:
			continue
		houses += 1
		var out := Basis(Vector3.UP, deg_to_rad(b[6])) * Vector3(b[3] * 0.5 + 2.0, 0, 0)
		var mid := Vector3(b[0], b[1] - b[4] * 0.5 + 1.0, b[2])
		if not _stops(mid + out, mid):
			through += 1
	check("Сквозь дома не пройти", houses > 0 and through == 0, "стен %d" % houses)
	through = 0
	for s: float in [100.0, 1000.0, 2000.0, 3000.0, 4200.0]:
		for side: float in [-1.0, 1.0]:
			if not _stops(_at(s, side * 150.0, 8.0), _at(s, side * 260.0, 8.0)):
				through += 1
	check("За край карты не уйти", through == 0, "пропустили %d" % through)


func _stops(from: Vector3, to: Vector3) -> bool:
	return me.test_move(Transform3D(Basis(), from + Vector3.UP * 0.6), to - from)


## Озеро и «под землёй»: возвращает игрока, предмет и машину.
func _lost() -> void:
	var lake := Vector3.ZERO
	for x in range(8, 190, 2):
		var p := Land.road_at(1200.0) * Vector3(x, 0, 0)
		if Land.height(p.x, p.z) < -2.5:
			lake = Vector3(p.x, Land.height(p.x, p.z) + 0.5, p.z)
			break
	check("В озере есть глубокое место", lake != Vector3.ZERO, str(lake))
	me.global_position = lake
	await _wait(0.5)
	check("Утонувший игрок снова на берегу", me.global_position.y > 0.0 and me.is_on_floor(), "высота %.2f" % me.global_position.y)
	me.global_position = _at(500.0, 20.0) + Vector3.DOWN * 8.0
	await _wait(0.5)
	check("Из-под земли тоже", me.global_position.y > Land.height(me.global_position.x, me.global_position.z) - 0.1 and me.is_on_floor())
	var things := get_tree().get_nodes_in_group(&"items")
	things[0].global_position = lake
	things[-1].global_position = _at(500.0, 30.0) + Vector3.DOWN * 20.0
	await _wait(2.0)
	for it: PickupItem in [things[0], things[-1]]:
		var c := it.to_global(it.center_of_mass)
		check("Не потерялось: %s" % it.display_name, c.y > Land.height(c.x, c.z) - 0.05 and c.y > 0.0, "высота %.2f" % c.y)
	bus.place(Transform3D(Basis(), lake))
	await _wait(3.0)
	check("Машина из озера вернулась на дорогу", absf(absf(_side(bus.global_position)) - RoadPilot.LANE) < 0.3 and bus.global_position.y > 1.0, "%.2f м от оси" % _side(bus.global_position))


func _respawn() -> void:
	for back: bool in [false, true]:
		var t := Land.road_at(900.0) * Transform3D(Basis(Vector3.UP, PI if back else 0.0), Vector3(-40.0, 0, 0))
		t.origin.y = Land.height(t.origin.x, t.origin.z) + 1.0
		t.basis = t.basis * Basis(Vector3.BACK, PI * 0.5) # лежит на боку в лесу
		bus.place(t)
		await _wait(0.3)
		bus.perform_driver(&"respawn")
		await _wait(1.5)
		var side := _side(bus.global_position)
		var ahead := -bus.frame().basis.z.dot(Land.road_at(Land.road_s(bus.global_position)).basis.z * -1.0) # +1 — назад по дороге
		check("T ставит на полотно, на свою полосу%s" % (" встречного хода" if back else ""), absf(side - (-RoadPilot.LANE if back else RoadPilot.LANE)) < 0.35 and bus.global_basis.y.y > 0.98 and (ahead > 0.9) != back,
				"%.2f м от оси, s=%.0f" % [side, Land.road_s(bus.global_position)])


func _drive() -> void:
	me.request_seat(bus, 0)
	bus.net_doors |= 1
	me.request_seat(bus, 0)
	await _wait(0.5)
	check("Сел за руль", me.net_seat == 0)
	bus.engine_on = true
	var pilot := RoadPilot.new()
	for s: float in [100.0, 900.0, 1380.0, 1900.0, 2150.0, 3400.0, 4150.0]:
		RoadPilot.put(bus, s, 50.0)
		var aside := 0.0
		var tilt := 0.0
		var slow := INF
		var ride := 5.0
		for i in roundi(ride * 120.0):
			pilot.drive(bus, 1.0 / 120.0)
			await get_tree().physics_frame
			if i > 60:
				aside = maxf(aside, absf(_side(bus.global_position) - RoadPilot.LANE))
				tilt = maxf(tilt, rad_to_deg(bus.global_basis.y.angle_to(Vector3.UP)))
				slow = minf(slow, bus.speed * 3.6)
		var gone := Land.road_s(bus.global_position) - s
		check("Едет по полосе от %.0f м" % s, aside < 1.0 and tilt < 14.0 and slow > 20.0 and gone > 40.0, "прошла %.0f м, вбок до %.2f м, наклон до %.1f°, не медленнее %.0f км/ч" % [gone, aside, tilt, slow])


## Отбойник не край карты: удар передком об него бьёт радиатор.
func _rail() -> void:
	bus.motor = EngineState.new()
	bus.override_input = Vector3.ZERO
	var at := Land.road_at(1200.0) * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(-2.0, 0.45, 0)) # носом к озеру
	bus.place(at)
	bus.gear = 0
	bus.linear_velocity = -at.basis.z * 40.0 / 3.6
	for i in 4:
		bus.omega[i] = 40.0 / 3.6 / bus.wheel_radius
	var hit := 0.0 # скорость перед самым ударом
	for i in 120:
		if bus.motor.radiator == 1.0:
			hit = bus.speed * 3.6
		await get_tree().physics_frame
	check("Удар передком об отбойник бьёт радиатор", hit > 30.0 and bus.motor.radiator < 1.0 and _side(bus.global_position) < 5.0, "%.0f км/ч, радиатор %.2f, %.1f м от оси" % [hit, bus.motor.radiator, _side(bus.global_position)])


## Репликатор чужого объекта: не владелец.
class Foreign extends "res://game/local_sync.gd":
	func has_authority() -> bool:
		return false
