class_name CarWater
extends Node3D
## Машина и лужи: какое колесо в воде, насколько оно мокрое, и плеск. Брызги по тем же данным пускает car_spray.gd,
## мокрую шину рисует tire_look.gd. Где лужи — pools.gd. Каждый игрок считает сам: по сети ничего не идёт.

signal splash(i: int, power: float) ## Колесо въехало в лужу, 0..1 от скорости

const EDGE := Vector2(0.1, 0.35) ## Мельче первого — выехали, глубже второго — въехали: на рваном краю не трещит
const LEAVE := 0.12 ## и столько надо пробыть вне воды: колесо подпрыгивает, с
const PAUSE := 0.35 ## Между двумя плесками одного колеса, с
const QUIET := 0.5 ## После переноса машины плеска нет, с
const JUMP := 2.0 ## За один шаг физики машина столько не проедет: её переставили, м
const SLOW := 0.6 ## Тише этого вода под колесом не плещет, м/с
const FAST := 20.0 ## С этой скорости плеск полный, м/с
const DAMP := 0.25 ## Насколько сыра шина просто на мокрой дороге
const DRY := Vector2(120.0, 40.0) ## Сохнет, с: стоя и на ходу

## Громкость при полной силе, дБ: снаружи вплотную и из кабины (там звук ещё глушит шина Cabin)
const SPLASH_DB := Vector2(-3.0, -5.0)
const ROLL_DB := Vector2(-9.0, -13.0)

var pool := PackedFloat32Array([0, 0, 0, 0]) ## Лужа под колесом FL, FR, RL, RR, 0..1; 0, если колеса нет или оно в воздухе
var wet := PackedFloat32Array([0, 0, 0, 0]) ## Насколько мокрое колесо, 0..1

var _car: Bukhanka
var _inside := PackedByteArray([0, 0, 0, 0]) ## Колесо в луже
var _out := PackedFloat32Array([0, 0, 0, 0]) ## Сколько оно уже вне воды, с
var _since := PackedFloat32Array([9, 9, 9, 9]) ## После прошлого плеска, с
var _quiet := QUIET
var _last := Vector3.INF
var _hits: Array[AudioStreamPlayer3D] = []
var _rolls: Array[AudioStreamPlayer3D] = []
var _sounds: Array[AudioStream] = [preload("res://audio/splash_1.wav"), preload("res://audio/splash_2.wav"), preload("res://audio/splash_3.wav")]

@onready var _engine: EngineSound = $"../EngineSound"


func _ready() -> void:
	_car = get_parent()
	await _car.ready # места колёс машина узнаёт в своём _ready
	for i in Bukhanka.WHEEL_COUNT:
		var at := Bukhanka.FRAME * (_car._hub[i] + Vector3.DOWN * 0.3)
		_hits.append(EngineSound.make(self, null, at))
		_rolls.append(EngineSound.make(self, preload("res://audio/water_roll.wav"), at))
	splash.connect(_hit)


## Сила плеска: шагом почти ничего, дальше растёт со скоростью.
static func splash_power(speed: float) -> float:
	return clampf((absf(speed) - SLOW) / (FAST - SLOW), 0.0, 1.0)


func _physics_process(dt: float) -> void:
	var at := _car.global_position
	if at.distance_squared_to(_last) > JUMP * JUMP:
		_quiet = QUIET
	_last = at
	_quiet = maxf(_quiet - dt, 0.0)
	var f := _car.frame()
	var moving := clampf(absf(_car.speed) / 3.0, 0.0, 1.0)
	var least := DAMP * Mood.wet_road()
	for i in Bukhanka.WHEEL_COUNT:
		var here := _car.has_wheel(i)
		var water := 0.0
		if here and _car.on_ground[i]:
			water = Pools.depth(f * (_car._hub[i] + Vector3.UP * (_car.travel[i] - _car._radius(i))))
		pool[i] = water
		_since[i] += dt
		if water > EDGE.y:
			_out[i] = 0.0
			if not _inside[i]:
				_inside[i] = 1
				var power := splash_power(_car.speed)
				if power > 0.0 and _quiet == 0.0 and _since[i] > PAUSE:
					_since[i] = 0.0
					splash.emit(i, power)
		elif water > EDGE.x:
			_out[i] = 0.0
		else:
			_out[i] += dt
			if _out[i] > LEAVE:
				_inside[i] = 0
		if not here:
			wet[i] = 0.0
		elif water > 0.0:
			wet[i] = minf(maxf(wet[i], least) + absf(_car.omega[i]) / TAU * water * dt, 1.0)
		else:
			wet[i] = maxf(wet[i] - dt / lerpf(DRY.x, DRY.y, moving), least)


func _process(_delta: float) -> void:
	var v := absf(_car.speed)
	for i in _rolls.size():
		var power := pool[i] * clampf((v - SLOW) / 16.0, 0.0, 1.0) ** 0.8
		# у колёс разные места петли, иначе они гудят хором
		EngineSound.loop(_rolls[i], _loud(ROLL_DB), power if power >= 0.01 else 0.0, lerpf(0.8, 1.15, clampf(v / 22.0, 0.0, 1.0)), randf() * 2.9)
		_place(_rolls[i])


func _hit(i: int, power: float) -> void:
	var p := _hits[i]
	p.stream = _sounds.pick_random()
	p.pitch_scale = lerpf(1.12, 0.92, power) * randf_range(0.94, 1.06) # быстрее — больше воды, звук ниже
	p.volume_db = _loud(SPLASH_DB) + linear_to_db(power ** 0.75)
	_place(p)
	p.play()


func _loud(db: Vector2) -> float:
	return db.y if _engine.inside else db.x


## Потолок равен громкости: иначе колесо под сиденьем звучало бы громче мотора.
func _place(p: AudioStreamPlayer3D) -> void:
	EngineSound.seat(p, _engine.inside, _engine.inside)
	p.max_db = p.volume_db
