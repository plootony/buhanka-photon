extends SceneTree
## Сборка цветов, трав куртинами, папоротника, лопуха, крапивы и новых кустов в cover/models. Нужна видеокарта (не --headless):
##   godot --path godot -s res://cover/build/build_flora.gd [-- имя,имя]
## Растение собирается из одних и тех же органов на всех подробностях: у каждого свой номер случайных чисел, поэтому при смене сетки он на месте.

const OUT := "res://cover/models/"
const PLANTS: Array[String] = ["daisy", "cornflower", "yarrow", "tansy", "fireweed", "poppy", "timothy", "cocksfoot", "fern", "burdock", "nettle"]
enum { LEAF, HEAD, STEM }

const GREEN := Color(0.085, 0.125, 0.040)
const SPOON: Array[float] = [0.16, 0.2, 0.45, 0.85, 1.0, 0.7, 0.0]
const LANCE: Array[float] = [0.25, 0.8, 1.0, 0.85, 0.5, 0.0]
const BLADE: Array[float] = [0.8, 1.0, 0.95, 0.8, 0.5, 0.0]
const TEETH: Array[float] = [0.2, 0.85, 0.7, 1.0, 0.75, 0.85, 0.55, 0.6, 0.3, 0.0]

var rng := RandomNumberGenerator.new()
var g: Geo
var lod := 0
var _seed := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var only: PackedStringArray = args[0].split(",") if args else PackedStringArray()
	for i in PLANTS.size():
		if only.is_empty() or PLANTS[i] in only:
			for l in 4:
				lod = l
				_seed = (i + 1) * 100000
				g = Geo.new()
				call("_" + PLANTS[i])
				_save(g.mesh(), "%s_%d" % [PLANTS[i], l])
	for k in 4:
		if only.is_empty() or "bush_%d" % (k + 6) in only:
			_bush(k)
	quit()


func _save(m: ArrayMesh, name: String) -> void:
	var err := ResourceSaver.save(m, OUT + name + ".res", ResourceSaver.FLAG_COMPRESS)
	print("%s  треугольников %d  %s  %s" % [name, m.surface_get_array_index_len(0) / 3, m.get_aabb().size, error_string(err)])


class Geo:
	## Вершина: цвет (корень из линейного) и номер в COLOR, CUSTOM0 — середина органа и его радиус, UV.x — LEAF, HEAD или STEM,
	## UV.y — на просвет, UV2 — номер стебля и сторона ленты STEM (её к камере повернёт flora.gdshader).
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var idx := PackedInt32Array()
	var stem := 0.0
	var kind := LEAF
	var glow := 1.0
	var at := Vector3.ZERO
	var size := 0.01

	func add(p: Vector3, nor: Vector3, col: Color, side := 0.0) -> int:
		v.append(p)
		n.append(nor.normalized())
		var k := 1.0 if kind == HEAD else lerpf(0.62, 1.0, smoothstep(0.0, 0.35, at.y)) # у земли темнее, но не чёрное
		c.append(Color(sqrt(col.r * k), sqrt(col.g * k), sqrt(col.b * k), 1.0))
		uv.append(Vector2(kind, glow))
		uv2.append(Vector2(stem, side))
		c0.append_array([at.x, at.y, at.z, size])
		return v.size() - 1

	func tri(a: int, b: int, d: int) -> void:
		idx.append_array([a, b, d])

	func mesh() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_CUSTOM0] = c0
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		return m


# --- Органы ---

func _reset(i: int) -> void:
	rng.seed = _seed + i


func _r(a: float, b: float) -> float:
	return rng.randf_range(a, b)


func _tint(c: Color, by := 0.16) -> Color:
	var k := 1.0 + _r(-by, by)
	return Color(c.r * k * (1.0 + _r(-by, by) * 0.5), c.g * k, c.b * k * (1.0 + _r(-by, by) * 0.5))


func _flat(a: float) -> Vector3:
	return Vector3(cos(a), 0, sin(a))


## Корень стебля: n стеблей по кругу радиусом r.
func _root(i: int, n: int, r: float) -> Vector3:
	return _flat(TAU * (i * 0.382 + _r(-0.1, 0.1))) * r * sqrt((i + 0.5) / n)


func _path(root: Vector3, dir: Vector3, h: float, bend: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var wave := _flat(_r(0, TAU)) * h * 0.018
	for i in 9:
		var t := i / 8.0
		out.append(root + (dir * bend * t * t + Vector3.UP * (t - 0.42 * bend * t * t)) * h + wave * sin(t * 7.0) * t)
	return out


func _on(pts: PackedVector3Array, u: float) -> Vector3:
	var x := clampf(u, 0.0, 0.9999) * (pts.size() - 1)
	return pts[int(x)].lerp(pts[int(x) + 1], x - int(x))


func _way(pts: PackedVector3Array, u: float) -> Vector3:
	return (_on(pts, u + 0.03) - _on(pts, u - 0.03)).normalized()


func _stalk(pts: PackedVector3Array, r0: float, r1: float, c0: Color, c1: Color, segs := -1) -> void:
	g.kind = STEM
	g.glow = 0.3
	if segs < 0:
		segs = [6, 3, 2, 1][lod]
	for i in segs + 1:
		var t := float(i) / segs
		g.at = _on(pts, t)
		g.size = lerpf(r0, r1, t)
		var a := g.add(g.at, Vector3.UP, c0.lerp(c1, t), -1.0)
		g.add(g.at, Vector3.UP, c0.lerp(c1, t), 1.0)
		if i > 0:
			g.tri(a - 2, a - 1, a)
			g.tri(a - 1, a + 1, a)


func _twig(a: Vector3, b: Vector3, r: float, col: Color) -> void:
	_stalk(PackedVector3Array([a, a.lerp(b, 0.5), b]), r, r * 0.8, col, col, 1)


## Лист вдоль dir, лицом к up: полуширина w по profile, droop — обвисает, fold — сложен по жилке.
func _leaf(at: Vector3, dir: Vector3, up: Vector3, size: float, w: float, profile: Array[float], droop: float, fold: float, col: Color, tip := Color(-1, 0, 0), segs := -1) -> void:
	dir = dir.normalized()
	var side := dir.cross(up).normalized()
	if segs < 0:
		segs = [profile.size() - 1, mini(3, profile.size() - 1), 2, 2][lod]
	if tip.r < 0.0:
		tip = col
	g.kind = LEAF
	g.glow = 1.0
	g.size = w
	var folded := fold > 0.0 and lod == 0
	var last := -1
	for i in segs + 1:
		var t := float(i) / segs
		var x := t * (profile.size() - 1)
		var half: float = w * (lerpf(profile[int(x)], profile[mini(int(x) + 1, profile.size() - 1)], x - int(x)) if segs > 2 else [0.35, 1.0, 0.0][i])
		g.at = at + dir * size * t + Vector3.DOWN * droop * size * t * t
		var along := dir + Vector3.DOWN * 2.0 * droop * t
		var nor := side.cross(along).normalized()
		if nor.y < 0.0:
			nor = -nor
		var soft := (nor + Vector3.UP * 0.5).normalized()
		var c := col.lerp(tip, t * t)
		var rise: Vector3 = nor * half * fold
		var a := g.v.size()
		if i == segs:
			g.add(g.at, soft, c)
			if folded:
				g.tri(last, last + 1, a)
				g.tri(last + 1, last + 2, a)
			else:
				g.tri(last, last + 1, a)
			break
		g.add(g.at - side * half + rise, soft - side * 0.35, c)
		if folded:
			g.add(g.at, soft, c * 1.12)
		g.add(g.at + side * half + rise, soft + side * 0.35, c)
		if last >= 0:
			for k in 2 if folded else 1:
				g.tri(last + k, last + k + 1, a + k)
				g.tri(last + k + 1, a + k + 1, a + k)
		last = a


## Перистый лист: стерженёк и пары долек. Подальше — один лист с зубчатым краем.
func _feather(at: Vector3, dir: Vector3, up: Vector3, size: float, w: float, pairs: int, droop: float, col: Color) -> void:
	if lod > 0:
		var saw: Array[float] = [0.15]
		for i in [5, 2, 1, 1][lod]:
			saw.append_array([1.0, 0.4])
		saw.append(0.0)
		_leaf(at, dir, up, size, w * 0.8, saw, droop, 0.0, col, Color(-1, 0, 0), saw.size() - 1 if lod == 1 else 2)
		return
	dir = dir.normalized()
	var side := dir.cross(up).normalized()
	var spine := PackedVector3Array()
	for i in 5:
		spine.append(at + dir * size * i / 4.0 + Vector3.DOWN * droop * size * (i / 4.0) * (i / 4.0))
	_stalk(spine, 0.0014, 0.0006, col, col, 4)
	for i in pairs:
		var t := lerpf(0.16, 0.96, float(i) / (pairs - 1))
		var long := w * sin(PI * pow(t, 0.75)) * 1.05 + w * 0.12
		for s: float in [-1.0, 1.0]:
			_leaf(_on(spine, t), side * s + dir * 0.55 + up * _r(0.0, 0.3), up, long, w * 0.17, [0.5, 1.0, 0.55, 0.0], 0.15, 0.0, _tint(col, 0.1), Color(-1, 0, 0), 2)


## Плоский венчик из петель (кольцо точек r, высота y вдоль оси), n граней.
func _dome(at: Vector3, axis: Vector3, r: float, high: float, n: int, low: Color, top: Color, rings := 1) -> void:
	var b := _basis(axis)
	g.size = maxf(g.size, r)
	var last := -1
	for k in rings:
		var a := k * PI * 0.5 / rings
		var first := g.v.size()
		for i in n:
			var o := b * Vector3(cos(TAU * i / n) * cos(a), 0, sin(TAU * i / n) * cos(a))
			g.add(at + o * r + axis * high * sin(a), o + axis * (0.5 + k), low.lerp(top, float(k) / rings))
		if last >= 0:
			for i in n:
				g.tri(last + i, last + (i + 1) % n, first + i)
				g.tri(last + (i + 1) % n, first + (i + 1) % n, first + i)
		last = first
	var tip := g.add(at + axis * high, axis, top)
	for i in n:
		g.tri(last + i, last + (i + 1) % n, tip)


## Веретено: бутон, чашечка, ягода, коробочка.
func _pod(a: Vector3, b: Vector3, r: float, n: int, low: Color, top: Color, belly := 0.5) -> void:
	var axis := (b - a).normalized()
	var f := _basis(axis)
	var first := g.v.size()
	for i in n:
		var o := f * Vector3(cos(TAU * i / n), 0, sin(TAU * i / n))
		g.add(a.lerp(b, belly) + o * r, o + axis * 0.2, low.lerp(top, 0.5))
	var p := g.add(a, -axis, low)
	var q := g.add(b, axis, top)
	for i in n:
		g.tri(first + i, first + (i + 1) % n, q)
		if lod < 2:
			g.tri(first + (i + 1) % n, first + i, p)


func _basis(axis: Vector3) -> Basis:
	var x := axis.cross(Vector3(0.31, 0.17, 0.93)).normalized()
	return Basis(x, axis, x.cross(axis))


func _head(at: Vector3, size: float, glow := 0.6) -> void:
	g.kind = HEAD
	g.at = at
	g.size = size
	g.glow = glow


## Далёкий цветок: пятно из двух-четырёх треугольников, выпуклое.
func _blot(at: Vector3, axis: Vector3, r: float, col: Color, n := 4) -> void:
	_dome(at, axis, r, r * 0.35, n, col, col)


# --- Цветы ---

func _daisy() -> void:
	var white := Color(0.47, 0.46, 0.41)
	var n := 6
	for s in n:
		_reset(s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var pts := _path(_root(s, n, 0.13), _flat(a), _r(0.42, 0.74), _r(0.12, 0.42))
		if lod < 3:
			_stalk(pts, 0.0017, 0.0012, GREEN, GREEN * 1.15)
		if lod < 2:
			for i in 5:
				_reset(s * 100 + 1 + i)
				var b := i * 2.4 + a
				_leaf(_on(pts, 0.06 + i * 0.12), _flat(b) + Vector3.UP * 0.6, Vector3.UP, _r(0.035, 0.065), 0.007, TEETH, 0.35, 0.15, _tint(GREEN))
		_ox_eye(pts, s * 100 + 20, white, [0, 0, 1, 0, 2, 0][s])
		if s % 2 == 0: # боковая веточка
			_reset(s * 100 + 50)
			var from := _on(pts, 0.5)
			var side := _path(from, _flat(a + 2.0), _r(0.14, 0.24), 0.8)
			if lod < 3:
				_stalk(side, 0.0012, 0.001, GREEN, GREEN * 1.1, [4, 2, 1, 1][lod])
			_ox_eye(side, s * 100 + 60, white, [0, 0, 1, 0, 0, 2][s])
	if lod < 2:
		for i in 9:
			_reset(900 + i)
			g.stem = i % n
			var b := i * 2.4
			_leaf(_flat(b) * _r(0.02, 0.12), _flat(b + _r(-0.4, 0.4)) + Vector3.UP * _r(0.4, 1.1), Vector3.UP, _r(0.07, 0.13), 0.011, SPOON, 0.5, 0.2, _tint(GREEN))


## Головка ромашки: 0 — раскрытая, 1 — бутон, 2 — отцветшая.
func _ox_eye(pts: PackedVector3Array, seed_: int, white: Color, state: int) -> void:
	_reset(seed_)
	var at := pts[-1]
	var axis := (_way(pts, 0.97) * 0.6 + _flat(_r(0, TAU)) * _r(0.15, 0.95) + Vector3.UP * 0.5).normalized()
	var r := _r(0.021, 0.028)
	var gold := Color(0.42, 0.25, 0.025)
	if state == 1:
		_head(at, 0.008)
		_pod(at - axis * 0.004, at + axis * 0.010, 0.0065, [6, 5, 3, 3][lod], GREEN, white * 0.75, 0.4)
		return
	_head(at, r)
	if lod == 3:
		_blot(at, axis, r * 0.9, white.lerp(gold, 0.16) if state == 0 else gold * 0.6, 3)
		return
	if lod == 2:
		if state == 0:
			_dome(at, axis, r, r * 0.12, 6, white, white)
		_dome(at + axis * r * 0.13, axis, r * 0.38, r * 0.22, 3, gold, gold) if state == 0 else _blot(at, axis, r * 0.4, gold * 0.6)
		return
	var b := _basis(axis)
	var n: int = [18, 10][lod]
	for i in n:
		if state == 2 and rng.randf() < 0.55:
			rng.randf()
			rng.randf()
			continue
		var ang := TAU * (i + _r(-0.15, 0.15)) / n
		var out := b * Vector3(cos(ang), 0, sin(ang))
		var side := axis.cross(out)
		var droop := _r(-0.1, 0.22) + (1.1 if state == 2 else 0.0)
		var w: float = r * [0.155, 0.27][lod]
		var col := white * _r(0.86, 1.05) * (0.7 if state == 2 else 1.0)
		var nor := axis + out * 0.25
		var long := r * _r(0.92, 1.06)
		var mid := at + out * long * 0.62 - axis * droop * r * 0.35
		var end := at + out * long - axis * droop * r
		var p0 := g.add(at + out * r * 0.3 - side * w * 0.55, nor, col * 0.85)
		g.add(at + out * r * 0.3 + side * w * 0.55, nor, col * 0.85)
		g.add(mid - side * w, nor, col)
		g.add(mid + side * w, nor, col)
		g.add(end - side * w * 0.55, nor, col)
		g.add(end + side * w * 0.55, nor, col)
		for k: int in [0, 2]:
			g.tri(p0 + k, p0 + k + 1, p0 + k + 2)
			g.tri(p0 + k + 1, p0 + k + 3, p0 + k + 2)
	_dome(at + axis * 0.0005, axis, r * 0.37, r * 0.27, [10, 6][lod], gold * 0.72, gold * (1.1 if state == 0 else 0.6), [3, 1][lod])
	if lod == 0: # чашечка снизу
		_dome(at, -axis, r * 0.36, r * 0.28, 6, GREEN, GREEN * 0.8)


func _cornflower() -> void:
	var grey := Color(0.105, 0.135, 0.075)
	var n := 5
	for s in n:
		_reset(s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var pts := _path(_root(s, n, 0.10), _flat(a), _r(0.5, 0.82), _r(0.1, 0.35))
		if lod < 3:
			_stalk(pts, 0.0016, 0.001, grey, grey)
		for i in [8, 5, 0, 0][lod]:
			_reset(s * 100 + 1 + i)
			_leaf(_on(pts, 0.05 + i * 0.1), _flat(i * 2.4 + a) + Vector3.UP * _r(0.8, 1.6), Vector3.UP + _flat(a), _r(0.08, 0.14), 0.0032, LANCE, 0.35, 0.0, _tint(grey), Color(-1, 0, 0), [4, 2][lod])
		_blue(pts, s * 100 + 20, [0, 0, 0, 1, 2][s])
		for i in 2:
			_reset(s * 100 + 50 + i)
			var side := _path(_on(pts, 0.45 + 0.2 * i), _flat(a + 1.5 + 2.6 * i), _r(0.13, 0.24), 0.6)
			if lod < 3:
				_stalk(side, 0.0011, 0.0009, grey, grey, [4, 2, 1, 1][lod])
			_blue(side, s * 100 + 60 + i * 10, [0, 1, 0, 0, 1, 0, 2, 0, 1, 0][s * 2 + i])


func _blue(pts: PackedVector3Array, seed_: int, state: int) -> void:
	_reset(seed_)
	var at := pts[-1]
	var axis := (_way(pts, 0.97) + _flat(_r(0, TAU)) * _r(0.1, 0.9)).normalized()
	var blue := Color(0.085, 0.125, 0.43) * _r(0.85, 1.1)
	blue.r *= _r(0.8, 1.5)
	var scale_ := Color(0.085, 0.095, 0.045)
	_head(at, 0.020 if state == 0 else 0.007)
	if lod < 3:
		_pod(at - axis * 0.002, at + axis * 0.014, 0.0056, [7, 5, 3, 3][lod], scale_, [scale_ * 1.3, blue * 0.7, Color(0.20, 0.16, 0.10)][state], 0.45)
	var top := at + axis * 0.012
	if state == 1:
		return
	if state == 2:
		_dome(top, axis, 0.007, 0.004, [7, 4, 3, 3][lod], Color(0.25, 0.21, 0.13), Color(0.16, 0.12, 0.08))
		return
	if lod >= 2:
		_blot(top, axis, 0.018, blue, [0, 0, 5, 3][lod])
		return
	var b := _basis(axis)
	var n: int = [10, 7][lod]
	for i in n: # краевые цветки — воронки с зубчатым краем
		var ang := TAU * (i + _r(-0.2, 0.2)) / n
		var out := (b * Vector3(cos(ang), 0, sin(ang)) + axis * _r(0.15, 0.55)).normalized()
		var side := axis.cross(out).normalized()
		var long := _r(0.016, 0.021)
		var w: float = [0.0055, 0.008][lod]
		var c := blue * _r(0.85, 1.15)
		var nor := axis + out * 0.3
		var p := g.add(top, nor, c * 0.6)
		var l := g.add(top + out * long * 0.85 - side * w, nor, c)
		var m := g.add(top + out * long * 1.05, nor, c * 1.1)
		var q := g.add(top + out * long * 0.85 + side * w, nor, c)
		if lod == 0:
			var x := g.add(top + out * long * 0.72 - side * w * 0.35, nor, c * 0.9)
			var y := g.add(top + out * long * 0.72 + side * w * 0.35, nor, c * 0.9)
			g.tri(p, l, x)
			g.tri(p, x, m)
			g.tri(p, m, y)
			g.tri(p, y, q)
		else:
			g.tri(p, l, m)
			g.tri(p, m, q)
	for i in [9, 4][lod]: # середина — тёмно-фиолетовая щётка
		var out := (axis + b * Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * 0.55).normalized()
		var side := out.cross(b.x).normalized() * 0.0014
		var c := Color(0.11, 0.05, 0.22)
		var p := g.add(top - side, axis, c * 0.7)
		g.add(top + side, axis, c * 0.7)
		g.add(top + out * _r(0.008, 0.011), axis, c * 1.3)
		g.tri(p, p + 1, p + 2)


## Щиток: веточки от верхушки к плоскому своду. Возвращает места головок.
func _umbel(pts: PackedVector3Array, count: int, r: float, col: Color) -> PackedVector3Array:
	var out := PackedVector3Array()
	var from := _on(pts, 0.86)
	var axis := _way(pts, 0.95)
	var b := _basis(axis)
	for i in count:
		var k := sqrt((i + 0.4) / count)
		var o := b * Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * k * r * _r(0.9, 1.1)
		out.append(pts[-1] + o - axis * (k * k * r * 0.32 + _r(0.0, 0.004)))
		if lod == 0 and i % 2 == 0 or lod == 1 and i % 4 == 0:
			_twig(from.lerp(pts[-1], _r(0.0, 0.6)), out[-1] - axis * 0.002, 0.0008, col)
	return out


func _yarrow() -> void:
	var grey := Color(0.095, 0.125, 0.055)
	var white := Color(0.40, 0.385, 0.335)
	var n := 5
	for s in n:
		_reset(s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var pts := _path(_root(s, n, 0.12), _flat(a), _r(0.42, 0.72), _r(0.05, 0.22))
		if lod < 3:
			_stalk(pts, 0.0021, 0.0017, grey, grey)
		for i in [7, 5, 0, 0][lod]:
			_reset(s * 100 + 1 + i)
			_feather(_on(pts, 0.04 + i * 0.11), _flat(i * 2.4 + a) + Vector3.UP * _r(0.5, 1.2), Vector3.UP, _r(0.05, 0.11) * (1.0 - i * 0.05), 0.010, 9, 0.3, _tint(grey))
		_reset(s * 100 + 20)
		var r := _r(0.030, 0.046)
		var old := s == 3 # отцветший, бурый
		var col := Color(0.17, 0.125, 0.07) if old else white * _r(0.88, 1.05)
		var axis := _way(pts, 0.95)
		if lod >= 2:
			_head(pts[-1], r)
			_blot(pts[-1] - axis * r * 0.25, axis, r, col * 0.92, [0, 0, 6, 4][lod])
			continue
		var heads := _umbel(pts, [46, 17][lod], r, grey)
		for p in heads:
			_reset(s * 100 + 21 + int(p.x * 1e5))
			var hr: float = _r(0.0052, 0.0068) * [1.0, 1.6][lod]
			_head(p, hr)
			if lod == 1:
				_dome(p, axis, hr, hr * 0.5, 4, col * 0.9, col)
				continue
			var b := _basis((axis + _flat(_r(0, TAU)) * 0.3).normalized()) # пять закруглённых лепестков и мутная середина
			var c := col * _r(0.85, 1.08)
			var mid := g.add(p + b.y * 0.0006, b.y, c * 0.8)
			for k in 5:
				var e := b * Vector3(cos(k * TAU / 5.0), 0.1, sin(k * TAU / 5.0))
				var f := b.y.cross(e)
				var q := g.add(p + e * hr * 0.95 - f * hr * 0.42, b.y, c)
				g.add(p + e * hr * 0.95 + f * hr * 0.42, b.y, c)
				g.tri(mid, q, q + 1)
			_dome(p + b.y * 0.0006, b.y, hr * 0.42, hr * 0.4, 4, Color(0.27, 0.23, 0.12), Color(0.33, 0.28, 0.14))


func _tansy() -> void:
	var green := Color(0.070, 0.115, 0.038)
	var gold := Color(0.43, 0.27, 0.018)
	var n := 5
	for s in n:
		_reset(s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var pts := _path(_root(s, n, 0.13), _flat(a), _r(0.72, 1.08), _r(0.04, 0.2))
		_stalk(pts, 0.0030, 0.0020, Color(0.10, 0.085, 0.045), green)
		for i in [10, 7, 4, 0][lod]:
			_reset(s * 100 + 1 + i)
			var u: float = 0.05 + i * ([0.08, 0.115, 0.2, 0.0][lod])
			_feather(_on(pts, u), _flat(i * 2.4 + a) + Vector3.UP * _r(0.35, 0.9), Vector3.UP, _r(0.13, 0.19) * (1.1 - u * 0.6), 0.034, 9, 0.45, _tint(green))
		_reset(s * 100 + 20)
		var r := _r(0.032, 0.05)
		var axis := _way(pts, 0.95)
		var old := s == 2
		if lod >= 2:
			_head(pts[-1], r)
			_blot(pts[-1] - axis * r * 0.2, axis, r * 0.92, (gold * 0.85).lerp(green, 0.15) * (0.55 if old else 1.0), [0, 0, 6, 4][lod])
			continue
		for p in _umbel(pts, [26, 15][lod], r, green):
			_reset(s * 100 + 21 + int(p.x * 1e5))
			var hr: float = _r(0.0050, 0.0064) * [1.0, 1.25][lod]
			_head(p, hr)
			var c := (Color(0.19, 0.115, 0.03) if old or rng.randf() < 0.12 else gold) * _r(0.82, 1.08)
			_dome(p, axis, hr, hr * 0.75, [8, 5][lod], c * 0.7, c, [2, 1][lod])
			if lod == 0:
				_dome(p, -axis, hr * 0.95, hr * 0.8, 5, green, green * 0.8)


func _fireweed() -> void:
	var green := Color(0.075, 0.115, 0.045)
	var red := Color(0.17, 0.065, 0.045)
	var pink := Color(0.285, 0.062, 0.185)
	var n := 5
	for s in n:
		_reset(s * 1000)
		g.stem = s
		var a := _r(0, TAU)
		var h := _r(1.0, 1.55)
		var pts := _path(_root(s, n, 0.20), _flat(a), h, _r(0.03, 0.14))
		var old := s == 3 # отцвёл почти целиком
		_stalk(pts, 0.0038, 0.0015, Color(0.115, 0.085, 0.045), Color(0.13, 0.07, 0.05))
		for i in [34, 17, 7, 3][lod]:
			_reset(s * 1000 + 1 + i)
			var u := lerpf(0.08, 0.66, (i + 0.5) / [34, 17, 7, 3][lod])
			var col := _tint(green).lerp(Color(0.24, 0.085, 0.035), clampf(0.5 - u * 1.8 + _r(-0.3, 0.2), 0.0, 1.0)) # снизу краснеют
			_leaf(_on(pts, u), _flat(i * 2.4 + a) + Vector3.UP * _r(0.15, 0.7), Vector3.UP, _r(0.09, 0.14) * (1.15 - u * 0.5), [0.0085, 0.010, 0.015, 0.02][lod], LANCE, 0.45, 0.25, col, Color(-1, 0, 0), [4, 3, 2, 2][lod])
		if lod == 3:
			_reset(s * 1000 + 100)
			var p := _on(pts, 0.84)
			_head(p, 0.035)
			_pod(_on(pts, 0.68), pts[-1], 0.040, 3, (pink if not old else red) * 0.85, pink * 0.7 if not old else red, 0.3)
			continue
		var count: int = [44, 22, 11][lod]
		for i in count:
			_reset(s * 1000 + 100 + i)
			var k := (i + 0.5) / count
			var p := _on(pts, lerpf(0.60, 0.995, k))
			var out := _flat(i * 2.4)
			var open := 0.72 if old else 0.30
			if k < open: # стручки, торчат вверх; часть лопнула и белеет пухом
				var tip := p + (out * 0.75 + Vector3.UP * 0.75) * 0.055 * _r(0.8, 1.2)
				_head(p, 0.025, 0.2)
				if lod < 2:
					_twig(p, tip, 0.0013, red * _r(0.8, 1.2))
				if rng.randf() < 0.3:
					_head(tip, 0.008, 1.0)
					_pod(p.lerp(tip, 0.6), tip + Vector3.UP * 0.006, 0.0045, 3, Color(0.17, 0.15, 0.125), Color(0.215, 0.20, 0.175))
			elif k < (0.86 if old else 0.80): # раскрытые: четыре лепестка
				var at := p + out * 0.030 + Vector3.UP * 0.004
				_head(at, 0.015, 1.0)
				var axis := (out + Vector3.UP * _r(-0.15, 0.35)).normalized()
				var c := pink * _r(0.82, 1.15)
				if lod == 2:
					_blot(at, axis, 0.026, c, 3)
					continue
				_twig(p, at, 0.001, red)
				_head(at, 0.015, 1.0)
				var b := _basis(axis)
				for q in 4:
					var e := b * Vector3(cos(q * PI / 2 + 0.6), 0.18, sin(q * PI / 2 + 0.6))
					var f := axis.cross(e).normalized()
					var v0 := g.add(at, axis, c * 0.55)
					g.add(at + e * 0.011 - f * 0.0058, axis, c)
					g.add(at + e * 0.011 + f * 0.0058, axis, c)
					g.tri(v0, v0 + 1, v0 + 2)
					if lod == 0:
						g.add(at + e * 0.0155, axis, c * 1.1)
						g.tri(v0 + 1, v0 + 3, v0 + 2)
			else: # бутоны книзу
				var long := lerpf(0.016, 0.006, (k - 0.8) / 0.2)
				_head(p, 0.01)
				_pod(p + out * 0.005, p + out * (0.007 + long * 0.7) + Vector3.UP * lerpf(-0.9, 0.7, (k - 0.8) / 0.2) * long, long * 0.2, 3, red, pink * 0.6)


func _poppy() -> void:
	var green := Color(0.085, 0.120, 0.055)
	var red := Color(0.36, 0.020, 0.012)
	var n := 5
	for s in n:
		_reset(s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var state: int = [0, 0, 1, 0, 2][s]
		var pts := _path(_root(s, n, 0.12), _flat(a), _r(0.42, 0.70), _r(0.08, 0.35))
		if lod < 3:
			_stalk(pts, 0.0015, 0.0012, green, Color(0.12, 0.10, 0.05))
		if lod < 2:
			for i in 2:
				_reset(s * 100 + 1 + i)
				_feather(_on(pts, 0.1 + 0.2 * i), _flat(i * 2.6 + a) + Vector3.UP * 0.8, Vector3.UP, _r(0.07, 0.11), 0.024, 5, 0.35, _tint(green))
		_reset(s * 100 + 20)
		var at := pts[-1]
		var axis := (_way(pts, 0.97) * 0.5 + _flat(_r(0, TAU)) * _r(0.2, 0.9) + Vector3.UP * 0.5).normalized()
		if state == 1: # бутон на поникшей шейке
			var neck := at + _flat(a) * 0.014 + Vector3.UP * 0.008
			if lod < 2:
				_twig(at, neck, 0.0012, green)
			_head(neck, 0.009)
			_pod(neck, neck + (_flat(a) * 0.3 + Vector3.DOWN).normalized() * 0.022, 0.0065, [7, 5, 3, 3][lod], green, green.lerp(red, 0.25))
			continue
		if state == 2: # коробочка
			_head(at, 0.009)
			_pod(at, at + Vector3.UP * 0.018, 0.0062, [7, 5, 3, 3][lod], green * 1.1, green * 1.25, 0.75)
			if lod < 2:
				_dome(at + Vector3.UP * 0.0165, Vector3.UP, 0.0062, 0.002, 7, Color(0.12, 0.09, 0.05), Color(0.16, 0.12, 0.07))
			continue
		var r := _r(0.030, 0.040)
		_head(at, r, 1.0)
		if lod == 3:
			_blot(at + axis * r * 0.25, axis, r * 0.9, red * 0.9, 4)
			continue
		if lod == 2: # чаша с тёмной серединой
			_dome(at + axis * r * 0.45, -axis, r * 0.95, r * 0.5, 6, red, red * 0.35)
			continue
		var b := _basis(axis)
		var across: int = [5, 2][lod]
		var along: int = [3, 1][lod]
		for q in 4: # лепестки внахлёст, мятые по краю
			var c := red * _r(0.85, 1.12)
			var wide := 1.0 if q % 2 else 1.12
			var cup := 0.55 if q % 2 else 0.35
			var base := g.add(at, axis, c * 0.12)
			var last := -1
			for j in range(1, along + 1):
				var t := float(j) / along
				var first := g.v.size()
				for i in across + 1:
					var x := float(i) / across * 2.0 - 1.0
					var ang := q * PI / 2 + x * 0.95 * (0.7 + 0.3 * t)
					var far := r * wide * t * (1.0 - 0.16 * x * x) * (1.0 + _r(-0.06, 0.06) * t)
					var o := b * Vector3(cos(ang), 0, sin(ang))
					var lift := r * cup * t * t * (1.0 + 0.25 * x * x) + _r(-0.07, 0.07) * r * t
					g.add(at + o * far + axis * lift, axis - o * 0.7 + b.x * _r(-0.35, 0.35) + b.z * _r(-0.35, 0.35), c * lerpf(0.55, 1.05, t) * _r(0.9, 1.08))
				for i in across:
					if last < 0:
						g.tri(base, first + i, first + i + 1)
					else:
						g.tri(last + i, first + i, last + i + 1)
						g.tri(last + i + 1, first + i, first + i + 1)
				last = first
		var dark := Color(0.022, 0.018, 0.020)
		_dome(at + axis * r * 0.05, axis, r * 0.36, r * 0.16, [10, 6][lod], dark, dark * 1.5)
		_pod(at + axis * r * 0.05, at + axis * r * 0.38, r * 0.12, [6, 4][lod], green, green * 1.3, 0.8)


# --- Травы куртинами ---

func _timothy() -> void:
	var green := Color(0.085, 0.125, 0.045)
	var n: int = [13, 13, 9, 6][lod]
	for s in n:
		_reset(s * 100)
		g.stem = s % 8
		var a := _r(0, TAU)
		var h := _r(0.72, 1.08)
		var pts := _path(_root(s, 13, 0.15), _flat(a), h, _r(0.08, 0.34))
		var dry := rng.randf() < 0.4
		var col := Color(0.20, 0.17, 0.085) if dry else green * 1.15
		if lod < 3:
			_stalk(pts, 0.0015, 0.0012, green, col, [5, 3, 2, 1][lod])
		var ear := Color(0.125, 0.098, 0.050) if dry else Color(0.080, 0.092, 0.040)
		_ear(pts, _r(0.055, 0.095) / h, _r(0.0040, 0.0050), ear * _r(0.88, 1.12))
		if lod < 2:
			for i in 2:
				_reset(s * 100 + 1 + i)
				_leaf(_on(pts, 0.2 + 0.25 * i), _flat(a + 1.0 + i * 3.0) + Vector3.UP * 1.5, _flat(a) + Vector3.UP, _r(0.14, 0.22), 0.0030, BLADE, 0.55, 0.0, _tint(green), Color(-1, 0, 0), [4, 2][lod])
	_tussock([16, 9, 5, 0][lod], 2000, 0.14, 0.30, 0.52, 0.0036, green)


## Колос-свечка: валик на верхушке.
func _ear(pts: PackedVector3Array, part: float, r: float, col: Color) -> void:
	var n: int = [6, 4, 3, 3][lod]
	var rings: Array = [[0.0, 0.0, 0.06, 0.85, 0.5, 1.0, 0.92, 0.85, 1.0, 0.0], [0.0, 0.0, 0.15, 1.0, 0.85, 0.9, 1.0, 0.0], [0.0, 0.2, 0.5, 1.2, 1.0, 0.0], [0.0, 0.2, 0.5, 1.2, 1.0, 0.0]][lod]
	g.kind = HEAD
	g.glow = 0.5
	var last := -1
	for k in rings.size() / 2:
		var u: float = 1.0 - part * (1.0 - rings[k * 2])
		g.at = _on(pts, u)
		g.size = r
		var b := _basis(_way(pts, u))
		var first := g.v.size()
		for i in n:
			var o := b * Vector3(cos(TAU * i / n), 0, sin(TAU * i / n))
			g.add(g.at + o * r * rings[k * 2 + 1], o + Vector3.UP * 0.3, col * (0.8 if i % 2 else 1.15))
		if last >= 0:
			for i in n:
				g.tri(last + i, last + (i + 1) % n, first + i)
				g.tri(last + (i + 1) % n, first + (i + 1) % n, first + i)
		last = first


## Пучок дугой расходящихся листьев у корня.
func _tussock(n: int, seed_: int, r: float, low: float, high: float, w: float, col: Color) -> void:
	for i in n:
		_reset(seed_ + i)
		g.stem = i % 8
		var a := i * 2.4 + _r(-0.4, 0.4)
		var long := _r(low, high)
		var c := _tint(col, 0.2)
		_leaf(_flat(a) * r * _r(0.1, 1.0), _flat(a + _r(-0.7, 0.7)) * _r(0.25, 0.9) + Vector3.UP, _flat(a) * -0.3 + Vector3.UP, long, w * _r(0.8, 1.2) * [1.0, 1.15, 1.6, 2.0][lod], BLADE, _r(0.25, 0.75), 0.35, c, c.lerp(Color(0.19, 0.16, 0.07), 0.45 if i % 4 == 0 else 0.1), [6, 4, 2, 2][lod])


func _cocksfoot() -> void:
	var green := Color(0.082, 0.118, 0.042)
	_tussock([34, 20, 9, 5][lod], 0, 0.13, 0.42, 0.78, 0.0062, green)
	var n: int = [7, 7, 5, 3][lod]
	for s in n:
		_reset(1000 + s * 100)
		g.stem = s
		var a := _r(0, TAU)
		var h := _r(0.72, 1.08)
		var pts := _path(_root(s, 7, 0.11), _flat(a), h, _r(0.08, 0.28))
		var straw := Color(0.225, 0.185, 0.10)
		if lod < 3:
			_stalk(pts, 0.0014, 0.0010, green, straw, [5, 3, 2, 1][lod])
		for i in [8, 5, 3, 1][lod]: # комковатая метёлка в одну сторону
			_reset(1000 + s * 100 + 1 + i)
			var k: float = (i + 0.5) / [8, 5, 3, 1][lod]
			var from := _on(pts, lerpf(0.80, 0.99, k))
			var long := lerpf(0.05, 0.006, k)
			var at := from + (_flat(a + _r(-0.6, 0.6)) + Vector3.UP * 0.6) * long
			if lod == 0:
				_twig(from, at, 0.0007, straw)
			_head(at, 0.008, 0.6)
			_pod(at - Vector3.UP * 0.010, at + (Vector3.UP * 0.9 + _flat(a) * 0.4) * lerpf(0.026, 0.017, k), lerpf(0.0062, 0.0045, k) * [1.0, 1.25, 1.5, 2.2][lod], [5, 4, 3, 3][lod], straw * 0.42, straw * _r(0.55, 0.75), 0.45)


# --- Лес и обочина ---

func _fern() -> void:
	var n: int = [10, 10, 9, 7][lod]
	for f in n:
		_reset(f * 1000)
		g.stem = f % 8
		var a := TAU * (f * 0.382 + _r(-0.06, 0.06))
		var out := _flat(a)
		var long := _r(0.72, 1.08)
		var lift := _r(1.15, 1.75)
		var green := _tint(Color(0.078, 0.108, 0.028), 0.18)
		if f == 4:
			green = Color(0.15, 0.112, 0.036)
		elif f == 7:
			green = green.lerp(Color(0.13, 0.105, 0.036), 0.5)
		var spine := PackedVector3Array()
		for i in 11:
			var t := i / 10.0
			spine.append(out * 0.03 + (out * (t * 0.85 + 0.25 * t * t) + Vector3.UP * lift * (t - 0.62 * t * t)) * long)
		if lod < 2:
			_stalk(spine, 0.0028, 0.0008, Color(0.11, 0.085, 0.04), green, [6, 4][lod])
		if lod >= 2: # перо — один треугольник
			g.kind = LEAF
			g.size = 0.03
			g.glow = 0.9
			var rows: int = [8, 5][lod - 2]
			for k in rows:
				var t := lerpf(0.2, 0.9, float(k) / (rows - 1))
				var wide := 0.15 * sin(PI * pow(lerpf(0.10, 1.0, (t - 0.17) / 0.83), 0.62)) + 0.01
				g.at = _on(spine, t)
				for s: float in [-1.0, 1.0]:
					var q := g.add(_on(spine, t - 0.32 / rows), Vector3.UP + out * 0.3, green * 0.85)
					g.add(_on(spine, t + 0.32 / rows), Vector3.UP + out * 0.3, green * 0.9)
					g.add(_on(spine, t + 0.3 / rows) + out.cross(Vector3.UP) * s * wide, Vector3.UP + out * 0.3, green * _r(0.9, 1.15))
					g.tri(q, q + 1, q + 2)
			continue
		var pairs: int = [19, 12][lod]
		for i in pairs:
			_reset(f * 1000 + 10 + i)
			var t := lerpf(0.17, 0.985, float(i) / (pairs - 1))
			var w := 0.135 * sin(PI * pow(lerpf(0.10, 1.0, (t - 0.17) / 0.83), 0.62)) + 0.008
			var at := _on(spine, t)
			var way := _way(spine, t)
			var up := way.cross(out.cross(Vector3.UP)).normalized()
			if up.y < 0.0:
				up = -up
			for s: float in [-1.0, 1.0]:
				var dir := (out.cross(Vector3.UP) * s + way * 0.32 + up * _r(-0.05, 0.16)).normalized()
				var c := green * _r(0.86, 1.14)
				if lod == 1:
					_leaf(at, dir, up, w, 0.0125, [0.7, 1.0, 0.0], 0.16, 0.0, c, Color(-1, 0, 0), 2)
				else:
					_pinna(at, dir, up, w, c)


## Перо вайи: ряд косых долек по обе стороны жилки.
func _pinna(at: Vector3, dir: Vector3, up: Vector3, size: float, col: Color) -> void:
	var side := dir.cross(up).normalized()
	g.kind = LEAF
	g.glow = 1.0
	g.size = 0.011
	var n := maxi(3, roundi(size / 0.0145))
	for i in n:
		var t := float(i) / n
		var p := at + dir * size * t + Vector3.DOWN * size * 0.16 * t * t
		var w := 0.0165 * (1.0 - pow(t, 1.8) * 0.85) * minf(1.0, size / 0.05)
		var step := size / n
		g.at = p
		var soft := up + Vector3.UP * 0.5
		var a := g.add(p, soft, col * 0.85)
		g.add(p + dir * step * 1.05, soft, col * 0.9)
		g.add(p + dir * step * 1.15 + side * w - up * w * 0.15, soft + side * 0.3, col * 1.08)
		g.add(p + dir * step * 1.15 - side * w - up * w * 0.15, soft - side * 0.3, col * 1.08)
		g.tri(a, a + 1, a + 2)
		g.tri(a, a + 3, a + 1)


func _burdock() -> void:
	var green := Color(0.100, 0.128, 0.042)
	var heart: Array[float] = [0.55, 0.95, 1.0, 0.92, 0.72, 0.42, 0.0]
	for i in 9:
		_reset(i * 10)
		g.stem = i % 8
		var a := i * 2.4 + _r(-0.3, 0.3)
		var up := _r(0.7, 1.5) * (1.3 if i < 4 else 0.7)
		var long := _r(0.20, 0.34)
		var at := _flat(a) * long + Vector3.UP * long * up * 0.75
		if lod < 2:
			_twig(Vector3.ZERO, at, 0.0055, Color(0.14, 0.12, 0.07))
		var c := _tint(green, 0.14)
		if i == 5:
			c = Color(0.20, 0.16, 0.055)
		_plate(at, (_flat(a) + Vector3.UP * _r(-0.25, 0.25)), _r(0.26, 0.40), _r(0.11, 0.155), heart, c)
	for s in 2:
		_reset(200 + s * 100)
		g.stem = 1 + s
		var a := _r(0, TAU)
		var pts := _path(_flat(a) * 0.03, _flat(a), _r(0.95, 1.3), _r(0.05, 0.16))
		var bark := Color(0.13, 0.085, 0.05)
		_stalk(pts, 0.0065, 0.0025, bark, green)
		for i in [5, 5, 3, 2][lod]:
			_reset(200 + s * 100 + 1 + i)
			var u := lerpf(0.38, 0.92, i / 4.0)
			var out := _flat(a + i * 2.4)
			var from := _on(pts, u)
			if i < 3:
				_plate(from, out + Vector3.UP * 0.35, _r(0.12, 0.2) * (1.2 - u * 0.5), 0.055, heart, _tint(green))
			var tip := from + (out + Vector3.UP * 1.1) * _r(0.10, 0.2)
			if lod < 3:
				_twig(from, tip, 0.0018, bark)
			for k in [4, 3, 1, 1][lod]:
				_reset(200 + s * 100 + 10 + i * 5 + k)
				_bur(tip + (_flat(k * 1.9 + i) * 0.022 + Vector3.UP * 0.012 * k) * float(k > 0), _r(0.011, 0.015) * [1.0, 1.0, 1.7, 1.9][lod])
		_bur(pts[-1], 0.015)


## Репей: шарик с крючками и лиловой кисточкой, часть уже бурая.
func _bur(at: Vector3, r: float) -> void:
	var old := rng.randf() < 0.45
	var c := Color(0.115, 0.078, 0.040) if old else Color(0.085, 0.088, 0.038)
	_head(at, r, 0.3)
	_pod(at - Vector3.UP * r * 0.9, at + Vector3.UP * r, r * 0.85, [7, 5, 4, 3][lod], c * 0.75, c)
	if lod == 0:
		for i in 22:
			var y := 1.0 - 2.0 * (i + 0.5) / 22.0
			var o := (_flat(i * 2.4) * sqrt(1.0 - y * y) + Vector3.UP * y)
			var s := o.cross(Vector3(0.3, 0.9, 0.2)).normalized() * 0.0009
			var p := g.add(at + o * r * 0.7 - s, o, c)
			g.add(at + o * r * 0.7 + s, o, c)
			g.add(at + o * r * 1.35, o, c * 1.3)
			g.tri(p, p + 1, p + 2)
	if lod < 2 and not old:
		_dome(at + Vector3.UP * r * 0.75, Vector3.UP, r * 0.5, r * 0.75, [6, 4][lod], Color(0.13, 0.035, 0.10), Color(0.20, 0.055, 0.155))


## Большой лист сеткой: волнистый край, продавленные жилки.
func _plate(at: Vector3, dir: Vector3, long: float, w: float, profile: Array[float], col: Color) -> void:
	if lod >= 2:
		_leaf(at, dir, Vector3.UP, long, w, profile, 0.5, 0.0, col, Color(-1, 0, 0), 3 if lod == 2 else 2)
		return
	dir = dir.normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var nor := side.cross(dir)
	var rows: int = [8, 4][lod]
	var cols: int = [6, 2][lod]
	g.kind = LEAF
	g.glow = 0.8
	g.size = w
	var wave := _r(0, TAU)
	for j in rows + 1:
		var t := float(j) / rows
		var x := t * (profile.size() - 1)
		var half := w * lerpf(profile[int(x)], profile[mini(int(x) + 1, profile.size() - 1)], x - int(x))
		for i in cols + 1:
			var u := float(i) / cols * 2.0 - 1.0
			g.at = at + dir * long * t + Vector3.DOWN * long * 0.5 * t * t
			var back := dir * -0.18 * long * u * u * (1.0 - t) * (1.0 - t) # сердцевидное основание
			var rise := nor * (absf(u) * 0.30 * half + sin(t * 11.0 + wave + u * 2.0) * 0.07 * w * absf(u))
			var vein := 1.14 if i * 2 == cols else 0.9 if (i + j) % 2 else 1.04
			g.add(g.at + side * half * u + back + rise, nor + Vector3.UP * 0.5 - side * u * 0.5 + dir * sin(t * 11.0 + wave) * 0.3, col * vein)
	var first := g.v.size() - (rows + 1) * (cols + 1)
	for j in rows:
		for i in cols:
			var a := first + j * (cols + 1) + i
			g.tri(a, a + 1, a + cols + 1)
			g.tri(a + 1, a + cols + 2, a + cols + 1)


func _nettle() -> void:
	var green := Color(0.080, 0.114, 0.032)
	var n: int = [8, 8, 7, 5][lod]
	for s in n:
		_reset(s * 1000)
		g.stem = s
		var a := _r(0, TAU)
		var h := _r(0.72, 1.25)
		var pts := _path(_root(s, 8, 0.20), _flat(a), h, _r(0.04, 0.2))
		_stalk(pts, 0.0026, 0.0014, Color(0.10, 0.08, 0.045), green)
		var pairs: int = [10, 8, 5, 3][lod]
		for i in pairs:
			var u := lerpf(0.16, 0.99, float(i) / (pairs - 1))
			for k in 2:
				_reset(s * 1000 + 1 + i * 2 + k)
				var b := a + i * PI / 2 + k * PI + _r(-0.15, 0.15) # накрест
				var out := _flat(b)
				var long: float = _r(0.075, 0.115) * (1.0 - 0.62 * smoothstep(0.6, 1.0, u)) * [1.0, 1.05, 1.35, 1.6][lod]
				var from := _on(pts, u)
				var at := from + (out + Vector3.UP * 0.5) * long * 0.22
				if lod == 0:
					_twig(from, at, 0.0008, green)
				var c := _tint(green, 0.14) if u > 0.3 or rng.randf() < 0.6 else Color(0.17, 0.15, 0.05)
				_leaf(at, out + Vector3.UP * lerpf(0.25, 0.75, u), Vector3.UP, long, long * 0.34, [0.45, 1.0, 0.8, 0.98, 0.7, 0.82, 0.5, 0.58, 0.26, 0.0], 0.5, 0.3, c)
				if lod < 2 and u > 0.45 and u < 0.97: # серёжки
					for q in [3, 1][lod]:
						var from2 := from + Vector3.UP * 0.003
						var end := from2 + (_flat(b + 0.7 * (q - 1)) * 0.7 + Vector3.DOWN * 0.55) * _r(0.03, 0.055)
						_twig(from2, end, [0.0016, 0.0028][lod], Color(0.125, 0.135, 0.060))


# --- Кусты: вершины как у build_meshes.gd, рисует plant.gdshader ---

## 6 — шиповник с ягодами, 7 — ива, 8 — орешник, 9 — можжевельник.
## Цвет: r — затенение внутри, g — оттенок, a — номер (важность); CUSTOM0 — точка крепления; UV: 0 дерево, 1 лист, 2 ягода; гибкость.
func _bush(k: int) -> void:
	var high: float = [1.55, 3.0, 3.1, 2.5][k]
	var wide: float = [1.15, 1.35, 1.35, 0.36][k]
	var stems: int = [15, 17, 12, 9][k]
	var twigs: Array = [] # [точки, r0, r1, номер, гибкость]
	var leaves: Array = [] # [где, куда, размер, номер, гибкость]
	var fruit: Array = []
	rng.seed = 4006 + k
	for s in stems:
		var ang := TAU * (s * 0.382 + _r(-0.05, 0.05))
		var lean := sqrt((s + 0.5) / stems)
		var side := _flat(ang)
		var root := side * 0.16 * lean * minf(wide, 1.0) - Vector3(0, 0.12, 0)
		var tall := high * _r(0.72, 1.0)
		var stem := PackedVector3Array()
		for i in 9:
			var t := i / 8.0
			var p: Vector3
			match k:
				0: p = side * wide * lean * (0.35 * t + 0.65 * t * t) + Vector3.UP * tall * (1.5 * t - lean * 0.72 * t * t - (1.0 - lean) * 0.5 * t * t) # плети дугой
				1: p = side * wide * lean * (0.55 * t + 0.45 * t * t) + Vector3.UP * tall * (1.0 - 0.3 * lean * lean) * (t - 0.05 * t * t)
				2: p = side * wide * lean * (0.75 * t + 0.25 * t * t) + Vector3.UP * tall * (1.0 - 0.34 * lean * lean) * t
				_: p = side * wide * lean * (0.45 + 0.55 * sin(PI * minf(t + 0.15, 1.0))) * (0.75 if s % 3 else 1.05) + Vector3.UP * tall * (1.0 - 0.38 * lean) * t
			stem.append(root + p + Vector3(_r(-1, 1), _r(-1, 1), _r(-1, 1)) * 0.02 * high * float(i > 0) * (0.4 if k == 3 else 0.8))
		twigs.append([stem, [0.009, 0.014, 0.019, 0.010][k], 0.003, 0.0 if s % 3 == 0 else 0.05 if s % 3 == 1 else 0.2, Vector2(0.0, 0.36 if k == 3 else 0.8)])
		var sub: int = [14, 15, 11, 38][k]
		for b in sub:
			var u := lerpf([0.16, 0.14, 0.24, 0.03][k], 0.99, (b + rng.randf()) / sub)
			var from := _on(stem, u)
			var out := (Vector3(from.x, 0, from.z) * 0.8 / wide + Vector3(_r(-1, 1), 0, _r(-1, 1)) * 0.8).normalized()
			var rise: float = [_r(0.0, 0.9), _r(0.7, 1.9), _r(0.1, 0.8), _r(1.1, 2.0)][k]
			var long: float = [lerpf(0.42, 0.20, u), lerpf(0.75, 0.38, u), lerpf(0.62, 0.34, u), 0.34 * (1.05 - 0.75 * u)][k] * _r(0.7, 1.2)
			var dir := (out + Vector3.UP * rise).normalized()
			var branch := PackedVector3Array()
			for i in 5:
				var t := i / 4.0
				branch.append(from + dir * long * t + Vector3.DOWN * long * t * t * [0.25, 0.22, 0.12, -0.12][k] + Vector3(_r(-1, 1), _r(-1, 1), _r(-1, 1)) * 0.012 * float(i > 0))
			var stiff := 0.45 if k == 3 else 1.0
			var bend := Vector2(0.8 * u, 0.3 + 0.8 * u) * stiff
			twigs.append([branch, [0.0035, 0.0032, 0.0045, 0.003][k], 0.001, _r(0.05, 0.6), bend])
			var flex := lerpf(bend.x, bend.y, 0.7)
			match k:
				0: # перистые листья и ягоды
					for i in 7:
						var at := _on(branch, lerpf(0.15, 1.0, (i + rng.randf()) / 7.0))
						var way := (out.rotated(Vector3.UP, _r(-1.6, 1.6)) + Vector3.UP * _r(-0.2, 0.8)).normalized()
						var rank := rng.randf()
						var across := way.cross(Vector3.UP).normalized()
						for q in 7: # семь листочков, пропадают порознь
							var t := 1.0 if q == 6 else 0.35 + 0.28 * (q / 2)
							var d := way if q == 6 else (way * 0.5 + across * (1.0 if q % 2 else -1.0)).normalized()
							leaves.append([at + way * 0.062 * t, d, _r(0.026, 0.036), fposmod(rank + q * 0.143, 1.0), flex])
					if rng.randf() < 0.65:
						for i in rng.randi_range(1, 4):
							var at := _on(branch, _r(0.75, 1.0))
							fruit.append([at, at + Vector3(_r(-1, 1), _r(-1.3, 0.3), _r(-1, 1)).normalized() * 0.022, _r(0.0082, 0.0102), rng.randf() * 0.55, flex])
				1: # прутья с узкими листьями вдоль
					for i in 40:
						var t := (i + 0.5) / 40.0
						var way := _way(branch, t)
						var d := (way * 1.1 + _flat(i * 2.4) * 0.8 + Vector3.DOWN * 0.15).normalized()
						leaves.append([_on(branch, t), d, _r(0.065, 0.105) * (1.1 - 0.4 * t), rng.randf(), lerpf(bend.x, bend.y, t)])
				2: # крупные круглые листья двумя рядами
					for w in 3:
						var f2 := _on(branch, [0.35, 0.65, 0.92][w])
						var d2 := (dir + Vector3(_r(-1, 1), _r(-0.5, 0.4), _r(-1, 1)) * 0.9).normalized()
						var tip := f2 + d2 * _r(0.16, 0.28)
						twigs.append([PackedVector3Array([f2, f2.lerp(tip, 0.5), tip]), 0.0016, 0.0009, _r(0.3, 1.0), Vector2(flex, flex)])
						var across := d2.cross(Vector3.UP).normalized()
						for i in 8:
							var d := (d2 * 0.7 + across * (1.0 if i % 2 else -1.0) * _r(0.6, 1.0) + Vector3.UP * _r(-0.45, 0.15)).normalized()
							leaves.append([f2.lerp(tip, (i + 1) / 8.0), d, _r(0.065, 0.105), rng.randf(), flex])
				_: # хвоя мутовками
					for i in 20:
						var t := (i + 0.5) / 20.0
						var way := _way(branch, t)
						leaves.append([_on(branch, t) + _flat(i * 2.4) * 0.006, (way * 1.0 + _flat(i * 2.4)).normalized(), _r(0.045, 0.085), rng.randf(), lerpf(bend.x, bend.y, t)])
					if rng.randf() < 0.3:
						fruit.append([_on(branch, 0.7), _on(branch, 0.7) + out * 0.008, 0.0042, rng.randf() * 0.4, flex])
	var mid := Vector3(0, high * 0.5, 0)
	for l in 4:
		lod = l
		var part: float = [1.0, 0.28, 0.075, 0.025][l]
		var m := Shrub.new()
		for t: Array in twigs:
			if t[3] <= [1.0, 0.35, 0.1, 0.06][l]:
				m.tube(t[0], t[1], t[2], [5, 3, 3, 3][l] if t[1] > 0.008 else 3, [9, 4, 3, 3][l] if t[3] < 0.21 and t[1] > 0.008 else [4, 3, 2, 2][l], Color(_shade(t[0][t[0].size() / 2], mid, high, wide), 0.5, 0.0, t[3]), t[4])
		for f: Array in leaves:
			if f[3] > part:
				continue
			rng.seed = int(f[3] * 1e6)
			var p: Vector3 = f[0]
			var puff := ((p - mid) / Vector3(wide, high * 0.6, wide) + Vector3(0, 0.35, 0)).normalized()
			m.leaf(k, l, p, f[1], Vector3(_r(-0.5, 0.5), 1, _r(-0.5, 0.5)), f[2], puff, Color(_shade(p, mid, high, wide), rng.randf(), 0.0, f[3]), f[4])
		for f: Array in fruit:
			if f[3] <= part:
				m.berry(f[0], f[1], f[2], [6, 4, 3, 3][l], Color(maxf(0.75, _shade(f[0], mid, high, wide)), 0.5, 0.0, f[3]), f[4])
		_save(m.mesh(), "bush_%d_%d" % [k + 6, l])


## Темнее в глубине и у земли, но не до черноты.
func _shade(p: Vector3, mid: Vector3, high: float, wide: float) -> float:
	var d := ((p - mid) / Vector3(wide, high * 0.55, wide)).length()
	return lerpf(0.42 if wide > 0.5 else 0.3, 1.0, smoothstep(0.2, 1.0, d)) * lerpf(0.72, 1.0, smoothstep(0.0, 0.4, p.y / high))


class Shrub:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var idx := PackedInt32Array()

	func add(p: Vector3, nor: Vector3, col: Color, a: Vector2, anchor: Vector3) -> int:
		v.append(p)
		n.append(nor.normalized())
		c.append(col)
		uv.append(a)
		c0.append_array([anchor.x, anchor.y, anchor.z])
		return v.size() - 1

	func mesh() -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_CUSTOM0] = c0
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		return m

	func tube(pts: PackedVector3Array, r0: float, r1: float, k: int, rings: int, col: Color, flex: Vector2) -> void:
		var last := -1
		for i in rings:
			var u := float(i) / (rings - 1)
			var x := u * (pts.size() - 1) * 0.9999
			var p := pts[int(x)].lerp(pts[int(x) + 1], x - int(x))
			var tan := (pts[int(x) + 1] - pts[int(x)]).normalized()
			var a := tan.cross(Vector3(0.3, 0.1, 1)).normalized()
			var b := tan.cross(a)
			var first := v.size()
			for j in k:
				var o := a * cos(TAU * j / k) + b * sin(TAU * j / k)
				add(p + o * lerpf(r0, r1, u), o, col, Vector2(0.0, lerpf(flex.x, flex.y, u)), p)
			if last >= 0:
				for j in k:
					var j1 := (j + 1) % k
					idx.append_array([last + j, first + j, last + j1, last + j1, first + j, first + j1])
			last = first

	## Лист своей формы: 0 — овальный листочек, 1 — узкий ивовый, 2 — круглый с острым кончиком, 3 — три хвоинки.
	func leaf(kind: int, lod: int, at: Vector3, out: Vector3, up: Vector3, size: float, puff: Vector3, col: Color, flex: float) -> void:
		var side := out.cross(up).normalized()
		var nor := side.cross(out).normalized()
		var soft := (nor * (1.0 if nor.dot(puff) > 0.0 else -1.0) * 0.6 + puff).normalized()
		var f := Vector2(1, flex)
		if kind == 3:
			for q in 3:
				var o := (out + side * (q - 1) * 0.75 + nor * (0.35 if q == 1 else -0.1)).normalized()
				var w: Vector3 = (side - nor * (q - 1) * 0.5) * size * [0.065, 0.13, 0.17, 0.20][lod]
				var a := add(at - w, soft, col, f, at)
				add(at + w, soft, col, f, at)
				add(at + o * size, soft + o * 0.4, col, f, at)
				idx.append_array([a, a + 1, a + 2])
			return
		# Пары «где по длине, полуширина»: до острия
		var shape: Array = [[0.28, 0.27, 0.68, 0.28], [0.25, 0.070, 0.60, 0.080], [0.12, 0.27, 0.45, 0.44, 0.76, 0.33]][kind]
		if lod > 0:
			shape = [[0.48, 0.31], [0.45, 0.09], [0.18, 0.33, 0.66, 0.42]][kind] if lod < 3 or kind != 2 else [0.5, 0.45]
		var root := add(at, soft, col, f, at)
		var last := [root, root]
		for i in shape.size() / 2:
			var t: float = shape[i * 2]
			var w: float = shape[i * 2 + 1] * size
			var p := at + out * size * t - nor * size * 0.16 * t * t + nor * w * 0.3
			var l := add(p - side * w, soft - side * 0.35, col, f, at)
			var r := add(p + side * w, soft + side * 0.35, col, f, at)
			if i == 0:
				idx.append_array([root, l, r])
			else:
				idx.append_array([last[0], l, last[1], last[1], l, r])
			last = [l, r]
		var tip := add(at + out * size - nor * size * 0.16, soft, col, f, at)
		idx.append_array([last[0], tip, last[1]])

	func berry(from: Vector3, at: Vector3, r: float, k: int, col: Color, flex: float) -> void:
		var axis := (at - from).normalized()
		var x := axis.cross(Vector3(0.31, 0.17, 0.93)).normalized()
		var z := x.cross(axis)
		var f := Vector2(2, flex)
		var first := v.size()
		for ring: float in [-0.45, 0.45]:
			for i in k:
				var o := x * cos(TAU * i / k) + z * sin(TAU * i / k)
				add(at + o * r * 0.92 + axis * ring * r, o + axis * ring, col, f, at)
		var a := add(at - axis * r * 1.25, -axis, col, f, at)
		var b := add(at + axis * r * 1.25, axis, col, f, at)
		for i in k:
			var j := (i + 1) % k
			idx.append_array([first + i, first + j, a, first + i, first + k + i, first + j, first + j, first + k + i, first + k + j, first + k + i, b, first + k + j])
