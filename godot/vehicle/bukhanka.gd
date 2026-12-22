class_name Bukhanka
extends UazBody
## Буханка: сетевая машина с салоном, по которому можно ходить на ходу.
##
## Владение (FusionSharedReplicator, режим Transaction):
##   - физику (uaz_body.gd) и грязь считает только владелец, остальные видят машину через forecast,
##     ход подвески и обороты колёс получают в net_travel и net_omega, грязь — пакетами rpc_mud;
##   - владелец — тот, кто сидит за рулём, или последний водитель;
##   - если владелец вышел из игры, машину забирает мастер-клиент;
##   - сиденья, двери и детали меняет только владелец, остальные просят его через RPC.
##
## Салон: на каждом клиенте создаётся неподвижная копия коллизии салона
## («отсек», InteriorShapes) далеко под картой. Пассажиры ходят там,
## а рисуются в машине как global_transform * локальная позиция.

const SEAT_COUNT := 8
const DOOR_COUNT := 5
const WHEEL_COUNT := 4
const FLOOR_Y := 0.79 ## Пол салона, м
const INTERIOR_BASE := Vector3(0, -5000, 0)

const PartScene := preload("res://parts/car_part.tscn")
const ActionHold := preload("res://interaction/action_hold.gd")

## Биты net_parts: что установлено на машине. Двери, колёса и агрегаты снимаются и ставятся,
## остальное пока только хранится (руль уже влияет на управление).
## Двери: 0 водитель, 1 пассажир, 2 боковая, 3 задняя левая, 4 задняя правая.
enum Part { DOOR_0, DOOR_1, DOOR_2, DOOR_3, DOOR_4, WHEEL_FL, WHEEL_FR, WHEEL_RL, WHEEL_RR,
	STEERING_WHEEL, HEADLIGHTS, ROOF_RACK, LADDER,
	ENGINE, RADIATOR, BATTERY, BELT, FUEL_TANK, COVER }
const ALL_PARTS := (1 << 19) - 1

## Агрегаты по порядку Part, начиная с ENGINE: что снять, чего нет, вес в кг, где лежит в салоне после снятия.
const UNITS := [
	["двигатель", "двигателя", 166.0, Vector2(0.0, -0.2)],
	["радиатор", "радиатора", 10.0, Vector2(-0.2, -0.95)],
	["аккумулятор", "аккумулятора", 22.0, Vector2(0.25, -0.85)],
	["ремень", "ремня", 1.0, Vector2(0.2, -0.68)],
	["бензобак", "бензобака", 17.0, Vector2(0.0, -1.65)],
]
## Бит кожуха мотора в net_doors: открывается той же просьбой, что и дверь.
const HOOD := DOOR_COUNT
const STOP_ENGINE_KMH := 8.0 ## Быстрее мотор не глушится, как в DayZ
const REACH := 4.0 ## Дальше от детали игрок до неё не дотянется, м
const HOOD_ANGLE := 80.0 ## Шарнир сзади, вверх поднимается передний край
## Сам кожух (Part.COVER) тоже снимается: вес в кг и где лежит в салоне, если руки заняты.
const COVER_MASS := 6.0
const COVER_SPOT := Vector2(0.0, -1.3)
## До чего добираются только через открытый или снятый кожух.
const UNDER_HOOD: Array[int] = [Part.ENGINE, Part.BELT]
## Как далеко от середины машины ставим снятое снаружи, м: мимо колеса и не друг на друга.
const OUTSIDE_X := {Part.ENGINE: 1.5, Part.BELT: 2.05, Part.BATTERY: 2.05, Part.COVER: 1.5}
## Радиусы шкивов коленвала и помпы, м: от них скорость ремня и вентилятора.
const CRANK_PULLEY := 0.068
const PUMP_PULLEY := 0.072

## Через какую дверь выходят с сидений кабины (сиденье -> дверь).
const CAB_SEAT_EXIT_DOOR := {0: 0, 1: 1}

static var _interior_count := 0

## Где в салоне можно класть предметы (локально). Нижняя грань — высота, на которую кладём.
@export var cargo_bounds := AABB(Vector3(-0.4, 1.0, -1.9), Vector3(0.8, 0.8, 2.0))
## Во сколько раз руль поворачивается сильнее колёс (визуально).
@export var steering_wheel_ratio := 7.0

@onready var sync: Node = $FusionSharedReplicator
## Середина кузова: с 800 кг и двумя людьми впереди выходит паспортное 1260/1410 кг по осям
const CARGO_POS := Vector3(0, 0.83, -0.85)
@export var cargo := 0.0 ## Груз в салоне, кг (паспортный предел 800)
@export var person_mass := 75.0 ## Вес одного игрока, кг
@onready var seats: Node3D = $Seats
@onready var doors: Node3D = $Doors
@onready var units: Node3D = $Units
@onready var unit_uses: Node3D = $UnitUses
@onready var fan: Node3D = $Units/Engine/Fan
@onready var belt: MeshInstance3D = $Units/Belt
@onready var hood: Node3D = $Hood
@onready var hood_use: Area3D = $Hood/HoodUse
@onready var door_uses: Node3D = $DoorUses
@onready var stands: Node3D = $Stands
@onready var wheels: Array[MeshInstance3D] = [$Chassis/Wheel_FL, $Chassis/Wheel_FR, $Chassis/Wheel_RL, $Chassis/Wheel_RR]
@onready var steering_wheel: Node3D = get_node_or_null(^"Cab/SteeringColumn/SteeringWheel")
## Стрелка спидометра: 0 км/ч — влево вниз (135° от вертикали), 160 — вправо вниз, вся шкала 270°.
@onready var speed_needle: Node3D = get_node_or_null(^"Cab/SpeedGauge/Needle")
var _needle_from := Vector3.ZERO  # где машина была кадр назад: у копий других игроков скорости тела нет
var _needle_kmh := 0.0
@onready var gas_pedal: Node3D = get_node_or_null(^"Cab/Pedals/Gas")
@onready var brake_pedal: Node3D = get_node_or_null(^"Cab/Pedals/Brake")

# --- Реплицируемые свойства (регистрируются в панели FusionSharedReplicator) ---
## Номер машины в комнате, по нему на неё ссылаются игроки и предметы.
var net_vid := 0
var net_steer := 0.0 ## поворот колёс, доля от предела, влево — плюс
var net_throttle := 0.0
var net_brake := 0.0
## Кто где сидит: номер игрока или 0. max_capacity = 8.
var _load: Array[Vector4] = []
var net_seats: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
var net_doors := 0
var net_parts := ALL_PARTS
## Покрышки, по байту на колесо: биты 0–1 — Tire (без NONE), 2–7 — износ спущенной.
var net_tires := 0
## Ходовая для остальных игроков, по байту на колесо.
var net_travel := 0
var net_omega := 0
## Передача (биты 0–2, плюс 1), полный привод, пониженная, блокировка, мотор.
var net_drive := 0
## Сколько грязи налипло: кузов 8 бит, колёса по 6. Пишет mud_effects.gd.
var net_dirt := 0

## Локальный, не сетевой отсек салона.
var interior: StaticBody3D
var _interior_origin := Vector3.ZERO

var _door_amount: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var _hood_amount := 0.0
var _belt_travel := 0.0
var _belt_material := ShaderMaterial.new()
var _door_base: Array[Transform3D] = []
var _claim_timer := 0.0
var _was_driving := false
var _had_driver := false
var _installs := []  ## [предмет, кто ставил]: деталь уже на машине, ждём, пока он уберёт предмет
var _shown_parts := -1
var _shown_hood := -1
var _shown_tires := -1
var _tire_wear: Array[float] = [0.0, 0.0, 0.0, 0.0]  ## точный износ у владельца, в сеть идёт округлённый
var _mud_asked := false      ## снимок грязи получен целиком
var _mud_timer := 0.0
var _mud_guests := {}        ## кому досылаем снимок: номер игрока -> плитки


func _ready() -> void:
	add_to_group("vehicles")
	for i in doors.get_child_count():
		_door_base.append((doors.get_child(i) as Node3D).transform)
	_belt_material.shader = preload("res://vehicle/belt.gdshader")
	belt.material_override = _belt_material
	Gfx.upgrade(self)
	Gfx.light_cabin(self)
	for u: GeometryInstance3D in units.find_children("*", "GeometryInstance3D"):
		u.visibility_range_end = 0.0 if Gfx.ultra else 25.0  # издалека агрегатов не видно, видеокарту не нагружаем
	for c: GeometryInstance3D in $Cab.find_children("*", "GeometryInstance3D"):
		c.visibility_range_end = 0.0 if Gfx.ultra else 30.0  # салон снаружи виден только через окна вблизи
	_setup_physics()
	_build_interior()
	_apply_parts()
	sync.authority_requested.connect(_on_authority_requested)
	sync.authority_response.connect(_on_authority_response)
	sync.authority_changed.connect(_on_authority_changed)


func _exit_tree() -> void:
	if is_instance_valid(interior):
		interior.queue_free()


func _physics_process(delta: float) -> void:
	_ownership_tick(delta)
	_apply_parts()
	_update_unit_uses()
	_set_simulated(sync.has_authority())
	_load_tick()
	if sync.has_authority():
		_engine_tick()
		_installs_tick()
		_simulate(delta)
		if global_position.y < -30.0:
			respawn()
		_publish()
	else:
		_had_driver = net_seats[0] != 0
		_receive(delta)
	_mud_tick(delta)


## Люди и груз утяжеляют машину. Состав у всех одинаковый, поэтому по сети ничего не шлём.
func _load_tick() -> void:
	var items: Array[Vector4] = []
	for p in get_tree().get_nodes_in_group("players"):
		if p.is_in_vehicle(self):
			var at: Vector3 = seat_marker(p.net_seat).position if p.net_seat >= 0 else p.net_local_pos + Vector3.UP * 0.9
			at = at.snappedf(0.25)  # иначе каждый шаг по салону менял бы центр масс
			items.append(Vector4(at.x, at.y, at.z, person_mass))
	if cargo > 0.0:
		items.append(Vector4(CARGO_POS.x, CARGO_POS.y, CARGO_POS.z, cargo))
	# Снятые агрегаты машину больше не грузят, а те, что лежат в салоне, грузят в другом месте.
	for i in UNITS.size():
		if not has_part(Part.ENGINE + i):
			var u := (units.get_child(i) as Node3D).position
			items.append(Vector4(u.x, u.y, u.z, -UNITS[i][2]))
	if not has_part(Part.COVER):
		items.append(Vector4(hood.position.x, hood.position.y, hood.position.z, -COVER_MASS))
	for it in get_tree().get_nodes_in_group("items"):
		if it.net_vehicle_id == net_vid and net_vid != 0:
			var p: Vector3 = it.net_local_pos
			items.append(Vector4(p.x, p.y, p.z, it.mass))
	if items != _load:
		_load = items
		set_load(items)


## У чужой копии машины нет подвески, её ведёт forecast. Без гравитации и столкновений,
## иначе она ложится днищем на землю и залипает там.
func _set_simulated(on: bool) -> void:
	gravity_scale = 1.0 if on else 0.0
	collision_mask = Net.LAYER_WORLD | Net.LAYER_ITEMS | Net.LAYER_BORDER if on else 0


func _process(delta: float) -> void:
	_update_visuals(delta)
	_flatten_tires()
	_animate(delta)
	_spin_belt(delta)


# ---------------------------------------------------------------- Публичное API

func is_door_open(i: int) -> bool:
	# Снятая дверь — это всегда открытый проём.
	return not has_part(Part.DOOR_0 + i) or net_doors & (1 << i) != 0


func has_part(p: int) -> bool:
	return net_parts & (1 << p) != 0


func is_hood_open() -> bool:
	return net_doors & (1 << HOOD) != 0


## Можно ли добраться до мотора: кожух открыт или снят.
func is_bay_open() -> bool:
	return is_hood_open() or not has_part(Part.COVER)


## Чего не хватает, чтобы мотор работал. Пусто — всё на месте.
func missing_for_engine() -> String:
	for p: int in [Part.ENGINE, Part.BELT, Part.BATTERY, Part.FUEL_TANK]:
		if not has_part(p):
			return UNITS[p - Part.ENGINE][1]
	return ""


func is_moving() -> bool:
	return linear_velocity.length() > 1.0


func _moving_text() -> String:
	return "Сначала остановите машину" if is_moving() else ""


func seat_of(player_id: int) -> int:
	return net_seats.find(player_id)


func seat_marker(i: int) -> Marker3D:
	return seats.get_child(i) as Marker3D


## Локальный (относительно машины) трансформ сиденья.
func seat_local(i: int) -> Transform3D:
	return seat_marker(i).transform


## Где встать, если поднялся с сиденья салона (локально).
func seat_stand_local(i: int) -> Vector3:
	var stand := stands.get_node_or_null("Stand%d" % i) as Node3D
	return stand.position if stand else seat_marker(i).position


func door_inside_local(door: int) -> Vector3:
	var u := door_uses.get_child(door)
	return (u as Node3D).transform * (u.get_node(^"Inside") as Node3D).position


func door_outside_world(door: int) -> Vector3:
	var u := door_uses.get_child(door)
	return (u.get_node(^"Outside") as Node3D).global_position


func local_to_interior(p: Vector3) -> Vector3:
	return _interior_origin + p


func interior_to_local(p: Vector3) -> Vector3:
	return p - _interior_origin


func world_to_local(p: Vector3) -> Vector3:
	return global_transform.affine_inverse() * p


func request_door(i: int, open: bool) -> void:
	if sync.has_authority():
		rpc_door(i, open)
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_door, i, open)


## seat = -1 — освободить своё место.
func request_seat(seat: int, player_id: int) -> void:
	if sync.has_authority():
		rpc_seat(seat, player_id)
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_seat, seat, player_id)


# ---------------------------------------------------------------- RPC (выполняются у владельца)

@rpc("any_peer")
func rpc_door(i: int, open: bool) -> void:
	if not sync.has_authority() or i < 0 or i > HOOD or (i == HOOD and not has_part(Part.COVER)):
		return
	if open:
		net_doors |= 1 << i
	else:
		net_doors &= ~(1 << i)


@rpc("any_peer")
func rpc_seat(seat: int, player_id: int) -> void:
	if not sync.has_authority():
		return
	var s: Array[int] = net_seats.duplicate()
	if seat >= 0 and seat < SEAT_COUNT and s[seat] != 0 and s[seat] != player_id:
		return  # занято, игрок увидит, что место не дали
	for k in s.size():
		if s[k] == player_id:
			s[k] = 0
	if seat >= 0 and seat < SEAT_COUNT:
		s[seat] = player_id
	net_seats = s  # присваиваем новый массив, чтобы изменение точно ушло в сеть


# ---------------------------------------------------------------- Мотор

## Мотор заводит и глушит водитель. Состояние у владельца в engine_on, остальным идёт битом в net_drive,
## поэтому новый водитель и вошедший позже получают его готовым.
func request_engine(on: bool) -> void:
	if sync.has_authority():
		rpc_engine(on, Net.local_id())
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_engine, on, Net.local_id())


@rpc("any_peer")
func rpc_engine(on: bool, player_id: int) -> void:
	if not sync.has_authority() or player_id == 0 or net_seats[0] != player_id:
		return
	if on and missing_for_engine() != "":
		_send_note(player_id, "Мотор не заведётся: нет %s" % missing_for_engine())
	elif on or absf(speed) * 3.6 <= STOP_ENGINE_KMH:
		engine_on = on


## Сам мотор только глохнет: пропала нужная деталь или водитель бросил машину на ходу.
## Стоящая машина без водителя держится ручником и работает на холостых.
func _engine_tick() -> void:
	var driver := net_seats[0] != 0
	if missing_for_engine() != "" or (_had_driver and not driver and is_moving()):
		engine_on = false
	_had_driver = driver


# ---------------------------------------------------------------- Съёмные детали

## Какую деталь обслуживает зона взаимодействия (-1 — никакую).
static func part_of(it: Interactable) -> int:
	match it.action:
		&"door":
			return Part.DOOR_0 + it.index
		&"wheel":
			return Part.WHEEL_FL + it.index
		&"unit":
			return Part.ENGINE + it.index
		&"hood":
			return Part.COVER
	return -1


static func is_wheel(part: int) -> bool:
	return part >= Part.WHEEL_FL and part <= Part.WHEEL_RR


static func is_unit(part: int) -> bool:
	return part >= Part.ENGINE and part <= Part.FUEL_TANK


## Агрегаты и кожух: снятые, они лежат на полу салона или на земле ровно, а не падают как дверь.
static func is_cabin_part(part: int) -> bool:
	return is_unit(part) or part == Part.COVER


## Что вообще можно снять и поставить.
static func is_removable(part: int) -> bool:
	return part >= 0 and (part <= Part.WHEEL_RR or is_cabin_part(part))


## Какая другая деталь мешает ("" — никакая).
func part_blocked(part: int) -> String:
	if part in UNDER_HOOD and not is_bay_open():
		return "Сначала откройте кожух"
	if part == Part.ENGINE and has_part(part) and has_part(Part.BELT):
		return "Сначала снимите ремень"
	if part == Part.BELT and not has_part(Part.ENGINE):
		return "Сначала поставьте двигатель"
	return ""


## Почему деталь сейчас нельзя снять или поставить ("" — можно). Спрашивает и подсказка, и владелец машины.
func work_blocked(part: int) -> String:
	if is_moving():
		return _moving_text()
	if part_blocked(part) != "":
		return part_blocked(part)
	if is_unit(part) and engine_on:
		return "Сначала заглушите мотор"
	if part <= Part.DOOR_4 and not is_door_open(part):
		return "Сначала откройте дверь"
	return ""


## Где игрок относительно машины. Тело пассажира стоит в отсеке салона, а не в мире.
func _where(player: Node) -> Vector3:
	if not player.is_in_vehicle(self):
		return to_local(player.global_position)
	return seat_local(player.net_seat).origin if player.net_seat >= 0 else player.net_local_pos


func _hands_busy(player_id: int) -> bool:
	return get_tree().get_nodes_in_group(&"items").any(func(i: Node) -> bool: return i.net_holder_id == player_id)


## Подходит ли снятая деталь к месту: колёса взаимозаменяемы, дверь — только на своё.
static func part_fits(part: int, slot: int) -> bool:
	return part == slot or (is_wheel(part) and is_wheel(slot))


## Где деталь стоит на машине (мировой трансформ).
func part_transform(part: int) -> Transform3D:
	if is_wheel(part):
		return wheels[part - Part.WHEEL_FL].global_transform
	if part == Part.COVER:
		return hood.global_transform
	if is_unit(part):
		return (units.get_child(part - Part.ENGINE) as Node3D).global_transform
	return (doors.get_child(part - Part.DOOR_0) as Node3D).global_transform


func request_detach(part: int, player_id: int) -> void:
	if sync.has_authority():
		rpc_detach(part, player_id)
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_detach, part, player_id)


## Поставить деталь item_part на место slot. Ответ придёт в rpc_attach_result.
func request_attach(slot: int, item_part: int, tire: int, player_id: int) -> void:
	if sync.has_authority():
		rpc_attach(slot, item_part, tire, player_id)
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_attach, slot, item_part, tire, player_id)


@rpc("any_peer")
func rpc_detach(part: int, player_id: int) -> void:
	var who := Net.player_by_id(player_id)
	if not sync.has_authority() or not is_removable(part) or who == null:
		return
	var why := work_blocked(part)
	if not has_part(part):
		why = "Уже снято"  # второй одновременный запрос не создаст вторую деталь
	elif _where(who).distance_to(to_local(part_transform(part).origin)) > REACH:
		why = "Слишком далеко"
	if why != "":
		_send_note(player_id, why)
		return
	var spawner := get_tree().get_first_node_in_group(&"spawner")
	var xf := part_transform(part).orthonormalized()
	# Выносим деталь наружу, чтобы она не появилась внутри кузова.
	var side := to_local(xf.origin).x
	if part in UNDER_HOOD or part == Part.COVER:
		side = _where(who).x  # из середины машины — на сторону того, кто снимал
	var out := global_basis.x * (1.0 if side >= 0.0 else -1.0) * 0.45
	if part == Part.DOOR_3 or part == Part.DOOR_4:
		out = -global_basis.z * 0.5
	if part == Part.RADIATOR:
		out = global_basis.z * 0.7  # вынимают спереди, через решётку
	elif OUTSIDE_X.has(part):
		out = global_basis.x * (signf(out.dot(global_basis.x)) * OUTSIDE_X[part] - to_local(xf.origin).x)
	elif is_unit(part):
		out *= 1.8
	xf.origin += out + Vector3.UP * 0.1
	if part <= Part.DOOR_4:
		# Наклоняем от машины, чтобы дверь упала, а не осталась стоять в проёме.
		xf.basis = Basis(Vector3.UP.cross(out).normalized(), 0.35) * xf.basis
	var free_hands := not _hands_busy(player_id)
	net_parts &= ~(1 << part)
	if part <= Part.DOOR_4:
		net_doors &= ~(1 << (part - Part.DOOR_0))
	if part == Part.COVER:
		net_doors &= ~(1 << HOOD)
	# Задаём после spawn(), как в примерах Photon: через pre_spawn_function значения не доходят.
	var item: CarPart = spawner.spawn(PartScene)
	item.net_part = part
	if is_wheel(part):
		item.net_tire = tire_byte(part - Part.WHEEL_FL)
	if is_cabin_part(part):  # ставим у земли, иначе тяжёлое падает и заваливается набок
		xf = global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, to_local(xf.origin))
		xf.origin += global_basis.y * (item.rest_height(self) - FLOOR_Y + 0.08 - to_local(xf.origin).y)
	item.global_transform = xf
	if is_cabin_part(part) and who.is_in_vehicle(self):
		# Снимали из салона: кладём на пол позади себя, дальше деталь едет с машиной.
		var at: Vector2 = COVER_SPOT if part == Part.COVER else UNITS[part - Part.ENGINE][3]
		item.net_local_pos = Vector3(at.x, item.rest_height(self), at.y)
		item.net_local_rot = Quaternion.IDENTITY
		item.net_vehicle = self
	if free_hands:
		item.deliver(player_id)


@rpc("any_peer")
func rpc_attach(slot: int, item_part: int, tire: int, player_id: int) -> void:
	if not sync.has_authority():
		return
	var who := Net.player_by_id(player_id)
	if who == null or not is_removable(slot) or not part_fits(item_part, slot):
		return
	var why := work_blocked(slot)
	if has_part(slot):
		why = "Место уже занято"
	elif _where(who).distance_to(to_local(part_transform(slot).origin)) > REACH:
		why = "Слишком далеко"
	if why == "":
		net_parts |= 1 << slot
		if is_wheel(slot):
			_set_tire(slot - Part.WHEEL_FL, tire)
		for item in get_tree().get_nodes_in_group(&"items"):
			if item is CarPart and item.net_holder_id == player_id and item.net_part == item_part:
				_installs.append([item, player_id])
	if player_id == Net.local_id():
		rpc_attach_result(why)
	else:
		Fusion.rpc_to_player(player_id, rpc_attach_result, why)


## Поставивший вышел из игры раньше, чем убрал предмет: убираем за него, иначе деталь удвоится.
func _installs_tick() -> void:
	for i in range(_installs.size() - 1, -1, -1):
		if not is_instance_valid(_installs[i][0]) or _installs[i][0].is_queued_for_deletion():
			_installs.remove_at(i)
		elif Net.player_by_id(_installs[i][1]) == null:
			var item: CarPart = _installs[i][0]
			if item.sync.has_authority():
				_installs.remove_at(i)
				get_tree().get_first_node_in_group(&"spawner").despawn(item)
			else:
				item.sync.want_authority(true)


## Выполняется у того, кто ставил: предмет исчезает, только когда владелец машины подтвердил. why — причина отказа.
@rpc("any_peer")
func rpc_attach_result(why: String) -> void:
	if Net.local_player:
		Net.local_player.on_attach_result(why)


@rpc("any_peer")
func rpc_note(text: String) -> void:
	get_tree().call_group(&"hud", &"toast", text)


func _send_note(player_id: int, text: String) -> void:
	if player_id == Net.local_id():
		rpc_note(text)
	else:
		Fusion.rpc_to_player(player_id, rpc_note, text)


## Приводит вид и физику к net_parts. Работает у всех, в том числе у опоздавших.
func _apply_parts() -> void:
	if _shown_parts == net_parts and _shown_hood == int(is_hood_open()) and _shown_tires == net_tires:
		return
	_shown_tires = net_tires
	_shown_parts = net_parts
	_shown_hood = int(is_hood_open())
	for i in UNITS.size():
		(units.get_child(i) as Node3D).visible = has_part(Part.ENGINE + i)
	hood.visible = has_part(Part.COVER)
	for i in DOOR_COUNT:
		(doors.get_child(i) as Node3D).visible = has_part(Part.DOOR_0 + i)
	for i in WHEEL_COUNT:
		wheels[i].visible = has_wheel(i)
		TireLook.apply(wheels[i], tire_state(i), wheels[i].material_overlay as ShaderMaterial)


## Двигатель и ремень под закрытым кожухом не нащупать, а пустое место
## видно лучу, только когда в руках подходящая деталь: иначе оно заслоняло бы соседей.
func _update_unit_uses() -> void:
	# У поднятой крышки зона уходит за неё и к верхнему краю, чтобы не заслонять мотор.
	hood_use.position = Vector3(0, 0.1, 0.55) if is_hood_open() else Vector3(0, -0.02, 0.38)
	var me := Net.local_player
	var cover := has_part(Part.COVER) or (me != null and _held_fits(me, Part.COVER))
	hood_use.collision_layer = Net.LAYER_INTERACT if cover else 0
	# Своё сиденье не должно перехватывать взгляд, когда с него тянутся к мотору.
	for i in SEAT_COUNT:
		var mine := me != null and net_seats[i] == Net.local_id()
		(seat_marker(i).get_node(^"Use") as Area3D).collision_layer = 0 if mine else Net.LAYER_INTERACT
	for i in UNITS.size():
		var part := Part.ENGINE + i
		var reach := is_bay_open() or part not in UNDER_HOOD
		var on: bool = reach and (has_part(part) or (me != null and _held_fits(me, part)))
		(unit_uses.get_child(i) as Area3D).collision_layer = Net.LAYER_INTERACT if on else 0


## Без колеса машина ложится на барабан (uaz_body.gd).
func has_wheel(i: int) -> bool:
	return has_part(Part.WHEEL_FL + i)


# ---------------------------------------------------------------- Покрышки

const WHEEL_NAMES: Array[String] = ["переднее левое", "переднее правое", "заднее левое", "заднее правое"]
const WHEEL_SHORT: Array[String] = ["ПЛ", "ПП", "ЗЛ", "ЗП"]


func tire_byte(i: int) -> int:
	return (net_tires >> (i * 8)) & 255


func tire_state(i: int) -> int:
	return tire_byte(i) & 3 if has_wheel(i) else Tire.NONE


func _set_tire(i: int, byte: int) -> void:
	net_tires = net_tires & ~(255 << (i * 8)) | (byte & 255) << (i * 8)
	_tire_wear[i] = (byte >> 2) / 63.0


func _wear_tire(i: int, amount: float) -> void:
	# Владелец мог смениться: продолжаем с того износа, что пришёл по сети
	var known := (tire_byte(i) >> 2) / 63.0
	_tire_wear[i] = (_tire_wear[i] if absf(_tire_wear[i] - known) < 0.03 else known) + amount
	if _tire_wear[i] >= 1.0:
		_set_tire(i, Tire.RIM)
		_tell_driver("Покрышка разлетелась: %s колесо" % WHEEL_NAMES[i])
	else:
		var wear := _tire_wear[i]
		net_tires = net_tires & ~(255 << (i * 8)) | (Tire.FLAT | int(wear * 63.0) << 2) << (i * 8)


func _burst_tire(i: int) -> void:
	_set_tire(i, Tire.FLAT)
	_tell_driver("Пробито %s колесо" % WHEEL_NAMES[i])


func _tell_driver(text: String) -> void:
	if net_seats[0] != 0:
		_send_note(net_seats[0], text)


## Целое спустить, спущенное накачать, на голый диск надеть новую покрышку.
func request_tire(i: int, player_id: int) -> void:
	if sync.has_authority():
		rpc_tire(i, tire_state(i), player_id)
	else:
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_tire, i, tire_state(i), player_id)


## seen — что видел игрок: если колесо уже изменилось, второй запрос ничего не испортит.
@rpc("any_peer")
func rpc_tire(i: int, seen: int, player_id: int) -> void:
	if not sync.has_authority() or i < 0 or i >= WHEEL_COUNT or not has_wheel(i) or tire_state(i) != seen:
		return
	if is_moving():
		_send_note(player_id, _moving_text())
		return
	_set_tire(i, Tire.FLAT if seen == Tire.OK else Tire.OK)


## Спущенные колёса сплющены там, где под ними земля.
func _flatten_tires() -> void:
	for i in WHEEL_COUNT:
		if tire_state(i) != Tire.FLAT:
			continue
		var hub := wheels[i].global_position
		_ray.from = hub
		_ray.to = hub + Vector3.DOWN * wheel_radius
		var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
		var height := wheel_radius if hit.is_empty() else clampf(hub.distance_to(hit.position), 0.22, wheel_radius)
		TireLook.flatten(wheels[i], height, wheels[i].material_overlay as ShaderMaterial)


## Что с колёсами, для строки водителя.
func tires_text() -> String:
	var out := ""
	for i in WHEEL_COUNT:
		match tire_state(i):
			Tire.FLAT: out += "   %s спущено" % WHEEL_SHORT[i]
			Tire.RIM: out += "   %s без покрышки" % WHEEL_SHORT[i]
			Tire.NONE: out += "   %s нет колеса" % WHEEL_SHORT[i]
	return out


# ---------------------------------------------------------------- Действия

## Что игрок может сделать с тем, на что смотрит. Считает каждый у себя, поэтому подсказка
## и причина отказа одинаковы у владельца машины и у остальных.
func get_actions(player: Node, it: Interactable) -> Array:
	var part := part_of(it)
	var seated: bool = player.net_seat >= 0
	if seated and part >= 0:
		return _seated_actions(player, it, part)
	var out := []
	if part >= 0 and not has_part(part):
		if _held_fits(player, part):
			out.append(_attach_action(player, it, part))
		elif it.action == &"wheel":
			out.append(ActionHold.note("Здесь нет колеса", it))
		elif it.action == &"unit":
			out.append(ActionHold.note("Здесь нет %s" % UNITS[it.index][1], it))
	match it.action:
		&"wheel":
			if has_part(part):
				var state := tire_state(it.index)
				out.append(_detach_action(player, it, part, ActionHold.USE))
				out.append(ActionHold.make(&"tire", ActionHold.EXTRA, ["спустить", "накачать", "надеть новую покрышку"][state],
						ActionHold.TIME[["flat", "inflate", "tire"][state]], _moving_text(), it))
		&"hood", &"unit":
			out.append_array(_bay_actions(player, it, part))
		&"door":
			if has_part(part):
				out.append(_door_action(it))
			if is_door_open(it.index):
				if player.is_in_vehicle(self):
					out.append(ActionHold.make(&"leave", ActionHold.USE, "выйти", ActionHold.TIME.seat, "", it))
				elif it.param >= 0:
					out.append(ActionHold.make(&"sit", ActionHold.USE, "сесть за руль" if it.param == 0 else "сесть",
							ActionHold.TIME.seat, "Место занято" if net_seats[it.param] != 0 else "", it))
				else:
					out.append(ActionHold.make(&"enter", ActionHold.USE, "залезть в салон", ActionHold.TIME.seat, "", it))
				if has_part(part):
					out.append(_detach_action(player, it, part, ActionHold.EXTRA))
		&"seat":
			if net_seats[it.index] != 0:
				out.append(ActionHold.note("Занято", it))
			else:
				var to := "пересесть" if seated else "сесть"
				out.append(ActionHold.make(&"sit", ActionHold.USE, to + " за руль" if it.index == 0 else to, 0.0, "", it))
	return out


## Сидя достаём до своей двери, а с передних мест на стоящей машине — до кожуха и агрегатов.
func _seated_actions(player: Node, it: Interactable, part: int) -> Array:
	var door: int = CAB_SEAT_EXIT_DOOR.get(player.net_seat, -1)
	if door < 0:
		return []
	if it.action == &"door":
		return [_door_action(it)] if it.index == door and has_part(part) else []
	if not is_cabin_part(part) or is_moving():
		return []
	if has_part(part):
		return _bay_actions(player, it, part)
	return [_attach_action(player, it, part)] if _held_fits(player, part) else []


func _bay_actions(player: Node, it: Interactable, part: int) -> Array:
	if not has_part(part):
		return []
	var out := []
	if it.action == &"hood":
		out.append(ActionHold.make(&"hood", ActionHold.USE, "закрыть кожух" if is_hood_open() else "открыть кожух мотора", 0.0, "", it))
	elif is_hood_open() and (part in UNDER_HOOD or part == Part.RADIATOR):
		out.append(ActionHold.make(&"hood", ActionHold.USE, "закрыть кожух", 0.0, "", it))
	out.append(_detach_action(player, it, part, ActionHold.USE))
	return out


func _door_action(it: Interactable) -> Dictionary:
	return ActionHold.make(&"door", ActionHold.USE, "закрыть дверь" if is_door_open(it.index) else "открыть дверь", 0.0, "", it)


func _detach_action(player: Node, it: Interactable, part: int, key: StringName) -> Dictionary:
	var what: String = UNITS[part - Part.ENGINE][0] if is_unit(part) else "колесо" if is_wheel(part) else "кожух" if part == Part.COVER else "дверь"
	return ActionHold.make(&"detach", key, "снять %s%s" % [what, " (руки заняты, ляжет рядом)" if player.net_held else ""],
			work_time(part), work_blocked(part), it)


func _attach_action(player: Node, it: Interactable, part: int) -> Dictionary:
	return ActionHold.make(&"attach", ActionHold.HANDS, "поставить %s" % player.net_held.display_name, work_time(part), work_blocked(part), it)


## Сколько снимать или ставить деталь, с.
static func work_time(part: int) -> float:
	if is_unit(part):
		return ActionHold.TIME[["motor", "radiator", "battery", "belt", "tank"][part - Part.ENGINE]]
	return ActionHold.TIME["cover" if part == Part.COVER else "wheel" if is_wheel(part) else "door"]


func _held_fits(player: Node, slot: int) -> bool:
	return player.net_held is CarPart and part_fits(player.net_held.net_part, slot)


func perform(player: Node, it: Interactable, id: StringName) -> void:
	match id:
		&"attach":
			player.install_held(self, part_of(it))
		&"detach":
			request_detach(part_of(it), player.player_id())
		&"tire":
			request_tire(it.index, player.player_id())
		&"hood":
			request_door(HOOD, not is_hood_open())
		&"door":
			request_door(it.index, not is_door_open(it.index))
		&"leave":
			player.exit_vehicle(door_outside_world(it.index))
		&"enter":
			player.enter_vehicle(self, door_inside_local(it.index))
		&"sit":
			player.request_seat(self, it.param if it.action == &"door" else it.index)


## Действия водителя, которым не нужен прицел. Пустой текст — подсказки нет, но при нажатии придёт причина.
func driver_actions() -> Array:
	var engine: Dictionary
	if engine_on:
		var fast := absf(speed) * 3.6 > STOP_ENGINE_KMH
		engine = ActionHold.make(&"engine", ActionHold.HANDS, "" if fast else "заглушить мотор", 0.0, "Мотор глушат почти на месте" if fast else "")
	else:
		var lost := missing_for_engine()
		engine = ActionHold.make(&"engine", ActionHold.HANDS, "" if lost else "завести мотор", ActionHold.TIME.engine, "Мотор не заведётся: нет %s" % lost if lost else "")
	return [engine, ActionHold.make(&"respawn", &"respawn", "", ActionHold.TIME.rescue), ActionHold.make(&"reset_mud", &"reset_mud", "", ActionHold.TIME.rescue)]


func perform_driver(id: StringName) -> void:
	match id:
		&"engine":
			request_engine(not engine_on)
		&"respawn":
			if sync.has_authority():
				respawn()
		&"reset_mud":
			Fusion.rpc(rpc_mud_reset, Net.local_id())
			rpc_mud_reset(0)


# ---------------------------------------------------------------- Владение

func _on_authority_requested(requester_id: int) -> bool:
	# Машину отдаём только тому, кто сидит за рулём.
	return net_seats[0] == requester_id


func _on_authority_response(accepted: bool) -> void:
	if not accepted and not sync.has_authority():
		sync.want_authority(false)


func _on_authority_changed(has_auth: bool) -> void:
	if has_auth:
		_take_over()
		await Net.settle_authority()  # иначе освобождённое место у других останется занятым
		if is_inside_tree() and sync.has_authority():
			_cleanup_seats()


func _ownership_tick(delta: float) -> void:
	_claim_timer -= delta
	var me := Net.local_id()
	# Только что получил место водителя — прошу машину сразу, не дожидаясь таймера.
	var driving := me != 0 and net_seats[0] == me
	if driving and not _was_driving:
		_claim_timer = 0.0
	_was_driving = driving
	if _claim_timer > 0.0:
		return
	_claim_timer = 1.0
	if me == 0:
		return
	if net_seats[0] == me and not sync.has_authority():
		# Я за рулём, но машина ещё не моя: прошу у владельца (или забираю сироту).
		sync.want_authority(true)
	elif sync.get_owner_id() == 0 and Net.is_master():
		# Владелец вышел из игры: машину подбирает мастер-клиент.
		sync.want_authority(true)
	elif sync.has_authority():
		_cleanup_seats()


## Освобождает места игроков, которых больше нет в комнате.
func _cleanup_seats() -> void:
	var present := {}
	for p in get_tree().get_nodes_in_group("players"):
		present[p.sync.get_owner_id()] = true
	var s: Array[int] = net_seats.duplicate()
	var changed := false
	for k in s.size():
		if s[k] != 0 and not present.has(s[k]):
			s[k] = 0
			changed = true
	if changed:
		net_seats = s


# ---------------------------------------------------------------- Езда

## Клавиши читает только тот, кто сидит за рулём. Без водителя машина стоит на ручнике.
func _driver_input() -> Vector3:
	if net_seats[0] == 0 or net_seats[0] != Net.local_id():
		return Vector3(0, 0, 1)
	var turn := Input.get_axis(&"steer_left", &"steer_right") if has_part(Part.STEERING_WHEEL) else 0.0
	return Vector3(_pedals(), turn, Input.get_action_strength(&"handbrake"))


## W без Shift — не полный газ, с Ctrl — ползучий.
func _pedals() -> float:
	var gas := Input.get_axis(&"brake_reverse", &"throttle")
	if Input.is_action_pressed(&"crawl"):
		gas *= crawl_throttle
	elif not Input.is_action_pressed(&"boost") and (gas > 0.0) == (gear >= 0):
		gas *= cruise_throttle  # только газ: тормозят всегда в полную силу
	return gas


func _unhandled_input(event: InputEvent) -> void:
	if not sync.has_authority() or net_seats[0] == 0 or net_seats[0] != Net.local_id():
		return
	if event.is_action_pressed(&"toggle_4wd"):
		four_wheel_drive = not four_wheel_drive
	elif event.is_action_pressed(&"toggle_low"):
		if not set_low_range(not low_range):
			_send_note(Net.local_id(), "Пониженная включается только почти на месте")
	elif event.is_action_pressed(&"toggle_lock"):
		diff_lock = not diff_lock


## Строка для водителя: скорость, передача и что включено.
func dash_text() -> String:
	var g: String = {-1: "R", 0: "N"}.get(gear, str(gear))
	if missing_for_engine() != "":
		return "Мотор не работает: нет %s" % missing_for_engine()
	if not engine_on:
		return "%d км/ч   мотор заглушен" % roundi(absf(speed) * 3.6) + tires_text()
	return "%d км/ч   передача %s   %s%s%s" % [roundi(absf(speed) * 3.6), g, "4×4" if four_wheel_drive else "4×2",
		"   пониженная" if low_range else "", "   блокировка" if diff_lock else ""] + tires_text()


## Ремень бежит, а вентилятор крутится, пока работает мотор. Только вид, по сети ничего не шлём:
## у чужой копии обороты прикидываем по скорости и передаче.
func _spin_belt(delta: float) -> void:
	if not engine_on or not has_part(Part.BELT):
		return
	var rpm := engine_rpm
	if not sync.has_authority():
		rpm = clampf(absf(speed) / wheel_radius * absf(total_ratio(gear)) * RAD_TO_RPM, idle_rpm, max_rpm)
	var run := rpm / RAD_TO_RPM * CRANK_PULLEY * delta
	_belt_travel = fposmod(_belt_travel + run, 1.0441)
	_belt_material.set_shader_parameter(&"travel", _belt_travel)
	fan.rotation.z = fposmod(fan.rotation.z - run / PUMP_PULLEY, TAU)


# ---------------------------------------------------------------- Ходовая по сети

func _publish() -> void:
	net_steer = -steer / deg_to_rad(max_steer_deg)
	net_throttle = throttle if gear >= 0 else -throttle
	net_brake = maxf(brake, handbrake)
	var t := 0
	var o := 0
	for i in WHEEL_COUNT:
		t |= clampi(roundi((travel[i] + 0.25) / 0.5 * 255.0), 0, 255) << (i * 8)
		# Корень: на малых оборотах точность важнее
		var w := clampf(omega[i] / 120.0, -1.0, 1.0)
		o |= roundi((signf(w) * sqrt(absf(w)) + 1.0) * 127.0) << (i * 8)
	net_travel = t
	net_omega = o
	net_drive = (gear + 1) | int(four_wheel_drive) << 3 | int(low_range) << 4 | int(diff_lock) << 5 | int(engine_on) << 6


func _receive(delta: float) -> void:
	speed = -frame().basis.z.dot(linear_velocity)
	gear = (net_drive & 7) - 1
	four_wheel_drive = net_drive & 8 != 0
	low_range = net_drive & 16 != 0
	diff_lock = net_drive & 32 != 0
	engine_on = net_drive & 64 != 0
	var k := 1.0 - exp(-18.0 * delta)
	steer = lerpf(steer, -net_steer * deg_to_rad(max_steer_deg), k)
	_aim_wheels()
	var xf := frame()
	for i in WHEEL_COUNT:
		travel[i] = lerpf(travel[i], ((net_travel >> (i * 8)) & 255) / 255.0 * 0.5 - 0.25, k)
		var w := ((net_omega >> (i * 8)) & 255) / 127.0 - 1.0
		omega[i] = lerpf(omega[i], signf(w) * w * w * 120.0, k)
		slip_speed[i] = omega[i] * _radius(i) - speed
		on_ground[i] = 1 if travel[i] > 0.02 - travel_droop[i >> 1] else 0
		var hub := xf * (_hub[i] + Vector3.UP * travel[i])
		sink[i] = 0.0
		if mud and mud.contains(hub):
			sink[i] = maxf(mud.rest(hub.x, hub.z) - (hub.y - _radius(i)), 0.0)


# ---------------------------------------------------------------- Грязь по сети

func _mud_tick(delta: float) -> void:
	if mud == null or Net.local_id() == 0:
		return
	_mud_timer -= delta
	if sync.has_authority():
		_mud_asked = true
		var packet := mud.collect(delta)
		if not packet.is_empty():
			Fusion.rpc(rpc_mud, Net.local_id(), packet)
		if _mud_timer > 0.0:
			return
		_mud_timer = 0.03
		for id: int in _mud_guests.keys():
			var part := mud.snapshot(_mud_guests[id])
			if part.is_empty():
				_mud_guests.erase(id)
				Fusion.rpc_to_player(id, rpc_mud_done)
			else:
				Fusion.rpc_to_player(id, rpc_mud, Net.local_id(), part)
	elif not _mud_asked and _mud_timer <= 0.0 and sync.get_owner_id() != 0:
		# Вошли в игру: просим всё, что наездили до нас. Владелец мог выйти на полпути — повторяем.
		_mud_timer = 8.0
		Fusion.rpc_to(Fusion.TARGET_OWNER, rpc_mud_request, Net.local_id())


@rpc("any_peer")
func rpc_mud(from: int, packet: PackedByteArray) -> void:
	if mud and from != Net.local_id():
		mud.apply(packet)


@rpc("any_peer")
func rpc_mud_request(player_id: int) -> void:
	if mud and sync.has_authority():
		_mud_guests[player_id] = mud.touched_tiles()


@rpc("any_peer")
func rpc_mud_done() -> void:
	_mud_asked = true


## Разровнять грязь и помыть машину.
@rpc("any_peer")
func rpc_mud_reset(from: int) -> void:
	if mud and from != Net.local_id():
		mud.reset()
		($MudEffects as Node).clean()


# ---------------------------------------------------------------- Анимации (на всех клиентах)

func _animate(delta: float) -> void:
	if steering_wheel:
		steering_wheel.rotation.y = lerpf(steering_wheel.rotation.y,
				net_steer * deg_to_rad(max_steer_deg) * steering_wheel_ratio, 1.0 - exp(-15.0 * delta))
	if speed_needle and delta > 0.0:
		var kmh := (global_position - _needle_from).length() / delta * 3.6
		_needle_from = global_position
		if kmh < 300.0:  # не телепорт
			_needle_kmh = lerpf(_needle_kmh, minf(kmh, 165.0), 1.0 - exp(-4.0 * delta))
		speed_needle.rotation.z = deg_to_rad(135.0 - 270.0 * _needle_kmh / 160.0)
	if gas_pedal:
		gas_pedal.rotation.x = -0.35 * maxf(net_throttle, 0.0)
	if brake_pedal:
		brake_pedal.rotation.x = -0.35 * maxf(maxf(-net_throttle, 0.0), net_brake)
	_hood_amount = move_toward(_hood_amount, 1.0 if is_hood_open() else 0.0, delta * 2.0)
	hood.rotation.x = -deg_to_rad(HOOD_ANGLE) * _hood_amount
	for i in mini(doors.get_child_count(), DOOR_COUNT):
		var target := 1.0 if is_door_open(i) else 0.0
		_door_amount[i] = move_toward(_door_amount[i], target, delta * 2.5)
		var hinge := doors.get_child(i) as Node3D
		var angle := deg_to_rad(float(hinge.get_meta(&"open_angle_deg", 80.0)))
		var slide: Vector3 = hinge.get_meta(&"slide", Vector3.ZERO)
		var t := _door_base[i]
		if slide != Vector3.ZERO:
			t.origin += slide * _door_amount[i]  # сдвижная дверь
		else:
			t.basis = t.basis * Basis(Vector3.UP, angle * _door_amount[i])
		hinge.transform = t


# ---------------------------------------------------------------- Отсек салона

func _build_interior() -> void:
	var template := $InteriorShapes as Node3D
	interior = StaticBody3D.new()
	interior.name = "Interior_%d" % get_instance_id()
	interior.collision_layer = Net.LAYER_INTERIOR
	interior.collision_mask = 0
	for c in template.get_children():
		if c is CollisionShape3D:
			var d := (c as CollisionShape3D).duplicate() as CollisionShape3D
			d.disabled = false
			d.transform = template.transform * c.transform
			interior.add_child(d)
	_interior_count += 1
	# Каждой машине свой отсек, по 100 м друг от друга.
	_interior_origin = INTERIOR_BASE + Vector3(_interior_count * 100.0, 0, 0)
	interior.position = _interior_origin
	get_tree().current_scene.add_child.call_deferred(interior)
