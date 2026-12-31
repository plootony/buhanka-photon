extends Node
## Автолоад Keys: какая клавиша за что отвечает. Действия заводит в InputMap, меняет их и подписывает.
## Клавиша — одно число: код физической клавиши, а у кнопок мыши номер со знаком минус. В таком виде лежит и в файле настроек (его ведёт Prefs).

signal changed ## Любую клавишу сменили: перерисовать подсказки

const GROUPS: Array[Dictionary] = [
	{name = "Пешком", actions = [
		[&"move_forward", "Вперёд"], [&"move_back", "Назад"], [&"move_left", "Влево"], [&"move_right", "Вправо"],
		[&"sprint", "Бежать"], [&"jump", "Прыгнуть"], [&"crouch", "Присесть, встать"]]},
	{name = "Действия", actions = [
		[&"use", "Открыть, взять, сделать"], [&"hands", "Действие руками"], [&"extra", "Второе действие"], [&"drop", "Положить, бросить"]]},
	{name = "Машина", actions = [
		[&"throttle", "Газ"], [&"brake_reverse", "Тормоз, задний ход"], [&"steer_left", "Руль влево"], [&"steer_right", "Руль вправо"],
		[&"handbrake", "Ручной тормоз"], [&"boost", "Полный газ"], [&"crawl", "Ползти; камера вниз"],
		[&"gear_up", "Передача выше"], [&"gear_down", "Передача ниже"],
		[&"toggle_4wd", "Полный привод"], [&"toggle_low", "Пониженная"], [&"toggle_lock", "Блокировка"],
		[&"lights", "Огни"], [&"high_beam", "Дальний свет"], [&"turn_left", "Поворотник влево"], [&"turn_right", "Поворотник вправо"], [&"hazard", "Аварийка"],
		[&"respawn", "Поставить на колёса"], [&"reset_mud", "Убрать грязь"]]},
	{name = "Общее", actions = [
		[&"view", "Вид: из глаз, со спины"], [&"free_camera", "Свободная камера"], [&"help", "Показать клавиши"], [&"sound", "Выключить звук"],
		[&"grade", "Цвет, время, погода"], [&"fps", "График частоты кадров"]]},
]
const DEFAULTS: Dictionary[StringName, int] = {
	move_forward = KEY_W, move_back = KEY_S, move_left = KEY_A, move_right = KEY_D, jump = KEY_SPACE, sprint = KEY_SHIFT, crouch = KEY_C,
	# Что именно делает клавиша, решает взгляд, см. interaction/action_hold.gd
	use = KEY_F, hands = -MOUSE_BUTTON_LEFT, extra = KEY_R, drop = KEY_G,
	throttle = KEY_W, brake_reverse = KEY_S, steer_left = KEY_A, steer_right = KEY_D, handbrake = KEY_SPACE, boost = KEY_SHIFT, crawl = KEY_CTRL,
	gear_down = KEY_Q, gear_up = KEY_E, toggle_4wd = KEY_Z, toggle_low = KEY_X, toggle_lock = KEY_C,
	lights = KEY_L, high_beam = KEY_K, turn_left = KEY_COMMA, turn_right = KEY_PERIOD, hazard = KEY_H, respawn = KEY_T, reset_mud = KEY_M,
	view = KEY_V, free_camera = KEY_B, help = KEY_TAB, sound = KEY_P, grade = KEY_F1, fps = KEY_F3,  # N занята камерой бота
}
# Где действие слушают. Одна клавиша годится двум действиям, если вместе их не слушают нигде.
enum { FOOT = 1, WHEEL = 2, FLY = 4 } ## Пешком, за рулём, в свободной камере
const WHERE: Dictionary[StringName, int] = { ## Чего здесь нет, действует везде
	move_forward = FOOT | FLY, move_back = FOOT | FLY, move_left = FOOT | FLY, move_right = FOOT | FLY, jump = FOOT | FLY, sprint = FOOT | FLY, crouch = FOOT,
	throttle = WHEEL, brake_reverse = WHEEL, steer_left = WHEEL, steer_right = WHEEL, handbrake = WHEEL, boost = WHEEL, crawl = WHEEL | FLY,
	gear_down = WHEEL, gear_up = WHEEL, toggle_4wd = WHEEL, toggle_low = WHEEL, toggle_lock = WHEEL,
	lights = WHEEL, high_beam = WHEEL, turn_left = WHEEL, turn_right = WHEEL, hazard = WHEEL, respawn = WHEEL, reset_mud = WHEEL,
}
const NAMES: Dictionary[int, String] = { ## Остальные подписывает Godot
	-MOUSE_BUTTON_LEFT: "ЛКМ", -MOUSE_BUTTON_RIGHT: "ПКМ", -MOUSE_BUTTON_MIDDLE: "СКМ", -MOUSE_BUTTON_XBUTTON1: "Мышь 4", -MOUSE_BUTTON_XBUTTON2: "Мышь 5",
	KEY_SPACE: "Пробел", KEY_COMMA: ",", KEY_PERIOD: ".", KEY_SLASH: "/", KEY_BACKSLASH: "\\", KEY_SEMICOLON: ";", KEY_APOSTROPHE: "'",
	KEY_BRACKETLEFT: "[", KEY_BRACKETRIGHT: "]", KEY_MINUS: "-", KEY_EQUAL: "=", KEY_QUOTELEFT: "`",
	KEY_UP: "↑", KEY_DOWN: "↓", KEY_LEFT: "←", KEY_RIGHT: "→",
}
const WHEEL_BUTTONS: Array[MouseButton] = [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]

var _codes: Dictionary[StringName, int] = DEFAULTS.duplicate()


func _ready() -> void:
	for action in _codes:
		InputMap.add_action(action)
		InputMap.action_add_event(action, _event(_codes[action]))


## Как подписать клавишу действия: "F", "Пробел", "ЛКМ".
func text(action: StringName) -> String:
	var code := _codes[action]
	return NAMES[code] if NAMES.has(code) else OS.get_keycode_string(code)


## Можно ли назначить: клавиша или кнопка мыши, но не Esc и не колесо.
func fits(event: InputEvent) -> bool:
	return _code(event) != 0


## Назначить клавишу. Занята там же — действия меняются клавишами, вернётся второе из них, иначе &"".
## Обмен может задеть третье действие: старая клавиша первого у второго уже занята. Тогда меняется и оно, и так по цепочке:
## одна из двух клавиш становится другой у всех, кто связан, поэтому нового совпадения не бывает и без клавиши никто не остаётся.
func rebind(action: StringName, event: InputEvent) -> StringName:
	var code := _code(event)
	var old := _codes[action]
	if code == 0 or code == old:
		return &""
	var chain: Array[StringName] = [action]
	for a in chain: # растёт на ходу
		for b in _codes:
			if _codes[b] == (old if _codes[a] == code else code) and _meet(a, b) and b not in chain:
				chain.append(b)
	var codes: Dictionary[StringName, int] = _codes.duplicate()
	for a in chain:
		codes[a] = old if _codes[a] == code else code
	_take(codes)
	return chain[1] if chain.size() > 1 else &""


func reset() -> void:
	_take(DEFAULTS)


func is_default() -> bool:
	return _codes == DEFAULTS


## Что писать в файл: только отличия.
func stored() -> Dictionary[StringName, int]:
	var out: Dictionary[StringName, int] = {}
	for a in _codes:
		if _codes[a] != DEFAULTS[a]:
			out[a] = _codes[a]
	return out


## Взять из файла. Незнакомое пропускаем, а если клавиши столкнулись, файл испорчен целиком — берём умолчания.
func restore(from: Dictionary) -> void:
	var codes: Dictionary[StringName, int] = DEFAULTS.duplicate()
	for a: String in from:
		if codes.has(a) and from[a] is int and _code(_event(from[a])) != 0:
			codes[a] = from[a]
	for a in codes:
		for b in codes:
			if a != b and codes[a] == codes[b] and _meet(a, b):
				_take(DEFAULTS)
				return
	_take(codes)


func _meet(a: StringName, b: StringName) -> bool:
	return WHERE.get(a, FOOT | WHEEL | FLY) & WHERE.get(b, FOOT | WHEEL | FLY) != 0


func _take(codes: Dictionary[StringName, int]) -> void:
	if codes == _codes:
		return
	for a in codes:
		if codes[a] != _codes[a]:
			Input.action_release(a) # клавишу могли держать: её отпускание действие уже не увидит
			InputMap.action_erase_events(a)
			InputMap.action_add_event(a, _event(codes[a]))
	_codes = codes.duplicate()
	changed.emit()


## 0 — назначить нельзя.
func _code(event: InputEvent) -> int:
	if event is InputEventKey and event.physical_keycode != KEY_ESCAPE:
		return event.physical_keycode
	if event is InputEventMouseButton and event.button_index not in WHEEL_BUTTONS:
		return -event.button_index
	return 0


func _event(code: int) -> InputEvent:
	if code < 0:
		var button := InputEventMouseButton.new()
		button.button_index = -code as MouseButton
		return button
	var key := InputEventKey.new()
	key.physical_keycode = code as Key
	return key
