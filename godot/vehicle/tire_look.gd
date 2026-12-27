class_name TireLook
extends RefCounted
## Вид колеса по состоянию покрышки: целое, спущенное (сплющено у земли) или голый диск.
## Шейдер ставится только на поверхность покрышки (материал Tire): диск и гайки не гнутся и ближе RIM_CUT.

const RIM_CUT := 0.217 ## Радиус, по которому покрышка отделяется от диска, м


## Поставить вид. overlay — слой грязи поверх колеса, если он есть.
static func apply(wheel: MeshInstance3D, state: int, overlay: ShaderMaterial = null) -> void:
	var rim := state == UazBody.Tire.RIM
	var s := _tire_surface(wheel.mesh)
	if state == UazBody.Tire.OK or state == UazBody.Tire.NONE:
		wheel.set_surface_override_material(s, null)
	elif not wheel.get_surface_override_material(s) is ShaderMaterial:
		wheel.set_surface_override_material(s, _material(wheel.mesh.surface_get_material(s) as BaseMaterial3D))
	for m: ShaderMaterial in [wheel.get_surface_override_material(s) as ShaderMaterial, overlay]:
		if m:
			m.set_shader_parameter(&"cut", RIM_CUT if rim else 9.0)
			m.set_shader_parameter(&"ground", 1.0)


## Сплющить спущенное колесо: ground — от ступицы до земли, м.
static func flatten(wheel: MeshInstance3D, ground: float, overlay: ShaderMaterial) -> void:
	var down := (wheel.global_basis.inverse() * Vector3.DOWN)
	down.x = 0.0
	down = down.normalized()
	for m: ShaderMaterial in [wheel.get_surface_override_material(_tire_surface(wheel.mesh)) as ShaderMaterial, overlay]:
		if m:
			m.set_shader_parameter(&"down", down)
			m.set_shader_parameter(&"ground", ground)


static func _tire_surface(mesh: Mesh) -> int:
	for s in mesh.get_surface_count():
		if mesh.surface_get_material(s).resource_name == "Tire":
			return s
	return 0


static func _material(base: BaseMaterial3D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://vehicle/tire.gdshader")
	m.set_shader_parameter(&"albedo_map", base.albedo_texture)
	m.set_shader_parameter(&"rough", base.roughness)
	m.set_shader_parameter(&"shine", base.metallic_specular)
	if base.normal_texture:
		m.set_shader_parameter(&"full", true)
		m.set_shader_parameter(&"normal_map", base.normal_texture)
	return m
