class_name Mannequin
extends Node3D
## Манекен персонажа. Позы считаются кодом (IK рук и ног), готовых анимаций пока нет.
## Вперёд — -Z. Стоя начало координат между ступнями, сидя — на подушке сиденья.

enum Pose { STAND, CROUCH, SIT, DRIVE }

## Руль в координатах сиденья водителя (центр, радиус хвата, «верх» плоскости руля).
const WHEEL_CENTER := Vector3(0.009, 0.334, -0.419)
const WHEEL_UP := Vector3(0.0, 0.594, -0.805)
const WHEEL_RADIUS := 0.2

@onready var skel: Skeleton3D = $Model.find_children("*", "Skeleton3D")[0]

var pose := Pose.STAND
var look_yaw := 0.0     ## поворот головы относительно тела
var look_pitch := 0.0
var wheel_angle := 0.0  ## поворот руля, за ним идут руки водителя

var _to_skel := Transform3D.IDENTITY


func _ready() -> void:
	# Модель смотрит в +Z, персонаж в игре — в -Z.
	($Model as Node3D).rotation.y = PI


func _process(_delta: float) -> void:
	if is_visible_in_tree():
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
			hips = Vector3(0, 0.08, 0.12)
			lean = -0.2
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
			var a := clampf(wheel_angle, -1.2, 1.2)
			var rim := (Vector3.RIGHT * cos(a) + WHEEL_UP * sin(a)) * WHEEL_RADIUS * s
			h = WHEEL_CENTER + rim + Vector3(0.02 * s, 0.0, 0.08)
		_limb(side + "Arm", side + "ForeArm", side + "Hand", h, Vector3(0.6 * s, -1, 0.3))
	_set_bone("Head", Basis(Vector3.UP, clampf(look_yaw, -1.3, 1.3)) * Basis(Vector3.RIGHT, clampf(look_pitch, -0.7, 0.7)))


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
