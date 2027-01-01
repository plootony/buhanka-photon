extends Node3D
## Все деревья карты: готовая расстановка trees/data/forest.bin (её делает trees/build/place.py) пачками по участкам.
## Три подробности и дальняя картинка; какую показать, решают шейдеры по расстоянию до камеры, смена — точками.

const DATA := "res://trees/data/"
const STEPS: Array[float] = [60.0, 110.0, 180.0] ## Где кончаются подробные, средние и простые модели, м; дальше картинки
const BLEND := 0.2 ## Ширина смены, доля расстояния. Узкую на ходу видно: дерево меняется рывком
const CELLS: Array[float] = [24.0, 48.0, 96.0, 48.0] ## Участок пачки: ближним мелкий, чтобы не гонять лишние вершины; последний — тень
const REACH: Array[float] = [1.0, 1.25, 1.5] ## Ручка «Подробность леса»: во сколько раз дальше эти рубежи
const ROW := 16 ## Чисел на дерево в расстановке
const TRUNK_HEIGHT := 5.0

var bare := false ## Без расстановки: только для trees/look.tscn
var info: Array = JSON.parse_string(FileAccess.get_file_as_string(DATA + "trees.json"))
var kinds: Array[String] = []

var _lods: Array = [0, 1, 2, 3] if Gfx.ultra else [1, 2] ## 3 — тень. В potato вблизи средние модели, теней нет
var _meshes: Array[Dictionary] = [] ## порода → {подробность: сетка}
var _quad := QuadMesh.new()
var _mats := {} ## подробность → материалы; 3 — дальняя картинка
var _nodes: Array[Array] = [] ## [пачка, подробность, радиус с запасом]
var _picker: Picker ## В ultra модели отбирает видеокарта, пачками по участкам остаются тени


func _ready() -> void:
	_make_meshes()
	Prefs.changed.connect(func(key: StringName) -> void:
		if key in [&"forest", &"shadows"]:
			_tune())
	if not bare:
		_plant()


func _make_meshes() -> void:
	var sets := {}
	for lod: int in _lods:
		var pair: Array[ShaderMaterial] = []
		for k: String in ["bark", "leaf", "leaf_soft"]:
			var m := ShaderMaterial.new()
			m.shader = load("res://trees/%s.gdshader" % k)
			m.set_shader_parameter(&"color_map", load(DATA + k.left(4) + "_color.res"))
			m.set_shader_parameter(&"bump_map", load(DATA + k.left(4) + "_bump.res"))
			pair.append(m)
		sets[lod] = pair
		if lod < 3: # тени от рубежей не зависят
			_mats[lod] = pair
	var far := ShaderMaterial.new()
	far.shader = load("res://trees/far.gdshader")
	var shade := ShaderMaterial.new()
	shade.shader = load("res://trees/shade.gdshader")
	var sizes := PackedVector2Array()
	var crowns: Array = JSON.parse_string(FileAccess.get_file_as_string(DATA + "crowns.json"))
	for row: Dictionary in info:
		kinds.append(row.name)
		sizes.append(Vector2(maxf(row.height + 0.8, row.reach * 2.0 + 0.4), row.reach)) # сторона — как frame() в build/assemble.gd
		var list := {}
		for lod: int in _lods:
			var mesh: Mesh = (load("%s%s_%d.res" % [DATA, row.name, mini(lod, 2)]) as Mesh)
			if lod == 3:
				list[lod] = _shade(mesh, _crown(crowns[kinds.size() - 1]), sets[lod][0], shade)
				continue
			mesh.surface_set_material(0, sets[lod][0])
			# мягкий край только у берёз: их плети тоньше точки. У густых крон он на ходу размазывает листья в штрихи:
			# прозрачное не пишет глубину, и TAA сдвигает его вместе с фоном
			mesh.surface_set_material(1, sets[lod][2 if lod < 2 and row.name.begins_with("birch") else 1])
			list[lod] = mesh
		_meshes.append(list)
	far.set_shader_parameter(&"color_map", load(DATA + "far_color.res"))
	far.set_shader_parameter(&"bump_map", load(DATA + "far_bump.res"))
	far.set_shader_parameter(&"size", sizes)
	if Gfx.ultra:
		shade.set_shader_parameter(&"leaf_map", load(DATA + "far_shade.res"))
		shade.set_shader_parameter(&"size", sizes)
		_picker = Picker.new()
		_picker.level = true
		_picker.layers = Mirror.DETAIL
		add_child(_picker)
		for i in info.size():
			_picker.kind([_meshes[i][0], _meshes[i][1], _meshes[i][2]], Vector2(info[i].reach, info[i].height))
	_mats[3] = [far]
	_quad.material = far
	_tune()


## Что бросает тень: ствол и сучья простой модели, крона — одной картинкой.
func _shade(model: Mesh, card: Array, bark: Material, crown: Material) -> Mesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, model.surface_get_arrays(0))
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, card)
	mesh.surface_set_material(0, bark)
	mesh.surface_set_material(1, crown)
	mesh.custom_aabb = (model as ArrayMesh).custom_aabb
	return mesh


## Картинка кроны без пустых клеток: в подробной карте теней она огромная, и пустое стоило половину. rows — build/assemble.gd: crowns.
func _crown(rows: Array) -> Array:
	var n := rows.size()
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var index := PackedInt32Array()
	for y in n + 1:
		for x in n + 1:
			uv.append(Vector2(x, y) / n)
			verts.append(Vector3(x, n - y, 0.0) / n)
			if x < n and y < n and int(rows[y]) >> x & 1:
				var v := y * (n + 1) + x
				index.append_array([v, v + 1, v + n + 1, v + 1, v + n + 2, v + n + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = index
	return arrays


func _show(lod: int) -> Vector4:
	var from := Vector2(-2, -1) if lod <= _lods[0] else Vector2(1.0 - BLEND, 1.0) * _step(lod - 1)
	var to := Vector2(1e6, 1e7) if lod == 3 else Vector2(1.0 - BLEND, 1.0) * _step(lod)
	return Vector4(from.x, from.y, to.x, to.y)


func _step(lod: int) -> float:
	return STEPS[lod] * REACH[Prefs.value(&"forest")]


## Расставить рубежи подробностей и теней заново.
func _tune() -> void:
	for lod: int in _mats:
		for m: ShaderMaterial in _mats[lod]:
			m.set_shader_parameter(&"show", _show(lod))
	for n in _nodes:
		_range(n[0], n[1], n[2])
	if _picker:
		for i in info.size():
			_picker.show_range(i, Vector4(0.0, _show(1).x, _show(2).x, 0.0), Vector4(_show(0).w, _show(1).w, _show(2).w, 0.0))


func _range(node: MultiMeshInstance3D, lod: int, radius: float) -> void:
	node.visibility_range_end = (Gfx.shadows().far if lod == 3 else _step(lod)) + radius
	node.visibility_range_begin = maxf(_step(lod - 1) * (1.0 - BLEND) - radius, 0.0) if lod > _lods[0] and lod < 3 else 0.0


func _batch(mesh: Mesh, data: PackedFloat32Array) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.multimesh = Gfx.batch(mesh, data)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Модели пачками: rows — порода и участок 24 м → строки деревьев. У каждой подробности свой размер участка.
func _models(rows: Dictionary) -> void:
	if _picker:
		for key: Vector3i in rows:
			_picker.add(key.x, rows[key])
	for lod: int in _lods:
		if _picker and lod < 3:
			continue
		var by := {}
		for key: Vector3i in rows:
			var step := int(CELLS[lod] / CELLS[0])
			var to := Vector3i(key.x, floori(key.y / float(step)), floori(key.z / float(step)))
			if not by.has(to):
				by[to] = []
			by[to].append(rows[key])
		for key: Vector3i in by:
			var data := PackedFloat32Array()
			for part: PackedFloat32Array in by[key]:
				data.append_array(part)
			var node := _batch(_meshes[key.x][lod], data)
			var radius := _radius(data) + 9.0
			if lod == 3:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			else:
				node.layers = Mirror.DETAIL
			_range(node, lod, radius)
			_nodes.append([node, lod, radius])
			add_child(node)


func _radius(data: PackedFloat32Array) -> float:
	var low := Vector3.INF
	var top := -Vector3.INF
	for i in range(0, data.size(), ROW):
		var p := Vector3(data[i + 3], data[i + 7], data[i + 11])
		low = low.min(p)
		top = top.max(p)
	return (top - low).length() * 0.5


func _plant() -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + "forest.json"))
	var all := FileAccess.get_file_as_bytes(DATA + "forest.bin").to_float32_array()
	var rows := {}
	for run: Array in plan.near:
		var i := int(run[0]) * ROW
		_add(rows, int(run[2]), all.slice(i, i + int(run[1]) * ROW))
	_models(rows)
	var trunks: Array[int] = []
	for run: Array in plan.near: # твёрдые все, до которых можно дойти: дальше стены (surface.gd: EDGE)
		trunks.append_array(range(int(run[0]), int(run[0] + run[1])))
	_solid(all, trunks)
	for run: Array in plan.far:
		var data := all.slice(int(run[0]) * ROW, int(run[0] + run[1]) * ROW)
		var node := _batch(_quad, data)
		var box := AABB(Vector3(data[3], data[7], data[11]), Vector3.ZERO)
		for i in range(1, int(run[1])):
			box = box.expand(Vector3(data[i * ROW + 3], data[i * ROW + 7], data[i * ROW + 11]))
		node.custom_aabb = box.grow(12.0).expand(box.position + Vector3(0, box.size.y + 26.0, 0))
		add_child(node)


func _add(rows: Dictionary, k: int, part: PackedFloat32Array) -> void:
	var key := Vector3i(k, floori(part[3] / CELLS[0]), floori(part[11] / CELLS[0]))
	if rows.has(key):
		part = rows[key] + part
	rows[key] = part


## Стволы: цилиндры, одно тело на 64 соседних.
func _solid(all: PackedFloat32Array, list: Array) -> void:
	var body: StaticBody3D
	for n in list.size():
		if n % 64 == 0:
			body = StaticBody3D.new()
			body.collision_mask = 0
			add_child(body)
		var i := int(list[n]) * ROW
		var row: Dictionary = info[roundi(all[i + 15] * 32.0)]
		var size := Vector3(all[i], all[i + 4], all[i + 8]).length()
		var shape := CylinderShape3D.new()
		shape.radius = maxf(row.trunk * size, 0.05)
		shape.height = minf(TRUNK_HEIGHT, row.height * 0.8)
		var id := body.create_shape_owner(body)
		body.shape_owner_add_shape(id, shape)
		body.shape_owner_set_transform(id, Transform3D(Basis(), Vector3(all[i + 3], all[i + 7] + shape.height * 0.5 - 0.3, all[i + 11])))


## Свои деревья из других частей игры (двор городка): тот же вид, смена подробностей и ветер, что у леса.
##   trees.plant([["birch_a", Transform3D(Basis(Vector3.UP, 1.3).scaled(Vector3.ONE * 0.9), Vector3(x, y, z))], …])
## Места — в мировых осях, y — земля. Размер 0,6–1,25.
## Породы: birch_a b c, birch_bare 15–18 м; broad_a b c 13–16; young_a b c 3–7; spruce_a b c 15–21, spruce_young 6; pine_a b 15–18.
## Стволы твёрдые, если solid. Одно место для проверки вблизи — trees/look.tscn.
func plant(list: Array, solid := true) -> void:
	var by := {}
	var all := PackedFloat32Array()
	for n in list.size():
		var k := kinds.find(list[n][0])
		assert(k >= 0, "нет такой породы: %s" % list[n][0])
		var t: Transform3D = list[n][1]
		var b := t.basis
		var o := t.origin
		var seed := fposmod(sin(o.x * 12.9898 + o.z * 78.233) * 43758.5, 1.0)
		var row := PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
				0.16 + 0.74 * seed, fposmod(seed * 7.7, 1.0), 0.85 + 0.3 * fposmod(seed * 13.3, 1.0), k / 32.0])
		_add(by, k, row)
		all.append_array(row)
	_models(by)
	if all.is_empty():
		return
	var far := _batch(_quad, all)
	far.custom_aabb = far.multimesh.get_aabb().grow(26.0)
	add_child(far)
	if solid:
		_solid(all, range(list.size()))
