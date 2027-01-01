class_name Mirror
extends Node
## Плоское отражение: камера по ту сторону плоскости рисует мир без тумана в объёме, солнца с тенями и постобработки в линейном цвете;
## две размытые копии (blurred) — для ряби озера. Материалы с mirror.gdshaderinc берут картинку по направлению луча.
## При every = 2 картинку ищут по матрице того кадра, когда она снята. Слой HIDDEN зеркало не рисует: дорога, вода, трава и мелочь.

const HIDDEN := 2 ## Бит слоя «не отражается» (слой 2)
const DETAIL := 8 ## Бит слоя «не для зеркал» (слой 4): модели деревьев; far.gdshader вместо них даёт там картинки и вблизи

var plane := Plane(Vector3.UP, 0.0)
var strength := 1.0 ## 0 — выключено и не рисуется
var share := 1.0 ## Доля обычной подробности картинки
var every := 1 ## Рисовать раз в столько кадров: 2 — для дальнего, вблизи отражение столбов дрожало бы

var margin := 16.0 ## Насколько угол зрения шире, чем у камеры, °: запас на рябь и уклоны

var _scale: float
var _materials: Array[ShaderMaterial]
var _view := SubViewport.new()
var _blur: Array[SubViewport] = []
var _shown := false
var _camera := Camera3D.new()
var _env := Environment.new()


func _init(picture_scale: float, far: float, materials: Array[ShaderMaterial], blurred := false) -> void:
	_scale = picture_scale
	_materials = materials
	process_priority = 1000 # после камеры
	_view.use_hdr_2d = true
	_view.positional_shadow_atlas_size = 0
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA # не MSAA: на краях деталей он даёт значения в тысячи, размытие множит их решёткой
	_view.mesh_lod_threshold = 5.0
	_view.add_child(_camera)
	_camera.cull_mask = 0xFFFFF & ~HIDDEN & ~DETAIL
	_camera.far = far
	_camera.near = 0.3
	_camera.environment = _env
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# Вложены друг в друга: рисуются изнутри наружу, всё в том же кадре
	var inner := _view
	for spread: Vector2 in [Vector2(0.003, 0.014), Vector2(0.009, 0.085)] if blurred else []:
		var v := SubViewport.new()
		v.disable_3d = true
		v.use_hdr_2d = true
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.material = ShaderMaterial.new()
		rect.material.shader = preload("res://surface/blur.gdshader")
		rect.material.set_shader_parameter(&"spread", spread)
		rect.material.set_shader_parameter(&"image", inner.get_texture())
		v.add_child(inner)
		v.add_child(rect)
		_blur.append(v)
		inner = v
	add_child(inner)
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED # до первого включения не рисовать и пустую
	for v in _blur: # а размытие один раз: шейдер соберётся при загрузке, не у озера
		v.render_target_update_mode = SubViewport.UPDATE_ONCE


func _ready() -> void:
	var pictures := [_view] + _blur
	for m in _materials:
		for i in pictures.size():
			m.set_shader_parameter("mirror_%d" % i, pictures[i].get_texture())


func _process(_delta: float) -> void:
	var main := get_viewport().get_camera_3d()
	var on := strength > 0.0 and main != null and plane.distance_to(main.global_position) > 0.05
	for m in _materials:
		m.set_shader_parameter(&"mirror_on", strength if on else 0.0)
	if not on:
		_shown = false
		return
	if _shown and Engine.get_process_frames() % every:
		return
	_shown = true
	var size := Vector2i(get_viewport().get_visible_rect().size * _scale * share)
	if _view.size != size:
		_view.size = size
		for i in _blur.size():
			_blur[i].size = size / (2 << i)
	for v: SubViewport in [_view] + _blur:
		v.render_target_update_mode = SubViewport.UPDATE_ONCE
	match_environment(_env, main)
	var t := main.global_transform
	var fwd := _flip(-t.basis.z)
	var up := _flip(t.basis.y)
	_camera.fov = minf(main.fov + margin, 100.0)
	_camera.global_transform = Transform3D(Basis(fwd.cross(up), up, -fwd), t.origin - plane.normal * 2.0 * plane.distance_to(t.origin))
	var clip := _camera.get_camera_projection() * Projection(_camera.global_transform.affine_inverse())
	for m in _materials:
		m.set_shader_parameter(&"mirror_clip", clip)


func _flip(v: Vector3) -> Vector3:
	return v - plane.normal * 2.0 * plane.normal.dot(v)


## Небо и рассеянный свет — как у мира, постобработки нет. Нужно и отражениям машины (vehicle/shine.gd).
## Тумана нет: на дороге в ultra он не в Environment, а у полигона зеркал нет.
static func match_environment(env: Environment, main: Camera3D) -> void:
	var from := main.get_world_3d().environment
	if from == null:
		return
	for p: StringName in [&"background_mode", &"background_energy_multiplier", &"sky", &"ambient_light_source", &"ambient_light_color",
			&"ambient_light_energy", &"ambient_light_sky_contribution"]:
		if env.get(p) != from.get(p):
			env.set(p, from.get(p))
	env.ambient_light_energy *= sunlit()


## Солнца зеркальные камеры не видят (слой HIDDEN): ясным днём вместо него больше рассеянного света, иначе берег в воде чёрный.
static func sunlit() -> float:
	return 1.0 + 1.5 * Mood.sunny()
