class_name Picker
extends Node3D
## Деревья и кусты, которые отбирает сама видеокарта (pick.glsl): каждый кадр рисуется только то, что в кадре, и каждый предмет — своей
## подробностью. Вместо тысяч пачек по участкам — по одной на породу и подробность. Тени не бросает: в неё нужно и то, что за спиной.

const LODS := 4

var layers := 1
var level := false ## Расстояние до предмета без высоты: как считает его шейдер
var _kinds: Array[Kind] = []
var _built := false
# Только в потоке отрисовки
var _rd: RenderingDevice
var _shader: RID
var _pipe: RID
var _rows: RID
var _params: RID
var _idle: RID ## Вместо недостающих подробностей
var _common: RID


class Kind:
	var meshes: Array ## По подробностям, не больше LODS
	var size: Vector2 ## Вылет и высота, м
	var material: Material
	var rows := PackedFloat32Array()
	var from := Vector4()
	var to := Vector4()
	var share := 0.0
	var nodes: Array[MultiMeshInstance3D] = []
	var clear := PackedByteArray()
	var push := PackedByteArray()
	var packs: RID


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 950 # после камеры


## Завести породу, номера по порядку. material — вместо материалов сетки.
func kind(meshes: Array, size: Vector2, material: Material = null) -> void:
	var k := Kind.new()
	k.meshes = meshes
	k.size = size
	k.material = material
	_kinds.append(k)


## Предметы: по 16 чисел, как в Gfx.batch.
func add(k: int, rows: PackedFloat32Array) -> void:
	_kinds[k].rows.append_array(rows)
	_built = false


## Подробности породы видны от from до to метров. share > 0 — у каждого предмета своя дальность (четвёртое из его данных), эта её доля.
func show_range(k: int, from: Vector4, to: Vector4, share := 0.0) -> void:
	_kinds[k].from = from
	_kinds[k].to = to
	_kinds[k].share = share
	_fill_push()


func _exit_tree() -> void:
	RenderingServer.call_on_render_thread(_stop)
	_built = false


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not is_visible_in_tree() or not RenderingServer.get_rendering_device(): # без экрана отбирать нечем и незачем
		return
	if not _built:
		_build()
	var eye := camera.global_position
	var p := PackedFloat32Array([eye.x, eye.y, eye.z, 0.0])
	var planes := camera.get_frustum()
	for i: int in [0, 2, 3, 4, 5]: # без дальней
		p.append_array([planes[i].normal.x, planes[i].normal.y, planes[i].normal.z, planes[i].d])
	RenderingServer.call_on_render_thread(_pick.bind(p.to_byte_array()))


func _build() -> void:
	_built = true
	for k in _kinds:
		for n in k.nodes:
			n.queue_free()
		k.nodes.clear()
		for mesh: Mesh in k.meshes if k.rows else []:
			var m := MultiMesh.new()
			m.mesh = mesh
			RenderingServer.multimesh_allocate_data(m.get_rid(), k.rows.size() / 16, RenderingServer.MULTIMESH_TRANSFORM_3D, false, true, true)
			var node := MultiMeshInstance3D.new()
			node.multimesh = m
			node.material_override = k.material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.layers = layers
			node.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5) # всё лишнее уже отобрано
			add_child(node)
			k.nodes.append(node)
	_fill_push()
	RenderingServer.call_on_render_thread(_stop)
	RenderingServer.call_on_render_thread(_start)


func _fill_push() -> void:
	var first := 0
	for k in _kinds:
		var count := k.rows.size() / 16
		for n: int in [0, count]:
			var push := PackedFloat32Array([k.from.x, k.from.y, k.from.z, k.from.w, k.to.x, k.to.y, k.to.z, k.to.w]).to_byte_array()
			push.append_array(PackedInt32Array([first, n, (k.meshes[0] as Mesh).get_surface_count()]).to_byte_array())
			push.append_array(PackedFloat32Array([float(level), k.size.x, k.size.y, k.share]).to_byte_array())
			if n == 0:
				k.clear = push
			k.push = push
		first += count


func _start() -> void:
	_rd = RenderingServer.get_rendering_device()
	_shader = _rd.shader_create_from_spirv((load("res://trees/pick.glsl") as RDShaderFile).get_spirv())
	_pipe = _rd.compute_pipeline_create(_shader)
	var all := PackedFloat32Array()
	for k in _kinds:
		all.append_array(k.rows)
	var bytes := all.to_byte_array()
	_idle = _rd.storage_buffer_create(64)
	_params = _rd.storage_buffer_create(16 * 6)
	_rows = _rd.storage_buffer_create(maxi(bytes.size(), 64), bytes)
	_common = _rd.uniform_set_create([_buffer(0, _rows), _buffer(1, _params)], _shader, 0)
	for k in _kinds:
		if k.nodes.is_empty():
			continue
		var list: Array[RDUniform] = []
		for i in LODS:
			var m := k.nodes[i].multimesh.get_rid() if i < k.nodes.size() else RID()
			list.append(_buffer(i, RenderingServer.multimesh_get_command_buffer_rd_rid(m) if m.is_valid() else _idle))
			list.append(_buffer(i + LODS, RenderingServer.multimesh_get_buffer_rd_rid(m) if m.is_valid() else _idle))
		k.packs = _rd.uniform_set_create(list, _shader, 1)


func _buffer(binding: int, id: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(id)
	return u


func _pick(params: PackedByteArray) -> void:
	_rd.buffer_update(_params, 0, params.size(), params)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipe)
	_rd.compute_list_bind_uniform_set(list, _common, 0)
	for clear: bool in [true, false]:
		for k in _kinds:
			if k.nodes:
				_rd.compute_list_bind_uniform_set(list, k.packs, 1)
				_rd.compute_list_set_push_constant(list, k.clear if clear else k.push, k.push.size())
				_rd.compute_list_dispatch(list, 1 if clear else ceili(k.rows.size() / 16.0 / 64.0), 1, 1)
		if clear:
			_rd.compute_list_add_barrier(list)
	_rd.compute_list_end()


func _stop() -> void:
	if _rd:
		for id: RID in [_rows, _params, _idle, _shader]: # наборы и конвейер уходят вместе с ними
			_rd.free_rid(id)
		_rd = null
