class_name SkyClock
extends Node3D
## Время суток и ясность, одни на всю комнату. Меняет его хозяин комнаты (панель F1), у остальных Mood плавно идёт туда же,
## а опоздавший сразу видит нужное. Сырость и цвет сюда не входят: они у каждого свои.

@onready var sync: Node = $FusionSharedReplicator

var net_time := -1.0 ## К какому времени идём (Mood.goal). Меньше нуля — из сети ещё не пришло
var net_clear := 0.0 ## К какой ясности (Mood.clear_goal)

var _known := false
var _timer := 0.0


func _ready() -> void:
	sync.authority_requested.connect(func(_id: int) -> bool: return true)


func _process(delta: float) -> void:
	if sync.has_authority():
		net_time = Mood.goal()
		net_clear = Mood.clear_goal()
		_known = true
		return
	if net_time >= 0.0 and not (_known and is_equal_approx(net_time, Mood.goal()) and is_equal_approx(net_clear, Mood.clear_goal())):
		Mood.go(net_time, not _known, net_clear)
		_known = true
	_timer -= delta
	if _timer <= 0.0: # прежний хозяин вышел
		_timer = 1.0
		if _known and Net.is_master():
			sync.want_authority(true)
