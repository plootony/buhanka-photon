extends Node3D
## Брызги из-под колёс, грязь, которая налипает на колёса и кузов, и вид мокрых колёс (сколько на них воды, считает car_water.gd).
## Работает у всех игроков по одним и тем же сетевым данным машины. Сколько грязи налипло,
## считает владелец и отдаёт в net_dirt, поэтому опоздавший видит уже грязную машину.

const OVERLAY: Shader = preload("res://world/dirt_overlay.gdshader")

@export var dirt_rate := 0.06 ## Скорость загрязнения

var body_dirt := 0.0
var wheel_dirt := PackedFloat32Array([0, 0, 0, 0])

var _car: Bukhanka
var _spray: Array[GPUParticles3D] = []
var _body_mat: Array[ShaderMaterial] = []
var _wheel_mat: Array[ShaderMaterial] = []
var _hub_mat: Array[ShaderMaterial] = [] ## Ступицы FL, FR и задний мост: свои, вырез и сплющивание шины их не касаются
var _mesh := {} ## Материал слоя → его деталь
@onready var _water: CarWater = $"../Water"
var _built := DisplayServer.get_name() == "headless" ## Шейдеры слоя и мокрой шины уже собраны: до этого они стоят и на чистой сухой машине


func _ready() -> void:
	_car = get_parent()
	# Кузов и двери: маска по высоте считается в осях машины, у каждой двери свой сдвиг
	var to_physics := Bukhanka.FRAME.affine_inverse()
	_cover(_car.get_node(^"BodyMesh"), to_physics)
	for hinge: Node3D in _car.get_node(^"Doors").get_children():
		_cover(hinge.get_node(^"Mesh"), to_physics * hinge.transform)
	var front: MeshInstance3D = _car.get_node(^"PlateFront")
	var rear: MeshInstance3D = _car.get_node(^"Doors/Door3/PlateRear")
	_cover(front, to_physics * front.transform)
	_cover(rear, to_physics * (rear.get_parent() as Node3D).transform * rear.transform)
	for wheel: String in ["FL", "FR", "RL", "RR"]:
		_wheel_mat.append(_layer(_car.get_node("Chassis/Wheel_" + wheel)))
		_spray.append(_make_spray())
	for part: String in ["Hub_FL", "Hub_FR", "Axle_R"]:  # конец ступицы виден в центре колеса: пачкается вместе с ним (задние ступицы — часть моста)
		_hub_mat.append(_layer(_car.get_node("Chassis/" + part)))
	# Видеокарта собирает шейдер при первом показе, это полсекунды. Пусть соберёт сразу, как машина попала в кадр, а не в первой луже
	if not _built:
		(_car.get_node(^"Chassis/Wheel_FL") as MeshInstance3D).extra_cull_margin = 10000.0  # водителю колёс не видно, а шейдер шины собрать надо
		_warm_up()


## Рамка FirstSeen — вперёд до стекла: видно и водителю, который смотрит на дорогу. Её ждёт и car_spray.gd.
func _warm_up() -> void:
	await ($"../FirstSeen" as VisibleOnScreenNotifier3D).screen_entered
	await RenderingServer.frame_post_draw
	_built = true
	_car.wheels[0].extra_cull_margin = 0.0


func _layer(mesh: MeshInstance3D) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = OVERLAY
	mesh.material_overlay = mat
	_mesh[mat] = mesh
	return mat


func _cover(mesh: MeshInstance3D, to_car: Transform3D) -> void:
	var mat := _layer(mesh)
	mat.set_shader_parameter("by_height", true)
	mat.set_shader_parameter("to_car", to_car)
	_body_mat.append(mat)


## Слой грязи колеса. Он есть всегда, а на колесе висит, только когда оно грязное.
func wheel_layer(i: int) -> ShaderMaterial:
	return _wheel_mat[i]


## Показать, сколько грязи на детали. На чистой слой не рисуется вовсе; порог — как в шейдере.
func show_dirt(mat: ShaderMaterial, dirt: float) -> void:
	TireLook.set_param(mat, &"dirt", dirt)
	var layer: ShaderMaterial = mat if dirt >= 0.001 or not _built else null
	var mesh: MeshInstance3D = _mesh[mat]
	if mesh.material_overlay != layer:
		mesh.material_overlay = layer


## Показать воду на колёсах; грязь на мокром колесе и его ступице тоже сырая.
func _show_wet() -> void:
	for i in 4:
		TireLook.soak(_car.wheels[i], _car.tire_state(i), _water.wet[i], not _built)
		TireLook.set_param(_wheel_mat[i], &"wet", _water.wet[i])
	for i in 3:
		TireLook.set_param(_hub_mat[i], &"wet", _at_hub(_water.wet, i))


## Значение для ступиц FL, FR и заднего моста: он один на оба колеса.
func _at_hub(by_wheel: PackedFloat32Array, i: int) -> float:
	return by_wheel[i] if i < 2 else (by_wheel[2] + by_wheel[3]) / 2.0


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
		var in_mud: bool = _car.sink[i] > UazBody.MUDDY and _car.on_ground[i]
		var spin := _car.slip_speed[i]
		var roll := _car.omega[i] * _car.wheel_radius
		var power := clampf((absf(spin) - 0.5) / 7.0, 0.0, 1.0) + clampf((absf(roll) - 2.5) / 12.0, 0.0, 0.5)
		var p := _spray[i]
		p.emitting = in_mud and power > 0.03 and _car.has_wheel(i)
		if p.emitting:
			var back := 1.0 if roll >= 0.0 else -1.0
			var hub := _car._hub[i] + Vector3.UP * _car.travel[i]
			p.position = Bukhanka.FRAME * (hub + Vector3(0.0, -0.2, 0.28 * back))
			p.amount_ratio = clampf(power, 0.08, 1.0)
			var m: ParticleProcessMaterial = p.process_material
			# Направление — в осях узла: в мир частицы поворачивает сам Godot
			m.direction = (Bukhanka.FRAME.basis * Vector3(0.0, 0.75, back)).normalized()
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
		show_dirt(_wheel_mat[i], wheel_dirt[i])
	for i in 3:
		show_dirt(_hub_mat[i], _at_hub(wheel_dirt, i))
	for mat in _body_mat:
		show_dirt(mat, body_dirt)
	_show_wet()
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
