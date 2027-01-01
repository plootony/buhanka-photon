class_name Meadow
extends Node3D
## Трава вокруг камеры. Плитки 40 м с одним узором пучков; каждый кадр видеокарта (grass_pick.glsl) сама отбирает пучки,
## которые растут на своём месте и видны в кадре, — рисуются только они. Узор упорядочен по номеру: вдали берётся его начало.

const PART := 10.0 ## Узор плитки собран из участков такого размера
const SIDE := 4
const TILE := PART * SIDE
const PER_SIDE := 30 ## Пучков на сторону участка
const GROUP := 64 ## Пучков в одной группе grass_pick.glsl
const JOBS := 16384
## Подробности: [с какого расстояния, сетка, сколько пучков вмещает]. Сетка чаще меняется, чем в файлах: лишние травинки обрезаны.
const STEPS: Array[Array] = [[0.0, 0, 6000], [8.5, 0, 6000], [11.5, 1, 28000], [28.0, 1, 24000], [33.0, 1, 24000], [39.0, 2, 100000]]

var reach := 190.0 ## Докуда растёт
var thick := 1.0 ## Густота вблизи, доля узора
var full := 20.0 ## Докуда она такая, дальше редеет
var _sight: Vector4
var _bounds := {} ## Vector2i плитки → есть ли там суша
var _last := Vector3.INF
var _nodes: Array[MultiMeshInstance3D] = []
var _maps: Array[RID] = []
var _pattern: PackedFloat32Array
var _jobs := PackedFloat32Array()
# Только в потоке отрисовки
var _rd: RenderingDevice
var _rids: Array[RID] = []
var _pipeline: RID
var _shader: RID
var _job_buffer: RID
var _params: RID
var _commands: Array[RID] = []
var _sets: Array[RID] = []


func _init(material: Material, sight: Vector4) -> void:
	_sight = sight
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_pattern = _make_pattern()
	for i in STEPS.size():
		var m := MultiMesh.new()
		m.mesh = _trim(load("res://cover/models/tuft_%d.res" % STEPS[i][1]), STEPS[i][0])
		RenderingServer.multimesh_allocate_data(m.get_rid(), STEPS[i][2], RenderingServer.MULTIMESH_TRANSFORM_3D, false, true, true)
		var node := MultiMeshInstance3D.new()
		node.multimesh = m
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.layers = Mirror.HIDDEN
		node.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5) # всё лишнее уже отобрано
		add_child(node)
		_nodes.append(node)


func _ready() -> void:
	for t: Texture2D in [Land.height_map, Land.mask_map, load("res://surface/tex/noise.png"), Town.mask_image()]:
		_maps.append(t.get_rid())
	RenderingServer.call_on_render_thread(_start)


func _exit_tree() -> void:
	RenderingServer.call_on_render_thread(_stop)


## Узор: x, z в плитке, поворот, номер 0..1.
func _make_pattern() -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var n := PER_SIDE * PER_SIDE
	var step := PART / PER_SIDE
	var out := PackedFloat32Array()
	out.resize(n * SIDE * SIDE * 4)
	for k in SIDE * SIDE:
		var order := range(n)
		for i in range(n - 1, 0, -1): # перемешать своим генератором, чтобы узор был постоянным
			var j := rng.randi_range(0, i)
			var t: int = order[i]
			order[i] = order[j]
			order[j] = t
		for r in n:
			var c: int = order[r]
			var o := (r * SIDE * SIDE + k) * 4
			out[o + 2] = rng.randf() * TAU
			out[o] = (k % SIDE) * PART + (c % PER_SIDE + rng.randf()) * step
			out[o + 1] = (k / SIDE) * PART + (c / PER_SIDE + rng.randf()) * step
			out[o + 3] = (r + 0.5) / n
			for skip in 3: # числа не нужны, но без них сменится вся расстановка травы
				rng.randf()
	return out


## Сетка без травинок, которые grass.gdshader с этого расстояния всё равно прячет.
func _trim(mesh: ArrayMesh, d: float) -> ArrayMesh:
	var some := lerpf(lerpf(1.0, 0.4, smoothstep(5.0, 11.5, d)), 0.16, smoothstep(22.0, 39.0, d))
	var ears := lerpf(1.0, 0.26, smoothstep(6.0, 39.0, d))
	var arrays := mesh.surface_get_arrays(0)
	var color: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var left := PackedInt32Array()
	for i in range(0, index.size(), 3):
		var c := color[index[i]]
		if c.r < (ears if c.a > 0.5 else some) + 0.0417:
			left.append_array(index.slice(i, i + 3))
	arrays[Mesh.ARRAY_INDEX] = left
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## Другая густота и дальность.
func grow(new_thick: float, new_full: float, new_reach: float) -> void:
	thick = new_thick
	full = new_full
	reach = new_reach
	_last = Vector3.INF


## Каждый кадр, после камеры.
func follow(camera: Camera3D) -> void:
	if not is_visible_in_tree() or not RenderingServer.get_rendering_device(): # без экрана отбирать нечем и незачем
		return
	var eye := camera.global_position
	var moved := eye.distance_squared_to(_last) >= 1.0
	if moved:
		_last = eye
		_list_jobs(Vector2(eye.x, eye.z))
	var r := Land.rect()
	var town := Town.RECT
	var p := PackedFloat32Array([eye.x, eye.y, eye.z, reach, r.position.x, r.position.y, r.size.x, r.size.y,
			town.x, town.y, town.z, town.w, _sight.x, _sight.y, _sight.z, _sight.w,
			Land.LOT.position.x, Land.LOT.position.y, Land.LOT.size.x, Land.LOT.size.y, full, thick, 0.0, 0.0])
	var planes := camera.get_frustum()
	for i: int in [0, 2, 3, 4, 5]: # без дальней
		p.append_array([planes[i].normal.x, planes[i].normal.y, planes[i].normal.z, planes[i].d])
	for s in STEPS:
		p.append_array([s[0], s[2], 0.0, 0.0])
	RenderingServer.call_on_render_thread(_pick.bind(p.to_byte_array(), _jobs.to_byte_array() if moved else PackedByteArray(), _jobs.size() / 4))


## Какие куски узора проверять: запас в метр — столько камера проедет до следующего раза.
func _list_jobs(at: Vector2) -> void:
	_jobs.resize(JOBS * 4)
	var o := 0
	var n := _pattern.size() / 4
	for j in range(floori((at.y - reach) / TILE), floori((at.y + reach) / TILE) + 1):
		for i in range(floori((at.x - reach) / TILE), floori((at.x + reach) / TILE) + 1):
			var from := Vector2(i, j) * TILE
			var d := maxf(at.distance_to(at.clamp(from, from + Vector2(TILE, TILE))) - 1.0, 0.0)
			if d > reach or not _grows(Vector2i(i, j)):
				continue
			var count := mini(ceili(n * thick * minf(1.0, pow(full / maxf(d, full), 1.05)) * (1.0 - smoothstep(reach * 0.6, reach, d))) + SIDE * SIDE, n)
			for k in range(0, mini(count, (JOBS - o / 4) * GROUP), GROUP):
				_jobs[o] = from.x
				_jobs[o + 1] = from.y
				_jobs[o + 2] = k
				_jobs[o + 3] = mini(GROUP, count - k)
				o += 4
	_jobs.resize(o)


## Есть ли в плитке суша.
func _grows(k: Vector2i) -> bool:
	if not _bounds.has(k):
		var top := -INF
		for b in 9:
			for a in 9:
				top = maxf(top, Land.height((k.x + a / 8.0) * TILE, (k.y + b / 8.0) * TILE))
		_bounds[k] = top >= -0.5 and Land.rect().intersects(Rect2(Vector2(k) * TILE, Vector2(TILE, TILE)))
	return _bounds[k]


func _start() -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		return
	_shader = _rd.shader_create_from_spirv((load("res://cover/grass_pick.glsl") as RDShaderFile).get_spirv())
	_pipeline = _rd.compute_pipeline_create(_shader)
	var bytes := _pattern.to_byte_array()
	var pattern := _rd.storage_buffer_create(bytes.size(), bytes)
	_job_buffer = _rd.storage_buffer_create(JOBS * 16)
	_params = _rd.storage_buffer_create((11 + STEPS.size()) * 16)
	var smooth := RDSamplerState.new()
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	var clamped := _rd.sampler_create(smooth)
	smooth.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	smooth.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	var tiled := _rd.sampler_create(smooth)
	var common: Array[RDUniform] = [_buffer(0, pattern), _buffer(1, _job_buffer), _buffer(2, _params)]
	for i in _maps.size():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.binding = 3 + i
		u.add_id(tiled if i == 2 else clamped)
		u.add_id(RenderingServer.texture_get_rd_texture(_maps[i]))
		common.append(u)
	var commands: Array[RDUniform] = []
	var packs: Array[RDUniform] = []
	for i in _nodes.size():
		var m := _nodes[i].multimesh.get_rid()
		_commands.append(RenderingServer.multimesh_get_command_buffer_rd_rid(m))
		commands.append(_buffer(i, _commands[i]))
		packs.append(_buffer(i, RenderingServer.multimesh_get_buffer_rd_rid(m)))
	_sets = [_rd.uniform_set_create(common, _shader, 0), _rd.uniform_set_create(commands, _shader, 1),
			_rd.uniform_set_create(packs, _shader, 2)]
	_rids = [pattern, _job_buffer, _params, clamped, tiled, _shader] # наборы и конвейер уходят вместе с ними


func _buffer(binding: int, id: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(id)
	return u


func _pick(params: PackedByteArray, jobs: PackedByteArray, groups: int) -> void:
	if jobs:
		_rd.buffer_update(_job_buffer, 0, jobs.size(), jobs)
	_rd.buffer_update(_params, 0, params.size(), params)
	for c in _commands:
		_rd.buffer_clear(c, 4, 4) # сколько рисовать
	if groups == 0:
		return
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	for i in _sets.size():
		_rd.compute_list_bind_uniform_set(list, _sets[i], i)
	_rd.compute_list_dispatch(list, groups, 1, 1)
	_rd.compute_list_end()


func _stop() -> void:
	for id in _rids:
		_rd.free_rid(id)
	_rids.clear()
