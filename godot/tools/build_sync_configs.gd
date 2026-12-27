extends SceneTree
## Создаёт списки сетевых свойств (FusionReplicationConfig) для всех сетевых сцен.
## Добавили новое net_-свойство — допишите сюда и запустите:
##   godot --headless --path godot -s res://tools/build_sync_configs.gd

const NONE := 0

## Интерполяция свойств (Lerp, Angle) в Fusion 3.0.0 у нас не работает: значения не доходят
## до других клиентов. Поэтому везде NONE, а сглаживаем сами (см. player.gd, _smooth_remote).
## Не используйте здесь свойства типа Node: null при спавне — и они не реплицируются.
## имя свойства, интерполяция, размер массива (0 — не массив)
const CONFIGS := {
	"res://player/player_sync.tres": [
		["net_vehicle_id", NONE, 0], ["net_world_pos", NONE, 0], ["net_local_pos", NONE, 0],
		["net_yaw", NONE, 0], ["net_pitch", NONE, 0], ["net_seat", NONE, 0],
		["net_nickname", NONE, 0], ["net_crouch", NONE, 0], ["net_push", NONE, 0],
	],
	"res://vehicle/bukhanka_sync.tres": [
		["net_vid", NONE, 0], ["net_steer", NONE, 0], ["net_throttle", NONE, 0], ["net_brake", NONE, 0],
		["net_seats", NONE, 4], ["net_doors", NONE, 0], ["net_parts", NONE, 0], ["net_tires", NONE, 0],
		["net_travel", NONE, 0], ["net_omega", NONE, 0], ["net_drive", NONE, 0], ["net_dirt", NONE, 0],
		["net_engine", NONE, 0], ["net_pour", NONE, 0], ["net_wear", NONE, 0], ["net_extra", NONE, 0],
	],
	"res://items/item_sync.tres": [
		["net_holder_id", NONE, 0], ["net_vehicle_id", NONE, 0],
		["net_local_pos", NONE, 0], ["net_local_rot", NONE, 0],
		["net_fluid", NONE, 0], ["net_amount", NONE, 0],
	],
	"res://props/barrel_sync.tres": [["net_ready", NONE, 0]],
	"res://parts/part_sync.tres": [
		["net_holder_id", NONE, 0], ["net_vehicle_id", NONE, 0],
		["net_local_pos", NONE, 0], ["net_local_rot", NONE, 0], ["net_part", NONE, 0], ["net_state", NONE, 0],
	],
}


func _init() -> void:
	for path: String in CONFIGS:
		var cfg := FusionReplicationConfig.new()
		for p: Array in CONFIGS[path]:
			var np := NodePath(".:" + p[0])
			if p[2] > 0:
				cfg.add_array_property(np, p[2])
			else:
				cfg.add_property(np)
			var i := cfg.find_property_index(np)
			cfg.set_property_interpolate(i, p[1])
			if p[2] > 0:
				cfg.set_property_element_type(i, TYPE_INT)
		print(path, " err=", ResourceSaver.save(cfg, path), " n=", cfg.get_property_count())
	quit()
