class_name ForestView
extends Node3D
## Всё, что в лесу видно, кроме неба: меш земли кусками, растения пачками. На физику не влияет.
## Числа, которыми отличаются potato и ultra, собраны в SEE.

## Докуда что видно, м. ground — подробная земля. Деревья: до near подробная модель, до thin простая, до model самая простая,
## до tree картинка. Кусты, пни, камни: до low подробная модель, до small простая. grass — трава, tuft — шаг пучков.
## shadow — докуда видны тени деревьев, shadow_low — докуда бросает тень мелочь. Смена идёт на полосе от x до y: сначала проявляется новое, потом тает старое.
const SEE := {
	false: {ground = 55.0, near = Vector2(10, 12), thin = Vector2(21, 24), model = Vector2(31, 34), tree = Vector2(230, 260),
		low = Vector2(-2, -1), small = Vector2(42, 45), grass = 24.0, tuft = 0.68, shadow = 0.0, shadow_low = 0.0},
	true: {ground = 80.0, near = Vector2(20, 22), thin = Vector2(35, 38), model = Vector2(56, 59), tree = Vector2(230, 260),
		low = Vector2(12, 15), small = Vector2(66, 70), grass = 43.0, tuft = 0.64, shadow = 180.0, shadow_low = 55.0},
}
const CROWN := 2.5 ## Радиус кроны с запасом: дерево за краем кадра, а ветка ещё в кадре
const TURN := 0.25 ## Запас на поворот, радиан: повернулись дальше — перебираем заново
const STEP := 1.5 ## Через столько метров пути камеры перебираем растения вокруг неё
const FAR_TILE := 50.0 ## Участок дальних картинок: в нём четыре участка расстановки
const MAP := Rect2i(-160, -160, 480, 320) ## Карта подстилки: что накрывает, м. 1 м на точку
const SHADOW_LENGTH := 50.0 ## Солнце низкое: тень самого высокого дерева тянется на столько метров
const SKIRT := 0.6 ## Юбка по краю куска прячет щели между подробной и грубой землёй

var ground: ForestGround
var _see: Dictionary
var _pools: Array[Dictionary] = []
var _mats: Array[ShaderMaterial] = []
var _grass_mat: ShaderMaterial
var _far_mat: ShaderMaterial
var _shade_mat: ShaderMaterial ## Тени деревьев, только ultra
var _maps := {} ## land_map и slope_map — высота с густотой травы и наклон земли
var _rows := {} ## Участок -> [[x, z, вид-вариант, 20 чисел для пачки], ...]
var _eye := Vector3.INF
var _look := Vector2.ZERO
var _wide := 0.0 ## Угол от взгляда, до которого растения набраны
var _edge := -2.0 ## Его косинус: дальше лежит «за спиной»; −2 — такого места нет


func _exit_tree() -> void:
	ForestPlants.forget()


func _ready() -> void:
	_see = SEE[Gfx.ultra]
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/nature/forest_ground.gdshader")
	mat.set_shader_parameter("floor_map", _floor_map())
	mat.set_shader_parameter("map_from", Vector2(MAP.position))
	mat.set_shader_parameter("map_size", Vector2(MAP.size))
	mat.set_shader_parameter("yard_at", ProvingLanes.AT.x)
	mat.set_shader_parameter("lanes", PackedFloat32Array(ProvingLanes.DIRT_LANES))
	if Gfx.ultra:
		mat.set_shader_parameter("gain", 0.95)
	_mats.append(mat)
	_build_maps()
	for map: StringName in _maps:
		mat.set_shader_parameter(map, _maps[map])
	_set_land(mat)
	mat.set_shader_parameter("reach", _see.grass)
	mat.set_shader_parameter("mean", _grass_mean())
	_build_land(mat)
	_build_plants()
	_build_far()
	_build_grass()
	process_priority = 1000  # после всех, кто двигает камеру


# --- земля ----------------------------------------------------------------

func _build_land(mat: Material) -> void:
	var size := ForestGround.CHUNK * ForestGround.CELL
	var n := Vector2i((ForestGround.LAND.size / size).round())
	var jobs: Array[Array] = []
	for j in range(-1, n.y + 1):
		for i in range(-1, n.x + 1):
			var from := ForestGround.LAND.position + Vector2(i, j) * size
			if i < 0 or j < 0 or i == n.x or j == n.y:
				jobs.append([from, size, 2.5, 0.0, 0.0])  # за стенами: кольцо из грубых кусков
			else:
				jobs.append([from, size, ForestGround.CELL, 0.0, _see.ground])
				jobs.append([from, size, 2.0, _see.ground, 0.0])
	var done: Array[Array] = []
	done.resize(jobs.size())
	var task := WorkerThreadPool.add_group_task(func(k: int) -> void:
		done[k] = _land_arrays(jobs[k][0], jobs[k][1], jobs[k][2]), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for k in jobs.size():
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, done[k])
		mesh.surface_set_material(0, mat)
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.visibility_range_begin = jobs[k][3]
		node.visibility_range_end = jobs[k][4]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if jobs[k][2] == ForestGround.CELL else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _land_arrays(from: Vector2, size: float, cell: float) -> Array:
	var n := roundi(size / cell) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	# Крайний ряд сетки — юбка: те же точки, опущенные вниз
	var m := n + 2
	for j in m:
		for i in m:
			var x := from.x + clampi(i - 1, 0, n - 1) * cell
			var z := from.y + clampi(j - 1, 0, n - 1) * cell
			var down := SKIRT if i == 0 or j == 0 or i == m - 1 or j == m - 1 else 0.0
			var e := ForestGround.CELL
			verts.append(Vector3(x, ground.height(x, z) - down, z))
			normals.append(Vector3(ground.height(x - e, z) - ground.height(x + e, z), 2.0 * e, ground.height(x, z - e) - ground.height(x, z + e)).normalized())
			var at := ground.road.nearest(x, z)
			uv.append(Vector2(at.x, ground.road.way_at(at.y)))
			var side := ground.spur_at(x, z)
			uv2.append(Vector2(side.x, x))
			colors.append(Color(ground.clearing(x, z), clampf(ground.mud_depth(x, z) * 4.0, 0.0, 1.0), side.y, ground.lanes.bare(x - ProvingLanes.AT.x, z)))
	for j in m - 1:
		for i in m - 1:
			var k := j * m + i
			for o: int in [k, k + 1, k + m, k + 1, k + m + 1, k + m]:
				index.append(o)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	return arrays


## Что лежит под деревьями: R хвоя, G листва, B трава, A тень.
func _floor_map() -> ImageTexture:
	var rows: Array[PackedFloat32Array] = []
	rows.resize(MAP.size.y)
	var task := WorkerThreadPool.add_group_task(func(j: int) -> void:
		var row := PackedFloat32Array()
		row.resize(MAP.size.x * 4)
		var z := MAP.position.y + j + 0.5
		for i in MAP.size.x:
			var x := MAP.position.x + i + 0.5
			var thick := ground.layout.density(x, z)
			var d := absf(ground.road.nearest(x, z).x)
			row[i * 4 + 1] = 0.25 - 0.17 * ForestLayout.glade(x, z)
			row[i * 4 + 2] = clampf(0.85 - thick + 0.6 * smoothstep(1.6, 2.6, d) * (1.0 - smoothstep(4.0, 9.0, d)), 0.0, 1.0) * (1.0 - ground.clearing(x, z) * 0.6)
		rows[j] = row, MAP.size.y)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var data := PackedFloat32Array()
	for row in rows:
		data.append_array(row)
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			if not ForestPlants.is_tree(item.kind):
				continue
			var birch := item.kind == ForestPlants.Kind.BIRCH
			var reach := 4 if birch else 3
			var at := item.at.origin
			var ci := floori(at.x) - MAP.position.x
			var cj := floori(at.z) - MAP.position.y
			for j in range(maxi(cj - reach, 0), mini(cj + reach + 1, MAP.size.y)):
				for i in range(maxi(ci - reach, 0), mini(ci + reach + 1, MAP.size.x)):
					var far := Vector2(i + 0.5 + MAP.position.x - at.x, j + 0.5 + MAP.position.y - at.z).length()
					var w := maxf(1.0 - far / (reach + 0.5), 0.0)
					var k := (j * MAP.size.x + i) * 4
					data[k + (1 if birch else 0)] = minf(data[k + (1 if birch else 0)] + w * 0.8, 1.0)
					data[k + 2] *= 1.0 - w * (0.2 if birch else 0.7)
					data[k + 3] = minf(data[k + 3] + w * w * (0.35 if birch else 0.7), 1.0)
	var img := Image.create_from_data(MAP.size.x, MAP.size.y, false, Image.FORMAT_RGBAF, data.to_byte_array())
	img.convert(Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(img)


# --- растения -------------------------------------------------------------
# Вблизи — пачки, которые набираются из деревьев вокруг камеры: пачка на модель. Участками вблизи нельзя: у каждого из них
# считались бы вершины и тех деревьев, что в этой подробности не видны. Вдали — картинки участками, там вершин почти нет.

func _build_plants() -> void:
	var logs := _lane_logs()
	for tile: Vector2i in ground.layout.tiles:
		var rows := []
		for item: ForestLayout.Item in ground.layout.tiles[tile] + logs.get(tile, []):
			var t := item.at
			var b := t.basis
			var o := t.origin
			var tall: float = ForestPlants.SIZES[item.kind][item.variant].h if ForestPlants.is_tree(item.kind) else 1.0
			rows.append([o.x, o.z, Vector2i(item.kind, item.variant), PackedFloat32Array([
				b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
				1.0, 1.0, 1.0, 1.0,  # без цвета пачки Compatibility умножает цвет вершины на ноль
				item.tint, fposmod(o.x * 0.37 + o.z * 0.73, 1.0), tall / 32.0, 0.0])])
		_rows[tile] = rows
	var trees := ForestPlants.trees()
	var small: Array[Vector2i] = []
	for kind: ForestPlants.Kind in ForestPlants.SIZES:
		if not ForestPlants.is_tree(kind):
			for i: int in ForestPlants.SIZES[kind].size():
				small.append(Vector2i(kind, i))
	var none := Vector2(-2, -1)
	_add_pools(trees, 0, none, _see.near)
	_add_pools(trees, 1, _see.near, _see.thin)
	_add_pools(trees, 2, _see.thin, _see.model)
	if _see.low.y > 0.0:
		_add_pools(small, 0, none, _see.low)
	_add_pools(small, 1, _see.low, _see.small)
	_mats.back().set_shader_parameter("spread", 12.0)
	if _see.shadow > 0.0:
		_add_pools(small, 1, none, Vector2(_see.shadow_low - 1.0, _see.shadow_low), true)
		_mats.back().set_shader_parameter("spread", 25.0)


## Брёвна полосы полигона: лесные модели, подогнанные под размер столкновения и повёрнутые мхом вниз. Участок -> [растение, ...]
func _lane_logs() -> Dictionary:
	var out := {}
	for k in ProvingLanes.LOGS.size():
		var item := ForestLayout.Item.new()
		item.kind = ForestPlants.Kind.LOG
		item.variant = k % 2
		var size: Dictionary = ForestPlants.SIZES[item.kind][item.variant]
		var thick: float = ProvingLanes.LOGS[k] / size.r
		item.at = Transform3D(Basis(Vector3.RIGHT, 2.6) * Basis.from_scale(Vector3(ProvingLanes.LOG_LENGTH / size.h, thick, thick)), ProvingLanes.AT + ProvingLanes.log_at(k))
		item.tint = 0.2 * k
		var tile := Vector2i((Vector2(item.at.origin.x, item.at.origin.z) / ForestLayout.TILE).floor())
		out.get_or_add(tile, []).append(item)
	return out


## Пачки для списка моделей: появляются на полосе come, исчезают на полосе gone.
func _add_pools(list: Array[Vector2i], level: int, come: Vector2, gone: Vector2, shadow := false) -> void:
	var mat := ForestPlants.material()
	mat.set_shader_parameter("show", Vector4(come.x, come.y, gone.x, gone.y))
	_mats.append(mat)
	var packs := {}
	for key in list:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = ForestPlants.mesh(key.x, key.y, level)
		mm.instance_count = 16
		mm.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = mat
		# Тень мелочи бросают отдельные невидимые пачки из простых моделей. Тени деревьев — в forest_shade.gdshader
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		packs[key] = node
	_pools.append({from = come.x, to = gone.y, packs = packs, shadow = shadow})


## Откуда светит солнце: к нему повёрнуты картинки, которые бросают тень. Возвращает, докуда тени видны.
func set_sun(toward: Vector3) -> float:
	if _shade_mat:
		_shade_mat.set_shader_parameter("sun", toward)
	return _see.shadow


## Погода: wet — мокро, snow — снег, от 0 до 1. Действует на землю и все растения сразу.
func weather(wet: float, snow: float) -> void:
	for mat in _mats:
		mat.set_shader_parameter("wet", wet)
		mat.set_shader_parameter("snow", snow)


func _process(_dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	var ahead := -cam.global_basis.z
	var look := Vector2(ahead.x, ahead.z).normalized()
	var pixel := 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_texture().get_height()
	for mat in _mats:
		mat.set_shader_parameter("eye", at)
		mat.set_shader_parameter("pixel", pixel)
		if get_viewport().use_taa:
			mat.set_shader_parameter("turn", float(Engine.get_process_frames() % 32))
	_grass_mat.set_shader_parameter("ahead", Vector2(at.x, at.z) + look * float(_see.grass) * 0.55)
	# На сколько вбок от взгляда достают углы кадра. Глядя круто вверх или вниз, видно и то, что сзади: тогда больше прямого угла
	var size := get_viewport().get_visible_rect().size
	var high := tan(deg_to_rad(cam.fov) * 0.5)
	var wide := atan2(high * maxf(size.x / size.y, 1.0), sqrt(1.0 - minf(ahead.y * ahead.y, 1.0)) - high * absf(ahead.y))
	if Vector2(at.x - _eye.x, at.z - _eye.z).length() > STEP or wide + absf(look.angle_to(_look)) > _wide or _wide > wide + TURN * 2.0:
		_eye = at
		_look = look
		_wide = wide + TURN
		_edge = cos(_wide) if _wide < PI else -2.0
		_far_mat.set_shader_parameter("stand", Vector2(at.x, at.z))
		_far_mat.set_shader_parameter("back", Vector3(look.x, look.y, _edge))
		_gather()


## Набрать пачки заново: кто рядом и не за спиной.
func _gather() -> void:
	var widest := 0.0
	for pool in _pools:
		widest = maxf(widest, pool.to)
	widest += STEP + 1.0
	var data: Array[Dictionary] = []
	for pool in _pools:
		data.append({})
	var a := Vector2i(floori((_eye.x - widest) / ForestLayout.TILE), floori((_eye.z - widest) / ForestLayout.TILE))
	var b := Vector2i(floori((_eye.x + widest) / ForestLayout.TILE), floori((_eye.z + widest) / ForestLayout.TILE))
	for tz in range(a.y, b.y + 1):
		for tx in range(a.x, b.x + 1):
			for row: Array in _rows.get(Vector2i(tx, tz), []):
				var dx: float = row[0] - _eye.x
				var dz: float = row[1] - _eye.z
				var far := sqrt(dx * dx + dz * dz)
				if far > widest:
					continue
				# За спиной вместо моделей картинки (их видно в лаке кузова), кустов и камней там нет вовсе. То же правило — в forest_far.gdshader
				var behind := far > 9.0 and dx * _look.x + dz * _look.y < far * _edge - CROWN
				for k in _pools.size():
					var pool := _pools[k]
					if far < pool.from - STEP - 0.5 or far > pool.to + STEP + 0.5 or behind and not pool.shadow or not pool.packs.has(row[2]):
						continue
					if not data[k].has(row[2]):
						data[k][row[2]] = PackedFloat32Array()
					data[k][row[2]].append_array(row[3])
	for k in _pools.size():
		var r: float = _pools[k].to + 8.0
		var box := AABB(Vector3(_eye.x - r, -12.0, _eye.z - r), Vector3(r * 2.0, 50.0, r * 2.0))
		for key: Vector2i in _pools[k].packs:
			var node: MultiMeshInstance3D = _pools[k].packs[key]
			var mm := node.multimesh
			var buffer: PackedFloat32Array = data[k].get(key, PackedFloat32Array())
			var n := buffer.size() / 20
			node.visible = n > 0
			if n == 0:
				continue
			if n > mm.instance_count:
				mm.instance_count = nearest_po2(n)
			buffer.resize(mm.instance_count * 20)
			mm.buffer = buffer
			mm.visible_instance_count = n
			node.custom_aabb = box


func _build_far() -> void:
	var pack: Resource = load(ForestPlants.MODELS + ("far_ultra.res" if Gfx.ultra else "far_potato.res"))
	var sizes: PackedFloat32Array = pack.get_meta(&"sizes")
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/nature/forest_far.gdshader")
	mat.set_shader_parameter("crown", CROWN)
	_far_mat = mat
	mat.set_shader_parameter("far_map", ImageTexture.create_from_image(pack.get_meta(&"image")))
	mat.set_shader_parameter("cells", Vector2(sizes.size(), ForestPlants.SIDES))
	mat.set_shader_parameter("sink", ForestPlants.SINK)
	mat.set_shader_parameter("show", Vector4(_see.model.x, _see.model.y, _see.tree.x, _see.tree.y))
	if Gfx.ultra:
		mat.set_shader_parameter("gain", 1.25)
		mat.set_shader_parameter("leaf_gain", 3.6)
	_mats.append(mat)
	if _see.shadow > 0.0:
		_shade_mat = ShaderMaterial.new()
		_shade_mat.shader = preload("res://world/nature/forest_shade.gdshader")
		for key: String in ["far_map", "cells", "sink"]:
			_shade_mat.set_shader_parameter(key, mat.get_shader_parameter(key))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-6, -1, -6), Vector3(6, -1, 6), Vector3(6, 26, 6), Vector3(-6, 26, -6)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var quad := ArrayMesh.new()
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	quad.surface_set_material(0, mat)
	var trees := ForestPlants.trees()
	var parts := {}
	for tile: Vector2i in _rows:
		for row: Array in _rows[tile]:
			var column := trees.find(row[2])
			if column < 0:
				continue
			var one: PackedFloat32Array = row[3].duplicate()
			one[17] = float(column) / sizes.size()
			one[18] = sizes[column] / 64.0
			var part := Vector2i(floori(row[0] / FAR_TILE), floori(row[1] / FAR_TILE))
			if not parts.has(part):
				parts[part] = PackedFloat32Array()
			parts[part].append_array(one)
	for part: Vector2i in parts:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = parts[part].size() / 20
		mm.buffer = parts[part]
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = _see.tree.y + FAR_TILE
		add_child(node)
		if _shade_mat:
			var shade := MultiMeshInstance3D.new()
			shade.multimesh = mm
			shade.material_override = _shade_mat
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			shade.visibility_range_end = _see.shadow + SHADOW_LENGTH + FAR_TILE
			add_child(shade)


## Где в мире лежат land_map и slope_map: точка сетки — в середине точки карты.
func _set_land(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("land_from", ForestGround.LAND.position - Vector2.ONE * ForestGround.CELL * 0.5)
	mat.set_shader_parameter("land_size", Vector2(ForestGround.NX, ForestGround.NZ) * ForestGround.CELL)


# --- трава ----------------------------------------------------------------

func _build_grass() -> void:
	_grass_mat = ShaderMaterial.new()
	_grass_mat.shader = preload("res://world/nature/forest_grass.gdshader")
	var side: float = _see.grass * 1.6
	_grass_mat.set_shader_parameter("land_map", _maps.land_map)
	_grass_mat.set_shader_parameter("mean", _grass_mean())
	_set_land(_grass_mat)
	_grass_mat.set_shader_parameter("side", side)
	_grass_mat.set_shader_parameter("reach", _see.grass)
	if Gfx.ultra:
		_grass_mat.set_shader_parameter("gain", 1.0)
	_mats.append(_grass_mat)
	var n := roundi(side / _see.tuft)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var rows: Array[PackedVector3Array] = [[], [], []]
	for j in n:
		for i in n:
			rows[rng.randi() % 3].append(Vector3(i + rng.randf(), 0, j + rng.randf()) * _see.tuft)
	for k in 3:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = ForestPlants.grass(k)
		mm.instance_count = rows[k].size()
		for i in rows[k].size():
			mm.set_instance_transform(i, Transform3D(Basis(), rows[k][i]))
			mm.set_instance_color(i, Color.WHITE)
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = _grass_mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = AABB(Vector3(-200, -20, -200), Vector3(400, 60, 400))
		add_child(node)


## Средний цвет травинок: в него к краю уходит трава, и им же красится земля за краем.
func _grass_mean() -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for k in 3:
		var arrays := ForestPlants.grass(k).surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var bend: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i in colors.size():
			var c := colors[i]
			sum += Vector3(c.r * c.r, c.g * c.g, c.b * c.b) * 4.0 * 0.97 * lerpf(0.62, 1.0, bend[i].x)
		count += colors.size()
	return sum / count


## land_map: R высота земли, G густота травы; на дороге, на площадке и в грязи травы нет. slope_map: наклон по x и z.
func _build_maps() -> void:
	const NX := ForestGround.NX
	const NZ := ForestGround.NZ
	const CELL := ForestGround.CELL
	var rows: Array[PackedFloat32Array] = []
	rows.resize(NZ)
	var task := WorkerThreadPool.add_group_task(func(j: int) -> void:
		var row := PackedFloat32Array()
		row.resize(NX * 2)
		var z := ForestGround.LAND.position.y + j * CELL
		for i in NX:
			var x := ForestGround.LAND.position.x + i * CELL
			row[i * 2] = ground.height(x, z)
			var d := absf(ground.road.nearest(x, z).x)
			var free := smoothstep(1.5, 2.3, d) * (1.0 - smoothstep(0.1, 0.5, ground.clearing(x, z))) * (0.0 if ground.mud_depth(x, z) > 0.0 else 1.0)
			var side := ground.spur_at(x, z)
			free *= 1.0 - side.y * (1.0 - smoothstep(1.5, 2.3, absf(side.x)))
			if ground.yard(x, z) > 0.0:
				var at := x - ProvingLanes.AT.x
				free *= (1.0 - ground.lanes.bare(at, z)) * (1.0 - ProvingLanes.lane(at, 0.0, 4.0, 4.6) * ProvingLanes.lane(z, 0.0, 92.0, 93.0))
			var verge := 0.55 * (1.0 - smoothstep(4.0, 9.0, d))
			row[i * 2 + 1] = free * clampf(1.0 - ground.layout.density(x, z) * 0.9 + verge, 0.05, 1.0)
		rows[j] = row, NZ)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var data := PackedFloat32Array()
	for row in rows:
		data.append_array(row)
	var img := Image.create_from_data(NX, NZ, false, Image.FORMAT_RGF, data.to_byte_array())
	img.convert(Image.FORMAT_RGH)
	_maps.land_map = ImageTexture.create_from_image(img)
	var slopes: Array[PackedFloat32Array] = []
	slopes.resize(NZ)
	task = WorkerThreadPool.add_group_task(func(j: int) -> void:
		var row := PackedFloat32Array()
		row.resize(NX * 2)
		var up := rows[maxi(j - 1, 0)]
		var down := rows[mini(j + 1, NZ - 1)]
		for i in NX:
			row[i * 2] = (rows[j][maxi(i - 1, 0) * 2] - rows[j][mini(i + 1, NX - 1) * 2]) / (2.0 * CELL)
			row[i * 2 + 1] = (up[i * 2] - down[i * 2]) / (2.0 * CELL)
		slopes[j] = row, NZ)
	WorkerThreadPool.wait_for_group_task_completion(task)
	data.clear()
	for row in slopes:
		data.append_array(row)
	img = Image.create_from_data(NX, NZ, false, Image.FORMAT_RGF, data.to_byte_array())
	img.convert(Image.FORMAT_RGH)
	img.generate_mipmaps()
	_maps.slope_map = ImageTexture.create_from_image(img)
