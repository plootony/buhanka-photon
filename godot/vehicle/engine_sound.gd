class_name EngineSound
extends Node3D
## Звуки мотора: холостые и высокие обороты с плавным переходом, стартер, глушение, свист ремня, стук, кипение.
## Работает у всех игроков по тем же данным, что и приборы, по сети ничего не шлёт.
## Сами звуки делает tools/make_sounds.py. Сила каждого — чистая функция ниже.

const EngineSmoke := preload("res://vehicle/engine_smoke.gd")

## Обороты, на которых сделаны петли (как в tools/make_sounds.py).
const LOW_RPM := 800.0
const HIGH_RPM := 2400.0
const KNOCK_RPM := 1500.0
const BLEND := Vector2(1100.0, 2100.0) ## Между ними холостая петля сменяется высокой
const CRANK_TIME := 0.7 ## Сколько крутит стартер, с
const CRANK_RPM := 300.0 ## С каких оборотов мотор подхватывает
const ANSWER := 0.4 ## Столько ждём ответа владельца машины после того, как додержали, с
const ROLLING := 0.5 ## Быстрее и на передаче мотор заводится от колёс, без стартера, м/с
const SETTLE := 1.0 ## Первую секунду чужой машины её состояние ещё приходит: это не запуск и не глушение, с

## Громкость звуков снаружи вплотную, дБ.
const VOLUME := {&"engine_low": -7.0, &"engine_high": -9.0, &"starter": -9.0, &"stall": -5.0, &"click": 0.0,
	&"belt": -15.0, &"knock": -4.0, &"boil": -11.0}
const REACH := 120.0 ## Дальше не слышно, м
const NEAR := 7.0 ## До этого расстояния звук в полную громкость, м
## Кабина и салон (в осях машины): камера внутри слышит мотор через кожух, глуше и тише.
const CABIN := AABB(Vector3(-0.97, 0.6, -2.25), Vector3(1.94, 1.45, 4.15))
const CABIN_BUS := &"Cabin"
const CABIN_CUTOFF := 1100.0 ## Гц
const CABIN_VOLUME := -4.0 ## дБ
const INSIDE_VOLUME := -7.0 ## И через открытый кожух: у самого мотора Godot играет громче, чем в паре метров, дБ

var inside := false ## Слушаем из кабины или салона

var _car: Bukhanka
var _players := {}
var _was_on := false
var _age := 0.0
var _crank := 0.0  ## сколько ещё крутит стартер
var _tried := 0.0  ## сколько уже крутит его водитель, пока мотор не схватил; слышит только он сам
var _let_go := 0.0 ## и сколько назад отпустил
var _run := 0.0    ## 0..1: мотор слышно
var _rpm := CRANK_RPM
var _gas := 0.0


func _ready() -> void:
	_car = get_parent()
	_add_cabin_bus()
	for id: StringName in VOLUME:
		var p := make(self, load("res://audio/%s.wav" % id))
		p.name = id
		p.max_db = 0.0
		p.volume_db = VOLUME[id]
		_players[id] = p


## Шина с фильтром одна на все машины.
static func _add_cabin_bus() -> void:
	if AudioServer.get_bus_index(CABIN_BUS) >= 0:
		return
	var at := AudioServer.bus_count
	AudioServer.add_bus(at)
	AudioServer.set_bus_name(at, CABIN_BUS)
	AudioServer.set_bus_volume_db(at, CABIN_VOLUME)
	var filter := AudioEffectLowPassFilter.new()
	filter.cutoff_hz = CABIN_CUTOFF
	AudioServer.add_bus_effect(at, filter)


# ---------------------------------------------------------------- Общее для звуков машины: ещё car_sound.gd и car_water.gd

static func make(host: Node3D, stream: AudioStream, at := Vector3.ZERO) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = NEAR
	p.max_distance = REACH
	p.position = at
	host.add_child(p)
	return p


## Петля играет, пока её слышно: запускаем и останавливаем один раз, дальше меняем только громкость и высоту.
static func loop(p: AudioStreamPlayer3D, db: float, power: float, pitch: float, from := 0.0) -> void:
	if power < 0.001:
		if p.playing:
			p.stop()
		return
	p.volume_db = db + linear_to_db(power)
	p.pitch_scale = pitch
	if not p.playing:
		p.play(from)


## muffled — звук глушит кабина, from_inside — слушаем изнутри: он под боком, а не в одном ухе.
static func seat(p: AudioStreamPlayer3D, muffled: bool, from_inside: bool) -> void:
	p.bus = CABIN_BUS if muffled else &"Master"
	p.panning_strength = 0.3 if from_inside else 1.0


# ---------------------------------------------------------------- Сила звуков, 0..1

## Громкость холостой и высокой петли. С газом мотор вдвое громче, чем на сбросе.
static func engine_mix(rpm: float, gas: float) -> Vector2:
	var t := clampf(inverse_lerp(BLEND.x, BLEND.y, rpm), 0.0, 1.0) * PI / 2.0
	return Vector2(cos(t), sin(t)) * lerpf(0.5, 1.0, clampf(gas, 0.0, 1.0))


## Стук: тише всего у порога, громче всего у мотора, который вот-вот заклинит.
static func knock_power(health: float, running: bool) -> float:
	return clampf(1.0 - health / EngineState.KNOCKS, 0.0, 1.0) if running else 0.0


static func belt_power(slip: float, running: bool) -> float:
	return clampf(slip, 0.0, 1.0) if running else 0.0


## Кипит столько же, сколько парит, но слышно с самого начала.
static func boil_power(temp: float, has_engine: bool) -> float:
	return sqrt(EngineSmoke.steam_power(temp, has_engine))


## Нужен ли стартер, или мотор раскрутят колёса.
static func needs_starter(gear: int, speed: float) -> bool:
	return gear == 0 or absf(speed) < ROLLING


# ---------------------------------------------------------------- Проигрывание

func _process(delta: float) -> void:
	_age += delta
	var on := _car.engine_on
	if not on:
		_try_starter(delta)
	if on != _was_on:
		_was_on = on
		if _car.sync.has_authority() or _age > SETTLE:
			_switched(on)
	_crank = maxf(_crank - delta, 0.0)
	var heard := on and _crank == 0.0
	_run = move_toward(_run, 1.0 if heard else 0.0, delta / 0.12)
	if heard:
		_rpm = lerpf(_rpm, maxf(_car.engine_rpm, CRANK_RPM), 1.0 - exp(-14.0 * delta))
		_gas = lerpf(_gas, _car.net_throttle, 1.0 - exp(-10.0 * delta))
	var mix := engine_mix(_rpm, _gas) * _run
	_loop(&"engine_low", mix.x, _rpm / LOW_RPM)
	_loop(&"engine_high", mix.y, _rpm / HIGH_RPM)
	_loop(&"knock", knock_power(_car.engine_health(), heard), _rpm / KNOCK_RPM)
	_loop(&"belt", belt_power(_car.belt_slip(), heard), lerpf(0.92, 1.12, clampf(_rpm / 4000.0, 0.0, 1.0)))
	_loop(&"boil", boil_power(_car.engine_temp(), _car.has_part(Bukhanka.Part.ENGINE)), 1.0)
	_place()


## Водитель держит стартер: звук идёт сразу и по кругу. Отпустил, а мотор так и не схватил, — обрывается.
func _try_starter(delta: float) -> void:
	var me := Net.local_player as NetPlayer
	if me != null and me.net_vehicle_id == _car.net_vid and me.is_cranking():
		_tried += delta
		_let_go = 0.0
		if not _player(&"starter").playing:
			_player(&"starter").play()
	elif _tried > 0.0:
		_let_go += delta
		if _let_go > ANSWER:
			_tried = 0.0
			_player(&"starter").stop()


func _switched(on: bool) -> void:
	var tried := _tried
	_tried = 0.0
	if tried == 0.0:
		_player(&"starter").stop()
	if not on:
		_crank = 0.0
		_player(&"stall").play()
		return
	_player(&"stall").stop()
	if needs_starter(_car.gear, _car.speed):
		_crank = maxf(CRANK_TIME - tried, 0.1)
		_rpm = CRANK_RPM
		if tried == 0.0:
			_player(&"starter").play()
	else:
		_rpm = maxf(_car.engine_rpm, CRANK_RPM)


## Аккумулятор сел: реле щёлкает, а стартер не крутит.
func click() -> void:
	_player(&"click").play()


## Водитель пробует завести, а стартер отказывает. Слышит только он: до других отказ не доходит.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"hands") and not _car.engine_on and _car.is_my_drive() \
			and not _car._keys_taken() and _car.missing_for_engine() == "" and _car.starter_refusal() != "" and needs_starter(_car.gear, _car.speed):
		click()


func _player(id: StringName) -> AudioStreamPlayer3D:
	return _players[id]


func _loop(id: StringName, power: float, pitch: float) -> void:
	loop(_player(id), VOLUME[id], power, pitch)


## Слушает текущая камера, поэтому вид от третьего лица и свободная камера получаются сами.
func _place() -> void:
	var camera := get_viewport().get_camera_3d()
	inside = camera != null and CABIN.has_point(_car.seen().affine_inverse() * camera.global_position)
	for p: AudioStreamPlayer3D in _players.values():
		seat(p, inside and not _car.is_bay_open(), inside)
		p.max_db = INSIDE_VOLUME if inside else 0.0
