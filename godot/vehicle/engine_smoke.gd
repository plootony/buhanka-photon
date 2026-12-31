extends Node3D
## Пар перегретого мотора, дым из выхлопной трубы и от горелого сцепления. Работает у всех игроков по тем же данным, что и приборы.
## Сила каждого эффекта — чистая функция ниже.

const STEAM_FROM := EngineState.BOIL ## Пар появляется, °C
const STEAM_FULL := EngineState.STALL ## и гуще уже не будет, °C
const COLD := Vector2(30.0, 55.0) ## Холодный выхлоп парит, между ними пропадает, °C
const CLUTCH_FROM := EngineState.CLUTCH_HOT ## Дымит с того же нагрева, с которого горит
const CLUTCH_SIZE := Vector2(0.5, 1.0) ## Клуб дыма сцепления на месте, м
const CLUTCH_SIZE_MOVING := Vector2(1.6, 2.6) ## и на ходу: там клубы растянуты по дороге, мелкие читались бы комьями грязи
const PUFF_TIME := 1.5 ## Клуб пара, когда открыли кожух или сняли радиатор, с
const SETTLE := 1.0 ## Первую секунду чужой машины её состояние ещё приходит: клубов не пускаем, с

const PIPE := Vector3(0.59, 0.34, -2.23) ## Конец выхлопной трубы (tools/build_body.py, «Выпуск»)
const FRONT := Vector3(0.0, 0.95, 2.14) ## Решётка
const COVER := Vector3(0.0, 1.04, 0.95) ## Щели кожуха
const UNDER := Vector3(0.0, 0.32, 1.0) ## Под мотором
const CLUTCH := Vector3(0.55, 0.32, 0.45) ## Под коробкой, у края пола: с другого борта — зеркально

const STEAM_COLOR := Color(0.93, 0.95, 0.97)
const SMOKE_COLOR := Color(0.5, 0.55, 0.64)
const CLUTCH_COLOR := Color(0.34, 0.315, 0.29)
const COLD_COLOR := Color(0.93, 0.95, 0.97, 0.35)

var _car: Bukhanka
var _front: GPUParticles3D
var _cover: GPUParticles3D
var _under: GPUParticles3D
var _puff: GPUParticles3D
var _pipe: GPUParticles3D
var _clutch: Array[GPUParticles3D] = []
var _age := 0.0
var _puff_left := 0.0
var _bay_open := false
var _had_radiator := true

static var _puff_texture: Texture2D


func _ready() -> void:
	_car = get_parent()
	# Пар передка и кожуха едет с машиной, иначе на ходу он пролетал бы сквозь кабину.
	_front = _make(FRONT, Vector3(0.6, 0.12, 0.03), 85, 2.0, STEAM_COLOR, 0.42, true)
	_cover = _make(COVER, Vector3(0.28, 0.02, 0.36), 20, 1.3, STEAM_COLOR, 0.2, true)
	_puff = _make(COVER, Vector3(0.24, 0.05, 0.3), 30, 1.4, STEAM_COLOR, 0.4, true)
	_under = _make(UNDER, Vector3(0.4, 0.05, 0.3), 90, 2.2, STEAM_COLOR, 0.3, false)
	_pipe = _make(PIPE, Vector3(0.02, 0.02, 0.02), 90, 2.4, SMOKE_COLOR, 0.5, false)
	# Дым сцепления выходит из-под пола в обе стороны без торможения: пока поднимется до пола, он уже за бортом.
	for side: float in [-1.0, 1.0]:
		var p := _make(CLUTCH * Vector3(side, 1, 1), Vector3(0.12, 0.04, 0.35), 110, 2.4, CLUTCH_COLOR, 0.8, false)
		_flow(p, Vector3(side, -0.1, 0.0), Vector2(0.9, 1.4), CLUTCH_SIZE)
		var m: ParticleProcessMaterial = p.process_material
		m.damping_min = 0.0
		m.damping_max = 0.0
		_clutch.append(p)
	_flow(_front, Vector3(0.0, 1.0, 0.35), Vector2(0.5, 1.0), Vector2(0.45, 1.1))
	_flow(_cover, Vector3.UP, Vector2(0.15, 0.35), Vector2(0.15, 0.4))
	_flow(_puff, Vector3.UP, Vector2(0.4, 1.1), Vector2(0.3, 0.9))
	_flow(_under, Vector3.DOWN, Vector2(0.2, 0.6), Vector2(0.5, 1.3))
	_flow(_pipe, Vector3(0.0, 0.1, -1.0), Vector2(0.8, 1.6), Vector2(0.2, 1.1))


# ---------------------------------------------------------------- Сила эффектов, 0..1

## Пар идёт от горячего мотора, работает он или нет.
static func steam_power(temp: float, has_engine: bool) -> float:
	return clampf(inverse_lerp(STEAM_FROM, STEAM_FULL, temp), 0.0, 1.0) if has_engine else 0.0


## Сизый дым изношенного мотора: гуще к нулю ресурса и с газом.
static func smoke_power(health: float, gas: float, running: bool) -> float:
	if not running or health >= EngineState.SMOKES:
		return 0.0
	return clampf(1.0 - health / EngineState.SMOKES, 0.0, 1.0) ** 0.7 * lerpf(0.5, 1.0, clampf(gas, 0.0, 1.0))


## Едва заметный белый выхлоп непрогретого мотора.
static func cold_power(temp: float, running: bool) -> float:
	return 0.12 * clampf(inverse_lerp(COLD.y, COLD.x, temp), 0.0, 1.0) if running else 0.0


## Дым горелого сцепления: с порога лёгкий, у полного нагрева густой.
static func clutch_power(heat: float) -> float:
	return lerpf(0.15, 1.0, clampf(inverse_lerp(CLUTCH_FROM, 1.0, heat), 0.0, 1.0)) if heat >= CLUTCH_FROM else 0.0


## Доля пара, которая на ходу уходит под днище и тянется следом. На месте его там нет: он поднялся бы сквозь пол.
static func trail_share(speed: float) -> float:
	return clampf((absf(speed) - 3.0) / 5.0, 0.0, 1.0)


# ---------------------------------------------------------------- Показ

func _process(delta: float) -> void:
	_age += delta
	var temp := _car.engine_temp()
	var steam := steam_power(temp, _car.has_part(Bukhanka.Part.ENGINE))
	_watch_puff(steam > 0.0)
	_puff_left = maxf(_puff_left - delta, 0.0)
	# Первые клубы видно сразу, а не с третьего градуса: доля частиц начинается не с нуля.
	var some := lerpf(0.15, 1.0, steam) if steam > 0.0 else 0.0
	_show(_front, some)
	_show(_cover, some * (1.0 if _car.is_bay_open() else 0.5))
	_show(_under, some * trail_share(_car.speed))
	_show(_puff, lerpf(0.6, 1.0, steam) if _puff_left > 0.0 else 0.0)
	var smoke := smoke_power(_car.engine_health(), _car.net_throttle, _car.engine_on)
	var cold := cold_power(temp, _car.engine_on)
	_show(_pipe, maxf(smoke, cold))
	if _pipe.emitting:
		var m: ParticleProcessMaterial = _pipe.process_material
		m.color = COLD_COLOR.lerp(SMOKE_COLOR, smoke / (smoke + cold))
	var size := CLUTCH_SIZE.lerp(CLUTCH_SIZE_MOVING, trail_share(_car.speed))
	for p in _clutch:
		_show(p, clutch_power(_car.clutch_heat()))
		var m: ParticleProcessMaterial = p.process_material
		m.scale_min = size.x
		m.scale_max = size.y


## Клуб — когда открыли кожух или сняли радиатор горячего мотора.
func _watch_puff(hot: bool) -> void:
	var bay := _car.is_bay_open()
	var radiator := _car.has_part(Bukhanka.Part.RADIATOR)
	if hot and (_car.sync.has_authority() or _age > SETTLE):
		if _had_radiator and not radiator:
			_burst(FRONT)
		elif bay and not _bay_open:
			_burst(COVER)
	_bay_open = bay
	_had_radiator = radiator


func _burst(at: Vector3) -> void:
	_puff.position = at
	_puff_left = PUFF_TIME


static func _show(p: GPUParticles3D, power: float) -> void:
	p.emitting = power > 0.0
	if p.emitting:
		p.amount_ratio = power


# ---------------------------------------------------------------- Частицы

func _make(at: Vector3, box: Vector3, amount: int, lifetime: float, color: Color, alpha: float, with_car: bool) -> GPUParticles3D:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = box
	m.spread = 25.0
	m.damping_min = 0.2
	m.damping_max = 0.6
	m.angle_min = -180.0
	m.angle_max = 180.0
	m.color = color
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.25))
	grow.add_point(Vector2(1.0, 1.0))
	m.scale_curve = _curve(grow)
	if not Gfx.ultra:  # OpenGL смешивает цвета иначе, тот же пар выходит бледнее
		alpha *= 1.5
	var life := Curve.new()  # появляется быстро, тает долго
	life.add_point(Vector2(0.0, 0.0))
	life.add_point(Vector2(0.15, alpha))
	life.add_point(Vector2(1.0, 0.0))
	m.alpha_curve = _curve(life)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if Mood.live:  # на дороге темно: клубы берут свет мира и фонарей, а не светятся сами
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		mat.backlight_enabled = true
		mat.backlight = Color(0.7, 0.7, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _texture()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.proximity_fade_enabled = Gfx.ultra  # мягкий край у земли и кузова
	mat.proximity_fade_distance = 0.25
	var quad := QuadMesh.new()
	quad.material = mat
	var p := GPUParticles3D.new()
	p.position = at
	p.amount = amount  # одинаково в potato и ultra: видно дорогу всем должно быть одинаково
	p.lifetime = lifetime
	p.local_coords = with_car
	p.process_material = m
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 7, 8)) if with_car else AABB(Vector3(-12, -3, -12), Vector3(24, 10, 24))
	add_child(p)
	return p


## Куда (в осях машины) и как быстро летит, м/с, и до какого размера вырастает, м. Горячее само поднимается.
static func _flow(p: GPUParticles3D, direction: Vector3, velocity: Vector2, size: Vector2) -> void:
	var m: ParticleProcessMaterial = p.process_material
	m.direction = direction
	m.initial_velocity_min = velocity.x
	m.initial_velocity_max = velocity.y
	m.scale_min = size.x
	m.scale_max = size.y
	m.gravity = Vector3(0.0, 0.45, 0.0)


static func _curve(curve: Curve) -> CurveTexture:
	var t := CurveTexture.new()
	t.width = 32
	t.curve = curve
	return t


## Рыхлый клуб: круг, изъеденный шумом. Один на все машины.
static func _texture() -> Texture2D:
	if _puff_texture == null:
		var noise := FastNoiseLite.new()
		noise.seed = 452
		noise.frequency = 0.045
		var side := 64
		var image := Image.create_empty(side, side, true, Image.FORMAT_RGBA8)
		for y in side:
			for x in side:
				var r := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(side, side) * 0.5) / (side * 0.5)
				var a := smoothstep(1.0, 0.15, r + 0.35 * noise.get_noise_2d(x, y)) * smoothstep(1.0, 0.75, r)
				image.set_pixel(x, y, Color(1, 1, 1, a))
		image.generate_mipmaps()
		_puff_texture = ImageTexture.create_from_image(image)
	return _puff_texture
