extends Node
## Автолоад Gfx: графика potato (слабый ПК) или ultra (всё на максимум).
##
## Рендерер Godot выбирает при запуске, поэтому ultra — это файл override.cfg рядом с project.godot
## (в собранной игре — рядом с исполняемым файлом): Godot сам накладывает его на настройки проекта.
## Переключение записывает или удаляет этот файл и перезапускает игру.
## Остальное (тени, эффекты, полные модели) включают сцены, когда видят Gfx.ultra.

const LIGHT_MODELS := "res://vehicle/model/"
const CAR_LAYER := 2 ## Слой отрисовки машины: по нему mirror_world отличает её от мира вокруг
const FULL_MODELS := "res://vehicle/model_ultra/" ## Их может не быть: собираются tools/build_*.py -- full

## Настройки проекта, которые отличаются в ultra.
const ULTRA := {
	"graphics/ultra": true,
	"application/run/max_fps": 0,  # частоту держит vsync
	"display/window/size/window_width_override": 1920,
	"display/window/size/window_height_override": 1080,
	"display/window/stretch/mode": "canvas_items",  # 3D в разрешении окна, а не в 720p
	"display/window/stretch/aspect": "expand",
	"rendering/renderer/rendering_method": "forward_plus",
	"rendering/textures/default_filters/anisotropic_filtering_level": 4,
	"rendering/anti_aliasing/quality/msaa_3d": 2,
	"rendering/anti_aliasing/quality/use_debanding": true,
	"rendering/lights_and_shadows/directional_shadow/size": 8192,
	"rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality": 4,
	"rendering/environment/ssao/quality": 3,
	"rendering/environment/ssao/half_size": false,
	"rendering/environment/ssil/quality": 3,
	"rendering/mesh_lod/lod_change/threshold_pixels": 0.5,
	"rendering/reflections/reflection_atlas/reflection_count": 4,  # проб всего две (mirror_world), а место в видеопамяти занимают все
}

var ultra := false

var _models := {}  # держим полные модели в памяти, чтобы машина не подвисала при появлении


func _ready() -> void:
	ultra = ProjectSettings.get_setting("graphics/ultra", false)
	if ultra and has_full_models():
		for file in ResourceLoader.list_directory(FULL_MODELS):
			if file.ends_with(".res"):
				ResourceLoader.load_threaded_request(FULL_MODELS + file)


func has_full_models() -> bool:
	return ResourceLoader.exists(FULL_MODELS + "body.res")


## Полная модель вместо лёгкой, если включена ultra и полная собрана. Размеры для физики берите у лёгкой:
## у игроков с разной графикой физика должна совпадать.
func mesh(light: Mesh) -> Mesh:
	if not ultra or light == null or not light.resource_path.begins_with(LIGHT_MODELS):
		return light
	var path := FULL_MODELS + light.resource_path.get_file()
	if not _models.has(path):
		if not ResourceLoader.exists(path):
			return light
		var asked := ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
		_models[path] = ResourceLoader.load_threaded_get(path) if asked else load(path)
	return _models[path]


## Заменить лёгкие модели на полные у всех мешей внутри узла.
func upgrade(root: Node) -> void:
	if ultra:
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D"):
			mi.mesh = mesh(mi.mesh)


## Свет и эффекты сцены.
func setup_world(env: Environment, sun: DirectionalLight3D) -> void:
	if not ultra:
		return
	sun.shadow_enabled = true
	sun.light_angular_distance = 0.5  # край тени размывается с расстоянием, как у настоящего солнца
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 140.0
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


## Отражённый свет в салоне: с тенями солнце туда почти не попадает, и мотора не видно.
## Лампы внутри кузова и без теней: наружные стенки повёрнуты от них и не светятся.
func light_cabin(car: Node3D) -> void:
	if not ultra:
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


## Лак кузова отражает землю и горизонт вокруг, а не одно небо. Снимок делается над крышей и без самой машины; в движении обновляется сам,
## по одной стороне за кадр. Вторая проба, внутри кузова, пустая: в салоне остаётся прежнее отражение неба.
func mirror_world(car: Node3D) -> void:
	if not ultra:
		return
	for node: VisualInstance3D in car.find_children("*", "VisualInstance3D", true, false):
		if not node is Light3D:
			node.layers = CAR_LAYER
	var outer := ReflectionProbe.new()
	outer.size = Vector3(7, 6, 8)
	outer.position = Vector3(0, 1.6, 0)
	outer.origin_offset = Vector3(0, 0.9, 0)
	outer.max_distance = 150.0
	outer.cull_mask = ~CAR_LAYER & 0xFFFFF
	outer.enable_shadows = false
	outer.blend_distance = 0.5
	var inner := ReflectionProbe.new()
	inner.size = Vector3(1.7, 1.26, 3.8)
	inner.position = Vector3(0, 1.42, 0)
	inner.cull_mask = 0
	inner.blend_distance = 0.02
	for probe: ReflectionProbe in [outer, inner]:
		probe.reflection_mask = CAR_LAYER
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		car.add_child(probe)


## Выбрать графику и перезапустить игру. Возвращает текст ошибки или пусто.
func switch_to(want_ultra: bool) -> String:
	var path := override_path()
	if want_ultra:
		var cfg := ConfigFile.new()
		for key: String in ULTRA:
			var cut := key.find("/")
			cfg.set_value(key.left(cut), key.substr(cut + 1), ULTRA[key])
		var err := cfg.save(path)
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
