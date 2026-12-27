class_name ForestAir
extends Node
## Пасмурный осенний день: дымка и свет. Gfx.setup_world() в ultra ставит свои, поэтому наши числа идут после неё.

@export var haze := 0.0045 ## Плотность дымки
@export var haze_color := Color(0.60, 0.62, 0.63)

@export var smooth := Viewport.MSAA_4X ## Сглаживание там, где нет временного
@export var soft := true ## Временное сглаживание (TAA) в ultra

var _was := Viewport.MSAA_DISABLED
var _was_taa := false


func _exit_tree() -> void:
	get_viewport().msaa_3d = _was
	get_viewport().use_taa = _was_taa


func _ready() -> void:
	get_parent().ready.connect(apply, CONNECT_ONE_SHOT)


func apply() -> void:
	# Ветки, хвоя и трава без сглаживания мерцают. Всё это только на время леса: уходя, возвращаем как было
	_was = get_viewport().msaa_3d
	_was_taa = get_viewport().use_taa
	if Gfx.ultra and soft:
		# С временным сглаживанием рябь вчетверо меньше, а MSAA хватает 2×: 4× медленнее, а разницы не видно
		get_viewport().use_taa = true
		get_viewport().msaa_3d = Viewport.MSAA_2X
	elif _was < smooth:
		get_viewport().msaa_3d = smooth
	var env := (get_parent().get_node(^"WorldEnvironment") as WorldEnvironment).environment
	env.fog_enabled = true
	env.fog_light_color = haze_color
	env.fog_density = haze
	env.fog_sky_affect = 0.0
	# Тени гаснут далеко, уже в дымке: ближе их появление бросается в глаза. Ближний слой до 22 м — чёткий, дальний — остальное
	var view: ForestView = get_parent().find_children("*", "ForestView", true, false)[0]
	for sun: DirectionalLight3D in get_parent().find_children("*", "DirectionalLight3D"):
		var far := view.set_sun(sun.global_basis.z)
		if far > 0.0:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = far
			sun.directional_shadow_split_1 = 22.0 / far
			sun.directional_shadow_fade_start = 0.6
