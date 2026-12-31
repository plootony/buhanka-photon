class_name CarShine
extends Node
## Отражения машины. Вокруг неё снимаются пять граней мира (по одной в кадр, без самой машины, травы и мелочи), из них каждый кадр
## собирается круговая картинка для нынешнего места (shine_map.glsl). Материалы берут её через reflect.gdshaderinc.
## Дорога и земля про неё не знают. Машин в мире может быть несколько, картинка одна — вокруг Mood.car. Из кабины и при выключенной ручке ничего не рисуется.

const FACE := 256 ## Сторона грани; хранится вдвое меньше
const MAP := Vector2i(512, 256)
const LEVELS := 7
const HALF := 1.28 ## Тангенс половины угла грани: шире 45°, чтобы хватало на сдвиг и швы
const UP := 1.35 ## Середина кузова над землёй, м
const CALM := Vector2(5.0, 30.0) ## Как быстро картинка сменяется новой, 1/с: стоим, едем
const JUMP := 8.0 ## Машину переставили: снять всё сразу, м
const MATS: Array[String] = ["bodypaint", "bodycoat", "pane", "bodychrome", "bodybrass", "bodyglossblack", "lensclear", "lensamber", "lensred", "tailred", "tailamber", "tailmiddle", "nut"]
const MODEL := "res://vehicle/model_ultra/%s.tres"
const LAYER := 4 ## Слой машины (бит) и всего, что в ней
const WORN: Array[String] = ["bodypaint", "bodycoat", "bodyglossblack"] ## Они же с износом

var _car: Bukhanka
var _views: Array[SubViewport] = []
var _cameras: Array[Camera3D] = []
var _env := Environment.new()
var _map := Texture2DRD.new()
var _baker := Baker.new()
var _next := 0
var _was := Vector3.INF
var _mood := -1.0
var _sunny := 0.0
var _fogged := false
var _road := 0 ## Ближайшая точка дороги


func _ready() -> void:
	_car = get_parent()
	if not Gfx.ultra or not Gfx.has_full_models() or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	process_priority = 1000 # после камеры и машины
	var faces: Array[Basis] = [Basis.IDENTITY, Basis(Vector3.UP, -PI / 2), Basis(Vector3.UP, PI), Basis(Vector3.UP, PI / 2), Basis(Vector3.RIGHT, PI / 2)]
	for i in 5:
		var v := SubViewport.new()
		v.size = Vector2i(FACE, FACE)
		v.use_hdr_2d = true
		v.positional_shadow_atlas_size = 0
		v.mesh_lod_threshold = 5.0
		v.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var c := Camera3D.new()
		c.cull_mask = 0xFFFFF & ~(Mirror.HIDDEN | Mirror.DETAIL | LAYER)
		c.fov = rad_to_deg(atan(HALF)) * 2.0
		c.near = 0.5
		c.far = 700.0
		c.environment = _env
		c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		c.basis = faces[i]
		var take := Take.new()
		take.face = i
		take.baker = _baker
		c.compositor = Compositor.new()
		c.compositor.compositor_effects = [take]
		v.add_child(c)
		add_child(v)
		_views.append(v)
		_cameras.append(c)
	RenderingServer.call_on_render_thread(_baker.setup.bind(_map))
	for path: String in MATS.map(func(n: String) -> String: return MODEL % ("mat_" + n)) + WORN.map(func(n: String) -> String: return MODEL % ("wear_" + n)):
		(load(path) as ShaderMaterial).set_shader_parameter(&"shine_map", _map)


func _exit_tree() -> void:
	if is_processing() and Mood.car in [null, _car]:
		RenderingServer.global_shader_parameter_set(&"car_shine", Vector4.ZERO)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_map.texture_rd_rid = RID()
		RenderingServer.call_on_render_thread(_baker.clear)


func _process(delta: float) -> void:
	if Mood.car != _car:
		return
	_sort_people()
	var main := get_viewport().get_camera_3d()
	var t := _car.get_global_transform_interpolated()
	var at := t * Vector3(0, UP, 0)
	var on: bool = Prefs.value(&"car_mirror") and Mood.shine > 0.0 and main != null and not _inside(t.affine_inverse() * main.global_position)
	RenderingServer.global_shader_parameter_set(&"car_shine", Vector4(at.x, at.y, at.z, Mood.shine if on else 0.0))
	if not on:
		_was = Vector3.INF
		return
	if not _fogged:
		_add_fog()
	Mirror.match_environment(_env, main)
	# Место или время суток сменились рывком — старые грани не годятся
	var all := _was.distance_to(at) > JUMP or absf(Mood.way(_mood, Mood.time)) > 0.1 or absf(_sunny - Mood.sunny()) > 0.1
	var share := 1.0 if all else 1.0 - exp(-delta * lerpf(CALM.x, CALM.y, clampf(absf(_car.speed) / 6.0, 0.0, 1.0)))
	var before := at if all else _was
	_was = at
	_mood = Mood.time
	_sunny = Mood.sunny()
	var faces := 31 if all else 1 << _next
	for i in 5:
		if faces & 1 << i:
			_cameras[i].position = at
			_views[i].render_target_update_mode = SubViewport.UPDATE_ONCE
	_next = (_next + 1) % 5
	var road := Vector4(at.x, at.y - UP, at.z, -100.0) # дороги нет: половина ширины меньше нуля
	var across := Vector3.RIGHT
	if Land.live:
		_road = Land.nearest(at, _road)
		var r := Land.road_at(_road * Land.road_step)
		road = Vector4(r.origin.x, r.origin.y, r.origin.z, Land.ROAD_HALF)
		across = r.basis.x
	RenderingServer.call_on_render_thread(_baker.aim.bind(faces, at, road, across, before, share))


## Люди и вещи в салоне — на слое машины: иначе камера изнутри кузова видит их вплотную и кладёт на борта. Вышли — отражаются, как весь мир.
func _sort_people() -> void:
	for n: Node3D in get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"items"):
		var who: Node = n
		if n is PickupItem and is_instance_valid(n.net_holder):
			who = n.net_holder
		var layer := LAYER if who.net_vehicle_id != 0 else 1
		if n.get_meta(&"layer", 1) != layer:
			n.set_meta(&"layer", layer)
			for v: GeometryInstance3D in n.find_children("*", "GeometryInstance3D", true, false):
				v.layers = layer


func _inside(p: Vector3) -> bool:
	return absf(p.x) < 0.95 and absf(p.z) < 2.1 and p.y > 0.6 and p.y < 1.95


## Туман мира (mood/lens.gd) — до съёмки: дальний лес в отражении тоже тонет в дымке.
func _add_fog() -> void:
	_fogged = true
	for w: WorldEnvironment in get_tree().root.find_children("*", "WorldEnvironment", true, false):
		if w.compositor:
			for c in _cameras:
				c.compositor.compositor_effects = w.compositor.compositor_effects + c.compositor.compositor_effects


## Забирает готовую грань: цвет и глубину.
class Take extends CompositorEffect:
	var face := 0
	var baker: Baker

	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

	func _render_callback(_type: int, data: RenderData) -> void:
		var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
		var scene := data.get_render_scene_data() as RenderSceneDataRD
		baker.take(face, buffers.get_color_layer(0), buffers.get_depth_layer(0), scene.get_cam_transform(), scene.get_cam_projection())


## Всё, что живёт на видеокарте. Вызывается только из потока отрисовки.
class Baker extends RefCounted:
	var _rd: RenderingDevice
	var _shaders: Array[RID] = []
	var _pipes: Array[RID] = []
	var _smooth: RID
	var _near: RID
	var _edge: RID
	var _faces: RID
	var _map: RID
	var _old: RID ## Картинка прошлого кадра
	var _levels: Array[RID] = []
	var _ubo: RID
	var _sets: Array[RID] = [] ## Сборка, затем уровни размытия
	var _eyes: Array[Transform3D] = []
	var _taken := 0 ## Какие грани уже сняты, биты
	var _wait := 0 ## Какие ещё снимаются в этом кадре
	var _aim := PackedFloat32Array() ## Место машины и дорога для сборки

	func setup(out: Texture2DRD) -> void:
		_rd = RenderingServer.get_rendering_device()
		if _rd == null:
			return
		for n: String in ["take", "map", "mip"]:
			var s := _rd.shader_create_from_spirv((load("res://vehicle/shine_%s.glsl" % n) as RDShaderFile).get_spirv())
			_shaders.append(s)
			_pipes.append(_rd.compute_pipeline_create(s))
		var st := RDSamplerState.new()
		_near = _rd.sampler_create(st)
		st.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		st.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		st.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
		_smooth = _rd.sampler_create(st)
		st.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		_edge = _rd.sampler_create(st)
		var f := RDTextureFormat.new()
		f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
		f.width = MAP.x
		f.height = MAP.y
		f.mipmaps = LEVELS
		_map = _rd.texture_create(f, RDTextureView.new())
		_rd.texture_clear(_map, Color(0, 0, 0, 1000), 0, LEVELS, 0, 1)
		f.mipmaps = 1
		_old = _rd.texture_create(f, RDTextureView.new())
		for i in LEVELS:
			_levels.append(_rd.texture_create_shared_from_slice(RDTextureView.new(), _map, 0, i))
		f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
		f.width = FACE / 2
		f.height = FACE / 2
		f.mipmaps = 1
		f.array_layers = 5
		_faces = _rd.texture_create(f, RDTextureView.new())
		_ubo = _rd.uniform_buffer_create(64 * 5 + 16 * 4)
		_eyes.resize(5)
		_sets.append(_rd.uniform_set_create([_tex(0, _edge, _faces), _one(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, _levels[0]), _one(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 2, _ubo), _tex(3, _smooth, _old)], _shaders[1], 0))
		for i in range(1, LEVELS):
			_sets.append(_rd.uniform_set_create([_tex(0, _smooth, _levels[i - 1]), _one(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, _levels[i])], _shaders[2], 0))
		out.texture_rd_rid = _map

	func clear() -> void:
		if _rd:
			for r: RID in [_ubo, _map, _old, _faces, _near, _smooth, _edge] + _shaders:
				if r.is_valid():
					_rd.free_rid(r)

	func take(face: int, color: RID, depth: RID, eye: Transform3D, pr: Projection) -> void:
		if _pipes.size() < 3:
			return
		_eyes[face] = eye
		_taken |= 1 << face
		var set_ := UniformSetCacheRD.get_cache(_shaders[0], 0, [_tex(0, _near, color), _tex(1, _near, depth), _one(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, _faces)])
		var push := PackedFloat32Array([1.0 / pr.x.x, 1.0 / pr.y.y, pr.z.z, pr.w.z]).to_byte_array()
		push.append_array(PackedInt32Array([face, 0, 0, 0]).to_byte_array())
		var n := ceili(FACE / 16.0)
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipes[0])
		_rd.compute_list_bind_uniform_set(list, set_, 0)
		_rd.compute_list_set_push_constant(list, push, push.size())
		_rd.compute_list_dispatch(list, n, n, 1)
		_rd.compute_list_end()
		_wait &= ~(1 << face)
		if _wait == 0 and _taken == 31:
			_build()

	func aim(faces: int, at: Vector3, road: Vector4, across: Vector3, before: Vector3, share: float) -> void:
		_wait = faces
		_aim = PackedFloat32Array([at.x, at.y, at.z, HALF, road.x, road.y, road.z, road.w, across.x, across.y, across.z, 0, before.x, before.y, before.z, share])

	## Собрать картинку, как только снята последняя грань этого кадра: главный кадр рисуется позже и берёт уже свежую.
	func _build() -> void:
		var f := PackedFloat32Array()
		for t in _eyes:
			var b := t.basis
			f.append_array([b.x.x, b.x.y, b.x.z, 0, b.y.x, b.y.y, b.y.z, 0, b.z.x, b.z.y, b.z.z, 0, t.origin.x, t.origin.y, t.origin.z, 1])
		f.append_array(_aim)
		var bytes := f.to_byte_array()
		_rd.buffer_update(_ubo, 0, bytes.size(), bytes)
		_rd.texture_copy(_map, _old, Vector3.ZERO, Vector3.ZERO, Vector3(MAP.x, MAP.y, 1), 0, 0, 0, 0)
		var size := MAP
		for i in LEVELS:
			var list := _rd.compute_list_begin()
			_rd.compute_list_bind_compute_pipeline(list, _pipes[1 if i == 0 else 2])
			_rd.compute_list_bind_uniform_set(list, _sets[i], 0)
			_rd.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
			_rd.compute_list_end()
			size /= 2

	func _tex(binding: int, sampler: RID, tex: RID) -> RDUniform:
		var u := _one(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, binding, sampler)
		u.add_id(tex)
		return u

	func _one(type: RenderingDevice.UniformType, binding: int, id: RID) -> RDUniform:
		var u := RDUniform.new()
		u.uniform_type = type
		u.binding = binding
		u.add_id(id)
		return u
