extends Node
## Пасмурный осенний день: дымка и свет. Gfx.setup_world() в ultra ставит свои, поэтому наши числа идут после неё.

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
	if Gfx.ultra:
		# С временным сглаживанием рябь вчетверо меньше, а MSAA хватает 2×: 4× медленнее, а разницы не видно
		get_viewport().use_taa = true
		get_viewport().msaa_3d = Viewport.MSAA_2X
	elif _was < Viewport.MSAA_4X:
		get_viewport().msaa_3d = Viewport.MSAA_4X
	var env := (get_parent().get_node(^"WorldEnvironment") as WorldEnvironment).environment
	env.fog_enabled = true
	env.fog_light_color = Color(0.60, 0.62, 0.63)
	env.fog_density = 0.0045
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
