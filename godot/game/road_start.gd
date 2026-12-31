extends Node3D
## Начало поездки на дороге: машина, игроки и склад на стоянке (Land.LOT). Координаты детей — в осях дороги (-Z вперёд, +X вправо),
## высоту узел ставит сам: у каждой подставки своя, стоянка чуть наклонена.

const SINK := 0.03 ## На столько утоплено в землю: под краем не видно щели, м

@export var at := 75.0 ## Путь по дороге от начала, м


func _ready() -> void:
	global_transform = Land.road_at(at)
	for c: Node3D in find_children("*", "Node3D", false):
		if c.position.x > Land.ROAD_HALF:
			var p := c.global_position
			c.global_position.y = Land.height(p.x, p.z) - SINK
