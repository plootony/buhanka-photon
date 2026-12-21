class_name ProvingGround
extends StaticBody3D
## Полигон 200×200 м. Рельеф задан формулой height(), из неё строятся и меш, и коллизия.
## Старт в (0, 85), машина смотрит в -Z. Полосы идут вдоль Z.

const CELL := 0.5
const N := 401
const HALF := (N - 1) * CELL * 0.5

const LANE_TWIST := -64.0
const LANE_BUMPS := -32.0
const LANE_STEPS := -16.0
const LANE_ROAD := 0.0
const LANE_SLALOM := 14.0
const LANE_HILLS := 32.0
const LANE_WET := 62.0

## Поверхности: x = сцепление, y = сопротивление качению (доля веса)
const ROAD := Vector2(0.95, 0.02)
const DIRT := Vector2(0.88, 0.026)
const GRASS := Vector2(0.82, 0.04)
const MUD := Vector2(0.58, 0.03) ## Мокрая глина на дне котлована; сама грязь — в MudField

var _noise := FastNoiseLite.new()
var _pits := [Vector2(-1.2, -6), Vector2(1.1, -10), Vector2(-0.9, -15), Vector2(1.2, -17),
	Vector2(0.0, -23), Vector2(-1.4, -28), Vector2(1.3, -30), Vector2(-0.6, -36), Vector2(1.0, -41)]


func _ready() -> void:
	_noise.seed = 452
	_noise.frequency = 0.02
	_noise.fractal_octaves = 3
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for j in N:
		for i in N:
			heights[j * N + i] = height(i * CELL - HALF, j * CELL - HALF)
	_build_collision(heights)
	_build_mesh(heights)
	_build_blocks()
	_build_signs()
	_build_border()


func height(x: float, z: float) -> float:
	var edge := maxf(absf(x), absf(z))
	var h := _noise.get_noise_2d(x, z) * 9.0 * smoothstep(91.0, 100.0, edge) + 5.0 * smoothstep(91.0, 100.0, edge)
	h += _noise.get_noise_2d(x * 6.0, z * 6.0) * 0.06 * smoothstep(5.0, 9.0, absf(x))

	# Диагональное вывешивание: горбы слева и справа в противофазе, к концу выше
	var m := _lane(x, LANE_TWIST, 4.0, 7.0) * _span(z, -50.0, 50.0, 4.0)
	if m > 0.0:
		var amp := lerpf(0.07, 0.24, inverse_lerp(50.0, -50.0, z))
		h += m * amp * sin(TAU * z / 5.0) * clampf((x - LANE_TWIST) / 0.5, -1.0, 1.0)

	# Гребёнка, затем ямы
	m = _lane(x, LANE_BUMPS, 4.0, 6.0)
	if m > 0.0:
		h += m * _span(z, 10.0, 50.0, 3.0) * 0.05 * sin(TAU * z / 2.0)
		for p: Vector2 in _pits:
			var d := Vector2(x - LANE_BUMPS, z).distance_to(p)
			h -= 0.28 * smoothstep(1.6, 0.3, d)

	# Трамплин
	if absf(x - LANE_STEPS) < 3.0 and z < -15.0 and z > -24.0:
		h += 1.1 * (-15.0 - z) / 9.0

	# Горки 15°, 25°, 35°
	m = _lane(x, LANE_HILLS, 5.0, 8.0)
	if m > 0.0:
		h += m * (_hill(z, 35.0, 3.0, 15.0) + _hill(z, -5.0, 4.0, 25.0) + _hill(z, -50.0, 4.0, 35.0))

	# Котлован под грязь: слева мельче, справа глубже
	m = _lane(x, LANE_WET, 6.0, 9.0) * _span(z, 10.0, 60.0, 8.0)
	h -= m * lerpf(0.36, 0.72, smoothstep(58.5, 65.0, x))

	# Косогор 20°
	m = _span(z, -70.0, -8.0, 10.0)
	if m > 0.0 and x > 54.0:
		var across := clampf(x - 57.0, 0.0, 10.0) * tan(deg_to_rad(20.0))
		h += m * across * (1.0 - smoothstep(70.0, 84.0, x))
	return h


func get_surface(p: Vector3) -> Vector2:
	if absf(p.x - LANE_WET) < 9.0 and p.z > 10.0 and p.z < 60.0 and p.y < -0.05:
		return MUD
	if absf(p.x) < 4.0 and absf(p.z) < 92.0:
		return ROAD
	for lane: float in [LANE_TWIST, LANE_BUMPS, LANE_STEPS, LANE_SLALOM, LANE_HILLS, LANE_WET]:
		if absf(p.x - lane) < 5.0 and absf(p.z) < 75.0:
			return DIRT
	if absf(absf(p.z) - 78.0) < 5.0 and absf(p.x) < 70.0:
		return DIRT
	return GRASS


static func _lane(x: float, center: float, inner: float, outer: float) -> float:
	return 1.0 - smoothstep(inner, outer, absf(x - center))


static func _span(z: float, from: float, to: float, ramp: float) -> float:
	return smoothstep(from, from + ramp, z) * (1.0 - smoothstep(to - ramp, to, z))


## Горка с ровным склоном, площадкой 6 м и скруглёнными переломами.
static func _hill(z: float, center: float, top: float, degrees: float) -> float:
	var slope := tan(deg_to_rad(degrees))
	var y := top - (absf(z - center) - 3.0) * slope
	return _smin(_smax(y, 0.0, 0.5), top, 0.5)


static func _smin(a: float, b: float, k: float) -> float:
	var t := maxf(k - absf(a - b), 0.0) / k
	return minf(a, b) - t * t * k * 0.25


static func _smax(a: float, b: float, k: float) -> float:
	return -_smin(-a, -b, k)


func _build_collision(heights: PackedFloat32Array) -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = N
	shape.map_depth = N
	# Шаг сетки у HeightMapShape3D всегда 1 м, поэтому форму равномерно сжимаем в CELL раз.
	var data := heights.duplicate()
	for i in data.size():
		data[i] /= CELL
	shape.map_data = data
	var node := CollisionShape3D.new()
	node.shape = shape
	node.scale = Vector3.ONE * CELL
	add_child(node)


func _build_mesh(heights: PackedFloat32Array) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	verts.resize(N * N)
	normals.resize(N * N)
	colors.resize(N * N)
	for j in N:
		for i in N:
			var k := j * N + i
			var v := Vector3(i * CELL - HALF, heights[k], j * CELL - HALF)
			verts[k] = v
			var dx := heights[j * N + mini(i + 1, N - 1)] - heights[j * N + maxi(i - 1, 0)]
			var dz := heights[mini(j + 1, N - 1) * N + i] - heights[maxi(j - 1, 0) * N + i]
			normals[k] = Vector3(-dx, 2.0 * CELL, -dz).normalized()
			# Каналы: R дорога, G грунт, B грязь; чёрный = трава
			match get_surface(v):
				ROAD: colors[k] = Color(1, 0, 0)
				DIRT: colors[k] = Color(0, 1, 0)
				MUD: colors[k] = Color(0, 0, 1)
				_: colors[k] = Color(0, 0, 0)
	index.resize((N - 1) * (N - 1) * 6)
	var w := 0
	for j in N - 1:
		for i in N - 1:
			var k := j * N + i
			for o in [k, k + 1, k + N, k + 1, k + N + 1, k + N]:
				index[w] = o
				w += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/ground.gdshader")
	if Gfx.ultra:
		mat.set_shader_parameter("gain", 0.95)
	mesh.surface_set_material(0, mat)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child(node)


func _build_blocks() -> void:
	# Брёвна и ступеньки поперёк полосы
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.25, 0.16)
	for k in 5:
		var r: float = [0.08, 0.1, 0.12, 0.15, 0.18][k]
		var mesh := CylinderMesh.new()
		mesh.top_radius = r
		mesh.bottom_radius = r
		mesh.height = 6.0
		var shape := CylinderShape3D.new()
		shape.radius = r
		shape.height = 6.0
		var at := Vector3(LANE_STEPS, r * 0.15, 52.0 - k * 6.0)
		_add_block(mesh, shape, wood, Transform3D(Basis(Vector3.BACK, PI / 2.0), at))
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color(0.55, 0.54, 0.5)
	for k in 3:
		var size := Vector3(6.0, 0.1 + 0.06 * k, 3.0)
		var mesh := BoxMesh.new()
		mesh.size = size
		var shape := BoxShape3D.new()
		shape.size = size
		_add_block(mesh, shape, concrete, Transform3D(Basis(), Vector3(LANE_STEPS, size.y * 0.5, 17.0 - k * 8.0)))


## Где стоят бочки змейки. Сами бочки сетевые, их создаёт game.gd.
func barrel_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for k in 10:
		var z := 55.0 - k * 12.0
		out.append(Vector3(LANE_SLALOM, height(LANE_SLALOM, z) + 0.5, z))
	return out


func _add_block(mesh: Mesh, shape: Shape3D, mat: Material, at: Transform3D) -> void:
	var body := StaticBody3D.new()
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.material_override = mat
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(view)
	body.add_child(col)
	body.transform = at
	add_child(body)


## Невидимые стены по краю, чтобы не упасть с карты. Колёса их не «видят», кузов и люди упираются.
func _build_border() -> void:
	var walls := StaticBody3D.new()
	walls.collision_layer = Net.LAYER_BORDER
	for side in 4:
		var box := BoxShape3D.new()
		box.size = Vector3(HALF * 2.0, 40.0, 1.0)
		var col := CollisionShape3D.new()
		col.shape = box
		var turn := Basis(Vector3.UP, side * PI / 2.0)
		col.transform = Transform3D(turn, turn * Vector3(0.0, 10.0, HALF - 1.0))
		walls.add_child(col)
	add_child(walls)


func _build_signs() -> void:
	for s in [[LANE_TWIST, 60, "ВЫВЕШИВАНИЕ"], [LANE_BUMPS, 60, "ГРЕБЁНКА И ЯМЫ"],
			[LANE_STEPS, 60, "БРЁВНА, СТУПЕНИ,\nТРАМПЛИН"], [LANE_SLALOM, 63, "ЗМЕЙКА"],
			[LANE_HILLS, 60, "ГОРКИ"], [LANE_HILLS, 50, "15°"], [LANE_HILLS, 9, "25°"],
			[LANE_HILLS, -39, "35°"], [LANE_WET - 4.0, 64, "МЕЛКО"], [LANE_WET + 4.0, 64, "ГЛУБОКО"], [LANE_WET, 2, "КОСОГОР 20°"]]:
		var label := Label3D.new()
		label.text = s[2]
		label.font_size = 96
		label.outline_size = 20
		label.pixel_size = 0.01
		label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		label.position = Vector3(s[0], height(s[0], s[1]) + 4.0, s[1])
		add_child(label)
