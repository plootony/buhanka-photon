class_name ProvingLanes
extends Node3D
## Полосы полигона на поляне: рельеф, поверхности, брёвна, ступени, подписи, места бочек. Всё в своих координатах:
## (0, 0) — середина бетонки, полосы идут вдоль Z, едут по ним в сторону -Z. Где поляна стоит в лесу — AT.
## По этим размерам настроены проверки физики (tests/drive_test.gd).

const AT := Vector3(154.0, 0.0, 0.0) ## Место начала координат в мире. По z не сдвинуто
const YARD := Rect2(-74.0, -92.0, 162.0, 184.0) ## Где земля считается формулой height(). Дальше — лес

const LANE_TWIST := -64.0
const LANE_BUMPS := -32.0
const LANE_STEPS := -16.0
const LANE_SLALOM := 14.0
const LANE_HILLS := 32.0
const LANE_WET := 62.0
const DIRT_LANES: Array[float] = [LANE_TWIST, LANE_BUMPS, LANE_STEPS, LANE_SLALOM, LANE_HILLS, LANE_WET]
const PIT_AT := Vector2(LANE_WET, 35.0) ## Середина котлована. Узел MudPit в сцене должен стоять здесь же
const PIT_SIZE := Vector2(19.0, 56.0)

const LOGS: Array[float] = [0.08, 0.1, 0.12, 0.15, 0.18] ## Радиусы брёвен по ходу езды
const LOG_LENGTH := 6.0

var _noise := FastNoiseLite.new()
var _pits := [Vector2(-1.2, -6), Vector2(1.1, -10), Vector2(-0.9, -15), Vector2(1.2, -17),
	Vector2(0.0, -23), Vector2(-1.4, -28), Vector2(1.3, -30), Vector2(-0.6, -36), Vector2(1.0, -41)]


func _init() -> void:
	name = "Lanes"
	position = AT
	_noise.seed = 452
	_noise.frequency = 0.02
	_noise.fractal_octaves = 3


func _ready() -> void:
	_build_blocks()
	_build_signs()


## Сколько метров от точки до площадки YARD, внутри 0.
static func outside(x: float, z: float) -> float:
	var dx := maxf(YARD.position.x - x, x - YARD.end.x)
	var dz := maxf(YARD.position.y - z, z - YARD.end.y)
	return Vector2(maxf(dx, 0.0), maxf(dz, 0.0)).length()


func height(x: float, z: float) -> float:
	var h := _noise.get_noise_2d(x * 6.0, z * 6.0) * 0.06 * smoothstep(5.0, 9.0, absf(x))

	# Диагональное вывешивание: горбы слева и справа в противофазе, к концу выше
	var m := lane(x, LANE_TWIST, 4.0, 7.0) * span(z, -50.0, 50.0, 4.0)
	if m > 0.0:
		var amp := lerpf(0.07, 0.24, inverse_lerp(50.0, -50.0, z))
		h += m * amp * sin(TAU * z / 5.0) * clampf((x - LANE_TWIST) / 0.5, -1.0, 1.0)

	# Гребёнка, затем ямы
	m = lane(x, LANE_BUMPS, 4.0, 6.0)
	if m > 0.0:
		h += m * span(z, 10.0, 50.0, 3.0) * 0.05 * sin(TAU * z / 2.0)
		for p: Vector2 in _pits:
			var d := Vector2(x - LANE_BUMPS, z).distance_to(p)
			h -= 0.28 * smoothstep(1.6, 0.3, d)

	# Трамплин
	if absf(x - LANE_STEPS) < 3.0 and z < -15.0 and z > -24.0:
		h += 1.1 * (-15.0 - z) / 9.0

	# Горки 15°, 25°, 35°
	m = lane(x, LANE_HILLS, 5.0, 8.0)
	if m > 0.0:
		h += m * (_hill(z, 35.0, 3.0, 15.0) + _hill(z, -5.0, 4.0, 25.0) + _hill(z, -50.0, 4.0, 35.0))

	h -= pit_depth(x, z)

	# Косогор 20°
	m = span(z, -70.0, -8.0, 10.0)
	if m > 0.0 and x > 54.0:
		var across := clampf(x - 57.0, 0.0, 10.0) * tan(deg_to_rad(20.0))
		h += m * across * (1.0 - smoothstep(70.0, 84.0, x))
	return h


## Котлован под грязь: слева мельче, справа глубже.
func pit_depth(x: float, z: float) -> float:
	return lane(x, LANE_WET, 6.0, 9.0) * span(z, 10.0, 60.0, 8.0) * lerpf(0.36, 0.72, smoothstep(58.5, 65.0, x))


func get_surface(p: Vector3) -> Vector2:
	if absf(p.x - LANE_WET) < 9.0 and p.z > 10.0 and p.z < 60.0 and p.y < -0.05:
		return ForestGround.MUD
	if absf(p.x) < 4.0 and absf(p.z) < 92.0:
		return ForestGround.ROAD
	for at in DIRT_LANES:
		if absf(p.x - at) < 5.0 and absf(p.z) < 75.0:
			return ForestGround.DIRT
	if absf(absf(p.z) - 78.0) < 5.0 and absf(p.x) < 70.0:
		return ForestGround.DIRT
	return ForestGround.GRASS


## Насколько земля разъезжена: 1 — полоса, 0 — трава. Для картинки, те же места, что DIRT в get_surface().
func bare(x: float, z: float) -> float:
	var out := lane(absf(z), 78.0, 4.0, 5.5) * lane(x, 0.0, 69.0, 71.0)
	for at in DIRT_LANES:
		out = maxf(out, lane(x, at, 4.0, 5.5) * lane(z, 0.0, 74.0, 76.0))
	return out


## 1 внутри inner от середины, 0 дальше outer.
static func lane(x: float, center: float, inner: float, outer: float) -> float:
	return 1.0 - smoothstep(inner, outer, absf(x - center))


static func span(z: float, from: float, to: float, ramp: float) -> float:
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


## Где стоят бочки змейки, в координатах мира. Сами бочки сетевые, их создаёт game.gd.
func barrel_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for k in 10:
		var z := 55.0 - k * 12.0
		out.append(AT + Vector3(LANE_SLALOM, height(LANE_SLALOM, z) + 0.5, z))
	return out


## Брёвна поперёк полосы: середина и радиус. Рисует их ForestView теми же моделями, что и брёвна в лесу.
static func log_at(k: int) -> Vector3:
	return Vector3(LANE_STEPS, LOGS[k] * 0.15, 52.0 - k * 6.0)


func _build_blocks() -> void:
	for k in LOGS.size():
		var shape := CylinderShape3D.new()
		shape.radius = LOGS[k]
		shape.height = LOG_LENGTH
		_add_block(shape, Transform3D(Basis(Vector3.BACK, PI / 2.0), log_at(k)))
	var concrete := ShaderMaterial.new()
	concrete.shader = preload("res://world/nature/old_concrete.gdshader")
	if Gfx.ultra:
		concrete.set_shader_parameter("gain", 0.95)
	for k in 3:
		var shape := BoxShape3D.new()
		shape.size = Vector3(6.0, 0.1 + 0.06 * k, 3.0)
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		mesh.material = concrete
		var view := MeshInstance3D.new()
		view.mesh = mesh
		_add_block(shape, Transform3D(Basis(), Vector3(LANE_STEPS, shape.size.y * 0.5, 17.0 - k * 8.0))).add_child(view)


func _add_block(shape: Shape3D, at: Transform3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.transform = at
	add_child(body)
	return body


func _build_signs() -> void:
	for s in [[LANE_TWIST, 60, "ВЫВЕШИВАНИЕ"], [LANE_BUMPS, 60, "ГРЕБЁНКА И ЯМЫ"],
			[LANE_STEPS, 60, "БРЁВНА, СТУПЕНИ,\nТРАМПЛИН"], [LANE_SLALOM, 63, "ЗМЕЙКА"],
			[LANE_HILLS, 60, "ГОРКИ"], [LANE_HILLS, 50, "15°"], [LANE_HILLS, 9, "25°"],
			[LANE_HILLS, -39, "35°"], [LANE_WET - 4.0, 64, "МЕЛКО"], [LANE_WET + 4.0, 64, "ГЛУБОКО"], [LANE_WET, 2, "КОСОГОР 20°"]]:
		add_child(make_sign(s[2], Vector3(s[0], height(s[0], s[1]) + 4.0, s[1])))


static func make_sign(text: String, at: Vector3) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.outline_size = 20
	label.pixel_size = 0.01
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	label.position = at
	return label
