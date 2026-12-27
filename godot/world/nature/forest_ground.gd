class_name ForestGround
extends ProvingGround
## Лес 200×200 м с грунтовой дорогой. Встаёт на место полигона в сцене: те же имя, методы и сетка столкновений.
## Высоты считаются один раз в сетку с шагом CELL. Из неё берут всё: столкновения, меш и height(), поэтому они совпадают точно.
## Рельеф и дорога у куска всегда одни, а деревья зависят от forest_seed.

## Низина под MudField: центр и размер поля. Узел Mud в сцене должен стоять здесь же.
const MUD_AT := Vector2(-12.0, 33.0)
const MUD_SIZE := Vector2(10.0, 24.0)
const LAND_AT_MUD := 0.12 ## Земля вокруг низины не ниже: иначе грязь вытечет из неё
const CHUNK := 80 ## Кусок меша, клеток (40 м)
const APRON := 40.0 ## Земля за стенами: только видна. Ровно один кусок меша

@export var forest_seed := 27122026 ## Из него строится весь лес

var road := ForestRoad.new()
var layout: ForestLayout

var _h := PackedFloat32Array()


func _ready() -> void:
	_fill()
	_build_collision(_h)
	_build_border()
	layout = ForestLayout.new(self, forest_seed)
	_build_trunks()
	var view := ForestView.new()
	view.name = "View"
	view.ground = self
	add_child(view)


func barrel_points() -> Array[Vector3]:
	return []


## Высота твёрдой земли. Клетка делится на треугольники той же диагональю, что у Jolt и у меша.
func height(x: float, z: float) -> float:
	if _h.is_empty():
		_fill()
	if absf(x) > HALF or absf(z) > HALF:
		return shape(x, z)
	var fx := (x + HALF) / CELL
	var fz := (z + HALF) / CELL
	var i := mini(int(fx), N - 2)
	var j := mini(int(fz), N - 2)
	fx -= i
	fz -= j
	var k := j * N + i
	if fx + fz <= 1.0:
		return _h[k] + (_h[k + 1] - _h[k]) * fx + (_h[k + N] - _h[k]) * fz
	return _h[k + N + 1] + (_h[k + N] - _h[k + N + 1]) * (1.0 - fx) + (_h[k + 1] - _h[k + N + 1]) * (1.0 - fz)


func get_surface(p: Vector3) -> Vector2:
	if mud_depth(p.x, p.z) > 0.1:
		return MUD
	if absf(p.x - road.x_at(p.z)) < 8.0 and absf(road.nearest(p.x, p.z).x) < ForestRoad.HALF_WIDTH + 0.2:
		return DIRT
	if clearing(p.x, p.z) > 0.8:
		return DIRT
	return GRASS


## Площадки у старта и в конце: 0 — лес, 1 — ровное место, где можно развернуться.
func clearing(x: float, z: float) -> float:
	var a := Vector2((x - 1.0) / 13.0, (z - 86.0) / 11.0).length()
	var b := Vector2((x + 8.0) / 11.0, (z + 86.0) / 10.0).length()
	return 1.0 - smoothstep(0.8, 1.15, minf(a, b))


## Насколько низина ниже земли вокруг: слева мельче, справа глубже (по ходу езды).
func mud_depth(x: float, z: float) -> float:
	var m := _lane(x, MUD_AT.x, 3.0, 4.4) * _span(z, MUD_AT.y - 11.4, MUD_AT.y + 11.4, 5.0)
	return m * lerpf(0.42, 0.66, smoothstep(-2.0, 2.0, x - MUD_AT.x)) if m > 0.0 else 0.0


func _fill() -> void:
	_noise.seed = 452
	_noise.frequency = 0.014
	_noise.fractal_octaves = 3
	_h.resize(N * N)
	# Ряды считаются в потоках: каждый пишет только свой кусок
	var rows: Array[PackedFloat32Array] = []
	rows.resize(N)
	var task := WorkerThreadPool.add_group_task(func(j: int) -> void:
		var row := PackedFloat32Array()
		row.resize(N)
		for i in N:
			row[i] = shape(i * CELL - HALF, j * CELL - HALF)
		rows[j] = row, N)
	WorkerThreadPool.wait_for_group_task_completion(task)
	_h.clear()
	for row in rows:
		_h.append_array(row)


## Формула рельефа, по ней заполняется сетка. Снаружи нужна height().
func shape(x: float, z: float) -> float:
	var at := road.nearest(x, z)
	var d := absf(at.x)
	# Лес сам по себе: пологие бугры и мелкие кочки
	var wild := road.land(z + 9.0 * _noise.get_noise_2d(x + 500.0, z)) + _noise.get_noise_2d(x, z) * 3.6 + _noise.get_noise_2d(x * 9.0, z * 9.0) * 0.16
	# Дорога: середина чуть выше, колеи под колёсами, мелкие неровности
	var bed := road.land(at.y) + _noise.get_noise_2d(x * 7.0, z * 7.0) * 0.07
	var flat := clearing(x, z)
	var rut := (absf(d - 0.72) - 0.1) / 0.32
	bed -= 0.075 * exp(-maxf(rut, 0.0) * maxf(rut, 0.0)) * (1.0 - 0.7 * flat)
	bed -= 0.16 * exp(-pow((d - 3.4) / 0.7, 2.0)) * (1.0 - flat)  # кювет
	var h := lerpf(lerpf(bed, wild, smoothstep(3.0, 15.0, d)), road.land(z) + 0.02, flat)
	var box := maxf(absf(x - MUD_AT.x) - MUD_SIZE.x * 0.5, absf(z - MUD_AT.y) - MUD_SIZE.y * 0.5)
	if box < 4.0:
		h = maxf(h, lerpf(LAND_AT_MUD, h, smoothstep(0.5, 4.0, box)))
		h = lerpf(minf(h, LAND_AT_MUD + 0.05), h, smoothstep(0.0, 4.0, maxf(box, d - 3.5)))
		h -= mud_depth(x, z)
	return h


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
