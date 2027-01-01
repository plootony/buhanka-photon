extends Node
## Автолоад Gfx: графика potato (слабый ПК) или ultra (всё на максимум).
##
## Рендерер Godot выбирает при запуске, поэтому ultra — это файл override.cfg рядом с project.godot
## (в собранной игре — рядом с исполняемым файлом): Godot сам накладывает его на настройки проекта.
## Переключение записывает или удаляет этот файл и перезапускает игру.
## Остальное (тени, эффекты, полные модели) включают сцены, когда видят Gfx.ultra.

const LIGHT_MODELS := "res://vehicle/model/"
const FULL_MODELS := "res://vehicle/model_ultra/" ## Их может не быть: собираются tools/build_*.py -- full

## Настройки проекта, которые отличаются в ultra.
const ULTRA := {
	"graphics/ultra": true,
	"graphics/ultra_version": 2,  # поменялись числа ниже — прибавьте единицу: старый override.cfg игра перепишет сама
	"application/run/max_fps": 0,  # частоту держит vsync
	"display/window/size/window_width_override": 1920,
	"display/window/size/window_height_override": 1080,
	"display/window/stretch/mode": "canvas_items",  # 3D в разрешении окна, а не в 720p
	"display/window/stretch/aspect": "expand",
	"rendering/renderer/rendering_method": "forward_plus",
	"rendering/textures/default_filters/anisotropic_filtering_level": 4,
	"rendering/anti_aliasing/quality/msaa_3d": 0,  # края сглаживает TAA, под него сделаны трава, лес и отражения
	"rendering/anti_aliasing/quality/use_taa": true,
	"rendering/anti_aliasing/quality/use_debanding": true,
	"rendering/lights_and_shadows/directional_shadow/size": 2048,
	"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality": 2,
	"rendering/lights_and_shadows/positional_shadow/atlas_16_bits": false,  # иначе в свете фар по асфальту бежит рябь
}

## Ручка «Тени»: во сколько раз больше карта солнца, докуда тени, м, докуда самые чёткие, м, сколько проб на мягкий край. Средние — как в ULTRA.
const SHADOWS: Array[Dictionary] = [
	{size = 0.5, far = 70.0, near = 20.0, soft = RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW},
	{size = 1.0, far = 100.0, near = 16.0, soft = RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	{size = 2.0, far = 130.0, near = 10.0, soft = RenderingServer.SHADOW_QUALITY_SOFT_LOW},
]
const SUN_BACK := 70.0 ## Сколько метров к солнцу от кадра ещё бросает тень: при 20 кроны выпадали, и у машины от них оставались светлые дыры
const SUN_MAP_MAX := 4096 ## Больше — вид тот же, а кадр дольше на миллисекунду

var ultra: bool = ProjectSettings.get_setting("graphics/ultra", false) ## Известно сразу, а не в _ready: главная сцена создаётся раньше него

var _models := {} ## Имя файла → полная модель. Все сразу в памяти, чтобы машина не подвисала при появлении
var _sun: DirectionalLight3D ## Солнце полигона
var _warmed := false


func _ready() -> void:
	if ultra and DisplayServer.get_name() != "headless" and ProjectSettings.get_setting("graphics/ultra_version", 1) != ULTRA["graphics/ultra_version"]:
		_refresh()
	Prefs.changed.connect(_tune)
	if ultra:
		RenderingServer.environment_glow_set_use_bicubic_upscale(false) # на вид то же, а свечение вдвое дешевле
	if ultra and has_full_models():
		# Не load_threaded_request: у моделей общие материалы, и потоки загрузчика Godot изредка ждали друг друга вечно. Да и быстрее не было
		for file in ResourceLoader.list_directory(FULL_MODELS):
			if file.ends_with(".res"):
				_models[file] = load(FULL_MODELS + file)


func has_full_models() -> bool:
	return ResourceLoader.exists(FULL_MODELS + "body.res")


## Полная модель вместо лёгкой, если включена ultra и полная собрана. Размеры для физики берите у лёгкой:
## у игроков с разной графикой физика должна совпадать.
func mesh(light: Mesh) -> Mesh:
	if not ultra or light == null or not light.resource_path.begins_with(LIGHT_MODELS):
		return light
	return _models.get(light.resource_path.get_file(), light)


## Заменить лёгкие модели на полные у всех мешей внутри узла.
func upgrade(root: Node) -> void:
	if ultra:
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D"):
			mi.mesh = mesh(mi.mesh)


## Собрать заранее шейдеры деталей и канистр, какими их рисует список лежащих предметов: исчезающими вдали. Иначе при пустом кеше
## первая улёгшаяся на землю деталь останавливала игру на полторы секунды. Копии лежат под машиной: спрятанное Godot не собирает.
func warm(car: Node3D, parts: Array[Node]) -> void:
	if _warmed or not ultra or DisplayServer.get_name() == "headless":
		return
	_warmed = true
	var hold := Node3D.new()
	hold.position.y = -30.0
	var can := MeshInstance3D.new() # канистры и бочки — простые фигуры с обычным материалом
	can.mesh = BoxMesh.new()
	can.material_override = StandardMaterial3D.new()
	hold.add_child(can)
	for part in parts:
		for m: MeshInstance3D in part.find_children("*", "MeshInstance3D"):
			var copy := MeshInstance3D.new()
			copy.mesh = m.mesh
			copy.material_overlay = m.material_overlay
			for i in m.get_surface_override_material_count():
				copy.set_surface_override_material(i, m.get_surface_override_material(i))
			hold.add_child(copy)
	for copy: MeshInstance3D in hold.get_children():
		copy.visibility_range_end = 500.0
		copy.visibility_range_end_margin = 8.0
		copy.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	car.add_child(hold)
	await get_tree().create_timer(1.0).timeout
	if is_instance_valid(hold):
		hold.queue_free()


## Пачка одинаковых предметов, 16 чисел на каждый: матрица по строкам и свои данные (INSTANCE_CUSTOM).
## OpenGL без цвета пачки портит цвет вершин, поэтому в potato добавляется белый.
func batch(model: Mesh, data: PackedFloat32Array) -> MultiMesh:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_custom_data = true
	m.use_colors = not ultra
	m.mesh = model
	m.instance_count = data.size() / 16
	if ultra:
		m.buffer = data
		return m
	var wide := PackedFloat32Array()
	wide.resize(data.size() / 16 * 20)
	wide.fill(1.0)
	var to := 0
	for i in data.size():
		wide[to] = data[i]
		to += 5 if i % 16 == 11 else 1
	m.buffer = wide
	return m


## Пачка одинаковых предметов по их местам. Узел стоит у первого: числа от него точнее, чем от начала карты.
func batch_at(model: Mesh, places: Array) -> MultiMeshInstance3D:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.mesh = model
	m.instance_count = places.size()
	var node := MultiMeshInstance3D.new()
	node.multimesh = m
	node.position = places[0].origin
	for i in places.size():
		m.set_instance_transform(i, Transform3D(places[i].basis, places[i].origin - node.position))
	return node


## Свет и эффекты сцены.
func setup_world(env: Environment, sun: DirectionalLight3D) -> void:
	if not ultra:
		return
	sun.shadow_enabled = true
	sun.light_angular_distance = 0.5  # край тени размывается с расстоянием, как у настоящего солнца
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	_sun = sun
	reach_shadows(_sun)
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.2
	env.ambient_light_color = Color(0.78, 0.75, 0.7)  # тени без синевы
	env.ambient_light_sky_contribution = 0.6
	env.ssil_enabled = true
	env.ssr_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.02
	env.fog_enabled = true
	env.fog_density = 0.0006
	env.fog_light_color = Color(0.72, 0.77, 0.8)
	env.fog_sky_affect = 0.0


func shadows() -> Dictionary:
	return SHADOWS[Prefs.value(&"shadows")]


## Карта теней солнца; sharp — вдвое подробнее, для ясного дня.
func size_shadows(sharp := false) -> void:
	var size := roundi(ULTRA["rendering/lights_and_shadows/directional_shadow/size"] * shadows().size) * (2 if sharp else 1)
	RenderingServer.directional_shadow_atlas_set_size(mini(size, SUN_MAP_MAX), true)


## Дальность теней и границы каскадов: из четырёх каждый следующий длиннее прежнего в одно и то же число раз.
func reach_shadows(sun: DirectionalLight3D) -> void:
	var near: float = shadows().near / shadows().far
	sun.directional_shadow_max_distance = shadows().far
	sun.directional_shadow_pancake_size = SUN_BACK
	if sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS:
		sun.directional_shadow_split_1 = 0.15
		return
	sun.directional_shadow_split_1 = near
	sun.directional_shadow_split_2 = pow(near, 2.0 / 3.0)
	sun.directional_shadow_split_3 = pow(near, 1.0 / 3.0)


func _tune(key: StringName) -> void:
	if key != &"shadows" or not ultra:
		return
	size_shadows()
	RenderingServer.directional_soft_shadow_filter_set_quality(shadows().soft)
	if is_instance_valid(_sun):
		reach_shadows(_sun)


## Отражённый свет в салоне полигона (у дороги свет в кабине свой, vehicle/car_lights.gd): с тенями солнце туда почти не попадает, и мотора не видно.
## Лампы внутри кузова и без теней: наружные стенки повёрнуты от них и не светятся.
func light_cabin(car: Node3D) -> void:
	if not ultra or Mood.live:
		return
	for at: Vector3 in [Vector3(0, 1.85, 1.15), Vector3(0, 1.9, -0.9)]:
		var lamp := OmniLight3D.new()
		lamp.position = at
		lamp.light_color = Color(0.95, 0.97, 1.0)
		lamp.light_energy = 0.9
		lamp.light_specular = 0.1
		lamp.omni_range = 2.4
		lamp.omni_attenuation = 0.7
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 25.0
		lamp.distance_fade_length = 10.0
		car.add_child(lamp)


## override.cfg записан прежней версией игры: пишем заново, а что можно, ставим сразу, без перезапуска.
func _refresh() -> void:
	var err := _write_ultra()
	if err != OK:
		push_warning("override.cfg старый, обновить не удалось: %s" % error_string(err))
	var root := get_tree().root
	root.msaa_3d = ULTRA["rendering/anti_aliasing/quality/msaa_3d"]
	root.use_taa = ULTRA["rendering/anti_aliasing/quality/use_taa"]
	root.use_debanding = ULTRA["rendering/anti_aliasing/quality/use_debanding"]
	root.positional_shadow_atlas_16_bits = ULTRA["rendering/lights_and_shadows/positional_shadow/atlas_16_bits"]
	root.mesh_lod_threshold = 1.0
	RenderingServer.directional_shadow_atlas_set_size(ULTRA["rendering/lights_and_shadows/directional_shadow/size"], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(ULTRA["rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"])


func _write_ultra() -> Error:
	var cfg := ConfigFile.new()
	for key: String in ULTRA:
		var cut := key.find("/")
		cfg.set_value(key.left(cut), key.substr(cut + 1), ULTRA[key])
	return cfg.save(override_path())


## Выбрать графику и перезапустить игру. Возвращает текст ошибки или пусто.
func switch_to(want_ultra: bool) -> String:
	var path := override_path()
	if want_ultra:
		var err := _write_ultra()
		if err != OK:
			return "не удалось записать %s (%s)" % [path, error_string(err)]
	elif FileAccess.file_exists(path):
		var err := DirAccess.remove_absolute(path)
		if err != OK:
			return "не удалось удалить %s (%s)" % [path, error_string(err)]
	var args := PackedStringArray()
	if not OS.has_feature("template"):  # запущено из редактора или из папки проекта
		args = ["--path", ProjectSettings.globalize_path("res://")]
	OS.set_restart_on_exit(true, args)
	get_tree().quit()
	return ""


static func override_path() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("override.cfg")
	return ProjectSettings.globalize_path("res://override.cfg")
