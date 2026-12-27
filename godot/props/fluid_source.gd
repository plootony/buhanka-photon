class_name FluidSource
extends StaticBody3D
## Неподвижная бочка с бензином, водой или маслом: из неё наполняют канистры, она не кончается.
## По сети ничего не шлёт: меняется только канистра, а она у того, кто её держит.

const ActionHold := preload("res://interaction/action_hold.gd")

@export var fluid := Canister.Fluid.FUEL


func _ready() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Canister.COLORS[fluid]
	($Mesh as MeshInstance3D).material_override = paint
	($Label as Label3D).text = Canister.NAMES[fluid].capitalize()


func get_actions(player: Node, it: Interactable) -> Array:
	var can := player.net_held as Canister
	if can == null:
		return [ActionHold.note("Бочка с %s, нужна канистра" % Canister.WITH[fluid], it)]
	return [ActionHold.make(&"fill", ActionHold.USE, "наполнить канистру %s" % Canister.WITH[fluid], ActionHold.TIME.pour, _blocked(can), it)]


func perform(player: Node, _it: Interactable, _id: StringName) -> void:
	var can := player.net_held as Canister
	if can != null and _blocked(can) == "":
		can.fill(fluid)


func _blocked(can: Canister) -> String:
	if can.net_fluid not in [Canister.Fluid.NONE, fluid]:
		return "Канистра занята: в ней не %s" % Canister.NAMES[fluid]
	return "Канистра полная" if can.net_amount >= Canister.CAPACITY else ""
