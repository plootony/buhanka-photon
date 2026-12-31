class_name ForestGround
extends StaticBody3D
## Земля игры: лес с грунтовой дорогой, а восточнее, за просекой, — поляна с полосами полигона (proving_lanes.gd).
## Высоты считаются один раз в сетку с шагом CELL. Из неё берут всё: столкновения, меш и height(), поэтому они совпадают точно.
## Рельеф и дорога у куска всегда одни, а деревья зависят от forest_seed.

const LAND := Rect2(-100.0, -100.0, 360.0, 200.0) ## Карта (x, z), м. По краю — невидимые стены. Стороны кратны куску меша
const CELL := 0.5
const NX := int(LAND.size.x / CELL) + 1 ## Точек сетки по x и по z
const NZ := int(LAND.size.y / CELL) + 1

## Поверхности: x = сцепление, y = сопротивление качению (доля веса)
const ROAD := Vector2(0.95, 0.02)
const DIRT := Vector2(0.88, 0.026)
const GRASS := Vector2(0.82, 0.04)
const MUD := Vector2(0.58, 0.03) ## Мокрая глина на дне низины и котлована; сама грязь — в MudField

## Низина под MudField: центр и размер поля. Узел Mud в сцене должен стоять здесь же.
const MUD_AT := Vector2(-12.0, 33.0)
const MUD_SIZE := Vector2(10.0, 24.0)
const LAND_AT_MUD := 0.12 ## Земля вокруг низины не ниже: иначе грязь вытечет из неё
const CHUNK := 80 ## Кусок меша, клеток (40 м)
const APRON := 40.0 ## Земля за стенами: только видна. Ровно один кусок меша

## Просека от площадки у старта к поляне: точки оси (x, z) с запада на восток.
const SPUR: Array[Vector2] = [Vector2(170, 78), Vector2(84, 78), Vector2(66, 77), Vector2(44, 83), Vector2(27, 80), Vector2(12, 78), Vector2(-170, 78)]
const SPUR_FROM := Vector2(5.0, 11.0) ## На этих метрах по x просека проявляется из площадки
const SPUR_TO := Vector2(82.0, 90.0) ## и сходит на нет на полосе поляны
const BANK := 20.0 ## Ширина склона между лесом и поляной, м

@export var forest_seed := 27122026 ## Из него строится весь лес
@export var visible_forest := true ## false — без картинки, одна физика: так быстрее проверки

var road := ForestRoad.new()
var spur := ForestRoad.new(SPUR, [Vector2(170, 0), Vector2(-170, 0)]) ## Вдоль X: звать с (z, x), удобнее spur_at()
var lanes := ProvingLanes.new()
var layout: ForestLayout

var _noise := FastNoiseLite.new()
var _h := PackedFloat32Array()


func _init() -> void:
	add_child(lanes)


func _ready() -> void:
	_fill()
	_build_collision()
	_build_border()
	layout = ForestLayout.new(self, forest_seed)
	_build_trunks()
	add_child(ProvingLanes.make_sign("ПОЛИГОН", Vector3(14.0, height(14.0, 80.0) + 3.0, 80.0)))
	if visible_forest:
		var view := ForestView.new()
		view.name = "View"
		view.ground = self
		add_child(view)


func barrel_points() -> Array[Vector3]:
	return lanes.barrel_points()


## Высота твёрдой земли. Клетка делится на треугольники той же диагональю, что у Jolt и у меша.
func height(x: float, z: float) -> float:
	if _h.is_empty():
		_fill()
	var fx := (x - LAND.position.x) / CELL
	var fz := (z - LAND.position.y) / CELL
	if fx < 0.0 or fz < 0.0 or fx > NX - 1 or fz > NZ - 1:
		return shape(x, z)
	var i := mini(int(fx), NX - 2)
	var j := mini(int(fz), NZ - 2)
	fx -= i
	fz -= j
	var k := j * NX + i
	if fx + fz <= 1.0:
		return _h[k] + (_h[k + 1] - _h[k]) * fx + (_h[k + NX] - _h[k]) * fz
	return _h[k + NX + 1] + (_h[k + NX] - _h[k + NX + 1]) * (1.0 - fx) + (_h[k + 1] - _h[k + NX + 1]) * (1.0 - fz)


func get_surface(p: Vector3) -> Vector2:
	if yard(p.x, p.z) >= 1.0:
		var s := lanes.get_surface(p - ProvingLanes.AT)
		if s != GRASS:
			return s
	elif mud_depth(p.x, p.z) > 0.1:
		return MUD
	if absf(p.x - road.x_at(p.z)) < 8.0 and absf(road.nearest(p.x, p.z).x) < ForestRoad.HALF_WIDTH + 0.2:
		return DIRT
	if clearing(p.x, p.z) > 0.8:
		return DIRT
	var side := spur_at(p.x, p.z)
	if side.y > 0.5 and absf(side.x) < ForestRoad.HALF_WIDTH + 0.2:
		return DIRT
	return GRASS


## Площадки у старта и в конце: 0 — лес, 1 — ровное место, где можно развернуться.
func clearing(x: float, z: float) -> float:
	var a := Vector2((x - 1.0) / 13.0, (z - 86.0) / 11.0).length()
	var b := Vector2((x + 8.0) / 11.0, (z + 86.0) / 10.0).length()
	return 1.0 - smoothstep(0.8, 1.15, minf(a, b))


## Просека в этой точке: x — вбок от оси (к югу плюс; дальше 25 м — просто много), y — есть ли она здесь, 0..1.
func spur_at(x: float, z: float) -> Vector2:
	var off := z - spur.x_at(x)
	var there := smoothstep(SPUR_FROM.x, SPUR_FROM.y, x) * (1.0 - smoothstep(SPUR_TO.x, SPUR_TO.y, x))
	if there <= 0.0 or absf(off) > 25.0:
		return Vector2(1000.0 * signf(off), 0.0)
	return Vector2(spur.nearest(z, x).x, there)


## Поляна полигона: 1 — земля по формуле полос, 0 — лес, между ними склон.
func yard(x: float, z: float) -> float:
	return 1.0 - smoothstep(0.0, BANK, ProvingLanes.outside(x - ProvingLanes.AT.x, z))


## Насколько низина или котлован ниже земли вокруг: слева мельче, справа глубже (по ходу езды).
func mud_depth(x: float, z: float) -> float:
	if yard(x, z) >= 1.0:
		return lanes.pit_depth(x - ProvingLanes.AT.x, z)
	var m := ProvingLanes.lane(x, MUD_AT.x, 3.0, 4.4) * ProvingLanes.span(z, MUD_AT.y - 11.4, MUD_AT.y + 11.4, 5.0)
	return m * lerpf(0.42, 0.66, smoothstep(-2.0, 2.0, x - MUD_AT.x)) if m > 0.0 else 0.0


func _fill() -> void:
	_noise.seed = 452
	_noise.frequency = 0.014
	_noise.fractal_octaves = 3
	# Ряды считаются в потоках: каждый пишет только свой кусок
	var rows: Array[PackedFloat32Array] = []
	rows.resize(NZ)
	var task := WorkerThreadPool.add_group_task(func(j: int) -> void:
		var row := PackedFloat32Array()
		row.resize(NX)
		for i in NX:
			row[i] = shape(LAND.position.x + i * CELL, LAND.position.y + j * CELL)
		rows[j] = row, NZ)
	WorkerThreadPool.wait_for_group_task_completion(task)
	_h.clear()
	for row in rows:
		_h.append_array(row)


## Формула рельефа, по ней заполняется сетка. Снаружи нужна height().
func shape(x: float, z: float) -> float:
	var open := yard(x, z)
	if open >= 1.0:
		return lanes.height(x - ProvingLanes.AT.x, z)
	var at := road.nearest(x, z)
	var d := absf(at.x)
	# Лес сам по себе: пологие бугры и мелкие кочки
	var wild := road.land(z + 9.0 * _noise.get_noise_2d(x + 500.0, z)) + _noise.get_noise_2d(x, z) * 3.6 + _noise.get_noise_2d(x * 9.0, z * 9.0) * 0.16
	# Дорога: середина чуть выше, колеи под колёсами, мелкие неровности
	var bed := road.land(at.y) + _noise.get_noise_2d(x * 7.0, z * 7.0) * 0.07
	var flat := clearing(x, z)
	bed = _carve(bed, d, flat)
	var h := lerpf(lerpf(bed, wild, smoothstep(3.0, 15.0, d)), road.land(z) + 0.02, flat)
	var box := maxf(absf(x - MUD_AT.x) - MUD_SIZE.x * 0.5, absf(z - MUD_AT.y) - MUD_SIZE.y * 0.5)
	if box < 4.0:
		h = maxf(h, lerpf(LAND_AT_MUD, h, smoothstep(0.5, 4.0, box)))
		h = lerpf(minf(h, LAND_AT_MUD + 0.05), h, smoothstep(0.0, 4.0, maxf(box, d - 3.5)))
		h -= mud_depth(x, z)
	var side := spur_at(x, z)
	if side.y > 0.0 and absf(side.x) < 9.0:
		d = absf(side.x)
		h = lerpf(h, _carve(_noise.get_noise_2d(x * 7.0, z * 7.0) * 0.07, d, flat), side.y * (1.0 - smoothstep(3.0, 9.0, d)))
	if open > 0.0:
		h = lerpf(h, lanes.height(x - ProvingLanes.AT.x, z), open)
	return h


## Продавить в полотне колеи и кюветы. d — расстояние от оси, flat — площадка: там мельче.
static func _carve(bed: float, d: float, flat: float) -> float:
	var rut := (absf(d - 0.72) - 0.1) / 0.32
	bed -= 0.075 * exp(-maxf(rut, 0.0) * maxf(rut, 0.0)) * (1.0 - 0.7 * flat)
	bed -= 0.16 * exp(-pow((d - 3.4) / 0.7, 2.0)) * (1.0 - flat)  # кювет
	return bed


## HeightMapShape3D в Jolt бывает только квадратной, поэтому карта набрана квадратами во всю её ширину по z.
## В последнем, где карта кончилась, — дыры (NAN).
func _build_collision() -> void:
	for from in range(0, NX - 1, NZ - 1):
		var data := PackedFloat32Array()
		data.resize(NZ * NZ)
		data.fill(NAN)
		for j in NZ:
			for i in mini(NZ, NX - from):
				data[j * NZ + i] = _h[j * NX + from + i] / CELL  # шаг сетки у формы всегда 1 м, поэтому сжимаем её равномерно
		var shape_map := HeightMapShape3D.new()
		shape_map.map_width = NZ
		shape_map.map_depth = NZ
		shape_map.map_data = data
		var node := CollisionShape3D.new()
		node.shape = shape_map
		node.scale = Vector3.ONE * CELL
		node.position = Vector3(LAND.position.x + (from + (NZ - 1) * 0.5) * CELL, 0.0, LAND.get_center().y)
		add_child(node)


## Невидимые стены по краю, чтобы не упасть с карты. Колёса их не «видят», кузов и люди упираются.
func _build_border() -> void:
	var walls := StaticBody3D.new()
	walls.collision_layer = Net.LAYER_BORDER
	var middle := LAND.get_center()
	for side in 4:
		var along_x := side % 2 == 0
		var box := BoxShape3D.new()
		box.size = Vector3(LAND.size.x if along_x else LAND.size.y, 40.0, 1.0)
		var col := CollisionShape3D.new()
		col.shape = box
		var turn := Basis(Vector3.UP, side * PI / 2.0)
		col.transform = Transform3D(turn, Vector3(middle.x, 10.0, middle.y) + turn.z * ((LAND.size.y if along_x else LAND.size.x) * 0.5 - 1.0))
		walls.add_child(col)
	add_child(walls)


## Стволы, пни, брёвна и камни: одно тело на участок, формы без узлов. Метода get_surface у них нет, поэтому колесо видит в них препятствие.
func _build_trunks() -> void:
	var shapes := {}
	for tile: Vector2i in layout.tiles:
		var body: StaticBody3D = null
		for item: ForestLayout.Item in layout.tiles[tile]:
			if item.radius <= 0.0:
				continue
			if body == null:
				body = StaticBody3D.new()
				body.name = "Trunks_%d_%d" % [tile.x, tile.y]
				body.collision_layer = Net.LAYER_WORLD
				body.collision_mask = 0
			# Размеры округляем до сантиметра: одинаковые формы общие
			var r := maxf(snappedf(item.radius, 0.01), 0.03)
			var key := Vector3(r, snappedf(item.length, 0.1), 1.0 if ForestPlants.is_round(item.kind) else 0.0)
			if not shapes.has(key):
				if ForestPlants.is_round(item.kind):
					var ball := SphereShape3D.new()
					ball.radius = r
					shapes[key] = ball
				else:
					var trunk := CylinderShape3D.new()
					trunk.radius = r
					trunk.height = key.y
					shapes[key] = trunk
			var owner_id := body.create_shape_owner(body)
			body.shape_owner_add_shape(owner_id, shapes[key])
			body.shape_owner_set_transform(owner_id, item.body)
		if body:
			add_child(body)
