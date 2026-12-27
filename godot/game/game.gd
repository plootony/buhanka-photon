extends Node3D
## Главная сцена прототипа: меню, спавн своего персонажа, одна буханка и четыре канистры на комнату.

const PlayerScene := preload("res://player/player.tscn")
const BusScene := preload("res://vehicle/bukhanka.tscn")
const PartScene := preload("res://parts/car_part.tscn")
const CanisterScene := preload("res://items/canister.tscn")
const BarrelScene := preload("res://props/barrel.tscn")
const LocalSpawner := preload("res://game/local_spawner.gd")

@onready var spawner: Node = $FusionSpawner
@onready var menu: Control = $HUD/Menu
@onready var room_edit: LineEdit = $HUD/Menu/Room
@onready var nick_edit: LineEdit = $HUD/Menu/Nick
@onready var bot_check: CheckBox = $HUD/Menu/Bot
@onready var graphics_button: Button = $HUD/Menu/Graphics
@onready var start_button: Button = $HUD/Menu/Start
@onready var local_button: Button = $HUD/Menu/Local
@onready var status_label: Label = $HUD/Menu/Status
@onready var spawn_points: Node3D = $SpawnPoints
@onready var bus_spawn: Marker3D = $BusSpawn


func _ready() -> void:
	# Порядок регистрации должен совпадать на всех клиентах.
	spawner.add_spawnable_scene(PlayerScene)
	spawner.add_spawnable_scene(BusScene)
	spawner.add_spawnable_scene(CanisterScene)
	spawner.add_spawnable_scene(PartScene)
	spawner.add_spawnable_scene(BarrelScene)
	Gfx.setup_world(($WorldEnvironment as WorldEnvironment).environment, $Sun)
	graphics_button.text = "Графика: %s  (сменить на %s)" % (["ultra", "potato"] if Gfx.ultra else ["potato", "ultra"])
	graphics_button.pressed.connect(_on_graphics_pressed)
	if Gfx.ultra and not Gfx.has_full_models():
		status_label.text = "Полные модели не собраны, показываю лёгкие"
	start_button.pressed.connect(_on_start_pressed)
	local_button.pressed.connect(_on_local_pressed)
	Net.session_started.connect(_on_session_started)
	Net.session_failed.connect(_on_session_failed)
	if "--local" in OS.get_cmdline_user_args():
		_on_local_pressed.call_deferred()  # godot --path godot -- --local


func _on_graphics_pressed() -> void:
	var error := Gfx.switch_to(not Gfx.ultra)
	status_label.text = "Перезапуск..." if error == "" else "Ошибка: %s" % error


func _on_start_pressed() -> void:
	start_button.disabled = true
	local_button.disabled = true
	status_label.text = "Подключение..."
	Net.start(room_edit.text, nick_edit.text)


func _on_local_pressed() -> void:
	Net.start_local(nick_edit.text)


func _on_session_failed(reason: String) -> void:
	start_button.disabled = false
	local_button.disabled = false
	status_label.text = "Ошибка: %s" % reason


func _on_session_started() -> void:
	menu.hide()
	if Net.offline:
		spawner = LocalSpawner.replace(spawner)
	if bot_check.button_pressed:
		add_child(DriveTestBot.new())
	# Мир (машину и лут) создаёт первый игрок в комнате. Опоздавшие получат
	# эти объекты из состояния комнаты автоматически.
	if Net.is_master() and get_tree().get_nodes_in_group(&"vehicles").is_empty():
		var bus: Node3D = spawner.spawn(BusScene)
		bus.net_vid = Net.local_id() * 1000 + 1
		bus.global_transform = bus_spawn.global_transform
		var fluids: Array[Canister.Fluid] = [Canister.Fluid.FUEL, Canister.Fluid.FUEL, Canister.Fluid.WATER, Canister.Fluid.OIL]
		for i in fluids.size():
			var item: Node3D = spawner.spawn(CanisterScene)
			item.global_position = bus_spawn.global_position + Vector3(4.0, 0.5 + i * 0.6, -1.0 + i)
			item.fill(fluids[i])
		for at: Vector3 in ($ProvingGround as ProvingGround).barrel_points():
			var barrel: Node3D = spawner.spawn(BarrelScene)
			barrel.global_position = at
	var player: Node3D = spawner.spawn(PlayerScene)
	var idx := Net.local_id() % spawn_points.get_child_count()
	player.global_position = (spawn_points.get_child(idx) as Node3D).global_position
