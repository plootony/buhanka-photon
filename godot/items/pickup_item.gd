class_name PickupItem
extends RigidBody3D
## Предмет, который можно поднять, бросить, положить в салон и передать другому игроку.
## FusionSharedReplicator, режим Transaction, Root Replication = Auto (forecast).
##
## Правило: предмет двигает только его владелец.
##   - Поднять: если предмет ничей — забираем сразу (want_authority(true)),
##     если чей-то и лежит — владелец отдаёт по запросу, если в руках — не отдаёт.
##   - Передать: держащий пишет net_holder = другой игрок и отпускает владение,
##     новый держатель видит себя в net_holder и забирает предмет.
##   - Положить в салоне: предмет «приклеивается» к машине (net_vehicle + локальная позиция).

const ActionHold := preload("res://interaction/action_hold.gd")

@export var display_name := "предмет"

@onready var sync: Node = $FusionSharedReplicator
@onready var use_area: Interactable = $Use

# --- Реплицируемые свойства ---
var net_holder_id := 0   ## номер игрока, у которого предмет в руках
var net_vehicle_id := 0  ## номер машины, в салоне которой лежит предмет
var net_local_pos := Vector3.ZERO
var net_local_rot := Quaternion.IDENTITY

## Удобный доступ к тем же полям через узлы. Держатель вышел из игры — вернётся null.
var net_holder: Node:
	get:
		return Net.player_by_id(net_holder_id)
	set(v):
		net_holder_id = v.player_id() if v else 0
var net_vehicle: Node:
	get:
		return Net.vehicle_by_id(net_vehicle_id)
	set(v):
		net_vehicle_id = v.net_vid if v else 0

var _want_pickup := false
var _orphan_timer := 0.0


func _ready() -> void:
	add_to_group("items")
	process_priority = 20  # после игрока: предмет в руке не отстаёт на кадр
	collision_layer = Net.LAYER_ITEMS
	collision_mask = Net.LAYER_WORLD | Net.LAYER_ITEMS
	sync.authority_requested.connect(_on_authority_requested)
	sync.authority_changed.connect(_on_authority_changed)
	sync.authority_response.connect(_on_authority_response)


func _physics_process(delta: float) -> void:
	var me := Net.local_player
	_orphan_tick(delta)
	# Мне передали предмет, а прежний владелец его отпустил — забираю.
	if me and net_holder == me and not sync.has_authority() and sync.get_owner_id() == 0:
		sync.want_authority(true)
	_update_attached()
	_float_in_mud()


## Предмет не тонет в грязи с головой: лежит на ней, чуть утопая.
func _float_in_mud() -> void:
	if freeze or not sync.has_authority():
		return
	var c := to_global(center_of_mass)
	var mud := MudField.under(get_tree(), c)
	if mud == null:
		return
	var depth := mud.surface(c.x, c.z) + 0.03 - c.y
	if depth > 0.0:
		linear_velocity = Vector3(linear_velocity.x * 0.9, clampf(depth * 6.0, 0.0, 1.5), linear_velocity.z * 0.9)
		angular_velocity *= 0.9


## Владелец вышел из игры: ничей предмет подбирает мастер-клиент, иначе он зависнет.
## Предмет, который передают из рук в руки, не трогаем: у него живой net_holder.
func _orphan_tick(delta: float) -> void:
	_orphan_timer += delta
	if _orphan_timer < 1.0:
		return
	_orphan_timer = 0.0
	if sync.has_authority() and not freeze and Land.lost(to_global(center_of_mass)): # утонул или провалился — на берег
		global_position += Land.ashore(to_global(center_of_mass)) - to_global(center_of_mass)
		linear_velocity = Vector3.ZERO
	if Net.local_id() == 0 or is_instance_valid(net_holder):
		return
	if sync.has_authority():
		net_holder = null
	elif sync.get_owner_id() == 0 and Net.is_master():
		sync.want_authority(true)


func _process(_delta: float) -> void:
	# Визуально ставим каждый кадр: в руке или в салоне.
	_update_attached()


# ---------------------------------------------------------------- Interactable

func get_actions(player: Node, it: Interactable) -> Array:
	if is_instance_valid(net_holder):
		return [ActionHold.note("%s у %s" % [display_name, net_holder.net_nickname], it)]
	if not _in_reach(player):
		return []
	return [ActionHold.make(&"take", ActionHold.USE, "взять %s" % display_name, 0.0, "Руки заняты" if player.net_held else "", it)]


func perform(player: Node, _it: Interactable, _id: StringName) -> void:
	if is_instance_valid(net_holder) or player.net_held != null or not _in_reach(player):
		return
	if sync.has_authority():
		_take(player)
	else:
		_want_pickup = true
		sync.want_authority(true)


## Вещи из салона снаружи берут только через открытую дверь.
func _in_reach(player: Node) -> bool:
	return not is_instance_valid(net_vehicle) or net_vehicle.can_reach_salon(player)


# ---------------------------------------------------------------- Действия держащего

func drop(player: Node) -> void:
	if not sync.has_authority():
		return
	net_holder = null
	player.net_held = null
	var bus: Bukhanka = player.vehicle()
	var drop_point: Vector3 = player.hand_transform().origin
	if bus:
		# Кладём в салон: дальше предмет едет вместе с машиной.
		net_vehicle = bus
		# Ставим ровно на пол салона и не даём положить предмет «сквозь стену».
		var turn := (bus.seen().basis.inverse() * global_basis).orthonormalized()
		turn = Basis(Quaternion(turn.y, Vector3.UP)) * turn
		var room := Transform3D(turn, Vector3.ZERO) * rest_box()
		var local := bus.seen().affine_inverse() * drop_point  # рука стоит там, где машина видна
		var box: AABB = bus.cargo_bounds
		net_local_pos = Vector3(
			clampf(local.x, box.position.x - room.position.x, box.end.x - room.end.x),
			rest_height(bus),
			clampf(local.z, box.position.z - room.position.z, box.end.z - room.end.z))
		net_local_rot = turn.get_rotation_quaternion()
	else:
		net_vehicle = null
		global_position = drop_point
		linear_velocity = player.velocity + (-player.hand_transform().basis.z) * 2.0
	_apply_physics_state()


## Высота, на которой предмет стоит на полу салона.
func rest_height(bus: Bukhanka) -> float:
	return bus.FLOOR_Y - rest_box().position.y


## Рамка предмета в его осях. Детали машины переопределяют.
func rest_box() -> AABB:
	return ($Mesh as MeshInstance3D).get_aabb()


## Только что созданную деталь отдаём в руки тому, кто её снял. Место, куда она ляжет,
## если он не возьмёт (вышел из игры или занял руки), должно быть задано заранее.
func deliver(player_id: int) -> void:
	net_holder_id = player_id
	if player_id != Net.local_id():
		await Net.settle_authority()  # держатель должен дойти до остальных раньше, чем пропадёт владелец
		if is_inside_tree() and sync.has_authority() and net_holder_id == player_id:
			sync.want_authority(false)
	else:
		_receive_in_hands(Net.local_player)


func give_to(target: Node) -> void:
	if not sync.has_authority():
		return
	net_holder = target
	net_vehicle = null
	# Отпускаем владение: предмет станет «ничьим», и его заберёт target.
	sync.want_authority(false)


# ---------------------------------------------------------------- Владение

## Предмет назначен мне. Если руки успели занять, он остаётся лежать.
func _receive_in_hands(me: Node) -> void:
	if me.net_held == null or me.net_held == self:
		_take(me)
	else:
		net_holder = null
		_apply_physics_state()


func _take(player: Node) -> void:
	net_holder = player
	net_vehicle = null
	player.net_held = self
	_apply_physics_state()


func _on_authority_requested(requester_id: int) -> bool:
	# Лежащий предмет отдаём любому, из рук не отдаём никому, кроме того, кому передали.
	if not is_instance_valid(net_holder):
		return true
	return net_holder.sync.get_owner_id() == requester_id


func _on_authority_response(accepted: bool) -> void:
	if not accepted and not sync.has_authority():
		_want_pickup = false
		sync.want_authority(false)


func _on_authority_changed(has_auth: bool) -> void:
	if not has_auth:
		return
	# Обнулённое в тот же миг поле до других не доходит (Fusion 3.0.0): у них предмет
	# оставался бы «лежать в салоне». Поэтому меняем поля чуть позже.
	await Net.settle_authority()
	if not is_inside_tree() or not sync.has_authority():
		return
	var me := Net.local_player
	if _want_pickup and me and not is_instance_valid(net_holder) and me.net_held == null:
		_take(me)
	elif me and net_holder == me:
		_receive_in_hands(me)  # мне передали
	_want_pickup = false
	_apply_physics_state()


# ---------------------------------------------------------------- Привязка к руке и машине

func _update_attached() -> void:
	if is_instance_valid(net_holder):
		global_transform = held_transform(net_holder.hand_transform())
	elif is_instance_valid(net_vehicle):
		global_transform = (net_vehicle as Bukhanka).seen() * Transform3D(Basis(net_local_rot), net_local_pos)
	_apply_physics_state()


## Как предмет лежит в руке. Детали машины переопределяют.
func held_transform(hand: Transform3D) -> Transform3D:
	return hand


func _apply_physics_state() -> void:
	var attached := is_instance_valid(net_holder) or is_instance_valid(net_vehicle)
	# В руке или в салоне физика выключена и коллизий нет, чтобы не толкать машину.
	# Свободный предмет падает у владельца, у остальных его ведёт forecast Fusion.
	freeze = attached
	# Привязанный стоит точно по кадру, свободный сглаживается между шагами физики.
	var mode := PHYSICS_INTERPOLATION_MODE_OFF if attached else PHYSICS_INTERPOLATION_MODE_INHERIT
	if physics_interpolation_mode != mode:
		physics_interpolation_mode = mode
		reset_physics_interpolation()
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var mine: bool = sync.has_authority()
	gravity_scale = 1.0 if mine else 0.0  # чужую копию ведёт сеть, иначе она проваливается в землю
	collision_layer = 0 if attached else Net.LAYER_ITEMS
	collision_mask = 0 if attached or not mine else Net.LAYER_WORLD | Net.LAYER_ITEMS
	# Предмет в руке не должен перекрывать луч взаимодействия.
	use_area.collision_layer = 0 if is_instance_valid(net_holder) else Net.LAYER_INTERACT
