class_name Scatter
extends Node3D
## Предметы на своих местах (кусты, камыш, камни, листья на дороге), собранные в ячейки. Ячейка целиком меняет сетку по расстоянию
## до своего ближнего края; к этому порогу шейдер уже убрал лишние листья, поэтому подмены не видно.

const STEPS: Array[float] = [0.0, 15.0, 50.0, 110.0]

var cell: float
var reach: float
var share := 1.0 ## Во сколько раз ближе всё это пропадает
var layers := 1
var shadow_to := 60.0 ## Дальше теней нет

var _items := {} ## [Vector2i, вид] → PackedFloat32Array
var _cells: Array = [] ## [низ-лево, верх-право, узел, [MultiMesh по уровням], материал тени]
var _last := Vector3.INF


func _init(cell_size: float, far: float) -> void:
	cell = cell_size
	reach = far
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func put(kind: int, t: Transform3D, custom := Color(0, 0, 0, 0)) -> void:
	if layers == Mirror.HIDDEN and custom.a == 0.0 and (Town.blocks(t.origin) or Land.lot(t.origin.x, t.origin.z) > 0.2):
		return
	var c := Vector2i(floori(t.origin.x / cell), floori(t.origin.z / cell))
	var key := Vector3i(c.x, c.y, kind)
	if not _items.has(key):
		_items[key] = PackedFloat32Array()
	var o := t.origin
	var b := t.basis
	_items[key].append_array([b.x.x, b.y.x, b.z.x, o.x - c.x * cell, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z - c.y * cell, custom.r, custom.g, custom.b, custom.a])


## kinds[вид] = [сетки по уровням, материал, материал тени или ничего: с ним вблизи тень бросает сетка второго уровня]. Вызвать один раз, когда всё расставлено.
func build(kinds: Array) -> void:
	for key: Vector3i in _items:
		var buf: PackedFloat32Array = _items[key]
		var sets: Array[MultiMesh] = []
		for mesh: Mesh in kinds[key.z][0]:
			sets.append(Gfx.batch(mesh, buf) if mesh else null)
		var node := MultiMeshInstance3D.new()
		node.material_override = kinds[key.z][1]
		node.layers = layers
		node.position = Vector3(key.x, 0, key.y) * cell
		node.visible = false
		add_child(node)
		_cells.append([Vector2(key.x, key.y) * cell, Vector2(key.x + 1, key.y + 1) * cell, node, sets, kinds[key.z][2] if kinds[key.z].size() > 2 else null])
	_items.clear()


## Перебрать ячейки в следующем кадре, даже если камера стоит.
func refresh() -> void:
	_last = Vector3.INF


func follow(eye: Vector3) -> void:
	if eye.distance_squared_to(_last) < 4.0:
		return
	_last = eye
	var at := Vector2(eye.x, eye.z)
	for c: Array in _cells:
		var d := at.distance_to(at.clamp(c[0], c[1]))
		var node: MultiMeshInstance3D = c[2]
		node.visible = d < reach * share
		if not node.visible:
			continue
		var sets: Array[MultiMesh] = c[3]
		var l := mini(maxi(0 if Gfx.ultra else 1, 3 if d >= STEPS[3] else 2 if d >= STEPS[2] else 1 if d >= STEPS[1] else 0), sets.size() - 1)
		if node.multimesh != sets[l]:
			node.multimesh = sets[l]
		var light: bool = l == 0 and c[4] != null
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if d < shadow_to * share and not light else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if light and node.get_child_count() == 0:
			var dark := MultiMeshInstance3D.new()
			dark.multimesh = sets[1]
			dark.material_override = c[4]
			dark.layers = layers
			dark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			node.add_child(dark)
		elif not light and node.get_child_count() > 0:
			node.get_child(0).free()
