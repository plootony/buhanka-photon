class_name Interactable
extends Area3D
## Точка взаимодействия (дверь, сиденье, предмет, другой игрок).
## Сама ничего не меняет: передаёт нажатие обработчику (target),
## а тот уже решает, кого спросить по сети.
## Обработчик реализует:
##   get_prompt_for(player, interactable) -> String
##   interact(player, interactable, alt: bool)

@export var action: StringName = &"use"
## Номер двери, сиденья или детали у обработчика.
@export var index := 0
## Доп. параметр. Для двери: номер сиденья, куда она ведёт сразу (-1 — в салон).
@export var param := -1
@export var target_path: NodePath = ^".."
@export var prompt := "E — использовать"


func _ready() -> void:
	collision_layer = Net.LAYER_INTERACT
	collision_mask = 0
	monitoring = false


func get_target() -> Node:
	return get_node_or_null(target_path)


func get_prompt(player: Node) -> String:
	var t := get_target()
	if t and t.has_method("get_prompt_for"):
		return t.get_prompt_for(player, self)
	return prompt


func interact(player: Node, alt: bool) -> void:
	var t := get_target()
	if t and t.has_method("interact"):
		t.interact(player, self, alt)
