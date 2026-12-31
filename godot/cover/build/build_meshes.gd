extends SceneTree
## Сборка травы, кустов, камыша, листьев в cover/models. Нужна видеокарта (не --headless):
##   godot --path godot -s res://cover/build/build_meshes.gd

const OUT := "res://cover/models/"

var rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_tufts()
	_litter()
	for i in 6:
		_bush(i)
	for i in 2:
		_reed(i)
	for i in 2:
		_sedge(i)
	quit()


class Geo:
	## Накопитель вершин. rank — доля «важности»: чем больше, тем раньше деталь пропадает вдали.
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var idx := PackedInt32Array()

	func add(p: Vector3, nor: Vector3, col: Color, a: Vector2, b := Vector2.ZERO, side := Vector3.RIGHT, anchor := Vector3.ZERO) -> int:
		v.append(p)
		n.append(nor)
		t.append_array([side.x, side.y, side.z, 1.0])
		c.append(col)
		uv.append(a)
		uv2.append(b)
		c0.append_array([anchor.x, anchor.y, anchor.z])
		return v.size() - 1

	func tri(a: int, b: int, d: int) -> void:
		idx.append(a)
		idx.append(b)
		idx.append(d)

	func mesh(plant: bool) -> ArrayMesh:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_INDEX] = idx
		var flags := 0
		if plant:
			arr[Mesh.ARRAY_CUSTOM0] = c0
			flags = Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		else:
			arr[Mesh.ARRAY_TANGENT] = t
			arr[Mesh.ARRAY_TEX_UV2] = uv2
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		return m


func _save(m: Resource, name: String) -> void:
	var err := ResourceSaver.save(m, OUT + name + ".res", ResourceSaver.FLAG_COMPRESS)
	if m is ArrayMesh:
		print(name, "  треугольников ", (m as ArrayMesh).surface_get_array_index_len(0) / 3, "  ", error_string(err))


## Пучки травы: 3 подробности, младшие — подмножество старших. Высота 1, растягивает шейдер.
## Вершина — середина травинки, UV.x — полуширина со знаком, UV.y — высота 0..1, UV2 — корень, цвет: r — номер, g — оттенок, b — гибкость, a — 1 у колоса.
func _tufts() -> void:
	const BLADES := 30
	const STALKS := 4
	var counts: Array[int] = [BLADES, 12, 5]
	var stalks: Array[int] = [STALKS, 3, 1]
	var segs: Array[int] = [3, 2, 1]
	for lod in 3:
		var g := Geo.new()
		for b in counts[lod]:
			rng.seed = 100 + b
			var rank := (b + 0.5) / BLADES
			var ang := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 0.21
			var root := Vector3(cos(ang) * r, 0, sin(ang) * r)
			var dir := (Vector3(cos(ang), 0, sin(ang)) + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)) * 0.9).normalized()
			_blade(g, root, dir, rng.randf_range(0.35, 1.0), 0.12 + 1.35 * pow(rng.randf(), 1.3), rng.randf_range(0.0028, 0.0052), segs[lod], Color(rank, rng.randf(), rng.randf(), 0.0))
		for b in stalks[lod]:
			rng.seed = 900 + b
			var ang := rng.randf() * TAU
			var root := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.02, 0.15)
			var dir := Vector3(cos(ang + 0.5), 0, sin(ang + 0.5))
			_stalk(g, root, dir, rng.randf_range(1.25, 1.75), rng.randf_range(0.08, 0.3), lod, Color((b + 0.5) / STALKS, rng.randf(), rng.randf(), 1.0))
		_save(g.mesh(false), "tuft_%d" % lod)


func _along(root: Vector3, dir: Vector3, h: float, bend: float, t: float) -> Vector3:
	return root + (dir * bend * t * t + Vector3.UP * (t - 0.42 * bend * t * t)) * h


func _blade(g: Geo, root: Vector3, dir: Vector3, h: float, bend: float, w: float, segs: int, col: Color) -> void:
	var side := dir.cross(Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.9, 0.9)).normalized()
	var last := -1
	for s in segs + 1:
		var t := float(s) / segs
		var p := _along(root, dir, h, bend, t)
		var tan := (_along(root, dir, h, bend, t + 0.02) - _along(root, dir, h, bend, t - 0.02)).normalized()
		var nor := side.cross(tan).normalized()
		var at := Vector2(root.x, root.z)
		var hw := w * (1.0 - pow(t, 2.2)) * (0.75 + 0.6 * t)
		if s == segs:
			var tip := g.add(p, nor, col, Vector2(0, h), at, side)
			g.tri(last, last + 1, tip)
			break
		var a := g.add(p, nor, col, Vector2(-hw, t * h), at, side)
		g.add(p, nor, col, Vector2(hw, t * h), at, side)
		if last >= 0:
			g.tri(last, last + 1, a)
			g.tri(last + 1, a + 1, a)
		last = a


## Сухой стебель с метёлкой: тонкая нить и несколько пушистых веточек сверху.
func _stalk(g: Geo, root: Vector3, dir: Vector3, h: float, bend: float, lod: int, col: Color) -> void:
	_blade(g, root, dir, h, bend, 0.0022, [3, 2, 1][lod], col)
	var at := Vector2(root.x, root.z)
	var twigs: int = [13, 5, 1][lod]
	for i in twigs:
		var t := lerpf(0.7, 0.99, (i + 0.5) / twigs) if twigs > 1 else 0.78
		var p := _along(root, dir, h, bend, t)
		var a := i * 2.4
		var out := (Vector3(cos(a), 0, sin(a)) * 0.35 + Vector3.UP + dir * bend * 0.8).normalized()
		var side := out.cross(Vector3(sin(a), 0.1, cos(a))).normalized()
		var len := lerpf(0.105, 0.05, (t - 0.7) / 0.3) * h if twigs > 1 else 0.3 * h
		var w := (0.0024 if lod == 0 else 0.0042) if twigs > 1 else 0.012
		var nor := side.cross(out).normalized()
		var v0 := g.add(p, nor, col, Vector2(0, t * h), at, side)
		var v1 := g.add(p + out * len * 0.5, nor, col, Vector2(-w, t * h + len * 0.5), at, side)
		var v2 := g.add(p + out * len * 0.5, nor, col, Vector2(w, t * h + len * 0.5), at, side)
		var v3 := g.add(p + out * len, nor, col, Vector2(0, t * h + len), at, side)
		g.tri(v0, v1, v2)
		g.tri(v1, v3, v2)


## Опавший лист: выгнутая сетка 4 × 2, картинка из атласа (клетку выбирает шейдер).
func _litter() -> void:
	for lod in 2:
		var g := Geo.new()
		var nx: int = [5, 2][lod]
		var ny: int = [2, 1][lod]
		for y in ny + 1:
			for x in nx + 1:
				var u := float(x) / nx
				var w := float(y) / ny
				g.add(Vector3(u - 0.5, 0, (w - 0.5) * 0.5), Vector3.UP, Color.WHITE, Vector2(u, w))
		for y in ny:
			for x in nx:
				var a := y * (nx + 1) + x
				g.tri(a, a + 1, a + nx + 1)
				g.tri(a + 1, a + nx + 2, a + nx + 1)
		_save(g.mesh(false), "leaf_%d" % lod)


## Трубка между точками, k граней.
func _tube(g: Geo, pts: PackedVector3Array, r0: float, r1: float, k: int, col: Color, flex: Vector2) -> void:
	var last := -1
	for i in pts.size():
		var u := float(i) / (pts.size() - 1)
		var tan := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var a := tan.cross(Vector3(0.3, 0.1, 1)).normalized()
		var b := tan.cross(a)
		var first := g.v.size()
		for j in k:
			var o := a * cos(TAU * j / k) + b * sin(TAU * j / k)
			g.add(pts[i] + o * lerpf(r0, r1, u), o, col, Vector2(0.0, lerpf(flex.x, flex.y, u)), Vector2.ZERO, Vector3.RIGHT, pts[i])
		if last >= 0:
			for j in k:
				var j1 := (j + 1) % k
				g.tri(last + j, first + j, last + j1)
				g.tri(last + j1, first + j, first + j1)
		last = first


## Лист: два треугольника, сложенных по жилке.
func _leaf(g: Geo, at: Vector3, out: Vector3, up: Vector3, size: float, puff: Vector3, col: Color, flex: float) -> void:
	var side := out.cross(up).normalized()
	var nor := side.cross(out).normalized()
	var soft := (nor * (1.0 if nor.dot(puff) > 0.0 else -1.0) * 0.6 + puff).normalized()
	var w := size * 0.34
	var a := g.add(at, soft, col, Vector2(1, flex), Vector2.ZERO, Vector3.RIGHT, at)
	var b := g.add(at + out * size * 0.45 + side * w + nor * w * 0.35, (soft + side * 0.35).normalized(), col, Vector2(1, flex), Vector2.ZERO, Vector3.RIGHT, at)
	var c := g.add(at + out * size * 0.45 - side * w + nor * w * 0.35, (soft - side * 0.35).normalized(), col, Vector2(1, flex), Vector2.ZERO, Vector3.RIGHT, at)
	var d := g.add(at + out * size - nor * size * 0.12, soft, col, Vector2(1, flex), Vector2.ZERO, Vector3.RIGHT, at)
	g.tri(a, b, d)
	g.tri(a, d, c)


## Куст. Ветки и листья; цвет: r — затенение внутри, g — оттенок листа, a — номер (важность); CUSTOM0 — точка крепления; UV: лист/дерево, гибкость.
## 0 — густой рыжий, 1 — широкий бурый, 2 — высокий редкий, 3 — почти голые прутья, 4 — низкая поросль, 5 — сплошной, для переднего плана.
func _bush(kind: int) -> void:
	var high: float = [1.75, 1.35, 2.4, 1.9, 0.85, 1.7][kind]
	var wide: float = [1.15, 1.35, 1.05, 0.85, 0.8, 1.3][kind]
	var stems: int = [17, 18, 13, 13, 14, 30][kind]
	var bare: float = [0.18, 0.28, 0.4, 0.88, 0.35, 0.05][kind]
	var size: float = [0.052, 0.046, 0.054, 0.044, 0.042, 0.043][kind]
	var twigs: Array = [] # [точки, r0, r1, грани, номер, гибкость]
	var leaves: Array = [] # [где, куда, размер, номер, гибкость]
	rng.seed = 4000 + kind
	for s in stems:
		var ang := TAU * (s + rng.randf_range(-0.35, 0.35)) / stems * 2.4
		var lean := sqrt((s + 0.5) / stems)
		var top := Vector3(cos(ang) * lean * wide, high * rng.randf_range(0.6, 1.0) * (1.0 - 0.62 * lean * lean), sin(ang) * lean * wide)
		var root := Vector3(cos(ang), 0, sin(ang)) * 0.14 * lean - Vector3(0, 0.12, 0)
		var stem := _crooked(root, top, 7, 0.05)
		twigs.append([stem, 0.014 * high / 1.7, 0.004, 5, 0.0 if s % 3 == 0 else 0.04 if s % 3 == 1 else 0.2, Vector2(0.0, 0.8)])
		var sub := int(7 * high / 1.7) + 2
		for b in sub:
			var u := lerpf(0.10, 0.98, (b + rng.randf()) / sub)
			var from := _on(stem, u)
			var dir := (Vector3(rng.randf_range(-1, 1), rng.randf_range(0.0, 1.1), rng.randf_range(-1, 1)) + Vector3(from.x, 0, from.z) * 0.7).normalized()
			var long := lerpf(0.62, 0.24, u) * rng.randf_range(0.7, 1.15) * (0.7 + 0.3 * wide)
			var br := _crooked(from, from + dir * long, 5, 0.05)
			twigs.append([br, 0.0045, 0.0018, 3, rng.randf_range(0.05, 0.6), Vector2(0.75 * u, 0.55 + 0.6 * u)])
			for k in 6:
				var w := lerpf(0.15, 1.0, (k + rng.randf()) / 6.0)
				var f2 := _on(br, w)
				var d2 := (dir + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)) * 1.1).normalized()
				var l2 := rng.randf_range(0.09, 0.24)
				var tw := _crooked(f2, f2 + d2 * l2, 3, 0.015)
				twigs.append([tw, 0.0018, 0.0009, 3, rng.randf_range(0.3, 1.0), Vector2(0.6, 1.1)])
				for q in 12:
					if rng.randf() < bare:
						continue
					var p := _on(tw, (q + 1) / 12.0)
					var o := (d2 * 0.5 + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.9, 0.6), rng.randf_range(-1, 1))).normalized()
					leaves.append([p, o, size * rng.randf_range(0.65, 1.2), rng.randf(), 1.0 + 0.3 * u])
	var mid := Vector3(0, high * 0.45, 0)
	for lod in 3:
		var part: float = [1.0, 0.28, 0.075][lod]
		var g := Geo.new()
		for t: Array in twigs:
			if t[4] > ([1.0, 0.75, 0.4] if kind == 3 else [1.0, 0.35, 0.1])[lod]:
				continue
			var pts: PackedVector3Array = t[0]
			if lod > 0:
				pts = PackedVector3Array([pts[0], pts[pts.size() / 2], pts[-1]])
			_tube(g, pts, t[1], t[2], t[3] if lod == 0 else 3, Color(_shade(pts[pts.size() / 2], mid, high, wide), 0.5, 0.0, t[4]), t[5])
		for l: Array in leaves:
			if l[3] > part:
				continue
			rng.seed = int(l[3] * 1e6)
			var p: Vector3 = l[0]
			var puff := ((p - mid) / Vector3(wide, high * 0.6, wide) + Vector3(0, 0.35, 0)).normalized()
			_leaf(g, p, l[1], Vector3(rng.randf_range(-0.5, 0.5), 1, rng.randf_range(-0.5, 0.5)), l[2], puff, Color(_shade(p, mid, high, wide), rng.randf(), 0.0, l[3]), l[4])
		_save(g.mesh(true), "bush_%d_%d" % [kind, lod])


## Темнее в глубине и у земли.
func _shade(p: Vector3, mid: Vector3, high: float, wide: float) -> float:
	var d := ((p - mid) / Vector3(wide, high * 0.55, wide)).length()
	return clampf(0.22 + 0.78 * smoothstep(0.2, 1.05, d), 0.0, 1.0) * lerpf(0.55, 1.0, smoothstep(0.0, 0.5, p.y / high))


func _crooked(a: Vector3, b: Vector3, n: int, off: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var arc := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1), rng.randf_range(-1, 1)) * off * 2.0
	for i in n:
		var u := float(i) / (n - 1)
		var p := a.lerp(b, u) + arc * sin(PI * u)
		if i > 0 and i < n - 1:
			p += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * off * 0.5
		out.append(p)
	return out


func _on(pts: PackedVector3Array, u: float) -> Vector3:
	var x := clampf(u, 0.0, 0.999) * (pts.size() - 1)
	return pts[int(x)].lerp(pts[int(x) + 1], x - int(x))


## Лента-лист камыша или осоки: UV.x = 1 — лист, 2 — метёлка.
func _strap(g: Geo, root: Vector3, dir: Vector3, h: float, bend: float, w: float, segs: int, rank: float, tint: float, high: float) -> void:
	var side := dir.cross(Vector3.UP).rotated(Vector3.UP, rng.randf_range(-0.8, 0.8)).normalized()
	var last := -1
	for s in segs + 1:
		var t := float(s) / segs
		var p := _along(root, dir, h, bend, t)
		var hw := w * (1.0 - pow(t, 2.5)) + 0.0004
		var col := Color(lerpf(0.35, 1.0, clampf(p.y / high * 1.6, 0.0, 1.0)), tint, 0.0, rank)
		var nor := (side.cross(Vector3.UP) * 0.5 + Vector3.UP * 0.6).normalized()
		var f := pow(p.y / high, 1.5)
		var a := g.add(p - side * hw, nor, col, Vector2(1, f), Vector2.ZERO, Vector3.RIGHT, p)
		g.add(p + side * hw, nor, col, Vector2(1, f), Vector2.ZERO, Vector3.RIGHT, p)
		if last >= 0:
			g.tri(last, last + 1, a)
			g.tri(last + 1, a + 1, a)
		last = a


## Куртина тростника 1,5–2,2 м с метёлками.
func _reed(kind: int) -> void:
	for lod in 3:
		var g := Geo.new()
		var n: int = 34
		for i in n:
			rng.seed = 7000 + kind * 100 + i
			var rank := (i + 0.5) / n
			if rank > [1.0, 0.5, 0.25][lod]:
				continue
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 0.6
			var root := Vector3(cos(a) * r, -0.5, sin(a) * r)
			var h := rng.randf_range(1.5, 2.3) + (0.25 if kind else 0.0)
			var dir := Vector3(cos(a + rng.randf_range(-1, 1)), 0, sin(a + rng.randf_range(-1, 1))).normalized()
			var bend := rng.randf_range(0.03, 0.22)
			var tint := rng.randf()
			_strap(g, root, dir, h, bend, 0.0055, [5, 3, 2][lod], rank, tint, 2.0)
			for k: int in [5, 3, 1][lod]:
				var u := lerpf(0.3, 0.8, (k + rng.randf()) / [5, 3, 1][lod])
				var b := rng.randf() * TAU
				_strap(g, _along(root, dir, h, bend, u), Vector3(cos(b), 0, sin(b)), rng.randf_range(0.35, 0.6), rng.randf_range(0.6, 1.3), 0.009, [4, 2, 1][lod], rank, tint, 2.0)
			# Метёлка: пучок наклонённых перьев
			var top := _along(root, dir, h, bend, 0.93)
			for k: int in [30, 9, 3][lod]:
				var b := k * 2.4
				var out := (Vector3(cos(b), 0, sin(b)) * 0.34 + dir * 0.4 + Vector3.UP).normalized()
				var from: Vector3 = top + (dir * bend * 0.8 + Vector3.UP).normalized() * 0.2 * (k + 0.5) / [30, 9, 3][lod]
				var s := out.cross(Vector3(sin(b), 0.2, cos(b))).normalized()
				var l := rng.randf_range(0.08, 0.13)
				var w: float = [0.0035, 0.009, 0.022][lod]
				var col := Color(1.0, tint, 0.0, rank)
				var v0 := g.add(from, Vector3.UP, col, Vector2(2, 1), Vector2.ZERO, Vector3.RIGHT, from)
				var v1 := g.add(from + out * l * 0.5 - s * w, Vector3.UP, col, Vector2(2, 1), Vector2.ZERO, Vector3.RIGHT, from + out * l * 0.5)
				var v2 := g.add(from + out * l * 0.5 + s * w, Vector3.UP, col, Vector2(2, 1), Vector2.ZERO, Vector3.RIGHT, from + out * l * 0.5)
				var v3 := g.add(from + out * l, Vector3.UP, col, Vector2(2, 1), Vector2.ZERO, Vector3.RIGHT, from + out * l)
				g.tri(v0, v1, v2)
				g.tri(v1, v3, v2)
		_save(g.mesh(true), "reed_%d_%d" % [kind, lod])


## Кочка осоки: дуги узких листьев 0,5–0,9 м.
func _sedge(kind: int) -> void:
	for lod in 3:
		var g := Geo.new()
		var n := 90
		for i in n:
			rng.seed = 8000 + kind * 200 + i
			var rank := (i + 0.5) / n
			if rank > [1.0, 0.4, 0.15][lod]:
				continue
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 0.16
			_strap(g, Vector3(cos(a) * r, -0.12, sin(a) * r), Vector3(cos(a + 0.3), 0, sin(a + 0.3)), rng.randf_range(0.6, 1.05), rng.randf_range(0.35, 1.15), 0.0042, [5, 3, 2][lod], rank, rng.randf(), 0.8)
		_save(g.mesh(true), "sedge_%d_%d" % [kind, lod])
