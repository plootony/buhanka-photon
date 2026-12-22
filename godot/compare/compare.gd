extends Node3D
## Сравнение старой (Sketchfab) и новой (по чертежу 220695) буханки. Только для просмотра, в игру не входит. Открыть: F6.
## Старая лёгкая — compare/old (в git), полная — compare/old_ultra (только на рабочем ПК; без неё и в ultra показывается лёгкая).
## Исходник старой удалён, пересобрать её нельзя: эти файлы — единственная копия.
## Камера: ПКМ зажата — обзор мышью, WASD — движение, Q/E — вниз/вверх, Shift — быстрее,
## колесо мыши — скорость, 1/2 — место водителя старой/новой, 0 — общий вид.

const OLD_LIGHT := "res://compare/old/"
const OLD_FULL := "res://compare/old_ultra/"
const EYE := 0.66  ## Высота глаз над сиденьем (player.gd: seated_head_height)

@onready var cam: Camera3D = $Camera
@onready var old_car: Node3D = $Old
@onready var new_car: RigidBody3D = $New/Bukhanka

var speed := 4.0
var _yaw := 0.0
var _pitch := 0.0
var _looking := false


func _ready() -> void:
	Gfx.setup_world(($WorldEnvironment as WorldEnvironment).environment, $Sun)
	if not Gfx.ultra:
		($Sun as DirectionalLight3D).shadow_enabled = true  # тени в сравнении нужны и в лёгкой графике
	new_car.freeze = true
	process_physics_priority = 100  # после машины: её физический кадр двигает подвеску
	# Старая: полные меши в ultra, агрегаты (из vehicle/model) — как в игре через Gfx.
	if Gfx.ultra:
		for mi: MeshInstance3D in old_car.find_children("*", "MeshInstance3D"):
			var p := mi.mesh.resource_path
			if p.begins_with(OLD_LIGHT) and ResourceLoader.exists(OLD_FULL + p.get_file()):
				mi.mesh = load(OLD_FULL + p.get_file())
	Gfx.upgrade(old_car)
	Gfx.light_cabin(old_car)
	overview()


## Общий вид спереди-сбоку на обе машины.
func overview() -> void:
	place(Vector3(2.2, 2.1, 9.0), Vector3(0, 0.9, -0.6))


## Место водителя: car — корень машины, seat — его Seat0 (смотрит назад по своей оси, вперёд машины — +Z).
func driver_view(car: Node3D, seat_local: Vector3) -> void:
	var eye := car.global_transform * (seat_local + Vector3(0, EYE, 0))
	var ahead := car.global_transform * (seat_local + Vector3(0, EYE - 0.25, 3.0))
	place(eye, ahead)


func place(from: Vector3, to: Vector3) -> void:
	cam.global_position = from
	cam.look_at(to, Vector3.UP)
	_yaw = cam.rotation.y
	_pitch = cam.rotation.x


func old_seat() -> Vector3:
	return ($Old/Seat0 as Node3D).position


func new_seat() -> Vector3:
	return (new_car.get_node("Seats/Seat0") as Node3D).position


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_looking = mb.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _looking else Input.MOUSE_MODE_VISIBLE
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			speed = minf(speed * 1.25, 60.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			speed = maxf(speed / 1.25, 0.2)
	elif event is InputEventMouseMotion and _looking:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * 0.003
		_pitch = clampf(_pitch - mm.relative.y * 0.003, -1.5, 1.5)
		cam.rotation = Vector3(_pitch, _yaw, 0)
	elif event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1: driver_view(old_car, old_seat())
			KEY_2: driver_view(new_car, new_seat())
			KEY_0: overview()


func _physics_process(_delta: float) -> void:
	# Физика заморожена, и подвеска сама в ноль не встанет: ставим ход как у пустой машины на ровном.
	new_car.travel = PackedFloat32Array([0, 0, 0, 0])


func _process(delta: float) -> void:
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): dir.z -= 1
	if Input.is_key_pressed(KEY_S): dir.z += 1
	if Input.is_key_pressed(KEY_A): dir.x -= 1
	if Input.is_key_pressed(KEY_D): dir.x += 1
	var up := 0.0
	if Input.is_key_pressed(KEY_E): up += 1
	if Input.is_key_pressed(KEY_Q): up -= 1
	if dir == Vector3.ZERO and up == 0.0:
		return
	var v := speed * (4.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0) * delta
	cam.global_position += cam.global_basis * dir.normalized() * v + Vector3.UP * up * v
