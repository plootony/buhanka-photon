class_name MoodAir
extends Node3D
## Воздух у камеры: редкие листья и капли, морось, птицы у вечернего солнца, зерно поверх кадра.

var grain := _mat("res://mood/grain.gdshader") ## Сила — amount
var light := Vector3.ZERO: ## Цвет листьев и мороси; его и солнце ставит atmosphere.gd
	set(v):
		light = v
		for m in _mats:
			m.set_shader_parameter(&"light", v)
var sun := Vector3.UP
var _leaves: GPUParticles3D
var _rain: GPUParticles3D
var _birds: MultiMeshInstance3D
var _mats: Array[ShaderMaterial] = []


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF # ставим у камеры каждый кадр
	_leaves = _particles(130, 5.0, Vector2(0.15, 0.11), 0, Vector3(13, 4, 18), 0.9)
	_rain = _particles(260, 1.6, Vector2(0.007, 0.34), 1, Vector3(9, 4, 12), 7.5)
	_make_birds()
	var layer := CanvasLayer.new()
	layer.layer = -1
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = grain
	layer.add_child(rect)
	add_child(layer)


func _mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m


func _particles(count: int, life: float, size: Vector2, kind: int, box: Vector3, fall: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.visibility_aabb = AABB(-Vector3.ONE * 60, Vector3.ONE * 120)
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = box
	m.gravity = Vector3.ZERO
	m.direction = Vector3(0.45, -1, 0.3)
	m.spread = 25.0 if kind == 0 else 3.0
	m.initial_velocity_min = fall * 0.6
	m.initial_velocity_max = fall * 1.4
	m.scale_min = 0.5
	m.scale_max = 1.3
	if kind == 0:
		m.angle_max = 360.0
		m.turbulence_enabled = true
		m.turbulence_noise_strength = 1.2
		m.turbulence_noise_scale = 3.0
	p.process_material = m
	var q := QuadMesh.new()
	q.size = size
	var mat := _mat("res://mood/air.gdshader")
	mat.set_shader_parameter(&"rain", kind == 1)
	_mats.append(mat)
	q.material = mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.interpolate = true
	add_child(p)
	return p


func _make_birds() -> void:
	# Птица — два крыла по треугольнику, машет шейдер
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		for v: Vector3 in [Vector3(0, 0, -0.35), Vector3(side * 1.0, 0, 0.1), Vector3(0, 0, 0.3)]:
			st.add_vertex(v)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = st.commit()
	mm.instance_count = 13
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in mm.instance_count:
		var b := Basis(Vector3.UP, rng.randf_range(0.6, 1.5)).scaled(Vector3.ONE * rng.randf_range(0.9, 1.4))
		mm.set_instance_transform(i, Transform3D(b, Vector3(rng.randfn(0, 9), rng.randfn(0, 2.6), rng.randfn(0, 8))))
	_birds = MultiMeshInstance3D.new()
	_birds.multimesh = mm
	_birds.material_override = _mat("res://mood/birds.gdshader")
	_birds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_birds.custom_aabb = AABB(-Vector3.ONE * 90, Vector3.ONE * 180)
	add_child(_birds)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var inside := Mood.inside
	_leaves.global_position = cam.global_position + fwd * 16.0 + Vector3.UP * 2.0
	_rain.global_position = cam.global_position + fwd * 12.0 + Vector3.UP * 5.0
	_rain.visible = not inside and Mood.sunny() < 1.0
	_rain.amount_ratio = 1.0 - Mood.sunny()
	_birds.visible = absf(Mood.way(0.0, Mood.time)) < 0.6
	var t := Time.get_ticks_msec() * 0.001
	_birds.global_position = cam.global_position + sun * 150.0 + Vector3(sin(t * 0.05) * 13.0, -5.0 + sin(t * 0.13) * 2.0, 0)
