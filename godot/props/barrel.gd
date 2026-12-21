class_name Barrel
extends RigidBody3D
## Лёгкая бочка змейки: её можно сбивать. Двигает бочку тот, чья машина рядом:
## тогда удар считается на одном компьютере, а остальные видят результат.

@onready var sync: Node = $FusionSharedReplicator

var net_ready := true ## Fusion нужен хотя бы один параметр в списке

var _timer := randf() * 0.2


func _ready() -> void:
	sync.authority_requested.connect(func(_id: int) -> bool: return true)


func _physics_process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.2
	if sync.has_authority() or Net.local_id() == 0:
		return
	if sync.get_owner_id() == 0 and Net.is_master():
		sync.want_authority(true)
		return
	for bus: Bukhanka in get_tree().get_nodes_in_group(&"vehicles"):
		if bus.sync.has_authority() and bus.net_seats[0] != 0 and bus.global_position.distance_to(global_position) < 12.0:
			sync.want_authority(true)
