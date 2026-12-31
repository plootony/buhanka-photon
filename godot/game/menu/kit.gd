class_name MenuKit
extends RefCounted
## Кирпичики меню и панели F1 (mood/panel.gd): надписи, строки, кнопки, ползунки в одном виде.

const INK := Color(0.93, 0.90, 0.84) ## Тот же тёплый цвет, что у подписей в игре
const DIM := Color(0.93, 0.90, 0.84, 0.62)
const HOVER := Color(1, 1, 1, 0.07) ## Подложка под наведённой строкой
const FACES: Array[StringName] = [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]


static func ink(c: Control, size: int, color: Color) -> void:
	c.add_theme_font_size_override(&"font_size", size)
	c.add_theme_color_override(&"font_color", color)


static func label(box: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	ink(l, size, color)
	box.add_child(l)
	return l


static func line(box: Control, gap := 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", gap)
	box.add_child(h)
	return h


static func flat(color: Color, height := 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(3)
	s.content_margin_top = height
	s.content_margin_bottom = height
	return s


## Небольшая кнопка с подложкой.
static func button(box: Control, text: String, act: Callable, color := INK) -> Button:
	var b := Button.new()
	b.text = text
	ink(b, 13, color)
	b.add_theme_stylebox_override(&"normal", flat(Color(1, 1, 1, 0.08), 4))
	b.add_theme_stylebox_override(&"hover", flat(Color(1, 1, 1, 0.16), 4))
	b.add_theme_stylebox_override(&"pressed", flat(Color(1, 1, 1, 0.26), 4))
	b.add_theme_stylebox_override(&"focus", flat(Color(1, 1, 1, 0.18), 4))
	if act.is_valid():
		b.pressed.connect(act)
	box.add_child(b)
	return b


static func slider(from: float, to: float, step := 0.01) -> HSlider:
	var s := HSlider.new()
	s.min_value = from
	s.max_value = to
	s.step = step
	s.focus_mode = Control.FOCUS_NONE
	s.scrollable = false
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.add_theme_stylebox_override(&"slider", flat(Color(1, 1, 1, 0.14), 1.5))
	s.add_theme_stylebox_override(&"grabber_area", flat(Color(1, 1, 1, 0.30), 1.5))
	s.add_theme_stylebox_override(&"grabber_area_highlight", flat(Color(1, 1, 1, 0.45), 1.5))
	return s


## Наведённое и обычное место: светлее и с тонкой чертой слева или совсем без вида. Поля одинаковые, поэтому ничего не прыгает.
static func plate(lit: bool, height := 5.0) -> StyleBoxFlat:
	var s := flat(HOVER if lit else Color.TRANSPARENT, height)
	s.set_corner_radius_all(0)
	s.border_width_left = 2
	s.border_color = INK if lit else Color.TRANSPARENT
	s.content_margin_left = 14.0
	s.content_margin_right = 10.0
	return s


## Крупный пункт меню без рамки.
static func item(box: Control, text: String, act: Callable, size := 23) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	ink(b, size, Color(INK, 0.78))
	for face: StringName in [&"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		b.add_theme_color_override(face, Color(1.0, 0.98, 0.94))
	b.add_theme_color_override(&"font_disabled_color", Color(INK, 0.35))
	for face in FACES:
		b.add_theme_stylebox_override(face, plate(face not in [&"normal", &"disabled"]))
	b.pressed.connect(act)
	box.add_child(b)
	return b
