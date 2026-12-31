class_name MenuRow
extends PanelContainer
## Строка меню: слева название, справа значение. Вся строка — один предмет: ↑ ↓ ходят по строкам, ← → меняют значение, Enter — дальше или действие.

signal changed(value: Variant) ## Поменял игрок
signal picked ## Щёлкнули по строке или нажали Enter
signal lit ## На строку навели или пришли клавишами

const SIDE := 224.0 ## Ширина места под значение
const SIZE := 17

var value: Variant
var side: HBoxContainer
var _title: Label
var _show := Callable() ## Нарисовать value
var _step := Callable() ## Стрелка: -1 или 1
var _hover := false


func _init(title: String, side_width := SIDE) -> void:
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size.y = 34.0
	var box := MenuKit.line(self, 12)
	_title = MenuKit.label(box, title, SIZE, Color(MenuKit.INK, 0.85))
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	side = MenuKit.line(box, 4)
	side.custom_minimum_size.x = side_width
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	focus_entered.connect(_relight)
	focus_exited.connect(_relight)
	mouse_entered.connect(_on_mouse.bind(true))
	mouse_exited.connect(_on_mouse.bind(false))
	_relight()


## Выбор из нескольких слов: ‹ слово ›, после последнего снова первое.
static func choice(title: String, options: Array, now: int) -> MenuRow:
	var row := MenuRow.new(title)
	row._arrow("‹", -1)
	var word := row._word()
	word.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row._arrow("›", 1)
	row._step = func(way: int) -> void: row._pick(posmod(int(row.value) + way, options.size()))
	row.picked.connect(func() -> void: row._step.call(1))
	row._show = func() -> void: word.text = options[int(row.value)]
	row.put(now)
	return row


static func toggle(title: String, now: bool) -> MenuRow:
	var row := choice(title, ["Нет", "Да"], int(now))
	row._step = func(_way: int) -> void: row._pick(not row.value)
	row.put(now)
	return row


static func slider(title: String, about: Dictionary, now: float) -> MenuRow:
	var row := MenuRow.new(title)
	var bar := MenuKit.slider(about.from, about.to, about.step)
	row.side.add_child(bar)
	var number := MenuKit.label(row.side, "", SIZE - 1, MenuKit.INK)
	number.custom_minimum_size.x = 58.0
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.value_changed.connect(func(v: float) -> void: row._pick(v))
	var leap := maxf(about.step, snappedf((about.to - about.from) / 20.0, about.step)) # с клавиатуры — за двадцать нажатий от края до края
	row._step = func(way: int) -> void: bar.value += leap * way
	row._show = func() -> void:
		bar.set_value_no_signal(row.value)
		var text := ("%.2f" if about.step < 1.0 else "%.0f") % row.value
		number.text = text.replace(".", ",") + (" %" if about.unit == "%" else about.unit)
	row.put(now)
	return row


## Просто слово справа, щелчок по строке — picked.
static func word(title: String, now: String) -> MenuRow:
	var row := MenuRow.new(title)
	var text := row._word()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row._show = func() -> void: text.text = row.value
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.put(now)
	return row


## Поле для ввода. Enter — picked.
static func field(title: String, now: String, empty: String, longest: int) -> MenuRow:
	var row := MenuRow.new(title)
	row.focus_mode = Control.FOCUS_NONE # фокус у самого поля
	var edit := LineEdit.new()
	edit.name = "Edit"
	edit.max_length = longest
	edit.placeholder_text = empty
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuKit.ink(edit, SIZE, MenuKit.INK)
	edit.add_theme_color_override(&"font_placeholder_color", Color(MenuKit.INK, 0.4))
	for face: StringName in [&"normal", &"focus", &"read_only"]:
		var under := MenuKit.flat(Color(0, 0, 0, 0.25), 2)
		under.content_margin_left = 8.0
		under.content_margin_right = 8.0
		under.border_width_bottom = 1
		under.border_color = Color(MenuKit.INK, 0.8 if face == &"focus" else 0.25)
		edit.add_theme_stylebox_override(face, under)
	row.side.add_child(edit)
	edit.focus_entered.connect(func() -> void:
		row._relight()
		edit.edit.call_deferred()) # пришли стрелками — сразу можно писать
	edit.focus_exited.connect(row._relight)
	edit.text_changed.connect(func(t: String) -> void: row._pick(t))
	edit.text_submitted.connect(func(_t: String) -> void: row.picked.emit())
	row._show = func() -> void:
		if edit.text != row.value:
			edit.text = row.value
	row.put(now)
	return row


## Показать значение, не сообщая о нём.
func put(v: Variant) -> void:
	value = v
	_show.call()


## Пока игра подключается, строки не меняются.
func lock(on: bool) -> void:
	modulate.a = 0.45 if on else 1.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE if on else Control.MOUSE_FILTER_STOP
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if on else Control.MOUSE_BEHAVIOR_INHERITED
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if on else Control.FOCUS_BEHAVIOR_INHERITED


func edit_box() -> LineEdit:
	return side.get_node_or_null(^"Edit")


func _pick(v: Variant) -> void:
	put(v)
	changed.emit(v)


func _word() -> Label:
	var l := MenuKit.label(side, "", SIZE, MenuKit.INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _arrow(sign_text: String, way: int) -> void:
	var b := Button.new()
	b.text = sign_text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.x = 30.0
	MenuKit.ink(b, 20, Color(MenuKit.INK, 0.6))
	for face in MenuKit.FACES:
		b.add_theme_stylebox_override(face, StyleBoxEmpty.new())
	b.pressed.connect(func() -> void: _step.call(way))
	side.add_child(b)


func _on_mouse(on: bool) -> void:
	_hover = on
	var owner_now := get_viewport().gui_get_focus_owner()
	if on and focus_mode != Control.FOCUS_NONE and not (owner_now is LineEdit and owner_now.is_editing()):
		grab_focus()
	_relight()


func _relight() -> void:
	var on := _hover or has_focus() or (edit_box() != null and edit_box().has_focus())
	add_theme_stylebox_override(&"panel", MenuKit.plate(on, 2.0))
	_title.modulate = Color(1.1, 1.1, 1.1) if on else Color.WHITE
	if on:
		lit.emit()


func _gui_input(event: InputEvent) -> void:
	var way := int(event.is_action_pressed(&"ui_right", true)) - int(event.is_action_pressed(&"ui_left", true))
	if way != 0 and _step.is_valid():
		_step.call(way)
	elif event.is_action_pressed(&"ui_accept") or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed):
		picked.emit()
	elif way == 0:
		return
	accept_event()
