extends Node
## Время суток — круг 0..6: 0 вечер, 1 сумерки, 2 ночь, 3 рассвет, 4 утро, 5 день, 6 — снова вечер; между ними плавно.
## Поверх времени — погода: clear, ясный день. Видна она только около полудня: sunny().
## Небо, свет и туман берёт отсюда mood/atmosphere.gd, а остальные (фонари, фары, материалы) — night(), day() и глобальные параметры шейдеров.

signal changed

enum { EVENING, DUSK, NIGHT, DAWN, MORNING, DAY }

const NAMES: Array[String] = ["Вечер", "Сумерки", "Ночь", "Рассвет", "Утро", "День"]
const START := 5.0 ## С какого времени начинается игра: пасмурный день
const ROUND := 6.0 ## Длина круга
const HOURS: Array[float] = [16.5, 17.5, 23.0, 31.333, 33.0, 36.5, 40.5] ## Который час в каждой точке круга, от полуночи прошлых суток
const RATE := 0.4 ## Скорость перехода, делений в секунду
const LONGEST := 3.0 ## Но не дольше, с

var time := START ## 0..6, 6 сразу становится нулём. Меняет go()
var clear := 0.0 ## 0 — пасмурно, 1 — ясно. Меняет go()
var wetness := 1.0:
	set(v):
		wetness = v
		RenderingServer.global_shader_parameter_set(&"wetness", v)
var shine := 1.0 ## Сила отражений на машине (vehicle/shine.gd)

var car: UazBody ## Машина, вокруг которой живёт мир: блики на дороге, трава, туман. Ставит bukhanka.gd
var live := false: ## На карте мир атмосферы (дорога), а не полигон со своим светом. Ставит atmosphere.gd
	set(v):
		live = v
		_tell_shaders()
var inside := false ## Смотрим из кабины или салона. Ставит player.gd

var _goal := START
var _clear_goal := 0.0
var _rate := RATE


func _process(delta: float) -> void:
	if time == _goal and clear == _clear_goal:
		return
	var left := way(time, _goal)
	var step := _rate * delta
	_put(_goal if absf(left) <= step else time + signf(left) * step, move_toward(clear, _clear_goal, RATE * delta))


func _put(new_time: float, new_clear: float) -> void:
	time = turn(new_time)
	clear = new_clear
	_tell_shaders()
	changed.emit()


func _tell_shaders() -> void:
	RenderingServer.global_shader_parameter_set(&"mood_night", night())
	RenderingServer.global_shader_parameter_set(&"mood_day", bright())


## Любое число — на круг 0..6.
func turn(v: float) -> float:
	v = fposmod(v, ROUND)
	return 0.0 if is_equal_approx(v, ROUND) else v


## Кратчайший путь по кругу со знаком. Ровно полкруга — вперёд, как идут сутки.
func way(from: float, to: float) -> float:
	var d := turn(to - from)
	return d - ROUND if d > ROUND * 0.5 + 0.001 else d


## Где машина в этом кадре, а не в шаге физики.
func car_at() -> Transform3D:
	return car.get_global_transform_interpolated()


## 0 — ещё светло, 1 — совсем темно. На рассвете 0,4: почти рассвело, но фонари и часть окон ещё горят.
func night() -> float:
	if time <= NIGHT:
		return smoothstep(0.6, 1.8, time)
	return lerpf(1.0, 0.4, smoothstep(2.15, 3.0, time)) if time < DAWN else lerpf(0.4, 0.0, smoothstep(3.0, 3.8, time))


## Насколько светлее вечера: утро 0,5, день 1. На полигоне всегда 0.
func day() -> float:
	if not live or time <= DAWN:
		return 0.0
	return smoothstep(3.0, 4.0, time) * 0.5 + smoothstep(4.0, 5.0, time) * 0.5 - smoothstep(5.0, 6.0, time)


## Ясный день, 0..1: в полдень — сколько ясности, к утру и вечеру её вес сходит на нет.
func sunny() -> float:
	return clear * smoothstep(1.0, 0.0, absf(way(time, DAY))) if live and clear > 0.0 else 0.0


## День для салона, окон и зеркал: 1 — пасмурный, 2 — ясный. Это же число — mood_day в шейдерах.
func bright() -> float:
	return day() + sunny()


## 0 — светлое время, 1 — от сумерек до рассвета.
func dark() -> float:
	return clampf(minf(time, MORNING - time), 0.0, 1.0)


## Время часами: «07:20».
func clock() -> String:
	var i := int(time)
	var m := roundi(lerpf(HOURS[i], HOURS[i + 1], time - i) * 60.0) % 1440
	return "%02d:%02d" % [m / 60, m % 60]


## Насколько мокрый асфальт, 0..1. На полигоне сухо.
func wet_road() -> float:
	return clampf(wetness, 0.0, 1.0) if live else 0.0


## Плавно перейти ко времени кратчайшим путём (или сразу). Погода без указания — пасмурная.
func go(to: float, now := false, to_clear := 0.0) -> void:
	_goal = turn(to)
	_clear_goal = clampf(to_clear, 0.0, 1.0)
	_rate = maxf(RATE, absf(way(time, _goal)) / LONGEST)
	if now:
		_put(_goal, _clear_goal)


func goal() -> float:
	return _goal


func clear_goal() -> float:
	return _clear_goal
