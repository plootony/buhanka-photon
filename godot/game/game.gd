extends Node3D
## Главная сцена прототипа: меню, спавн своего персонажа, одна буханка и четыре канистры на комнату.

const PlayerScene := preload("res://player/player.tscn")
const BusScene := preload("res://vehicle/bukhanka.tscn")
const PartScene := preload("res://parts/car_part.tscn")
const CanisterScene := preload("res://items/canister.tscn")
const BarrelScene := preload("res://props/barrel.tscn")
const ClockScene := preload("res://game/sky_clock.tscn")
const LocalSpawner := preload("res://game/local_spawner.gd")

static var _typed := {} ## Что введено в меню: переживает смену карты

@onready var spawner: Node = $FusionSpawner
@onready var menu: Control = $HUD/Menu
@onready var room_edit: LineEdit = $HUD/Menu/Room
@onready var nick_edit: LineEdit = $HUD/Menu/Nick
@onready var bot_check: CheckBox = $HUD/Menu/Bot
@onready var map_pick: OptionButton = $HUD/Menu/Map/Pick
@onready var look_pick: OptionButton = $HUD/Menu/Look/Pick
@onready var graphics_button: Button = $HUD/Menu/Graphics
@onready var start_button: Button = $HUD/Menu/Start
@onready var local_button: Button = $HUD/Menu/Local
@onready var status_label: Label = $HUD/Menu/Status
@onready var spawn_points: Node3D = find_child("SpawnPoints")
@onready var bus_spawn: Marker3D = find_child("BusSpawn")
@onready var spare_doors: Marker3D = find_child("SpareDoors")
@onready var canisters: Marker3D = find_child("Canisters") ## Где стоят канистры; нет — рядом с машиной


func _ready() -> void:
	# Порядок регистрации должен совпадать на всех клиентах.
	spawner.add_spawnable_scene(PlayerScene)
	spawner.add_spawnable_scene(BusScene)
	spawner.add_spawnable_scene(CanisterScene)
	spawner.add_spawnable_scene(PartScene)
	spawner.add_spawnable_scene(BarrelScene)
	spawner.add_spawnable_scene(ClockScene)
	if has_node(^"WorldEnvironment"):  # полигон; у дороги свет свой, mood/atmosphere.gd
		Gfx.setup_world(($WorldEnvironment as WorldEnvironment).environment, $Sun)
	for mode in LookRoll.NAMES:
		look_pick.add_item(mode)
	for i in Maps.ALL.size():
		map_pick.add_item(Maps.ALL[i].name)
		if Maps.ALL[i].scene == scene_file_path:
			map_pick.select(i)
	bot_check.visible = has_node(^"Ground")  # бот знает только полигон
	_restore_typed()
	map_pick.item_selected.connect(_on_map_picked)
	graphics_button.text = "Графика: %s  (сменить на %s)" % (["ultra", "potato"] if Gfx.ultra else ["potato", "ultra"])
	graphics_button.pressed.connect(_on_graphics_pressed)
	if Gfx.ultra and not Gfx.has_full_models():
		status_label.text = "Полные модели не собраны, показываю лёгкие"
	start_button.pressed.connect(_on_start_pressed)
	local_button.pressed.connect(_on_local_pressed)
	Net.session_started.connect(_on_session_started)
	Net.session_failed.connect(_on_session_failed)
	var args := OS.get_cmdline_user_args()
	if "--polygon" in args and get_tree().current_scene == self and map_pick.selected == 0:
		_on_map_picked.call_deferred(1)
	elif "--local" in args:
		_on_local_pressed.call_deferred()  # godot --path godot -- --local [--polygon]


## Карту меняют до подключения: сцена другая, остальное в меню — как было.
func _on_map_picked(i: int) -> void:
	_typed = {room = room_edit.text, nick = nick_edit.text, bot = bot_check.button_pressed, look = look_pick.selected}
	start_button.disabled = true
	local_button.disabled = true
	map_pick.disabled = true
	status_label.text = "Загрузка карты..."
	for k in 2:
		await get_tree().process_frame # надпись успевает появиться
	get_tree().change_scene_to_file(Maps.ALL[i].scene)


func _restore_typed() -> void:
	if _typed.is_empty():
		return
	room_edit.text = _typed.room
	nick_edit.text = _typed.nick
	bot_check.button_pressed = _typed.bot
	look_pick.select(_typed.look)


func _on_graphics_pressed() -> void:
	var error := Gfx.switch_to(not Gfx.ultra)
	status_label.text = "Перезапуск..." if error == "" else "Ошибка: %s" % error


func _on_start_pressed() -> void:
	start_button.disabled = true
	local_button.disabled = true
	map_pick.disabled = true
	status_label.text = "Подключение..."
	var room := room_edit.text if room_edit.text != "" else "drive2live"
	Net.start("%s-%s" % [room, Maps.ALL[map_pick.selected].key], nick_edit.text)


func _on_local_pressed() -> void:
	Net.start_local(nick_edit.text)


func _on_session_failed(reason: String) -> void:
	start_button.disabled = false
	local_button.disabled = false
	map_pick.disabled = false
	status_label.text = "Ошибка: %s" % reason


func _on_session_started() -> void:
	menu.hide()
	if Net.offline:
		spawner = LocalSpawner.replace(spawner)
	if bot_check.visible and bot_check.button_pressed:
		add_child(DriveTestBot.new())
	# Мир (машину и лут) создаёт первый игрок в комнате. Опоздавшие получат
	# эти объекты из состояния комнаты автоматически.
	if Net.is_master() and get_tree().get_nodes_in_group(&"vehicles").is_empty():
		var bus: Node3D = spawner.spawn(BusScene)
		bus.net_vid = Net.local_id() * 1000 + 1
		bus.global_transform = bus_spawn.global_transform
		bus.net_looks = LookRoll.roll(look_pick.selected, randi())  # остальные берут из сети, а не из своего меню
		var fluids: Array[Canister.Fluid] = [Canister.Fluid.FUEL, Canister.Fluid.FUEL, Canister.Fluid.WATER, Canister.Fluid.OIL]
		for i in fluids.size():
			var item: Node3D = spawner.spawn(CanisterScene)
			item.global_position = canisters.global_transform * Vector3(0, 0.25, i * 0.6) if canisters else bus_spawn.global_transform * Vector3(-4.0, 0.5 + i * 0.6, 1.0 - i)
			item.fill(fluids[i])
		for at: Vector3 in ($Ground as ForestGround).barrel_points() if has_node(^"Ground") else []:
			var barrel: Node3D = spawner.spawn(BarrelScene)
			barrel.global_position = at
		_spawn_spare_doors()
		if has_node(^"Atmosphere"):
			spawner.spawn(ClockScene)
	var player: Node3D = spawner.spawn(PlayerScene)
	var idx := Net.local_id() % spawn_points.get_child_count()
	player.global_position = (spawn_points.get_child(idx) as Node3D).global_position


## Две запасные левые передние двери у склада, чтобы сразу попробовать замену: идеальная и сильно ржавая. Лежат за подставками, наружной стороной вверх.
func _spawn_spare_doors() -> void:
	for i in 2:
		var door: CarPart = spawner.spawn(PartScene)
		door.net_part = Bukhanka.Part.DOOR_0
		door.net_look = [0, PartLook.pack(13, 9, 6)][i]
		var lying := Basis(Vector3.BACK, PI / 2)
		var at := spare_doors.global_transform * Transform3D(lying, Vector3(0, 0.15, -i * 1.5))
		door.global_transform = at.translated_local(-door.center_of_mass)
