extends Node3D
## Брызги из-под колёс и грязь, которая налипает на колёса и кузов.
## Работает у всех игроков по одним и тем же сетевым данным машины. Сколько грязи налипло,
## считает владелец и отдаёт в net_dirt, поэтому опоздавший видит уже грязную машину.

@export var dirt_rate := 0.06 ## Скорость загрязнения

var body_dirt := 0.0
var wheel_dirt := PackedFloat32Array([0, 0, 0, 0])

var _car: Bukhanka
var _spray: Array[GPUParticles3D] = []
var _body_mat: Array[ShaderMaterial] = []
var _wheel_mat: Array[ShaderMaterial] = []


func _ready() -> void:
	_car = get_parent()
	var overlay: Shader = preload("res://world/dirt_overlay.gdshader")
	# Кузов и двери: маска по высоте считается в осях машины, у каждой двери свой сдвиг
	var to_physics := Bukhanka.FRAME.affine_inverse()
	_cover(_car.get_node(^"BodyMesh"), to_physics, overlay)
	for hinge: Node3D in _car.get_node(^"Doors").get_children():
		_cover(hinge.get_node(^"Mesh"), to_physics * hinge.transform, overlay)
	for i in 4:
		var mat := ShaderMaterial.new()
		mat.shader = overlay
		_wheel_mat.append(mat)
		(_car.get_node("Chassis/Wheel_" + ["FL", "FR", "RL", "RR"][i]) as MeshInstance3D).material_overlay = mat
		_spray.append(_make_spray())


func _cover(mesh: MeshInstance3D, to_car: Transform3D, overlay: Shader) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = overlay
	mat.set_shader_parameter("by_height", true)
	mat.set_shader_parameter("cab_half", 0.93)
	mat.set_shader_parameter("to_car", to_car)
	mesh.material_overlay = mat
	_body_mat.append(mat)


func clean() -> void:
	body_dirt = 0.0
	wheel_dirt.fill(0.0)


func _physics_process(dt: float) -> void:
	var mine: bool = _car.sync.has_authority()
	if not mine:
		body_dirt = (_car.net_dirt & 255) / 255.0
		for i in 4:
			wheel_dirt[i] = ((_car.net_dirt >> (8 + i * 6)) & 63) / 63.0
	for i in 4:
		var in_mud: bool = _car.sink[i] > 0.03 and _car.on_ground[i]
		var spin := _car.slip_speed[i]
		var roll := _car.omega[i] * _car.wheel_radius
		var power := clampf((absf(spin) - 0.5) / 7.0, 0.0, 1.0) + clampf((absf(roll) - 2.5) / 12.0, 0.0, 0.5)
		var p := _spray[i]
		p.emitting = in_mud and power > 0.03 and _car.has_wheel(i)
		if p.emitting:
			var back := 1.0 if roll >= 0.0 else -1.0
			var hub := _car._hub[i] + Vector3.UP * _car.travel[i]
			p.position = hub + Vector3(0.0, -0.2, 0.28 * back)
			p.amount_ratio = clampf(power, 0.08, 1.0)
			var m: ParticleProcessMaterial = p.process_material
			var dir := _car.frame().basis * Vector3(0.0, 0.75, back)
			m.direction = dir.normalized()
			m.initial_velocity_min = 1.0 + 2.0 * power
			m.initial_velocity_max = 2.5 + 7.5 * power
		if not mine:
			pass
		elif in_mud:
			wheel_dirt[i] = minf(wheel_dirt[i] + absf(_car.omega[i]) * dt * 0.06, 1.0)
			body_dirt = minf(body_dirt + (power * 0.5 + absf(_car.speed) * 0.02) * dt * dirt_rate, 1.0)
		else:
			# На сухом протектор понемногу очищается
			wheel_dirt[i] = maxf(wheel_dirt[i] - absf(_car.omega[i]) * dt * 0.0012, minf(wheel_dirt[i], 0.35))
		_wheel_mat[i].set_shader_parameter("dirt", wheel_dirt[i])
	for mat in _body_mat:
		mat.set_shader_parameter("dirt", body_dirt)
	if mine:
		var packed := roundi(body_dirt * 255.0)
		for i in 4:
			packed |= roundi(wheel_dirt[i] * 63.0) << (8 + i * 6)
		_car.net_dirt = packed


func _make_spray() -> GPUParticles3D:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(0.1, 0.05, 0.1)
	m.spread = 20.0
	m.gravity = Vector3(0, -9.8, 0)
	m.scale_min = 0.3
	m.scale_max = 1.8
	m.damping_min = 0.2
	m.damping_max = 0.8
	var blob := SphereMesh.new()
	blob.radius = 0.013
	blob.height = 0.034
	blob.radial_segments = 6
	blob.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.23, 0.165, 0.11)
	mat.roughness = 1.0
	mat.metallic_specular = 0.1
	blob.material = mat
	var p := GPUParticles3D.new()
	p.amount = 800 if Gfx.ultra else 200
	p.lifetime = 1.1
	p.local_coords = false
	p.process_material = m
	p.draw_pass_1 = blob
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-8, -3, -8), Vector3(16, 8, 16))
	add_child(p)
	return p
