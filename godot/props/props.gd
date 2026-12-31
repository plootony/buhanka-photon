extends Node3D
## Дорожное обустройство: линия электропередачи, отбойник, столбики, указатель, ограда, фонари.
## Всё стоит по Land.road_at(s): x — от оси, плюс — вправо по ходу. Модели делает build/models.py.

const CHUNK := 120.0 ## Одинаковые предметы рисуются пачками по столько метров дороги
const RAIL := 4.0 ## Длина секции отбойника, м
const RAILS: Array[Vector3] = [Vector3(960, 1584, 5.0)] ## (от, до, от оси) — справа
const FENCES: Array[Vector3] = [Vector3(2062, 2246, -5.6), Vector3(2252, 2455, 5.6)] ## Внешняя сторона поворотов спуска
const FIELD_FENCE: Array[Vector2] = [Vector2(2051, 6.2), Vector2(2034, 40)] ## Межа от дороги в поле, за указателем (кадр 47): (путь, от оси)
const OLD_FENCES: Array[Vector3] = [Vector3(1236, 1350, -17.0), Vector3(2760, 2910, -15.0)]
## Опорные столбы ЛЭП (путь, от оси), между ними — через POLE_STEP. Подогнаны под кадры 49 (1143), 50 (1490) и 47 (2015, дальше через дорогу).
## Эту запись разбирает и trees/build/place.py, чтобы деревья обошли провода: имя и вид «Vector2(путь, от оси)» не менять.
const POLES: Array[Vector2] = [Vector2(20, -9), Vector2(860, -8.5), Vector2(1143, -6.2), Vector2(1392, -7.5), Vector2(1440, 8), Vector2(1541, 8),
		Vector2(1590, -8.5), Vector2(2015.5, -8.6), Vector2(2062, 7.5), Vector2(2250, 9), Vector2(2450, 10), Vector2(2500, -9.5), Vector2(3780, -10)]
const POLE_STEP := 48.0
const LAMPS: Array[float] = [1562, 1608, 1654, 1700, 1746, 1792]
const LAMP_X := 6.1
const LAMP_HEAD := Vector3(-2.1, 8.62, 0)

var _rng := RandomNumberGenerator.new()
var _meshes: Dictionary[String, Mesh] = {}
var _mats: Dictionary[String, Material] = {}
var _batches: Dictionary = {} ## [модель, номер пачки] → Array[Transform3D]
var _body := StaticBody3D.new()
var _guard := StaticBody3D.new() ## Отбойник: его видит кузов, а колёса нет — иначе они въезжают на балку, как на бревно
var _lights: Array[SpotLight3D] = []


func _ready() -> void:
	_rng.seed = 5
	_make_materials()
	_body.collision_mask = 0
	add_child(_body)
	_guard.collision_layer = Net.LAYER_BORDER | Net.LAYER_RAIL
	_guard.collision_mask = 0
	add_child(_guard)
	_place_line()
	_place_rails()
	_place_fences()
	_place_markers()
	_place_signs()
	_place_lamps()
	_flush()
	Mood.changed.connect(_light_up)
	_light_up()


## Все столбы ЛЭП: место у земли, -Z — вдоль линии.
static func poles() -> Array[Transform3D]:
	var spots: Array[Vector2] = []
	for i in POLES.size() - 1:
		var n := maxi(1, roundi((POLES[i + 1].x - POLES[i].x) / POLE_STEP))
		for k in n:
			spots.append(POLES[i].lerp(POLES[i + 1], float(k) / n))
	spots.append(POLES[-1])
	var at: Array[Vector3] = []
	for p in spots:
		at.append(ground(p.x, p.y))
	var out: Array[Transform3D] = []
	for i in at.size():
		var dir := (at[mini(i + 1, at.size() - 1)] - at[i]).normalized() + (at[i] - at[maxi(i - 1, 0)]).normalized()
		dir.y = 0.0
		out.append(Transform3D(Basis.looking_at(dir), at[i]))
	return out


## Точка поверхности в x метрах от оси: земля или откос дорожной ленты, что выше.
static func ground(s: float, x: float) -> Vector3:
	var p := Land.road_at(s) * Vector3(x, 0, 0)
	var ribbon := -0.07 if absf(x) < 5.0 else -0.07 - (absf(x) - 5.0) * 0.567
	p.y = maxf(Land.height(p.x, p.z), p.y + ribbon) if absf(x) < 6.2 else Land.height(p.x, p.z)
	return p


func _place_line() -> void:
	var pins: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://props/models/pins.json"))
	var kinds: Array[String] = ["pole_a", "pole_b", "pole_c", "pole_b"]
	var ends: Array = [] # по столбам: точки крепления в мире
	var all := poles()
	for i in all.size():
		var t := all[i]
		var s := Land.road_s(t.origin)
		var hero := absf(s - POLES[7].x) < 3.0
		var kind := "pole_a" if hero else "pole_d" if absf(s - POLES[8].x) < 5.0 else kinds[_rng.randi() % kinds.size()]
		var lean := Vector2(_rng.randfn(0.0, 1.3), _rng.randfn(0.0, 1.3)).limit_length(3.0)
		if hero:
			lean = Vector2(0.5, -2.0)
		t.basis = t.basis * Basis.from_euler(Vector3(deg_to_rad(lean.x), 0, deg_to_rad(lean.y))) * Basis.from_scale(Vector3.ONE * (1.2 if hero else _rng.randf_range(0.97, 1.04)))
		_put(kind, t, s)
		_solid(t * Transform3D(Basis(), Vector3(0, 2, 0)), Vector3(0.36, 4.0, 0.36))
		var e: Array[Vector3] = []
		for p: Array in pins[kind]:
			e.append(t * Vector3(p[0], p[1], p[2]))
		ends.append(e)
	var mat: Material = load("res://props/wire.tres")
	for i in ends.size() - 1:
		_wires(ends[i], ends[i + 1], mat, i)


## Пролёт: провода с провисом между двумя столбами, одна сетка на пролёт.
func _wires(a: Array[Vector3], b: Array[Vector3], mat: Material, n: int) -> void:
	const STEPS := 18
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var zero := (a[0] + b[0]) * 0.5
	for k in a.size():
		var span := a[k].distance_to(b[k])
		var sag := span * span / 2050.0 * _rng.randf_range(0.88, 1.15)
		var from := k * (STEPS + 1) * 2
		for i in STEPS + 1:
			var t := float(i) / STEPS
			var bow := 4.0 * t * (1.0 - t)
			var p := a[k].lerp(b[k], t) - Vector3(0, sag * bow, 0) - zero
			var dir := (b[k] - a[k] - Vector3(0, sag * 4.0 * (1.0 - 2.0 * t), 0)).normalized()
			for side: float in [-1.0, 1.0]:
				tool.set_normal(dir)
				tool.set_uv(Vector2(side, bow))
				tool.set_uv2(Vector2(n * 1.7 + k * 0.6, 0))
				tool.add_vertex(p)
			if i < STEPS:
				var v := from + i * 2
				for q: int in [v, v + 2, v + 1, v + 1, v + 2, v + 3]:
					tool.add_index(q)
	var m := MeshInstance3D.new()
	m.mesh = tool.commit()
	m.position = zero
	m.material_override = mat
	m.extra_cull_margin = 0.5
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func _place_rails() -> void:
	for r in RAILS:
		var spots := _march(r, RAIL, -0.07)
		for i in spots.size():
			var kind := "rail_start" if i == 0 else "rail_end" if i == spots.size() - 1 else "rail_mark" if i % 2 == 1 else ["rail_a", "rail_a", "rail_b", "rail_c"][_rng.randi() % 4] as String
			var t := spots[i]
			_put(kind, t, r.x + i * RAIL)
			if i > 0 and i < spots.size() - 1:
				_solid(t * Transform3D(Basis(), Vector3(0.06, 0.9, -RAIL / 2)), Vector3(0.3, 1.8, RAIL), _guard)


func _place_fences() -> void:
	for f in FENCES:
		for t in _march(f, 3.0, INF):
			_put(["fence_a", "fence_b"][_rng.randi() % 2], t, Land.road_s(t.origin))
			_solid(t * Transform3D(Basis(), Vector3(0, 0.5, -1.5)), Vector3(0.15, 1.0, 3.0))
	var p := ground(FIELD_FENCE[0].x, FIELD_FENCE[0].y)
	var spans := int(p.distance_to(ground(FIELD_FENCE[1].x, FIELD_FENCE[1].y)) / 3.0)
	for i in spans:
		var to := FIELD_FENCE[0].lerp(FIELD_FENCE[1], (i + 1.0) / spans)
		var q := p + (ground(to.x, to.y) - p).normalized() * 3.0
		_put(["fence_a", "fence_b"][_rng.randi() % 2], Transform3D(Basis.looking_at(q - p), p), FIELD_FENCE[0].x)
		_solid(Transform3D(Basis.looking_at(q - p), (p + q) * 0.5 + Vector3(0, 0.5, 0)), Vector3(0.15, 1.0, 3.0))
		p = q
	for f in OLD_FENCES:
		for t in _march(f, 3.0, INF):
			if _rng.randf() < 0.8:
				_put(["fence_old", "fence_a", "fence_old", "fence_b"][_rng.randi() % 4], t, Land.road_s(t.origin))
				_solid(t * Transform3D(Basis(), Vector3(0, 0.5, -1.5)), Vector3(0.15, 1.0, 3.0))


## Звенья равной длины вдоль дороги, конец к началу. lift — высота от полотна; INF — по земле.
func _march(range_x: Vector3, step: float, lift: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var at := func(s: float) -> Vector3: return ground(s, range_x.z) if is_inf(lift) else Land.road_at(s) * Vector3(range_x.z, lift, 0)
	var s := range_x.x
	var p: Vector3 = at.call(s)
	while s < range_x.y:
		var q: Vector3 = at.call(s + step)
		s += step * step / maxf(p.distance_to(q), 0.1)
		q = at.call(s)
		q = p + (q - p).normalized() * step
		out.append(Transform3D(Basis.looking_at(q - p), p))
		p = q
	return out


func _place_markers() -> void:
	for side: float in [-1.0, 1.0]:
		var s := 30.0 + side * 3.0
		while s < Land.road_length - 20.0:
			var blocked := side > 0.0 and absf(s - 2024.0) < 22.0 # там столбики стоят по кадру 47
			for r: Vector3 in RAILS + FENCES:
				blocked = blocked or signf(r.z) == side and s > r.x - 6.0 and s < r.y + 6.0
			blocked = blocked or Town.blocks(ground(s, side * 5.15)) # в городке тротуар
			if not blocked and _rng.randf() > 0.06:
				var t := Land.road_at(s)
				t.origin = ground(s, side * 5.15)
				var lean := Vector2(_rng.randfn(0.0, 2.0), _rng.randfn(0.0, 2.5)) * (3.5 if _rng.randf() < 0.14 else 1.0)
				t.basis = t.basis * Basis.from_euler(Vector3(deg_to_rad(lean.x), deg_to_rad(_rng.randfn(0.0, 5.0)) + (PI if side < 0.0 else 0.0), deg_to_rad(lean.y)))
				_put("marker", t, s)
			var turn := Land.road_at(s - 15.0).basis.z.angle_to(Land.road_at(s + 15.0).basis.z)
			s += lerpf(44.0, 24.0, smoothstep(0.08, 0.35, turn))
	for s: float in [2021.0, 2045.0]:
		var t := Land.road_at(s)
		t.origin = ground(s, 5.15)
		_put("marker", t, s)


func _place_signs() -> void:
	var signs: Array = [["sign_welcome", 2030.0, 10.5], ["sign_left", 470.0, 5.9], ["sign_right", 690.0, 5.9], ["sign_50", 905.0, 5.9], ["sign_right", 1575.0, 6.4],
			["sign_steep", 1950.0, 5.9], ["km_0", 350.0, 5.6], ["km_1", 1350.0, 6.2], ["km_2", 2350.0, 6.6], ["km_3", 3350.0, 5.6]]
	for g: Array in signs:
		var t := Land.road_at(g[1])
		t.origin = ground(g[1], g[2])
		var yaw := _rng.randfn(-2.0, 1.5)
		if g[0] == "sign_welcome":
			yaw = -8.0
		t.basis = t.basis * Basis.from_euler(Vector3(0, deg_to_rad(yaw), deg_to_rad(_rng.randfn(0.0, 0.8))))
		_put(g[0], t, g[1])
		for x: float in [-1.5, 1.5] if g[0] == "sign_welcome" else [0.0]:
			_solid(t * Transform3D(Basis(), Vector3(x, 1.2, 0)), Vector3(0.1, 2.4, 0.1))


func _place_lamps() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = _mats.halo
	for s in LAMPS:
		var t := Land.road_at(s)
		t.origin = ground(s, LAMP_X)
		t.basis = t.basis * Basis.from_euler(Vector3(0, 0, deg_to_rad(_rng.randfn(0.0, 0.8))))
		_put("lamp", t, s)
		_solid(t * Transform3D(Basis(), Vector3(0, 2, 0)), Vector3(0.24, 4.0, 0.24))
		var l := SpotLight3D.new()
		l.transform = t * Transform3D(Basis(Vector3.RIGHT, -PI / 2), LAMP_HEAD)
		l.light_color = Color("#ddb28a")
		l.spot_range = 17.0
		l.spot_angle = 66.0
		l.spot_angle_attenuation = 0.7
		l.light_volumetric_fog_energy = 1.6
		l.shadow_enabled = Gfx.ultra
		l.distance_fade_enabled = true
		l.distance_fade_begin = 170.0
		l.distance_fade_length = 40.0
		l.distance_fade_shadow = 45.0
		add_child(l)
		_lights.append(l)
		var h := MeshInstance3D.new()
		h.mesh = quad
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.extra_cull_margin = 20.0
		l.add_child(h) # гаснет вместе с лампой


func _light_up() -> void:
	var on := smoothstep(0.3, 0.6, Mood.night())
	for l in _lights:
		l.visible = on > 0.0
		l.light_energy = 14.0 * on
	(_mats.bulb as ShaderMaterial).set_shader_parameter(&"on", on)
	(_mats.halo as ShaderMaterial).set_shader_parameter(&"on", on)


func _put(kind: String, t: Transform3D, s: float) -> void:
	var key := [kind, int(s / CHUNK)]
	if not _batches.has(key):
		_batches[key] = [] as Array[Transform3D]
	_batches[key].append(t)


func _flush() -> void:
	const FAR := {marker = 350.0, fence_a = 500.0, fence_b = 500.0, fence_old = 350.0}
	for key: Array in _batches:
		var m := Gfx.batch_at(_mesh(key[0]), _batches[key])
		if FAR.has(key[0]):
			m.visibility_range_end = FAR[key[0]]
			m.visibility_range_end_margin = 30.0
		add_child(m)
	_batches.clear()


func _solid(t: Transform3D, size: Vector3, body := _body) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var c := CollisionShape3D.new()
	c.shape = box
	c.transform = t.orthonormalized()
	body.add_child(c)


func _mesh(kind: String) -> Mesh:
	if not _meshes.has(kind):
		var scene: Node = (load("res://props/models/%s.glb" % kind) as PackedScene).instantiate()
		var mesh: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			mesh.surface_set_material(i, _mats[mesh.surface_get_material(i).resource_name])
		scene.free()
		_meshes[kind] = mesh
	return _meshes[kind]


func _make_materials() -> void:
	for n: String in ["wood", "post", "concrete", "zinc", "steel", "white", "tar", "glass", "reflect_red", "reflect_white", "sign", "back", "bulb", "halo"]:
		_mats[n] = load("res://props/%s.tres" % n)
