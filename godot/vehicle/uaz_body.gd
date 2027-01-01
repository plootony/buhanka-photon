class_name UazBody
extends RigidBody3D
## УАЗ-452: подвеска на лучах, шины с накоплением деформации, трансмиссия с раздаткой.
##
## Каждый физический тик:
##  1. лучи под каждым колесом находят землю -> ход подвески -> вертикальная сила;
##  2. внутри тика несколькими подшагами считаются двигатель, сцепление, мосты и шины;
##  3. силы прикладываются к кузову в точках контакта.
## Перенесено из прошлого проекта («УАЗ: полигон») почти дословно. Ход подвески: 0 = стоим на ровном, плюс = сжатие.
##
## Оси: здесь машина смотрит в -Z, а узел буханки в DRIVE2LIVE — в +Z. Переводит frame():
## это трансформ машины в осях физики, в них же заданы _hub и ходовая (узел Chassis).

## Состояние колеса: целое, спущено, покрышка уничтожена (едем на диске), колеса нет (барабан на земле)
enum Tire { OK, FLAT, RIM, NONE }

const FL := 0
const FR := 1
const RL := 2
const RR := 3
const RAD_TO_RPM := 60.0 / TAU
const G := 9.81
## Положение осей физики внутри узла машины.
const FRAME := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3(0, -0.0561, -0.1324))

@export_group("Подвеска")
@export var spring_front := 47000.0 ## Жёсткость рессоры, Н/м. По паспорту 48 кгс/см. Меньше — мягче и валче
@export var spring_rear := 47000.0 ## Рессоры спереди и сзади одинаковые
@export var damper_bump := 3000.0 ## Амортизатор на сжатие, Н·с/м
@export var damper_rebound := 5000.0 ## Амортизатор на отбой, Н·с/м. Больше — меньше раскачки
@export var leaf_friction := 500.0 ## Трение листов рессоры, Н: гасит мелкую дрожь
## Ходы подвески (перед, зад) от положения пустой машины, м. Паспортные 108/110 и 128/105 мм
## отсчитаны от гружёной, а под полным грузом она садится на 28 мм спереди и 71 мм сзади.
@export var travel_bump := Vector2(0.136, 0.199)
@export var travel_droop := Vector2(0.082, 0.034)
@export var bump_stop := 5.0e6 ## Отбойник: сила растёт как квадрат сжатия, Н/м²
@export var spring_base := Vector2(0.40, 0.545) ## От середины моста до рессоры (перед, зад), м
@export var roll_center := 0.40 ## Высота, на которой мост держит кузов вбок, м

@export_group("Мосты и шины: вертикаль")
@export var unsprung_mass := 95.0 ## Масса колеса с половиной моста, кг
@export var tire_stiffness := 240000.0 ## Н/м
@export var tire_damping := 1600.0 ## Н·с/м

@export_group("Колёса и шины")
@export var wheel_radius := 0.397
@export var wheel_inertia := 3.2 ## кг·м²
@export var tire_grip := 1.0 ## Общий множитель сцепления
@export var slip_peak_long := 0.12 ## Продольное скольжение, при котором сцепление максимально
@export var slip_peak_lat := 0.12 ## То же для увода (тангенс угла)
@export var relaxation := 0.32 ## Длина релаксации шины, м

@export_group("Повреждённые колёса")
@export var rim_radius := 0.205 ## Голый диск, м
@export var drum_radius := 0.14 ## Тормозной барабан, м
@export var flat_height := 0.10 ## На сколько спущенная шина проседает, пока диск не ляжет на резину, м
@export var flat_stiffness := 14000.0 ## Её жёсткость до этого, Н/м
@export var flat_grip := 0.6 ## Доля обычного сцепления
@export var rim_grip := 0.42
@export var drum_grip := 0.15
@export var flat_rolling := 0.10 ## Добавка к сопротивлению качению, доля веса. Растёт с квадратом скорости
@export var rim_rolling := 0.13
@export var drum_scrape := 0.5 ## Барабан не катится, а скребёт: сила, доля веса. На грунте и траве больше
@export var dig_speed := 1.7 ## На этой скорости барабан и балка моста без колеса пашут землю вдвое сильнее, м/с. Дальше — по квадрату
@export var dig_max := 6.5 ## Во сколько раз самое большее: глубже своего размера они не зароются
@export var rim_inertia := 1.2 ## Голый диск со ступицей, кг·м²
@export var hub_inertia := 0.5 ## Пустая ступица с барабаном, кг·м²
@export var steer_pull := 0.000035 ## Как сильно битое переднее колесо тянет руль в свою сторону, рад на Н разницы сопротивления
@export var flat_life := 600.0 ## Сколько метров спущенная покрышка живёт на малом ходу. На скорости — в разы меньше
@export var burst_load := 30000.0 ## Удар о кромку бревна или ступени, от которого шина лопается, Н
@export var burst_speed := 5.0 ## и скорость, с которой это возможно, м/с: шагом через ступень шина цела

@export_group("Двигатель и трансмиссия")
@export var max_torque := 166.7 ## Н·м при 2000–2500 об/мин (УМЗ-451М, 75 л.с.)
@export var drive_efficiency := 0.70 ## Доля мощности, что доходит до колёс: остальное съедают вентилятор, коробка и мосты
@export var idle_rpm := 800.0
@export var max_rpm := 4300.0
@export var engine_inertia := 0.28
@export var gears: Array[float] = [4.124, 2.641, 1.58, 1.0]
@export var reverse_gear := 5.224
@export var low_range_ratio := 1.94
@export var final_drive := 5.125
@export var shift_time := 0.8 ## Сколько тяги нет при переключении, с
@export var shift_stop_speed := 3.0 / 3.6 ## Быстрее, м/с, заднюю с хода вперёд и первую с хода назад не включить
@export var clutch_torque := 320.0
@export var open_diff_friction := 40.0 ## Внутреннее трение открытого дифференциала, Н·м

@export_group("Мосты")
@export var axle_clearance := 0.22 ## Редуктор над низом колеса, м
@export var axle_stiffness := 110000.0 ## Удар редуктором о твёрдое, Н/м

@export_group("Управление")
@export var max_steer_deg := 28.0
@export var steer_speed := 1.1 ## рад/с
@export var steer_grip_share := 0.75 ## Какую долю сцепления руль тратит на поворот. Больше — резче, но легче лечь на бок
@export var cruise_throttle := 0.8 ## Доля газа без Shift. С зажатым Shift газ полный
@export var crawl_throttle := 0.5 ## Доля газа с зажатым Ctrl
@export var brake_torque_front := 1250.0
@export var brake_torque_rear := 870.0
@export var handbrake_torque := 3500.0

# --- состояние, которое читают приборы и тесты ---
var gear := 0 ## -1 задняя, 0 нейтраль, 1..4
var four_wheel_drive := false
var low_range := false
var diff_lock := false
var engine_on := false
var engine_rpm := 800.0
var engine_strength := 1.0 ## Доля тяги: перегретый мотор слабеет
var engine_power := 0.0 ## Мощность мотора сейчас, Вт
var clutch_grip := 1.0 ## Какую долю момента держит диск сцепления: изношенный и горячий — меньше, 0 — диска нет
var clutch_power := 0.0 ## Мощность трения диска сейчас, Вт
var throttle := 0.0
var brake := 0.0
var handbrake := 0.0
var steer := 0.0
var speed := 0.0 ## Продольная скорость, м/с
var travel := PackedFloat32Array([0, 0, 0, 0])
var load_n := PackedFloat32Array([0, 0, 0, 0])
var omega := PackedFloat32Array([0, 0, 0, 0])
var slip := PackedFloat32Array([0, 0, 0, 0]) ## 1 = предел сцепления, больше = скольжение
var on_ground := PackedByteArray([0, 0, 0, 0])
var sink := PackedFloat32Array([0, 0, 0, 0]) ## Насколько колесо ниже исходной поверхности грязи, м
const MUDDY := 0.03 ## Глубже этого колесо в грязи, м
var slip_speed := PackedFloat32Array([0, 0, 0, 0]) ## Пробуксовка, м/с (плюс — газ, минус — юз)
var axle_load := PackedFloat32Array([0, 0]) ## Вес, который лежит на мостах, а не на колёсах, Н
var muds: Array[MudField] = [] ## Все поля грязи карты; место в списке — номер поля в пакетах
var mud: MudField ## Ближайшее к машине: сразу в двух она не бывает

## Если задано, управление берётся отсюда, а не с клавиатуры (для тестов):
## Vector3(газ/тормоз -1..1, руль -1..1 вправо, ручник 0..1)
var override_input = null

var _hub: Array[Vector3] = []
var _kerb_mass := 0.0 ## Пустая машина без колёс и мостов, кг
var _kerb_com := Vector3.ZERO
var _kerb_inertia := Vector3.ZERO
var _static_load := PackedFloat32Array([0, 0, 0, 0])
var _deflection: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _spin := PackedFloat32Array([0, 0, 0, 0])
var _steer_angle := PackedFloat32Array([0, 0, 0, 0])
var _shift_timer := 0.0
var _clutch_out := false ## Сцепление выжато, пока падают обороты после включения 4×4 или блокировки
var _last_links := -1 ## Что было включено тик назад: 1 — 4×4, 2 — блокировка
var _rest := {} ## Колесо, ступица, мост → как стоит в покое
var _reach := {} ## Рессора, амортизатор → высота; кардан → длина, м
var _hub_v := PackedFloat32Array([0, 0, 0, 0]) ## Вертикальная скорость колёс, м/с
var _last_reach := PackedFloat32Array([NAN, NAN, NAN, NAN])
var _axle_push := PackedFloat32Array([0, 0]) ## Чем земля и грязь подпирают мост снизу, Н
var _axle_side := PackedFloat32Array([0, 0]) ## Боковая сила шин на мосту, Н
var _grip_now := 0.8
var _front_drag := 0.0 ## Насколько правое переднее битое колесо тормозит сильнее левого, Н
var _ray := PhysicsRayQueryParameters3D.new()
var _bed := PackedFloat32Array([NAN, NAN, NAN, NAN]) ## Высота, на которой грязь держит низ колеса

const SUBSTEPS := 8
const ROLL_RPM := 450.0 ## Колёса крутят заглушенный мотор хотя бы так — он схватывает, об/мин
const ROLL_LOAD := 1.5 ## Во сколько раз труднее раскрутить его, чем один маховик: ещё сжатие и трение
const RAY_ANGLES: Array[float] = [-60.0, -40.0, -20.0, 0.0, 20.0, 40.0, 60.0]
const RAY_ROWS: Array[float] = [-0.07, 0.07]

@onready var chassis: Node3D = $Chassis
@onready var wheels: Array[MeshInstance3D] = [$Chassis/Wheel_FL, $Chassis/Wheel_FR, $Chassis/Wheel_RL, $Chassis/Wheel_RR]
@onready var _hubs: Array[MeshInstance3D] = [$Chassis/Hub_FL, $Chassis/Hub_FR]
@onready var _axles: Array[MeshInstance3D] = [$Chassis/Axle_F, $Chassis/Axle_R]
@onready var _springs: Array[Array] = [ ## Рессоры и амортизаторы, перед и зад
	[$Chassis/SpringF_L, $Chassis/SpringF_R, $Chassis/ShockF_L, $Chassis/ShockF_R],
	[$Chassis/LeafR_L, $Chassis/LeafR_R, $Chassis/ShockR_L, $Chassis/ShockR_R]]
@onready var _arm: MeshInstance3D = $Chassis/ArmF
@onready var _prop_front: MeshInstance3D = $Chassis/PropF
@onready var _prop_rear: MeshInstance3D = $Chassis/PropR


## Вызвать из _ready машины, когда модели уже подменены на полные: отсюда размеры деталей.
func _setup_physics() -> void:
	can_sleep = false
	for n in wheels:
		_hub.append(n.position)
	for n in wheels + _hubs + _axles:
		_rest[n] = n.transform
	for n: MeshInstance3D in _springs[0] + _springs[1]:
		_reach[n] = -n.mesh.get_aabb().position.y
	_reach[_prop_front] = -_prop_front.mesh.get_aabb().position.z
	_reach[_prop_rear] = _prop_rear.mesh.get_aabb().end.z
	_kerb_mass = mass
	_kerb_com = center_of_mass
	_kerb_inertia = inertia
	# Нагрузка пустой машины: с ней подвеска стоит в нуле хода, люди и груз её сажают.
	var zf := _hub[FL].z
	var zr := _hub[RL].z
	var com := FRAME.affine_inverse() * center_of_mass
	var front_share := (zr - com.z) / (zr - zf)
	for i in 4:
		_static_load[i] = mass * G * 0.5 * (front_share if i < 2 else 1.0 - front_share)
	_ray.exclude = [get_rid()]
	_ray.collision_mask = 1
	muds = MudField.all(get_tree())
	if not muds.is_empty():
		mud = muds[0]


## Какое поле грязи сейчас под машиной. Зовут раз в тик владелец и зрители.
func _pick_mud() -> void:
	if muds.size() < 2:
		return
	var least := INF
	for field in muds:
		var d := field.distance_squared(global_position)
		if d < least:
			least = d
			mud = field


## Люди и груз: x, y, z — место внутри машины, w — вес в кг.
func set_load(items: Array[Vector4]) -> void:
	var total := _kerb_mass
	var moment := _kerb_com * _kerb_mass
	for it in items:
		total += it.w
		moment += Vector3(it.x, it.y, it.z) * it.w
	var com := moment / total
	var i := _kerb_inertia + _point_inertia(_kerb_com - com, _kerb_mass)
	for it in items:
		i += _point_inertia(Vector3(it.x, it.y, it.z) - com, it.w)
	mass = total
	center_of_mass = com
	inertia = i


func _point_inertia(r: Vector3, m: float) -> Vector3:
	return Vector3(r.y * r.y + r.z * r.z, r.x * r.x + r.z * r.z, r.x * r.x + r.y * r.y) * m


## Машина в осях физики: вперёд — -Z.
func frame() -> Transform3D:
	return global_transform * FRAME


## Стоит ли колесо на месте. Без него машина опирается на барабан.
func has_wheel(i: int) -> bool:
	return tire_state(i) != Tire.NONE


## Колесо катится по твёрдому.
func on_hard(i: int) -> bool:
	return on_ground[i] and has_wheel(i) and sink[i] <= MUDDY


func _all_wheels() -> bool:
	return has_wheel(FL) and has_wheel(FR) and has_wheel(RL) and has_wheel(RR)


## Состояние колеса, одно из Tire. Переопределяет машина.
func tire_state(_i: int) -> int:
	return Tire.OK


## Спущенная покрышка износилась на долю amount. Переопределяет машина.
func _wear_tire(_i: int, _amount: float) -> void:
	pass


## Шина лопнула от удара. Переопределяет машина.
func _burst_tire(_i: int) -> void:
	pass


func _radius(i: int) -> float:
	match tire_state(i):
		Tire.RIM: return rim_radius
		Tire.NONE: return drum_radius
	return wheel_radius


func _inertia(i: int) -> float:
	match tire_state(i):
		Tire.RIM: return rim_inertia
		Tire.NONE: return hub_inertia
	return wheel_inertia


## Один тик физики. Зовёт только владелец машины.
func _simulate(dt: float) -> void:
	_pick_mud()
	speed = -frame().basis.z.dot(linear_velocity)
	_read_controls(dt)
	_shift_timer = maxf(_shift_timer - dt, 0.0)
	_watch_links()
	var contacts := _solve_suspension(dt)
	_solve_drive_and_tires(contacts, dt)
	_solve_mud_drag(contacts, dt)
	_solve_scrape(contacts, dt)
	_damage_tires(contacts, dt)
	_solve_axles(dt)
	apply_central_force(-linear_velocity * linear_velocity.length() * 1.25)  # воздух


## Машина только что стала нашей: ход подвески и обороты колёс уже пришли по сети,
## остальное накопится за пару тиков.
func _take_over() -> void:
	_clutch_out = false
	_last_links = -1
	for i in 4:
		_deflection[i] = Vector2.ZERO
		_bed[i] = NAN
		_hub_v[i] = 0.0
		_last_reach[i] = NAN


# --- управление -----------------------------------------------------------

## Управление живого водителя в том же виде, что override_input. Переопределяет машина.
func _driver_input() -> Vector3:
	return Vector3(0, 0, 1)


func _read_controls(dt: float) -> void:
	var drive := 0.0
	var turn := 0.0
	var hand := 0.0
	if override_input != null:
		drive = override_input.x
		turn = override_input.y
		hand = override_input.z
	else:
		var input := _driver_input()
		drive = input.x
		turn = input.y
		hand = input.z

	var want_throttle := maxf(drive, 0.0)
	var want_brake := maxf(-drive, 0.0)
	throttle = move_toward(throttle, want_throttle, dt * (1.8 if want_throttle > throttle else 5.0))
	brake = move_toward(brake, want_brake, dt * 3.5)
	handbrake = move_toward(handbrake, hand, dt * 6.0)

	# Руль не даёт повернуть круче, чем удержат шины, иначе передок просто сносит.
	# В заносе предел расширяется в сторону сноса, чтобы можно было поймать машину.
	var base := _hub[RL].z - _hub[FL].z
	var hold := atan(base * _grip_now * steer_grip_share * G / maxf(speed * speed, 1.0)) + 0.02
	var b := frame().basis
	var rear_v := linear_velocity + angular_velocity.cross(b * Vector3(0.0, 0.0, _hub[RL].z))
	var drift := atan2(b.x.dot(rear_v), maxf(speed, 3.0)) if speed > 3.0 else 0.0
	var limit := minf(hold + maxf(drift * signf(turn), 0.0), deg_to_rad(max_steer_deg))
	var rate := steer_speed * lerpf(1.0, 0.55, clampf(absf(speed) / 20.0, 0.0, 1.0))
	# Битое переднее колесо вырывает руль, водителю приходится подруливать
	var pull := clampf(_front_drag * steer_pull, -0.07, 0.07) * clampf(speed / 1.5, -1.0, 1.0)
	var aim := clampf(turn * limit + pull, -deg_to_rad(max_steer_deg), deg_to_rad(max_steer_deg))
	steer = move_toward(steer, aim, (rate if turn != 0.0 else rate * 1.4) * dt)
	_aim_wheels()


## Аккерман: внутреннее колесо поворачивает круче.
func _aim_wheels() -> void:
	var base := _hub[RL].z - _hub[FL].z
	var half := _hub[FR].x
	var t := tan(steer)
	_steer_angle[FL] = atan(base * t / (base + half * t))
	_steer_angle[FR] = atan(base * t / (base - half * t))


## Пониженная включается только почти на месте, как на настоящей раздатке.
func set_low_range(on: bool) -> bool:
	if absf(speed) > 3.0:
		return false
	low_range = on
	_shift_timer = maxf(_shift_timer, 0.3)
	return true


## Ставит машину на колёса рядом с текущим местом.
func respawn() -> void:
	var f := frame()
	var yaw := f.basis.get_euler().y
	if absf(f.basis.z.y) > 0.95:  # стоит на носу или корме: направление берём по крыше
		yaw = atan2(f.basis.y.x, f.basis.y.z)
	place(_free_spot(Transform3D(Basis(Vector3.UP, yaw), f.origin + Vector3.UP * 1.2)))


## Если на этом месте стоит обломок или дерево, отступает назад, потом вперёд, пока не станет свободно.
func _free_spot(t: Transform3D) -> Transform3D:
	var space := get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 2.4, 4.9)
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = box
	room.collision_mask = Net.LAYER_WORLD | Net.LAYER_ITEMS | Net.LAYER_BORDER
	for back: float in [0.0, 2.0, 4.0, 6.0, 8.0, 10.0, 12.0, -4.0, -6.0, -8.0, -10.0, -12.0]:
		var at := t.origin + t.basis.z * back
		var down := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at + Vector3.DOWN * 8.0, 1, [get_rid()])
		var ground := space.intersect_ray(down)
		while not ground.is_empty() and not ground.collider.has_method(&"get_surface"):  # верх ствола или бревно, земля ниже
			down.exclude = down.exclude + [ground.rid]
			ground = space.intersect_ray(down)
		if ground.is_empty():
			continue
		room.exclude = [get_rid(), ground.rid]
		room.transform = Transform3D(t.basis, ground.position + Vector3.UP * 1.7)
		if space.intersect_shape(room, 1).is_empty():
			var y: float = ground.position.y + 0.6
			var field := MudField.under(get_tree(), ground.position)
			if field:
				y = maxf(y, field.surface(at.x, at.z) + 0.3)
			return Transform3D(t.basis, Vector3(at.x, y, at.z))
	return t


## Ставит машину. t — в осях физики.
func place(t: Transform3D) -> void:
	global_transform = t * FRAME.affine_inverse()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for i in 4:
		omega[i] = 0.0
		travel[i] = -travel_droop[i >> 1] * 0.5
		_deflection[i] = Vector2.ZERO
		_bed[i] = NAN
		_hub_v[i] = 0.0
		_last_reach[i] = NAN
	reset_physics_interpolation()


## Переключить на одну передачу вверх (1) или вниз (-1). Возвращает причину отказа или пустую строку.
## С нейтрали вверх на ходу включается самая низкая передача, на которой мотор не перекрутить.
## Сцепление выжимается само. Можно нажать ещё раз, не дожидаясь: время идёт от последнего нажатия.
func shift(step: int) -> String:
	var g := clampi(gear + step, -1, gears.size())
	# С нейтрали на ходу вперёд — сразу передача по скорости
	while gear == 0 and step > 0 and speed > 0.0 and g < gears.size() and _too_fast(g):
		g += 1
	var why := _gear_blocked(g) if g != gear else ""
	if why == "":
		_set_gear(g)
	return why


## Почему передачу g сейчас не включить. Пусто — можно.
func _gear_blocked(g: int) -> String:
	if g == -1 and speed > shift_stop_speed:
		return "Заднюю включают почти на месте"
	if g == 1 and speed < -shift_stop_speed:
		return "Первую включают почти на месте"
	if (g < gear or gear == 0) and _too_fast(g):
		return "Слишком быстро для %s" % ("задней" if g < 0 else "%d-й" % g)
	return ""


## Скорость раскрутила бы мотор на передаче g выше допустимого.
func _too_fast(g: int) -> bool:
	return absf(speed) / wheel_radius * absf(total_ratio(g)) * RAD_TO_RPM > max_rpm * 1.1


func _set_gear(g: int) -> void:
	if g == gear:
		return
	gear = g
	_shift_timer = shift_time


## Без колеса мотор раскручивает пустую ступицу до отсечки. Включи в этот миг 4×4 или блокировку — и маховик
## ударит в целые колёса, машина прыгнет без газа. Поэтому сцепление выжато, пока обороты не упадут к скорости.
func _watch_links() -> void:
	var links := int(four_wheel_drive) | int(diff_lock) << 1
	var extra := engine_rpm - maxf(absf(speed) / wheel_radius * absf(total_ratio(gear)) * RAD_TO_RPM, idle_rpm)
	if _last_links >= 0 and links & ~_last_links != 0 and not _all_wheels():
		_clutch_out = true
	if extra < 250.0:
		_clutch_out = false
	_last_links = links


func total_ratio(g: int) -> float:
	if g == 0:
		return 0.0
	var r := -reverse_gear if g < 0 else gears[g - 1]
	return r * final_drive * (low_range_ratio if low_range else 1.0)


## На сколько мотор обгоняет вал коробки, об/мин. Минус — колёса крутят его быстрее. На нейтрали не считается.
func clutch_slip() -> float:
	return engine_rpm - (omega[RL] + omega[RR]) * 0.5 * total_ratio(gear) * RAD_TO_RPM if gear != 0 else 0.0


## До скольких оборотов колёса раскрутят заглушенный мотор на включённой передаче. Минус — катимся против неё.
## Берём меньшее из скорости машины и оборотов моста: юзом или с вывешенным колесом мотор не завести.
func roll_rpm() -> float:
	return minf(speed / wheel_radius * total_ratio(gear), (omega[RL] + omega[RR]) * 0.5 * total_ratio(gear)) * RAD_TO_RPM


## Сколько скорости не хватает, чтобы завести мотор с хода, км/ч. На нейтрали не заведётся никогда.
func roll_lack() -> float:
	return INF if gear == 0 else maxf(ROLL_RPM - roll_rpm(), 0.0) / RAD_TO_RPM / absf(total_ratio(gear)) * wheel_radius * 3.6


## Мотор заведён с хода: маховик забирает у машины часть скорости, на низкой передаче — больше. Зовёт владелец.
func _roll_start() -> void:
	var ratio := absf(total_ratio(gear)) / wheel_radius
	var keep := mass / (mass + engine_inertia * ratio * ratio * ROLL_LOAD)
	var f := frame()
	var ground := f * ((_hub[RL] + _hub[RR]) * 0.5 + Vector3.DOWN * wheel_radius)
	apply_impulse(f.basis.z * speed * (1.0 - keep) * mass, ground - global_position)
	engine_on = true
	engine_rpm = maxf(roll_rpm() * keep, ROLL_RPM)
	for i in 4:
		omega[i] *= keep


func engine_torque(rpm: float) -> float:
	# Полка 2000–2500 об/мин, к 4000 спад до 132 Н·м (это и есть 75 л.с.), затем отсечка.
	var x := (rpm - 2250.0) / 1750.0
	var t := max_torque * (1.0 - 0.21 * x * x)
	return maxf(t, 0.0) * clampf((max_rpm + 150.0 - rpm) / 150.0, 0.0, 1.0) * engine_strength


# --- подвеска -------------------------------------------------------------

class Contact:
	var point := Vector3.ZERO
	var normal := Vector3.UP
	var forward := Vector3.FORWARD
	var side := Vector3.RIGHT
	var v_long := 0.0
	var v_lat := 0.0
	var grip := 0.8
	var rolling := 0.02
	var load := 0.0
	var soft := 1.0 ## Во сколько раз больше нужно проскальзывание до пика тяги
	var wall_long := 0.0 ## Высота грязи перед колесом, м
	var wall_side := 0.0 ## Высота стенки колеи сбоку, м
	var terrain := true
	var push := 0.0 ## Сопротивление грязи впереди, Н/м³
	var give := 0.0 ## Насколько поверхность мягче дороги: в неё зарываются диск и барабан


## Мост — отдельная масса между землёй и кузовом: снизу шины, сверху рессоры.
## Удар сначала достаётся мосту, а до кузова доходит только то, что пропустят рессоры.
func _solve_suspension(dt: float) -> Array:
	var space := get_world_3d().direct_space_state
	var xf := frame()
	var up := xf.basis.y
	var com := global_transform * center_of_mass
	var contacts := [null, null, null, null]
	var body_v := PackedFloat32Array([0, 0, 0, 0]) ## Скорость кузова над колесом вдоль его вертикали
	var ground_v := PackedFloat32Array([0, 0, 0, 0]) ## С какой скоростью земля под колесом поднимается
	var reach := PackedFloat32Array([0, 0, 0, 0]) ## Ход, при котором шина только касается земли

	for i in 4:
		body_v[i] = (linear_velocity + angular_velocity.cross(xf * _hub[i] - com)).dot(up)
		var c := _mud_contact(i, _cast_wheel(i, space, xf), xf, dt)
		contacts[i] = c
		reach[i] = -10.0 if c == null else c.load  # load временно хранит ход
		if c != null:
			reach[i] += _damaged_contact(i, c)
		if c != null and not is_nan(_last_reach[i]):
			ground_v[i] = clampf((reach[i] - _last_reach[i]) / dt + body_v[i], -3.0, 3.0)
		_last_reach[i] = NAN if c == null else reach[i]

	var h := dt / SUBSTEPS
	for a in 2:
		var l := a * 2
		var r := l + 1
		var half := _hub[r].x
		var lever := spring_base[a] / half
		var bump := travel_bump[a]
		var droop := travel_droop[a]
		var k := spring_front if a == 0 else spring_rear
		var cos_l: float = 1.0 if contacts[l] == null else maxf(contacts[l].normal.dot(up), 0.3)
		var cos_r: float = 1.0 if contacts[r] == null else maxf(contacts[r].normal.dot(up), 0.3)
		# Боковая сила давит на мост внизу, а кузов держится за него выше: мост кренится сам
		var couple := _axle_side[a] * roll_center / (2.0 * half)
		var ext_l := _axle_push[a] * 0.5 - couple - unsprung_mass * G * up.y
		var ext_r := _axle_push[a] * 0.5 + couple - unsprung_mass * G * up.y
		var sum_l := 0.0
		var sum_r := 0.0
		var tire_l := 0.0
		var tire_r := 0.0
		var flat_l := tire_state(l) == Tire.FLAT # в подшагах не меняется
		var flat_r := tire_state(r) == Tire.FLAT
		for s in SUBSTEPS:
			var time := s * h
			var mid := (travel[l] + travel[r]) * 0.5
			var dif := (travel[r] - travel[l]) * 0.5 * lever
			var vl := _hub_v[l] - body_v[l]
			var vr := _hub_v[r] - body_v[r]
			var vm := (vl + vr) * 0.5
			var vd := (vr - vl) * 0.5 * lever
			var fl := _spring_force(a, _static_load[l], k, mid - dif, vm - vd)
			var fr := _spring_force(a, _static_load[r], k, mid + dif, vm + vd)
			var nl := _tire_load(flat_l, reach[l] + (ground_v[l] - body_v[l]) * time - travel[l], ground_v[l] - _hub_v[l])
			var nr := _tire_load(flat_r, reach[r] + (ground_v[r] - body_v[r]) * time - travel[r], ground_v[r] - _hub_v[r])
			_hub_v[l] += (nl * cos_l + ext_l - fl * (1.0 + lever) * 0.5 - fr * (1.0 - lever) * 0.5) / unsprung_mass * h
			_hub_v[r] += (nr * cos_r + ext_r - fr * (1.0 + lever) * 0.5 - fl * (1.0 - lever) * 0.5) / unsprung_mass * h
			travel[l] = clampf(travel[l] + (_hub_v[l] - body_v[l]) * h, -droop - 0.05, bump + 0.05)
			travel[r] = clampf(travel[r] + (_hub_v[r] - body_v[r]) * h, -droop - 0.05, bump + 0.05)
			sum_l += fl
			sum_r += fr
			tire_l += nl
			tire_r += nr
		var mount := Vector3(spring_base[a], _hub[r].y, _hub[r].z)
		apply_force(up * sum_r / SUBSTEPS, xf * mount - global_position)
		apply_force(up * sum_l / SUBSTEPS, xf * (mount * Vector3(-1, 1, 1)) - global_position)
		load_n[l] = tire_l / SUBSTEPS
		load_n[r] = tire_r / SUBSTEPS

	for i in 4:
		on_ground[i] = 1 if load_n[i] > 1.0 else 0
		if not on_ground[i]:
			contacts[i] = null
			continue
		var c: Contact = contacts[i]
		c.load = load_n[i]
		# Склон кочки толкает колесо вбок и назад: об неё спотыкаешься, а не взлетаешь
		apply_force((c.normal - up * c.normal.dot(up)) * c.load, xf * (_hub[i] + Vector3.UP * travel[i]) - global_position)
		var fwd := (xf.basis * Basis(Vector3.UP, -_steer_angle[i])) * Vector3.FORWARD
		c.forward = (fwd - c.normal * fwd.dot(c.normal)).normalized()
		c.side = c.forward.cross(c.normal)
		var v := linear_velocity + angular_velocity.cross(c.point - com)
		c.v_long = v.dot(c.forward)
		c.v_lat = v.dot(c.side)
	return contacts


## Рессора, амортизатор, трение листов, отбойник и ограничитель отбоя.
func _spring_force(a: int, preload_n: float, k: float, t: float, v: float) -> float:
	var f := preload_n + k * t
	# Клапаны амортизатора: на резком ударе он мягче, иначе пробивал бы в кузов
	var slow := clampf(v, -0.4, 0.4)
	f += (slow + (v - slow) * (0.35 if v > 0.0 else 0.6)) * (damper_bump if v > 0.0 else damper_rebound)
	f += leaf_friction * clampf(v / 0.04, -1.0, 1.0)
	var over := t - (travel_bump[a] - 0.05)
	if over > 0.0:  # резина отбойника возвращает лишь треть энергии
		f += bump_stop * over * over * (1.0 if v > 0.0 else 0.35)
	if t < -travel_droop[a]:
		f += 150000.0 * (t + travel_droop[a])
	return f


func _tire_load(flat: bool, squash: float, rate: float) -> float:
	if squash <= 0.0:
		return 0.0
	if flat:
		# Без воздуха держат только боковины, потом диск ложится на резину
		var hard := maxf(squash - flat_height, 0.0)
		var soft := flat_stiffness * minf(squash, flat_height) + 500.0 * rate
		return clampf(soft + (tire_stiffness * hard + tire_damping * rate if hard > 0.0 else 0.0), 0.0, 38000.0)
	return clampf(tire_stiffness * squash + tire_damping * rate, 0.0, 38000.0)


## Сцепление и качение повреждённого колеса. Возвращает добавку к ходу: тряска на диске и вихляние спущенной шины.
func _damaged_contact(i: int, c: Contact) -> float:
	var state := tire_state(i)
	if state == Tire.OK:
		return 0.0
	c.give = clampf((c.rolling - 0.02) / 0.03, 0.0, 1.0)
	var v := absf(speed)
	match state:
		Tire.FLAT:
			c.grip *= flat_grip
			c.rolling += flat_rolling * (1.0 + (v / 8.0) ** 2)
			c.soft *= 1.8
			return 0.004 * sin(_spin[i]) * minf(v, 1.0)
		Tire.RIM:
			c.grip *= rim_grip
			c.rolling += (rim_rolling + 0.18 * c.give) * (1.0 + (v / 9.0) ** 2)
			return 0.0025 * sin(_spin[i] * 5.0) * minf(v, 1.0)
	c.grip *= drum_grip
	return 0.0


## Барабан без колеса волочится по земле: на ходу зарывается сильнее.
func _solve_scrape(contacts: Array, dt: float) -> void:
	var drag := 0.0
	for i in 4:
		var c: Contact = contacts[i]
		if c == null or tire_state(i) != Tire.NONE:
			continue
		var v := c.forward * c.v_long + c.side * c.v_lat
		var force := c.load * drum_scrape * (1.0 + 0.8 * c.give) * _dig(v.length())
		apply_force(-v.normalized() * _resist(force, v.length(), mass * 0.25, dt), c.point - global_position)
		if i < 2:
			drag += force if i == FR else -force
	for i in 2:
		var c: Contact = contacts[i]
		if c != null and tire_state(i) in [Tire.FLAT, Tire.RIM]:
			drag += c.rolling * c.load * (1.0 if i == FR else -1.0)
	_front_drag = lerpf(_front_drag, drag, 1.0 - exp(-6.0 * dt))


## Во сколько раз сильнее упирается железо, которое пашет землю: отброшенный грунт уносит энергию
## как квадрат скорости.
func _dig(v: float) -> float:
	return minf(1.0 + (v / dig_speed) ** 2, dig_max)


## Удар о кромку пробивает шину, езда на спущенной её стирает.
func _damage_tires(contacts: Array, dt: float) -> void:
	for i in 4:
		var c: Contact = contacts[i]
		if c == null:
			continue
		match tire_state(i):
			Tire.OK:
				if not c.terrain and c.load > burst_load and absf(c.v_long) > burst_speed:
					_burst_tire(i)
			Tire.FLAT:
				var run := absf(c.v_long) * (1.0 + (c.v_long / 6.0) ** 2) + maxf(absf(slip_speed[i]) - 0.5, 0.0) * 4.0
				_wear_tire(i, run * dt / flat_life)


## Веер лучей повторяет нижнюю дугу колеса, поэтому оно накатывает на кочку, а не проваливается.
## Возвращает контакт, где в load лежит нужный ход подвески, или null.
func _cast_wheel(i: int, space: PhysicsDirectSpaceState3D, xf: Transform3D) -> Contact:
	const START := 0.25
	var radius := _radius(i)
	var best: Contact = null
	var hub := _hub[i] + Vector3.UP * (travel_bump[i >> 1] + START)
	var steer_basis := Basis(Vector3.UP, -_steer_angle[i])
	# Без одного колеса машина стоит на трёх точках, и вывешенное висит на ограничителе чуть ниже полного хода.
	# Луч достаёт и туда, иначе колесо то теряет землю, то бьёт по ней, и машина дрожит на месте
	var hang := 0.0 if _all_wheels() else 0.05
	for a in RAY_ANGLES:
		var sa := sin(deg_to_rad(a))
		var ca := cos(deg_to_rad(a))
		var reach := START + travel_bump[i >> 1] + travel_droop[i >> 1] + hang + radius * ca
		for row in RAY_ROWS:
			var from := hub + steer_basis * Vector3(row, 0.0, -radius * sa)
			_ray.from = xf * from
			_ray.to = xf * (from + Vector3.DOWN * reach)
			var hit := space.intersect_ray(_ray)
			if hit.is_empty():
				continue
			var dist: float = _ray.from.distance_to(hit.position)
			var t := travel_bump[i >> 1] + START - dist + radius * ca
			if best == null or t > best.load + 0.0005:
				best = Contact.new()
				best.load = t
				best.point = hit.position
				best.normal = hit.normal
				best.terrain = hit.collider.has_method("get_surface")
				if best.terrain:
					var s: Vector2 = hit.collider.get_surface(hit.position)
					best.grip = s.x
					best.rolling = s.y
	if best != null:
		# Точку контакта держим посередине ширины шины, чтобы не дёргало между рядами лучей.
		var axle := xf.basis * steer_basis * Vector3.RIGHT
		if not best.terrain:
			# Бревно или ступень: колесо упирается в кромку, сила идёт от неё к ступице
			var center := xf * (_hub[i] + Vector3.UP * best.load)
			var n := center - best.point
			n -= axle * n.dot(axle)
			best.normal = n.normalized()
		best.point -= axle * (best.point - xf * _hub[i]).dot(axle)
	return best


# --- грязь ----------------------------------------------------------------

## Решает, держит колесо твёрдое дно или сама грязь, и продавливает колею.
##
## Высота _bed — уровень, на котором сейчас стоит низ колеса. Под нагрузкой он стремится к глубине,
## где грязь держит вес; при качении свежая грязь впереди его поднимает, поэтому быстро едущая
## машина тонет меньше. Буксование размешивает грязь и выгребает её из-под колеса.
func _mud_contact(i: int, c: Contact, xf: Transform3D, dt: float) -> Contact:
	sink[i] = 0.0
	var radius := _radius(i)
	if mud == null:
		return c
	var hub := xf * (_hub[i] + Vector3.UP * travel[i])
	if not mud.contains(hub):
		_bed[i] = NAN
		return c
	var fwd3 := xf.basis * Basis(Vector3.UP, -_steer_angle[i]) * Vector3.FORWARD
	var fwd := Vector2(fwd3.x, fwd3.z).normalized()
	var v := linear_velocity + angular_velocity.cross(hub - global_transform * center_of_mass)
	var v_long := v.x * fwd.x + v.z * fwd.y
	var v_side := -v.x * fwd.y + v.z * fwd.x
	var dir := _heading(v_long, omega[i])
	var here := mud.surface(hub.x, hub.z)
	var ahead := mud.surface(hub.x + fwd.x * dir * 0.42, hub.z + fwd.y * dir * 0.42)
	var rest := mud.rest(hub.x, hub.z)
	var hard := mud.bottom(hub.x, hub.z)
	var wet := mud.churn(hub.x, hub.z)
	var spin := omega[i] * radius - v_long
	var free_bottom := (xf * (_hub[i] + Vector3.DOWN * travel_droop[i >> 1])).y - radius

	var bed := _bed[i]
	if is_nan(bed) or free_bottom > here:
		bed = here
	if on_ground[i]:
		var target := maxf(rest - mud.sink_depth(load_n[i], wet, rest - hard), hard)
		bed += (ahead - bed) * minf(absf(v_long) / 0.8 * dt, 1.0)
		if bed > target:
			bed += (target - bed) * (1.0 - exp(-dt / 0.12))
		bed -= maxf(absf(spin) - 0.6, 0.0) * 0.022 * dt
	bed = maxf(bed, hard)
	_bed[i] = bed

	# Ход подвески, при котором низ колеса стоит на bed
	var base := xf * _hub[i]
	var t := (bed + radius - base.y) / maxf(xf.basis.y.y, 0.4)
	if t < -travel_droop[i >> 1]:
		return c
	if c == null or t > c.load - 0.02:
		var firm := c != null and c.load > t - 0.02  # колесо достало до дна
		var m := Contact.new()
		m.load = maxf(t, c.load) if firm else t
		m.point = Vector3(hub.x, bed, hub.z)
		m.normal = c.normal if firm else Vector3.UP
		m.grip = lerpf(mud.grip, mud.grip_churned, wet)
		if firm:
			m.grip = maxf(m.grip, c.grip * (1.0 - 0.25 * wet))
		m.rolling = 0.05
		m.soft = 2.0
		c = m
	c.wall_long = clampf(ahead - bed, 0.0, radius)
	c.push = mud.push_resistance(hub.x + fwd.x * dir * 0.42, hub.z + fwd.y * dir * 0.42)
	var away := 0.3 * (1.0 if v_side >= 0.0 else -1.0)
	c.wall_side = clampf(mud.surface(hub.x - fwd.y * away, hub.z + fwd.x * away) - bed, 0.0, radius)
	sink[i] = maxf(rest - bed, 0.0)
	if on_ground[i] and (here > bed + 0.002 or absf(spin) > 0.6 or absf(v_long) > 0.05):
		var stir := (absf(v_long) * 0.10 + maxf(absf(spin) - 0.4, 0.0) * 0.35) * dt
		mud.press_wheel(Vector3(hub.x, bed, hub.z), fwd, bed, radius, 0.12, stir)
	return c


## Куда едем: по скорости, а если стоим — куда крутятся колёса.
func _heading(v: float, spin: float) -> float:
	var s := v if absf(v) > 0.05 else spin
	return 1.0 if s >= 0.0 else -1.0


## Колесо толкает грязь перед собой и упирается боком в стенку колеи.
func _solve_mud_drag(contacts: Array, dt: float) -> void:
	if mud == null:
		return
	for i in 4:
		var c: Contact = contacts[i]
		if c == null or is_nan(_bed[i]):
			continue
		var f_long := c.push * 0.24 * c.wall_long ** 2 * (1.0 + 0.2 * absf(c.v_long))
		var f_side := mud.resistance * 0.7 * c.wall_side ** 2 * (1.0 + 0.2 * absf(c.v_lat))
		var at := c.point + Vector3.UP * 0.1 - global_position
		apply_force(-c.forward * _resist(f_long, c.v_long, mass * 0.25, dt)
			- c.side * _resist(f_side, c.v_lat, mass * 0.25, dt), at)
	mud.relax_around(global_position)


## Сила сопротивления, которая тормозит, но никогда не разгоняет в обратную сторону.
func _resist(force: float, v: float, m: float, dt: float) -> float:
	return signf(v) * minf(force, absf(v) * m / dt * 0.3)


## Мосты: ложатся на гребень между колеями и бьются о твёрдое. Так машина «садится на мосты».
func _solve_axles(dt: float) -> void:
	var xf := frame()
	var com := global_transform * center_of_mass
	var space := get_world_3d().direct_space_state
	for a in 2:
		axle_load[a] = 0.0
		var l := a * 2
		var axle_v := (_hub_v[l] + _hub_v[l + 1]) * 0.5
		var mid := (travel[l] + travel[l + 1]) * 0.5
		var low := Vector3(0.0, _hub[l].y - wheel_radius + axle_clearance + mid, _hub[l].z)

		# Твёрдая земля под редуктором
		var p := xf * low
		_ray.from = xf * (low + Vector3.UP * 0.3)
		_ray.to = p
		var hit := space.intersect_ray(_ray)
		if not hit.is_empty():
			var v := linear_velocity + angular_velocity.cross(hit.position - com)
			var n: Vector3 = hit.normal
			var f := clampf(axle_stiffness * p.distance_to(hit.position) - axle_v * 7000.0, 0.0, 25000.0)
			var t := v - n * v.dot(n)
			# Без колеса балка не просто задевает кочку, а лежит на земле и пашет её
			var bare := not (has_wheel(l) and has_wheel(l + 1))
			var rub := f * (drum_scrape * _dig(t.length()) if bare else 0.45)
			var drag := t.normalized() * _resist(rub, t.length(), mass * 0.5, dt)
			apply_force(-drag, hit.position - global_position)
			axle_load[a] += f

		_axle_push[a] = axle_load[a]
		if mud == null or not mud.contains(p):
			continue
		var right := Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
		var v := linear_velocity + angular_velocity.cross(p - com)
		var flat := Vector3(v.x, 0.0, v.z)
		# Сопротивляется только та грязь, что впереди по ходу: назад по смятому гребню легче
		var ahead := Vector2(-xf.basis.z.x, -xf.basis.z.z).normalized() * 0.3 * _heading(speed, omega[RL] + omega[RR])
		var front_h := mud.surface(p.x + ahead.x, p.z + ahead.y)
		var push := mud.push_resistance(p.x + ahead.x, p.z + ahead.y)
		# Редуктор (узкий и низкий) и чулок моста (широкий, на 10 см выше)
		for part: Vector3 in [Vector3(0.18, 0.0, 0.34), Vector3(0.55, 0.1, 0.12)]:
			var y := p.y + part.y
			var h := clampf(mud.surface(p.x, p.z) - y, 0.0, 0.4)
			if h <= 0.0:
				continue
			var area := part.x * 2.0 * part.z
			var up := maxf(area * 215000.0 * h - axle_v * area * 25000.0, 0.0)
			var wall := clampf(front_h - y, 0.0, 0.4)
			var drag := push * part.x * 2.0 * wall * wall * (1.0 + 0.3 * flat.length()) + up * 0.25
			apply_force(-flat.normalized() * _resist(drag, flat.length(), mass * 0.5, dt), p - global_position)
			axle_load[a] += up
			_axle_push[a] += up
			mud.press_bar(p, right, part.x, y, (0.02 + flat.length() * 0.35) * dt)


# --- двигатель, мосты, шины -----------------------------------------------

func _solve_drive_and_tires(contacts: Array, dt: float) -> void:
	var h := dt / SUBSTEPS
	# На нейтрали привода нет, но мотор слушается педали
	var linked := gear == 0 or (_shift_timer <= 0.0 and not _clutch_out)
	var ratio := total_ratio(gear) if linked else 0.0
	var we := engine_rpm / RAD_TO_RPM
	var sum: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var gas := throttle if linked and engine_on else 0.0
	# Заглушенный мотор отсоединён от колёс
	if not engine_on:
		ratio = 0.0
	var idle := idle_rpm
	var rpm_cap := lerpf(1200.0, max_rpm + 900.0, gas ** 1.1)
	var clutch_from := 750.0 + 550.0 * gas  # с газом сцепление схватывает на более высоких оборотах
	var inertias := PackedFloat64Array([_inertia(FL), _inertia(FR), _inertia(RL), _inertia(RR)])
	var radii := PackedFloat64Array([_radius(FL), _radius(FR), _radius(RL), _radius(RR)])
	# Податливость: на сколько импульс на мосту раскручивает его колёса (x — левое, y — правое) и редуктор
	var give_f := _axle_give(inertias[FL], inertias[FR], four_wheel_drive)
	var give_r := _axle_give(inertias[RL], inertias[RR], true)
	var mean_f := (give_f.x + give_f.y) * 0.5
	var mean_r := (give_r.x + give_r.y) * 0.5
	# Какая доля импульса уходит на задний мост: на 4×4 мосты связаны жёстко, лёгкому достаётся меньше
	var to_rear := mean_f / (mean_f + mean_r) if four_wheel_drive else 1.0

	engine_power = 0.0
	clutch_power = 0.0
	for _s in SUBSTEPS:
		# Шины
		for i in 4:
			var c: Contact = contacts[i]
			if c == null:
				_deflection[i] = Vector2.ZERO
				slip[i] = 0.0
				continue
			var f := _tire_force(i, c, radii[i], h)
			sum[i] += f
			omega[i] -= f.x * radii[i] / inertias[i] * h
			_brake_wheel(i, c.rolling * c.load * radii[i], inertias[i], h)

		# Двигатель
		var rpm := we * RAD_TO_RPM
		# На низких оборотах мотор тянет почти в полную силу уже на половине газа,
		# зато выше оборотов, заданных педалью, не раскручивается: можно ехать внатяг
		var fill := (1.0 - (1.0 - gas) ** 2.5) * clampf((rpm_cap - rpm) / 900.0, 0.0, 1.0)
		var pull := engine_torque(rpm) * fill
		engine_power += pull * we / SUBSTEPS
		var te := pull * drive_efficiency - (12.0 + rpm * 0.009) * (1.0 - gas)
		if not engine_on:
			te = -25.0
		elif rpm < idle:
			te += (idle - rpm) * 0.8
		we = maxf(we + te / engine_inertia * h, 30.0 if engine_on else 0.0)

		# Сцепление: импульс выравнивает обороты, но не больше, чем диск может передать
		if ratio != 0.0:
			var shaft := (omega[RL] + omega[RR]) * 0.5
			if four_wheel_drive:
				shaft = shaft * to_rear + (omega[FL] + omega[FR]) * 0.5 * (1.0 - to_rear)
			var grab := clampf((we * RAD_TO_RPM - clutch_from) / 750.0, 0.0, 1.0) * clutch_torque * clutch_grip * h
			var inv := 1.0 / engine_inertia + ratio * ratio * mean_r * to_rear
			var gap := we - shaft * ratio
			var j := clampf(gap / inv, -grab, grab)
			clutch_power += j * (gap - j * inv * 0.5) / dt  # пробуксовка за подшаг в среднем: от gap до gap - j * inv
			we -= j / engine_inertia
			_push_axle(RL, give_r, j * ratio * to_rear)
			if four_wheel_drive:
				_push_axle(FL, give_f, j * ratio * (1.0 - to_rear))

		# Дифференциалы: открытый почти не выравнивает колёса, блокированный — жёстко
		_couple_axle(RL, RR, inertias, h, true)
		_couple_axle(FL, FR, inertias, h, four_wheel_drive)
		if four_wheel_drive:  # межосевого дифференциала у УАЗа нет: мосты связаны жёстко
			var d := (omega[RL] + omega[RR] - omega[FL] - omega[FR]) * 0.5
			var j := d / (mean_f + mean_r)
			_push_axle(RL, give_r, -j)
			_push_axle(FL, give_f, j)

		for i in 4:
			var tb := brake * (brake_torque_front if i < 2 else brake_torque_rear)
			if i >= 2:
				tb += handbrake * handbrake_torque
			_brake_wheel(i, tb, inertias[i], h)

	engine_rpm = we * RAD_TO_RPM
	_axle_side[0] = 0.0
	_axle_side[1] = 0.0
	for i in 4:
		var c: Contact = contacts[i]
		slip_speed[i] = 0.0 if c == null else omega[i] * radii[i] - c.v_long
		if c != null:
			var f: Vector2 = sum[i] / SUBSTEPS
			var at := c.point - global_position
			apply_force(c.forward * f.x, at)
			apply_force(c.side * f.y, at + global_basis.y * roll_center)
			_axle_side[i >> 1] += f.y
			_grip_now = lerpf(_grip_now, c.grip, 0.05)


## Шина как щётка: пятно контакта растягивается, пока не сорвётся.
## Благодаря накоплению деформации машина честно стоит на склоне и не ползёт.
func _tire_force(i: int, c: Contact, radius: float, h: float) -> Vector2:
	var surface_speed := omega[i] * radius
	var slide := Vector2(surface_speed - c.v_long, -c.v_lat)
	var peak := Vector2(slip_peak_long, slip_peak_lat) * relaxation * c.soft
	var d := _deflection[i]
	d = (d + slide * h) / (1.0 + absf(surface_speed) / relaxation * h)
	var norm := (d / peak).length()
	if norm > 5.0:
		d *= 5.0 / norm
		norm = 5.0
	_deflection[i] = d
	slip[i] = norm
	var mu := c.grip * tire_grip * clampf(1.0 - (c.load - 6300.0) * 0.000012, 0.8, 1.06)
	var limit := mu * c.load
	# Кривая: рост до пика при norm = 1, затем спад до ~80 %
	var k := sin(1.45 * atan(1.9 * norm)) / norm if norm > 0.001 else 1.45 * 1.9
	var f := (d / peak) * k * limit
	f += slide * 2500.0 * clampf(1.0 - norm, 0.0, 1.0)  # вязкость резины гасит дрожь
	return f.limit_length(limit)


func _brake_wheel(i: int, torque: float, inertia_i: float, h: float) -> void:
	omega[i] = move_toward(omega[i], 0.0, torque / inertia_i * h)


## Прибавка оборотов левого и правого колеса от единичного импульса на редукторе. Открытый дифференциал
## делит момент поровну, и лёгкая ступица раскручивается сильнее; блокированный крутит оба как одно целое.
func _axle_give(left: float, right: float, driven: bool) -> Vector2:
	if diff_lock and driven:
		return Vector2.ONE / (left + right)
	return Vector2(0.5 / left, 0.5 / right)


func _push_axle(l: int, give: Vector2, impulse: float) -> void:
	omega[l] += give.x * impulse
	omega[l + 1] += give.y * impulse


## Выравнивает обороты колёс моста. Момент импульса сохраняется: лёгкое подстраивается под тяжёлое.
func _couple_axle(a: int, b: int, inertias: PackedFloat64Array, h: float, driven: bool) -> void:
	var d := omega[a] - omega[b]
	if not (diff_lock and driven):
		var m := open_diff_friction * h * (1.0 / inertias[a] + 1.0 / inertias[b]) if driven else 0.0
		d = clampf(d, -m, m)
	var share := inertias[b] / (inertias[a] + inertias[b])
	omega[a] -= d * share
	omega[b] += d * (1.0 - share)


# --- картинка -------------------------------------------------------------

## Ставит колёса, мосты и рессоры по travel, omega и повороту руля. Работает у всех.
func _update_visuals(dt: float) -> void:
	for axle in 2:
		var l := axle * 2
		var r := l + 1
		var half := _hub[r].x
		var mid := (travel[l] + travel[r]) * 0.5
		var tilt := (travel[r] - travel[l]) / (2.0 * half)
		var roll := Basis(Vector3.BACK, atan(tilt))
		var rest: Transform3D = _rest[_axles[axle]]
		_axles[axle].transform = Transform3D(roll * rest.basis, rest.origin + Vector3.UP * mid)
		for i in [l, r]:
			_spin[i] = fposmod(_spin[i] + omega[i] * dt, TAU)
			var lift := Vector3.UP * travel[i]
			var turn := roll * Basis(Vector3.UP, -_steer_angle[i])
			rest = _rest[wheels[i]]
			wheels[i].transform = Transform3D(turn * Basis(Vector3.RIGHT, -_spin[i]) * rest.basis, rest.origin + lift)
			if axle == 0:
				rest = _rest[_hubs[i]]
				_hubs[i].transform = Transform3D(turn * rest.basis, rest.origin + lift)
		for n: MeshInstance3D in _springs[axle]:
			var height: float = _reach[n]
			n.scale.y = maxf((height - mid - tilt * n.position.x) / height, 0.08)
	var front := (travel[FL] + travel[FR]) * 0.5
	var rear := (travel[RL] + travel[RR]) * 0.5
	_arm.rotation.x = asin(clampf(front / 0.8, -0.5, 0.5))
	# Кардан качается вокруг раздатки так, чтобы дальний конец шёл за мостом
	_prop_front.rotation.x = asin(clampf(front / _reach[_prop_front], -0.5, 0.5))
	_prop_rear.rotation.x = -asin(clampf(rear / _reach[_prop_rear], -0.5, 0.5))
