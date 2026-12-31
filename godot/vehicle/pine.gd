class_name Pine
extends Node3D
## Ёлочка-ароматизатор на зеркале: качается от поворотов, газа и тормоза. Начало координат — узелок на зеркале.

const STRING := 0.075 ## Длина нитки, м
const HEIGHT := 0.105
const HALF := 0.036

var _car: Bukhanka
var _swing := Vector2.ZERO ## Наклон вбок и вперёд, рад
var _rate := Vector2.ZERO
var _was := Vector3.ZERO
var _push := Vector3.ZERO


func _ready() -> void:
	_car = get_parent()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON # качается в шаге физики
	var outline := PackedVector2Array([Vector2(0, 1.0), Vector2(0.38, 0.72), Vector2(0.20, 0.74), Vector2(0.62, 0.46), Vector2(0.32, 0.49), Vector2(1.0, 0.14),
		Vector2(0.17, 0.17), Vector2(0.17, 0.05), Vector2(0.40, 0.0)])
	for i in range(outline.size() - 1, 0, -1):
		outline.append(outline[i] * Vector2(-1, 1))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := Geometry2D.triangulate_polygon(outline)
	for face: float in [1.0, -1.0]:
		for k in tri.size():
			var p := outline[tri[k if face > 0.0 else tri.size() - 1 - k]]
			st.set_normal(Vector3(0, 0, -face))
			st.set_uv(Vector2(0.5 - p.x * 0.5 * face, 1.0 - p.y))
			st.add_vertex(Vector3(p.x * HALF, (p.y - 1.0) * HEIGHT - STRING, -0.001 * face))
	var tree := MeshInstance3D.new()
	tree.mesh = st.commit()
	tree.rotation.y = 0.12
	var m := StandardMaterial3D.new()
	m.albedo_texture = preload("res://vehicle/lights/pine.png")
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.85
	m.emission_enabled = true # ночью чуть видна, как на кадре
	m.emission = Color(0.010, 0.012, 0.010)
	m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
	tree.material_override = m
	add_child(tree)
	var line := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0007
	c.bottom_radius = 0.0007
	c.height = STRING + 0.01
	c.radial_segments = 5
	line.mesh = c
	line.position.y = -STRING * 0.5
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.06, 0.055)
	line.material_override = dark
	add_child(line)


func _physics_process(delta: float) -> void:
	var v := _car.linear_velocity
	var a := _car.global_basis.inverse() * ((v - _was) / delta).limit_length(12.0)
	_was = v
	_push = _push.lerp(a, 1.0 - exp(-12.0 * delta))
	var pull := Vector2(_push.x, -_push.z) * 5.0
	_rate += (pull - _swing * 60.0 - _rate * 1.6) * delta
	_swing = (_swing + _rate * delta).limit_length(0.7)
	rotation = Vector3(_swing.y, 0, -_swing.x)
