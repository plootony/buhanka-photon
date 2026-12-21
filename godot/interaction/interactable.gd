class_name Interactable
extends Area3D
## Точка взаимодействия (дверь, сиденье, предмет, другой игрок).
## Сама ничего не меняет: спрашивает у обработчика (target), что можно сделать, и передаёт ему выбранное,
## а тот уже решает, кого спросить по сети.
## Обработчик реализует:
##   get_actions(player, interactable) -> Array   словари из action_hold.gd, make()
##   perform(player, interactable, id: StringName)

@export var action: StringName = &"use"
## Номер двери, сиденья или детали у обработчика.
@export var index := 0
## Доп. параметр. Для двери: номер сиденья, куда она ведёт сразу (-1 — в салон).
@export var param := -1
@export var target_path: NodePath = ^".."


func _ready() -> void:
	collision_layer = Net.LAYER_INTERACT
	collision_mask = 0
	monitoring = false


func get_target() -> Node:
	return get_node_or_null(target_path)


func get_actions(player: Node) -> Array:
	var t := get_target()
	return t.get_actions(player, self) if t and t.has_method("get_actions") else []


func perform(player: Node, id: StringName) -> void:
	var t := get_target()
	if t and t.has_method("perform"):
		t.perform(player, self, id)
