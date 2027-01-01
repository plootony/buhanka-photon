extends SceneTree
## Создаёт списки сетевых свойств (FusionReplicationConfig) для всех сетевых сцен.
## Добавили новое net_-свойство — допишите сюда и запустите:
##   godot --headless --path godot -s res://tools/build_sync_configs.gd

## Интерполяция свойств (Lerp, Angle) в Fusion 3.0.0 у нас не работает: значения не доходят
## до других клиентов. Поэтому везде None, а сглаживаем сами (см. player.gd, _smooth_remote).
## Не используйте здесь свойства типа Node: null при спавне — и они не реплицируются.
const CONFIGS := {
	"res://player/player_sync.tres": [
		"net_vehicle_id", "net_world_pos", "net_local_pos", "net_yaw", "net_pitch", "net_seat", "net_nickname", "net_crouch", "net_push",
	],
	"res://vehicle/bukhanka_sync.tres": [
		"net_vid", "net_steer", "net_throttle", "net_brake", "net_seats", "net_doors", "net_parts", "net_tires", "net_travel", "net_omega",
		"net_drive", "net_dirt", "net_engine", "net_pour", "net_wear", "net_extra", "net_looks", "net_lights",
	],
	"res://items/item_sync.tres": ["net_holder_id", "net_vehicle_id", "net_local_pos", "net_local_rot", "net_fluid", "net_amount", "net_row"],
	"res://items/table_sync.tres": ["net_rev"],
	"res://props/barrel_sync.tres": ["net_ready"],
	"res://game/sky_clock_sync.tres": ["net_time", "net_clear"],
	"res://parts/part_sync.tres": ["net_holder_id", "net_vehicle_id", "net_local_pos", "net_local_rot", "net_part", "net_state", "net_look", "net_row"],
}
const ARRAYS := {"net_seats": 4, "net_looks": 22} ## Массивы целых и их размер


func _init() -> void:
	for path: String in CONFIGS:
		var cfg := FusionReplicationConfig.new()
		for p: String in CONFIGS[path]:
			var np := NodePath(".:" + p)
			if ARRAYS.has(p):
				cfg.add_array_property(np, ARRAYS[p])
			else:
				cfg.add_property(np)
			var i := cfg.find_property_index(np)
			cfg.set_property_interpolate(i, 0)
			if ARRAYS.has(p):
				cfg.set_property_element_type(i, TYPE_INT)
		print(path, " err=", ResourceSaver.save(cfg, path), " n=", cfg.get_property_count())
	quit()
