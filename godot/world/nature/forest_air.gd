class_name ForestAir
extends Node
## Пасмурный осенний день: дымка и свет. Gfx.setup_world() в ultra ставит свои, поэтому наши числа идут после неё.

@export var haze := 0.0045 ## Плотность дымки
@export var haze_color := Color(0.60, 0.62, 0.63)


func _ready() -> void:
	get_parent().ready.connect(apply, CONNECT_ONE_SHOT)


func apply() -> void:
	var env := (get_parent().get_node(^"WorldEnvironment") as WorldEnvironment).environment
	env.fog_enabled = true
	env.fog_light_color = haze_color
	env.fog_density = haze
	env.fog_sky_affect = 0.0
	# Тени деревьев дальше 45 м не бросаются: четыре слоя на 140 м не нужны, двух хватает, и они чётче
	for sun: DirectionalLight3D in get_parent().find_children("*", "DirectionalLight3D"):
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 60.0
