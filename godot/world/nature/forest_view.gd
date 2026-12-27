class_name ForestView
extends Node3D
## Всё, что в лесу видно, кроме неба: меш земли кусками, растения пачками. На физику не влияет.
## Числа, которыми отличаются potato и ultra, собраны в SEE.

## Докуда видно: ground — подробная земля, small — кусты, пни, камни, tree — деревья, м.
const SEE := {
	false: {ground = 55.0, small = 45.0, tree = 160.0},
	true: {ground = 80.0, small = 80.0, tree = 260.0},
}
const MAP := 320 ## Карта подстилки: точек на сторону, 1 м на точку
const SKIRT := 0.6 ## Юбка по краю куска прячет щели между подробной и грубой землёй

var ground: ForestGround
var _see: Dictionary


func _ready() -> void:
	_see = SEE[Gfx.ultra]
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/nature/forest_ground.gdshader")
	mat.set_shader_parameter("floor_map", _floor_map())
	mat.set_shader_parameter("map_size", float(MAP))
	if Gfx.ultra:
		mat.set_shader_parameter("gain", 0.95)
	_build_land(mat)
	_build_plants()


# --- земля ----------------------------------------------------------------

func _build_land(mat: Material) -> void:
	var size := ForestGround.CHUNK * ProvingGround.CELL
	var n := roundi(ProvingGround.HALF * 2.0 / size)
	var jobs: Array[Array] = []
	for j in n:
		for i in n:
			var from := Vector2(i, j) * size - Vector2.ONE * ProvingGround.HALF
			jobs.append([from, size, ProvingGround.CELL, 0.0, _see.ground])
			jobs.append([from, size, 2.0, _see.ground, 0.0])
	# За стенами: кольцо из грубых кусков
	for j in range(-1, n + 1):
		for i in range(-1, n + 1):
			if i < 0 or j < 0 or i == n or j == n:
				var from := Vector2(i, j) * size - Vector2.ONE * ProvingGround.HALF
				jobs.append([from, size, 2.5, 0.0, 0.0])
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
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if jobs[k][2] == ProvingGround.CELL else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _land_arrays(from: Vector2, size: float, cell: float) -> Array:
	var n := roundi(size / cell) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	# Крайний ряд сетки — юбка: те же точки, опущенные вниз
	var m := n + 2
	for j in m:
		for i in m:
			var x := from.x + clampi(i - 1, 0, n - 1) * cell
			var z := from.y + clampi(j - 1, 0, n - 1) * cell
			var down := SKIRT if i == 0 or j == 0 or i == m - 1 or j == m - 1 else 0.0
			var e := ProvingGround.CELL
			verts.append(Vector3(x, ground.height(x, z) - down, z))
			normals.append(Vector3(ground.height(x - e, z) - ground.height(x + e, z), 2.0 * e, ground.height(x, z - e) - ground.height(x, z + e)).normalized())
			var at := ground.road.nearest(x, z)
			uv.append(Vector2(at.x, ground.road.way_at(at.y)))
			colors.append(Color(ground.clearing(x, z), clampf(ground.mud_depth(x, z) * 4.0, 0.0, 1.0), 0.0))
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
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	return arrays


## Что лежит под деревьями: R хвоя, G листва, B трава, A тень.
func _floor_map() -> ImageTexture:
	var data := PackedFloat32Array()
	data.resize(MAP * MAP * 4)
	for j in MAP:
		for i in MAP:
			var x := i + 0.5 - MAP * 0.5
			var z := j + 0.5 - MAP * 0.5
			var thick := ground.layout.density(x, z)
			var d := absf(ground.road.nearest(x, z).x)
			var k := (j * MAP + i) * 4
			data[k + 1] = 0.25
			data[k + 2] = clampf(0.85 - thick + 0.6 * smoothstep(1.6, 2.6, d) * (1.0 - smoothstep(4.0, 9.0, d)), 0.0, 1.0) * (1.0 - ground.clearing(x, z) * 0.6)
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			if not ForestPlants.is_tree(item.kind):
				continue
			var birch := item.kind == ForestPlants.Kind.BIRCH
			var reach := 4 if birch else 3
			var at := item.at.origin
			var ci := floori(at.x + MAP * 0.5)
			var cj := floori(at.z + MAP * 0.5)
			for j in range(maxi(cj - reach, 0), mini(cj + reach + 1, MAP)):
				for i in range(maxi(ci - reach, 0), mini(ci + reach + 1, MAP)):
					var far := Vector2(i + 0.5 - MAP * 0.5 - at.x, j + 0.5 - MAP * 0.5 - at.z).length()
					var w := maxf(1.0 - far / (reach + 0.5), 0.0)
					var k := (j * MAP + i) * 4
					data[k + (1 if birch else 0)] = minf(data[k + (1 if birch else 0)] + w * 0.8, 1.0)
					data[k + 2] *= 1.0 - w * (0.2 if birch else 0.7)
					data[k + 3] = minf(data[k + 3] + w * w * (0.35 if birch else 0.7), 1.0)
	var img := Image.create_from_data(MAP, MAP, false, Image.FORMAT_RGBAF, data.to_byte_array())
	img.convert(Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(img)


# --- растения -------------------------------------------------------------

func _build_plants() -> void:
	var stub := StandardMaterial3D.new()
	stub.vertex_color_use_as_albedo = true
	stub.roughness = 0.95
	for tile: Vector2i in ground.layout.tiles:
		var packs := {}
		for item: ForestLayout.Item in ground.layout.tiles[tile]:
			var key := Vector2i(item.kind, item.variant)
			if not packs.has(key):
				packs[key] = []
			packs[key].append(item)
		var center := Vector3((tile.x + 0.5) * ForestLayout.TILE, 0, (tile.y + 0.5) * ForestLayout.TILE)
		for key: Vector2i in packs:
			var pack: Array = packs[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.mesh = ForestPlants.mesh(key.x, key.y)
			mm.instance_count = pack.size()
			for i in pack.size():
				var item: ForestLayout.Item = pack[i]
				mm.set_instance_transform(i, item.at.translated(-center))
				mm.set_instance_color(i, Color.WHITE * lerpf(0.8, 1.15, item.tint))
			var node := MultiMeshInstance3D.new()
			node.multimesh = mm
			node.position = center
			node.visibility_range_end = _see.tree if ForestPlants.is_tree(key.x) else _see.small
			if not ForestPlants.ready_made():
				node.material_override = stub
			add_child(node)
