class_name ForestRoad
extends RefCounted
## Ось лесной дороги: идёт вдоль Z, x задан плавной кривой по точкам. Для любой точки даёт расстояние вбок и путь вдоль.
## Просека к полигону — такая же ось, только вдоль X: она живёт в ForestGround.spur, x и z в ней поменяны местами.
## За краями карты дорога продолжается прямо, чтобы там её было видно.

const HALF_WIDTH := 2.0 ## Половина проезжей части, м
const STEP := 0.25 ## Шаг таблицы по z, м
const Z_MAX := 170.0 ## Таблица от +Z_MAX до −Z_MAX

## Точки оси (z, x) от старта к финишу. Прямые участки: старт, низина с грязью, конец.
const POINTS: Array[Vector2] = [Vector2(170, 0), Vector2(100, 0), Vector2(76, 0), Vector2(62, 9), Vector2(48, -10), Vector2(44, -12),
	Vector2(22, -12), Vector2(14, -10), Vector2(-20, 2), Vector2(-42, 25), Vector2(-64, 1), Vector2(-80, -8), Vector2(-100, -8), Vector2(-170, -8)]
## Высота местности вдоль Z (z, y). Между z = 14 и −20 подъём.
const PROFILE: Array[Vector2] = [Vector2(170, 1.5), Vector2(100, 0), Vector2(74, 0), Vector2(60, 0.9), Vector2(49, 0.1), Vector2(17, 0.1),
	Vector2(11, 0.5), Vector2(-20, 6.3), Vector2(-27, 6.9), Vector2(-44, 6.4), Vector2(-68, 3.8), Vector2(-78, 3.4), Vector2(-100, 3.4), Vector2(-170, 5.0)]

var _x := PackedFloat32Array()
var _slope := PackedFloat32Array() ## dx/dz
var _way := PackedFloat32Array() ## Путь от z = 0, м; растёт к финишу
var _y := PackedFloat32Array() ## Высота местности


func _init(points := POINTS, profile := PROFILE) -> void:
	var n := int(2.0 * Z_MAX / STEP) + 1
	_x.resize(n)
	_y.resize(n)
	_slope.resize(n)
	_way.resize(n)
	var raw_x := PackedFloat32Array()
	var raw_y := PackedFloat32Array()
	raw_x.resize(n)
	raw_y.resize(n)
	for i in n:
		raw_x[i] = _line(points, i * STEP - Z_MAX)
		raw_y[i] = _line(profile, i * STEP - Z_MAX)
	_x = _smooth(raw_x, 5.0)
	_y = _smooth(raw_y, 3.0)
	for i in n:
		_slope[i] = (_x[mini(i + 1, n - 1)] - _x[maxi(i - 1, 0)]) / (2.0 * STEP)
	var zero := int(Z_MAX / STEP)
	for i in range(zero + 1, n):
		_way[i] = _way[i - 1] - STEP * sqrt(1.0 + _slope[i] * _slope[i])
	for i in range(zero - 1, -1, -1):
		_way[i] = _way[i + 1] + STEP * sqrt(1.0 + _slope[i] * _slope[i])


## Ломаная по точкам: z убывает.
static func _line(points: Array[Vector2], z: float) -> float:
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		if z <= a.x and z >= b.x:
			return lerpf(a.y, b.y, (a.x - z) / (a.x - b.x))
	return points[-1].y


## Три прохода скользящего среднего: почти Гаусс, углы ломаной пропадают.
static func _smooth(from: PackedFloat32Array, radius: float) -> PackedFloat32Array:
	var r := int(radius / STEP)
	var a := from
	for _pass in 3:
		var b := a.duplicate()
		var sum := 0.0
		for i in range(-r, r + 1):
			sum += a[clampi(i, 0, a.size() - 1)]
		for i in a.size():
			b[i] = sum / (2 * r + 1)
			sum += a[mini(i + r + 1, a.size() - 1)] - a[maxi(i - r, 0)]
		a = b
	return a


static func _at(table: PackedFloat32Array, z: float) -> float:
	var f := clampf((z + Z_MAX) / STEP, 0.0, table.size() - 1.001)
	var i := int(f)
	return lerpf(table[i], table[i + 1], f - i)


func x_at(z: float) -> float:
	return _at(_x, z)


func land(z: float) -> float:
	return _at(_y, z)


func way_at(z: float) -> float:
	return _at(_way, z)


## Направление езды к финишу, единичное (x, z).
func heading(z: float) -> Vector2:
	return Vector2(-_at(_slope, z), -1.0).normalized()


## Ближайшая к точке ось: x — вбок (вправо по ходу плюс), y — z этой точки оси. Вблизи дороги точно, вдали приблизительно.
func nearest(x: float, z: float) -> Vector2:
	var t := z
	for _k in 5:
		var s := _at(_slope, t)
		t = clampf(t + ((x - _at(_x, t)) * s + z - t) / (1.0 + s * s) * 0.8, z - 40.0, z + 40.0)
	var off := Vector2(x - _at(_x, t), z - t)
	var h := heading(t)
	return Vector2(off.length() * signf(h.x * off.y - h.y * off.x), t)


## Точка оси через way метров от точки z0 к финишу.
func z_after(z0: float, way: float) -> float:
	var want := way_at(z0) + way
	var z := z0
	while z > -Z_MAX and way_at(z) < want:
		z -= STEP
	return z
