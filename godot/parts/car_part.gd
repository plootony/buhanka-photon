class_name CarPart
extends PickupItem
## Снятая с машины деталь (колесо, дверь, агрегат или кожух мотора). Носится, бросается и передаётся как любой предмет,
## а на пустое место машины ставится удержанием ЛКМ. Вид и коллизия зависят от net_part.

const WHEEL_MESH := preload("res://vehicle/model/wheel.res")
const DOOR_MESHES: Array[Mesh] = [
	preload("res://vehicle/model/door0.res"), preload("res://vehicle/model/door1.res"),
	preload("res://vehicle/model/door2.res"), preload("res://vehicle/model/door3.res"),
	preload("res://vehicle/model/door4.res"),
]

## По порядку Bukhanka.UNITS
const UNIT_MESHES: Array[Mesh] = [
	preload("res://vehicle/model/engine.res"), preload("res://vehicle/model/radiator.res"),
	preload("res://vehicle/model/battery.res"), preload("res://vehicle/model/belt.res"),
	preload("res://vehicle/model/fueltank.res"),
]

const COVER_MESH := preload("res://vehicle/model/hood.res")
const FAN_MESH := preload("res://vehicle/model/fan.res")

## Номер из Bukhanka.Part. Задаётся при спавне и больше не меняется.
var net_part := -1:
	set(v):
		if net_part == v:
			return
		net_part = v
		if is_node_ready():
			_build()


## Покрышка снятого колеса, тот же байт, что в Bukhanka.net_tires.
var net_tire := 0:
	set(v):
		if net_tire == v:
			return
		net_tire = v
		if is_node_ready():
			_build()

var _light_mesh: Mesh  ## по ней размеры, даже если показана полная модель


func _ready() -> void:
	super()
	_build()


func _build() -> void:
	if net_part < 0:
		return
	var wheel := Bukhanka.is_wheel(net_part)
	var unit := net_part - Bukhanka.Part.ENGINE if Bukhanka.is_unit(net_part) else -1
	var cover := net_part == Bukhanka.Part.COVER
	var mesh: Mesh = COVER_MESH if cover else WHEEL_MESH if wheel else UNIT_MESHES[unit] if unit >= 0 else DOOR_MESHES[net_part - Bukhanka.Part.DOOR_0]
	var tire := net_tire & 3 if wheel else 0
	var box := mesh.get_aabb()
	var center := box.get_center()
	display_name = "кожух мотора" if cover else ["колесо", "спущенное колесо", "диск без покрышки"][tire] if wheel else Bukhanka.UNITS[unit][0] if unit >= 0 else "дверь"
	mass = Bukhanka.COVER_MASS if cover else (20.0 if tire == UazBody.Tire.RIM else 37.0) if wheel else Bukhanka.UNITS[unit][2] if unit >= 0 else 25.0
	_light_mesh = mesh
	($Mesh as MeshInstance3D).mesh = Gfx.mesh(mesh)
	if wheel:
		TireLook.apply($Mesh, tire)
	if net_part == Bukhanka.Part.ENGINE:
		var fan := MeshInstance3D.new()  # на машине вентилятор крутится, поэтому он отдельной моделью
		fan.mesh = Gfx.mesh(FAN_MESH)
		fan.position = Vector3(0.0, 0.0975, 0.363)
		$Mesh.add_child(fan)
	var solid: Shape3D
	var turn := Basis.IDENTITY
	if wheel:
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.21 if tire == UazBody.Tire.RIM else 0.4
		cyl.height = 0.28
		solid = cyl
		turn = Basis(Vector3.BACK, PI / 2)  # ось колеса — X
	else:
		var b := BoxShape3D.new()
		b.size = box.size.max(Vector3.ONE * 0.12)
		solid = b
	for s: CollisionShape3D in [$Shape, $Use/Shape]:
		s.shape = solid
		s.transform = Transform3D(turn, center)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = center


## На какой высоте деталь стоит на полу салона.
func rest_height(bus: Bukhanka) -> float:
	return bus.FLOOR_Y - _light_mesh.get_aabb().position.y


## Большую деталь держим перед собой ниже взгляда, чтобы она не закрывала экран.
func held_transform(hand: Transform3D) -> Transform3D:
	var box := _light_mesh.get_aabb() if net_part >= 0 else AABB()
	var center := box.get_center()
	# Агрегат несём ниже и дальше, чем он больше; повёрнут боком, поэтому глубина — это box.size.x.
	var low := maxf(0.35, box.size.y / 2 + 0.12) if Bukhanka.is_cabin_part(net_part) else 0.35
	var far := maxf(0.45, box.size.x / 2 + 0.25) if Bukhanka.is_cabin_part(net_part) else 0.45
	var grip := hand * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.0, -low, -far))
	return grip * Transform3D(Basis.IDENTITY, -center)
