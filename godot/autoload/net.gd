extends Node
## Автолоад Net: подключение к Photon, комната, кто я, общие константы.
## Всё, что касается комнаты и синглтона Fusion, живёт здесь:
## если API Fusion поменяется, править нужно в одном месте.

signal session_started
signal session_failed(reason: String)

const MAX_PLAYERS := 4

# Слои физики (битовые маски), имена слоёв заданы в project.godot.
const LAYER_WORLD := 1      # земля, деревья, корпус машины снаружи
const LAYER_PLAYERS := 2    # тела игроков
const LAYER_INTERIOR := 4   # отсеки салонов (неподвижные копии, далеко под картой)
const LAYER_INTERACT := 8   # зоны Interactable, их видит только луч взаимодействия
const LAYER_ITEMS := 16     # свободные предметы и бочки
const LAYER_BORDER := 32    # невидимые стены по краю полигона, колёса их не видят

var nickname := "Игрок"
var local_player: Node = null   # свой персонаж, его выставляет player.gd

var _room_name := ""


func _ready() -> void:
	_setup_input()
	Fusion.connected_to_photon.connect(_on_connected)
	Fusion.room_joined.connect(_on_room_joined)
	Fusion.connection_failed.connect(_on_connection_failed)


func start(room_name: String, nick: String) -> void:
	if Fusion.get_configured_app_id() == "":
		session_failed.emit("впишите App ID: Project Settings → Fusion → Connection → app_id")
		return
	nickname = nick if nick != "" else "Игрок"
	_room_name = room_name if room_name != "" else "drive2live"
	# user_id должен быть уникальным, ник может совпадать.
	Fusion.connect_to_photon("%s_%d" % [nickname, randi() % 1000000])


## Номер игрока в комнате (0 — ещё не в комнате).
func local_id() -> int:
	return Fusion.get_local_player_id()


func is_master() -> bool:
	return Fusion.is_master_client()


## В сеть уходят номера, а не ссылки на узлы: свойство типа Node, равное null
## в момент спавна, Fusion 3.0.0 не реплицирует вообще (тип не определён, 0 байт).
func player_by_id(id: int) -> Node:
	if id != 0:
		for p in get_tree().get_nodes_in_group(&"players"):
			if p.sync.get_owner_id() == id and not p.is_queued_for_deletion():
				return p
	return null


func vehicle_by_id(id: int) -> Node:
	if id != 0:
		for v in get_tree().get_nodes_in_group(&"vehicles"):
			if v.net_vid == id and not v.is_queued_for_deletion():
				return v
	return null


func _on_connected(_a = null) -> void:
	var options := FusionRoomOptions.new()
	options.max_players = MAX_PLAYERS
	Fusion.join_or_create_room(_room_name, options)


func _on_room_joined(_a = null, _b = null) -> void:
	session_started.emit()


func _on_connection_failed(error: String) -> void:
	session_failed.emit(error)


func _setup_input() -> void:
	_bind(&"move_forward", KEY_W)
	_bind(&"move_back", KEY_S)
	_bind(&"move_left", KEY_A)
	_bind(&"move_right", KEY_D)
	_bind(&"jump", KEY_SPACE)
	_bind(&"sprint", KEY_SHIFT)
	_bind(&"interact", KEY_E)
	_bind(&"interact_alt", KEY_R)
	_bind(&"detach", KEY_F)
	# Машина: те же клавиши, но читаются только когда сидишь за рулём.
	_bind(&"throttle", KEY_W)
	_bind(&"brake_reverse", KEY_S)
	_bind(&"steer_left", KEY_A)
	_bind(&"steer_right", KEY_D)
	_bind(&"handbrake", KEY_SPACE)
	_bind(&"crawl", KEY_SHIFT)
	_bind(&"toggle_4wd", KEY_F)
	_bind(&"toggle_low", KEY_G)
	_bind(&"toggle_lock", KEY_H)
	_bind(&"respawn", KEY_T)
	_bind(&"reset_mud", KEY_M)


func _bind(action: StringName, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


## Подождать после получения владения, прежде чем менять сетевые поля.
## Именно по времени: при низком FPS несколько шагов физики проходят за один кадр, и такая пауза ничего не даёт.
func settle_authority() -> void:
	await get_tree().create_timer(0.1).timeout
	for _i in 2:
		await get_tree().process_frame
