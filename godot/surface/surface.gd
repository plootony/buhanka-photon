extends Node3D
## Земля, дорога и озеро: геометрия, столкновения и отражения. Вид — в шейдерах рядом.

const ROOT := 200.0 ## Крупнейшая плитка земли, м; к дороге делится до LEAF
const LEAF := 25.0
const EDGE := 200.0 ## Дальше от дороги не уйти: там невидимые стены, а деревья уже только картинками, м
const WALL := 20.0 ## Длина куска стены, м
const GRID := 32 ## Клеток на сторону плитки
const LEAF_GRID := 16 ## У самых мелких: клетка 1,6 м, а карта высот — через 2 м
const TEXTURES := {grass = "sod", litter = "needles", moss = "forest_leaves_02", mud = "mud_forest", dirt = "stony_dirt_path", asphalt = "asphalt_02", patch = "worn_asphalt"}

const MIRRORS: Array[float] = [0.0, 0.5, 1.0] ## Ручка «В лужах и озере»: какая доля подробности зеркал, ноль — одно небо
var _ground := _material("ground")
var _road := _material("road")
var _water := _material("water")
var _road_mirror: Mirror ## В potato зеркал нет: в лужах и озере одно небо
var _lake_mirror: Mirror
var _near := 0 ## Ближайшая к камере точка дороги
var _pools := {} ## Точка дороги → где возле неё лужи: на полотне и в кюветах
var _tiles := {} ## Размер → сетка


func _ready() -> void:
	Pools.prepare()
	_build_ground()
	_build_edge()
	_build_road()
	_build_water()
	Land.live = true
	process_priority = 900 # после камеры, до зеркал
	if not Gfx.ultra:
		return
	_find_pools()
	_road_mirror = Mirror.new(0.8, 180.0, [_road, _ground] as Array[ShaderMaterial])
	_lake_mirror = Mirror.new(0.5, 1200.0, [_water] as Array[ShaderMaterial], true)
	_lake_mirror.every = 2
	_road_mirror.margin = 8.0 # лужи ровные, запас мал — отражение подробнее
	add_child(_road_mirror)
	add_child(_lake_mirror)
	# Солнце на слое, которого зеркала не видят: свет для мира тот же, а тени второй и третий раз не рисуются
	for sun: DirectionalLight3D in get_parent().find_children("*", "DirectionalLight3D", true, false):
		sun.layers = Mirror.HIDDEN


func _exit_tree() -> void:
	Land.live = false


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if Mood.car:
		_road.set_shader_parameter(&"to_car", Projection(Mood.car_at().affine_inverse()))
		_road.set_shader_parameter(&"tail", 1.0 if (Mood.car as Bukhanka).tail_lit() else 0.0)
	if camera == null or _road_mirror == null:
		return
	# Зеркало дороги — касательная к полотну в 12 м перед камерой
	var look := camera.global_position - camera.global_basis.z * 12.0
	_near = Land.nearest(look, _near)
	# Плавно между точками дороги: от скачков плоскости отражения дёргались
	var on_road := _near * Land.road_step
	on_road += clampf((look - Land.road[_near]).dot(-Land.road_at(on_road).basis.z), -Land.road_step, Land.road_step)
	var t := Land.road_at(on_road)
	var p := t.origin
	_road_mirror.plane = Plane(t.basis.y, p + Vector3.UP * 0.02)
	# Нужно только лужам: нет их впереди в кадре — зеркало гаснет
	var share := MIRRORS[Prefs.value(&"water")]
	_road_mirror.share = share
	_lake_mirror.share = share
	var on := share > 0.0 and _pool_ahead(camera) and Vector2(p.x - look.x, p.z - look.z).length() < 45.0
	_road_mirror.strength = move_toward(_road_mirror.strength, float(on), delta * 3.0)
	# Озеро зеркалит, только когда вода рядом: вдали хватает неба
	var c := camera.global_position
	_lake_mirror.strength = 1.0 - smoothstep(45.0, 62.0, Land.shore_distance(c.x, c.z)) if share > 0.0 else 0.0


## Видна ли лужа ближе 100 м.
func _pool_ahead(camera: Camera3D) -> bool:
	for i in range(maxi(_near - 25, 0), mini(_near + 51, Land.road.size())):
		for at: Vector3 in _pools.get(i, []):
			var p := camera.to_local(at)
			if p.z < 6.0 and absf(p.x) < 6.0 - p.z * 1.6:
				return true
	return false


## Крупные лужи (pools.gd), грубо; мелким хватает неба.
func _find_pools() -> void:
	for i in Land.road.size():
		var s := i * Land.road_step
		if s > 1900.0 and s < 2150.0: # на голом перевале в лужах только небо
			continue
		var t := Land.road_at(s)
		var slope := absf(t.basis.z.y)
		var spots: Array[Vector3] = []
		for u: float in [-3.5, -2.5, -1.0, 0.0, 1.0, 2.5, 3.5]:
			if Pools.deep(u, s, slope) > 0.015:
				spots.append(t.origin)
				break
		for u: float in [-9.0, -7.5, 7.5, 9.0]:
			var p := t * Vector3(u, 0, 0)
			if Pools.level(p.x, p.z) > 0.70 and Land.normal(p.x, p.z).y > 0.985:
				spots.append(Vector3(p.x, Land.height(p.x, p.z), p.z))
		if spots:
			_pools[i] = spots


func _material(kind: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://surface/%s.gdshader" % kind)
	var r := Land.rect()
	mat.set_shader_parameter(&"height_map", Land.height_map)
	mat.set_shader_parameter(&"map_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	mat.set_shader_parameter(&"noise", preload("res://surface/tex/noise.png"))
	if kind == "water":
		mat.set_shader_parameter(&"waves", preload("res://surface/tex/waves.png"))
		return mat
	mat.set_shader_parameter(&"mask_map", Land.mask_map)
	if kind == "road":
		mat.set_shader_parameter(&"pools", Pools.LEVEL)
	else:
		mat.set_shader_parameter(&"lot_rect", Vector4(Land.LOT.position.x, Land.LOT.position.y, Land.LOT.size.x, Land.LOT.size.y))
	for k: String in TEXTURES:
		var paving := k in ["asphalt", "patch"]
		if kind != "road" and paving:
			continue
		if Gfx.ultra or not k in ["moss", "mud"]: # каких картинок в potato нет, см. land.gdshaderinc
			mat.set_shader_parameter(k + "_c", load("res://surface/tex/%s_c.png" % TEXTURES[k]))
		if Gfx.ultra or paving:
			mat.set_shader_parameter(k + "_n", load("res://surface/tex/%s_n.png" % TEXTURES[k]))
	return mat


func _build_ground() -> void:
	var r := Land.rect()
	for j in ceili(r.size.y / ROOT):
		for i in ceili(r.size.x / ROOT):
			_tile(r.position + Vector2(i, j) * ROOT, ROOT)
	# Столкновения: квадраты 200 × 200 м везде, куда пускают стены, шаг тот же, 2 м
	var body := Ground.new()
	body.collision_mask = 0
	var n := 101
	for j in ceili(r.size.y / 200.0): # карта на квадраты нацело не делится: неполный тоже нужен
		for i in ceili(r.size.x / 200.0):
			var from := Vector2i(i * 100, j * 100)
			if _to_road(Rect2(r.position + Vector2(from) * 2.0, Vector2(200, 200))) > EDGE + WALL * 2.0:
				continue
			var data := PackedFloat32Array()
			data.resize(n * n)
			for b in n:
				for a in n:
					data[b * n + a] = Land.height(Land.x0 + (from.x + a) * 2.0, Land.z0 + (from.y + b) * 2.0) / 2.0
			var shape := HeightMapShape3D.new()
			shape.map_width = n
			shape.map_depth = n
			shape.map_data = data
			var col := CollisionShape3D.new()
			col.shape = shape
			col.scale = Vector3.ONE * 2.0
			col.position = Vector3(Land.x0 + (from.x + 50) * 2.0, 0.0, Land.z0 + (from.y + 50) * 2.0)
			body.add_child(col)
	add_child(body)


## Невидимые стены в EDGE метрах от дороги, ступеньками по клеткам WALL. Колёса их не видят, кузов и люди упираются.
func _build_edge() -> void:
	var inside := {}
	var r := Land.rect().grow(-WALL)
	var n := int(EDGE / WALL)
	for i in range(0, Land.road.size(), int(WALL * 0.5 / Land.road_step)):
		var c := Vector2i(floori(Land.road[i].x / WALL), floori(Land.road[i].z / WALL))
		for b in range(-n, n + 1):
			for a in range(-n, n + 1):
				if a * a + b * b <= n * n and r.has_point(Vector2(c.x + a + 0.5, c.y + b + 0.5) * WALL):
					inside[c + Vector2i(a, b)] = true
	var walls := StaticBody3D.new()
	walls.collision_layer = Net.LAYER_BORDER
	walls.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 80.0, WALL + 1.0)
	for c: Vector2i in inside:
		for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if inside.has(c + side):
				continue
			var at := (Vector2(c) + Vector2(0.5, 0.5) + Vector2(side) * 0.5) * WALL
			var id := walls.create_shape_owner(walls)
			walls.shape_owner_add_shape(id, box)
			walls.shape_owner_set_transform(id, Transform3D(Basis() if side.y == 0 else Basis(Vector3.UP, PI / 2), Vector3(at.x, Land.height(at.x, at.y) + 20.0, at.y)))
	add_child(walls)


## Плитка неподвижна, подробность зависит от расстояния до дороги: на ходу ничего не меняется и не прыгает.
func _tile(at: Vector2, size: float) -> void:
	if size > LEAF and _to_road(Rect2(at, Vector2(size, size))) < size * 0.55:
		for k in 4:
			_tile(at + Vector2(k % 2, k >> 1) * size * 0.5, size * 0.5)
		return
	if not size in _tiles:
		_tiles[size] = _grid(size, GRID if size > LEAF else LEAF_GRID)
	var low := INF
	var high := -INF
	for b in 9:
		for a in 9:
			var h := Land.height(at.x + a * size / 8.0, at.y + b * size / 8.0)
			low = minf(low, h)
			high = maxf(high, h)
	var tile := MeshInstance3D.new()
	tile.mesh = _tiles[size]
	tile.material_override = _ground
	tile.position = Vector3(at.x, 0.0, at.y)
	tile.custom_aabb = AABB(Vector3(0, low - 4.0, 0), Vector3(size, high - low + 6.0, size))
	tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tile)


func _to_road(r: Rect2) -> float:
	var best := INF
	for i in range(0, Land.road.size(), 5):
		var p := Vector2(Land.road[i].x, Land.road[i].z)
		best = minf(best, p.distance_squared_to(p.clamp(r.position, r.end)))
	return sqrt(best)


## Ровная сетка с юбкой по краю (UV2.x — на сколько метров опустить).
func _grid(size: float, cells: int) -> ArrayMesh:
	var n := cells + 3
	var verts := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var index := PackedInt32Array()
	for j in n:
		for i in n:
			var a := clampi(i - 1, 0, cells)
			var b := clampi(j - 1, 0, cells)
			verts.append(Vector3(a, 0, b) * size / cells)
			uv2.append(Vector2(0.0 if a == i - 1 and b == j - 1 else 0.3 + size * 0.015, 0.0))
			if i < n - 1 and j < n - 1:
				var v := j * n + i
				index.append_array([v, v + 1, v + n, v + 1, v + n + 1, v + n])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Лента дороги: UV.x — метры поперёк от оси (плюс — вправо), UV.y — метры вдоль. Крайние точки уходят под землю.
func _build_road() -> void:
	var w := Land.ROAD_HALF
	var out := w + Land.SHOULDER
	var half: Array[Vector2] = [Vector2(0, 0.04), Vector2(1.75, 0.025), Vector2(w, 0.0), Vector2(4.4, -0.03), Vector2(out, -0.075), Vector2(5.35, -0.14), Vector2(5.75, -0.25), Vector2(6.3, -0.42)]
	var line: Array[Vector2] = []
	for i in range(half.size() - 1, 0, -1):
		line.append(Vector2(-half[i].x, half[i].y))
	line.append_array(half)
	var n := line.size() + 2
	var body := Road.new()
	body.collision_mask = 0
	var from := 0
	while from < Land.road.size() - 1:
		var to := mini(from + 50, Land.road.size() - 1)
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(from, to + 1):
			var t := Land.road_at(i * Land.road_step)
			for k in n:
				var p := line[clampi(k - 1, 0, n - 3)]
				var v := t * Vector3(p.x, p.y, 0.0)
				var slope := 0.2 * signf(p.x) * smoothstep(4.0, 6.3, absf(p.x))
				if k == 0 or k == n - 1: # ниже земли
					p.x += 0.9 * signf(p.x)
					v = t * Vector3(p.x, 0.0, 0.0)
					v.y = Land.height(v.x, v.z) - 0.25
				# Нормаль — от профиля дороги, а не от стыков кусков
				tool.set_uv(Vector2(p.x, i * Land.road_step))
				tool.set_normal((t.basis * Vector3(slope, 1.0, 0.0)).normalized())
				tool.set_tangent(Plane(t.basis.x, 1.0))
				tool.add_vertex(v)
		for i in to - from:
			for k in n - 1:
				var a := i * n + k
				for v: int in [a, a + n, a + 1, a + 1, a + n, a + n + 1]:
					tool.add_index(v)
		var part := MeshInstance3D.new()
		part.mesh = tool.commit()
		part.material_override = _road
		part.layers = Mirror.HIDDEN
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
		var col := CollisionShape3D.new()
		col.shape = part.mesh.create_trimesh_shape()
		body.add_child(col)
		from = to
	add_child(body)


func _build_water() -> void:
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200, 4400)
	plane.subdivide_depth = 20
	plane.subdivide_width = 6
	water.mesh = plane
	water.material_override = _water
	water.layers = Mirror.HIDDEN
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(400, Land.WATER, -1600)
	add_child(water)


class Ground extends StaticBody3D:
	## Сцепление и сопротивление качению для колёс (uaz_body.gd).
	func get_surface(_p: Vector3) -> Vector2:
		return Vector2(0.62, 0.05)


class Road extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return Vector2(0.85, 0.014)
