class_name CarPart
extends PickupItem
## Снятая с машины деталь (колесо, дверь, агрегат или кожух мотора). Носится, бросается и передаётся как любой предмет,
## а на пустое место машины ставится удержанием F. Вид и коллизия зависят от net_part.

const WHEEL_MESH := preload("res://vehicle/model/wheel.res")
const DOOR_MESHES: Array[Mesh] = [
	preload("res://vehicle/model/door0.res"), preload("res://vehicle/model/door1.res"),
	preload("res://vehicle/model/door2.res"), preload("res://vehicle/model/door3.res"),
	preload("res://vehicle/model/door4.res"),
]

## По порядку Bukhanka.UNIT_PARTS
const UNIT_MESHES: Array[Mesh] = [
	preload("res://vehicle/model/engine.res"), preload("res://vehicle/model/radiator.res"),
	preload("res://vehicle/model/battery.res"), preload("res://vehicle/model/belt.res"),
	preload("res://vehicle/model/fueltank.res"), preload("res://vehicle/model/clutch.res"),
]

const COVER_MESH := preload("res://vehicle/model/hood.res")
const FAN_MESH := preload("res://vehicle/model/fan.res")
const PLATE := preload("res://vehicle/plate.tscn")
const PLATE_AT := Transform3D(Vector3(-0.99985, 0, -0.017497), Vector3(0.0010652, 0.99815, -0.060868), Vector3(0.017465, -0.060878, -0.99799), Vector3(-0.4524, 0.14, 0.0038))

## Номер из Bukhanka.Part. Задаётся при спавне и больше не меняется.
var net_part := -1:
	set(v):
		if net_part == v:
			return
		net_part = v
		if is_node_ready():
			_build()


## Что деталь унесла с собой, байт: колесо — покрышку (из Bukhanka.net_tires), бак — топливо, двигатель — ресурс
## и следующим байтом масло (EngineState.pack_engine), аккумулятор — заряд, радиатор, ремень и диск сцепления — исправность.
## У агрегата 0 — мёртвый, new_state() — новый: созданному с нуля задайте.
var net_state := 0:
	set(v):
		if net_state == v:
			return
		net_state = v
		if is_node_ready():
			_build()

## Износ (число PartLook), уезжает с машины вместе с деталью. 0 — новая.
var net_look := 0:
	set(v):
		if net_look == v:
			return
		net_look = v
		if is_node_ready():
			_show_look()

var _light_mesh: Mesh  ## по ней размеры, даже если показана полная модель


func _ready() -> void:
	super()
	_build()


func _build() -> void:
	if net_part < 0:
		return
	var wheel := Bukhanka.is_wheel(net_part)
	var unit := Bukhanka.unit_index(net_part)
	var cover := net_part == Bukhanka.Part.COVER
	var mesh: Mesh = COVER_MESH if cover else WHEEL_MESH if wheel else UNIT_MESHES[unit] if unit >= 0 else DOOR_MESHES[net_part - Bukhanka.Part.DOOR_0]
	var tire := net_state & 3 if wheel else 0
	var box := mesh.get_aabb()
	var center := box.get_center()
	display_name = "кожух мотора" if cover else ["колесо", "спущенное колесо", "диск без покрышки"][tire] if wheel else Bukhanka.UNITS[unit][0] if unit >= 0 else "дверь"
	if net_part == Bukhanka.Part.RADIATOR and share() < EngineState.LEAK_BELOW:
		display_name = "пробитый радиатор"
	elif net_part == Bukhanka.Part.ENGINE and share() < EngineState.SMOKES:
		display_name = "изношенный двигатель" if share() > 0.0 else "заклинивший двигатель"
	elif net_part == Bukhanka.Part.BATTERY and share() < EngineState.CRANK_MIN:
		display_name = "севший аккумулятор"
	elif net_part == Bukhanka.Part.BELT and share() < 0.5:
		display_name = "изношенный ремень"
	elif net_part == Bukhanka.Part.CLUTCH and share() < EngineState.CLUTCH_WORN:
		display_name = "изношенный диск сцепления" if share() > 0.03 else "сгоревший диск сцепления"
	mass = Bukhanka.COVER_MASS if cover else (20.0 if tire == UazBody.Tire.RIM else 37.0) if wheel else Bukhanka.UNITS[unit][2] if unit >= 0 else 25.0
	_light_mesh = mesh
	($Mesh as MeshInstance3D).mesh = Gfx.mesh(mesh)
	if wheel:
		TireLook.apply($Mesh, tire)
	if net_part == Bukhanka.Part.ENGINE and not $Mesh.has_node(^"Fan"):
		var fan := MeshInstance3D.new()  # на машине вентилятор крутится, поэтому он отдельной моделью
		fan.name = &"Fan"
		fan.mesh = Gfx.mesh(FAN_MESH)
		fan.position = Vector3(0.0, 0.0975, 0.363)
		$Mesh.add_child(fan)
	if net_part == Bukhanka.Part.DOOR_3 and not $Mesh.has_node(^"Plate"):
		var plate := PLATE.instantiate() as MeshInstance3D  # номер привинчен к задней левой двери, место — как в bukhanka.tscn
		plate.transform = PLATE_AT
		$Mesh.add_child(plate)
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
	_show_look()


func pack() -> PackedByteArray:
	return var_to_bytes([net_part, net_state, net_look])


func unpack(state: PackedByteArray) -> void:
	var it: Array = bytes_to_var(state)
	net_part = it[0]
	net_state = it[1]
	net_look = it[2]


## Заряд, ресурс и топливо видны только в подсказке.
func look_key(state: PackedByteArray) -> Variant:
	var it: Array = bytes_to_var(state)
	return [it[0], it[1] & 3 if Bukhanka.is_wheel(it[0]) else 0, it[2]]


## После _build: до него меша ещё нет.
func _show_look() -> void:
	if net_part < 0:
		return
	PartLook.apply($Mesh, [net_look])
	if $Mesh.has_node(^"Fan"):
		PartLook.apply($Mesh/Fan, [net_look])


## net_state новой детали со склада.
static func new_state(part: int) -> int:
	return EngineState.NEW_ENGINE if part == Bukhanka.Part.ENGINE else 255


## Заряд, топливо, ресурс или исправность агрегата, 0..1 — младший байт net_state.
func share() -> float:
	return (net_state & 255) / 255.0


func get_actions(player: Node, it: Interactable) -> Array:
	var out := super(player, it)
	var wear := PartCare.note(net_look, Bukhanka.wear_text(net_part, share(), (net_state >> 8 & 255) / 255.0))
	if out and wear and not is_instance_valid(net_holder):
		out.append(ActionHold.note(wear, it))
	return out


## По лёгкой модели: рамка не зависит от качества графики.
func rest_box() -> AABB:
	return _light_mesh.get_aabb()


## Большую деталь держим перед собой ниже взгляда, чтобы она не закрывала экран.
func held_transform(hand: Transform3D) -> Transform3D:
	var box := _light_mesh.get_aabb() if net_part >= 0 else AABB()
	var center := box.get_center()
	# Агрегат несём ниже и дальше, чем он больше; повёрнут боком, поэтому глубина — это box.size.x.
	var low := maxf(0.35, box.size.y / 2 + 0.12) if Bukhanka.is_cabin_part(net_part) else 0.35
	var far := maxf(0.45, box.size.x / 2 + 0.25) if Bukhanka.is_cabin_part(net_part) else 0.45
	var turn := 0.4 if net_part == Bukhanka.Part.CLUTCH else PI / 2  # тонкий диск боком не разглядеть
	var grip := hand * Transform3D(Basis(Vector3.UP, turn), Vector3(0.0, -low, -far))
	return grip * Transform3D(Basis.IDENTITY, -center)
