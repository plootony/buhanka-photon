extends "res://tests/base_test.gd"
## Проверки меню: страницы, Esc, пауза, ввод при открытом меню, смена клавиш, угол обзора и мышь, выход в меню и вход заново.
## Всё — настоящими нажатиями и щелчками. Настройки игрока не читаются и не пишутся. Сеть проверяют руками: тесты к Photon не ходят.
##   godot --headless --fixed-fps 120 --path godot tests/menu_test.tscn

var main: Node3D
var menu: GameMenu
var bus: Bukhanka
var me: NetPlayer


func _run() -> void:
	# Игра стоит рядом с тестом текущей сценой: выход в меню меняет её, а тест остаётся
	main = load("res://game/polygon.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _ticks(5)
	menu = main.menu
	await _pages()
	await _cancel_quality()
	await _keys()
	await _play()
	await _pause()
	await _online_pause()
	await _view()
	await _leave()
	check("Настройки не читались и не писались", Prefs._path == "")


func _find(text: String) -> Control:
	for c: Control in menu.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Label or c is Button) and c.text == text:
			return c
	return null


func _mouse(button: MouseButton, at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = get_tree().root.get_final_transform() * at
	move.global_position = move.position
	Input.parse_input_event(move)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = move.position
		ev.global_position = move.position
		ev.button_index = button
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await _ticks(3)


func _click(text: String) -> void:
	var c := _find(text)
	if c == null:
		check("На экране есть «%s»" % text, false)
		return
	await _mouse(MOUSE_BUTTON_LEFT, c.get_global_rect().get_center())


func _press(key: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	for down: bool in [true, false]:
		ev = ev.duplicate()
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	await _ticks(3)


func _pages() -> void:
	check("Запуск: главная страница, игры ещё нет", menu.visible and menu._page == &"main" and not menu.playing and get_tree().get_nodes_in_group(&"players").is_empty())
	check("Машина для вида стоит на месте", main._shown != null and Mood.car == main._shown)
	await _press(KEY_ESCAPE)
	check("Esc на главной ничего не делает", menu.visible and menu._page == &"main")
	await _press(KEY_DOWN)
	await _press(KEY_ENTER)
	check("Стрелкой и Enter: играть одному", menu._page == &"alone" and menu._rows.keys() == [&"map", &"look", &"bot"], str(menu._rows.keys()))
	var was: Array[int] = main._shown.net_looks.duplicate()
	await _press(KEY_UP)
	await _press(KEY_UP)
	await _press(KEY_RIGHT)
	await _press(KEY_RIGHT)
	check("Состояние машины меняется сразу и на виду", menu._rows[&"look"].value == LookRoll.Mode.PERFECT and main._shown.net_looks != was)
	await _press(KEY_ESCAPE)
	check("Esc — шаг назад", menu._page == &"main")
	await _click("Играть по сети")
	var nick := (menu._rows[&"nick"] as MenuRow).edit_box()
	check("По сети: ник, комната, карта, состояние, бот", menu._rows.keys() == [&"nick", &"room", &"map", &"look", &"bot"] and _find("Подключиться") != null)
	await _mouse(MOUSE_BUTTON_LEFT, nick.get_global_rect().get_center())
	_tap(KEY_P, "п".unicode_at(0))
	await _ticks(2)
	check("Ник вводится и запоминается", nick.text == "п" and Prefs.noted(&"nick", "") == "п" and menu._rows[&"look"].value == LookRoll.Mode.PERFECT)
	await _press(KEY_ESCAPE)
	await _click("Настройки")
	for page: StringName in Prefs.PAGES:
		await _click(Prefs.PAGES[page])
		check("Вкладка «%s»: все её ручки" % Prefs.PAGES[page], Prefs.rows(page).all(func(k: StringName) -> bool: return menu._rows.has(k)))


## Качество без ответа на вопрос не меняется.
func _cancel_quality() -> void:
	await _click("Графика")
	menu._rows[&"quality"].grab_focus()
	await _press(KEY_RIGHT)
	check("Смена качества сперва спрашивает", _find("Игра перезапустится") != null and not menu._rows[&"quality"].visible)
	await _press(KEY_ESCAPE)
	check("Esc — оставить качество", menu._page == &"settings" and menu._rows[&"quality"].visible and menu._rows[&"quality"].value == int(Gfx.ultra))


func _keys() -> void:
	await _click("Управление")
	var use: MenuRow = menu._rows[&"use"]
	menu._scroll.ensure_control_visible(use)
	await _ticks(2)
	await _click("Открыть, взять, сделать")
	check("Ждёт клавишу", menu._waiting == use and use.value == "Нажмите клавишу…")
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, Vector2(1000, 300))
	check("Колесо не принимается", menu._waiting == use and Keys.is_default())
	await _press(KEY_ESCAPE)
	check("Esc — отмена", menu._waiting == null and menu._page == &"settings" and Keys.is_default() and use.value == "F")
	use.grab_focus()
	await _press(KEY_ENTER)
	await _press(KEY_G)
	check("Клавиши поменялись, и это сказано словами", Keys.text(&"use") == "G" and Keys.text(&"drop") == "F" and use.value == "G" and menu._rows[&"drop"].value == "F"
			and menu._hint.text == "G теперь «Открыть, взять, сделать», а «Положить, бросить» — на F.", menu._hint.text)
	var hands: MenuRow = menu._rows[&"hands"]
	hands.grab_focus()
	await _press(KEY_ENTER)
	await _mouse(MOUSE_BUTTON_RIGHT, Vector2(1000, 300))
	check("Кнопка мыши годится", Keys.text(&"hands") == "ПКМ" and hands.value == "ПКМ", hands.value)
	menu._rows[&"crouch"].grab_focus()
	await _press(KEY_ENTER)
	await _press(KEY_J)
	await _press(KEY_ESCAPE)


func _play() -> void:
	await _click("Играть одному")
	await _click("Начать")
	await _ticks(30)
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer
	var hud: Node = main.get_node(^"HUD")
	check("Игра началась: одна машина, мышь у игрока", me != null and get_tree().get_nodes_in_group(&"vehicles").size() == 1 and Net.offline and not menu.visible and me._mouse_grabbed)
	check("Подсказка показывает новую клавишу", "J присесть" in hud.keys_label.text, hud.keys_label.text)
	await _press(KEY_C)
	var old := me.net_crouch
	await _press(KEY_J)
	check("Старая клавиша молчит, новая работает", not old and me.net_crouch)
	await _press(KEY_J)


func _pause() -> void:
	_key(KEY_W, true)
	await _ticks(30)
	await _press(KEY_ESCAPE)
	var at := me.global_position
	check("Esc: пауза, мышь свободна", menu.visible and menu._page == &"pause" and get_tree().paused and not me._mouse_grabbed)
	await _ticks(30)
	check("Одному мир замер", me.global_position == at)
	_key(KEY_W, false)
	await _press(KEY_ESCAPE)
	check("Esc снова: игра идёт, мышь у игрока", not menu.visible and not get_tree().paused and me._mouse_grabbed)
	await _press(KEY_ESCAPE)
	await _click("Настройки")
	await _press(KEY_ESCAPE)
	check("Из настроек Esc возвращает в паузу", menu.visible and menu._page == &"pause" and get_tree().paused)
	await _click("Продолжить")
	check("Щелчок «Продолжить» ничего в игре не сделал", not menu.visible and not get_tree().paused and not me._hold.is_busy() and me.net_held == null)


## По сети дерево не замирает: то же самое, но мир идёт.
func _online_pause() -> void:
	bus.net_doors = 1
	me.request_seat(bus, 0)
	await _ticks(30)
	bus.engine_on = true
	_key(KEY_W, true)
	await _ticks(5)
	var gas := bus._driver_input().x
	menu.pause()
	get_tree().paused = false
	await _ticks(5)
	check("За рулём: педаль отпущена, пока открыто меню", me.net_seat == 0 and gas > 0.0 and bus._driver_input() == Vector3.ZERO, "газ %.2f" % gas)
	var gears := bus.four_wheel_drive
	await _press(KEY_Z)
	check("Клавиши водителя молчат", bus.four_wheel_drive == gears)
	menu.resume()
	await _ticks(5)
	check("Меню закрыто: педаль снова слушается", bus._driver_input().x > 0.0)
	_key(KEY_W, false)
	bus.engine_on = false
	me.stand_up()
	await _ticks(120)
	menu.pause()
	get_tree().paused = false
	var at := me.global_position
	_key(KEY_W, true)
	_key(KEY_SPACE, true)
	await _ticks(40)
	check("Пешком: стоит и не прыгает", me.net_vehicle_id == 0 and me.global_position.distance_to(at) < 0.05, str(me.global_position - at))
	_key(KEY_SPACE, false)
	_key(KEY_W, false)
	menu.resume()
	me._hold.press(&"use", [me.ActionHold.make(&"x", &"use", "", 1.0)], Vector3.ZERO)
	menu.pause()
	check("Начатое удержание отменяется", not me._hold.is_busy())


func _view() -> void:
	Prefs.put(&"fov", 85.0)
	check("Угол обзора виден и на паузе", get_tree().paused and me.camera.fov == 85.0)
	menu.resume()
	var before := _turn()
	Prefs.put(&"mouse_speed", 2.0)
	Prefs.put(&"mouse_flip", true)
	var after := _turn()
	check("Мышь: вдвое быстрее и перевёрнута", before.x < 0.0 and after.is_equal_approx(before * Vector2(2, -2)), "%s, было %s" % [after, before])


## На сколько повернёт взгляд одно и то же движение мыши.
func _turn() -> Vector2:
	me.net_yaw = 0.0
	me.net_pitch = 0.0
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(1, 1)
	Input.parse_input_event(move)
	Input.flush_buffered_events()
	return Vector2(me.net_yaw, me.net_pitch)


func _leave() -> void:
	Mood.go(Mood.NIGHT, true)
	for turn in 2:
		await _press(KEY_ESCAPE)
		await _click("Выйти в меню")
		await get_tree().create_timer(1.0).timeout
		main = get_tree().current_scene
		menu = main.menu
		await _ticks(5)
		check("Вышел: главное меню, от игры ничего не осталось", menu.visible and menu._page == &"main" and not menu.playing and not get_tree().paused and not Net.offline
				and Net.local_player == null and get_tree().get_nodes_in_group(&"players").is_empty() and get_tree().get_nodes_in_group(&"items").is_empty()
				and Mood.car == main._shown and Mood.time == Mood.START and not Mood.inside)
		await _click("Играть одному")
		await _click("Начать")
		await _ticks(30)
		check("Вошёл снова: всё по одному", Net.offline and get_tree().get_nodes_in_group(&"players").size() == 1 and get_tree().get_nodes_in_group(&"vehicles").size() == 1
				and get_tree().get_nodes_in_group(&"spawner").size() == 1 and Net.local_player.camera.current)
