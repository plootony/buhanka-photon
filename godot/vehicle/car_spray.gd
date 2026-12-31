class_name CarSpray
extends Node3D
## Водяная пыль и капли из-под задних колёс на мокром асфальте, веер и струи из лужи (car_water.gd). Красный свет фонарей красит их сам.
## Комья грязи — в mud_effects.gd, выхлоп — в engine_smoke.gd.

const FAN_TIME := 0.22 ## Сколько держится веер при въезде в лужу, с
const FAN_LIFE := 0.85 ## Капля живёт, с: хватает долететь до земли
const FAN_FPS := 60 ## Шагов капли в секунду

var _car: Bukhanka
var _fans: Array[GPUParticles3D] = [] ## Вода из лужи, по колёсам
var _burst := PackedFloat32Array([0, 0, 0, 0]) ## Веер при въезде, 1 → 0
var _cold := 0.0 ## Ещё столько греем шейдер, с
var _mist: Array[GPUParticles3D] = []
var _drops: Array[GPUParticles3D] = []

@onready var _water: CarWater = $"../Water"


func _ready() -> void:
	_car = get_parent()
	set_process(false)
	await _car.ready  # слои своим узлам машина ставит в своём _ready
	var puff := _puff()
	var cloud := _cloud()
	var drop := _drop()
	var splash := _splash()
	for side: float in [0.73, -0.73]:
		_mist.append(_emitter(Vector3(side, 0.18, -1.45), 46, 1.5, puff, cloud))
		_drops.append(_emitter(Vector3(side, 0.12, -1.35), 60, 0.55, drop, splash))
	var clots := _clots()
	for i in Bukhanka.WHEEL_COUNT:
		_fans.append(_fan(i, clots))
	_water.splash.connect(func(i: int, _power: float) -> void: _burst[i] = 1.0)
	set_process(true)
	_warm_up()


func _emitter(at: Vector3, count: int, life: float, mesh: Mesh, how: Material) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.position = at
	p.amount = count
	p.lifetime = life
	p.draw_pass_1 = mesh
	p.process_material = how
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-6, -2, -30), Vector3(12, 8, 40))
	p.layers = Mirror.HIDDEN # зеркало дороги мелочь не рисует
	p.amount_ratio = 0.0
	add_child(p)
	return p


func _fan(i: int, mesh: Mesh) -> GPUParticles3D:
	var hub: Vector3 = Bukhanka.FRAME * _car._hub[i]
	var how := ShaderMaterial.new()
	how.shader = preload("res://vehicle/splash_move.gdshader")
	how.set_shader_parameter(&"side", signf(hub.x))
	var p := _emitter(Vector3(hub.x + 0.09 * signf(hub.x), hub.y - _car.wheel_radius + 0.02, hub.z), 1200 if Gfx.ultra else 300, FAN_LIFE, mesh, how)
	p.fixed_fps = FAN_FPS
	p.visibility_aabb = AABB(Vector3(-8, -2, -25), Vector3(16, 6, 35))
	p.emitting = false
	return p


func _clots() -> QuadMesh:
	var m := ShaderMaterial.new()
	m.shader = preload("res://vehicle/splash.gdshader")
	m.set_shader_parameter(&"noise", preload("res://surface/tex/noise.png"))
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	q.material = m
	return q


## Видеокарта собирает шейдер при первом показе. Пусть соберёт, как только машина попала в кадр, а не в первой луже:
## пара прозрачных капель под полом.
func _warm_up() -> void:
	await ($"../FirstSeen" as VisibleOnScreenNotifier3D).screen_entered
	_cold = 0.3


func _cloud() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(0.12, 0.06, 0.15)
	m.direction = Vector3(0, 0.45, 1)
	m.spread = 24.0
	m.initial_velocity_min = 0.55
	m.initial_velocity_max = 1.65
	m.gravity = Vector3(0.15, 0.12, 0)
	m.damping_min = 0.6
	m.damping_max = 1.2
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.angular_velocity_min = -25.0
	m.angular_velocity_max = 25.0
	m.scale_min = 0.8
	m.scale_max = 1.3
	var grow := Curve.new()
	grow.max_value = 2.0
	grow.add_point(Vector2(0, 0.45))
	grow.add_point(Vector2(1, 1.65))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	m.scale_curve = grow_tex
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.12, Color(1, 1, 1, 0.12))
	g.add_point(0.5, Color(1, 1, 1, 0.054))
	var tex := GradientTexture1D.new()
	tex.gradient = g
	m.color_ramp = tex
	return m


func _splash() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(0.09, 0.02, 0.05)
	m.direction = Vector3(0, 0.55, 1)
	m.spread = 20.0
	m.initial_velocity_min = 1.5
	m.initial_velocity_max = 4.0
	m.gravity = Vector3(0, -9.8, 0)
	m.scale_min = 0.5
	m.scale_max = 1.4
	m.particle_flag_align_y = true
	return m


func _puff() -> QuadMesh:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.42))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.62, 0.64, 0.68)
	m.albedo_texture = tex
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.backlight_enabled = true
	m.backlight = Color(0.7, 0.7, 0.7)
	m.proximity_fade_enabled = Gfx.ultra
	m.proximity_fade_distance = 0.4
	var q := QuadMesh.new()
	q.material = m
	return q


func _drop() -> QuadMesh:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.75, 0.78, 0.82, 0.13)
	m.roughness = 0.2
	m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	m.billboard_keep_scale = true
	var q := QuadMesh.new()
	q.size = Vector2(0.006, 0.05)
	q.material = m
	return q


func _process(delta: float) -> void:
	var v := absf(_car.speed)
	var wet := Mood.wet_road()
	for i in 2:
		var wheel := UazBody.RL + i
		var ground := float(_car.on_hard(wheel))
		_mist[i].amount_ratio = clampf((v - 4.0) / 12.0, 0.0, 1.0) * wet * ground
		_drops[i].amount_ratio = clampf((v - 3.0) / 14.0, 0.0, 1.0) * wet * ground
	for p in _mist + _drops:
		p.emitting = p.amount_ratio > 0.02
	_cold = maxf(_cold - delta, 0.0)
	for i in _fans.size():
		_burst[i] = maxf(_burst[i] - delta / FAN_TIME, 0.0)
		_wade(_fans[i], _water.pool[i], _burst[i], v)


## Колесо в воде: при въезде веер, дальше струи пониже. Чем быстрее, тем выше и дальше; шагом — волна у шины.
func _wade(p: GPUParticles3D, pool: float, burst: float, v: float) -> void:
	var power := clampf((v - 0.5) / 16.0, 0.0, 1.2)
	var much := maxf(pool * 0.6, burst) * clampf(power * 6.0, 0.0, 1.0) * lerpf(0.12, 1.0, minf(power, 1.0))
	p.emitting = much > 0.01 or _cold > 0.0
	if not p.emitting:
		return
	p.amount_ratio = maxf(much, 0.02)
	var m: ShaderMaterial = p.process_material
	var high := lerpf(0.72, 1.1, burst)
	m.set_shader_parameter(&"throw_to", Vector3(0.7 + 5.0 * power, 0.8 + 4.3 * power, 0.6 * v * signf(_car.speed)) * high)
	m.set_shader_parameter(&"back", (0.4 + 3.2 * power) * signf(_car.speed))
	m.set_shader_parameter(&"ride", _car.speed / FAN_FPS)
	m.set_shader_parameter(&"size", lerpf(0.55, 1.15, minf(power, 1.0)))
	m.set_shader_parameter(&"faint", 0.0 if much <= 0.01 else 1.0)
