class_name CarSound
extends Node3D
## Шины по мокрому, ветер и щелчки реле поворотников. Мотор и шина Cabin, которая глушит звук в кабине, — в engine_sound.gd.

const LOUD := {&"tires_wet": -15.0, &"wind": -17.0} ## дБ
## Поправка снаружи и в кабине, дБ: так шины и ветер к мотору относятся, как в проекте атмосферы
const VIEW_GAIN := Vector2(7.0, -5.0)
const RELAY := Vector3(0.3, 1.3, 1.5) ## За щитком
const RELAY_DB := -18.0
const CLICK := {true: preload("res://audio/relay_on.wav"), false: preload("res://audio/relay_off.wav")}
const RELAY_REACH := 6.0 ## Дальше не слышно, м

var _car: Bukhanka
var _loops := {}
var _in := 0.0
var _relay := AudioStreamPlayer3D.new()

@onready var _engine: EngineSound = $"../EngineSound"


func _ready() -> void:
	_car = get_parent()
	for id: StringName in LOUD:
		_loops[id] = EngineSound.make(self, load("res://audio/%s.wav" % id), Vector3(0, 0.6, 0))
		_loops[id].max_db = 0.0
	_relay.position = RELAY
	_relay.unit_size = 1.0
	_relay.volume_db = RELAY_DB
	_relay.max_db = RELAY_DB
	_relay.max_distance = RELAY_REACH
	add_child(_relay)
	($"../Lights" as CarLights).relay.connect(_click)


func _process(delta: float) -> void:
	_in = move_toward(_in, float(_engine.inside), delta * 20.0)
	var v := absf(_car.speed)
	var roll := clampf(v / 22.0, 0.0, 1.0)
	_play(&"tires_wet", roll ** 1.3 * Mood.wet_road() * _grip(), lerpf(0.7, 1.1, roll))
	_play(&"wind", clampf(v / 28.0, 0.0, 1.0) ** 1.8, lerpf(0.75, 1.15, roll))


## Доля колёс, которые катятся по твёрдому.
func _grip() -> float:
	var n := 0.0
	for i in Bukhanka.WHEEL_COUNT:
		n += float(_car.on_hard(i))
	return n / Bukhanka.WHEEL_COUNT


func _play(id: StringName, power: float, pitch: float) -> void:
	EngineSound.seat(_loops[id], _engine.inside, _engine.inside)
	EngineSound.loop(_loops[id], LOUD[id] + lerpf(VIEW_GAIN.x, VIEW_GAIN.y, _in), power, pitch)


func _click(on: bool) -> void:
	_relay.stream = CLICK[on]
	_relay.play()
