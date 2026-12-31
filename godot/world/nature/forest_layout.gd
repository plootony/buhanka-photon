class_name ForestLayout
extends RefCounted
## Расстановка леса из одного числа. Лес поделён на клетки, у каждой клетки свой генератор, его число выводится из seed и номера клетки.
## Спор двух близких деревьев решает их жребий, а он известен заранее. Поэтому участки можно строить в любом порядке и по одному:
## результат тот же. От графики, времени и глобального randf() здесь ничего не зависит.

const TILE := 25.0 ## Участок, м: одна пачка отрисовки и одно тело столкновений
const TREE_CELL := 2.5
const TREE_GAP := 2.3 ## Ближе деревья не стоят
const LOW_CELL := 4.0 ## Кусты и молодняк
const FILL := 0.5 ## Общая густота деревьев: больше — чаще лес
const DEAD_CELL := 9.0 ## Пни, брёвна, камни
const GLADE := Vector2(3.0, 11.0) ## Опушка вокруг площадки полос: на этих метрах от неё лес набирает густоту
const DRIVE := 2.3 ## Полоса над дорогой, куда ветки не заходят, от оси, м


class Item:
	var kind: ForestPlants.Kind
	var variant := 0
	var at: Transform3D ## Для модели: основание на земле
	var tint := 0.5 ## Оттенок 0..1
	var radius := 0.0 ## Столкновение, 0 — нет
	var length := 0.0
	var body: Transform3D ## Центр формы столкновения


var tiles := {} ## Vector2i -> Array[Item]
var _ground: ForestGround
var _seed := 0
var _dense := FastNoiseLite.new()
var _sort := FastNoiseLite.new()
var _trees := {} ## Клетка -> [x, z, жребий, вид, остаток] или null


func _init(ground: ForestGround, forest_seed: int, whole := true) -> void:
	_ground = ground
	_seed = forest_seed
	_dense.seed = forest_seed & 0xFFFF
	_dense.frequency = 0.022
	_dense.fractal_octaves = 2
	_sort.seed = (forest_seed & 0xFFFF) + 77
	_sort.frequency = 0.013
	_sort.fractal_octaves = 2
	if whole:
		var seen := ForestGround.LAND.grow(ForestGround.APRON)
		for tz in range(floori(seen.position.y / TILE), ceili(seen.end.y / TILE)):
			for tx in range(floori(seen.position.x / TILE), ceili(seen.end.x / TILE)):
				build_tile(Vector2i(tx, tz))


## Построить участок. Соседние для этого не нужны.
func build_tile(tile: Vector2i) -> Array:
	var items: Array[Item] = []
	var from := Vector2(tile) * TILE
	_scan(from, TREE_CELL, _tree_in.bind(items, from))
	_scan(from, LOW_CELL, _low_in.bind(items, from))
	_scan(from, DEAD_CELL, _dead_in.bind(items, from))
	tiles[tile] = items
	return items


## Сколько растений этих видов на участке карты.
func count(kinds: Array, area := ForestGround.LAND) -> int:
	var n := 0
	for items: Array in tiles.values():
		for item: Item in items:
			if item.kind in kinds and area.has_point(Vector2(item.at.origin.x, item.at.origin.z)):
				n += 1
	return n


## Отпечаток леса: совпал у двух компьютеров — лес у них один.
func fingerprint() -> int:
	var sum := 0
	for tile: Vector2i in tiles:
		var line := _mix(tile.x * 73856093 ^ tile.y * 19349663)
		for item: Item in tiles[tile]:
			for v: Vector3 in [item.at.origin, item.at.basis.x, item.at.basis.z]:
				line = _mix(line ^ (roundi(v.x * 1000.0) * 1000003 + roundi(v.y * 1000.0) * 10007 + roundi(v.z * 1000.0)))
			line = _mix(line ^ (item.kind * 16 + item.variant))
		sum ^= line  # от порядка участков не зависит
	return sum


## Густота 0..1: чаща, прогалина, опушка у дороги.
func density(x: float, z: float) -> float:
	var d := smoothstep(-0.34, 0.12, _dense.get_noise_2d(x, z))
	return d * (1.0 - _ground.clearing(x, z)) * (1.0 - glade(x, z))


## Поляна полигона: 1 — деревьев нет, к 0 лес постепенно густеет.
static func glade(x: float, z: float) -> float:
	return 1.0 - smoothstep(GLADE.x, GLADE.y, ProvingLanes.outside(x - ProvingLanes.AT.x, z))


## Сырость 0..1: в сырых местах ели, на сухих сосны.
func damp(x: float, z: float) -> float:
	return clampf(0.5 + _sort.get_noise_2d(x, z) * 1.6, 0.0, 1.0)


# --- жребий ---------------------------------------------------------------

## Перемешивание битов (splitmix64). Своё, чтобы не зависеть от hash() движка.
static func _mix(v: int) -> int:
	v = (v ^ ((v >> 30) & 0x3FFFFFFFF)) * -4658895280553007687
	v = (v ^ ((v >> 27) & 0x1FFFFFFFFF)) * -7723592293110705685
	return v ^ ((v >> 31) & 0x1FFFFFFFF)


func _dice(layer: int, cell: Vector2i) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix(_mix(_mix(_seed + layer * 7919) ^ (cell.x + 100000)) ^ ((cell.y + 100000) << 20))
	return rng


## Все клетки, которые задевают участок. Растение попадает в участок по своему месту, а не по клетке.
func _scan(from: Vector2, size: float, visit: Callable) -> void:
	for cz in range(floori(from.y / size), floori((from.y + TILE) / size) + 1):
		for cx in range(floori(from.x / size), floori((from.x + TILE) / size) + 1):
			visit.call(Vector2i(cx, cz))


static func _inside(x: float, z: float, from: Vector2) -> bool:
	return x >= from.x and z >= from.y and x < from.x + TILE and z < from.y + TILE


# --- деревья --------------------------------------------------------------

## Кандидат клетки: место, жребий, вид. null — в клетке пусто.
func _candidate(cell: Vector2i) -> Variant:
	if _trees.has(cell):
		return _trees[cell]
	var rng := _dice(1, cell)
	var x := (cell.x + rng.randf()) * TREE_CELL
	var z := (cell.y + rng.randf()) * TREE_CELL
	var luck := rng.randf()
	var keep := rng.randf()
	var pick := rng.randf()
	var out: Variant = null
	var thick := density(x, z)
	if keep < thick * FILL + 0.03 * (1.0 - _ground.clearing(x, z)):
		var kind := _species(pick, thick, damp(x, z), absf(_ground.road.nearest(x, z).x))
		var variant := rng.randi_range(0, ForestPlants.SIZES[kind].size() - 1)
		var size := rng.randf_range(0.8, 1.2)
		if _is_free(x, z, ForestPlants.SIZES[kind][variant].wide * size):
			out = [x, z, luck, kind, variant, size, rng]
	_trees[cell] = out
	return out


## Берёзы — на опушках и прогалинах, ели — в сырой чаще, сосны — на сухом.
static func _species(pick: float, thick: float, wet: float, from_road: float) -> ForestPlants.Kind:
	var birch := 0.35 + 0.9 * (1.0 - thick) + 0.4 * (1.0 - smoothstep(4.0, 14.0, from_road))
	var spruce := 1.5 * wet * wet * thick
	var pine := 1.1 * (1.0 - wet) + 0.15
	pick *= birch + spruce + pine
	return ForestPlants.Kind.BIRCH if pick < birch else ForestPlants.Kind.SPRUCE if pick < birch + spruce else ForestPlants.Kind.PINE


## Ветки не свисают над проездом, площадками, полосами полигона и грязью.
func _is_free(x: float, z: float, wide: float) -> bool:
	var side := DRIVE + maxf(wide, 0.9)
	if absf(_ground.road.nearest(x, z).x) < side or ProvingLanes.outside(x - ProvingLanes.AT.x, z) < wide:
		return false
	var spur := _ground.spur_at(x, z)
	if spur.y > 0.0 and absf(spur.x) < side:
		return false
	var clear := _ground.clearing(x, z) > 0.05
	return not clear and _ground.mud_depth(x, z) <= 0.0


func _tree_in(cell: Vector2i, items: Array[Item], from: Vector2) -> void:
	var me: Variant = _candidate(cell)
	if me == null or not _inside(me[0], me[1], from):
		return
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var other: Variant = null if dx == 0 and dz == 0 else _candidate(cell + Vector2i(dx, dz))
			if other != null and other[2] > me[2] and Vector2(me[0] - other[0], me[1] - other[1]).length_squared() < TREE_GAP * TREE_GAP:
				return
	var kind: ForestPlants.Kind = me[3]
	var size: float = me[5]
	var rng: RandomNumberGenerator = me[6]
	var state := rng.state
	var lean := Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.05))
	var item := _put(kind, me[4], me[0], me[1], lean * Basis(Vector3.UP, rng.randf() * TAU), size)
	item.tint = rng.randf()
	rng.state = state  # кандидат общий для соседей: второй раз даст то же самое
	var info: Dictionary = ForestPlants.SIZES[kind][me[4]]
	_solid(item, info.r * size, ForestPlants.TRUNK_TOP + ForestPlants.TRUNK_ROOT)
	item.body = Transform3D(lean, item.at.origin + lean.y * (ForestPlants.TRUNK_TOP - ForestPlants.TRUNK_ROOT) * 0.5)
	items.append(item)


func _put(kind: ForestPlants.Kind, variant: int, x: float, z: float, turn: Basis, size: float) -> Item:
	var item := Item.new()
	item.kind = kind
	item.variant = variant
	item.at = Transform3D(turn.scaled(Vector3.ONE * size), Vector3(x, _ground.height(x, z), z))
	return item


## Столкновение нужно только там, куда можно дойти.
func _solid(item: Item, radius: float, length: float) -> void:
	if ForestGround.LAND.grow(-0.5).has_point(Vector2(item.at.origin.x, item.at.origin.z)):
		item.radius = radius
		item.length = length


# --- подлесок, пни, брёвна, камни -----------------------------------------

func _low_in(cell: Vector2i, items: Array[Item], from: Vector2) -> void:
	var rng := _dice(2, cell)
	var x := (cell.x + rng.randf()) * LOW_CELL
	var z := (cell.y + rng.randf()) * LOW_CELL
	if not _inside(x, z, from):
		return
	var d := absf(_ground.road.nearest(x, z).x)
	# Больше всего на опушке и у дороги, в чаще мало
	var edge := maxf(1.0 - absf(density(x, z) - 0.45) * 2.0, 0.8 * (1.0 - smoothstep(6.0, 14.0, d)))
	if rng.randf() > 0.1 + 0.5 * edge:
		return
	var kind := ForestPlants.Kind.BUSH if rng.randf() < 0.55 else ForestPlants.Kind.YOUNG
	var variant := rng.randi_range(0, 1)
	var size := rng.randf_range(0.8, 1.2)
	if _is_free(x, z, ForestPlants.SIZES[kind][variant].wide * size):
		var item := _put(kind, variant, x, z, Basis(Vector3.UP, rng.randf() * TAU), size)
		item.tint = rng.randf()
		items.append(item)


func _dead_in(cell: Vector2i, items: Array[Item], from: Vector2) -> void:
	var rng := _dice(3, cell)
	var x := (cell.x + rng.randf()) * DEAD_CELL
	var z := (cell.y + rng.randf()) * DEAD_CELL
	if not _inside(x, z, from) or rng.randf() > 0.6:
		return
	var pick := rng.randf()
	var kind := ForestPlants.Kind.STUMP if pick < 0.35 else ForestPlants.Kind.LOG if pick < 0.6 else ForestPlants.Kind.ROCK
	var variant := rng.randi_range(0, ForestPlants.SIZES[kind].size() - 1)
	var info: Dictionary = ForestPlants.SIZES[kind][variant]
	var size := rng.randf_range(0.8, 1.2)
	var yaw := rng.randf() * TAU
	if not _is_free(x, z, info.wide * size):
		return
	var item: Item
	if kind == ForestPlants.Kind.LOG:
		# Бревно лежит на двух концах, модель вытянута вдоль своей оси X
		var half: float = info.h * size * 0.5
		var along := Vector3(cos(yaw), 0, sin(yaw)) * half * 0.8
		var a := Vector3(x, 0, z) - along
		var b := Vector3(x, 0, z) + along
		a.y = _ground.height(a.x, a.z)
		b.y = _ground.height(b.x, b.z)
		var side := (b - a).normalized()
		var turn := Basis(side, Vector3.UP.cross(side).cross(side).normalized() * -1.0, Vector3.ZERO)
		turn.z = turn.x.cross(turn.y)
		item = _put(kind, variant, x, z, turn, size)
		var top: float = info.r * size * 0.75
		item.at.origin.y = maxf((a.y + b.y) * 0.5, _ground.height(x, z) - 0.1) + top
		_solid(item, info.r * size, half * 2.0)
		item.body = Transform3D(turn * Basis(Vector3.BACK, PI * 0.5), item.at.origin)
	else:
		item = _put(kind, variant, x, z, Basis(Vector3.UP, yaw), size)
		var r: float = info.r * size
		if kind == ForestPlants.Kind.STUMP:
			_solid(item, r, info.h * size + 0.3)
			item.body = Transform3D(Basis(), item.at.origin + Vector3.UP * (info.h * size - 0.3) * 0.5)
		elif r >= ForestPlants.ROCK_MIN:
			_solid(item, r, 0.0)
			item.body = Transform3D(Basis(), item.at.origin + Vector3.UP * (info.h * size - r))
	item.tint = rng.randf()
	items.append(item)
