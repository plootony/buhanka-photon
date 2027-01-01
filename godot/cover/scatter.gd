class_name Scatter
extends Node3D
## Предметы на своих местах (кусты, камыш, камни, листья на дороге), собранные в ячейки. Вдали ячейка — одна пачка и меняет сетку целиком
## по расстоянию до своего ближнего края. Вблизи (ultra) каждый предмет сам по себе: сетка — по его расстоянию, за кадром он не рисуется.
## К порогам шейдер уже убрал лишние листья, поэтому подмены не видно.

const STEPS: Array[float] = [0.0, 16.5, 51.0, 111.0] ## Пороги шейдера и запас: камера успевает проехать STEP до следующей проверки
const STEP := 1.0
const FRAMES := 8 ## За столько кадров проверяются все ячейки: разом — рывок
const SPLIT := 53.0 ## Ближе этого ячейка разобрана на предметы

var cell: float
var reach: float
var share := 1.0 ## Во сколько раз ближе всё это пропадает
var layers := 1
var shadow_to := 60.0 ## Дальше теней нет
var split := true ## Разбирать ли ближние ячейки
var shade := false ## Здесь одни тени: сами предметы рисует Picker. Сетки — с подробности 1, каждая со своим материалом тени

var _items := {} ## [Vector2i, вид] → PackedFloat32Array
var _places := {} ## То же → Array[Transform3D]
var _squares: Array[Square] = []
var _at := {} ## Vector2i → Square
var _lit: Array[Square] = [] ## Показанные: только у теней
var _last := Vector3.INF
var _turn := FRAMES ## Какая доля ячеек проверяется в этом кадре


class Square: ## Все предметы ячейки
	var from: Vector2
	var to: Vector2
	var packs: Array[Pack] = []
	var shown := false
	var near := false


class Pack: ## Предметы одного вида в ячейке
	var node: MultiMeshInstance3D
	var sets: Array[MultiMesh] = [] ## По уровням
	var meshes: Array
	var places: Array[Transform3D] = [] ## От угла ячейки. У пачки их не спросить: ответа пришлось бы ждать от видеокарты
	var mats: Array ## Материал, а у теней — по одному на уровень
	var singles: Array[MeshInstance3D] = []
	var looks := PackedInt32Array() ## Какими они сейчас одеты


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
	_places.get_or_add(key, [] as Array[Transform3D]).append(Transform3D(b, o - Vector3(c.x, 0, c.y) * cell))
	_items[key].append_array([b.x.x, b.y.x, b.z.x, o.x - c.x * cell, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z - c.y * cell, custom.r, custom.g, custom.b, custom.a])


## Все предметы вида в осях мира, по 16 чисел. Спрашивать до build().
func rows(kind: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for key: Vector3i in _items:
		if key.z == kind:
			var part: PackedFloat32Array = _items[key].duplicate()
			for i in range(0, part.size(), 16):
				part[i + 3] += key.x * cell
				part[i + 11] += key.y * cell
			out.append_array(part)
	return out


## kinds[вид] = [сетки по уровням, материал (у теней — материалы по уровням)]. Вызвать один раз, когда всё расставлено.
func build(kinds: Array) -> void:
	split = split and Gfx.ultra and not shade
	for key: Vector3i in _items:
		var c := Vector2i(key.x, key.y)
		if not _at.has(c):
			var q := Square.new()
			q.from = Vector2(c) * cell
			q.to = q.from + Vector2(cell, cell)
			_at[c] = q
			_squares.append(q)
		var p := Pack.new()
		p.meshes = kinds[key.z][0]
		p.places = _places[key]
		p.mats = kinds[key.z].slice(1)
		for mesh: Mesh in p.meshes:
			p.sets.append(Gfx.batch(mesh, _items[key]) if mesh else null)
		p.node = MultiMeshInstance3D.new()
		p.node.material_override = kinds[key.z][1]
		p.node.layers = layers
		if shade:
			p.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		p.node.position = Vector3(key.x, 0, key.y) * cell
		p.node.visible = false
		add_child(p.node)
		_at[c].packs.append(p)
	_items.clear()
	_places.clear()


## Перебрать ячейки в следующем кадре, даже если камера стоит.
func refresh() -> void:
	_last = Vector3.INF


func follow(eye: Vector3) -> void:
	var moved := eye.distance_squared_to(_last)
	if shade:
		if moved >= STEP * STEP:
			_last = eye
			_check_shade(Vector2(eye.x, eye.z))
		return
	if moved > 400.0: # перенесли — сразу всё
		_last = eye
		_turn = FRAMES
		_check(eye, 0, 1)
		return
	if _turn == FRAMES:
		if moved < STEP * STEP:
			return
		_last = eye
		_turn = 0
	_check(eye, _turn, FRAMES)
	_turn += 1


## Ячейки from, from + step, from + 2 step…
func _check(eye: Vector3, from: int, step: int) -> void:
	var at := Vector2(eye.x, eye.z)
	for k in range(from, _squares.size(), step):
		var q := _squares[k]
		var d := at.distance_to(at.clamp(q.from, q.to))
		var show := d < reach * share
		if not show and not q.shown:
			continue
		q.shown = show
		var near := show and split and d < SPLIT
		if near != q.near:
			q.near = near
			for p in q.packs:
				_part(p, near)
		var l := maxi(0 if Gfx.ultra else 1, _level(d))
		for p in q.packs:
			if near:
				for i in p.singles.size():
					var far := eye.distance_to(p.singles[i].position)
					var look := mini(_level(far), p.meshes.size() - 1) * 2 + int(far < shadow_to * share)
					if look != p.looks[i]:
						p.looks[i] = look
						_dress(p.singles[i], p, look >> 1, look & 1)
				continue
			p.node.visible = show
			if show:
				var set_ := p.sets[mini(l, p.sets.size() - 1)]
				if p.node.multimesh != set_:
					p.node.multimesh = set_
				p.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if d < shadow_to * share else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Тени недалеко, а ячейки мелкие: смотрим только ближние, зато все сразу.
func _check_shade(at: Vector2) -> void:
	var far := reach * share
	var was := _lit
	_lit = []
	var low := Vector2i(((at - Vector2(far, far)) / cell).floor())
	var top := Vector2i(((at + Vector2(far, far)) / cell).floor())
	for j in range(low.y, top.y + 1):
		for i in range(low.x, top.x + 1):
			var q: Square = _at.get(Vector2i(i, j))
			if q == null:
				continue
			var d := at.distance_to(at.clamp(q.from, q.to))
			if d >= far:
				continue
			_lit.append(q)
			var l := _level(d)
			for p in q.packs:
				var set_ := p.sets[mini(l, p.sets.size() - 1)]
				if p.node.multimesh != set_:
					p.node.multimesh = set_
					p.node.material_override = p.mats[mini(l, p.mats.size() - 1)]
				p.node.visible = true
	for q in was:
		if not q in _lit:
			for p in q.packs:
				p.node.visible = false


func _level(d: float) -> int:
	return 3 if d >= STEPS[3] else 2 if d >= STEPS[2] else 1 if d >= STEPS[1] else 0


## Разобрать пачку на предметы или собрать обратно. Одинаковые предметы видеокарта всё равно получает вместе.
func _part(p: Pack, near: bool) -> void:
	if not near:
		for one in p.singles:
			one.queue_free()
		p.singles.clear()
		return
	p.node.visible = false
	for place in p.places:
		var one := MeshInstance3D.new()
		one.material_override = p.node.material_override
		one.layers = layers
		one.transform = p.node.transform * place
		add_child(one)
		p.singles.append(one)
	p.looks.resize(p.singles.size())
	p.looks.fill(-1)


func _dress(one: MeshInstance3D, p: Pack, l: int, cast: bool) -> void:
	one.mesh = p.meshes[l]
	one.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
