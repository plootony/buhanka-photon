class_name Mannequin
extends Node3D
## Манекен персонажа. Позы считаются кодом (IK рук и ног), готовых анимаций пока нет.
## Вперёд — -Z. Стоя начало координат между ступнями, сидя — на подушке сиденья.

enum Pose { STAND, CROUCH, SIT, DRIVE }

## Руль в координатах сиденья водителя: центр, «верх» плоскости, радиус и толщина обода, его глубина под осью.
const WHEEL_CENTER := Vector3(0.011, 0.324, -0.364)
const WHEEL_UP := Vector3(0.0, 0.594, -0.805)
const RIM := 0.2012
const RIM_THICK := 0.016
const RIM_DEEP := -0.012
const GRIP_AT := 26.0 ## Хват «без десяти два», °
const TURN_MAX := 1.05 ## Дальше руки не идут: обод скользит в ладонях, рад
const PALM_AT := 32.0 ## С какой стороны обода ладонь: 0 — снаружи, 90 — от водителя, °
const TILT := Vector2(-16.0, 28.0) ## Наклон кисти вдоль обода, °
const ELBOW := Vector3(0.27, 0.30, -0.12) ## Примерное место локтя: отсюда идёт кисть
const STILL := 0.002 ## Меньшие повороты не видны, кости не пересчитываем, рад
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Pinky"]
const DRESSED := preload("res://player/model/mannequin.res") ## Тело в одежде, собирает player/build/dress.gd

@onready var skel: Skeleton3D = $Model.find_children("*", "Skeleton3D")[0]
@onready var _body: MeshInstance3D = $Model.find_children("*", "MeshInstance3D")[0]

var pose := Pose.STAND
var look_yaw := 0.0     ## поворот головы относительно тела
var look_pitch := 0.0
var wheel_angle := 0.0  ## поворот руля, за ним идут руки водителя

var headless := false:  ## смотрим его глазами: голова и корпус не рисуются
	set(v):
		headless = v
		_skin.set_shader_parameter(&"headless", v)
var _skin := ShaderMaterial.new()

var _to_skel := Transform3D.IDENTITY
var _posed := {pose = -1, headless = false, turns = Vector3.ZERO} ## Для чего посчитаны кости
var _grips := {} ## Наклон кисти, ° -> посчитанный хват


func _ready() -> void:
	# Модель смотрит в +Z, персонаж в игре — в -Z.
	($Model as Node3D).rotation.y = PI
	_body.mesh = DRESSED
	_skin.shader = preload("res://player/person.gdshader")
	_body.material_override = _skin


## В машине манекен — часть машины: её отражения его не снимают, а свет кабины освещает.
func in_car(on: bool) -> void:
	_body.layers = CarShine.LAYER if on else 1


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var turns := Vector3(look_yaw, look_pitch, wheel_angle if pose == Pose.DRIVE else 0.0)
	if pose == _posed.pose and headless == _posed.headless and turns.distance_squared_to(_posed.turns) < STILL * STILL:
		return
	_posed = {pose = pose, headless = headless, turns = turns}
	_solve()


func _solve() -> void:
	_to_skel = (global_transform.affine_inverse() * skel.global_transform).affine_inverse()
	skel.reset_bone_poses()
	var hips := Vector3(0, 1.0, 0)
	var lean := 0.0  # наклон корпуса: плюс — вперёд
	var foot_y := 0.1
	var foot_z := 0.0
	var foot_x := 0.12
	var hand := Vector3(0.24, 0.88, -0.05)
	match pose:
		Pose.CROUCH:
			hips = Vector3(0, 0.5, 0.14)
			lean = 0.85
			hand = Vector3(0.2, 0.42, -0.36)
		Pose.SIT, Pose.DRIVE:
			hips = Vector3(0, 0.08, 0.12 if pose == Pose.SIT else 0.06)
			lean = -0.2 if pose == Pose.SIT else 0.12 # к рулю тянется, иначе руки не достают
			foot_y = -0.26
			foot_z = -0.5 if pose == Pose.SIT else -0.6
			hand = Vector3(0.15, 0.2, -0.24)
	# Корпус целиком поворачиваем от таза, шею потом выпрямляем.
	var body := Basis(Vector3.RIGHT, -lean)
	_set_bone("Hips", body, hips)
	for side in ["Left", "Right"]:
		var s := -1.0 if side == "Left" else 1.0
		_limb(side + "UpLeg", side + "Leg", side + "Foot", Vector3(foot_x * s, foot_y, foot_z), Vector3(0.15 * s, 0.4, -1))
		_set_bone(side + "Foot", Basis.IDENTITY)
		var h := Vector3(hand.x * s, hand.y, hand.z)
		if pose == Pose.DRIVE:
			_hold(side, s)
			continue
		_limb(side + "Arm", side + "ForeArm", side + "Hand", h, Vector3(0.6 * s, -1, 0.3))
	if headless:
		skel.set_bone_pose_scale(skel.find_bone("Neck"), Vector3.ONE * 0.001)
		return
	_set_bone("Head", Basis(Vector3.UP, clampf(look_yaw, -1.3, 1.3)) * Basis(Vector3.RIGHT, clampf(look_pitch, -0.7, 0.7)))


## Рука на ободе: ладонь снаружи и от водителя, пальцы уходят за обод и возвращаются изнутри, большой лежит поверх.
## Вся кисть считается от настоящей толщины обода и едет вместе с ним.
func _hold(side: String, s: float) -> void:
	var a := clampf(wheel_angle, -TURN_MAX, TURN_MAX) * s + deg_to_rad(GRIP_AT)
	var out := Vector3.RIGHT * s * cos(a) + WHEEL_UP * sin(a)
	var along := WHEEL_UP * cos(a) - Vector3.RIGHT * s * sin(a)
	var up := Vector3.RIGHT.cross(WHEEL_UP)
	var rim := Basis(out, along, up) # для левой руки зеркальный: хват посчитан один раз для правой
	var centre := WHEEL_CENTER + out * RIM + up * RIM_DEEP
	# Кисть продолжает предплечье, насколько пускает запястье
	var from_elbow := centre - Vector3(ELBOW.x * s, ELBOW.y, ELBOW.z)
	var away := Vector3(sin(deg_to_rad(PALM_AT)), 0.0, -cos(deg_to_rad(PALM_AT)))
	var tilt := clampf(rad_to_deg(atan2(from_elbow.dot(along), maxf(from_elbow.dot(rim * away), 0.02))), TILT.x, TILT.y)
	var low := floorf(tilt / 4.0) * 4.0
	var g := _grip(low)
	var g2 := _grip(low + 4.0)
	var t := (tilt - low) / 4.0
	var fingers := (rim * (g.fingers as Vector3).lerp(g2.fingers, t)).normalized()
	var palm := (rim * (g.palm as Vector3)).normalized()
	_limb(side + "Arm", side + "ForeArm", side + "Hand", centre + rim * (g.wrist as Vector3).lerp(g2.wrist, t), Vector3(0.75 * s, -1, 0.25))
	var hand := Basis(fingers, palm, fingers.cross(palm)) * _hand_rest(s).transposed()
	_roll(side + "ForeArm", side + "Hand", hand * Vector3.DOWN)
	_set_bone(side + "Hand", hand)
	for f in 4:
		for k in 3:
			_bend("%sHand%s%d" % [side, FINGERS[f], k + 1], Basis(Vector3.BACK, -s * lerpf(g.curl[f][k], g2.curl[f][k], t)))
	for k in 3:
		_point("%sHandThumb%d" % [side, k + 1], "%sHandThumb%d" % [side, k + 2], rim * (g.thumb[k] as Vector3).lerp(g2.thumb[k], t))


func _hand_rest(s: float) -> Basis:
	return Basis(Vector3.RIGHT * s, Vector3.DOWN, (Vector3.RIGHT * s).cross(Vector3.DOWN))


## Хват правой руки при данном наклоне кисти. Оси: x — от центра руля, y — вдоль обода, z — к водителю; ноль — середина обода.
func _grip(tilt: float) -> Dictionary:
	if _grips.has(tilt):
		return _grips[tilt]
	var at := deg_to_rad(PALM_AT)
	var palm := -Vector3(cos(at), 0.0, sin(at))
	var fingers := Vector3(sin(at), 0.0, -cos(at)) * cos(deg_to_rad(tilt)) + Vector3.UP * sin(deg_to_rad(tilt))
	var hand := Basis(fingers, palm, fingers.cross(palm))
	var root := skel.get_bone_global_rest(skel.find_bone("RightHand")).origin
	var r := _to_skel.basis.orthonormalized().inverse()
	var local := func(bone: String) -> Vector3: # место сустава в осях кисти
		return _hand_rest(1.0).transposed() * (r * (skel.get_bone_global_rest(skel.find_bone(bone)).origin - root))
	# Обод лежит у основания пальцев
	var wrist := -palm * (RIM_THICK + 0.013) - hand * (local.call("RightHandMiddle1") as Vector3) + fingers * 0.004
	var curl := []
	for f in 4:
		var j: Array[Vector3] = []
		for k in 4:
			j.append(local.call("RightHand%s%d" % [FINGERS[f], k + 1]))
		var p := wrist + hand * j[0]
		var sum := 0.0
		var bends := []
		for k in 3:
			var bone := j[k + 1] - j[k]
			var gap := RIM_THICK + [0.0095, 0.0085, 0.0075][k] as float
			var most := sum + deg_to_rad([88.0, 100.0, 62.0][k])
			var start := sum
			while sum < most: # гнём, пока фаланга не ляжет на обод
				var next := hand * bone.rotated(Vector3.BACK, sum + 0.03)
				if minf(_to_rim(p + next * 0.55), _to_rim(p + next) + 0.003) < gap:
					break
				sum += 0.03
			bends.append(sum - start)
			p += hand * bone.rotated(Vector3.BACK, sum)
		curl.append(bends)
	# Большой: через ближнюю к водителю сторону обода, кончик свешен внутрь
	var t: Array[Vector3] = []
	for k in 4:
		t.append(wrist + hand * (local.call("RightHandThumb%d" % (k + 1)) as Vector3))
	var over := func(angle: float, shift: float, gap: float) -> Vector3:
		return Vector3(cos(deg_to_rad(angle)) * (RIM_THICK + gap), shift, sin(deg_to_rad(angle)) * (RIM_THICK + gap))
	var l1 := t[0].distance_to(t[1])
	var l2 := t[1].distance_to(t[2])
	var goal: Vector3 = over.call(84.0, t[0].y + 0.050, 0.012)
	var dir := goal - t[0]
	var d := clampf(dir.length(), absf(l1 - l2) + 0.004, (l1 + l2) * 0.985)
	dir = dir.normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var side := Vector3(0.6, 0.0, 0.8)
	side = (side - dir * side.dot(dir)).normalized()
	var knee := t[0] + dir * x + side * sqrt(maxf(l1 * l1 - x * x, 0.0))
	var last := t[0] + dir * d
	var tip: Vector3 = over.call(112.0, last.y + 0.024, 0.009)
	var g := {fingers = fingers, palm = palm, wrist = wrist, curl = curl,
		thumb = [(knee - t[0]).normalized(), (last - knee).normalized(), (tip - last).normalized()]}
	_grips[tilt] = g
	return g


## Расстояние до середины обода (оси хвата).
func _to_rim(p: Vector3) -> float:
	return Vector2(Vector2(p.x + RIM, p.y).length() - RIM, p.z).length()


## Довернуть предплечье вслед за кистью, чтобы запястье не скручивалось жгутом. down — куда смотрит ладонь.
func _roll(bone: String, next: String, down: Vector3) -> void:
	var i := skel.find_bone(bone)
	var g := skel.get_bone_global_pose(i)
	var axis := (skel.get_bone_global_pose(skel.find_bone(next)).origin - g.origin).normalized()
	var now := g.basis.orthonormalized() * skel.get_bone_global_rest(i).basis.orthonormalized().inverse() * (_to_skel.basis.orthonormalized() * Vector3.DOWN)
	var want := _to_skel.basis.orthonormalized() * down
	var angle := (now - axis * now.dot(axis)).signed_angle_to(want - axis * want.dot(axis), axis)
	skel.set_bone_global_pose(i, Transform3D(Basis(axis, angle * 0.7) * g.basis, g.origin))


## Направить кость на dir (оси манекена) кратчайшим поворотом от нынешнего положения.
func _point(bone: String, next: String, dir: Vector3) -> void:
	var i := skel.find_bone(bone)
	var g := skel.get_bone_global_pose(i)
	var now := skel.get_bone_global_pose(skel.find_bone(next)).origin - g.origin
	var q := Quaternion(now.normalized(), (_to_skel.basis * dir).normalized())
	skel.set_bone_global_pose(i, Transform3D(Basis(q) * g.basis, g.origin))


## Согнуть сустав относительно позы покоя (Т-поза, ладони вниз); turn — в осях манекена.
func _bend(bone: String, turn: Basis) -> void:
	var i := skel.find_bone(bone)
	var r := _to_skel.basis.orthonormalized()
	var above := skel.get_bone_global_rest(skel.get_bone_parent(i)).basis
	skel.set_bone_pose_rotation(i, (above.inverse() * r * turn * r.inverse() * skel.get_bone_global_rest(i).basis).get_rotation_quaternion())


## Ставит мировую (в осях манекена) ориентацию кости: basis поверх позы покоя.
func _set_bone(bone: String, basis_: Basis, pos = null) -> void:
	var i := skel.find_bone(bone)
	var g := skel.get_bone_global_pose(i)
	var r := _to_skel.basis.orthonormalized()
	var origin: Vector3 = _to_skel * (pos as Vector3) if pos != null else g.origin
	skel.set_bone_global_pose(i, Transform3D(r * basis_ * r.inverse() * skel.get_bone_global_rest(i).basis, origin))


## Двухзвенная IK: конец второй кости приходит в target, сустав смотрит в сторону pole.
func _limb(a: String, b: String, c: String, target: Vector3, pole: Vector3) -> void:
	var ia := skel.find_bone(a)
	var ib := skel.find_bone(b)
	var ic := skel.find_bone(c)
	var ra := skel.get_bone_global_rest(ia)
	var rb := skel.get_bone_global_rest(ib)
	var rc := skel.get_bone_global_rest(ic)
	var l1 := ra.origin.distance_to(rb.origin)
	var l2 := rb.origin.distance_to(rc.origin)
	var from := skel.get_bone_global_pose(ia).origin
	var to := _to_skel * target
	var dir := to - from
	var short := dir.length() - (l1 + l2) * 0.985
	if short > 0.0: # не достаёт — плечо подаётся следом
		from += dir.normalized() * minf(short, 0.09)
		skel.set_bone_global_pose(ia, Transform3D(skel.get_bone_global_pose(ia).basis, from))
		dir = to - from
	var d := clampf(dir.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.002)
	dir = dir.normalized()
	var p := _to_skel.basis * pole
	p = (p - dir * p.dot(dir)).normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var joint := from + dir * x + p * sqrt(maxf(l1 * l1 - x * x, 0.0))
	var end := from + dir * d
	_aim(ia, ra, rb.origin - ra.origin, joint - from)
	_aim(ib, rb, rc.origin - rb.origin, end - joint)


func _aim(i: int, rest: Transform3D, rest_dir: Vector3, dir: Vector3) -> void:
	var q := Quaternion(rest_dir.normalized(), dir.normalized())
	skel.set_bone_global_pose(i, Transform3D(Basis(q) * rest.basis, skel.get_bone_global_pose(i).origin))
