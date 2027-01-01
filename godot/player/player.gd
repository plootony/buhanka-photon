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
## Visual (top_level) — то, что видно: каждый кадр ставится в мир, в салон едущей машины или на сиденье.
## Камера идёт за ним следом: из глаз, от третьего лица или сама по себе (свободная). Вид в сеть не уходит.

@export var walk_speed := 3.5
@export var run_speed := 6.0
@export var crouch_speed := 1.5
@export var jump_velocity := 4.5
@export var mouse_sensitivity := 0.0025
@export var head_height := 1.6
@export var seated_head_height := 0.66
## Потолок салона низкий (около 1,25 м), поэтому внутри ходим пригнувшись. Присев снаружи — те же высоты.
@export var body_height := 1.75
@export var salon_body_height := 1.1
@export var salon_head_height := 0.98

const ActionHold := preload("res://interaction/action_hold.gd")
const KEYS: Array[StringName] = [ActionHold.USE, ActionHold.HANDS, ActionHold.EXTRA, ActionHold.DROP, &"respawn", &"reset_mud"]
const HEAVY_KG := 60.0 ## Тяжелее — идём медленно
const REACH := 2.5 ## Насколько далеко от глаз достаём, м
const PUSH_GAP := 0.03 ## Толкая, держимся в стольких метрах от кузова: упёршись вплотную, тело дёргается
const PUSH_AIM := 0.8 ## Толкаем, если идём не дальше 37° от оси машины
const CROUCH_TIME := 0.15 ## За сколько глаза опускаются и поднимаются, с

## Камера от третьего лица, м: пешком за правым плечом, в машине — вокруг неё.
const SHOULDER := Vector3(0.45, 0.1, 0.0)
const CHASE_WALK := 3.0
const CHASE_BUS := Vector3(0, 2.95, 6.7) ## За машиной, в осях «вперёд — -Z», от земли под машиной
const CHASE_BUS_UP := 1.9 ## Точка над машиной: отсюда камера ищет свободный путь назад
const CHASE_BUS_PITCH := -5.6 ## Наклон, °: горизонт на 0,4 высоты кадра от верха
const CHASE_BUS_FOV := 55.0
const CHASE_BUS_FLOOR := 0.6 ## Не ниже этого над землёй, м
const EYES_SHIFT := Vector3(-0.05, -0.01, -0.12) ## Глаза на переднем сиденье от головы, в осях машины: к середине, вниз, назад
## Взгляд с переднего сиденья по умолчанию, °: чуть вниз и к середине машины, в кадр входят дорога и приборы.
const REST_PITCH := -7.0
const REST_YAW := 6.5
const REST_AFTER := 1.6 ## Сколько мышь должна молчать, чтобы взгляд на ходу пошёл обратно, с
const HELP_TIME := 14.0 ## Сколько показываем клавиши водителя, когда он сел, с
const CAMERA_RADIUS := 0.2
const BODY_LOOK := 1.7 ## Обернувшись дальше, своего тела не видим: у плеч оно обрезано, рад
const FLY_SPEED := 6.0
const FLY_FAST := 20.0

@onready var sync: Node = $FusionSharedReplicator
@onready var visual: Node3D = $Visual
@onready var head: Node3D = $Visual/Head
@onready var camera: Camera3D = $Visual/Head/Camera3D
@onready var ray: RayCast3D = $Visual/Head/InteractRay
@onready var hand: Marker3D = $Visual/Head/Hand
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
var net_crouch := false             ## присел (только снаружи)
var net_push := 0                   ## толкает машину: 1 — вперёд, -1 — назад (силу считает её владелец)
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
var _eyes := 0.0            ## высота глаз сейчас
var _eyes_vehicle := -1     ## и машина, к которой она относится
var _third_person := false
var _chase := 0.0           ## на сколько камера отъехала назад, м
var _camera_shape := SphereShape3D.new()
var _snap := true           ## камера за машиной встаёт на место сразу, без догоняния
var _rig := Vector3.ZERO    ## камера за машиной, сглажено: рыскание, наклон, высота
var _rig_at := Vector3.ZERO ## где машина была в прошлом кадре
var _near := 1.0            ## доля полного отъезда: меньше 1, когда за камерой препятствие
var _idle := 0.0            ## сколько молчит мышь, с
var _push := 0.0            ## разгон машины, м/с², сглажен
var _speed_was := 0.0
var _sway := Vector2.ZERO   ## голова качается: крен, кивок
var _time := 0.0
var _wheel_time := 0.0      ## сколько сижу за рулём, с
var _fly := Vector2.ZERO    ## куда смотрит свободная камера: рыскание, тангаж
var _install_timer := 0.0   ## ждём, пока владелец машины подтвердит установку детали или заливку
var _pour := []             ## [машина, куда, номер просьбы]: заливаю, ответа ещё нет
var _pour_id := randi()
var _push_bus: Bukhanka = null ## в какую машину упёрся
var _push_x := 0.0             ## и где, поперёк неё
var _push_yaw := 0.0           ## куда она смотрела тик назад: поворачиваемся вместе с ней

## Свободная камера: летает сама, а персонаж стоит и ничего не делает.
var free_camera := false:
	set(v):
		if v == free_camera:
			return
		if v:
			var look := camera.global_basis.get_euler()
			_fly = Vector2(look.y, look.x)
		free_camera = v
		_hold.cancel()
## Смотрим чужой камерой (бот): свою не трогаем, вид не переключаем.
var outside_camera := false:
	set(v):
		outside_camera = v
		if v:
			free_camera = false


func _ready() -> void:
	add_to_group("players")
	_camera_shape.radius = CAMERA_RADIUS
	shape.shape = shape.shape.duplicate()  # высота своя у каждого игрока
	visual.top_level = true
	visual.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF  # ставим сами каждый кадр
	process_priority = 10  # после машины, до предметов в руках
	camera.current = false
	ray.enabled = false
	ray.add_exception(self_use)
	sync.spawned.connect(_on_spawned)
	Prefs.changed.connect(func(key: StringName) -> void:
		if key == &"fov" and camera.current:
			_place_camera(0.0)) # на паузе кадры игрока стоят, а угол обзора видно сразу


func _on_spawned() -> void:
	_spawned = true
	_is_local = sync.has_authority()
	if _is_local:
		Net.local_player = self
		net_nickname = Net.nickname
		net_world_pos = global_position
		reset_physics_interpolation()
		camera.current = true
		camera.far = 4000.0 if get_tree().get_first_node_in_group(&"atmosphere") else 300.0  # полигон мал
		ray.enabled = true
		name_label.visible = false
		grab_mouse(not in_menu())
	name_label.text = net_nickname
	_apply_layers()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_local or in_menu():
		return
	var sky := get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if sky and (event.is_action_pressed(&"grade") or sky.is_panel_open()):
		if event.is_action_pressed(&"grade") or event.is_action_pressed(&"ui_cancel"):
			sky.toggle_panel()
			grab_mouse(not sky.is_panel_open())
			get_viewport().set_input_as_handled() # этот Esc паузу не откроет
		return  # пока панель открыта, мышь и действия её, а ехать и идти можно
	if event is InputEventMouseButton and event.pressed:
		if not _mouse_grabbed:
			grab_mouse(true)
			return  # этот щелчок только вернул мышь в игру
		if Time.get_ticks_msec() - _focus_time < 250:
			return  # а этот — окно
	if event is InputEventMouseMotion:
		_idle = 0.0
	if event is InputEventMouseMotion and _mouse_grabbed:
		var turn: Vector2 = event.relative * mouse_sensitivity * Prefs.value(&"mouse_speed")
		if Prefs.value(&"mouse_flip"):
			turn.y = -turn.y
		if free_camera:
			_fly = Vector2(wrapf(_fly.x - turn.x, -PI, PI), clampf(_fly.y - turn.y, -1.5, 1.5))
		else:
			net_yaw = wrapf(net_yaw - turn.x, -PI, PI)
			net_pitch = clampf(net_pitch - turn.y, -1.4, 1.4)
	elif event.is_action_pressed(&"free_camera") and not outside_camera:
		free_camera = not free_camera
	elif free_camera:
		return
	elif event.is_action_pressed(&"view") and not outside_camera:
		_third_person = not _third_person
		_chase = 0.0
		_snap = true
	elif event.is_action_pressed(&"crouch") and net_vehicle_id == 0:
		if net_crouch:
			_stand_tall()
		else:
			net_crouch = true
			_apply_layers()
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


## Открыто меню (по сети мир при этом идёт дальше): стоим и ничего не делаем.
func in_menu() -> bool:
	var hud := get_tree().get_first_node_in_group(&"hud")
	return hud != null and hud.menu.visible


## Взять мышь в игру или отпустить; начатое действие отменяется.
## Свой признак, а не Input.mouse_mode: без окна (--headless) режим мыши не меняется.
func grab_mouse(on: bool) -> void:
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
		if _is_local:
			_rest_look(delta)
		_smooth_remote(delta)
		_place_visual(delta)
		if _is_local:
			_place_camera(delta)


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
	net_crouch = false
	global_position = bus.local_to_interior(local_pos)
	reset_physics_interpolation()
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
	reset_physics_interpolation()
	velocity = bus.linear_velocity  # выпрыгнул на ходу — летишь со скоростью машины
	_apply_layers()


## Попросить сиденье. Садимся, только когда владелец машины подтвердит.
func request_seat(bus: Bukhanka, seat: int) -> void:
	_pending_bus = bus
	_pending_seat = seat
	_pending_timer = 2.0
	bus.request_seat(seat, player_id())


## Встать, а с переднего места — выйти. На дверь не смотрит: её проверяет действие игрока (Bukhanka.perform_seat).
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
		reset_physics_interpolation()
		_apply_layers()


## Поставить деталь из рук. Она исчезнет, когда владелец машины подтвердит.
func install_held(bus: Bukhanka, slot: int) -> void:
	if _install_timer > 0.0:
		return
	_install_timer = 2.0
	bus.request_attach(slot, net_held.net_part, net_held.net_state, net_held.net_look, player_id())


func on_attach_result(why: String) -> void:
	_install_timer = 0.0
	if why != "":
		_hud_toast(why)
	elif net_held is CarPart:
		var item := net_held
		net_held = null
		get_tree().get_first_node_in_group(&"spawner").despawn(item)


## Вылить канистру в машину. Канистру убавим, когда владелец машины ответит, сколько принял.
func pour_held(bus: Bukhanka, part: int) -> void:
	if _install_timer > 0.0:
		return
	_pour_id = (_pour_id + 1) & 255
	_pour = [bus, part, _pour_id]
	_ask_pour()


## Нет ответа — просим ещё раз с тем же номером: владелец мог смениться, а дважды одну просьбу не примут.
func _ask_pour() -> void:
	if not is_instance_valid(_pour[0]) or not net_held is Canister:
		_pour = []
		return
	_install_timer = 2.0
	_pour[0].request_pour(_pour[1], net_held.net_amount, _pour[2], player_id())


func on_pour_result(id: int, taken: float, why: String) -> void:
	if _pour.is_empty() or _pour[2] != id:
		return  # повторный ответ
	_pour = []
	_install_timer = 0.0
	if why != "":
		_hud_toast(why)
	elif net_held is Canister:
		net_held.leave(net_held.net_amount - taken)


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
		Net.rpc_to_owner(rpc_tap_shoulder, Net.nickname)


@rpc("any_peer")
func rpc_tap_shoulder(from_name: String) -> void:
	_hud_toast("%s хлопает вас по плечу" % from_name)


# ---------------------------------------------------------------- Локальный игрок

func _local_tick(delta: float) -> void:
	var bus := vehicle()
	_install_timer = maxf(_install_timer - delta, 0.0)
	if _install_timer == 0.0 and _pour:
		_ask_pour()
	_resolve_pending_seat(delta)
	_check_seat_still_mine()
	if net_seat >= 0 and bus:
		# Сидим: тело стоит в отсеке у сиденья, коллизии выключены.
		velocity = Vector3.ZERO
		net_push = 0
		_push_bus = null
		global_position = bus.local_to_interior(bus.seat_local(net_seat).origin)
		# Сразу держим в сети точку, где встанем: у других не будет рывка через пол.
		net_local_pos = bus.seat_stand_local(net_seat)
	else:
		_walk(delta)
		if bus:
			net_local_pos = bus.interior_to_local(global_position)
		else:
			if Land.lost(global_position):
				if Land.height(global_position.x, global_position.z) < Land.WATER:
					_hud_toast("Вы выбрались на берег")
				global_position = Land.ashore(global_position)
				velocity = Vector3.ZERO
			net_world_pos = global_position
	_wheel_time = _wheel_time + delta if net_seat == 0 else 0.0
	_feel_push(bus, delta)
	if free_camera or in_menu():
		_focus = null
		_actions = []
		_show_actions()
		return
	_update_actions()
	_perform(_hold.tick(delta, _actions, _spot()))
	_show_actions()


func _walk(delta: float) -> void:
	var still := free_camera or in_menu()
	var input := Vector2.ZERO if still else Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	var jump := Input.is_action_just_pressed(&"jump") and not still
	if jump and net_crouch:
		_stand_tall()
		jump = false
	# Внутри отсек не повёрнут, его оси совпадают с осями машины,
	# поэтому net_yaw (относительно машины) работает без пересчёта.
	var dir := Basis(Vector3.UP, net_yaw) * Vector3(input.x, 0.0, input.y)
	var speed := crouch_speed if net_crouch else run_speed if Input.is_action_pressed(&"sprint") else walk_speed
	var mud: MudField = MudField.under(get_tree(), global_position) if net_vehicle_id == 0 else null
	var bog := -INF  # на какой высоте грязь держит человека
	if mud:
		bog = mud.surface(global_position.x, global_position.z) - 0.2
	var in_mud := global_position.y < bog + 0.05
	if in_mud:
		speed *= 0.5
	var heavy: bool = net_held != null and net_held.mass > HEAVY_KG
	if heavy:  # двигатель в руках: еле идём и не прыгаем
		speed = minf(speed, walk_speed * 0.4)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_lean_on_bus(dir, speed)
	if in_mud:
		velocity.y = jump_velocity if jump else clampf((bog - global_position.y) * 12.0, -2.0, 3.0)
	elif is_on_floor():
		if jump and not heavy:
			velocity.y = jump_velocity
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


## Упёрся в передок или корму и идёт на машину — толкает её. Держимся за одно место и поворачиваемся вместе с ней:
## иначе на косом взгляде сползали бы вбок, а на повороте отставали.
func _lean_on_bus(dir: Vector3, speed: float) -> void:
	var was := _push_bus
	net_push = 0
	_push_bus = null
	if net_vehicle_id != 0 or net_crouch or net_held != null or dir == Vector3.ZERO:
		return
	for bus: Bukhanka in get_tree().get_nodes_in_group(&"vehicles"):
		var side := bus.push_side(self, 0.4 if bus == was else 0.1)
		var way := (bus.global_basis.z * side).slide(Vector3.UP).normalized()
		if side == 0 or dir.dot(way) < PUSH_AIM:
			continue
		_push_bus = bus
		if bus.net_seats[0] == 0:
			return  # на ручнике: только скажем почему
		var x := bus.to_local(global_position).x
		var yaw := _yaw_of(bus.global_basis)
		if bus != was:
			_push_x = x
		else:
			net_yaw = wrapf(net_yaw + yaw - _push_yaw, -PI, PI)
		_push_yaw = yaw
		net_push = side
		var across := bus.global_basis.x.slide(Vector3.UP).normalized()
		var follow := clampf(bus.speed * side + (bus.push_gap(self) - PUSH_GAP) * 30.0, -speed, speed)
		var move := way * follow + across * clampf((_push_x - x) * 10.0, -1.5, 1.5)
		velocity.x = move.x
		velocity.z = move.z
		return


## Встать из приседа. Под низким остаёмся сидеть.
func _stand_tall() -> void:
	if test_move(global_transform, Vector3.UP * (body_height - salon_body_height)):
		_hud_toast("Здесь не встать в полный рост")
		return
	net_crouch = false
	_apply_layers()


func _resolve_pending_seat(delta: float) -> void:
	if _pending_bus == null:
		return
	var bus := _pending_bus
	if bus.net_seats[_pending_seat] == player_id():
		if net_vehicle != bus:
			# Садимся прямо снаружи (передняя дверь).
			net_yaw = wrapf(net_yaw - _yaw_of(bus.global_basis), -PI, PI)
			net_vehicle = bus
			net_crouch = false
			var rest := _rest()
			net_yaw = rest.x
			net_pitch = rest.y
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
		reset_physics_interpolation()
		_apply_layers()


## Что можно сделать прямо сейчас: с тем, на что смотрю, с тем, что в руках, и с места, где сижу.
func _update_actions() -> void:
	_focus = _look_at_target()
	_actions = []
	if _install_timer > 0.0:
		return  # деталь как раз ставится, канистра выливается: не даём бросить или передать
	var bus := vehicle()
	var all := []
	# Сидя дотягиваемся только до своей машины.
	if _focus and (net_seat < 0 or _focus.get_target() == bus):
		all = _focus.get_actions(self)
	if net_seat >= 0:
		all.append_array(bus.seat_actions(self))
	if net_seat == 0:
		all.append_array(bus.driver_actions())
	if net_held != null:
		all.append(ActionHold.make(&"drop", ActionHold.DROP, "положить %s" % net_held.display_name))
	if net_vehicle_id == 0 and net_held == null and net_push == 0:
		_add_push_note(all)
	_actions = ActionHold.resolve(all)


## Как толкать машину: когда больше показать нечего. А кто уже упёрся в машину на ручнике, видит почему она стоит.
func _add_push_note(all: Array) -> void:
	var text := _push_bus.push_text() if _push_bus else ""
	if text == "" and all.is_empty():
		for bus: Bukhanka in get_tree().get_nodes_in_group(&"vehicles"):
			text = bus.push_note(head.global_position, -head.global_basis.z, REACH)
			if text != "":
				break
	if text != "":
		all.push_front(ActionHold.note(text, self))


## На что смотрю. Достаём всегда от глаз персонажа: из-за спины выбираем цель прицелом камеры, а луч ведём к ней от глаз.
func _look_at_target() -> Interactable:
	# Видно машину между шагами физики, а зоны стоят в самом шаге: переносим туда и глаза с камерой.
	var shown := head.global_transform
	visual.global_transform = _visual_at()
	var shift := head.global_transform * shown.affine_inverse()
	ray.target_position = Vector3.FORWARD * REACH
	if _third_person and not outside_camera:
		var from := shift * camera.global_position
		var dir := shift.basis * -camera.global_basis.z
		from += dir * maxf(dir.dot(head.global_position - from), 0.0)  # то, что между камерой и головой, не цель
		var query := PhysicsRayQueryParameters3D.create(from, from + dir * (REACH + 1.0), Net.LAYER_INTERACT, [self_use.get_rid()])
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var spot: Vector3 = hit.get("position", query.to)
		var lying := ItemTable.live.aim(from, spot) if ItemTable.live else []
		if lying:
			spot = lying[1]
		if (hit.is_empty() and lying.is_empty()) or head.global_position.distance_to(spot) > REACH:
			return null
		var at := ray.to_local(spot)
		ray.target_position = at + at.normalized() * 0.05
	ray.force_raycast_update()
	var seen := ray.get_collider() as Interactable
	# Лежащий предмет — строка списка, зоны у него нет: он ближе зоны, в которую попал луч?
	var row := ItemTable.live.aim(ray.global_position, ray.get_collision_point() if seen else ray.to_global(ray.target_position)) if ItemTable.live else []
	return row[0] if row else seen


func _perform(a: Dictionary) -> void:
	if a.is_empty():
		return
	if a.blocked != "":
		_hud_toast(a.blocked)
	elif a.target != null:
		(a.target as Interactable).perform(self, a.id)
	elif a.id in [&"stand", &"open", &"shut"]:
		if net_seat >= 0:
			vehicle().perform_seat(self, a.id)
	elif a.id == &"drop":
		net_held.drop(self)
	else:
		vehicle().perform_driver(a.id)


## Место игрока для проверки «отошёл»: в машине — относительно неё.
func _spot() -> Vector3:
	return Vector3.ZERO if net_seat >= 0 else net_local_pos if vehicle() else global_position


func _show_actions() -> void:
	var hud := get_tree().get_first_node_in_group(&"hud")
	if hud == null:
		return
	var lines := {}  # строка -> запрет ли это; одинаковые причины показываем один раз
	for a: Dictionary in _actions:
		if a.text != "":
			lines[a.text if a.key == &"" else a.blocked if a.blocked != "" else "[%s%s] %s" % [Keys.text(a.key), ", удерживать" if a.hold > 0.0 else "", a.text]] = a.blocked != ""
	hud.set_actions(lines, _hold.progress())
	var driver := ""
	if net_seat == 0 and not free_camera:
		driver = vehicle().dash_text()
	var keys := ""
	var help := ""
	if free_camera:
		keys = "Свободная камера:   %s %s %s %s лететь   %s вверх   %s вниз   %s быстрее   %s выйти" \
				% [&"move_forward", &"move_left", &"move_back", &"move_right", &"jump", &"crawl", &"sprint", &"free_camera"].map(Keys.text)
	elif net_seat != 0:
		keys = "%s вид   %s свободная камера" % [&"view", &"free_camera"].map(Keys.text)
		if net_vehicle_id == 0:
			keys = "%s %s   " % [Keys.text(&"crouch"), "встать" if net_crouch else "присесть"] + keys
	elif _wheel_time < HELP_TIME or Input.is_action_pressed(&"help"):
		help = driver_keys()
	else:
		keys = "%s клавиши" % Keys.text(&"help")
	hud.set_keys(driver, keys, help)


## Держит ключ на стартере: изношенный мотор крутят долго.
func is_cranking() -> bool:
	return net_seat == 0 and _hold.held() == &"engine"


## Клавиши водителя под приборами.
func driver_keys() -> String:
	return "[%s, %s] передача   [%s] полный привод   [%s] пониженная   [%s] блокировка\n[%s] огни   [%s] дальний   [%s   %s] поворотники   [%s] аварийка   [%s, %s, удерживать] на колёса, убрать грязь   [%s] вид   [%s, удерживать] эти клавиши" \
			% [&"gear_down", &"gear_up", &"toggle_4wd", &"toggle_low", &"toggle_lock", &"lights", &"high_beam", &"turn_left", &"turn_right", &"hazard",
			&"respawn", &"reset_mud", &"view", &"help"].map(Keys.text)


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


func _place_visual(delta: float) -> void:
	var bus := vehicle()
	var eyes := salon_head_height if bus or net_crouch else head_height
	if bus and net_seat >= 0:
		eyes = seated_head_height
	if bus or _eyes_vehicle != net_vehicle_id:
		_eyes = eyes  # сел, встал, вышел — сразу, плавно только присед
	_eyes_vehicle = net_vehicle_id
	_eyes = move_toward(_eyes, eyes, (head_height - salon_head_height) / CROUCH_TIME * delta)
	head.position.y = _eyes
	visual.global_transform = _visual_at()
	head.rotation.x = _smooth_pitch
	_pose_mannequin(bus)


## Где персонажа видно: в кадре — между шагами физики, как и машину, в шаге физики — на точном месте.
func _visual_at() -> Transform3D:
	var bus := vehicle()
	var turn := Basis(Vector3.UP, _smooth_yaw)
	var at := get_global_transform_interpolated().origin if _is_local else _smooth_pos
	if bus == null:
		return Transform3D(turn, at)
	if net_seat >= 0:
		at = bus.seat_local(net_seat).origin
	elif _is_local:
		at = bus.interior_to_local(at)
	return bus.seen() * Transform3D(turn, at)


func _pose_mannequin(bus: Bukhanka) -> void:
	mannequin.look_pitch = _smooth_pitch
	mannequin.look_yaw = 0.0
	mannequin.in_car(bus != null)
	if bus and net_seat >= 0:
		# Тело сидит по сиденью, а за взглядом поворачивается только голова.
		var seat := bus.seat_local(net_seat)
		mannequin.global_transform = bus.seen() * seat
		mannequin.look_yaw = wrapf(_smooth_yaw - seat.basis.get_euler().y, -PI, PI)
		mannequin.pose = Mannequin.Pose.DRIVE if net_seat == 0 else Mannequin.Pose.SIT
		mannequin.wheel_angle = bus.steering_wheel.rotation.y
	else:
		mannequin.transform = Transform3D.IDENTITY
		mannequin.pose = Mannequin.Pose.CROUCH if bus or net_crouch else Mannequin.Pose.STAND


## Зовём после _place_visual: иначе камера отстаёт от персонажа на кадр.
func _place_camera(delta: float) -> void:
	var from_eyes := not _third_person and not free_camera and not outside_camera
	mannequin.headless = from_eyes  # своими глазами видим только руки и ноги, и только сидя
	mannequin.visible = not from_eyes or (net_seat >= 0 and absf(mannequin.look_yaw) < BODY_LOOK)
	Mood.inside = from_eyes and net_vehicle_id != 0
	ray.transform = Transform3D.IDENTITY
	camera.fov = Prefs.value(&"fov")
	camera.near = 0.03 if from_eyes else 0.1
	if outside_camera:
		return
	camera.current = true
	camera.top_level = not from_eyes
	if from_eyes:
		_sway_head(delta)
		camera.transform = Transform3D(Basis.from_euler(Vector3(-_sway.y, 0.0, -_sway.x)), Vector3.ZERO)
		if Bukhanka.CAB_SEAT_EXIT_DOOR.has(net_seat):
			var side := signf(vehicle().seat_local(net_seat).origin.x)
			camera.global_position += vehicle().seen().basis * (EYES_SHIFT * Vector3(side, 1, 1))
		ray.transform = camera.transform  # прицел — середина экрана
	elif free_camera:
		_fly_camera(delta)
	elif vehicle():
		_chase_bus(vehicle(), delta)
	else:
		_chase_camera(delta)


func _fly_camera(delta: float) -> void:
	var look := Basis.from_euler(Vector3(_fly.y, _fly.x, 0.0))
	if in_menu():
		camera.global_basis = look
		return
	var side := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	var move := look * Vector3(side.x, 0.0, side.y) + Vector3.UP * Input.get_axis(&"crawl", &"jump")
	var speed := FLY_FAST if Input.is_action_pressed(&"sprint") else FLY_SPEED
	camera.global_transform = Transform3D(look, camera.global_position + move.limit_length() * speed * delta)


## Куда смотрит сидящий, если мышь не трогать: рыскание и тангаж в осях машины. Вперёд у машины — +Z.
func _rest() -> Vector2:
	var bus := vehicle()
	var seat := net_seat if net_seat >= 0 else _pending_seat
	var side := signf(bus.seat_local(seat).origin.x) if Bukhanka.CAB_SEAT_EXIT_DOOR.has(seat) else 0.0
	return Vector2(PI - deg_to_rad(REST_YAW) * side, deg_to_rad(REST_PITCH))


## На ходу взгляд сам возвращается вперёд. Пассажир из глаз смотрит, куда хочет, а начатое действие не сбиваем.
func _rest_look(delta: float) -> void:
	_idle += delta
	var bus := vehicle()
	if bus == null or net_seat < 0 or free_camera or outside_camera or _idle < REST_AFTER or absf(bus.speed) < 3.0:
		return
	if (net_seat != 0 and not _third_person) or _hold.is_busy():
		return
	var rest := _rest()
	var k := 1.0 - exp(-2.2 * delta)
	net_yaw = wrapf(lerp_angle(net_yaw, rest.x, k), -PI, PI)
	net_pitch = lerpf(net_pitch, rest.y, k)


## Разгон считаем в шаге физики: между кадрами скорость меняется рывками.
func _feel_push(bus: Bukhanka, delta: float) -> void:
	var speed := bus.speed if bus else 0.0
	_push = lerpf(_push, clampf((speed - _speed_was) / delta, -6.0, 6.0), 1.0 - exp(-6.0 * delta)) if bus else 0.0
	_speed_was = speed


## Голова кивает от газа и тормоза, кренится в повороте. Пешком — нет.
func _sway_head(delta: float) -> void:
	var bus := vehicle()
	if bus == null:
		_sway = Vector2.ZERO
		return
	var side := clampf(bus.angular_velocity.y * bus.speed, -6.0, 6.0)
	_sway = _sway.lerp(Vector2(side * 0.006, _push * 0.0035), 1.0 - exp(-4.0 * delta))


## К препятствию камера прижимается сразу, а отъезжает от него плавно.
func _chase_camera(delta: float) -> void:
	var look := Basis.from_euler(Vector3(_smooth_pitch, _smooth_yaw, 0.0))
	var at := head.global_position
	var side := look * SHOULDER
	at += side * _free_way(at, side, [])
	var room := CHASE_WALK * _free_way(at, look.z * CHASE_WALK, [])
	_chase = minf(room, lerpf(_chase, room, 1.0 - exp(-10.0 * delta)))
	camera.global_transform = Transform3D(look, at + look.z * _chase)
	# Прижало к самой голове — тело закрыло бы весь экран.
	mannequin.visible = camera.global_position.distance_to(head.global_position) > 0.4


## Низко за машиной: за поворотом и уклоном камера идёт плавно, на ходу чуть дышит. Мышь водит её вокруг машины.
func _chase_bus(bus: Bukhanka, delta: float) -> void:
	_time += delta
	_sway_head(delta)
	camera.fov = CHASE_BUS_FOV
	var car := bus.seen() * UazBody.FRAME
	var ahead := -car.basis.z
	var yaw := _yaw_of(car.basis)
	var slope := asin(clampf(ahead.y, -1.0, 1.0))
	_snap = _snap or car.origin.distance_to(_rig_at) > 5.0  # машину переставили
	_rig_at = car.origin
	if _snap:
		_rig = Vector3(yaw, slope, car.origin.y)
	_rig.x = lerp_angle(_rig.x, yaw, 1.0 - exp(-4.0 * delta))
	_rig.y = lerpf(_rig.y, slope, 1.0 - exp(-2.5 * delta))
	_rig.z = lerpf(_rig.z, car.origin.y, 1.0 - exp(-18.0 * delta))
	var rest := _rest() if net_seat >= 0 else Vector2(PI, 0.0)
	var look := Vector2(wrapf(_smooth_yaw - rest.x, -PI, PI), clampf(_smooth_pitch - rest.y, -1.0, 0.8))
	var power := clampf(absf(bus.speed) / 18.0, 0.0, 1.0)
	var shake := Vector2(sin(_time * 1.9) + 0.5 * sin(_time * 4.3 + 1.0), sin(_time * 2.6 + 2.0) + 0.4 * sin(_time * 5.7)) * power
	var turn := Basis(Vector3.UP, _rig.x + look.x) * Basis(Vector3.RIGHT, _rig.y * 0.75 + look.y)
	var foot := Vector3(car.origin.x, _rig.z, car.origin.z)
	var to := foot + turn * (CHASE_BUS + Vector3(shake.x * 0.02, shake.y * 0.012, -_sway.y * 6.0))
	var skip: Array[RID] = [bus.get_rid()]
	var down := PhysicsRayQueryParameters3D.create(to + Vector3.UP * 4.0, to + Vector3.DOWN * 2.0, Net.LAYER_WORLD, skip)
	var ground := get_world_3d().direct_space_state.intersect_ray(down)
	if ground:
		to.y = maxf(to.y, ground.position.y + CHASE_BUS_FLOOR)
	var from := foot + Vector3.UP * CHASE_BUS_UP
	var free := maxf(_free_way(from, to - from, skip), 0.15)
	_near = free if _snap or free < _near else lerpf(_near, free, 1.0 - exp(-2.5 * delta))
	_snap = false
	var tilt := Basis.from_euler(Vector3(deg_to_rad(CHASE_BUS_PITCH) + shake.y * 0.0012, shake.x * 0.0015, -_sway.x * 0.35))
	camera.global_transform = Transform3D(turn * tilt, from.lerp(to, _near))


## Какую долю пути шар камеры проходит, не упираясь в мир и машины.
func _free_way(from: Vector3, way: Vector3, skip: Array[RID]) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _camera_shape
	query.transform.origin = from
	query.motion = way
	query.collision_mask = Net.LAYER_WORLD | Net.LAYER_HOUSE
	query.exclude = skip
	return get_world_3d().direct_space_state.cast_motion(query)[0]


func _apply_layers() -> void:
	var seated := net_seat >= 0
	var h := salon_body_height if net_crouch else body_height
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


func _hud_toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group(&"hud")
	if hud:
		hud.toast(text)
