class_name Atmosphere
extends Node3D
## Небо, свет, туман и цвет шести времён. Все числа — в LOOK: [вечер, сумерки, ночь, рассвет, утро, день]; Mood.time ведёт между ними по кругу,
## поверх ложится ясный день (CLEAR, Mood.sunny), ручки цветокора (grade.gd) сдвигают их.
## Цвета линейные, в единицах сцены.

const LOOK := {
	# небо
	cloud_dark = [Vector3(0.0150, 0.0172, 0.0200), Vector3(0.0125, 0.0145, 0.0180), Vector3(0.0013, 0.0014, 0.0018), Vector3(0.0150, 0.0182, 0.0230), Vector3(0.036, 0.041, 0.047), Vector3(0.080, 0.087, 0.096)],
	cloud_light = [Vector3(0.072, 0.082, 0.093), Vector3(0.058, 0.068, 0.082), Vector3(0.0046, 0.0050, 0.0062), Vector3(0.066, 0.080, 0.099), Vector3(0.155, 0.168, 0.182), Vector3(0.290, 0.305, 0.322)],
	cloud_warm = [Vector3(0.022, 0.0165, 0.0105), Vector3(0.006, 0.006, 0.006), Vector3(0.0010, 0.0008, 0.0007), Vector3(0.008, 0.010, 0.012), Vector3(0.030, 0.025, 0.017), Vector3(0.012, 0.011, 0.009)],
	gap_near = [Vector3(0.62, 0.475, 0.255), Vector3(0.090, 0.094, 0.099), Vector3(0.0052, 0.0050, 0.0052), Vector3(0.56, 0.62, 0.69), Vector3(0.70, 0.63, 0.50), Vector3(0.42, 0.43, 0.43)],
	gap_far = [Vector3(0.150, 0.150, 0.142), Vector3(0.070, 0.078, 0.088), Vector3(0.0046, 0.0046, 0.0052), Vector3(0.115, 0.134, 0.157), Vector3(0.240, 0.250, 0.260), Vector3(0.350, 0.365, 0.380)],
	gap_rim = [Vector3(0.62, 0.60, 0.62), Vector3(0.85, 0.85, 0.87), Vector3(0.85, 0.85, 0.87), Vector3(0.70, 0.74, 0.80), Vector3(0.68, 0.67, 0.68), Vector3(0.85, 0.85, 0.87)],
	gap_height = [6.6, 4.0, 4.0, 6.4, 9.5, 5.0],
	gap_width = [26.0, 70.0, 70.0, 52.0, 34.0, 70.0],
	sun_color = [Vector3(1.9, 1.50, 0.88), Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(2.6, 2.2, 1.6), Vector3.ZERO],
	sun_edge = [Vector3(1.0, 0.88, 0.70), Vector3.ONE, Vector3.ONE, Vector3.ONE, Vector3(1.0, 0.92, 0.80), Vector3.ONE],
	murk = [1.0, 1.0, 1.0, 0.6, 1.0, 1.0],
	haze_cool = [Vector3(0.062, 0.067, 0.072), Vector3(0.048, 0.055, 0.064), Vector3(0.0037, 0.0038, 0.0044), Vector3(0.070, 0.080, 0.094), Vector3(0.145, 0.155, 0.165), Vector3(0.255, 0.268, 0.282)],
	haze_warm = [Vector3(0.158, 0.134, 0.096), Vector3(0.054, 0.060, 0.068), Vector3(0.0040, 0.0039, 0.0043), Vector3(0.118, 0.134, 0.152), Vector3(0.270, 0.250, 0.215), Vector3(0.290, 0.298, 0.305)],
	ridge_dark = [Vector3(0.036, 0.040, 0.044), Vector3(0.024, 0.028, 0.033), Vector3(0.0019, 0.0019, 0.0023), Vector3(0.034, 0.040, 0.048), Vector3(0.078, 0.086, 0.094), Vector3(0.125, 0.135, 0.148)],
	ridge_warm = [Vector3(0.068, 0.059, 0.046), Vector3(0.026, 0.029, 0.033), Vector3(0.0020, 0.0019, 0.0022), Vector3(0.042, 0.049, 0.058), Vector3(0.120, 0.113, 0.100), Vector3(0.135, 0.143, 0.153)],
	ground = [Vector3(0.022, 0.021, 0.018), Vector3(0.012, 0.012, 0.013), Vector3(0.0010, 0.0010, 0.0011), Vector3(0.018, 0.019, 0.020), Vector3(0.046, 0.045, 0.042), Vector3(0.080, 0.080, 0.078)],
	# сквозь облака: пятно солнца и просветы высоко в небе
	veil = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(0.20, 0.17, 0.12), Vector3(0.17, 0.16, 0.145)],
	rift = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(0.010, 0.013, 0.018), Vector3(0.050, 0.060, 0.074), Vector3(0.130, 0.150, 0.175)],
	drops = [Vector3(0.17, 0.16, 0.145), Vector3(0.13, 0.14, 0.155), Vector3(0.022, 0.022, 0.028), Vector3(0.14, 0.155, 0.175), Vector3(0.27, 0.27, 0.27), Vector3(0.42, 0.43, 0.44)], # листья и морось у камеры
	# свет
	sun_light = [Vector3(1.0, 0.76, 0.50), Vector3(1.0, 0.60, 0.40), Vector3(1.0, 0.60, 0.40), Vector3(0.80, 0.90, 1.0), Vector3(1.0, 0.85, 0.65), Vector3(1.0, 0.95, 0.87)],
	sun_energy = [0.26, 0.0, 0.0, 0.03, 0.80, 0.55],
	ambient = [7.2, 7.6, 17.0, 8.6, 7.2, 7.2],
	sky_gain = [1.0, 1.10, 3.3, 1.0, 1.0, 1.0],
	# рассеянный свет: доля неба и ровный холодный цвет вместо остального
	ambient_sky = [0.60, 0.85, 0.9, 0.75, 0.65, 0.65],
	ambient_color = [Vector3(0.055, 0.060, 0.067), Vector3(0.048, 0.054, 0.063), Vector3(0.0040, 0.0042, 0.0052), Vector3(0.052, 0.061, 0.074), Vector3(0.120, 0.130, 0.142), Vector3(0.215, 0.228, 0.242)],
	saturation = [0.80, 0.86, 0.86, 0.76, 0.76, 0.74],
	exposure = [1.36, 1.26, 1.20, 1.32, 1.36, 1.36],
	# туман: даль, низовые слои над полем и водой (плотность 1/м, толщина м, рваность 0..1)
	fog_far = [0.0013, 0.00090, 0.0015, 0.0017, 0.0012, 0.00055],
	fog_low = [0.0300, 0.0190, 0.0070, 0.0900, 0.0280, 0.0050],
	fog_height = [3.6, 5.0, 5.0, 5.0, 4.2, 4.0],
	fog_patch = [0.55, 0.60, 0.55, 0.25, 0.50, 0.60],
	air = [0.0015, 0.0036, 0.0050, 0.0040, 0.0018, 0.0008], # плотность воздуха у камеры: конусы фар и фонарей
	low_cool = [Vector3(0.082, 0.087, 0.091), Vector3(0.060, 0.068, 0.078), Vector3(0.0062, 0.0063, 0.0070), Vector3(0.088, 0.101, 0.118), Vector3(0.175, 0.185, 0.195), Vector3(0.260, 0.272, 0.285)],
	low_warm = [Vector3(0.140, 0.124, 0.098), Vector3(0.064, 0.071, 0.079), Vector3(0.0066, 0.0064, 0.0070), Vector3(0.122, 0.138, 0.156), Vector3(0.270, 0.252, 0.222), Vector3(0.290, 0.298, 0.305)],
	# камера: свечение, виньетка, зерно
	glow = [0.24, 0.26, 0.30, 0.26, 0.24, 0.20],
	vignette = [0.13, 0.13, 0.13, 0.13, 0.13, 0.13],
	grain = [0.020, 0.022, 0.024, 0.022, 0.019, 0.017],
}
## Прежний вид «как на кадрах»; чего здесь нет, то же, что в LOOK
const PHOTO := {
	# небо
	cloud_dark = [Vector3(0.012, 0.0165, 0.028), Vector3(0.014, 0.017, 0.027), Vector3(0.0015, 0.0015, 0.0028), Vector3(0.0150, 0.0182, 0.0230), Vector3(0.036, 0.041, 0.047), Vector3(0.080, 0.087, 0.096)],
	cloud_light = [Vector3(0.060, 0.086, 0.136), Vector3(0.070, 0.088, 0.125), Vector3(0.0050, 0.0052, 0.0085), Vector3(0.064, 0.082, 0.115), Vector3(0.145, 0.172, 0.215), Vector3(0.270, 0.300, 0.350)],
	cloud_warm = [Vector3(0.105, 0.036, 0.026), Vector3(0.018, 0.012, 0.014), Vector3(0.0022, 0.0010, 0.0008), Vector3(0.008, 0.010, 0.012), Vector3(0.030, 0.025, 0.017), Vector3(0.012, 0.011, 0.009)],
	gap_near = [Vector3(1.60, 0.57, 0.085), Vector3(0.105, 0.092, 0.105), Vector3(0.0060, 0.0038, 0.0034), Vector3(0.42, 0.38, 0.44), Vector3(1.25, 0.80, 0.42), Vector3(0.46, 0.45, 0.46)],
	gap_far = [Vector3(0.22, 0.12, 0.09), Vector3(0.075, 0.078, 0.100), Vector3(0.0048, 0.0036, 0.0040), Vector3(0.115, 0.134, 0.157), Vector3(0.240, 0.250, 0.260), Vector3(0.350, 0.365, 0.380)],
	gap_rim = [Vector3(0.80, 0.42, 0.62), Vector3(0.9, 0.82, 0.86), Vector3(0.9, 0.8, 0.85), Vector3(0.80, 0.70, 0.86), Vector3(0.80, 0.62, 0.60), Vector3(0.9, 0.86, 0.88)],
	gap_height = [10.0, 5.0, 5.0, 6.4, 9.5, 5.0],
	gap_width = [30.0, 70.0, 70.0, 52.0, 34.0, 70.0],
	sun_color = [Vector3(9.0, 6.4, 2.6), Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3(5.0, 3.8, 2.2), Vector3.ZERO],
	sun_edge = [Vector3(1.0, 0.52, 0.42), Vector3.ONE, Vector3.ONE, Vector3.ONE, Vector3(1.0, 0.92, 0.80), Vector3.ONE],
	murk = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	haze_cool = [Vector3(0.066, 0.063, 0.072), Vector3(0.058, 0.063, 0.080), Vector3(0.0042, 0.0036, 0.0045), Vector3(0.070, 0.080, 0.094), Vector3(0.145, 0.155, 0.165), Vector3(0.255, 0.268, 0.282)],
	haze_warm = [Vector3(0.47, 0.165, 0.048), Vector3(0.066, 0.064, 0.078), Vector3(0.0050, 0.0036, 0.0038), Vector3(0.130, 0.130, 0.152), Vector3(0.36, 0.255, 0.170), Vector3(0.295, 0.295, 0.305)],
	ridge_dark = [Vector3(0.028, 0.032, 0.045), Vector3(0.026, 0.029, 0.037), Vector3(0.0020, 0.0018, 0.0024), Vector3(0.034, 0.040, 0.048), Vector3(0.078, 0.086, 0.094), Vector3(0.125, 0.135, 0.148)],
	ridge_warm = [Vector3(0.17, 0.058, 0.022), Vector3(0.028, 0.029, 0.036), Vector3(0.0022, 0.0018, 0.0022), Vector3(0.042, 0.049, 0.058), Vector3(0.120, 0.113, 0.100), Vector3(0.135, 0.143, 0.153)],
	ground = [Vector3(0.030, 0.022, 0.015), Vector3(0.012, 0.012, 0.014), Vector3(0.0010, 0.0009, 0.0011), Vector3(0.018, 0.019, 0.020), Vector3(0.046, 0.045, 0.042), Vector3(0.080, 0.080, 0.078)],
	# свет
	sun_light = [Vector3(1.0, 0.56, 0.26), Vector3(1.0, 0.36, 0.16), Vector3(1.0, 0.36, 0.16), Vector3(0.80, 0.90, 1.0), Vector3(1.0, 0.76, 0.50), Vector3(1.0, 0.93, 0.82)],
	sun_energy = [0.55, 0.0, 0.0, 0.03, 0.50, 0.55],
	ambient = [5.2, 5.4, 10.0, 7.2, 7.2, 7.2],
	sky_gain = [1.0, 1.25, 3.0, 1.0, 1.0, 1.0],
	# рассеянный свет: доля неба и ровный холодный цвет вместо остального
	ambient_sky = [0.55, 0.85, 0.9, 0.75, 0.65, 0.65],
	ambient_color = [Vector3(0.056, 0.058, 0.070), Vector3(0.050, 0.056, 0.070), Vector3(0.004, 0.004, 0.006), Vector3(0.052, 0.061, 0.074), Vector3(0.120, 0.130, 0.142), Vector3(0.215, 0.228, 0.242)],
	saturation = [0.86, 1.0, 1.0, 0.95, 0.92, 0.92],
	exposure = [1.20, 1.05, 1.1, 1.15, 1.20, 1.20],
	# туман: даль, низовые слои над полем и водой (плотность 1/м, толщина м, рваность 0..1)
	fog_far = [0.0010, 0.00050, 0.0014, 0.0017, 0.0012, 0.00055],
	fog_low = [0.0340, 0.0170, 0.0060, 0.0900, 0.0280, 0.0050],
	fog_height = [4.0, 5.5, 5.5, 5.0, 4.2, 4.0],
	fog_patch = [0.45, 0.40, 0.5, 0.25, 0.50, 0.60],
	low_cool = [Vector3(0.130, 0.108, 0.100), Vector3(0.075, 0.080, 0.100), Vector3(0.0075, 0.0068, 0.0080), Vector3(0.088, 0.101, 0.118), Vector3(0.175, 0.185, 0.195), Vector3(0.260, 0.272, 0.285)],
	low_warm = [Vector3(0.36, 0.145, 0.060), Vector3(0.080, 0.080, 0.098), Vector3(0.0080, 0.0068, 0.0076), Vector3(0.130, 0.136, 0.160), Vector3(0.33, 0.250, 0.185), Vector3(0.295, 0.295, 0.305)],
	# камера: свечение, виньетка, зерно
	glow = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
	vignette = [0.26, 0.26, 0.26, 0.26, 0.26, 0.26],
	grain = [0.022, 0.022, 0.022, 0.022, 0.022, 0.022],
}
## Ясный день, по одному числу на ключ: им заменяется всё, что выше, на долю Mood.sunny().
const CLEAR := {
	# небо
	cloud_dark = Vector3(0.300, 0.345, 0.410),
	cloud_light = Vector3(0.640, 0.615, 0.570),
	cloud_warm = Vector3(0.012, 0.011, 0.009),
	gap_near = Vector3(0.80, 0.68, 0.48), # ореол солнца
	gap_far = Vector3(0.340, 0.480, 0.680), # небо у горизонта
	gap_rim = Vector3.ONE,
	gap_height = 5.0,
	gap_width = 70.0,
	sun_color = Vector3(3.2, 2.75, 1.9),
	sun_edge = Vector3.ONE,
	murk = 0.0,
	haze_cool = Vector3(0.345, 0.450, 0.580),
	haze_warm = Vector3(0.500, 0.525, 0.550),
	ridge_dark = Vector3(0.125, 0.165, 0.215),
	ridge_warm = Vector3(0.165, 0.195, 0.230),
	ground = Vector3(0.110, 0.108, 0.100),
	veil = Vector3.ZERO,
	rift = Vector3(0.056, 0.146, 0.345), # синева над головой
	drops = Vector3(0.60, 0.56, 0.48),
	# свет
	sun_light = Vector3(1.0, 0.84, 0.62),
	sun_energy = 4.4,
	ambient = 2.4,
	sky_gain = 1.0,
	ambient_sky = 0.42,
	ambient_color = Vector3(0.255, 0.265, 0.285),
	saturation = 0.96,
	exposure = 1.05,
	# туман: в чистом воздухе только даль
	fog_far = 0.00022,
	fog_low = 0.0010,
	fog_height = 4.0,
	fog_patch = 0.60,
	air = 0.0004,
	low_cool = Vector3(0.345, 0.450, 0.580),
	low_warm = Vector3(0.500, 0.525, 0.550),
	# камера
	glow = 0.20,
	vignette = 0.13,
	grain = 0.015,
}
const CLEAR_SUN := Vector2(-112.0, 25.0) ## Азимут и высота солнца в ясный день, °: слева и чуть сзади, если ехать от начала дороги: освещено то, на что смотрим
const CAR_BOX := Transform3D(Vector3(1.2, 0, 0), Vector3(0, 1.12, 0), Vector3(0, 0, 2.4), Vector3(0, 1.24, 0)) ## Габарит машины от земли под ней
const DRIFT := 0.87 ## Какие облака перед камерой в начале, доли круга
const CLOUD_STEP := 0.1 ## Раз в столько секунд облака сдвигаются, на треть пикселя: после каждого сдвига отражения неба считаются заново
const SUN := Vector3(0.42, 0.155, -0.9) ## Откуда светит вечернее солнце
## Рассвет, утро, день: азимут и высота солнца, °. Восток — слева от дороги, вечернее солнце (25°) справа: поздней осенью дуга короткая.
const SUN_PATH: Array[Vector2] = [Vector2(-45.0, 3.0), Vector2(-26.0, 7.5), Vector2(-4.0, 25.0)]

var _drift := DRIFT
var _still := 0.0 ## Сколько секунд облака стоят
var _sharp := false
var lens := MoodLens.new()
var grade := MoodGrade.new()
var _now := {}
var _air: MoodAir
var _panel: MoodPanel

@onready var env_node: WorldEnvironment = $World
@onready var env: Environment = env_node.environment
@onready var sky: ShaderMaterial = env.sky.sky_material
@onready var sun: DirectionalLight3D = $Sun


func _enter_tree() -> void:
	Mood.live = true


func _exit_tree() -> void:
	_sharpen(false)
	Mood.live = false


func _ready() -> void:
	add_to_group(&"atmosphere")
	sky.set_shader_parameter(&"drift", _drift)
	add_child(Horizon.new())
	if Gfx.ultra:
		_air = MoodAir.new()
		add_child(_air)
		env.volumetric_fog_enabled = true
		_make_land_map()
		env_node.compositor = Compositor.new()
		env_node.compositor.compositor_effects = [lens]
		_reach_shadows()
		Prefs.changed.connect(_tune)
	else:
		_simplify()
	Mood.changed.connect(_apply)
	grade.changed.connect(func() -> void:
		if Mood.wetness != grade.values.wetness:
			Mood.wetness = grade.values.wetness
		Mood.shine = grade.values.shine
		_apply())
	# Сохранённые ручки — только в самой игре: снимки и пробы сцен от них не зависят
	if owner and owner == get_tree().current_scene:
		grade.restore()
	Mood.wetness = grade.values.wetness
	Mood.shine = grade.values.shine
	_apply()
	env.adjustment_color_correction = grade.lut


## Значение из таблицы для текущего времени.
func look(key: StringName) -> Variant:
	var i := int(Mood.time)
	var j := (i + 1) % 6
	var k := smoothstep(0.3 if i == Mood.NIGHT else 0.0, 1.0, Mood.time - i) # после ночи сперва переходит солнце
	var v: Variant = _between(LOOK[key][i], LOOK[key][j], k)
	var old: float = grade.values.old
	if old != 0.0 and PHOTO.has(key):
		v = lerp(v, _between(PHOTO[key][i], PHOTO[key][j], k), old)
	var sunny := Mood.sunny()
	return v if sunny == 0.0 else _between(v, CLEAR[key], sunny)


## Яркости разнятся в десятки раз и перемножаются (небо × рассеянный свет × экспозиция): идём по степеням, иначе посреди перехода вспышка.
func _between(a: Variant, b: Variant, k: float) -> Variant:
	if a is Vector3:
		return Vector3(_between(a.x, b.x, k), _between(a.y, b.y, k), _between(a.z, b.z, k))
	return a * pow(b / a, k) if a > 0.0 and b > 0.0 else lerpf(a, b, k)


## Откуда светит солнце. С запада на восток переходит, пока ночь и его не видно; днём идёт плавной дугой.
func sun_dir() -> Vector3:
	var west := SUN.normalized()
	var i := int(Mood.time)
	if i < Mood.NIGHT:
		return west
	var path: Array[Vector2] = [Vector2(rad_to_deg(atan2(west.x, -west.z)), rad_to_deg(asin(west.y)))]
	path.append_array(SUN_PATH)
	var f := Mood.time - i
	var at := path[i - Mood.NIGHT].lerp(path[(i - Mood.NIGHT + 1) % 4], smoothstep(0.0, 0.3 if i == Mood.NIGHT else 1.0, f))
	at = at.lerp(CLEAR_SUN, smoothstep(0.0, 0.6, Mood.sunny())) # пока свет ещё слабый: бег теней не виден
	var az := deg_to_rad(at.x)
	var el := deg_to_rad(at.y)
	return Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el))


## Панель цветокора: открыть или закрыть.
func toggle_panel() -> void:
	if is_panel_open():
		_panel.close()
	else:
		_panel = MoodPanel.new()
		_panel.grade = grade
		add_child(_panel)


## Potato: без вычислительных шейдеров — ни тумана в объёме, ни цветокора, ни воздуха у камеры. Дымка обычная, теней от солнца нет.
func _simplify() -> void:
	env.glow_enabled = false
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	sun.shadow_enabled = false


## Дымка того же тона, что у ultra, а ночью света больше: без фар и цветокора дорогу должно быть видно.
func _apply_simple() -> void:
	var c: Vector3 = (_now.haze_cool as Vector3).lerp(_now.haze_warm, 0.4) * _now.sky_gain
	env.fog_light_color = Color(c.x, c.y, c.z).linear_to_srgb()
	env.fog_density = _now.fog_far * 1.5
	env.ambient_light_energy *= lerpf(1.3, 2.5, Mood.dark()) + 5.0 * Mood.night()


func is_panel_open() -> bool:
	return is_instance_valid(_panel) and not _panel.is_queued_for_deletion()


## Ручки, которые правят сам мир, а не готовый кадр: солнце, облака, туман.
func _bend_look() -> void:
	var v := grade.values
	var dim := pow(2.0, 1.0 - v.gloom as float) # мрак: облака темнее и ниже
	for key: StringName in [&"cloud_light", &"cloud_warm", &"gap_far", &"haze_cool", &"low_cool", &"ambient_color"]:
		_now[key] *= lerpf(1.0, dim, 0.8)
	_now.gap_height *= lerpf(1.0, dim, 0.7)
	var warm: float = sqrt(v.sun)
	for key: StringName in [&"gap_near", &"haze_warm", &"low_warm", &"cloud_warm"]:
		_now[key] *= lerpf(1.0, warm, 0.7)
	_now.sun_color *= v.sun
	_now.sun_energy *= v.sun
	_now.fog_far *= v.fog
	_now.fog_low *= v.fog
	_now.air *= v.fog
	_now.exposure *= pow(2.0, v.brightness)
	_now.glow *= v.glow
	_now.vignette *= v.vignette
	_now.grain *= v.grain
	if grade.plain:
		_now.exposure = look(&"exposure")
		_now.saturation = 1.0
		_now.glow = 0.0
		_now.vignette = 0.0
		_now.grain = 0.0


func _apply() -> void:
	for key: StringName in LOOK:
		_now[key] = look(key)
	_bend_look()
	grade.bake()
	var sunny := Mood.sunny()
	sky.set_shader_parameter(&"clear", sunny)
	for key: StringName in LOOK:
		if key.begins_with("cloud") or key.begins_with("gap") or key.begins_with("haze") or key.begins_with("ridge") or key in [&"ground", &"sun_color", &"sun_edge", &"murk", &"veil", &"rift"]:
			sky.set_shader_parameter(key, _now[key])
	var c: Vector3 = _now.sun_light
	sun.light_color = Color(c.x, c.y, c.z).linear_to_srgb()
	# Солнце гаснет раньше неба, а его блик на воде — ещё раньше
	var dir := sun_dir()
	sun.look_at_from_position(Vector3.ZERO, -dir)
	sky.set_shader_parameter(&"sun_dir", dir)
	lens.sun = dir
	var left := 1.0 - smoothstep(0.0, 1.0, Mood.time) if Mood.time < Mood.NIGHT else 1.0
	sun.light_energy = _now.sun_energy * left
	var gleam := 0.25 if Mood.time < Mood.NIGHT else lerpf(0.0, 0.25, smoothstep(5.0, 6.0, Mood.time)) # утром и днём блика нет: асфальт под низким солнцем блестел бы
	sun.light_specular = gleam * left * left * (1.0 - sunny) # ясным днём бликов на дороге тоже нет
	_sharpen(sunny > 0.0)
	sun.visible = sun.light_energy > 0.001
	env.background_energy_multiplier = _now.sky_gain
	env.volumetric_fog_density = _now.air
	env.tonemap_exposure = _now.exposure
	var a: Vector3 = _now.ambient_color
	env.ambient_light_color = Color(a.x, a.y, a.z).linear_to_srgb()
	env.ambient_light_sky_contribution = _now.ambient_sky
	env.adjustment_saturation = _now.saturation
	env.glow_intensity = _now.glow
	lens.vignette = _now.vignette
	if _air:
		_air.grain.set_shader_parameter(&"amount", _now.grain)
		_air.light = _now.drops
		_air.sun = dir
	env.ambient_light_energy = _now.ambient
	lens.night = Mood.night()
	lens.haze = PackedVector3Array([_now.haze_cool, _now.haze_warm, _now.low_cool, _now.low_warm])
	for i in 4:
		lens.haze[i] *= _now.sky_gain
	if not Gfx.ultra:
		_apply_simple()
	lens.amount = Vector4(_now.fog_far, _now.fog_low, _now.fog_height, _now.fog_patch)


## Тени ясного дня: чётче и дальше. В пасмурную погоду — прежние, они дешевле.
func _sharpen(on: bool) -> void:
	if on == _sharp or not Gfx.ultra:
		return
	_sharp = on
	Gfx.size_shadows(on)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if on else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_blend_splits = on
	sun.light_angular_distance = 0.25 if on else 0.8
	_reach_shadows()


func _reach_shadows() -> void:
	sun.directional_shadow_max_distance = (170.0 if _sharp else 130.0) * Gfx.shadows().far


## Ручка «Тени» действует и в ясный день, и в пасмурный.
func _tune(key: StringName) -> void:
	if key == &"shadows":
		Gfx.size_shadows(_sharp)
		_reach_shadows()


func _process(delta: float) -> void:
	if not Gfx.ultra: # облака стоят: иначе свет неба пересчитывался бы каждый кадр
		return
	_still += delta
	if _still > CLOUD_STEP:
		_drift += _still / 2600.0
		_still = 0.0
		sky.set_shader_parameter(&"drift", _drift)
	lens.step = delta
	lens.shift += Vector2(1.6, 0.7) * delta
	if Mood.car:
		lens.car = Mood.car_at() * CAR_BOX
	# В кабине смаз слабее
	lens.shutter = 0.003 if Mood.inside else 0.006
	lens.shutter *= grade.values.blur
	lens.limit = 0.013 * minf(grade.values.blur, 1.5)


## Сглаженная карта для тумана: ячейка 16 м, высота и лес.
func _make_land_map() -> void:
	var h := Land.height_map.get_image()
	var m := Land.mask_map.get_image()
	var size := Vector2i(Land.nx / 8, Land.nz / 8)
	h.resize(size.x, size.y, Image.INTERPOLATE_TRILINEAR)
	m.resize(size.x, size.y, Image.INTERPOLATE_TRILINEAR)
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGF)
	for y in size.y:
		for x in size.x:
			img.set_pixel(x, y, Color(h.get_pixel(x, y).r, m.get_pixel(x, y).r, 0))
	lens.land = ImageTexture.create_from_image(img)
	var r := Land.rect()
	lens.land_rect = Vector4(r.position.x, r.position.y, r.size.x, r.size.y)
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.012
	n.fractal_octaves = 4
	n.domain_warp_enabled = true
	n.domain_warp_amplitude = 25.0
	lens.noise = ImageTexture.create_from_image(n.get_seamless_image(256, 256))
