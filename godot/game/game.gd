extends Node3D
## Главная сцена: спавн своего персонажа, одна буханка и четыре канистры на комнату, смена карты и выход в меню (само меню — game/menu/menu.gd).

const PlayerScene := preload("res://player/player.tscn")
const BusScene := preload("res://vehicle/bukhanka.tscn")
const PartScene := preload("res://parts/car_part.tscn")
const CanisterScene := preload("res://items/canister.tscn")
const BarrelScene := preload("res://props/barrel.tscn")
const TableScene := preload("res://items/item_table.tscn")
const ClockScene := preload("res://game/sky_clock.tscn")
const LocalSpawner := preload("res://game/local_spawner.gd")

static var _fresh := true ## Игру только что запустили, а не вернулись сюда со сменой сцены
static var _at_once := false ## --local: сразу в игру, мимо меню, но один раз

@onready var spawner: Node = $FusionSpawner
@onready var menu: GameMenu = $HUD/Menu
@onready var spawn_points: Node3D = find_child("SpawnPoints")
@onready var bus_spawn: Marker3D = find_child("BusSpawn")
@onready var spare_doors: Marker3D = find_child("SpareDoors")
@onready var canisters: Marker3D = find_child("Canisters") ## Где стоят канистры; нет — рядом с машиной

var _shown: Bukhanka ## Машина для вида, пока открыто главное меню
var _looks_seed := randi() ## Из него износ и у неё, и у настоящей


func _ready() -> void:
	# Порядок регистрации должен совпадать на всех клиентах.
	spawner.add_spawnable_scene(PlayerScene)
	spawner.add_spawnable_scene(BusScene)
	spawner.add_spawnable_scene(CanisterScene)
	spawner.add_spawnable_scene(PartScene)
	spawner.add_spawnable_scene(BarrelScene)
	spawner.add_spawnable_scene(ClockScene)
	spawner.add_spawnable_scene(TableScene)
	if has_node(^"WorldEnvironment"):  # полигон; у дороги свет свой, mood/atmosphere.gd
		Gfx.setup_world(($WorldEnvironment as WorldEnvironment).environment, $Sun)
	# На паузе трава и зеркала считаются дальше: ручки графики видны сразу. Летящие листья и брызги замирают со всеми
	for part: Node in find_children("Surface", "", false) + find_children("Cover", "", false):
		part.process_mode = PROCESS_MODE_ALWAYS
		for bits: Node in part.find_children("*", "GPUParticles3D", true, false):
			bits.process_mode = PROCESS_MODE_PAUSABLE
	Net.session_started.connect(_on_session_started)
	Net.session_lost.connect(_leave.bind("Связь с комнатой пропала"))
	menu.map_picked.connect(_load_map)
	menu.look_picked.connect(_show_looks.unbind(1))
	menu.left.connect(_leave)
	menu.here = Maps.ALL.find_custom(func(m: Dictionary) -> bool: return m.scene == scene_file_path)
	menu.has_bot = has_node(^"Ground")
	if _fresh and _launch():
		return
	menu.start()
	if _at_once:
		_at_once = false
		menu.play_alone.call_deferred()
	else:
		_show_bus.call_deferred()


## Первый запуск: настройки игрока, слова командной строки, карта прошлого раза. Возвращает, ушли ли на другую карту.
##   godot --path godot -- --local [--polygon]
func _launch() -> bool:
	_fresh = false
	var args := OS.get_cmdline_user_args()
	_at_once = "--local" in args
	if get_tree().current_scene != self:
		return false
	Prefs.restore()
	var key: String = "polygon" if "--polygon" in args else Maps.ALL[menu.here].key if _at_once else Prefs.noted(&"map", "road")
	var map := Maps.ALL.find_custom(func(m: Dictionary) -> bool: return m.key == key)
	if map in [-1, menu.here]:
		return false
	menu.hide()
	get_tree().change_scene_to_file.call_deferred(Maps.ALL[map].scene)
	return true


## Карту меняют до подключения: сцена другая, остальное в меню — как было.
func _load_map(i: int) -> void:
	for k in 2:
		await get_tree().process_frame # надпись успевает появиться
	get_tree().change_scene_to_file(Maps.ALL[i].scene)


## Выйти в меню: покинуть комнату и открыть сцену заново. Всё, что было в игре, уходит вместе с ней.
func _leave(why := "") -> void:
	if not menu.playing:
		return
	menu.playing = false
	GameMenu.after(&"main", why)
	for k in 2:
		await get_tree().process_frame
	get_tree().paused = false
	process_mode = PROCESS_MODE_DISABLED # пока Fusion отключается, никто уже не ходит и не едет
	await Net.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Mood.inside = false
	Mood.go(Mood.START, true)
	get_tree().change_scene_to_file(scene_file_path)


## В главном меню на дороге стоит своя машина: никому не видна и не управляется. С началом игры её убирают.
func _show_bus() -> void:
	if menu.playing:
		return
	_shown = LocalSpawner.localize(BusScene.instantiate())
	_shown.transform = bus_spawn.global_transform
	add_child(_shown)
	_show_looks()


func _show_looks() -> void:
	if _shown:
		_shown.net_looks = _roll()


func _roll() -> Array[int]:
	return LookRoll.roll(Prefs.noted(&"look", 0), _looks_seed)


func _on_session_started() -> void:
	if _shown:
		_shown.free()
	if Net.offline:
		spawner = LocalSpawner.replace(spawner)
	if menu.has_bot and Prefs.noted(&"bot", false):
		add_child(DriveTestBot.new())
	# Мир (машину и лут) создаёт первый игрок в комнате. Опоздавшие получат
	# эти объекты из состояния комнаты автоматически.
	if Net.is_master() and get_tree().get_nodes_in_group(&"vehicles").is_empty():
		(spawner.spawn(TableScene) as ItemTable).begin()
		var bus: Node3D = spawner.spawn(BusScene)
		bus.net_vid = Net.local_id() * 1000 + 1
		bus.global_transform = bus_spawn.global_transform
		bus.net_looks = _roll()  # остальные берут из сети, а не из своего меню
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
