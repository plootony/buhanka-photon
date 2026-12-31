class_name MoodPanel
extends CanvasLayer
## Панель цветокора справа (F1). Живёт, только пока открыта; числа хранит grade.gd. Мышь отпускает и возвращает player.gd.

const WIDTH := 336.0
const INK := Color(0.86, 0.87, 0.88)
const DIM := Color(0.60, 0.62, 0.64)
const TIMES: Array[int] = [Mood.DAWN, Mood.MORNING, Mood.DAY, Mood.DAY, Mood.EVENING, Mood.NIGHT]
const CLEAR := 3 ## Место кнопки «Ясно» среди времён, сразу за днём
const LAST := 5.0 ## Ползунок времени: 0 рассвет, 1 утро, 2 день, 3 вечер, 4 сумерки, 5 ночь
const GROUPS := {
	"Кадр": ["brightness", "contrast", "saturation", "warmth", "tint", "shadows", "lights"],
	"Воздух и свет": ["fog", "gloom", "sun", "wetness", "shine"],
	"Камера": ["glow", "vignette", "grain", "blur"],
}

const ULTRA: Array[String] = ["shine", "glow", "vignette", "grain", "blur"] ## Действуют только в ultra
const ULTRA_PRESET := "Как на кадрах"

var grade: MoodGrade

var _rows := {} ## ключ: [ползунок, число]
var _swatches := {}
var _time: HSlider
var _time_text: Label
var _time_head: Label
var _times: Array[Button] = []
var _glide: Tween
var _note: Label


func _ready() -> void:
	layer = 20
	var box := _frame()
	_time_head = _head(box, "Время суток")
	_time = _slider(0.0, LAST)
	_time_text = _row(box, "", _time)
	_time.value_changed.connect(func(v: float) -> void: Mood.go(v + Mood.DAWN, true, Mood.clear_goal()))
	_time.gui_input.connect(func(e: InputEvent) -> void:
		if _double(e) and _time.editable:
			Mood.go(roundf(Mood.time), false, Mood.clear_goal()))
	var line := _line(box)
	line.add_theme_constant_override(&"separation", 4)
	for i in TIMES.size():
		var t := TIMES[i]
		var clear := float(i == CLEAR)
		var b := _button(line, "Ясно" if clear else Mood.NAMES[t], func() -> void:
			Mood.go(t, false, clear)
			_show_time()) # нажатие само отжимает кнопку
		b.toggle_mode = true
		_times.append(b)

	_head(box, "Наборы")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 5)
	box.add_child(grid)
	for name: String in MoodGrade.PRESETS:
		if name == ULTRA_PRESET and not Gfx.ultra:
			continue
		_button(grid, name, func() -> void: _go(MoodGrade.preset(name)))

	for title: String in GROUPS:
		var keys: Array = GROUPS[title].filter(func(k: String) -> bool: return Gfx.ultra or k not in ULTRA)
		if keys.is_empty():
			continue
		_head(box, title)
		for key: String in keys:
			_knob(box, key)
		if title == "Кадр":
			_colors(box, "Цвет теней", "shadow_tint")
			_colors(box, "Цвет светов", "light_tint")

	box.add_child(HSeparator.new())
	line = _line(box)
	var compare := _button(line, "Сравнить", Callable())
	compare.tooltip_text = "Держите нажатой: кадр без цветокора"
	compare.button_down.connect(func() -> void: grade.plain = true)
	compare.button_up.connect(func() -> void: grade.plain = false)
	_button(line, "Сбросить", func() -> void: _go(MoodGrade.defaults()))
	line = _line(box)
	_button(line, "Сохранить", func() -> void:
		_say("Сохранено, загрузится при запуске" if grade.save() == OK else "Не удалось записать файл"))
	_button(line, "Скопировать числа", func() -> void:
		DisplayServer.clipboard_set(grade.as_text(Mood.time))
		_say("Числа в буфере обмена"))
	_note = Label.new()
	_note.text = "Двойной щелчок по ползунку — сброс"
	_text(_note, 12, DIM)
	box.add_child(_note)
	grade.changed.connect(_show_values)
	Mood.changed.connect(_show_time)
	_show_values()
	_show_time()


func close() -> void:
	if grade.plain:
		grade.plain = false
	queue_free()


## Время суток одно на комнату, меняет его хозяин (game/sky_clock.gd). Он мог смениться, пока панель открыта.
func _process(_delta: float) -> void:
	var mine := Net.is_master()
	if _time.editable == mine:
		return
	_time.editable = mine
	_time.modulate.a = 1.0 if mine else 0.4
	_time_head.text = "Время суток" if mine else "Время суток меняет хозяин комнаты"
	for b in _times:
		b.disabled = not mine


## Плавно перейти к набору.
func _go(to: Dictionary) -> void:
	if _glide:
		_glide.kill()
	var from := grade.values.duplicate()
	_glide = create_tween()
	_glide.tween_method(func(k: float) -> void: grade.blend(from, to, k), 0.0, 1.0, 0.5)


func _say(text: String) -> void:
	_note.text = text


func _show_values() -> void:
	for key: String in _rows:
		var v: float = grade.values[key]
		(_rows[key][0] as HSlider).set_value_no_signal(v)
		var number: Label = _rows[key][1]
		number.text = ("%.2f" % v).replace(".", ",")
		number.modulate.a = 0.55 if is_equal_approx(v, MoodGrade.KNOBS[key][3]) else 1.0
	for key: String in _swatches:
		for i in MoodGrade.TINTS.size():
			var b: Button = _swatches[key][i]
			b.set_pressed_no_signal(i == grade.values[key])


func _show_time() -> void:
	var at := Mood.turn(Mood.time - Mood.DAWN)
	_time.set_value_no_signal(at if at < LAST + 0.5 else 0.0) # от ночи к рассвету на ползунке места нет
	_time_text.text = Mood.clock()
	for i in TIMES.size():
		var weather := TIMES[i] != Mood.DAY or is_equal_approx(Mood.clear, float(i == CLEAR)) # полдень бывает пасмурный и ясный
		_times[i].set_pressed_no_signal(is_equal_approx(Mood.time, TIMES[i]) and weather)


func _double(e: InputEvent) -> bool:
	return e is InputEventMouseButton and e.double_click and e.button_index == MOUSE_BUTTON_LEFT


# --- кирпичики ---

func _frame() -> VBoxContainer:
	var panel := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.035, 0.04, 0.045, 0.80)
	s.set_corner_radius_all(6)
	s.set_content_margin_all(14)
	panel.add_theme_stylebox_override(&"panel", s)
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -14
	panel.offset_top = 14
	panel.custom_minimum_size.x = WIDTH
	add_child(panel)
	panel.resized.connect(_fit.bind(panel))
	get_viewport().size_changed.connect(_fit.bind(panel))
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 5)
	panel.add_child(box)
	return box


## Панель выше экрана — уменьшить целиком, чтобы нижние кнопки были видны.
func _fit(panel: Control) -> void:
	panel.pivot_offset = Vector2(panel.size.x, 0)
	panel.scale = Vector2.ONE * minf(1.0, (get_viewport().get_visible_rect().size.y - 28.0) / panel.size.y)


func _text(c: Control, size: int, color: Color) -> void:
	c.add_theme_font_size_override(&"font_size", size)
	c.add_theme_color_override(&"font_color", color)


func _head(box: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	_text(l, 13, DIM)
	box.add_child(l)
	return l


func _line(box: Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", 6)
	box.add_child(h)
	return h


func _flat(color: Color, height := 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(3)
	s.content_margin_top = height
	s.content_margin_bottom = height
	return s


func _button(box: Control, text: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # пробел и стрелки остаются машине
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(b, 13, INK)
	b.add_theme_stylebox_override(&"normal", _flat(Color(1, 1, 1, 0.08), 4))
	b.add_theme_stylebox_override(&"hover", _flat(Color(1, 1, 1, 0.16), 4))
	b.add_theme_stylebox_override(&"pressed", _flat(Color(1, 1, 1, 0.26), 4))
	if act.is_valid():
		b.pressed.connect(act)
	box.add_child(b)
	return b


func _slider(from: float, to: float) -> HSlider:
	var s := HSlider.new()
	s.min_value = from
	s.max_value = to
	s.step = 0.01
	s.focus_mode = Control.FOCUS_NONE
	s.scrollable = false
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.add_theme_stylebox_override(&"slider", _flat(Color(1, 1, 1, 0.14), 1.5))
	s.add_theme_stylebox_override(&"grabber_area", _flat(Color(1, 1, 1, 0.30), 1.5))
	s.add_theme_stylebox_override(&"grabber_area_highlight", _flat(Color(1, 1, 1, 0.45), 1.5))
	return s


## Подпись, ползунок, число. Возвращает число.
func _row(box: Control, text: String, slider: HSlider) -> Label:
	var h := _line(box)
	if text:
		var l := Label.new()
		l.text = text
		l.custom_minimum_size.x = 138
		_text(l, 13, INK)
		h.add_child(l)
	h.add_child(slider)
	var n := Label.new()
	n.custom_minimum_size.x = 40
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_text(n, 13, INK)
	h.add_child(n)
	return n


func _knob(box: Control, key: String) -> void:
	var k: Array = MoodGrade.KNOBS[key]
	var s := _slider(k[1], k[2])
	s.value_changed.connect(func(v: float) -> void:
		if _glide:
			_glide.kill()
		grade.put(key, v))
	s.gui_input.connect(func(e: InputEvent) -> void:
		if _double(e):
			s.set_value.call_deferred(k[3]))
	if key == "tint":
		s.tooltip_text = "Влево — в зелёный, вправо — в пурпурный"
	_rows[key] = [s, _row(box, k[0], s)]


func _colors(box: Control, text: String, key: String) -> void:
	var h := _line(box)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 138
	_text(l, 13, INK)
	h.add_child(l)
	_swatches[key] = []
	for i in MoodGrade.TINTS.size():
		var b := _button(h, "", func() -> void: grade.put(key, i))
		var c: Color = MoodGrade.TINTS[i][3]
		b.tooltip_text = MoodGrade.TINTS[i][0]
		b.toggle_mode = true
		b.custom_minimum_size.y = 20
		b.add_theme_stylebox_override(&"normal", _flat(c.darkened(0.35)))
		b.add_theme_stylebox_override(&"hover", _flat(c))
		var on := _flat(c)
		on.set_border_width_all(2)
		on.border_color = INK
		b.add_theme_stylebox_override(&"pressed", on)
		_swatches[key].append(b)
