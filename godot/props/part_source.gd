class_name PartSource
extends StaticBody3D
## Подставка склада с новой деталью: её берут пустыми руками, а старую такую же сюда сдают. Запас не кончается.
## По сети ничего не шлёт: деталь создаёт тот, кто берёт, и убирает тот, кто сдаёт, — она у него в руках.

const ActionHold := preload("res://interaction/action_hold.gd")
const PartScene := preload("res://parts/car_part.tscn")

@export var part := Bukhanka.Part.ENGINE


func _ready() -> void:
	var unit := Bukhanka.unit_index(part)
	var light := CarPart.UNIT_MESHES[unit]
	var box := light.get_aabb()
	var model := $Model as MeshInstance3D
	model.mesh = Gfx.mesh(light)
	model.position -= model.basis * Vector3(box.get_center().x, box.position.y, box.get_center().z)
	($Model/Fan as Node3D).visible = part == Bukhanka.Part.ENGINE
	($Model/Fan as MeshInstance3D).mesh = Gfx.mesh(CarPart.FAN_MESH)
	var title: String = Bukhanka.UNITS[unit][0]
	($Label as Label3D).text = title.left(1).to_upper() + title.substr(1)


func get_actions(player: Node, it: Interactable) -> Array:
	var held := player.net_held as Node
	var time := Bukhanka.work_time(part)
	if _is_same(held):
		return [ActionHold.make(&"return", ActionHold.USE, "сдать %s" % held.display_name, time, "", it)]
	return [ActionHold.make(&"take", ActionHold.USE, "взять %s" % Bukhanka.UNITS[Bukhanka.unit_index(part)][0], time, "Руки заняты" if held else "", it)]


func perform(player: Node, _it: Interactable, id: StringName) -> void:
	var spawner := get_tree().get_first_node_in_group(&"spawner")
	var held := player.net_held as Node
	if id == &"return" and _is_same(held) and held.sync.has_authority():
		player.net_held = null
		spawner.despawn(held)
	elif id == &"take" and held == null:
		var item: CarPart = spawner.spawn(PartScene)
		item.net_part = part
		item.net_state = CarPart.new_state(part)
		item.net_look = 0
		item.global_transform = player.hand_transform()
		item.deliver(player.player_id())


func _is_same(held: Node) -> bool:
	return held is CarPart and held.net_part == part
