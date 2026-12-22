class_name TireLook
extends RefCounted
## Вид колеса по состоянию покрышки: целое, спущенное (сплющено у земли) или голый диск.

const RIM_CUT := 0.217 ## Радиус, по которому покрышка отделяется от диска, м

static var _barrel: Mesh


## Поставить вид. overlay — слой грязи поверх колеса, если он есть.
static func apply(wheel: MeshInstance3D, state: int, overlay: ShaderMaterial = null) -> void:
	var rim := state == UazBody.Tire.RIM
	if state == UazBody.Tire.OK or state == UazBody.Tire.NONE:
		wheel.material_override = null
	else:
		if not wheel.material_override is ShaderMaterial:
			wheel.material_override = _material(wheel.mesh.surface_get_material(0) as BaseMaterial3D)
	for m: ShaderMaterial in [wheel.material_override as ShaderMaterial, overlay]:
		if m:
			m.set_shader_parameter(&"cut", RIM_CUT if rim else 9.0)
			m.set_shader_parameter(&"ground", 1.0)
	var barrel := wheel.get_node_or_null(^"Barrel") as MeshInstance3D
	if rim and barrel == null:
		barrel = MeshInstance3D.new()
		barrel.name = "Barrel"
		barrel.mesh = _barrel_mesh()
		barrel.transform = Transform3D(Basis(Vector3.BACK, PI / 2.0), Vector3(-0.008, 0, 0))
		wheel.add_child(barrel)
	if barrel:
		barrel.visible = rim


## Сплющить спущенное колесо: ground — от ступицы до земли, м.
static func flatten(wheel: MeshInstance3D, ground: float, overlay: ShaderMaterial) -> void:
	var down := (wheel.global_basis.inverse() * Vector3.DOWN)
	down.x = 0.0
	down = down.normalized()
	for m: ShaderMaterial in [wheel.material_override as ShaderMaterial, overlay]:
		if m:
			m.set_shader_parameter(&"down", down)
			m.set_shader_parameter(&"ground", ground)


static func _material(base: BaseMaterial3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://vehicle/tire.gdshader")
	m.set_shader_parameter(&"albedo_map", base.albedo_texture)
	if base.normal_texture and base.roughness_texture:
		m.set_shader_parameter(&"full", true)
		m.set_shader_parameter(&"normal_map", base.normal_texture)
		m.set_shader_parameter(&"orm_map", base.roughness_texture)
	return m


## Обод: у модели под покрышкой его нет.
static func _barrel_mesh() -> Mesh:
	if _barrel == null:
		var c := CylinderMesh.new()
		c.top_radius = 0.196
		c.bottom_radius = 0.196
		c.height = 0.215
		c.cap_top = false
		c.cap_bottom = false
		c.radial_segments = 32
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.2, 0.13, 0.09)
		mat.metallic = 0.4
		mat.roughness = 0.75
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		c.material = mat
		_barrel = c
	return _barrel
