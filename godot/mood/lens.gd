class_name MoodLens
extends CompositorEffect
## Туман (fog.glsl), затем смаз и виньетка (lens.glsl). Числа ставит atmosphere.gd.

const TMP := &"mood"
const CORNERS := 2.2 ## Затенение в углах

var land: Texture2D ## Сглаженная высота и лес
var noise: Texture2D
var land_rect := Vector4()
var sun := Vector3.UP
var haze := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]) ## в стороне, к солнцу, низовой в стороне, низовой к солнцу
var amount := Vector4() ## Плотность дали, плотность низового, его толщина, рваность
var shift := Vector2.ZERO ## Ветер, м
var shutter := 0.0083 ## Выдержка, с: смаз не зависит от частоты кадров
var limit := 0.013
var vignette := 0.26
var night := 0.0 ## 1 — ночь: свет фар в воздухе остаётся поверх дальней дымки

var _rd: RenderingDevice
var _shaders: Array[RID] = []
var _pipes: Array[RID] = []
var _near: RID
var _smooth: RID
var _wrap: RID
var _ubo: RID
var car := Transform3D(Basis(), Vector3(0, -1e4, 0)) ## Короб машины, которая остаётся резкой: куб ±1 -> мир
var step := 0.016 ## Длительность кадра, с


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	RenderingServer.call_on_render_thread(_setup)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		for r: RID in [_near, _smooth, _wrap, _ubo] + _shaders:
			if r.is_valid():
				_rd.free_rid(r)


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	for it: Array in [["fog", &"view"], ["lens", &""], ["fog", &"picture"]]:
		var s := _rd.shader_create_from_spirv((load("res://mood/%s.glsl" % it[0]) as RDShaderFile).get_spirv(it[1]))
		_shaders.append(s)
		_pipes.append(_rd.compute_pipeline_create(s))
	var st := RDSamplerState.new()
	_near = _rd.sampler_create(st)
	st.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	st.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_smooth = _rd.sampler_create(st)
	st.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	st.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	_wrap = _rd.sampler_create(st)
	_ubo = _rd.uniform_buffer_create(64 + 16 * 8)


func _tex(binding: int, sampler: RID, tex: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(sampler)
	u.add_id(tex)
	return u


func _one(type: RenderingDevice.UniformType, binding: int, id: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	u.binding = binding
	u.add_id(id)
	return u


func _render_callback(_type: int, data: RenderData) -> void:
	if _pipes.size() < 3 or land == null or noise == null:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := data.get_render_scene_data() as RenderSceneDataRD
	var size := buffers.get_internal_size()
	if size.x == 0:
		return
	# Среда общая с зеркалами воды: им нужна только дымка
	var full := buffers.get_use_taa()
	if full and not buffers.has_texture(TMP, TMP):
		buffers.create_texture(TMP, TMP, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	var frame := float(Engine.get_frames_drawn() % 1024)

	var t := scene.get_cam_transform()
	var pr := scene.get_cam_projection()
	var f := PackedFloat32Array([
		t.basis.x.x, t.basis.x.y, t.basis.x.z, 0, t.basis.y.x, t.basis.y.y, t.basis.y.z, 0,
		t.basis.z.x, t.basis.z.y, t.basis.z.z, 0, t.origin.x, t.origin.y, t.origin.z, 1,
		1.0 / pr.x.x, 1.0 / pr.y.y, pr.z.z, pr.w.z, # матрица уже с обратной глубиной и перевёрнутым Y
		land_rect.x, land_rect.y, land_rect.z, land_rect.w,
		sun.x, sun.y, sun.z, frame])
	for i in 4:
		f.append_array([haze[i].x, haze[i].y, haze[i].z, amount[i]])
	f.append_array([shift.x, shift.y, CORNERS, night])
	var bytes := f.to_byte_array()
	_rd.buffer_update(_ubo, 0, bytes.size(), bytes)

	var groups := Vector2i(ceili(size.x / 8.0), ceili(size.y / 8.0))
	var tmp := buffers.get_texture(TMP, TMP) if full else color
	var pass_ := 0 if full else 2
	var given: Array[RDUniform] = [_tex(1, _near, depth),
		_tex(2, _smooth, RenderingServer.texture_get_rd_texture(land.get_rid())),
		_tex(3, _wrap, RenderingServer.texture_get_rd_texture(noise.get_rid())),
		_one(RenderingDevice.UNIFORM_TYPE_IMAGE, 4, tmp), _one(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 5, _ubo)]
	if full:
		given.append(_tex(0, _near, color))
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipes[pass_])
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shaders[pass_], 0, given), 0)
	_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
	_rd.compute_list_end()
	if not full:
		return

	var lens := UniformSetCacheRD.get_cache(_shaders[1], 0, [
		_tex(0, _smooth, tmp), _tex(1, _near, depth), _tex(2, _near, buffers.get_velocity_layer(0)),
		_one(RenderingDevice.UNIFORM_TYPE_IMAGE, 3, color)])
	var see := pr * Projection(t.affine_inverse())
	var box := Projection(car.affine_inverse()) * see.inverse()
	var push := PackedFloat32Array([
		box.x.x, box.x.y, box.x.z, box.x.w, box.y.x, box.y.y, box.y.z, box.y.w,
		box.z.x, box.z.y, box.z.z, box.z.w, box.w.x, box.w.y, box.w.z, box.w.w,
		shutter / maxf(step, 0.002), limit, vignette, frame]).to_byte_array()
	list = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipes[1])
	_rd.compute_list_bind_uniform_set(list, lens, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
	_rd.compute_list_end()
