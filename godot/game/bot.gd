class_name DriveTestBot
extends Node
## Автотест езды. Первый игрок (мастер) сам едет по просеке на полигон и водит там кругами: дорога, котлован с грязью,
## змейка с бочками и снова дорога. Чётные круги идут через глубокую грязь. Остальные едут пассажирами:
## 25 с сидят, 12 с стоят в салоне; четвёртый игрок сидит впереди и не встаёт. Каждый кадр меряем, где пассажиры относительно машины.
## Машину, лежащую на боку дольше 2 с или застрявшую дольше 10 с, ставим на колёса.
## N — сменить камеру: погоня, салон, глаза игрока (там работают и его V, B).

const SIT_TIME := 25.0
const STAND_TIME := 12.0
## Границы салона и кабины в координатах машины: вышел за них — «выпал».
const CABIN := AABB(Vector3(-1.0, 0.7, -2.35), Vector3(2.0, 1.4, 4.2))

var player: NetPlayer
var bus: Bukhanka
var max_seat_error := 0.0
var max_g := 0.0
var max_tilt := 0.0
var max_speed := 0.0
var fell_out := 0
var frames := 0

var _cam := Camera3D.new()
var _label := Label.new()
var _robot := RobotDriver.new()
var _view := 0
var _time := 0.0
var _phase := 0.0
var _last_vel := Vector3.ZERO
var _stuck := 0.0
var _upside := 0.0
var moving_frames := 0
var max_stand_jump := 0.0
var rollovers := 0
var _last_local := {}
var _ref_hips := {}


func _ready() -> void:
	process_priority = 1000  # меряем после того, как все встали на места
	add_child(_cam)
	_cam.top_level = true
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_cam.far = 300.0
	_label.position = Vector2(16, 16)
	get_tree().get_first_node_in_group(&"hud").add_child(_label)
	RenderingServer.frame_post_draw.connect(_measure)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(Net.local_player):
		player = null
		return
	player = Net.local_player
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	if player == null or bus == null:
		return
	_time += delta
	var acc := (bus.linear_velocity - _last_vel) / delta
	_last_vel = bus.linear_velocity
	if _time > 4.0:
		max_g = maxf(max_g, acc.length() / 9.8)
		max_speed = maxf(max_speed, bus.linear_velocity.length() * 3.6)
		max_tilt = maxf(max_tilt, rad_to_deg(bus.global_basis.y.angle_to(Vector3.UP)))
	if _time < 2.0:
		return
	if Net.is_master():
		_drive(delta)
	else:
		_ride(delta)


func _drive(delta: float) -> void:
	if player.net_seat != 0 or not bus.sync.has_authority():
		bus.override_input = null
		if player.net_seat != 0 and player._pending_bus == null:
			player.request_seat(bus, 0)
		return
	if not bus.engine_on:
		bus.request_engine(true)
	if _time < 6.0:  # ждём, пока пассажиры сядут
		return
	var lane := 58.5 if _lap % 2 == 0 else 66.0
	# От бетонки полигона. Круг начинается у съезда с просеки, бетонку на север проезжаем в конце
	var points: Array[Vector2] = [Vector2(3, 74), Vector2(20, 78), Vector2(45, 78), Vector2(lane, 72), Vector2(lane, 62),
		Vector2(lane, 36), Vector2(lane, 8), Vector2(48, 12), Vector2(32, 17), Vector2(15.5, 10), Vector2(13, -2),
		Vector2(15, -14), Vector2(10, -28), Vector2(0, -20), Vector2(0, 20), Vector2(0, 60)]
	var f := bus.frame()
	var aim := points[_point] + Vector2(ProvingLanes.AT.x, ProvingLanes.AT.z)
	var ground := get_parent().get_node(^"Ground") as ForestGround
	var on_way := _lap == 0 and _point == 0 and f.origin.x < ForestGround.SPUR_TO.y
	if on_way:  # сперва по просеке: целимся в её ось впереди
		var ahead := maxf(f.origin.x + 7.0, ForestGround.SPUR_FROM.x)
		aim = Vector2(ahead, ground.spur.x_at(ahead))
	var local := f.affine_inverse() * Vector3(aim.x, f.origin.y, aim.y)
	if not on_way and Vector2(local.x, local.z).length() < 5.0:
		_point += 1
		if _point == points.size():
			_point = 0
			_lap += 1
	var angle := atan2(local.x, -local.z)
	var mud := bus.global_position.x > ProvingLanes.AT.x + 52.0 and bus.global_position.z > 6.0 and bus.global_position.z < 70.0
	var road := _point >= 14 and absf(angle) < 0.2
	var want := 3.5 if mud else 14.0 if road else 5.5
	# Перед котлованом водитель сбрасывает ход и включает всё, что есть; после — выключает.
	bus.four_wheel_drive = true
	if bus.low_range != mud and absf(bus.speed) < 3.0:
		bus.set_low_range(mud)
	bus.diff_lock = mud
	var speed := absf(bus.speed)
	_stuck = _stuck + delta if speed < 0.4 else 0.0
	_upside = _upside + delta if bus.global_basis.y.y < 0.4 else 0.0
	if _upside > 2.0 or _stuck > 10.0:
		rollovers += 1 if _upside > 2.0 else 0
		_upside = 0.0
		_stuck = 0.0
		bus.respawn()
	# Раз в 11 секунд резкий тормоз в пол, но не в грязи.
	var slam := fmod(_time, 11.0) > 10.0 and not mud
	var gas := clampf((want - speed) * 0.8, 0.0, 1.0)
	if mud:
		gas = minf(gas, 0.6)
	var brake := slam or speed > want + 1.5
	_robot.drive(bus, Vector3(-0.6 if brake and speed > 0.5 else 0.0 if slam else gas, clampf(angle * 2.0, -1.0, 1.0), 0.0), delta)


var _point := 0
var _lap := 0


func _ride(delta: float) -> void:
	var seat: int = [2, 3, 1][(Net.local_id() - 2) % 3]
	_phase += delta
	if _phase < SIT_TIME:
		if player.net_seat < 0 and player._pending_bus == null:
			player.request_seat(bus, seat)
	elif _phase < SIT_TIME + STAND_TIME:
		if player.net_seat >= 0 and not Bukhanka.CAB_SEAT_EXIT_DOOR.has(player.net_seat):  # с переднего места вышел бы наружу
			player.stand_up()
	else:
		_phase = 0.0


func _measure() -> void:
	if player == null or bus == null or _time < 5.0:
		return
	frames += 1
	var moving := bus.linear_velocity.length() > 2.0
	if moving:
		moving_frames += 1
	var lines := ["%s   %.0f км/ч" % ["Водитель" if player.net_seat == 0 else "Пассажир", bus.linear_velocity.length() * 3.6]]
	var to_body := (bus.seen() * (bus.get_node(^"BodyMesh") as Node3D).transform).affine_inverse()
	for p: NetPlayer in get_tree().get_nodes_in_group(&"players"):
		if p.net_vehicle != bus:
			continue
		# Берём таз реального скелета и сам кузов: то, что действительно на экране.
		var local := to_body * (p.visual.global_position)
		if not CABIN.has_point(local + Vector3.UP * 0.05):
			fell_out += 1
		if p.net_seat >= 0:
			# Таз самого скелета относительно нарисованного кузова: ловит и отставание на кадр.
			var sk := p.mannequin.skel
			var hips := to_body * ((sk.global_transform * sk.get_bone_global_pose(0)).origin)
			var key := "%s/%d" % [p.net_nickname, p.net_seat]
			if not p.mannequin.is_visible_in_tree():
				hips = _ref_hips.get(key, hips)  # из глаз своё тело скрыто и не считается
			elif not _ref_hips.has(key):
				_ref_hips[key] = hips
			_last_local.erase(p)
			var err := maxf(local.distance_to(bus.seat_local(p.net_seat).origin), hips.distance_to(_ref_hips.get(key, hips)))
			max_seat_error = maxf(max_seat_error, err)
			lines.append("%s: сидит, сдвиг %.1f мм" % [p.net_nickname, err * 1000.0])
		else:
			if _last_local.has(p):
				max_stand_jump = maxf(max_stand_jump, local.distance_to(_last_local[p]))
			_last_local[p] = local
			lines.append("%s: стоит в салоне %s" % [p.net_nickname, local.snapped(Vector3.ONE * 0.01)])
	lines.append("Макс. сдвиг с сиденья %.1f мм, стоя за кадр %.1f мм" % [max_seat_error * 1000.0, max_stand_jump * 1000.0])
	lines.append("Кадров вне салона: %d из %d (на ходу %d)" % [fell_out, frames, moving_frames])
	lines.append("Макс.: %.0f км/ч, перегрузка %.1f g, крен %.0f°, переворотов %d     N — камера" % [max_speed, max_g, max_tilt, rollovers])
	_label.text = "\n".join(lines)


func _process(delta: float) -> void:
	if player == null or bus == null:
		return
	player.outside_camera = _view != 2
	if _view == 2:
		return
	_cam.current = true
	var at := bus.seen()
	var back := at.basis.z.slide(Vector3.UP).normalized()
	if _view == 1:  # из-под потолка у задних дверей видно обоих
		_cam.global_position = at * Vector3(-0.55, 1.75, -2.1)
		_cam.look_at(at * Vector3(0.35, 1.3, 0.6), at.basis.y)
		return
	var want := at.origin + Vector3.UP * 2.6 - back * 6.5
	_cam.global_position = _cam.global_position.lerp(want, 1.0 - exp(-8.0 * delta)) if _cam.global_position.distance_to(want) < 15.0 else want
	_cam.look_at(at.origin + Vector3.UP * 1.3)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_N:
		_view = (_view + 1) % 3
