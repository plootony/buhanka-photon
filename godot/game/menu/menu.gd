class_name GameMenu
extends Control
## Меню слева экрана: главное, страницы игры, настройки, а в игре — пауза (Esc). Страницы собираются из кода, строки настроек — из Prefs и Keys.
## Пока меню видно, игра клавиш не слышит: см. NetPlayer.in_menu(). Миром распоряжается game.gd: слушает map_picked, look_picked и left.

signal map_picked(map: int)
signal look_picked(mode: int)
signal left ## «Выйти в меню»

const LEFT := 58.0 ## Отступ столбика от края
const TOP := 46.0
const BOTTOM := 30.0
const NARROW := 380.0 ## Ширина столбика: пункты и строки
const WIDE := 560.0
const FADE := 0.15 ## За сколько появляется страница, с
const DARK := Color(0.02, 0.022, 0.025)
const BAD := Color(1.0, 0.68, 0.55)
const ROOM := "drive2live-test"
const HINTS := {
	room = "Одно название — одна комната. У каждой карты комната своя.",
	map = "Смена карты занимает несколько секунд.",
	look = "Машину создаёт тот, кто вошёл в комнату первым.",
	look_alone = "Сколько на машине ржавчины, царапин и грязи.",
	quality = "ultra — всё красивое, potato — для слабого компьютера.",
	key = "Щёлкните и нажмите новую клавишу или кнопку мыши.",
}

static var _next := &"main" ## Какую страницу и с какими словами открыть, когда сцена сменится
static var _next_word := ""

var playing := false ## Игра идёт: главная страница — пауза
var here := 0 ## Номер карты в Maps.ALL
var has_bot := false ## Бот умеет ездить по этой карте

var _page := &""
var _tab := &"graphics"
var _busy := false ## Подключаемся или грузим сцену
var _by_keys := false ## Ходят клавишами: список прокручивается следом
var _waiting: MenuRow ## Строка, которая ждёт новую клавишу
var _unask := Callable() ## Закрыть вопрос о перезапуске, пока он открыт
var _rows := {} ## Ключ ручки или действие: строка
var _shade := TextureRect.new()
var _column := VBoxContainer.new()
var _list: VBoxContainer
var _scroll: ScrollContainer
var _hint: Label
var _status: Label
var _go: Button
var _glide: Tween


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_shade.texture = _gradient()
	_shade.stretch_mode = TextureRect.STRETCH_SCALE
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.mouse_filter = MOUSE_FILTER_IGNORE
	_shade.set_anchors_preset(PRESET_LEFT_WIDE)
	add_child(_shade)
	_column.set_anchors_preset(PRESET_LEFT_WIDE)
	_column.offset_left = LEFT
	_column.offset_top = TOP
	_column.offset_bottom = -BOTTOM
	_column.add_theme_constant_override(&"separation", 2)
	add_child(_column)
	Net.session_started.connect(_on_started)
	Net.session_failed.connect(_on_failed)
	Prefs.changed.connect(_on_pref_changed)
	Keys.changed.connect(_show_keys)


## Сказать следующей сцене, с чего начать.
static func after(page: StringName, word := "") -> void:
	_next = page
	_next_word = word


## Зовёт game.gd, когда сцена готова.
func start() -> void:
	open(_next, &"map" if _next in [&"online", &"alone"] else &"")
	say(_next_word, true)
	after(&"main")


## Начать одному.
func play_alone() -> void:
	Net.start_local(_nick())


## Подключиться к комнате.
func play_online() -> void:
	_wait("Подключение…")
	_go.disabled = false
	_go.text = "Отмена"
	_go.grab_focus()
	var room: String = (Prefs.noted(&"room", ROOM) as String).strip_edges()
	Net.start("%s-%s" % [room if room else ROOM, Maps.ALL[here].key], _nick())


func pause() -> void:
	show()
	open(&"pause")
	get_tree().paused = Net.offline
	if is_instance_valid(Net.local_player):
		Net.local_player.grab_mouse(false)


func resume() -> void:
	hide()
	get_tree().paused = false
	if is_instance_valid(Net.local_player):
		Net.local_player.grab_mouse(true)


## Строка состояния под кнопкой. Без слов — пусто.
func say(text: String, bad := false) -> void:
	_status.text = text
	_status.modulate = BAD if bad else MenuKit.INK


## Сцена сейчас сменится: трогать уже нечего.
func _wait(text: String) -> void:
	_busy = true
	say(text)
	for row: MenuRow in _rows.values():
		row.lock(true)
	for b: Button in _column.find_children("*", "Button", false, false):
		b.disabled = true


# ---------------------------------------------------------------- Страницы

func open(page: StringName, focus := &"") -> void:
	for c in _column.get_children():
		_column.remove_child(c)
		c.queue_free()
	_rows.clear()
	_waiting = null
	_unask = Callable()
	_busy = false
	_page = page
	var width := WIDE if page in [&"settings", &"online", &"alone"] else NARROW
	_column.offset_right = LEFT + width
	_shade.offset_right = (LEFT + width) * 1.45
	var from: Button = call("_open_" + page)
	if focus and _rows.has(focus):
		_rows[focus].grab_focus()
	else:
		from.grab_focus()
	if _glide:
		_glide.kill()
	_column.modulate.a = 0.0
	_glide = create_tween()
	_glide.tween_property(_column, ^"modulate:a", 1.0, FADE)


func _open_main() -> Button:
	_head("DRIVE2LIVE", 58, 34.0)
	var first := MenuKit.item(_column, "Играть по сети", open.bind(&"online"))
	MenuKit.item(_column, "Играть одному", open.bind(&"alone"))
	MenuKit.item(_column, "Настройки", open.bind(&"settings"))
	MenuKit.item(_column, "Выход", _quit)
	_add_status()
	if Gfx.ultra and not Gfx.has_full_models():
		say("Полные модели не собраны, показываю лёгкие")
	return first


func _open_pause() -> Button:
	_head("Пауза", 40, 28.0)
	var first := MenuKit.item(_column, "Продолжить", resume)
	MenuKit.item(_column, "Настройки", open.bind(&"settings"))
	MenuKit.item(_column, "Выйти в меню", _leave)
	MenuKit.item(_column, "Выйти из игры", _quit)
	_add_status()
	return first


func _open_online() -> Button:
	_head("Играть по сети", 32, 20.0)
	_list = _column
	_field(&"nick", "Ник", "Игрок", 24)
	_field(&"room", "Комната", ROOM, 32)
	return _play_rows("Подключиться", _on_go, HINTS.look)


func _open_alone() -> Button:
	_head("Играть одному", 32, 20.0)
	_list = _column
	return _play_rows("Начать", play_alone, HINTS.look_alone)


func _play_rows(go: String, act: Callable, look_hint: String) -> Button:
	var map := _add(&"map", MenuRow.choice("Карта", Maps.ALL.map(func(m: Dictionary) -> String: return m.name), here), HINTS.map)
	map.changed.connect(func(i: int) -> void:
		Prefs.note(&"map", Maps.ALL[i].key)
		after(_page)
		_wait("Загрузка карты…")
		map_picked.emit(i))
	var look := _add(&"look", MenuRow.choice("Состояние машины", LookRoll.NAMES, Prefs.noted(&"look", 0)), look_hint)
	look.changed.connect(func(mode: int) -> void:
		Prefs.note(&"look", mode)
		look_picked.emit(mode))
	if has_bot:
		_add(&"bot", MenuRow.toggle("Автотест езды (бот)", Prefs.noted(&"bot", false)), "Бот сам сядет за руль и проедет испытания.") \
				.changed.connect(func(on: bool) -> void: Prefs.note(&"bot", on))
	_add_hint(36.0)
	_go = MenuKit.item(_column, go, act)
	_add_status()
	MenuKit.item(_column, "Назад", _back, 18)
	return _go


func _open_settings() -> Button:
	_head("Настройки", 32, 4.0)
	var tabs := MenuKit.line(_column, 6)
	var group := ButtonGroup.new()
	var now: Button
	for page: StringName in Prefs.PAGES:
		var tab := _add_tab(tabs, Prefs.PAGES[page], group)
		tab.pressed.connect(func() -> void:
			_tab = page
			_fill())
		if page == _tab:
			tab.set_pressed_no_signal(true)
			now = tab
	_gap(6.0)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE # место под полосу есть всегда: строки не прыгают
	var bar := _scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 4.0
	bar.add_theme_stylebox_override(&"scroll", MenuKit.flat(Color(1, 1, 1, 0.06)))
	for face: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		bar.add_theme_stylebox_override(face, MenuKit.flat(Color(1, 1, 1, 0.28 if face == &"grabber" else 0.45)))
	_column.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)
	_add_hint(40.0)
	var line := MenuKit.line(_column, 24)
	MenuKit.item(line, "Назад", _back, 18)
	MenuKit.item(line, "Сбросить", _reset, 18)
	_fill()
	return now


## Строки открытой вкладки.
func _fill() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows.clear()
	_waiting = null
	_unask = Callable()
	_scroll.scroll_vertical = 0
	_hint.text = ""
	if _tab == &"graphics":
		_add_quality()
	var group := ""
	for key in Prefs.rows(_tab):
		var a := Prefs.about(key)
		if a.group != group:
			group = a.group
			if group != Prefs.PAGES[_tab]:
				_group(group)
		var now: Variant = Prefs.value(key)
		var row: MenuRow
		match a.kind:
			&"choice": row = MenuRow.choice(a.title, a.options, now)
			&"toggle": row = MenuRow.toggle(a.title, now)
			&"slider": row = MenuRow.slider(a.title, a, now)
		_add(key, row, a.hint).changed.connect(func(v: Variant) -> void: Prefs.put(key, v))
	if _tab == &"controls":
		for part in Keys.GROUPS:
			_group(part.name)
			for it: Array in part.actions:
				var row := _add(it[0], MenuRow.word(it[1], Keys.text(it[0])), HINTS.key)
				row.picked.connect(_ask_key.bind(row))


# ---------------------------------------------------------------- Кирпичики

func _head(text: String, size_px: int, below: float) -> void:
	var box := MarginContainer.new()
	box.add_theme_constant_override(&"margin_left", 14)
	_column.add_child(box)
	var l := MenuKit.label(box, text, size_px, MenuKit.INK)
	var wide := FontVariation.new()
	wide.base_font = get_theme_default_font()
	wide.spacing_glyph = size_px / 16
	l.add_theme_font_override(&"font", wide)
	_gap(below)


func _gap(height: float) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = height
	_column.add_child(c)


func _group(text: String) -> void:
	var box := MarginContainer.new()
	box.add_theme_constant_override(&"margin_left", 14)
	box.add_theme_constant_override(&"margin_top", 12 if _list.get_child_count() else 4)
	MenuKit.label(box, text, 13, MenuKit.DIM)
	_list.add_child(box)


func _add(key: StringName, row: MenuRow, hint: String) -> MenuRow:
	_list.add_child(row)
	_rows[key] = row
	row.lit.connect(func() -> void:
		if _waiting == null and _hint.text != hint:
			_hint.text = hint
			_hint.modulate.a = 1.0
		if _by_keys and _page == &"settings":
			_scroll.ensure_control_visible(row))
	return row


func _field(key: StringName, title: String, empty: String, longest: int) -> void:
	var row := _add(key, MenuRow.field(title, Prefs.noted(key, ROOM if key == &"room" else ""), empty, longest), HINTS.get(key, ""))
	row.changed.connect(func(t: String) -> void: Prefs.note(key, t))
	row.picked.connect(func() -> void: _go.grab_focus())


func _add_hint(height: float) -> void:
	_gap(8.0)
	var box := MarginContainer.new()
	box.add_theme_constant_override(&"margin_left", 14)
	box.custom_minimum_size.y = height
	_hint = MenuKit.label(box, "", 14, MenuKit.DIM)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_hint.size_flags_vertical = SIZE_FILL
	_column.add_child(box)


func _add_status() -> void:
	var box := MarginContainer.new()
	box.add_theme_constant_override(&"margin_left", 14)
	box.custom_minimum_size.y = 44.0
	_status = MenuKit.label(box, "", 15, Color.WHITE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_status.size_flags_vertical = SIZE_FILL
	_column.add_child(box)


func _add_tab(box: Control, text: String, group: ButtonGroup) -> Button:
	var b := MenuKit.item(box, text, func() -> void: pass, 18)
	b.toggle_mode = true
	b.button_group = group
	for face in MenuKit.FACES:
		var under := MenuKit.flat(MenuKit.HOVER if face in [&"hover", &"focus", &"hover_pressed"] else Color.TRANSPARENT, 5)
		under.set_corner_radius_all(0)
		under.content_margin_left = 16.0
		under.content_margin_right = 16.0
		under.border_width_bottom = 2
		under.border_color = MenuKit.INK if face in [&"pressed", &"hover_pressed"] else Color.TRANSPARENT
		under.draw_center = true
		b.add_theme_stylebox_override(face, under)
	return b


## Плавная темнота от левого края: под столбиком плотная, дальше сходит на нет.
func _gradient() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = [0.0, 0.45, 0.72, 0.88, 1.0]
	g.colors = [Color(DARK, 0.88), Color(DARK, 0.80), Color(DARK, 0.52), Color(DARK, 0.16), Color(DARK, 0.0)]
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 512
	t.height = 4
	return t


# ---------------------------------------------------------------- Действия

func _nick() -> String:
	return (Prefs.noted(&"nick", "") as String).strip_edges()


func _on_go() -> void:
	if _busy:
		_cancel()
	else:
		play_online()


func _cancel() -> void:
	_go.disabled = true
	await Net.stop()
	open(&"online")


func _leave() -> void:
	_wait("Выход в меню…")
	left.emit()


func _quit() -> void:
	get_tree().quit()


func _back() -> void:
	if _unask.is_valid():
		_unask.call()
		return
	match _page:
		&"pause": resume()
		&"main": pass
		_: open(&"pause" if playing else &"main")


func _on_started() -> void:
	playing = true
	hide()


func _on_failed(reason: String) -> void:
	open(&"online")
	say("Не удалось подключиться: %s" % reason, true)


## Качество меняется только с перезапуском, поэтому сперва спрашиваем, прямо в строке.
func _add_quality() -> void:
	var row := _add(&"quality", MenuRow.choice("Качество", ["potato", "ultra"], int(Gfx.ultra)), HINTS.quality)
	var ask := MenuRow.new("Игра перезапустится")
	ask.focus_mode = FOCUS_NONE
	ask.hide()
	_list.add_child(ask)
	var close := func() -> void:
		_unask = Callable()
		row.put(int(Gfx.ultra))
		ask.hide()
		row.show()
		row.grab_focus()
	var yes := MenuKit.button(ask.side, "Перезапустить", func() -> void:
		var error := Gfx.switch_to(not Gfx.ultra)
		if error:
			close.call()
			_hint.text = "Не вышло: %s" % error)
	var no := MenuKit.button(ask.side, "Отмена", close)
	for b: Button in [yes, no]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	row.changed.connect(func(_v: int) -> void:
		_unask = close
		row.hide()
		ask.show()
		no.grab_focus())


func _reset() -> void:
	Prefs.reset(_tab)
	if _tab == &"controls":
		Keys.reset()


func _on_pref_changed(key: StringName) -> void:
	if _page == &"settings" and _rows.has(key):
		_rows[key].put(Prefs.value(key))


# ---------------------------------------------------------------- Клавиши

func _show_keys() -> void:
	if _page == &"settings" and _tab == &"controls":
		for action: StringName in _rows:
			if InputMap.has_action(action):
				_rows[action].put(Keys.text(action))


func _ask_key(row: MenuRow) -> void:
	_waiting = row
	row.put("Нажмите клавишу…")
	_hint.text = "Esc — оставить как было."


func _catch(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var action: StringName = _rows.find_key(_waiting)
	if event.is_action_pressed(&"ui_cancel"):
		_hint.text = HINTS.key
	elif not Keys.fits(event):
		_hint.text = "Эту клавишу занять нельзя. Esc — оставить как было."
		return
	else:
		var was := Keys.text(action)
		var other := Keys.rebind(action, event)
		_hint.text = "%s теперь «%s»" % [Keys.text(action), _title(action)]
		_hint.modulate.a = 1.5 # ответ заметнее подсказки
		_hint.text += ", а «%s» — на %s." % [_title(other), Keys.text(other)] if other else "." if Keys.text(action) != was else " — как и было."
	_waiting = null
	_show_keys()


func _title(action: StringName) -> String:
	for part in Keys.GROUPS:
		for it: Array in part.actions:
			if it[0] == action:
				return it[1]
	return ""


## Раньше всех: пока ждём клавишу, её не должны услышать ни кнопки, ни игра.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey or event is InputEventMouse:
		_by_keys = event is InputEventKey
	if _waiting:
		_catch(event)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if not _busy:
			_back()
		elif not _go.disabled:
			_cancel()


## Панель F1 закрывает игрок: до меню этот Esc не доходит.
func _unhandled_input(event: InputEvent) -> void:
	if playing and not visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		pause()
