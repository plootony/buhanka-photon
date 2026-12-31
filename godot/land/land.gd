extends Node
## Местность: высоты, дорога, лес, берег. Одно место, откуда всё это берут остальные части. Данные делает land/build/build_land.py.
## Оси: едем в -Z, озеро справа (+X), его уровень y = 0. s — путь по оси дороги от начала, м.

const ROAD_HALF := 3.5 ## Половина асфальта, м
const SHOULDER := 1.5 ## Обочина за кромкой асфальта, м
const WATER := 0.0
const LOT := Rect2(7.5, 172.0, 10.0, 26.0) ## Стоянка у начала дороги (x, z): трава вытоптана, стоит склад. Дорога здесь идёт ровно по -Z
const DEEP := 1.4 ## Ниже уреза на столько человеку с головой, а машине не выехать, м

var cell := 2.0
var x0 := 0.0
var z0 := 0.0
var nx := 0
var nz := 0
var road_length := 0.0
var road := PackedVector3Array() ## Ось дороги через каждые road_step метров
var road_step := 2.0
var live := false ## Играем на этой земле. Ставит surface.gd; на полигоне и в пробах машины — нет

var height_map: ImageTexture ## R — высота, м
var mask_map: ImageTexture ## R — густота леса 0..1, G — до оси дороги (×63,75 м), B — берег: 0,502 — урез воды, больше — суша (×127,5 м)

var _h: PackedFloat32Array
var _wood: PackedByteArray
var _road: PackedByteArray
var _shore: PackedByteArray


func _init() -> void: # не _ready: материалы главной сцены создаются раньше, чем автозагрузка входит в дерево
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://land/land.json"))
	cell = info.cell
	x0 = info.x0
	z0 = info.z0
	nx = int(info.nx)
	nz = int(info.nz)
	road_step = info.step
	for p: Array in info.road:
		road.append(Vector3(p[0], p[1], p[2]))
	road_length = (road.size() - 1) * road_step
	var raw := FileAccess.get_file_as_bytes("res://land/height.bin")
	_h = raw.to_float32_array()
	_wood = FileAccess.get_file_as_bytes("res://land/wood.bin")
	_road = FileAccess.get_file_as_bytes("res://land/road.bin")
	_shore = FileAccess.get_file_as_bytes("res://land/shore.bin")
	height_map = ImageTexture.create_from_image(Image.create_from_data(nx, nz, false, Image.FORMAT_RF, raw))
	var mask := PackedByteArray()
	mask.resize(nx * nz * 3)
	for i in nx * nz:
		mask[i * 3] = _wood[i]
		mask[i * 3 + 1] = _road[i]
		mask[i * 3 + 2] = _shore[i]
	mask_map = ImageTexture.create_from_image(Image.create_from_data(nx, nz, false, Image.FORMAT_RGB8, mask))


func rect() -> Rect2:
	return Rect2(x0, z0, (nx - 1) * cell, (nz - 1) * cell)


## Высота земли. Под дорогой земля на 0,28 м ниже асфальта, он лежит отдельной лентой.
func height(x: float, z: float) -> float:
	var u := clampf((x - x0) / cell, 0.0, nx - 1.001)
	var v := clampf((z - z0) / cell, 0.0, nz - 1.001)
	var i := int(u)
	var j := int(v)
	var a := j * nx + i
	return lerpf(lerpf(_h[a], _h[a + 1], u - i), lerpf(_h[a + nx], _h[a + nx + 1], u - i), v - j)


func normal(x: float, z: float) -> Vector3:
	return Vector3(height(x - 1, z) - height(x + 1, z), 2.0, height(x, z - 1) - height(x, z + 1)).normalized()


func wood(x: float, z: float) -> float:
	return _wood[_at(x, z)] / 255.0


## До оси дороги, м. Дальше 63 м не считает.
func road_distance(x: float, z: float) -> float:
	return _road[_at(x, z)] / 4.0


## До уреза воды, м: плюс — суша, минус — вода. Дальше 63 м не считает.
func shore_distance(x: float, z: float) -> float:
	return (_shore[_at(x, z)] - 128) / 2.0


func _at(x: float, z: float) -> int:
	return clampi(roundi((z - z0) / cell), 0, nz - 1) * nx + clampi(roundi((x - x0) / cell), 0, nx - 1)


## Точка на оси асфальта: -Z — вперёд по дороге, +X — вправо, полотно ровное поперёк.
func road_at(s: float) -> Transform3D:
	var u := clampf(s / road_step, 0.0, road.size() - 1.001)
	var i := int(u)
	var p := road[i].lerp(road[i + 1], u - i)
	var a := road[maxi(i - 1, 0)].lerp(road[i], u - i) if i > 0 else road[0]
	var b := road[i + 1].lerp(road[mini(i + 2, road.size() - 1)], u - i)
	return Transform3D(Basis.looking_at(b - a, Vector3.UP), p)


## 1 — середина стоянки, 0 — снаружи. То же в cover/common.gdshaderinc и grass_pick.glsl.
func lot(x: float, z: float) -> float:
	var p := Vector2(x, z)
	return 1.0 - smoothstep(0.0, 1.5, p.distance_to(p.clamp(LOT.position, LOT.end)))


## Утонул в озере или провалился под землю: сам отсюда не выберется.
func lost(p: Vector3) -> bool:
	return live and (p.y < WATER - DEEP or p.y < height(p.x, p.z) - 3.0)


## Ближайшая суша по пути от этой точки к дороге.
func ashore(p: Vector3) -> Vector3:
	var to := road_at(road_s(p)).origin
	var n := ceili(Vector2(to.x - p.x, to.z - p.z).length()) + 1
	for i in n:
		var q := p.lerp(to, float(i) / n)
		q.y = height(q.x, q.z)
		if q.y > WATER + 0.3:
			return q + Vector3.UP * 0.6 # дорожная лента лежит выше земли
	return to + Vector3.UP * 0.6


## Путь ближайшей к точке оси дороги.
func road_s(p: Vector3) -> float:
	return nearest(p) * road_step


## Ближайшая к p точка дороги. from — где она была в прошлый раз: рядом с ней искать дешевле.
func nearest(p: Vector3, from := -1) -> int:
	if from >= 0:
		from = slide(p, from)
		if _far(p, from) < 900.0:
			return from
	var best := INF
	for i in range(0, road.size(), 8):
		var d := _far(p, i)
		if d < best:
			best = d
			from = i
	return slide(p, from)


## От точки i вдоль дороги, пока p становится ближе.
func slide(p: Vector3, i: int) -> int:
	var d := _far(p, i)
	for way: int in [1, -1]:
		while i + way >= 0 and i + way < road.size():
			var other := _far(p, i + way)
			if other >= d:
				break
			d = other
			i += way
	return i


## Квадрат расстояния до точки дороги, без высоты.
func _far(p: Vector3, i: int) -> float:
	return (p.x - road[i].x) * (p.x - road[i].x) + (p.z - road[i].z) * (p.z - road[i].z)
