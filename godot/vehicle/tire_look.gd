class_name TireLook
extends RefCounted
## Вид колеса по состоянию покрышки: целое, спущенное (сплющено у земли) или голый диск.

const RIM_CUT := 0.217 ## Радиус, по которому покрышка отделяется от диска, м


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
