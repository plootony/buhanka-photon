class_name NetPlayer
extends CharacterBody3D
## Сетевой персонаж (FusionSharedReplicator, режим Player Attached).
##
## Корневой трансформ НЕ реплицируется автоматически (Root Replication = None):
## снаружи в сеть идёт net_world_pos, внутри машины — net_local_pos
## (координаты салона). Так пассажир стоит ровно в салоне на любом клиенте,
## как бы ни сглаживалась сама машина.
##
## Тело (CharacterBody3D) — это физика: снаружи в мире, внутри — в отсеке салона.
## Visual (top_level) — то, что видно, и камера: каждый кадр ставится
## в мир, в салон едущей машины или на сиденье.

@export var walk_speed := 3.5
@export var run_speed := 6.0
@export var jump_velocity := 4.5
@export var mouse_sensitivity := 0.0025
@export var head_height := 1.6
@export var seated_head_height := 0.66
## Потолок салона низкий (около 1,25 м), поэтому внутри ходим пригнувшись.
@export var body_height := 1.75
@export var salon_body_height := 1.1
@export var salon_head_height := 0.98

const ActionHold := preload("res://interaction/action_hold.gd")
const KEYS: Array[StringName] = [ActionHold.USE, ActionHold.HANDS, ActionHold.EXTRA, ActionHold.DROP, &"respawn", &"reset_mud"]
const HEAVY_KG := 60.0 ## Тяжелее — идём медленно

@onready var sync: Node = $FusionSharedReplicator
@onready var visual: Node3D = $Visual
@onready var head: Node3D = $Visual/Head
@onready var camera: Camera3D = $Visual/Head/Camera3D
@onready var ray: RayCast3D = $Visual/Head/Camera3D/InteractRay
@onready var hand: Marker3D = $Visual/Head/Camera3D/Hand
@onready var name_label: Label3D = $Visual/NameLabel
@onready var mannequin: Mannequin = $Visual/Mannequin
@onready var shape: CollisionShape3D = $Shape
@onready var self_use: Interactable = $Visual/PlayerUse

# --- Реплицируемые свойства ---
var net_vehicle_id := 0             ## номер машины, в которой персонаж (0 — снаружи)
var net_world_pos := Vector3.ZERO   ## позиция в мире, когда снаружи (сглаживаем сами)
var net_local_pos := Vector3.ZERO   ## позиция в салоне, когда внутри (сглаживаем сами)
var net_yaw := 0.0                  ## снаружи — мировой, внутри — относительно машины (сглаживаем сами)
var net_pitch := 0.0                ## (сглаживаем сами)
var net_seat := -1                  ## номер сиденья в net_vehicle или -1
var net_nickname := "":
	set(v):
		net_nickname = v
		if is_node_ready():
			name_label.text = v

## Машина, в которой персонаж, или null.
var net_vehicle: Node:
	get:
		return Net.vehicle_by_id(net_vehicle_id)
	set(v):
		net_vehicle_id = v.net_vid if v else 0
## Предмет в руках. Заполняется только у самого игрока, в сеть не идёт:
## остальные узнают держателя из net_holder_id предмета.
var net_held: Node = null

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _spawned := false
# Сглаженные значения чужого игрока и машина, к которой они относятся.
var _smooth_pos := Vector3.ZERO
var _smooth_yaw := 0.0
var _smooth_pitch := 0.0
var _smooth_vehicle := -1
var _smooth_seated := false
var _is_local := false
var _focus: Interactable = null
var _pending_bus: Bukhanka = null
var _pending_seat := -1
var _pending_timer := 0.0
var _hold := ActionHold.new()
var _actions := []          ## что можно сделать прямо сейчас, не больше одного действия на клавишу
var _mouse_grabbed := false
var _focus_time := 0        ## когда окно получило фокус, мс
var _install_timer := 0.0   ## ждём, пока владелец машины подтвердит установку детали


func _ready() -> void:
	add_to_group("players")
	shape.shape = shape.shape.duplicate()  # высота своя у каждого игрока
	visual.top_level = true
	camera.current = false
	ray.enabled = false
	ray.add_exception(self_use)
	sync.spawned.connect(_on_spawned)


func _on_spawned() -> void:
	_spawned = true
	_is_local = sync.has_authority()
	if _is_local:
		Net.local_player = self
		net_nickname = Net.nickname
		net_world_pos = global_position
		camera.current = true
		ray.enabled = true
		name_label.visible = false
		mannequin.visible = false  # себя изнутри не видим
		_grab_mouse(true)
	name_label.text = net_nickname
	_apply_layers()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_local:
		return
	if event.is_action_pressed(&"hands"):
		if not _mouse_grabbed:
			_grab_mouse(true)
			return  # этот щелчок только вернул мышь в игру
		if Time.get_ticks_msec() - _focus_time < 250:
			return  # а этот — окно
	if event is InputEventMouseMotion and _mouse_grabbed:
		net_yaw = wrapf(net_yaw - event.relative.x * mouse_sensitivity, -PI, PI)
		net_pitch = clampf(net_pitch - event.relative.y * mouse_sensitivity, -1.4, 1.4)
	elif event.is_action_pressed(&"ui_cancel"):
		_grab_mouse(not _mouse_grabbed)
	else:
		for key in KEYS:
			if event.is_action_pressed(key):
				_perform(_hold.press(key, _actions, _spot()))
			elif event.is_action_released(key):
				_perform(_hold.release(key, _actions))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_hold.cancel()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focus_time = Time.get_ticks_msec()


## Свой признак, а не Input.mouse_mode: без окна (--headless) режим мыши не меняется.
func _grab_mouse(on: bool) -> void:
	_mouse_grabbed = on
	_hold.cancel()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func _physics_process(delta: float) -> void:
	if not _spawned:
		return
	if _is_local:
		_local_tick(delta)
	else:
		_remote_tick()


func _process(delta: float) -> void:
	if _spawned:
		_smooth_remote(delta)
		_place_visual()


# ---------------------------------------------------------------- Публичное API (зовут Interactable)

func vehicle() -> Bukhanka:
	return net_vehicle as Bukhanka


func is_in_vehicle(bus: Node = null) -> bool:
	return net_vehicle != null and (bus == null or net_vehicle == bus)


func player_id() -> int:
	return sync.get_owner_id()


func is_holding() -> bool:
	return get_tree().get_nodes_in_group(&"items").any(func(i): return i.net_holder == self)


func hand_transform() -> Transform3D:
	return hand.global_transform


## Залезть в салон через дверь: тело переносится в отсек, в сеть уходит позиция в салоне.
func enter_vehicle(bus: Bukhanka, local_pos: Vector3) -> void:
	net_yaw = wrapf(net_yaw - _yaw_of(bus.global_basis), -PI, PI)
	net_local_pos = local_pos
	net_vehicle = bus
	global_position = bus.local_to_interior(local_pos)
	velocity = Vector3.ZERO
	_apply_layers()


## Выйти из машины в точку world_pos.
func exit_vehicle(world_pos: Vector3) -> void:
	var bus := vehicle()
	if bus == null:
		return
	if net_seat >= 0:
		bus.request_seat(-1, player_id())
	net_yaw = wrapf(net_yaw + _yaw_of(bus.global_basis), -PI, PI)
	net_seat = -1
	net_world_pos = world_pos
	net_vehicle = null
	global_position = world_pos
	velocity = bus.linear_velocity  # выпрыгнул на ходу — летишь со скоростью машины
	_apply_layers()


## Попросить сиденье. Садимся, только когда владелец машины подтвердит.
func request_seat(bus: Bukhanka, seat: int) -> void:
	_pending_bus = bus
	_pending_seat = seat
	_pending_timer = 2.0
	bus.request_seat(seat, player_id())


func stand_up() -> void:
	var bus := vehicle()
	if bus == null or net_seat < 0:
		return
	var seat := net_seat
	bus.request_seat(-1, player_id())
	net_seat = -1
	if Bukhanka.CAB_SEAT_EXIT_DOOR.has(seat):
		exit_vehicle(bus.door_outside_world(Bukhanka.CAB_SEAT_EXIT_DOOR[seat]))
	else:
		net_local_pos = bus.seat_stand_local(seat)
		global_position = bus.local_to_interior(net_local_pos)
		_apply_layers()


## Поставить деталь из рук. Она исчезнет, когда владелец машины подтвердит.
func install_held(bus: Bukhanka, slot: int) -> void:
	if _install_timer > 0.0:
		return
	_install_timer = 2.0
	bus.request_attach(slot, net_held.net_part, net_held.net_tire, player_id())


func on_attach_result(why: String) -> void:
	_install_timer = 0.0
	if why != "":
		_hud_toast(why)
	elif net_held is CarPart:
		var item := net_held
		net_held = null
		get_tree().get_first_node_in_group(&"spawner").despawn(item)


# ---------------------------------------------------------------- Взаимодействие игрок-игрок

func get_actions(player: Node, it: Interactable) -> Array:
	var out := [ActionHold.make(&"pat", ActionHold.EXTRA, "похлопать по плечу", 0.0, "", it)]
	if player.net_held != null:
		out.append(ActionHold.make(&"give", ActionHold.USE, "передать %s" % player.net_held.display_name, 0.0, "У игрока заняты руки" if is_holding() else "", it))
	return out


func perform(player: Node, _it: Interactable, id: StringName) -> void:
	if id == &"give":
		player.net_held.give_to(self)
		player.net_held = null
	else:
		# Пример RPC игроку: выполнится у владельца этого персонажа.
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_tap_shoulder, Net.nickname)


@rpc("any_peer")
func rpc_tap_shoulder(from_name: String) -> void:
	_hud_toast("%s хлопает вас по плечу" % from_name)


# ---------------------------------------------------------------- Локальный игрок

func _local_tick(delta: float) -> void:
	var bus := vehicle()
	_install_timer = maxf(_install_timer - delta, 0.0)
	_resolve_pending_seat(delta)
	_check_seat_still_mine()
	if net_seat >= 0 and bus:
		# Сидим: тело стоит в отсеке у сиденья, коллизии выключены.
		velocity = Vector3.ZERO
		global_position = bus.local_to_interior(bus.seat_local(net_seat).origin)
		# Сразу держим в сети точку, где встанем: у других не будет рывка через пол.
		net_local_pos = bus.seat_stand_local(net_seat)
	else:
		_walk(delta)
		if bus:
			net_local_pos = bus.interior_to_local(global_position)
		else:
			net_world_pos = global_position
	_update_actions()
	_perform(_hold.tick(delta, _actions, _spot()))
	_show_actions()


func _walk(delta: float) -> void:
	var input := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	# Внутри отсек не повёрнут, его оси совпадают с осями машины,
	# поэтому net_yaw (относительно машины) работает без пересчёта.
	var dir := Basis(Vector3.UP, net_yaw) * Vector3(input.x, 0.0, input.y)
	var speed := run_speed if Input.is_action_pressed(&"sprint") else walk_speed
	var mud := get_tree().get_first_node_in_group(&"mud") as MudField
	var bog := -INF  # на какой высоте грязь держит человека
	if mud and net_vehicle_id == 0 and mud.contains(global_position):
		bog = mud.surface(global_position.x, global_position.z) - 0.2
	var in_mud := global_position.y < bog + 0.05
	if in_mud:
		speed *= 0.5
	var heavy: bool = net_held != null and net_held.mass > HEAVY_KG
	if heavy:  # двигатель в руках: еле идём и не прыгаем
		speed = walk_speed * 0.4
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if in_mud:
		velocity.y = jump_velocity if Input.is_action_just_pressed(&"jump") else clampf((bog - global_position.y) * 12.0, -2.0, 3.0)
	elif is_on_floor():
		if Input.is_action_just_pressed(&"jump") and not heavy:
			velocity.y = jump_velocity
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


func _resolve_pending_seat(delta: float) -> void:
	if _pending_bus == null:
		return
	var bus := _pending_bus
	if bus.net_seats[_pending_seat] == player_id():
		if net_vehicle != bus:
			# Садимся прямо снаружи (передняя дверь).
			net_yaw = wrapf(net_yaw - _yaw_of(bus.global_basis), -PI, PI)
			net_vehicle = bus
		net_seat = _pending_seat
		_pending_bus = null
		_apply_layers()
		return
	_pending_timer -= delta
	if _pending_timer <= 0.0:
		_pending_bus = null
		_hud_toast("Место занято")


func _check_seat_still_mine() -> void:
	var bus := vehicle()
	if net_seat >= 0 and bus and bus.net_seats[net_seat] != player_id() and _pending_bus == null:
		# Место у нас забрали (например, машина сменила владельца с потерей данных).
		var seat := net_seat
		net_seat = -1
		net_local_pos = bus.seat_stand_local(seat)
		global_position = bus.local_to_interior(net_local_pos)
		_apply_layers()


## Что можно сделать прямо сейчас: с тем, на что смотрю, с тем, что в руках, и с места, где сижу.
func _update_actions() -> void:
	_focus = (ray.get_collider() if ray.is_colliding() else null) as Interactable
	_actions = []
	if _install_timer > 0.0:
		return  # деталь как раз ставится, не даём её бросить или передать
	var bus := vehicle()
	var all := []
	# Сидя дотягиваемся только до своей машины.
	if _focus and (net_seat < 0 or _focus.get_target() == bus):
		all = _focus.get_actions(self)
	if net_seat >= 0:
		all.append(ActionHold.make(&"stand", ActionHold.USE, "выйти" if Bukhanka.CAB_SEAT_EXIT_DOOR.has(net_seat) else "встать", ActionHold.TIME.seat))
	if net_seat == 0:
		all.append_array(bus.driver_actions())
	if net_held != null:
		all.append(ActionHold.make(&"drop", ActionHold.DROP, "положить %s" % net_held.display_name))
	_actions = ActionHold.resolve(all)


func _perform(a: Dictionary) -> void:
	if a.is_empty():
		return
	if a.blocked != "":
		_hud_toast(a.blocked)
	elif a.target != null:
		(a.target as Interactable).perform(self, a.id)
	elif a.id == &"stand":
		stand_up()
	elif a.id == &"drop":
		net_held.drop(self)
	else:
		vehicle().perform_driver(a.id)


## Место игрока для проверки «отошёл»: в машине — относительно неё.
func _spot() -> Vector3:
	return Vector3.ZERO if net_seat >= 0 else net_local_pos if vehicle() else global_position


func _show_actions() -> void:
	var lines: Array[String] = []
	if net_seat == 0:
		lines.append(vehicle().dash_text())
	for a: Dictionary in _actions:
		var line: String = a.text if a.key == &"" else a.blocked if a.blocked != "" else "[%s%s]  %s" % [Net.key_name(a.key), ", удерживать" if a.hold > 0.0 else "", a.text]
		if a.text != "" and line not in lines:
			lines.append(line)
	if net_seat == 0:
		lines.append("[%s] полный привод   [%s] пониженная   [%s] блокировка   [%s, %s, удерживать] на колёса, убрать грязь"
				% [&"toggle_4wd", &"toggle_low", &"toggle_lock", &"respawn", &"reset_mud"].map(Net.key_name))
	_hud_actions("\n".join(lines), _hold.progress())


# ---------------------------------------------------------------- Чужой игрок

func _remote_tick() -> void:
	var bus := vehicle()
	# Тело чужого игрока ставим туда же, где оно у владельца: в мир или в отсек.
	# Тогда мы толкаемся о него и снаружи, и внутри салона.
	if bus and net_seat >= 0:
		global_position = bus.local_to_interior(bus.seat_local(net_seat).origin)
	elif bus:
		global_position = bus.local_to_interior(net_local_pos)
	else:
		global_position = net_world_pos
	_apply_layers()


# ---------------------------------------------------------------- Отрисовка

## Состояние приходит около 30 раз в секунду, между пакетами плавно догоняем его.
## При входе, выходе и телепорте не скользим, а сразу встаём на место.
func _smooth_remote(delta: float) -> void:
	var target := net_local_pos if net_vehicle_id != 0 else net_world_pos
	if _is_local or _smooth_vehicle != net_vehicle_id or _smooth_seated != (net_seat >= 0) or _smooth_pos.distance_to(target) > 2.0:
		_smooth_vehicle = net_vehicle_id
		_smooth_seated = net_seat >= 0
		_smooth_pos = target
		_smooth_yaw = net_yaw
		_smooth_pitch = net_pitch
		return
	var k := 1.0 - exp(-18.0 * delta)
	_smooth_pos = _smooth_pos.lerp(target, k)
	_smooth_yaw = lerp_angle(_smooth_yaw, net_yaw, k)
	_smooth_pitch = lerpf(_smooth_pitch, net_pitch, k)


func _place_visual() -> void:
	var bus := vehicle()
	var xf: Transform3D
	if bus and net_seat >= 0:
		var seat_world := bus.global_transform * bus.seat_local(net_seat)
		xf = Transform3D(bus.global_basis * Basis(Vector3.UP, _smooth_yaw), seat_world.origin)
		head.position.y = seated_head_height
	elif bus:
		var local_pos := bus.interior_to_local(global_position) if _is_local else _smooth_pos
		xf = Transform3D(bus.global_basis * Basis(Vector3.UP, _smooth_yaw), bus.global_transform * local_pos)
		head.position.y = salon_head_height
	else:
		var pos := global_position if _is_local else _smooth_pos
		xf = Transform3D(Basis(Vector3.UP, _smooth_yaw), pos)
		head.position.y = head_height
	visual.global_transform = xf
	head.rotation.x = _smooth_pitch
	_pose_mannequin(bus)


func _pose_mannequin(bus: Bukhanka) -> void:
	mannequin.look_pitch = _smooth_pitch
	mannequin.look_yaw = 0.0
	if bus and net_seat >= 0:
		# Тело сидит по сиденью, а за взглядом поворачивается только голова.
		var seat := bus.seat_local(net_seat)
		mannequin.global_transform = bus.global_transform * seat
		mannequin.look_yaw = wrapf(_smooth_yaw - seat.basis.get_euler().y, -PI, PI)
		mannequin.pose = Mannequin.Pose.DRIVE if net_seat == 0 else Mannequin.Pose.SIT
		if bus.steering_wheel:
			mannequin.wheel_angle = bus.steering_wheel.rotation.y
	else:
		mannequin.transform = Transform3D.IDENTITY
		mannequin.pose = Mannequin.Pose.CROUCH if bus else Mannequin.Pose.STAND


func _apply_layers() -> void:
	var seated := net_seat >= 0
	var h := body_height
	if net_vehicle:
		h = seated_head_height + 0.2 if seated else salon_body_height
	var capsule := shape.shape as CapsuleShape3D
	if not is_equal_approx(capsule.height, h):
		capsule.height = h
		shape.position.y = h * 0.5
		name_label.position.y = h + 0.3
	collision_layer = 0 if seated else Net.LAYER_PLAYERS
	if not _is_local or seated:
		collision_mask = 0
	elif net_vehicle:
		collision_mask = Net.LAYER_INTERIOR | Net.LAYER_PLAYERS
	else:
		collision_mask = Net.LAYER_WORLD | Net.LAYER_PLAYERS | Net.LAYER_ITEMS | Net.LAYER_BORDER


static func _yaw_of(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)


func _hud_actions(text: String, progress: float) -> void:
	var hud := get_tree().get_first_node_in_group(&"hud")
	if hud:
		hud.set_actions(text, progress)


func _hud_toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group(&"hud")
	if hud:
		hud.toast(text)
