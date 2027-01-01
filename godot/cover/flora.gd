class_name Flora
extends Node3D
## Цветы, травы куртинами, папоротник, лопух и крапива: группами по своим местам. Отбирает их видеокарта (trees/picker.gd), теней нет.
## Расставляет отдельный поток, пока грузится остальное. Дальность у каждого растения своя, поэтому вдали они редеют по одному.

enum { DAISY, CORNFLOWER, YARROW, TANSY, FIREWEED, POPPY, TIMOTHY, COCKSFOOT, FERN, BURDOCK, NETTLE }
## [файл, докуда видно самые заметные, м; с какого расстояния сетки 1, 2, 3, м]
const KINDS: Array[Array] = [
	["daisy", 100.0, 5.0, 14.0, 34.0], ["cornflower", 85.0, 5.0, 14.0, 30.0], ["yarrow", 105.0, 4.5, 14.0, 34.0], ["tansy", 125.0, 4.5, 16.0, 38.0],
	["fireweed", 135.0, 6.0, 20.0, 48.0], ["poppy", 120.0, 5.0, 15.0, 34.0],
	["timothy", 65.0, 5.0, 13.0, 30.0], ["cocksfoot", 75.0, 5.0, 14.0, 32.0],
	["fern", 95.0, 5.0, 20.0, 45.0], ["burdock", 110.0, 5.0, 17.0, 42.0], ["nettle", 90.0, 4.0, 14.0, 36.0]]
const TALL: Array[int] = [TANSY, FIREWEED, BURDOCK, NETTLE]

var _picker := Picker.new()
var _material: ShaderMaterial
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _pools: Image ## Шум, по которому в кювете стоят лужи
var _rows: Array[PackedFloat32Array] = []
var _task := -1
var _s := 0.0 ## Где последнее _place(): путь по дороге и в сторону от неё
var _x := 0.0


func _init(material: ShaderMaterial) -> void:
	_material = material
	_noise.seed = 5
	_noise.frequency = 0.012
	_rng.seed = 41
	_picker.layers = Mirror.HIDDEN
	add_child(_picker)
	for k in KINDS.size():
		var meshes: Array[Mesh] = []
		for l in 4:
			meshes.append(load("res://cover/models/%s_%d.res" % [KINDS[k][0], l]))
		var box := meshes[0].get_aabb()
		_picker.kind(meshes, Vector2(maxf(-minf(box.position.x, box.position.z), maxf(box.end.x, box.end.z)), box.end.y * 1.14), material)
		_rows.append(PackedFloat32Array())


func _ready() -> void:
	if not RenderingServer.get_rendering_device(): # без экрана рисовать нечем
		set_process(false)
		return
	_pools = (load("res://surface/tex/noise.png") as Texture2D).get_image()
	if _pools.is_compressed():
		_pools.decompress()
	Town.blocks(Land.road_at(0.0).origin) # маску городка прочитать здесь, а не в потоке
	Town.blocks(Vector3(Town.RECT.x + 1.0, 0, Town.RECT.y + 1.0))
	_task = WorkerThreadPool.add_task(_sow)


func _process(_delta: float) -> void:
	if WorkerThreadPool.is_task_completed(_task):
		_finish()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _finish() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	set_process(false)
	for k in KINDS.size():
		_picker.add(k, _rows[k])
	_rows.clear()
	_pools = null


## Во сколько раз ближе всё пропадает.
func spread(share: float) -> void:
	for k in KINDS.size():
		var at: Array = KINDS[k]
		_picker.show_range(k, Vector4(0, at[2], at[3], at[4]), Vector4(at[2], at[3], at[4], at[1]), share)
	_material.set_shader_parameter(&"share", share)


func _sow() -> void:
	# Поле и обочина: в каждой группе главный вид и немного соседей, между группами пусто
	for i in 8500:
		var near := i % 2 > 0
		var at := _place(6.6, 4.5, 2.0) if near else _place(11.0, 75.0, 1.5)
		var open := 1.0 - smoothstep(0.18, 0.42, _wood(at))
		if _rng.randf() > open * smoothstep(-0.28 if near else -0.3, 0.08 if near else 0.1, _noise.get_noise_2d(at.x * 1.7, at.z * 1.7)):
			continue
		var main := _field_kind(at)
		var other := _field_kind(at + Vector3(60, 0, 60))
		_group(main, other, at, _rng.randi_range(9, 26) if near else _rng.randi_range(10, 30), _rng.randf_range(1.0, 3.0) if near else _rng.randf_range(1.5, 5.0))
	# Маки — редкими пятнами
	for i in 480:
		var at := _place(7.0, 16.0, 2.2)
		if _wood(at) < 0.2 and _noise.get_noise_2d(at.x + 900.0, at.z) > 0.05:
			_group(POPPY, DAISY if i % 3 else CORNFLOWER, at, _rng.randi_range(18, 45), _rng.randf_range(1.2, 3.0))
	# Травы куртинами
	for i in 2200:
		var at := _place(6.5, 50.0, 2.2)
		if _rng.randf() < 1.0 - 0.8 * smoothstep(0.2, 0.5, _wood(at)):
			var which := TIMOTHY if _noise.get_noise_2d(at.x * 2.0, at.z * 2.0 + 300.0) > 0.0 else COCKSFOOT
			_group(which, which, at, _rng.randi_range(3, 9), _rng.randf_range(0.5, 1.6))
	# Лес: папоротник
	for i in 3200:
		var at := _place(8.0, 75.0, 1.7)
		if _rng.randf() < smoothstep(0.3, 0.6, _wood(at, 15.0)) * smoothstep(-0.2, 0.2, _noise.get_noise_2d(at.x * 2.5 + 200.0, at.z * 2.5)):
			_group(FERN, FERN, at, _rng.randi_range(4, 13), _rng.randf_range(1.2, 3.2))
	# Лопух и крапива: у жилья, у стоянки и на опушке
	for i in 1000:
		var at := _place(7.0, 40.0, 1.3)
		var home := at.z < Town.RECT.y + Town.RECT.w + 15.0 or at.distance_to(Vector3(Land.LOT.get_center().x, at.y, Land.LOT.get_center().y)) < 30.0
		var w := _wood(at)
		if _rng.randf() > (0.75 if home else 0.22 * smoothstep(0.1, 0.25, w) * (1.0 - smoothstep(0.5, 0.7, w))):
			continue
		if _rng.randf() < 0.45:
			_group(BURDOCK, NETTLE, at, _rng.randi_range(1, 4), 1.1)
		else:
			_group(NETTLE, BURDOCK, at, _rng.randi_range(5, 14), _rng.randf_range(0.6, 1.5))


## Место в стороне от дороги: от low до low + wide метров, ближе — чаще.
func _place(low: float, wide: float, power: float) -> Vector3:
	var x := low + wide * pow(_rng.randf(), power)
	_s = _rng.randf() * Land.road_length
	_x = x if _rng.randf() < 0.5 else -x
	return Land.road_at(_s) * Vector3(_x, 0, 0)


## Лес на карте редкий, у самой дороги его нет: смотрим и вокруг.
func _wood(p: Vector3, r := 9.0) -> float:
	return maxf(Land.wood(p.x, p.z), 0.8 * maxf(maxf(Land.wood(p.x + r, p.z), Land.wood(p.x - r, p.z)), maxf(Land.wood(p.x, p.z + r), Land.wood(p.x, p.z - r))))


## Какой цветок здесь главный: виды сменяют друг друга вдоль дороги.
func _field_kind(p: Vector3) -> int:
	var best := DAISY
	var most := -INF
	for k in 5:
		var v: float = _noise.get_noise_2d(p.x + k * 1000.0, p.z) + _rng.randfn(0.0, 0.13) + [0.10, 0.0, 0.06, 0.03, -0.12][k]
		if v > most:
			most = v
			best = k
	return best


func _group(main: int, other: int, at: Vector3, count: int, wide: float) -> void:
	if _s > 1998.0 and _s < 2044.0 and _x > 0.0 and _x < 15.0: # указатель «Добро пожаловать»
		return
	if (main in TALL or other in TALL) and _s > 1060.0 and _s < 1290.0 and _x > 0.0: # вид на озеро
		return
	for i in count:
		var kind := main if _rng.randf() < 0.8 else other
		var x := at.x + _rng.randfn(0.0, 0.6) * wide
		var z := at.z + _rng.randfn(0.0, 0.6) * wide
		var size := _rng.randf_range(0.9, 1.3) * (1.2 if kind == FERN else 1.0)
		var angle := _rng.randf() * TAU
		var luck := _rng.randf()
		if not _free(x, z, kind):
			continue
		var c := cos(angle) * size
		var s := sin(angle) * size
		_rows[kind].append_array([c, 0.0, s, x, 0.0, size, 0.0, Land.height(x, z) - 0.02, -s, 0.0, c, z, 0.0, 0.0, 0.0, KINDS[kind][1] * lerpf(0.3, 1.0, luck)])


func _free(x: float, z: float, kind: int) -> bool:
	var road := Land.road_distance(x, z)
	if road < 6.2 or Land.height(x, z) < 0.25 or Land.shore_distance(x, z) < 1.5 or Land.lot(x, z) > 0.0:
		return false
	if kind <= POPPY and Land.wood(x, z) > 0.45: # в глухом лесу полевым темно
		return false
	return not Town.blocks(Vector3(x, 0, z)) and not (road < 11.0 and _pool(x, z, road))


## Лужа в кювете: то же, что в grass_pick.glsl.
func _pool(x: float, z: float, road: float) -> bool:
	var big := _sample(x / 310.0, z / 310.0)
	var mid := _sample(z / 47.0, x / 47.0)
	var small := _sample(x / 9.0, z / 9.0)
	var ditch := road + (mid.b * 0.6 + small.g * 0.4 - 0.5) * 3.0
	return mid.r * 0.55 + big.g * 0.45 + 0.10 * small.b > 0.67 and ditch > 6.2 and ditch < 10.5


func _sample(u: float, v: float) -> Color:
	return _pools.get_pixel(int(fposmod(u, 1.0) * _pools.get_width()), int(fposmod(v, 1.0) * _pools.get_height()))
