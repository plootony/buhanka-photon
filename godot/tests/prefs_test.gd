extends "res://tests/base_test.gd"
## Настройки: клавиши (обмен, сброс, подписи), сохранение в отдельный файл, битый файл, ручки графики и звука.

const ROUNDS := 4000 ## Случайных назначений подряд

var _path := OS.get_temp_dir().path_join("d2l_prefs_test_%d.cfg" % OS.get_process_id())


func _run() -> void:
	_keys()
	await _held()
	_random()
	_values()
	_file()
	_broken()
	DirAccess.remove_absolute(_path)
	Prefs._path = "" # дальше снова не пишем
	if Gfx.ultra:
		await _world()


func _press_of(code: int) -> InputEvent:
	if code < 0:
		var b := InputEventMouseButton.new()
		b.button_index = -code as MouseButton
		return b
	var k := InputEventKey.new()
	k.physical_keycode = code as Key
	return k


func _keys() -> void:
	var listed: Array[StringName] = []
	for g in Keys.GROUPS:
		for a: Array in g.actions:
			listed.append(a[0])
	check("Все действия есть на экране, каждое один раз", listed.size() == Keys.DEFAULTS.size() and Keys.DEFAULTS.keys().all(func(a: StringName) -> bool: return a in listed))
	check("По умолчанию клавиши не сталкиваются", _clash() == "" and Keys.is_default(), _clash())
	check("Подписи", [&"jump", &"hands", &"sprint", &"use", &"turn_left", &"grade"].map(Keys.text) == ["Пробел", "ЛКМ", "Shift", "F", ",", "F1"])
	check("Esc и колесо не годятся", not Keys.fits(_press_of(KEY_ESCAPE)) and not Keys.fits(_press_of(-MOUSE_BUTTON_WHEEL_UP)) and not Keys.fits(_press_of(-MOUSE_BUTTON_WHEEL_RIGHT))
			and not Keys.fits(InputEventMouseMotion.new()) and Keys.rebind(&"use", _press_of(KEY_ESCAPE)) == &"" and Keys.is_default())
	check("Клавиши, Shift и кнопки мыши годятся", [KEY_J, KEY_CTRL, KEY_ALT, -MOUSE_BUTTON_RIGHT, -MOUSE_BUTTON_XBUTTON1].all(func(c: int) -> bool: return Keys.fits(_press_of(c))))

	var told := [0]
	var count := func() -> void: told[0] += 1
	Keys.changed.connect(count)
	check("Свободная клавиша", Keys.rebind(&"use", _press_of(-MOUSE_BUTTON_XBUTTON1)) == &"" and Keys.text(&"use") == "Мышь 4" and told[0] == 1)
	check("Старая клавиша больше не действует", not InputMap.action_has_event(&"use", _press_of(KEY_F)) and InputMap.action_has_event(&"use", _press_of(-MOUSE_BUTTON_XBUTTON1)))
	Keys.changed.disconnect(count)
	Keys.reset()
	check("Занятая: обмен", Keys.rebind(&"use", _press_of(KEY_R)) == &"extra" and Keys.text(&"use") == "R" and Keys.text(&"extra") == "F")
	Keys.reset()
	check("Пешком и за рулём одна клавиша", Keys.rebind(&"crouch", _press_of(KEY_E)) == &"" and Keys.text(&"gear_up") == "E")
	Keys.reset()
	# Shift занят и пешком, и за рулём: вид уходит на него, обоим достаётся V
	check("Обмен сразу с двумя", Keys.rebind(&"view", _press_of(KEY_SHIFT)) == &"sprint" and Keys.text(&"sprint") == "V" and Keys.text(&"boost") == "V" and _clash() == "")
	Keys.reset()
	# Бег берёт V, вид — Shift, но Shift за рулём уже у полного газа: тот тоже переходит на V
	check("Обмен задел третье действие", Keys.rebind(&"sprint", _press_of(KEY_V)) == &"view" and Keys.text(&"view") == "Shift" and Keys.text(&"boost") == "V" and _clash() == "")
	Keys.reset()
	check("Сброс", Keys.is_default() and Keys.text(&"boost") == "Shift")


## Клавишу сменили, пока её держат: действие не залипает.
func _held() -> void:
	_key(KEY_W, true)
	await _ticks(2)
	var before := Input.is_action_pressed(&"throttle")
	Keys.rebind(&"throttle", _press_of(KEY_I))
	await _ticks(2)
	check("Назначили при нажатой: старое отпущено", before and not Input.is_action_pressed(&"throttle") and Input.is_action_pressed(&"move_forward"))
	_key(KEY_W, false)
	_key(KEY_I, true)
	await _ticks(2)
	check("Новая клавиша действует", Input.is_action_pressed(&"throttle") and not Input.is_action_pressed(&"move_forward"))
	_key(KEY_I, false)
	await _ticks(2)
	check("И отпускается", not Input.is_action_pressed(&"throttle"))
	Keys.reset()


func _random() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var actions := Keys.DEFAULTS.keys()
	# Клавиш мало, столкновения почти каждый раз
	var pool := Keys.DEFAULTS.values() + [KEY_J, KEY_ALT, -MOUSE_BUTTON_RIGHT]
	var bad := ""
	for i in ROUNDS:
		var a: StringName = actions[rng.randi() % actions.size()]
		var code: int = pool[rng.randi() % pool.size()]
		Keys.rebind(a, _press_of(code))
		if bad == "" and (_clash() != "" or not InputMap.action_has_event(a, _press_of(code))):
			bad = "шаг %d, %s: %s" % [i, a, _clash()]
	check("Случайные назначения (%d): у всех одна клавиша, совпадений нет" % ROUNDS, bad == "", bad)
	Keys.reset()


## Первое столкновение или действие без клавиши. Смотрим в InputMap: играет она.
func _clash() -> String:
	var at := {}
	for a: StringName in Keys.DEFAULTS:
		var events := InputMap.action_get_events(a)
		if events.size() != 1:
			return "%s: клавиш %d" % [a, events.size()]
		var where: int = Keys.WHERE.get(a, 7)
		for bit: int in [Keys.FOOT, Keys.WHEEL, Keys.FLY]:
			if where & bit:
				var id := "%d %s" % [bit, events[0].as_text()]
				if at.has(id):
					return "%s и %s: %s" % [a, at[id], events[0].as_text()]
				at[id] = a
	return ""


func _values() -> void:
	for page: StringName in Prefs.PAGES:
		for key in Prefs.rows(page):
			var a := Prefs.about(key)
			var full: bool = a.has_all([&"group", &"title", &"hint", &"kind", &"default"]) and Prefs.value(key) == a.default
			check("Ручка «%s» описана, стоит по умолчанию" % a.title, full and (Gfx.ultra or not a.ultra))
	var got: Array[StringName] = []
	var hear := func(key: StringName) -> void: got.append(key)
	Prefs.changed.connect(hear)
	Prefs.put(&"volume", 50.0)
	var half := AudioServer.get_bus_volume_linear(0)
	Prefs.put(&"volume", 0)
	check("Громкость: половина тише, ноль — тишина, P отдельно", half > 0.1 and half < 0.5 and AudioServer.get_bus_volume_linear(0) == 0.0 and not AudioServer.is_bus_mute(0), "%.2f" % half)
	Prefs.put(&"volume", 100)
	check("Громкость вернулась", is_equal_approx(AudioServer.get_bus_volume_linear(0), 1.0))
	Prefs.put(&"max_fps", 0)
	check("Предел кадров", Engine.max_fps == 30)
	Prefs.put(&"scale", 73.0)
	check("Разрешение: ступенями и сразу", is_equal_approx(get_tree().root.scaling_3d_scale, 0.75))
	Prefs.put(&"fov", 500)
	check("Лишнее обрезано", Prefs.value(&"fov") == 90.0)
	Prefs.put(&"fov", "много")
	Prefs.put(&"shadows", 9)
	Prefs.put(&"mouse_flip", 1)
	check("Чужое не принято", Prefs.value(&"fov") == 90.0 and Prefs.value(&"shadows") == 1 and Prefs.value(&"mouse_flip") == false)
	Prefs.put(&"fov", 90)
	check("Сигнал — только на перемену", got == Array([&"volume", &"volume", &"volume", &"max_fps", &"scale", &"fov"], TYPE_STRING_NAME, &"", null), str(got))
	Prefs.changed.disconnect(hear)
	Prefs.reset(&"graphics")
	check("Сброс страницы", Prefs.value(&"fov") == 70.0 and Engine.max_fps == (0 if Gfx.ultra else 60) and get_tree().root.scaling_3d_scale == 1.0)
	Prefs.note(&"nick", "Боб")
	check("Без restore() на диск не пишем", Prefs._path == "" and Prefs._later.is_stopped())


func _file() -> void:
	Prefs.restore(_path) # файла ещё нет
	check("Нет файла — умолчания", Prefs.value(&"mouse_speed") == 1.0 and Keys.is_default() and Prefs.noted(&"nick", "—") == "—")
	Prefs.put(&"mouse_speed", 1.5)
	Prefs.put(&"mouse_flip", true)
	Prefs.put(&"shadows", 2)
	Prefs.note(&"nick", "Боб")
	Keys.rebind(&"use", _press_of(KEY_R))
	Keys.rebind(&"hands", _press_of(-MOUSE_BUTTON_RIGHT))
	check("Пишет не сразу", not FileAccess.file_exists(_path) and not Prefs._later.is_stopped())
	Prefs._flush()
	var f := ConfigFile.new()
	check("Записано, клавиши — только отличия", f.load(_path) == OK and f.get_section_keys("keys").size() == 3 and not FileAccess.file_exists(_path + ".new"))
	Prefs.reset(&"controls")
	Prefs.note(&"nick", "")
	Keys.reset()
	Prefs._later.stop() # эту запись отбрасываем: читаем прежний файл
	Prefs.restore(_path)
	check("Прочитано", Prefs.value(&"mouse_speed") == 1.5 and Prefs.value(&"mouse_flip") == true and Prefs.value(&"shadows") == (2 if Gfx.ultra else 1) and Prefs.noted(&"nick", "") == "Боб"
			and Keys.text(&"use") == "R" and Keys.text(&"extra") == "F" and Keys.text(&"hands") == "ПКМ" and _clash() == "")
	check("Слово другого вида не берём", Prefs.noted(&"nick", 3) == 3)


func _broken() -> void:
	for text: String in ["[prefs\nfov=???", "", "[prefs]\nfov=nan\nmouse_speed=\"ой\"\nshadows=2.5\nwindow=-1\nmouse_flip=[1]\nчужая=1\n[keys]\nuse=\"F\"\nполёт=70\ndrop=4194305\nhands=-4\nextra=0\n",
			"[keys]\nuse=71\ndrop=71\n"]:
		var file := FileAccess.open(_path, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		Prefs.restore(_path)
		check("Битый файл — умолчания", Prefs.value(&"fov") == 70.0 and Prefs.value(&"mouse_speed") == 1.0 and Prefs.value(&"shadows") == 1 and Prefs.value(&"window") == 0
				and Prefs.value(&"mouse_flip") == false and Keys.is_default() and _clash() == "", text.left(12).c_escape())


## Ручки ultra доходят до мира и возвращают его ровно к прежнему.
func _world() -> void:
	var parts: Array[Node] = []
	for file: String in ["mood/atmosphere", "surface/surface", "trees/trees", "cover/cover"]:
		parts.append(load("res://%s.tscn" % file).instantiate())
		add_child(parts[-1])
	var sky := parts[0] as Atmosphere
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_transform = Land.road_at(1130.0).translated(Vector3(0, 3, 0)) # у озера, впереди лужи
	camera.current = true
	await _settle()
	var usual := _look(parts)
	check("По умолчанию как в Gfx.ULTRA", sky.sun.directional_shadow_max_distance == Gfx.SHADOWS[1].far and usual.lake > 0.9 and usual.puddles > 0.9 and usual.grass == 140.0, str(usual))
	for key: StringName in [&"shadows", &"water", &"grass", &"forest"]:
		var seen := [usual]
		for v in Prefs.about(key).options.size():
			Prefs.put(key, v)
			await _settle()
			var now := _look(parts)
			if v != Prefs.about(key).default:
				check("«%s» — %s: мир другой" % [Prefs.about(key).title, Prefs.about(key).options[v]], now not in seen, str(now))
				seen.append(now)
		Prefs.reset(&"graphics")
		await _settle()
		check("«%s»: вернулось как было" % Prefs.about(key).title, _look(parts) == usual)
	Mood.go(Mood.DAY, true, 1.0)
	var sunny := sky.sun.directional_shadow_max_distance
	Prefs.put(&"shadows", 0)
	check("Тени ясного дня тоже слушаются ручки", sunny == Gfx.SHADOWS[1].far and sky.sun.directional_shadow_max_distance == Gfx.SHADOWS[0].far, "%.0f м" % sky.sun.directional_shadow_max_distance)
	Prefs.reset(&"graphics")
	Mood.go(Mood.START, true)
	for p in parts:
		p.queue_free()
	camera.queue_free()


func _settle() -> void:
	for i in 60: # зеркало луж загорается плавно
		await get_tree().process_frame


func _look(parts: Array[Node]) -> Dictionary:
	var trees := [] # рубежи подробностей: модели отбирает Picker
	var shades := 0.0
	for n: Array in parts[2]._nodes:
		if n[1] == 3:
			shades += n[0].visibility_range_end
	for k: Picker.Kind in parts[2]._picker._kinds:
		trees.append([k.from, k.to])
	return {sun = parts[0].sun.directional_shadow_max_distance, lake = parts[1]._lake_mirror.strength, puddles = parts[1]._road_mirror.strength, mirror = parts[1]._lake_mirror.share,
			trees = trees, shades = shades, grass = parts[3]._grass.reach, bushes = parts[3].get_children().filter(func(n: Node) -> bool: return n is Scatter).map(func(s: Scatter) -> float: return s.share)}
