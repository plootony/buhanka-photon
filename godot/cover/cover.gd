extends Node3D
## Напочвенный покров: трава и листья ковром вокруг камеры; кусты, камыш, камни и листья на дороге — на своих местах. Цветы — flora.gd.

const M := "res://cover/models/"
## Ручка «Трава и листья»: thick — густота травы вблизи, full — докуда она такая, reach — докуда растёт, leaves — докуда лежат листья, м;
## bushes, flowers — во сколько раз ближе пропадают кусты, камыш и камни; цветы
const GROWTH: Array[Dictionary] = [
	{thick = 0.5, full = 12.0, reach = 90.0, leaves = 20.0, bushes = 0.45, flowers = 0.75},
	{thick = 1.0, full = 20.0, reach = 140.0, leaves = 34.0, bushes = 1.0, flowers = 1.0},
	{thick = 1.0, full = 32.0, reach = 170.0, leaves = 50.0, bushes = 1.0, flowers = 1.0},
]
## Четыре зелёных, желтеющий и бурый; шиповник, ива, орешник, можжевельник (build/build_flora.gd)
const LEAF: Array[Array] = [["5c6a38", "39451f"], ["47582e", "2b381c"], ["867a3a", "545526"], ["6e4a2c", "46301e"], ["646c3a", "404822"], ["505f32", "323f1f"],
		["5a6a37", "3a4a22"], ["7a8460", "515d3a"], ["5c6a32", "3a4a24"], ["56633a", "2c3a20"]]
const BERRY: Array[String] = ["7c1f14", "7c1f14", "8a2a1a", "39405a"]
enum { ROSE = 6, WILLOW, HAZEL, JUNIPER }
enum { REED_A, REED_B, SEDGE_A, SEDGE_B }

var _grass: Meadow
var _litter: Carpet
var _scatters: Array[Scatter] = []
var _flora: Flora
var _bushes: Picker ## Только в ultra; field в _plant_bushes() тогда бросает за них тени
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _own := RandomNumberGenerator.new() ## Для новых кустов: прежние места от них не сдвигаются
var _gust: GPUParticles3D ## Листья, сорванные машиной
var _air: GPUParticles3D ## Редкие листья на ветру

@onready var _leaf_picture: Texture2D = load(M + "leaves.png")


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 950 # после камеры
	_noise.seed = 3
	_noise.frequency = 0.03
	_rng.seed = 77
	_own.seed = 78
	_plant_bushes()
	_plant_shore()
	_drop_debris()
	if not Gfx.ultra: # трава и листья — только в ultra: их растит вычислительный шейдер, а ковёр листьев дорог
		return
	# Перед указателем «Добро пожаловать» (s = 2030, x = 10,5) трава низкая, чтобы его было видно с дороги
	var a := Land.road_at(2018.0) * Vector3(7.0, 0, 0)
	var b := Land.road_at(2030.0) * Vector3(10.5, 0, 0)
	_grass = Meadow.new(_material("grass"), Vector4(a.x, a.z, b.x, b.z))
	add_child(_grass)
	var r := Land.rect()
	_litter = Carpet.new(_material("leaf", {leaves = _leaf_picture, height_map = Land.height_map, mask_map = Land.mask_map, town_mask = Town.mask_image(),
			map_rect = Vector4(r.position.x, r.position.y, r.size.x, r.size.y), town_rect = Town.RECT,
			lot_rect = Vector4(Land.LOT.position.x, Land.LOT.position.y, Land.LOT.size.x, Land.LOT.size.y)}), load(M + "leaf_0.res"), load(M + "leaf_1.res"))
	add_child(_litter)
	_flora = Flora.new(_material("flora"))
	add_child(_flora)
	_tune(&"grass")
	Prefs.changed.connect(_tune)
	_drop_leaves()
	_gust = _particles(26, 1.7, Vector3(1.5, 0.05, 0.6), Vector3(0, 0.9, 1), 2.2)
	_gust.emitting = false
	_air = _particles(14, 7.0, Vector3(14, 4, 12), Vector3(0.85, 0, 0.5), 0.5)


func _tune(key: StringName) -> void:
	if key == &"grass":
		var g := GROWTH[Prefs.value(key)]
		_grass.grow(g.thick, g.full, g.reach)
		_litter.spread(g.leaves)
		_flora.spread(g.flowers)
		for s in _scatters:
			_thin(s)


func _thin(s: Scatter) -> void:
	var share: float = GROWTH[Prefs.value(&"grass")].bushes
	if s.shade:
		for k in LEAF.size():
			_bushes.show_range(k, Vector4(0.0, 14.6, 49.1, 109.1), Vector4(14.6, 49.1, 109.1, 420.0 * share)) # рубежи — plant.gdshader
	if s.shade or s.reach > 100.0: # листья на дороге видны только рядом, их не трогаем
		s.share = share
		s.refresh()


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"car_at", Vector4.ZERO)


func _material(kind: String, params := {}) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://cover/%s.gdshader" % kind)
	mat.set_shader_parameter(&"noise", preload("res://surface/tex/noise.png"))
	for k: StringName in params:
		mat.set_shader_parameter(k, params[k])
	return mat


func _scatter(cell: float, reach: float, shadow_to: float, layers := 1) -> Scatter:
	var s := Scatter.new(cell, reach if Gfx.ultra else minf(reach, 150.0))
	s.shadow_to = shadow_to
	s.layers = layers
	_thin(s)
	add_child(s)
	_scatters.append(s)
	return s


## В potato подробная сетка не рисуется (scatter.gd: follow) и не грузится.
func _levels(name: String, n := 3) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for i in n:
		out.append(load(M + "%s_%d.res" % [name, i]) if Gfx.ultra or i > 0 else null)
	return out


## Место в x метрах от оси на пути s, поворот случайный.
func _spot(s: float, x: float, size: float, sink := 0.0) -> Transform3D:
	var p := Land.road_at(s) * Vector3(x, 0, 0)
	return _stand(p.x, p.z, size, sink)


func _stand(x: float, z: float, size: float, sink := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * size), Vector3(x, Land.height(x, z) - sink, z))


func _plant_bushes() -> void:
	var field := _scatter(8.0 if Gfx.ultra else 25.0, 420.0, 50.0, Mirror.HIDDEN) # у теней ячейка мельче: подробность у неё одна на всех
	# Крупные у перевала справа, как на кадре 47
	for p: Vector4 in [Vector4(2012, 8.8, 5, 0.85), Vector4(2013.6, 9.6, 5, 1.45), Vector4(2015.5, 11.0, 2, 1.0), Vector4(2016.5, 12.4, 5, 1.35), Vector4(2014, 12.2, 5, 1.4), Vector4(2018.5, 14.2, 0, 1.4), Vector4(2009.5, 8.8, 4, 1.3), Vector4(2011, 10.8, 5, 1.2)]:
		field.put(int(p.z), _spot(p.x, p.y, p.w, 0.05))
	# За отбойником: низкие кустики в траве
	for i in 210:
		var t := _spot(_rng.randf_range(955.0, 1590.0), _rng.randf_range(6.1, 8.2), _rng.randf_range(0.45, 0.85), 0.05)
		if t.origin.y > 0.15:
			field.put(_pick([4, 4, 1, 3]), t)
	# Вдоль дороги: заросли полосами с просветами
	var s := 6.0
	while s < Land.road_length - 10.0:
		for side: float in [-1.0, 1.0]:
			var thick := smoothstep(0.02, 0.35, _noise.get_noise_2d(s * 0.9, side * 300.0))
			var x := side * (6.6 + absf(_rng.randfn(0.0, 1.0)) * lerpf(6.0, 3.0, thick))
			var p := Land.road_at(s) * Vector3(x, 0, 0)
			if _rng.randf() > 0.04 + 0.62 * thick or Land.height(p.x, p.z) < 0.35 or Land.road_distance(p.x, p.z) < 6.3:
				continue
			if s > 2006.0 and s < 2066.0 and (side > 0.0 or absf(s - 2015.0) < 12.0): # не загораживать указатель и столб с кадра 47
				continue
			var shore := Land.shore_distance(p.x, p.z)
			var kind := _pick([4, 4, 4, 3]) if shore < 7.0 else _pick([1, 1, 1, 0, 0, 4, 4, 2, 3])
			var place := _stand(p.x, p.z, _rng.randf_range(0.7, 1.15) * (0.6 if absf(x) < 7.4 else 1.0), 0.05)
			field.put(_instead(kind, p, absf(x) < 7.8 or side > 0.0 and s > 1060.0 and s < 1290.0), place) # вид на озеро высокими не закрывать
		s += 1.3
	# За кюветом у опушки: почти сплошные заросли по грудь
	s = 6.0
	while s < Land.road_length - 10.0:
		var at := Land.road_at(s)
		for side: float in [-1.0, 1.0]:
			var w := 0.0
			for x: float in [13.0, 18.0, 25.0]:
				var q := at * Vector3(side * x, 0, 0)
				w = maxf(w, Land.wood(q.x, q.z))
			var full := smoothstep(0.15, 0.4, w) * smoothstep(-0.38, -0.12, _noise.get_noise_2d(s * 1.1, side * 700.0)) * (1.0 if side < 0.0 else 0.45)
			if side < 0.0 and s > 1135.0 and s < 1270.0: # берег: заросли напротив озера
				full = maxf(full, 0.8 * smoothstep(-0.45, -0.1, _noise.get_noise_2d(s * 1.1, side * 700.0)))
			for i in 2:
				var p := at * Vector3(side * (10.6 + 1.7 * _noise.get_noise_2d(s, side * 40.0) + _rng.randfn(0.0, 1.0)), 0, _rng.randf_range(-0.6, 0.6))
				if _rng.randf() < full * 0.55 and Land.height(p.x, p.z) > 0.4 and Land.road_distance(p.x, p.z) > 7.6:
					field.put(_instead(_pick([1, 1, 1, 0, 4]), p), _stand(p.x, p.z, _rng.randf_range(0.7, 1.05), 0.06))
		s += 1.2
	# Опушки, лес и поле
	for i in 16000:
		var at := Land.road_at(_rng.randf() * Land.road_length)
		var p := at * Vector3((-1.0 if _rng.randf() < 0.5 else 1.0) * (13.0 + 170.0 * pow(_rng.randf(), 1.6)), 0, 0)
		var w := Land.wood(p.x, p.z)
		var edge := smoothstep(0.1, 0.3, w) * (1.0 - smoothstep(0.55, 0.8, w))
		var thick := smoothstep(0.1, 0.4, _noise.get_noise_2d(p.x, p.z))
		if _rng.randf() > edge * 0.35 + 0.10 * smoothstep(0.5, 0.8, w) + 0.30 * thick * (1.0 - w) + 0.01 or Land.height(p.x, p.z) < 0.4 or Land.road_distance(p.x, p.z) < 12.0:
			continue
		field.put(_instead(_pick([1, 1, 0, 2, 2, 3, 4]), p), _stand(p.x, p.z, _rng.randf_range(0.75, 1.35), 0.06))
	var kinds := []
	if Gfx.ultra:
		_bushes = Picker.new()
		_bushes.layers = Mirror.HIDDEN
		add_child(_bushes)
	for k in LEAF.size():
		var look := {leaf_a = Color(LEAF[k][0]), leaf_b = Color(LEAF[k][1]), thin = Vector4(1.0, 0.28, 0.075, 0.025)}
		if k >= ROSE:
			look.plume = Color(BERRY[k - ROSE])
		var meshes := _levels("bush_%d" % k, 4)
		kinds.append([meshes, _material("plant", look)])
		if Gfx.ultra:
			var box := meshes[0].get_aabb()
			_bushes.kind(meshes, Vector2(maxf(-minf(box.position.x, box.position.z), maxf(box.end.x, box.end.z)), box.end.y), kinds[k][1])
			_bushes.add(k, field.rows(k))
			kinds[k] = [meshes.slice(1, 3), _material("plant", look.merged({least = 15.0})), _material("plant", look.merged({least = 50.0}))]
	if Gfx.ultra:
		field.shade = true
		field.reach = 50.0
		_thin(field)
	field.build(kinds)


## Куст другого вида на том же месте: ива у воды, орешник в лесу и на опушке, шиповник и можжевельник на открытом, по пятнам.
func _instead(kind: int, p: Vector3, low := false) -> int:
	var luck := _own.randf()
	var patch := _noise.get_noise_2d(p.x * 1.4 + 500.0, p.z * 1.4)
	var w := Land.wood(p.x, p.z)
	if Land.shore_distance(p.x, p.z) < 14.0 and not low:
		return WILLOW if luck < 0.5 else kind
	if w > 0.22 and not low:
		return HAZEL if luck < (0.4 if patch > 0.0 else 0.1) else JUNIPER if luck > 0.96 else kind
	if patch > 0.08:
		return ROSE if luck < 0.55 else kind
	return JUNIPER if luck < (0.16 if patch < -0.15 else 0.03) and not low else ROSE if luck > 0.95 else kind


func _pick(from: Array) -> int:
	return from[_rng.randi() % from.size()]


## Камыш, осока и камни у уреза воды.
func _plant_shore() -> void:
	var reeds := _scatter(40.0, 300.0, 25.0)
	var stones := _scatter(40.0, 160.0, 40.0, Mirror.HIDDEN)
	var s := 0.0
	while s < Land.road_length:
		var at := Land.road_at(s)
		var x := 5.6
		var p := at * Vector3(x, 0, 0)
		while x < 75.0 and Land.height(p.x, p.z) > 0.05:
			x += clampf(Land.height(p.x, p.z) * 1.2, 0.3, 4.0)
			p = at * Vector3(x, 0, 0)
		if x < 75.0:
			var thick := smoothstep(0.0, 0.3, _noise.get_noise_2d(s * 1.3, 900.0))
			if s > 1085.0 and s < 1230.0: # вид на озеро с кадра 49 не загораживать
				thick *= 0.12
			for i in 3:
				var q := at * Vector3(x + _rng.randf_range(-1.1, 0.7), 0, _rng.randf_range(-0.4, 0.4))
				if _rng.randf() < 0.45 and Land.height(q.x, q.z) > -0.3:
					reeds.put(SEDGE_A + _rng.randi() % 2, _stand(q.x, q.z, _rng.randf_range(0.65, 1.25)))
			for i in 4:
				var q := at * Vector3(x + _rng.randf_range(-0.6, 3.0), 0, _rng.randf_range(-0.6, 0.6))
				if _rng.randf() < thick * 0.75 and Land.height(q.x, q.z) > -0.42:
					reeds.put(_rng.randi() % 2, _stand(q.x, q.z, _rng.randf_range(0.7, 1.1), -0.35 if Land.height(q.x, q.z) < -0.1 else 0.0))
			if _rng.randf() < 0.30:
				var q := at * Vector3(x + _rng.randf_range(-0.9, 1.0), 0, 0)
				stones.put(_rng.randi() % 13, _rock(q, 0.07 + 0.32 * pow(_rng.randf(), 2.5)))
		s += 0.8
	var kinds := []
	var straw := {leaf_a = Color("84804a"), leaf_b = Color("4e5429"), plume = Color("7a6450"), bend = 0.45}
	var sedge := {leaf_a = Color("707538"), leaf_b = Color("3c461d"), bend = 0.4}
	for k in 4:
		kinds.append([_levels(("reed_%d" if k < 2 else "sedge_%d") % (k % 2)), _material("plant", (straw if k < 2 else sedge).merged({ranked = true}))])
	reeds.build(kinds)
	# Валуны в траве
	for i in 420:
		var at := Land.road_at(_rng.randf() * Land.road_length) * Vector3((-1.0 if _rng.randf() < 0.5 else 1.0) * _rng.randf_range(8.0, 70.0), 0, 0)
		if Land.road_distance(at.x, at.z) > 7.5 and Land.height(at.x, at.z) > -0.3:
			stones.put(_rng.randi() % 13, _rock(at, 0.15 + 0.6 * pow(_rng.randf(), 3.0)))
	stones.build(_debris("stone", 13, Color(0.56, 0.48, 0.47)))


func _rock(p: Vector3, size: float) -> Transform3D:
	var t := _stand(p.x, p.z, size, size * 0.35)
	t.basis = Basis(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, 0.3)) * t.basis
	return t


## Коряги и пни в лесу.
func _drop_debris() -> void:
	var logs := _scatter(40.0, 130.0, 40.0, Mirror.HIDDEN)
	for i in 700:
		var at := Land.road_at(_rng.randf() * Land.road_length) * Vector3((-1.0 if _rng.randf() < 0.5 else 1.0) * _rng.randf_range(8.5, 45.0), 0, 0)
		if Land.wood(at.x, at.z) < 0.35 or Land.height(at.x, at.z) < 0.2 or Land.road_distance(at.x, at.z) < 8.0 or _rng.randf() > 0.4:
			continue
		var kind := _pick([0, 1, 1, 2])
		var t := _stand(at.x, at.z, _rng.randf_range(0.7, 1.2), 0.04)
		if kind > 0: # лежит вдоль склона
			var n := Land.normal(at.x, at.z)
			t.basis = Basis(Quaternion(Vector3.UP, n)) * t.basis
		logs.put(kind, t)
	logs.build(_debris("log", 3, Color(1.0, 0.86, 0.74)))


func _debris(kind: String, count: int, tint: Color) -> Array:
	var scene: Node = (load(M + "debris.glb") as PackedScene).instantiate()
	var out := []
	var mats := {}
	for k in count:
		var meshes: Array[Mesh] = []
		for l in 2:
			meshes.append((scene.find_child("%s_%d_%d" % [kind, k, l], true, false) as MeshInstance3D).mesh)
		var from: BaseMaterial3D = meshes[0].surface_get_material(0)
		if not mats.has(from):
			var m: BaseMaterial3D = from.duplicate()
			m.albedo_color = tint
			m.roughness = 0.75 # сырые
			mats[from] = m
		out.append([meshes, mats[from]])
	scene.free()
	return out


## Листья на асфальте и обочине: гуще у кромки и под деревьями, реже в колеях.
func _drop_leaves() -> void:
	var road := _scatter(20.0, 48.0, 0.0, Mirror.HIDDEN)
	road.split = false
	var s := 1.0
	while s < Land.road_length - 2.0:
		var at := Land.road_at(s)
		var a := at * Vector3(-14, 0, 0)
		var b := at * Vector3(14, 0, 0)
		var trees := maxf(Land.wood(a.x, a.z), Land.wood(b.x, b.z))
		var drift := 0.4 + 1.2 * smoothstep(-0.2, 0.4, _noise.get_noise_2d(s * 2.0, 50.0))
		for i in roundi((1.0 + 4.0 * trees) * drift):
			var x := _rng.randf_range(-5.6, 5.6)
			var away := absf(x)
			var stay := lerpf(0.06, 1.0, smoothstep(2.9, 4.0, away))
			if absf(absf(away - 1.75) - 0.75) < 0.25:
				stay *= 0.4
			if _rng.randf() > stay:
				continue
			var y := 0.04 - 0.0114 * away if away < 3.5 else -0.0467 * (away - 3.5) if away < 5.0 else -0.07 - (away - 5.0) * 0.2
			var t := at * Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(x, y + 0.004, _rng.randf_range(-0.5, 0.5)))
			road.put(0, t, Color(0, _rng.randf(), _rng.randf(), _rng.randf()))
		s += 1.0
	road.build([[[load(M + "leaf_0.res"), load(M + "leaf_1.res")], _material("leaf", {leaves = _leaf_picture, carpet = false, reach = 46.0})]])


func _particles(amount: int, life: float, box: Vector3, dir: Vector3, fall: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.randomness = 0.6
	p.draw_pass_1 = load(M + "leaf_0.res")
	p.visibility_aabb = AABB(Vector3(-30, -6, -30), Vector3(60, 20, 60))
	p.layers = Mirror.HIDDEN
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var look := ShaderMaterial.new()
	look.shader = preload("res://cover/leaf_air.gdshader")
	look.set_shader_parameter(&"leaves", _leaf_picture)
	p.material_override = look
	var m := ParticleProcessMaterial.new()
	m.emission_box_extents = box
	m.direction = dir
	m.spread = 50.0
	m.initial_velocity_min = 1.2
	m.initial_velocity_max = 3.5
	m.turbulence_influence_max = 0.35
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.turbulence_enabled = true
	m.turbulence_noise_scale = 3.0
	m.gravity = Vector3(0, -fall, 0)
	p.process_material = m
	add_child(p)
	return p


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for s in _scatters:
		s.follow(eye)
	if not Gfx.ultra:
		return
	_grass.follow(camera)
	_litter.follow(eye)
	var wood := Land.wood(eye.x, eye.z)
	_air.global_position = eye - camera.global_basis.z * 14.0 + Vector3.UP * 2.0
	_air.amount_ratio = lerpf(0.25, 1.0, wood)
	if Mood.car == null:
		_gust.emitting = false
		return
	var t := Mood.car_at()
	var flat := Vector2(Mood.car.linear_velocity.x, Mood.car.linear_velocity.z)
	var speed := flat.length()
	RenderingServer.global_shader_parameter_set(&"car_at", Vector4(t.origin.x, t.origin.y, t.origin.z, speed))
	if speed > 1.0:
		RenderingServer.global_shader_parameter_set(&"car_dir", flat / speed)
	_gust.emitting = speed > 5.0
	_gust.amount_ratio = clampf((speed - 4.0) / 14.0, 0.05, 1.0)
	_gust.global_transform = Transform3D(t.basis, t.origin + t.basis * Vector3(0, -0.15, -1.9))
	(_gust.process_material as ParticleProcessMaterial).initial_velocity_max = 2.0 + speed * 0.28
