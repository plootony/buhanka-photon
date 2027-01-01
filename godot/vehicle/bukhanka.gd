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

const SEAT_COUNT := 4 ## Водитель, пассажир и двое на лавке за кабиной
const DOOR_COUNT := 5
const WHEEL_COUNT := 4
const FLOOR_Y := 0.656 ## Пол салона, м (tools/uaz452.py: FLOOR_Y)
const INTERIOR_BASE := Vector3(0, -5000, 0)

const PartScene := preload("res://parts/car_part.tscn")
const ActionHold := preload("res://interaction/action_hold.gd")

## Биты net_parts: что установлено на машине. Двери, колёса и агрегаты снимаются и ставятся,
## остальное пока только хранится (руль уже влияет на управление).
## Двери: 0 водитель, 1 пассажир, 2 боковая, 3 задняя левая, 4 задняя правая.
enum Part { DOOR_0, DOOR_1, DOOR_2, DOOR_3, DOOR_4, WHEEL_FL, WHEEL_FR, WHEEL_RL, WHEEL_RR,
	STEERING_WHEEL, HEADLIGHTS, ROOF_RACK, LADDER,
	ENGINE, RADIATOR, BATTERY, BELT, FUEL_TANK, COVER, CLUTCH }
const ALL_PARTS := (1 << 20) - 1

## Агрегаты: по этому порядку идут UNITS, CarPart.UNIT_MESHES, узлы Units и UnitUses. Номер в нём — unit_index().
const UNIT_PARTS: Array[int] = [Part.ENGINE, Part.RADIATOR, Part.BATTERY, Part.BELT, Part.FUEL_TANK, Part.CLUTCH]
## Чей износ по порядку лежит в net_looks: съёмные детали как в Part, потом пять частей кузова (PartLook.ZONE_NAMES) и ходовая.
const LOOK_PARTS: Array[int] = [Part.DOOR_0, Part.DOOR_1, Part.DOOR_2, Part.DOOR_3, Part.DOOR_4,
	Part.WHEEL_FL, Part.WHEEL_FR, Part.WHEEL_RL, Part.WHEEL_RR,
	Part.ENGINE, Part.RADIATOR, Part.BATTERY, Part.BELT, Part.FUEL_TANK, Part.COVER, Part.CLUTCH]
const LOOK_COVER := 14
const LOOK_BODY := 16
const LOOK_CHASSIS := 21
const LOOK_COUNT := 22
## По порядку UNIT_PARTS: что снять, чего нет, вес в кг, где лежит в салоне после снятия.
const UNITS := [
	["двигатель", "двигателя", 166.0, Vector2(0.0, -1.72)],
	["радиатор", "радиатора", 10.0, Vector2(-0.2, -0.95)],
	["аккумулятор", "аккумулятора", 22.0, Vector2(0.25, -0.85)],
	["ремень", "ремня", 1.0, Vector2(0.2, -0.68)],
	["бензобак", "бензобака", 17.0, Vector2(0.0, -1.65)],
	["диск сцепления", "диска сцепления", 5.0, Vector2(-0.2, -0.73)],
]
## Бит кожуха мотора в net_doors: открывается той же просьбой, что и дверь.
const HOOD := DOOR_COUNT
## Дальше в net_doors козырьки водителя и пассажира: бит — козырёк опущен.
const VISOR := HOOD + 1
const VISOR_COUNT := 2
const VISOR_ANGLE := 79.0 ## Поднятый виден водителю ребром; в файле модели козырёк опущен
const DOME := VISOR + VISOR_COUNT ## и плафоны салона: бит — включены
const STOP_ENGINE_KMH := 8.0 ## Быстрее мотор не глушится, как в DayZ
const REACH := 4.0 ## Дальше от детали игрок до неё не дотянется, м
const HOOD_ANGLE := 80.0 ## Шарнир сзади, вверх поднимается передний край
## Сам кожух (Part.COVER) тоже снимается: вес в кг и где лежит в салоне, если руки заняты.
const COVER_MASS := 6.0
const COVER_SPOT := Vector2(0.0, -1.3)
## До чего добираются только через открытый или снятый кожух.
const UNDER_HOOD: Array[int] = [Part.ENGINE, Part.BELT, Part.CLUTCH]
## Как далеко от середины машины ставим снятое снаружи, м: мимо колеса и не друг на друга.
const OUTSIDE_X := {Part.ENGINE: 1.5, Part.BELT: 2.05, Part.BATTERY: 1.25, Part.COVER: 1.5, Part.CLUTCH: 2.05}
## Что куда заливают из канистры.
const FLUIDS := {Part.FUEL_TANK: Canister.Fluid.FUEL, Part.RADIATOR: Canister.Fluid.WATER, Part.ENGINE: Canister.Fluid.OIL}
## Удар по кузову копится, пока длится, и забывается с такой скоростью, м/с²: упереться в стену с газом — не удар.
const HIT_FADE := 20.0
const FRONT_Z := 1.6 ## Дальше вперёд от середины машины — передок, м
const FRONT_NORMAL := 0.8 ## Удар передком — не дальше 37° от продольной оси: клюнуть носом в землю после горки не считается
## Толкать машину: сила одного человека, Н, скорость, на которой она пропадает (бег), м/с, и где он упирается, м.
const PUSH_FORCE := 650.0
const PUSH_SPEED := 6.0
const PUSH_FRONT := 2.08
const PUSH_REAR := -2.25
const PUSH_WIDTH := 0.9
const PUSH_HEIGHT := 0.6 ## Бампер: ниже середины масс, поэтому машину не поднимает
const PUSH_LAG := 1.0 ## Насколько игрок может отстать от машины по сети, м
## Радиусы шкивов коленвала и помпы, м: от них скорость ремня и вентилятора.
const CRANK_PULLEY := 0.068
const PUMP_PULLEY := 0.072
const BELT_LENGTH := 1.0441 ## м, то же в belt.gdshader

## Дальше от открытой двери до вещей в салоне снаружи не дотянуться, м (от места, куда из неё выходят)
const SALON_REACH := 1.5

## Через какую дверь выходят с сидений кабины (сиденье -> дверь).
const CAB_SEAT_EXIT_DOOR := {0: 0, 1: 1}
## Аккумулятор стоит на полу за сиденьем водителя: снаружи до него достают через переднюю или боковую дверь, от задних далеко.
const BATTERY_DOORS: Array[int] = [0, 1, 2]

static var _interior_count := 0

## Свободный проход в салоне (локально): от пола, между кожухами задних колёс, от задних дверей до лавки. Предмет кладём в него целиком.
@export var cargo_bounds := AABB(Vector3(-0.565, FLOOR_Y, -2.15), Vector3(1.13, 1.25, 2.2))
## Во сколько раз руль поворачивается сильнее колёс (визуально).
@export var steering_wheel_ratio := 7.0

@onready var sync: Node = $FusionSharedReplicator
## Середина кузова: с 800 кг и двумя людьми впереди выходит паспортное 1260/1410 кг по осям
const CARGO_POS := Vector3(0, 0.83, -0.85)
@export var cargo := 0.0 ## Груз в салоне, кг (паспортный предел 800)
@export var person_mass := 75.0 ## Вес одного игрока, кг
@export var fuel_rate := 10.0 ## Во сколько раз расход больше настоящего: карта маленькая
@onready var seats: Node3D = $Seats
@onready var doors: Node3D = $Doors
@onready var mud_effects: Node3D = $MudEffects
@onready var units: Node3D = $Units
@onready var unit_uses: Node3D = $UnitUses
@onready var fan: Node3D = $Units/Engine/Fan
@onready var belt: MeshInstance3D = $Units/Belt
@onready var hood: Node3D = $Hood
@onready var hood_use: Area3D = $Hood/HoodUse
## Горловины слева и справа ведут в один бак.
@onready var filler_uses: Node3D = $FillerUses
@onready var door_uses: Node3D = $DoorUses
@onready var stands: Node3D = $Stands
@onready var visors: Array[Node3D] = [$Cab/Visor0, $Cab/Visor1]
@onready var steering_wheel: Node3D = $Cab/SteeringColumn/SteeringWheel
## Стрелка спидометра: 0 км/ч — влево и чуть вниз (105° от вертикали), 160 — вправо и чуть вниз, вся шкала 210°.
@onready var speed_needle: Node3D = $Cab/SpeedGauge/Needle
var _needle_from := Vector3.ZERO  # где машина была кадр назад: у копий других игроков скорости тела нет
var _needle_kmh := 0.0
## Экран щитка (dash_screen.gdshader): столбики топлива и температуры — доли шкалы 0..1, пробег каждый игрок считает сам, как стрелку.
const TEMP_SCALE := Vector2(40.0, 120.0) ## °C внизу и вверху столбика
const ODOMETER := 835.0 ## Пробег новой машины, км
var fuel_bar := 0.0
var temp_bar := 0.0
var trip_km := 0.0
@onready var _screen := ($Cab/SpeedGauge/Screen as MeshInstance3D).mesh.surface_get_material(0) as ShaderMaterial
@onready var dash_lamps: Node3D = $Cab/SpeedGauge
@onready var lights: CarLights = $Lights

# --- Реплицируемые свойства (регистрируются в панели FusionSharedReplicator) ---
## Номер машины в комнате, по нему на неё ссылаются игроки и предметы.
var net_vid := 0
var net_steer := 0.0 ## поворот колёс, доля от предела, влево — плюс
var net_throttle := 0.0
var net_brake := 0.0
## Кто где сидит: номер игрока или 0. max_capacity = 4.
var _load: Array[Vector4] = []
var net_seats: Array[int] = [0, 0, 0, 0]
var net_doors := 0
var net_parts := ALL_PARTS
## Покрышки, по байту на колесо: биты 0–1 — Tire (без NONE), 2–7 — износ спущенной.
var net_tires := 0
## Ходовая для остальных игроков, по байту на колесо.
var net_travel := 0
var net_omega := 0
## Передача (биты 0–2, плюс 1), полный привод, пониженная, блокировка, мотор, ручник.
var net_drive := 1
## Сколько грязи налипло: кузов 8 бит, колёса по 6. Пишет mud_effects.gd.
var net_dirt := 0
## Топливо, вода, температура, радиатор, по байту (EngineState.pack).
var net_engine := EngineState.new().pack()
## Последняя заливка: номер просьбы 8 бит, игрок 8 бит, принято сотых литра. По ней новый владелец не примет её второй раз.
var net_pour := 0
## Ресурс мотора, ремень, заряд и обороты, по байту (EngineState.pack_wear).
var net_wear := EngineState.new().pack_wear(0.0)
## Масло, сцепление и его нагрев, см. EngineState.pack_extra.
var net_extra := EngineState.new().pack_extra()
## Износ по порядку LOOK_PARTS, кузова и ходовой, числа PartLook. У снятой детали 0: её износ уехал с ней.
var net_looks: Array[int] = _no_looks()
## Переключатели света и поворотников, биты CarLights. Меняет водитель.
var net_lights := 0

## Локальный, не сетевой отсек салона.
var interior: StaticBody3D
var _interior_origin := Vector3.ZERO

var _door_amount: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var _hood_amount := 0.0
var _visor_amount: Array[float] = [0.0, 0.0]
var _belt_travel := 0.0
var _belt_material := ShaderMaterial.new()
var _uses_for := [] ## Для чего расставлены зоны действий
var _door_shown: Array[float] = [-1.0, -1.0, -1.0, -1.0, -1.0] ## Как двери сейчас повёрнуты: стоячую не трогаем
var _door_base: Array[Transform3D] = []
var _claim_timer := 0.0
var _was_driving := false
var _had_driver := false
var _installs := []  ## [предмет, кто ставил]: деталь уже на машине, ждём, пока он уберёт предмет
var motor := EngineState.new() ## у владельца точный, у остальных из net_engine, net_wear и net_extra
var _stage := 0       ## о каком износе мотора водитель уже знает (EngineState.wear_stage)
var _lack := 0        ## знает ли он, чего не хватает охлаждению работающего мотора (EngineState.coolant_lack)
var _dry := false     ## и знает ли он, что у работающего мотора нет давления масла
var _clutch_hot := false   ## и знает ли он, что сцепление горит
var _clutch_burnt := false ## и что сгорело
var _hit := 0.0       ## текущий удар передком, м/с
var _ahead_v := 0.0   ## скорость вперёд тик назад
var _hit_done := 0.0  ## за какую его часть радиатор уже повреждён
var _poured := {}     ## игрок -> [номер просьбы, сколько принято, почему нет]: на повтор отвечаем тем же
var _pours := []      ## [канистра, игрок, сколько в ней должно остаться]: ждём, пока он её убавит
var _shown_parts := -1
var _shown_hood := -1
var _shown_tires := -1
var _shown_looks: Array[int] = []
var _look_meshes: Array[Array] = []  ## по порядку net_looks: какие меши показывают это число
var _tire_wear: Array[float] = [0.0, 0.0, 0.0, 0.0]  ## точный износ у владельца, в сеть идёт округлённый
var _mud_asked := false      ## снимок грязи получен целиком
var _mud_timer := 0.0
var _sunk := 0.0             ## сколько уже в озере или под землёй, с
var _mud_guests := {}        ## кому досылаем снимок: номер игрока -> плитки каждого поля


func _ready() -> void:
	add_to_group("vehicles")
	Mood.car = self
	# Сглаживается сама машина. Двери, колёса и руль двигаются каждый кадр внутри неё и просто едут с ней
	for c: Node in get_children():
		if c.physics_interpolation_mode == PHYSICS_INTERPOLATION_MODE_INHERIT:
			c.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF
	for i in doors.get_child_count():
		_door_base.append((doors.get_child(i) as Node3D).transform)
	_belt_material.shader = preload("res://vehicle/belt.gdshader")
	belt.material_override = _belt_material
	$Shine.process_mode = PROCESS_MODE_ALWAYS # ручка отражений видна и на паузе
	Gfx.upgrade(self)
	if Gfx.ultra:
		_dress()
		Gfx.light_cabin(self)
	for u: GeometryInstance3D in units.find_children("*", "GeometryInstance3D"):
		u.visibility_range_end = 0.0 if Gfx.ultra else 25.0  # издалека агрегатов не видно, видеокарту не нагружаем
	for c: GeometryInstance3D in $Cab.find_children("*", "GeometryInstance3D"):
		c.visibility_range_end = 0.0 if Gfx.ultra else 30.0  # салон снаружи виден только через окна вблизи
	_setup_physics()
	_build_interior()
	_find_look_meshes()
	_apply_parts()
	_show_looks()
	Gfx.warm(self, [$Chassis, doors, units, hood])
	sync.authority_requested.connect(_on_authority_requested)
	sync.authority_response.connect(_on_authority_response)
	sync.authority_changed.connect(_on_authority_changed)


## Ultra: слой машины (её отражения и задние фонари её саму не видят, свет кабины — только её) и отделка кабины.
func _dress() -> void:
	for v: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		v.layers = Mirror.HIDDEN if v is GPUParticles3D else CarShine.LAYER
	($Cab/SteeringColumn/SteeringWheel/Mesh as MeshInstance3D).set_instance_shader_parameter(&"wear", 1.0)  # оплётка вытерта руками
	for v in visors:
		var mesh := v.get_node(^"Mesh") as MeshInstance3D
		for i in mesh.mesh.get_surface_count():
			# Светлый винил ночью горел полосой под потолком: темнее, в цвет потолка
			var m := mesh.mesh.surface_get_material(i).duplicate() as StandardMaterial3D
			m.albedo_color *= Color(0.14, 0.14, 0.15)
			m.metallic_specular = 0.15
			mesh.set_surface_override_material(i, m)


func _exit_tree() -> void:
	if Mood.car == self:
		Mood.car = null
	if is_instance_valid(interior):
		interior.queue_free()


func _physics_process(delta: float) -> void:
	_ownership_tick(delta)
	_apply_parts()
	_show_looks()
	_update_unit_uses()
	_set_simulated(sync.has_authority())
	_load_tick()
	if sync.has_authority():
		_engine_tick()
		_installs_tick()
		_pours_tick()
		_push_tick()
		_simulate(delta)
		lights.cancel_turn()
		_heat_tick(delta)
		_sunk = _sunk + delta if Land.lost(global_position) else 0.0
		if global_position.y < -30.0 or _sunk > 1.5:
			respawn()
		_publish()
	else:
		_had_driver = net_seats[0] != 0
		_receive(delta)
	_mud_tick(delta)


## На дороге ставит на полотно рядом, на свою полосу, а на полигоне — на колёса там же, где машина.
func respawn() -> void:
	if not Land.live:
		super()
		return
	var t := Land.road_at(clampf(Land.road_s(global_position), 15.0, Land.road_length - 15.0))
	if t.basis.z.dot(frame().basis.z) < 0.0:
		t = t.rotated_local(Vector3.UP, PI)
	place(_free_spot(t.translated_local(Vector3(RoadPilot.LANE, 1.2, 0.0))))
	_sunk = 0.0


## Лежащие предметы — строки списка без тел: здесь они нужны настоящие, иначе машину поставит прямо на них.
func _free_spot(t: Transform3D) -> Transform3D:
	if ItemTable.live:
		ItemTable.live.crowd(t.origin, 16.0)
	return super(t)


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
		if not has_part(UNIT_PARTS[i]):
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

## Горят ли сзади красные огни: их отражает мокрая дорога.
func tail_lit() -> bool:
	return lights.is_side_lit() or lights.is_stopping()


func is_door_open(i: int) -> bool:
	# Снятая дверь — это всегда открытый проём.
	return not has_part(Part.DOOR_0 + i) or net_doors & (1 << i) != 0


func has_part(p: int) -> bool:
	return net_parts & (1 << p) != 0


func is_hood_open() -> bool:
	return net_doors & (1 << HOOD) != 0


func is_visor_down(i: int) -> bool:
	return net_doors & (1 << (VISOR + i)) != 0


func is_dome_on() -> bool:
	return net_doors & (1 << DOME) != 0


## Сесть изнутри можно на любое место, а снаружи — только на переднее и через открытую дверь.
func can_sit(player: Node, seat: int) -> bool:
	return player.is_in_vehicle(self) or (CAB_SEAT_EXIT_DOOR.has(seat) and is_door_open(CAB_SEAT_EXIT_DOOR[seat]))


## Достаёт ли игрок до вещей в салоне: изнутри или стоя у открытой двери салона.
func can_reach_salon(player: Node) -> bool:
	return player.is_in_vehicle(self) or _at_open_door(player, [2, 3, 4])


## Стоит ли игрок снаружи у одной из этих дверей, и она открыта.
func _at_open_door(player: Node, which: Array) -> bool:
	return which.any(func(i: int) -> bool:
		return is_door_open(i) and player.global_position.distance_to(door_outside_world(i)) < SALON_REACH)


## Достаёт ли игрок до детали. Закрыт только аккумулятор: до него тянутся из салона, с передних мест или через открытую дверь.
## Спрашивает и подсказка, и владелец машины.
func can_reach_part(player: Node, part: int) -> bool:
	if part != Part.BATTERY:
		return true
	if player.is_in_vehicle(self):
		return player.net_seat < 0 or CAB_SEAT_EXIT_DOOR.has(player.net_seat)  # с лавки сначала встают
	return _at_open_door(player, BATTERY_DOORS)


## Можно ли добраться до мотора: кожух открыт или снят.
func is_bay_open() -> bool:
	return is_hood_open() or not has_part(Part.COVER)


## Чего не хватает, чтобы мотор работал. Пусто — всё есть. Без ремня работает, но греется и не заряжает.
func missing_for_engine() -> String:
	for p: int in [Part.ENGINE, Part.BATTERY, Part.FUEL_TANK]:
		if not has_part(p):
			return UNITS[unit_index(p)][1]
	return "бензина" if motor.fuel <= 0.0 else ""


## Почему мотор не заводится ("" — заведётся).
func engine_refusal() -> String:
	if has_part(Part.ENGINE) and motor.health <= 0.0:
		return "Мотор заклинил, нужен другой"
	var lost := missing_for_engine()
	if lost != "":
		return "Мотор не заведётся: нет %s" % lost
	if motor.overheated:
		return "Мотор перегрет, дайте остыть"
	return "Аккумулятор сел, а без ремня нет зарядки" if _is_dark() else ""


## Искры нет: аккумулятор пуст, а генератор без ремня стоит.
func _is_dark() -> bool:
	return motor.charge <= 0.0 and not has_part(Part.BELT)


## Есть ли ток на щитке: аккумулятор на месте и не пуст.
func has_power() -> bool:
	return has_part(Part.BATTERY) and motor.charge > 0.0


## Затянут ли ручник. У чужой копии — из net_drive.
func is_parked() -> bool:
	return handbrake > 0.5


## Сколько топлива в баке, доля от полного.
func fuel_share() -> float:
	return motor.fuel_share()


## Температура двигателя, °C.
func engine_temp() -> float:
	return motor.temp


## Ресурс мотора: 1 — новый, 0 — заклинил.
func engine_health() -> float:
	return motor.health


## Мотор работает без давления масла.
func oil_pressure_low() -> bool:
	return engine_on and has_part(Part.ENGINE) and motor.is_dry()


## Нагрев сцепления, 0..1.
func clutch_heat() -> float:
	return motor.clutch_heat if has_part(Part.CLUTCH) else 0.0


## Изношенный диск не держит: мотор под газом крутится, а машина не едет.
func clutch_slipping() -> bool:
	return engine_on and has_part(Part.CLUTCH) and motor.clutch < EngineState.CLUTCH_WORN \
			and net_throttle > 0.1 and _shift_timer <= 0.0 and clutch_slip() > 300.0


## Как сильно свистит ремень, 0..1.
func belt_slip() -> float:
	return motor.squeal(engine_rpm) if engine_on and has_part(Part.BELT) else 0.0


## Почему не крутит стартер, когда всё остальное в порядке ("" — крутит). Тогда мотор заводят с хода.
func starter_refusal() -> String:
	return "" if motor.can_crank() else "Аккумулятор сел: заводите с хода"


## Почему мотор сейчас не завести с хода ("" — заведётся). Спрашивает и подсказка, и владелец машины.
func roll_refusal() -> String:
	if engine_refusal() != "":
		return engine_refusal()
	if not has_part(Part.CLUTCH):
		return "Нет сцепления: с хода не завести"
	if gear == 0:
		return "Аккумулятор сел: включите 2-ю и разгоните машину"
	return "" if roll_lack() <= 0.0 else "Разгоните машину: ещё %d км/ч" % ceili(roll_lack())


## Я за рулём.
func is_my_drive() -> bool:
	return net_seats[0] != 0 and net_seats[0] == Net.local_id()


func is_moving() -> bool:
	return linear_velocity.length() > 1.0


func _moving_text() -> String:
	return "Сначала остановите машину" if is_moving() else ""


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


## Где машина видна в этом кадре: между шагами физики. В самом шаге — точное место.
func seen() -> Transform3D:
	return get_global_transform_interpolated()


func local_to_interior(p: Vector3) -> Vector3:
	return _interior_origin + p


func interior_to_local(p: Vector3) -> Vector3:
	return p - _interior_origin


## Просьба к владельцу машины; владелец выполняет её сразу.
func _ask(method: Callable, ...args: Array) -> void:
	if sync.has_authority():
		method.callv(args)
	else:
		Net.rpc_to_owner.callv([method] + args)


## Ответ владельца игроку.
func _answer(player_id: int, method: Callable, ...args: Array) -> void:
	if player_id == Net.local_id():
		method.callv(args)
	else:
		Net.rpc_to_player.callv([player_id, method] + args)


func request_door(i: int, open: bool) -> void:
	_ask(rpc_door, i, open)


## seat = -1 — освободить своё место.
func request_seat(seat: int, player_id: int) -> void:
	_ask(rpc_seat, seat, player_id)


# ---------------------------------------------------------------- RPC (выполняются у владельца)

@rpc("any_peer")
func rpc_door(i: int, open: bool) -> void:
	if not sync.has_authority() or i < 0 or i > DOME or (i == HOOD and not has_part(Part.COVER)):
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
	if s[0] == player_id and seat != 0 and not engine_on and has_power() and lights.load_share() > 0.0:
		_send_note(player_id, "Свет включён")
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
	_ask(rpc_engine, on, Net.local_id())


@rpc("any_peer")
func rpc_engine(on: bool, player_id: int) -> void:
	if not sync.has_authority() or player_id == 0 or net_seats[0] != player_id or on == engine_on:
		return
	if on and engine_refusal() != "":
		_send_note(player_id, engine_refusal())
	elif on and starter_refusal() != "":
		if roll_refusal() != "":
			_send_note(player_id, roll_refusal())
		else:
			_roll_start()
	elif on or absf(speed) * 3.6 <= STOP_ENGINE_KMH:
		if on:
			motor.crank()
		engine_on = on


## Сам мотор только глохнет: пропала нужная деталь, кончился бензин, сел аккумулятор, перегрелся, заклинил,
## изношенный не удержал холостые или водитель бросил машину на ходу.
## Стоящая машина без водителя держится ручником и работает на холостых.
func _engine_tick() -> void:
	var driver := net_seats[0] != 0
	if engine_on and engine_refusal() != "":
		engine_on = false
		_tell_driver(_stall_text())
	elif engine_on and motor.idle_time >= EngineState.IDLE_STALL:
		engine_on = false
		_tell_driver("Мотор заглох на холостых")
	elif _had_driver and not driver and is_moving():
		engine_on = false
	_had_driver = driver


func _stall_text() -> String:
	if missing_for_engine() != "":
		return "Мотор заглох: нет %s" % missing_for_engine()
	if motor.health <= 0.0:
		return "Мотор заклинил"
	return "Мотор перегрелся и заглох" if motor.overheated else "Мотор заглох: аккумулятор сел"


# ---------------------------------------------------------------- Толкать

## Куда игрок толкает машину с этого места: 1 — вперёд, он у кормы, -1 — назад, у передка, 0 — отсюда никуда.
## slack — сколько ему может не хватать до кузова, м; владелец машины и заехать на него сквозь задержку может на столько же.
func push_side(player: NetPlayer, slack: float) -> int:
	var at := to_local(player.global_position)
	if player.net_vehicle_id != 0 or absf(at.x) > PUSH_WIDTH or absf(at.y) > 1.2 or global_basis.y.y < 0.5:
		return 0
	var gap := push_gap(player)
	return (1 if at.z < 0.0 else -1) if gap > -maxf(slack, 0.3) and gap < slack else 0


## Сколько игроку не хватает до передка или кормы, м. Меряем у ног и у головы: на подъёме первой упирается голова.
func push_gap(player: NetPlayer) -> float:
	var body := player.shape.shape as CapsuleShape3D
	var low := to_local(player.global_position).z
	var high := to_local(player.global_position + Vector3.UP * (body.height - body.radius)).z
	return (PUSH_REAR - maxf(low, high) if low < 0.0 else minf(low, high) - PUSH_FRONT) - body.radius


## Силу толкающих считает владелец машины, а игроки только сообщают о себе в net_push. Без водителя машина на ручнике.
func _push_tick() -> void:
	if net_seats[0] == 0:
		return
	for p: NetPlayer in get_tree().get_nodes_in_group(&"players"):
		if p.net_push == 0 or push_side(p, PUSH_LAG) != p.net_push or _hands_busy(p.player_id()):
			continue
		var force := PUSH_FORCE * clampf(1.0 - speed * p.net_push / PUSH_SPEED, 0.0, 1.0)
		var at := Vector3(0.0, PUSH_HEIGHT, PUSH_REAR if p.net_push > 0 else PUSH_FRONT)
		apply_force(global_basis.z * p.net_push * force, global_basis * at)


## Заметка тому, кто снаружи смотрит на передок или корму ниже стёкол. from и dir — глаза и взгляд.
func push_note(from: Vector3, dir: Vector3, reach: float) -> String:
	var a := to_local(from)
	var d := global_basis.inverse() * dir
	var face := PUSH_REAR if a.z < 0.0 else PUSH_FRONT
	var way := (face - a.z) / d.z if absf(d.z) > 0.01 else -1.0
	var hit := a + d * way
	if absf(a.z) < absf(face) or way < 0.0 or way > reach or absf(hit.x) > PUSH_WIDTH or hit.y < 0.3 or hit.y > 1.3:
		return ""
	return push_text()


func push_text() -> String:
	return "Упритесь и идите — толкать машину" if net_seats[0] != 0 else "Толкать: нужен водитель, машина на ручнике"


# ---------------------------------------------------------------- Топливо, вода, температура, износ

func _heat_tick(delta: float) -> void:
	motor.step(delta, engine_on, engine_power, engine_rpm, speed, has_part(Part.RADIATOR), fuel_rate, has_part(Part.BELT), throttle)
	motor.use_lamps(delta, engine_on, lights.load_share())
	engine_strength = motor.strength()
	if motor.belt <= 0.0 and has_part(Part.BELT):
		net_parts &= ~(1 << Part.BELT)
		_set_look(Part.BELT, 0)
		_tell_driver("Ремень порвался")
	var stage := motor.wear_stage()
	if stage > _stage and stage < 3:  # о заклинившем скажет _engine_tick
		_tell_driver("Мотор дымит" if stage == 1 else "Мотор стучит")
	_stage = stage
	var lack := _running_lack()
	if lack > _lack:
		_tell_driver(["Мало воды: заглушите мотор и долейте", "Нет воды: мотор скоро перегреется", "Нет радиатора: мотор скоро перегреется"][lack - 1])
	_lack = lack
	var dry := oil_pressure_low()
	if dry and not _dry:
		_tell_driver("Нет давления масла: заглушите мотор и долейте")
	_dry = dry
	motor.heat_clutch(delta, clutch_power)
	clutch_grip = motor.clutch_grip() if has_part(Part.CLUTCH) else 0.0
	var news := _clutch_news()
	if news != "":
		_tell_driver(news)


## Чего не хватает охлаждению, пока мотор работает. У заглушённого 0: при каждом пуске скажем снова.
func _running_lack() -> int:
	return motor.coolant_lack(has_part(Part.RADIATOR)) if engine_on else 0


## Что нового со сцеплением ("" — ничего). Чужая копия следит так же, но молча: став владельцем, она не повторит сказанного.
func _clutch_news() -> String:
	var hot := clutch_heat() >= (EngineState.CLUTCH_COOL if _clutch_hot else EngineState.CLUTCH_HOT)
	var burnt := motor.clutch <= 0.0
	var news := "Сцепление сгорело, дайте остыть" if burnt and not _clutch_burnt else "Сцепление горит: отпустите газ или включите передачу ниже" if hot and not _clutch_hot else ""
	_clutch_hot = hot
	_clutch_burnt = burnt
	return news


## Удар передком о твёрдое бьёт радиатор. Удар снизу и сбоку (яма, трамплин, склон) его не задевает,
## невидимая стена по краю карты — тоже.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var ahead := global_basis.z
	var v := state.linear_velocity.dot(ahead)
	var lost := maxf(_ahead_v - v, 0.0)
	_ahead_v = v  # и у чужой копии: ставшая нашей не должна помнить старую скорость
	if not sync.has_authority():
		return
	var push := 0.0
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as CollisionObject3D
		if other and other.collision_layer == Net.LAYER_BORDER:
			continue
		if state.get_contact_local_normal(i).dot(ahead) < -FRONT_NORMAL and to_local(state.get_contact_local_position(i)).z > FRONT_Z:
			push -= state.get_contact_impulse(i).dot(ahead)
	# Импульсы Jolt оценочные и на слабых ударах завышены, поэтому не больше, чем машина потеряла скорости на деле.
	_front_hit(clampf(push / mass, 0.0, lost), state.step)


## change — на сколько удар изменил скорость за тик. Один удар длится несколько тиков, вред считаем от суммы.
func _front_hit(change: float, delta: float) -> void:
	_hit = maxf(_hit + change - HIT_FADE * delta, 0.0)
	if _hit == 0.0:
		_hit_done = 0.0
	if _hit <= _hit_done:
		return
	var damage := EngineState.crash_damage(_hit) - EngineState.crash_damage(_hit_done)
	_hit_done = _hit
	if damage <= 0.0 or not has_part(Part.RADIATOR):
		return
	var was := radiator_flaw()
	motor.radiator = maxf(motor.radiator - damage, 0.0)
	if radiator_flaw() != was:
		_tell_driver("Радиатор %s" % radiator_flaw())


## Что с радиатором: "", помят или пробит (течёт).
func radiator_flaw() -> String:
	return "пробит" if motor.is_leaking() else "помят" if motor.radiator < 1.0 else ""


## Заметка о состоянии детали: и на машине, и снятой ("" — сказать нечего). oil — масло в двигателе.
static func wear_text(part: int, share: float, oil := 0.0) -> String:
	var what: String = {Part.ENGINE: "Ресурс", Part.BATTERY: "Заряд", Part.BELT: "Ремень", Part.CLUTCH: "Сцепление"}.get(part, "")
	var text := "%s %d %%" % [what, EngineState.percent(share)] if what else ""
	return text + ", масло %d %%" % EngineState.percent(oil) if part == Part.ENGINE else text


## Ресурс двигателя, заряд аккумулятора, исправность ремня или сцепления на машине.
func _part_share(part: int) -> float:
	return motor.health if part == Part.ENGINE else motor.charge if part == Part.BATTERY else motor.clutch if part == Part.CLUTCH else motor.belt


## Заметка об уровне в баке или радиаторе.
func _level_text(part: int) -> String:
	if part == Part.FUEL_TANK:
		return "Бензин %d л из %d" % [roundi(motor.fuel), roundi(EngineState.TANK)]
	return "Вода %d %%" % roundi(motor.water_share() * 100.0) + (", " + radiator_flaw() if radiator_flaw() else "")


## Почему сейчас нельзя залить ("" — можно). Спрашивает и подсказка, и владелец машины.
func _pour_blocked(player: Node, part: int) -> String:
	if part == Part.FUEL_TANK and player != null and player.is_in_vehicle(self):
		return "Бензин заливают снаружи"
	if part == Part.ENGINE:
		return _oil_blocked()
	if work_blocked(part) != "":
		return work_blocked(part)
	if (motor.fuel_share() if part == Part.FUEL_TANK else motor.water_share()) > EngineState.FULL:
		return "Бак полный" if part == Part.FUEL_TANK else "Радиатор полный"
	return ""


## Почему к мотору под кожухом сейчас не подступиться ("" — можно). Ремень и горячий мотор мешают снять двигатель, но не долить масло.
func _bay_blocked() -> String:
	if is_moving():
		return _moving_text()
	if not is_bay_open():
		return "Сначала откройте кожух"
	return "Сначала заглушите мотор" if engine_on else ""


func _oil_blocked() -> String:
	var why := _bay_blocked()
	return why if why else "Картер полный" if motor.oil > EngineState.FULL else ""


func _held_canister(player_id: int, fluid: int) -> Canister:
	for i in get_tree().get_nodes_in_group(&"items"):
		if i is Canister and i.net_holder_id == player_id and i.net_fluid == fluid:
			return i
	return null


## Залить amount литров в бак, радиатор или двигатель. Ответ придёт в rpc_pour_result. id — номер просьбы: её повторяют,
## пока нет ответа, а принимаем один раз.
func request_pour(part: int, amount: float, id: int, player_id: int) -> void:
	_ask(rpc_pour, part, amount, id, player_id)


@rpc("any_peer")
func rpc_pour(part: int, amount: float, id: int, player_id: int) -> void:
	if not sync.has_authority() or not FLUIDS.has(part):
		return
	if not _poured.has(player_id) or _poured[player_id][0] != id:
		_accept_pour(part, amount, id, player_id)
	var done: Array = _poured[player_id]
	_answer(player_id, rpc_pour_result, id, done[1], done[2])


func _accept_pour(part: int, amount: float, id: int, player_id: int) -> void:
	var who := Net.player_by_id(player_id)
	var can := _held_canister(player_id, FLUIDS[part])
	var why := _pour_blocked(who, part)
	if not has_part(part):
		why = "Здесь нет %s" % UNITS[unit_index(part)][1]
	elif who == null or can == null:
		why = "В руках нет нужной канистры"
	elif not _can_pour_from(_where(who), part):
		why = "Слишком далеко"
	var taken := 0.0
	if why == "":
		var room := EngineState.SYSTEM - motor.water
		if part == Part.FUEL_TANK:
			room = EngineState.TANK - motor.fuel
		elif part == Part.ENGINE:
			room = EngineState.SUMP * (1.0 - motor.oil)
		taken = floorf(minf(amount, room) * 100.0) / 100.0  # сотые: столько помещается в net_pour
		if part == Part.FUEL_TANK:
			motor.fuel += taken
		elif part == Part.ENGINE:
			motor.oil = minf(motor.oil + taken / EngineState.SUMP, 1.0)
		else:
			motor.water += taken
			if taken > 0.0 and _is_scalding():
				motor.quench()
		_pours.append([can, player_id, amount - taken])
	_poured[player_id] = [id, taken, why]
	net_pour = id | (player_id & 255) << 8 | roundi(taken * 100.0) << 16


## Достают ли от at (в осях машины) до детали. Бак слева, поэтому до него считается и любая из горловин.
func _can_pour_from(at: Vector3, part: int) -> bool:
	var spots := [to_local(part_transform(part).origin)]
	if part == Part.FUEL_TANK:
		spots.append_array(filler_uses.get_children().map(func(it: Area3D) -> Vector3: return it.position))
	return spots.any(func(spot: Vector3) -> bool: return at.distance_to(spot) <= REACH)


## Заливший вышел из игры раньше, чем убавил канистру: убавляем за него, иначе топливо удвоится.
func _pours_tick() -> void:
	for i in range(_pours.size() - 1, -1, -1):
		var can: Variant = _pours[i][0]
		if not is_instance_valid(can) or can.net_amount <= _pours[i][2] + 0.03:
			_pours.remove_at(i)
		elif Net.player_by_id(_pours[i][1]) == null:
			if can.sync.has_authority():
				can.leave_later(_pours[i][2])
				_pours.remove_at(i)
			else:
				can.sync.want_authority(true)


@rpc("any_peer")
func rpc_pour_result(id: int, taken: float, why: String) -> void:
	if Net.local_player:
		Net.local_player.on_pour_result(id, taken, why)


func request_solder(player_id: int) -> void:
	_ask(rpc_solder, player_id)


@rpc("any_peer")
func rpc_solder(player_id: int) -> void:
	var who := Net.player_by_id(player_id)
	if not sync.has_authority() or who == null or not has_part(Part.RADIATOR) or motor.radiator >= 1.0:
		return
	var why := work_blocked(Part.RADIATOR)
	if _where(who).distance_to(to_local(part_transform(Part.RADIATOR).origin)) > REACH:
		why = "Слишком далеко"
	if why != "":
		_send_note(player_id, why)
	else:
		motor.radiator = 1.0


func _is_scalding() -> bool:
	return has_part(Part.ENGINE) and motor.is_scalding()


## Почему мотор сейчас не подлатать ("" — можно).
func _mend_blocked() -> String:
	var why := _bay_blocked()
	return why if why else "Мотор горячий, дайте остыть до %d °C" % EngineState.MEND_COLD if roundi(engine_temp()) >= EngineState.MEND_COLD else ""


func request_mend(player_id: int) -> void:
	_ask(rpc_mend, player_id)


@rpc("any_peer")
func rpc_mend(player_id: int) -> void:
	var who := Net.player_by_id(player_id)
	if not sync.has_authority() or who == null or not has_part(Part.ENGINE) or motor.health <= 0.0 or motor.health >= EngineState.MENDED:
		return
	var why := _mend_blocked()
	if _where(who).distance_to(to_local(part_transform(Part.ENGINE).origin)) > REACH:
		why = "Слишком далеко"
	if why != "":
		_send_note(player_id, why)
	else:
		motor.health = EngineState.MENDED


## Владелец сменился: продолжаем с того, что пришло по сети.
func _take_over() -> void:
	super()
	motor.unpack(net_engine)
	motor.unpack_wear(net_wear)
	motor.unpack_extra(net_extra)
	motor.idle_time = 0.0  # чужая копия его не ведёт, старый счёт заглушил бы мотор сразу
	_stage = motor.wear_stage()
	_lack = _running_lack()  # водителю уже сказал прежний владелец
	_dry = oil_pressure_low()
	_clutch_news()
	engine_rpm = EngineState.packed_rpm(net_wear)
	_poured = {net_pour >> 8 & 255: [net_pour & 255, (net_pour >> 16) / 100.0, ""]}


# ---------------------------------------------------------------- Съёмные детали

## Какую деталь обслуживает зона взаимодействия (-1 — никакую).
static func part_of(it: Interactable) -> int:
	match it.action:
		&"door":
			return Part.DOOR_0 + it.index
		&"wheel":
			return Part.WHEEL_FL + it.index
		&"unit":
			return UNIT_PARTS[it.index]
		&"hood":
			return Part.COVER
	return -1


static func is_wheel(part: int) -> bool:
	return part >= Part.WHEEL_FL and part <= Part.WHEEL_RR


static func is_unit(part: int) -> bool:
	return part in UNIT_PARTS


## Номер агрегата в UNIT_PARTS (-1 — не агрегат).
static func unit_index(part: int) -> int:
	return UNIT_PARTS.find(part)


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
	if part == Part.CLUTCH and has_part(Part.ENGINE):
		return "Сначала снимите двигатель"
	return ""


## Почему деталь сейчас нельзя снять или поставить ("" — можно). Спрашивает и подсказка, и владелец машины.
func work_blocked(part: int) -> String:
	if is_moving():
		return _moving_text()
	if part_blocked(part) != "":
		return part_blocked(part)
	if is_unit(part) and engine_on:
		return "Сначала заглушите мотор"
	if part == Part.ENGINE and has_part(part) and roundi(engine_temp()) >= EngineState.RESTART:
		return "Мотор горячий, дайте остыть"  # иначе перегрев лечился бы снятием: поставленный двигатель холодный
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
		return (units.get_child(unit_index(part)) as Node3D).global_transform
	return (doors.get_child(part - Part.DOOR_0) as Node3D).global_transform


func request_detach(part: int, player_id: int) -> void:
	_ask(rpc_detach, part, player_id)


## Поставить деталь item_part на место slot, state и look — её net_state и net_look. Ответ придёт в rpc_attach_result.
func request_attach(slot: int, item_part: int, state: int, look: int, player_id: int) -> void:
	_ask(rpc_attach, slot, item_part, state, look, player_id)


@rpc("any_peer")
func rpc_detach(part: int, player_id: int) -> void:
	var who := Net.player_by_id(player_id)
	if not sync.has_authority() or not is_removable(part) or who == null:
		return
	var why := work_blocked(part)
	if not has_part(part):
		why = "Уже снято"  # второй одновременный запрос не создаст вторую деталь
	elif _where(who).distance_to(to_local(part_transform(part).origin)) > REACH or not can_reach_part(who, part):
		why = "Слишком далеко"
	if why != "":
		_send_note(player_id, why)
		return
	var spawner := get_tree().get_first_node_in_group(&"spawner")
	var xf := part_transform(part).orthonormalized()
	# Выносим деталь наружу, чтобы она не появилась внутри кузова.
	var side := to_local(xf.origin).x
	if part in UNDER_HOOD or part == Part.COVER or part == Part.BATTERY:
		side = _where(who).x  # изнутри машины — на сторону того, кто снимал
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
	item.net_look = look_of(part)
	_set_look(part, 0)
	if is_wheel(part):
		item.net_state = tire_byte(part - Part.WHEEL_FL)
	elif part == Part.FUEL_TANK:
		item.net_state = EngineState.share_byte(motor.fuel_share())
		motor.fuel = 0.0
	elif part == Part.RADIATOR:
		item.net_state = EngineState.share_byte(motor.radiator)
		motor.water = 0.0
	elif part == Part.ENGINE:
		item.net_state = motor.pack_engine()
		motor.oil = 0.0
	elif is_unit(part):
		item.net_state = EngineState.share_byte(_part_share(part))
	if is_cabin_part(part):  # ставим у земли, иначе тяжёлое падает и заваливается набок
		xf = global_transform.orthonormalized() * Transform3D(Basis.IDENTITY, to_local(xf.origin))
		xf.origin += global_basis.y * (item.rest_height(self) - FLOOR_Y + 0.08 - to_local(xf.origin).y)
	item.global_transform = xf
	if is_cabin_part(part) and who.is_in_vehicle(self):
		# Снимали из салона: кладём на пол позади себя, дальше деталь едет с машиной.
		var at: Vector2 = COVER_SPOT if part == Part.COVER else UNITS[unit_index(part)][3]
		item.net_local_pos = Vector3(at.x, item.rest_height(self), at.y)
		item.net_local_rot = Quaternion.IDENTITY
		item.net_vehicle = self
	if free_hands:
		item.deliver(player_id)


@rpc("any_peer")
func rpc_attach(slot: int, item_part: int, state: int, look: int, player_id: int) -> void:
	if not sync.has_authority():
		return
	var who := Net.player_by_id(player_id)
	if who == null or not is_removable(slot) or not part_fits(item_part, slot):
		return
	var why := work_blocked(slot)
	if has_part(slot):
		why = "Место уже занято"
	elif _where(who).distance_to(to_local(part_transform(slot).origin)) > REACH or not can_reach_part(who, slot):
		why = "Слишком далеко"
	if why == "":
		net_parts |= 1 << slot
		_set_look(slot, look)
		if is_wheel(slot):
			_set_tire(slot - Part.WHEEL_FL, state)
		elif slot == Part.FUEL_TANK:
			motor.fuel = state / 255.0 * EngineState.TANK
		elif slot == Part.RADIATOR:
			motor.radiator = state / 255.0
		elif slot == Part.ENGINE:
			motor.new_engine(state)
			_stage = motor.wear_stage()
		elif slot == Part.BATTERY:
			motor.charge = state / 255.0
		elif slot == Part.BELT:
			motor.belt = state / 255.0
		elif slot == Part.CLUTCH:
			motor.clutch = state / 255.0
			motor.clutch_heat = 0.0
			_clutch_news()  # какой диск ставит, водитель видел
		for item in get_tree().get_nodes_in_group(&"items"):
			if item is CarPart and item.net_holder_id == player_id and item.net_part == item_part:
				_installs.append([item, player_id])
	_answer(player_id, rpc_attach_result, why)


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
	_answer(player_id, rpc_note, text)


## Приводит вид и физику к net_parts. Работает у всех, в том числе у опоздавших.
func _apply_parts() -> void:
	if _shown_parts == net_parts and _shown_hood == int(is_hood_open()) and _shown_tires == net_tires:
		return
	_shown_tires = net_tires
	_shown_parts = net_parts
	_shown_hood = int(is_hood_open())
	for i in UNITS.size():
		(units.get_child(i) as Node3D).visible = has_part(UNIT_PARTS[i])
	hood.visible = has_part(Part.COVER)
	for i in DOOR_COUNT:
		(doors.get_child(i) as Node3D).visible = has_part(Part.DOOR_0 + i)
	for i in WHEEL_COUNT:
		wheels[i].visible = has_wheel(i)
		TireLook.apply(wheels[i], tire_state(i), mud_effects.wheel_layer(i))


## Двигатель и ремень под закрытым кожухом не нащупать, а пустое место
## видно лучу, только когда в руках подходящая деталь: иначе оно заслоняло бы соседей.
## Диск сцепления закрыт двигателем и не мешает ставить его на место.
func _update_unit_uses() -> void:
	var me := Net.local_player
	var part_held: int = me.net_held.net_part if me and is_instance_valid(me.net_held) and me.net_held is CarPart else -1
	var now := [net_parts, is_hood_open(), net_seats.hash(), Net.local_id(), net_vid, me, me.net_vehicle_id if me else 0, part_held]
	if now == _uses_for:
		return
	_uses_for = now
	# У поднятой крышки зона уходит за неё и к верхнему краю, чтобы не заслонять мотор.
	hood_use.position = Vector3(0, 0.1, 0.55) if is_hood_open() else Vector3(0, -0.02, 0.38)
	var cover := has_part(Part.COVER) or (me != null and _held_fits(me, Part.COVER))
	hood_use.collision_layer = Net.LAYER_INTERACT if cover else 0
	# Своё сиденье не должно перехватывать взгляд, когда с него тянутся к мотору.
	for i in SEAT_COUNT:
		var mine := me != null and net_seats[i] == Net.local_id()
		(seat_marker(i).get_node(^"Use") as Area3D).collision_layer = 0 if mine else Net.LAYER_INTERACT
	for it: Area3D in filler_uses.get_children():
		it.collision_layer = 0 if me != null and me.net_vehicle_id == net_vid else Net.LAYER_INTERACT
	for i in UNITS.size():
		var part := UNIT_PARTS[i]
		var reach := is_bay_open() or part not in UNDER_HOOD
		var bare := part != Part.CLUTCH or not (has_part(Part.ENGINE) or (me != null and _held_fits(me, Part.ENGINE)))
		var on: bool = reach and ((has_part(part) and bare) or (me != null and _held_fits(me, part)))
		(unit_uses.get_child(i) as Area3D).collision_layer = Net.LAYER_INTERACT if on else 0


## Без колеса машина ложится на барабан (uaz_body.gd).
func has_wheel(i: int) -> bool:
	return net_parts >> (Part.WHEEL_FL + i) & 1 != 0


# ---------------------------------------------------------------- Износ

static func _no_looks() -> Array[int]:
	var out: Array[int] = []
	out.resize(LOOK_COUNT)
	return out


## Износ съёмной детали, число PartLook.
func look_of(part: int) -> int:
	return net_looks[LOOK_PARTS.find(part)]


func _set_look(part: int, look: int) -> void:
	var looks: Array[int] = net_looks.duplicate()
	looks[LOOK_PARTS.find(part)] = look
	net_looks = looks  # новый массив, как net_seats


func _find_look_meshes() -> void:
	for part in LOOK_PARTS:
		if is_wheel(part):
			_look_meshes.append([wheels[part - Part.WHEEL_FL]])
		elif part == Part.ENGINE:
			_look_meshes.append([units.get_child(0), fan])
		elif is_unit(part):
			_look_meshes.append([units.get_child(unit_index(part))])
		else:
			_look_meshes.append([(hood if part == Part.COVER else doors.get_child(part)).get_node(^"Mesh")])
	for zone in LOOK_CHASSIS - LOOK_BODY:
		_look_meshes.append([])  # кузов — один меш на пять чисел, см. _show_looks
	_look_meshes.append(chassis.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D and n not in wheels))


## Показывает net_looks. Работает у всех, в том числе у опоздавших. Меши и покрышки к этому времени уже назначены.
func _show_looks() -> void:
	if _shown_looks == net_looks:
		return
	var first := _shown_looks.is_empty()
	for i in LOOK_COUNT:
		if first or _shown_looks[i] != net_looks[i]:
			for mesh: MeshInstance3D in _look_meshes[i]:
				PartLook.apply(mesh, [net_looks[i]])
	var body := net_looks.slice(LOOK_BODY, LOOK_CHASSIS)
	if first or _shown_looks.slice(LOOK_BODY, LOOK_CHASSIS) != body:
		PartLook.apply($BodyMesh, body)
	_shown_looks = net_looks.duplicate()


## Добавляет к действиям с деталью заметку о её износе. wear — исправность агрегата.
func _add_look_note(out: Array, it: Interactable, part: int, wear := "") -> void:
	var text := PartCare.note(look_of(part), wear)
	if text != "":
		out.append(ActionHold.note(text, it))


# ---------------------------------------------------------------- Покрышки

const WHEEL_NAMES: Array[String] = ["переднее левое", "переднее правое", "заднее левое", "заднее правое"]
const WHEEL_SHORT: Array[String] = ["ПЛ", "ПП", "ЗЛ", "ЗП"]


func tire_byte(i: int) -> int:
	return (net_tires >> (i * 8)) & 255


func tire_state(i: int) -> int: # за шаг физики спрашивают десятки раз, поэтому без вложенных вызовов
	return net_tires >> (i * 8) & 3 if net_parts >> (Part.WHEEL_FL + i) & 1 else Tire.NONE


func _set_tire(i: int, byte: int) -> void:
	net_tires = net_tires & ~(255 << (i * 8)) | (byte & 255) << (i * 8)
	_tire_wear[i] = (byte >> 2) / 63.0


func _wear_tire(i: int, amount: float) -> void:
	# Владелец мог смениться: продолжаем с того износа, что пришёл по сети
	var known := (tire_byte(i) >> 2) / 63.0
	var wear := (_tire_wear[i] if absf(_tire_wear[i] - known) < 0.03 else known) + amount
	if wear >= 1.0:
		_set_tire(i, Tire.RIM)
		_tell_driver("Покрышка разлетелась: %s колесо" % WHEEL_NAMES[i])
	else:
		_set_tire(i, Tire.FLAT | int(wear * 63.0) << 2)
		_tire_wear[i] = wear  # точный: в байте он округлён


func _burst_tire(i: int) -> void:
	_set_tire(i, Tire.FLAT)
	_tell_driver("Пробито %s колесо" % WHEEL_NAMES[i])


func _tell_driver(text: String) -> void:
	if net_seats[0] != 0:
		_send_note(net_seats[0], text)


## Целое спустить, спущенное накачать, на голый диск надеть новую покрышку.
func request_tire(i: int, player_id: int) -> void:
	_ask(rpc_tire, i, tire_state(i), player_id)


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
		TireLook.flatten(wheels[i], height, mud_effects.wheel_layer(i))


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
	var inside: bool = player.is_in_vehicle(self)
	if not can_reach_part(player, part):
		return []  # луч кузова не видит, а сквозь борт не достать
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
				_add_look_note(out, it, part)
		&"hood", &"unit":
			out.append_array(_bay_actions(player, it, part))
		&"door":
			if not is_door_open(it.index):
				pass  # через закрытую не пройти
			elif inside:
				out.append(ActionHold.make(&"leave", ActionHold.USE, "выйти", 0.0, "", it))
			elif it.param >= 0:
				out.append(ActionHold.make(&"sit", ActionHold.USE, "сесть за руль" if it.param == 0 else "сесть",
						0.0, "Место занято" if net_seats[it.param] != 0 else "", it))
			else:
				out.append(ActionHold.make(&"enter", ActionHold.USE, "залезть в салон", 0.0, "", it))
			if has_part(part):
				out.append(_door_action(it.index, it))
				if is_door_open(it.index):
					out.append(_detach_action(player, it, part, ActionHold.EXTRA))
				_add_look_note(out, it, part)
		&"filler":
			if inside:
				pass  # горловина снаружи
			elif has_part(Part.FUEL_TANK):
				var pour := _pour_action(player, it, Part.FUEL_TANK)
				if pour:
					out.append(pour)
				out.append(ActionHold.note(_level_text(Part.FUEL_TANK), it))
			else:
				out.append(ActionHold.note("Здесь нет бензобака", it))
		&"visor":
			if inside and (not seated or CAB_SEAT_EXIT_DOOR.has(player.net_seat)):
				var down := is_visor_down(it.index)
				out.append(ActionHold.make(&"raise" if down else &"lower", ActionHold.USE, ("поднять" if down else "опустить") + " козырёк",
						ActionHold.TIME.open, "", it))
		&"dome":
			if inside:
				var on := is_dome_on()
				out.append(ActionHold.make(&"dark" if on else &"light", ActionHold.USE, ("выключить" if on else "включить") + " свет в салоне",
						ActionHold.TIME.open, "" if on or has_power() else "Нет тока: свет не загорится", it))
		&"seat":
			if not can_sit(player, it.index):
				pass  # луч кузова не видит, а сквозь борт не сесть
			elif net_seats[it.index] != 0:
				out.append(ActionHold.note("Занято", it))
			else:
				var to := "пересесть" if seated else "сесть"
				out.append(ActionHold.make(&"sit", ActionHold.USE, to + " за руль" if it.index == 0 else to,
						ActionHold.TIME.seat if seated else 0.0, "", it))
	return out


## Сидя достаём до своей двери, а с передних мест на стоящей машине — до кожуха и агрегатов.
func _seated_actions(player: Node, it: Interactable, part: int) -> Array:
	var door: int = CAB_SEAT_EXIT_DOOR.get(player.net_seat, -1)
	if door < 0:
		return []
	if it.action == &"door":
		return [_door_action(door, it)] if it.index == door and has_part(part) else []
	if not is_cabin_part(part) or is_moving():
		return []
	if has_part(part):
		return _bay_actions(player, it, part)
	return [_attach_action(player, it, part)] if _held_fits(player, part) else []


func _bay_actions(player: Node, it: Interactable, part: int) -> Array:
	if not has_part(part):
		return []
	if it.action != &"hood":
		var pour := _pour_action(player, it, part)
		var out := [pour if pour else _detach_action(player, it, part, ActionHold.USE)]
		if part == Part.RADIATOR and motor.radiator < 1.0:
			out.append(ActionHold.make(&"solder", ActionHold.EXTRA, "запаять радиатор", ActionHold.TIME.solder, work_blocked(part), it))
		if part == Part.ENGINE and motor.health > 0.0 and motor.health < EngineState.MENDED:
			out.append(ActionHold.make(&"mend", ActionHold.EXTRA, "подлатать мотор", ActionHold.TIME.mend, _mend_blocked(), it))
		_add_look_note(out, it, part, _level_text(part) if part == Part.FUEL_TANK or part == Part.RADIATOR else wear_text(part, _part_share(part), motor.oil))
		return out
	var cover := [_open_action(it, is_hood_open(), "кожух мотора"), _detach_action(player, it, part, ActionHold.EXTRA)]
	_add_look_note(cover, it, part)
	return cover


func _door_action(door: int, it: Interactable) -> Dictionary:
	return _open_action(it, is_door_open(door), "дверь")


## Открыть и закрыть — разные id: если дверь за время удержания открыл другой, действие прервётся, а не закроет её.
func _open_action(it: Interactable, open: bool, what: String) -> Dictionary:
	return ActionHold.make(&"shut" if open else &"open", ActionHold.USE, ("закрыть " if open else "открыть ") + what, ActionHold.TIME.open, "", it)


func _detach_action(player: Node, it: Interactable, part: int, key: StringName) -> Dictionary:
	var what: String = UNITS[unit_index(part)][0] if is_unit(part) else "колесо" if is_wheel(part) else "кожух" if part == Part.COVER else "дверь"
	return ActionHold.make(&"detach", key, "снять %s%s" % [what, " (руки заняты, ляжет рядом)" if player.net_held else ""],
			work_time(part), work_blocked(part), it)


## Пусто, если в руках нет канистры с тем, что сюда льют.
func _pour_action(player: Node, it: Interactable, part: int) -> Dictionary:
	var can := player.net_held as Canister
	if can == null or can.net_fluid != FLUIDS.get(part, -1):
		return {}
	var text := "залить бензин" if part == Part.FUEL_TANK else "долить масло" if part == Part.ENGINE else "долить воду (мотор раскалён, лучше остудить)" if _is_scalding() else "долить воду"
	return ActionHold.make(&"pour", ActionHold.USE, text, ActionHold.TIME.pour, _pour_blocked(player, part), it)


func _attach_action(player: Node, it: Interactable, part: int) -> Dictionary:
	return ActionHold.make(&"attach", ActionHold.USE, "поставить %s" % player.net_held.display_name, work_time(part), work_blocked(part), it)


## Что можно со своего места, куда бы ни смотрел: выйти или встать, а впереди ещё открыть и закрыть свою дверь.
func seat_actions(player: Node) -> Array:
	var door: int = CAB_SEAT_EXIT_DOOR.get(player.net_seat, -1)
	if door < 0:
		return [ActionHold.make(&"stand", ActionHold.USE, "встать")]
	var out := []
	if is_door_open(door):
		out.append(ActionHold.make(&"stand", ActionHold.USE, "выйти"))
	if has_part(Part.DOOR_0 + door):
		var act := _door_action(door, null)
		if is_moving() and not is_door_open(door):
			act.text = ""  # работает, но на ходу не висит у прицела
		out.append(act)
	return out


func perform_seat(player: Node, id: StringName) -> void:
	var door: int = CAB_SEAT_EXIT_DOOR.get(player.net_seat, -1)
	if id == &"stand":
		if door < 0 or is_door_open(door):
			player.stand_up()
	elif door >= 0:
		request_door(door, id == &"open")


## Сколько снимать или ставить деталь, с.
static func work_time(part: int) -> float:
	if is_unit(part):
		return ActionHold.TIME[["motor", "radiator", "battery", "belt", "tank", "clutch"][unit_index(part)]]
	return ActionHold.TIME["cover" if part == Part.COVER else "wheel" if is_wheel(part) else "door"]


func _held_fits(player: Node, slot: int) -> bool:
	return player.net_held is CarPart and part_fits(player.net_held.net_part, slot)


## Дверь и место проверяем ещё раз: пока игрок нажимал, дверь могли закрыть.
func perform(player: Node, it: Interactable, id: StringName) -> void:
	match id:
		&"attach":
			player.install_held(self, part_of(it))
		&"detach":
			request_detach(part_of(it), player.player_id())
		&"pour":
			player.pour_held(self, Part.FUEL_TANK if it.action == &"filler" else part_of(it))
		&"solder":
			request_solder(player.player_id())
		&"mend":
			request_mend(player.player_id())
		&"tire":
			request_tire(it.index, player.player_id())
		&"open", &"shut":
			request_door(HOOD if it.action == &"hood" else it.index, id == &"open")
		&"lower", &"raise":
			request_door(VISOR + it.index, id == &"lower")
		&"light", &"dark":
			request_door(DOME, id == &"light")
		&"leave":
			if is_door_open(it.index):
				player.exit_vehicle(door_outside_world(it.index))
		&"enter":
			if is_door_open(it.index):
				player.enter_vehicle(self, door_inside_local(it.index))
		&"sit":
			var seat := it.param if it.action == &"door" else it.index
			if can_sit(player, seat):
				player.request_seat(self, seat)


## Действия водителя, которым не нужен прицел. Пустой текст — подсказки нет, но при нажатии придёт причина.
func driver_actions() -> Array:
	var engine: Dictionary
	if engine_on:
		var fast := absf(speed) * 3.6 > STOP_ENGINE_KMH
		engine = ActionHold.make(&"engine", ActionHold.HANDS, "" if fast else "заглушить мотор", 0.0, "Мотор глушат почти на месте" if fast else "")
	elif starter_refusal() != "":
		var why := roll_refusal()
		engine = ActionHold.make(&"roll", ActionHold.HANDS, "" if engine_refusal() else "завести с хода", ActionHold.TIME.roll, why)
	else:
		var lost := engine_refusal()
		engine = ActionHold.make(&"engine", ActionHold.HANDS, "" if lost else "завести мотор", motor.start_time(), lost)
	return [engine, ActionHold.make(&"respawn", &"respawn", "", ActionHold.TIME.rescue), ActionHold.make(&"reset_mud", &"reset_mud", "", ActionHold.TIME.rescue)]


func perform_driver(id: StringName) -> void:
	match id:
		&"engine", &"roll":
			request_engine(not engine_on)
		&"respawn":
			if sync.has_authority():
				respawn()
		&"reset_mud":
			Net.rpc_to_others(rpc_mud_reset, Net.local_id())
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
	var driving := is_my_drive()
	if driving and not _was_driving:
		_claim_timer = 0.0
	_was_driving = driving
	if _claim_timer > 0.0:
		return
	_claim_timer = 1.0
	if me == 0:
		return
	if driving and not sync.has_authority():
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
	if not is_my_drive():
		return Vector3(0, 0, 1)
	if _keys_taken():
		return Vector3.ZERO
	var turn := Input.get_axis(&"steer_left", &"steer_right") if has_part(Part.STEERING_WHEEL) else 0.0
	return Vector3(_pedals(), turn, Input.get_action_strength(&"handbrake"))


## Клавиши заняты свободной камерой или меню: машина катится сама.
func _keys_taken() -> bool:
	var me := Net.local_player as NetPlayer if is_instance_valid(Net.local_player) else null
	return me != null and (me.free_camera or me.in_menu())


## W без Shift — не полный газ, с Ctrl — ползучий.
func _pedals() -> float:
	var gas := Input.get_axis(&"brake_reverse", &"throttle")
	if Input.is_action_pressed(&"crawl"):
		gas *= crawl_throttle
	elif gas > 0.0 and not Input.is_action_pressed(&"boost"):
		gas *= cruise_throttle  # только газ: тормозят всегда в полную силу
	return gas


func _unhandled_input(event: InputEvent) -> void:
	if not sync.has_authority() or not is_my_drive() or _keys_taken():
		return
	if event.is_action_pressed(&"toggle_4wd"):
		four_wheel_drive = not four_wheel_drive
	elif event.is_action_pressed(&"toggle_low"):
		if not set_low_range(not low_range):
			_send_note(Net.local_id(), "Пониженная включается только почти на месте")
	elif event.is_action_pressed(&"toggle_lock"):
		diff_lock = not diff_lock
	elif event.is_action_pressed(&"gear_down"):
		_shift_by_key(-1)
	elif event.is_action_pressed(&"gear_up"):
		_shift_by_key(1)
	else:
		lights.press(event)


func _shift_by_key(step: int) -> void:
	var why := shift(step)
	if why != "":
		_send_note(Net.local_id(), why)


## Строка для водителя: скорость, передача и что включено.
func dash_text() -> String:
	var g: String = {-1: "R", 0: "N"}.get(gear, str(gear))
	if missing_for_engine() != "":
		return "Мотор не работает: нет %s   передача %s" % [missing_for_engine(), g] + engine_text()
	if not engine_on:
		return "%d км/ч   передача %s   мотор заглушен" % [roundi(absf(speed) * 3.6), g] + tires_text() + engine_text()
	return "%d км/ч   передача %s   %s%s%s" % [roundi(absf(speed) * 3.6), g, "4×4" if four_wheel_drive else "4×2",
		"   пониженная" if low_range else "", "   блокировка" if diff_lock else ""] + tires_text() + engine_text()


## Топливо и температура, а предупреждения второй строкой: в одну всё сразу не влезает.
func engine_text() -> String:
	var out := "   бензин %d %%   %d °C" % [roundi(fuel_share() * 100.0), roundi(engine_temp())]
	var bad := PackedStringArray()
	if fuel_share() < EngineState.FUEL_LOW:
		bad.append("мало бензина")
	if engine_temp() > EngineState.HOT:
		bad.append("перегрев")
	var lack := motor.coolant_lack(has_part(Part.RADIATOR))
	var leaks := has_part(Part.RADIATOR) and motor.is_leaking()
	if lack > 0:
		bad.append(["мало воды", "нет воды", "нет радиатора"][lack - 1] + (", течёт" if leaks else ""))
	elif leaks:
		bad.append("течёт радиатор")
	if engine_on and not has_part(Part.BELT):
		bad.append("нет зарядки")
	if has_part(Part.BATTERY) and motor.charge < EngineState.CHARGE_LOW:
		bad.append("аккумулятор %d %%" % EngineState.percent(motor.charge))
	if oil_pressure_low():
		bad.append("нет давления масла")
	elif has_part(Part.ENGINE) and motor.is_oil_low():
		bad.append("мало масла")
	if belt_slip() > 0.0:
		bad.append("ремень свистит")
	if not has_part(Part.CLUTCH):
		bad.append("нет сцепления")
	elif motor.clutch <= 0.0:
		bad.append("сцепление сгорело" + (", дайте остыть" if _clutch_hot else ""))
	elif _clutch_hot:
		bad.append("сцепление горит")
	elif clutch_slipping():
		bad.append("сцепление буксует")
	var stage := motor.wear_stage() if has_part(Part.ENGINE) else 0
	if stage == 3 or (stage > 0 and engine_on):
		bad.append(["мотор дымит", "мотор стучит", "мотор заклинил"][stage - 1])
	return out + ("\n" + "   ".join(bad) if bad else "")


## Ремень бежит, а вентилятор крутится, пока работает мотор. Только вид: обороты у чужой копии из net_wear.
func _spin_belt(delta: float) -> void:
	if not engine_on or not has_part(Part.BELT):
		return
	var run := engine_rpm / RAD_TO_RPM * CRANK_PULLEY * delta
	_belt_travel = fposmod(_belt_travel + run, BELT_LENGTH)
	_belt_material.set_shader_parameter(&"travel", _belt_travel)
	fan.rotation.z = fposmod(fan.rotation.z - run / PUMP_PULLEY, TAU)


# ---------------------------------------------------------------- Ходовая по сети

func _publish() -> void:
	net_steer = -steer / deg_to_rad(max_steer_deg)
	net_throttle = throttle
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
	net_drive = (gear + 1) | int(four_wheel_drive) << 3 | int(low_range) << 4 | int(diff_lock) << 5 | int(engine_on) << 6 \
			| int(is_parked()) << 7
	net_engine = motor.pack()
	net_wear = motor.pack_wear(engine_rpm)
	net_extra = motor.pack_extra()


func _receive(delta: float) -> void:
	_pick_mud()
	speed = -frame().basis.z.dot(linear_velocity)
	gear = (net_drive & 7) - 1
	four_wheel_drive = net_drive & 8 != 0
	low_range = net_drive & 16 != 0
	diff_lock = net_drive & 32 != 0
	engine_on = net_drive & 64 != 0
	handbrake = float(net_drive >> 7 & 1)
	motor.unpack(net_engine)
	motor.unpack_wear(net_wear)
	motor.unpack_extra(net_extra)
	_clutch_news()
	var k := 1.0 - exp(-18.0 * delta)
	engine_rpm = lerpf(engine_rpm, EngineState.packed_rpm(net_wear), k)
	motor.count_revs(delta, engine_on, engine_rpm)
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
	if muds.is_empty() or Net.local_id() == 0:
		return
	_mud_timer -= delta
	if sync.has_authority():
		_mud_asked = true
		for n in muds.size():  # все поля: из покинутого ещё уходит хвост
			var packet := muds[n].collect(delta)
			if not packet.is_empty():
				Net.rpc_to_others(rpc_mud, Net.local_id(), n, packet)
		if _mud_timer > 0.0:
			return
		_mud_timer = 0.03
		for id: int in _mud_guests.keys():
			var part := PackedByteArray()
			for n in muds.size():
				part = muds[n].snapshot(_mud_guests[id][n])
				if not part.is_empty():
					Net.rpc_to_player(id, rpc_mud, Net.local_id(), n, part)
					break
			if part.is_empty():
				_mud_guests.erase(id)
				Net.rpc_to_player(id, rpc_mud_done)
	elif not _mud_asked and _mud_timer <= 0.0 and sync.get_owner_id() != 0:
		# Вошли в игру: просим всё, что наездили до нас. Владелец мог выйти на полпути — повторяем.
		_mud_timer = 8.0
		Net.rpc_to_owner(rpc_mud_request, Net.local_id())


## field — номер поля в muds. Незнакомый номер пропускаем.
@rpc("any_peer")
func rpc_mud(from: int, field: int, packet: PackedByteArray) -> void:
	if from != Net.local_id() and field >= 0 and field < muds.size():
		muds[field].apply(packet)


@rpc("any_peer")
func rpc_mud_request(player_id: int) -> void:
	if sync.has_authority():
		_mud_guests[player_id] = muds.map(func(field: MudField) -> PackedInt32Array: return field.touched_tiles())


@rpc("any_peer")
func rpc_mud_done() -> void:
	_mud_asked = true


## Разровнять грязь на всех полях и помыть машину.
@rpc("any_peer")
func rpc_mud_reset(from: int) -> void:
	if not muds.is_empty() and from != Net.local_id():
		for field in muds:
			field.reset()
		mud_effects.clean()


# ---------------------------------------------------------------- Анимации (на всех клиентах)

func _animate(delta: float) -> void:
	steering_wheel.rotation.y = lerpf(steering_wheel.rotation.y,
			net_steer * deg_to_rad(max_steer_deg) * steering_wheel_ratio, 1.0 - exp(-15.0 * delta))
	if delta > 0.0:
		var at := seen().origin  # не global_position: он меняется раз в тик, а кадры бывают чаще
		var kmh := (at - _needle_from).length() / delta * 3.6
		_needle_from = at
		if kmh < 300.0:  # не телепорт
			_needle_kmh = lerpf(_needle_kmh, minf(kmh, 165.0), 1.0 - exp(-4.0 * delta))
			trip_km += kmh * delta / 3600.0
		speed_needle.rotation.z = deg_to_rad(105.0 - 210.0 * _needle_kmh / 160.0)
	_show_gauges(delta, fuel_share(), engine_temp())
	_hood_amount = move_toward(_hood_amount, 1.0 if is_hood_open() else 0.0, delta * 2.0)
	hood.rotation.x = -deg_to_rad(HOOD_ANGLE) * _hood_amount
	for i in VISOR_COUNT:
		_visor_amount[i] = move_toward(_visor_amount[i], 1.0 if is_visor_down(i) else 0.0, delta * 2.0)
		visors[i].rotation.x = deg_to_rad(VISOR_ANGLE) * (1.0 - _visor_amount[i])
	for i in mini(doors.get_child_count(), DOOR_COUNT):
		var target := 1.0 if is_door_open(i) else 0.0
		_door_amount[i] = move_toward(_door_amount[i], target, delta * 2.5)
		if _door_amount[i] == _door_shown[i]:
			continue
		_door_shown[i] = _door_amount[i]
		var hinge := doors.get_child(i) as Node3D
		var angle := deg_to_rad(float(hinge.get_meta(&"open_angle_deg", 80.0)))
		var slide: Vector3 = hinge.get_meta(&"slide", Vector3.ZERO)
		var t := _door_base[i]
		if slide != Vector3.ZERO:
			t.origin += slide * _door_amount[i]  # сдвижная дверь
		else:
			var axis: Vector3 = hinge.get_meta(&"hinge_axis", Vector3.UP)  # прямая через пальцы обеих петель
			t.basis = t.basis * Basis(axis.normalized(), angle * _door_amount[i])
		hinge.transform = t


## Столбики доходят до места примерно за полсекунды. Без тока экран тёмный, а столбики пустые.
func _show_gauges(delta: float, fuel: float, temp: float) -> void:
	var power := has_power()
	var k := 1.0 - exp(-6.0 * delta)
	fuel_bar = lerpf(fuel_bar, clampf(fuel, 0.0, 1.0) if power else 0.0, k)
	temp_bar = lerpf(temp_bar, clampf(inverse_lerp(TEMP_SCALE.x, TEMP_SCALE.y, temp), 0.0, 1.0) if power else 0.0, k)
	TireLook.set_param(_screen, &"power", power)
	TireLook.set_param(_screen, &"fuel", fuel_bar)
	TireLook.set_param(_screen, &"temp", temp_bar)
	TireLook.set_param(_screen, &"odometer", int(ODOMETER + trip_km))
	TireLook.set_param(_screen, &"trip", int(trip_km))
	dash_lamps.show_lamps(self, fuel, temp)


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
