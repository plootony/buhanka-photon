extends RefCounted
## Одна клавиша различает нажатие и удержание, как в DayZ. Здесь нет ни сети, ни сцены:
## игрок каждый тик передаёт список доступных действий, а получает то, которое сработало.
##
## Действие — словарь из make(). target — зона под прицелом или null, если прицел ни при чём (выйти, мотор).

const USE := &"use"      ## то, на что смотрю: нажать — сесть, взять; удерживать — открыть, снять, поставить
const HANDS := &"hands"  ## у водителя — мотор
const EXTRA := &"extra"  ## второе действие с тем же объектом
const DROP := &"drop"

## Сколько держать клавишу, с.
const TIME := {
	"seat": 0.4, "open": 0.4, "engine": 0.5, "roll": 0.4, "rescue": 1.0,
	"flat": 1.5, "inflate": 3.0, "tire": 4.0, "pour": 3.0, "solder": 4.0, "mend": 8.0,
	"belt": 1.5, "cover": 1.5, "battery": 2.0, "radiator": 3.0, "door": 3.0, "wheel": 4.0, "tank": 4.0, "clutch": 4.0, "motor": 6.0,
}
const TAP := 0.25        ## короче — это нажатие
const LOOK_AWAY := 0.15  ## столько можно смотреть мимо, с
const STEP_AWAY := 0.6   ## и настолько отойти, м

var _key := &""
var _time := 0.0
var _away := 0.0
var _from := Vector3.ZERO
var _tap := {}
var _hold := {}


## hold = 0 — нажать, иначе сколько секунд удерживать. blocked — почему сейчас нельзя.
static func make(id: StringName, key: StringName, text: String, hold := 0.0, blocked := "", target: Object = null) -> Dictionary:
	return {id = id, key = key, text = text, hold = hold, blocked = blocked, target = target}


## Просто строка в подсказке: сделать ничего нельзя.
static func note(text: String, target: Object) -> Dictionary:
	return make(&"", &"", text, 0.0, "", target)


## Оставляет не больше одного действия на каждую клавишу и способ нажатия.
## Действие с целью важнее действия без цели.
static func resolve(actions: Array) -> Array:
	var out := []
	for a: Dictionary in actions:
		var beaten := actions.any(func(b: Dictionary) -> bool:
			return same_press(a, b) and b.target != null and a.target == null)
		var taken := out.any(func(b: Dictionary) -> bool: return same_press(a, b))
		if not beaten and not taken:
			out.append(a)
	return out


static func same_press(a: Dictionary, b: Dictionary) -> bool:
	return a.key == b.key and (a.hold > 0.0) == (b.hold > 0.0)


func is_busy() -> bool:
	return _key != &""


## Доля удержания для кольца, 0 — кольца нет.
func progress() -> float:
	return clampf(_time / _hold.hold, 0.0, 1.0) if _hold and _time >= TAP and _hold.blocked == "" else 0.0


## Какое действие сейчас держат ("" — никакого или оно запрещено).
func held() -> StringName:
	return _hold.id if progress() > 0.0 else &""


func cancel() -> void:
	_key = &""
	_tap = {}
	_hold = {}


## Клавишу нажали. Возвращает действие, если ждать нечего, иначе пустой словарь.
func press(key: StringName, actions: Array, at: Vector3) -> Dictionary:
	if is_busy():
		return {}
	var tap := {}
	var hold := {}
	for a: Dictionary in actions:
		if a.key == key and a.hold > 0.0:
			hold = a
		elif a.key == key:
			tap = a
	if hold.is_empty() or (hold.blocked != "" and tap.is_empty()):
		return tap if tap else hold  # запрет вернём как есть: игрок покажет причину
	_key = key
	_tap = tap
	_hold = hold
	_time = 0.0
	_away = 0.0
	_from = at
	return {}


## Клавишу отпустили: короткое нажатие срабатывает, недодержанное действие пропадает.
func release(key: StringName, actions: Array) -> Dictionary:
	if key != _key:
		return {}
	var tap := _find(_tap, actions) if _tap and _time < TAP else {}
	cancel()
	return tap


## Каждый тик. Возвращает действие, когда его додержали или когда оно запрещено (причина в blocked).
## Дальше клавишу надо отпустить.
func tick(delta: float, actions: Array, at: Vector3) -> Dictionary:
	if not is_busy():
		return {}
	_time += delta
	var now := _find(_hold, actions)
	_away = 0.0 if now else _away + delta
	if _away > LOOK_AWAY or at.distance_to(_from) > STEP_AWAY:
		cancel()
		return {}
	if now and now.blocked != "" and _time >= TAP:
		cancel()
		return now
	if now and _time >= _hold.hold:
		cancel()
		return now
	return {}


static func _find(what: Dictionary, actions: Array) -> Dictionary:
	for a: Dictionary in actions:
		if a.id == what.id and a.target == what.target and a.hold == what.hold:
			return a
	return {}
