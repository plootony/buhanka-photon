extends Node
## Автолоад Net: подключение к Photon, комната, кто я, общие константы.
## Всё, что касается комнаты и синглтона Fusion, живёт здесь:
## если API Fusion поменяется, править нужно в одном месте.

signal session_started
signal session_failed(reason: String)

const KEY_NAMES := {KEY_SPACE: "Пробел", KEY_COMMA: ",", KEY_PERIOD: "."} ## Остальные подписывает Godot
const MAX_PLAYERS := 4
const LOCAL_ID := 1 ## Номер игрока в локальном тесте

# Слои физики (битовые маски), имена слоёв заданы в project.godot.
const LAYER_WORLD := 1      # земля, деревья, корпус машины снаружи
const LAYER_PLAYERS := 2    # тела игроков
const LAYER_INTERIOR := 4   # отсеки салонов (неподвижные копии, далеко под картой)
const LAYER_INTERACT := 8   # зоны Interactable, их видит только луч взаимодействия
const LAYER_ITEMS := 16     # свободные предметы и бочки
const LAYER_HOUSE := 64     # стены домов: камера погони за них не заходит
const LAYER_BORDER := 32    # невидимые стены по краю карты, колёса их не видят
const LAYER_RAIL := 128     # отбойник, вместе с LAYER_BORDER: кузов держит, колёса его не видят, а удар о него — настоящий

var nickname := "Игрок"
var offline := false            # локальный тест: один игрок, к серверам не обращаемся
var local_player: Node = null  # свой персонаж, его выставляет player.gd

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
	_room_name = room_name
	# user_id должен быть уникальным, ник может совпадать.
	Fusion.connect_to_photon("%s_%d" % [nickname, randi() % 1000000])


## Локальный тест без Photon: играем одни, как мастер комнаты.
func start_local(nick: String) -> void:
	offline = true
	nickname = nick if nick != "" else "Игрок"
	session_started.emit()


## Номер игрока в комнате (0 — ещё не в комнате).
func local_id() -> int:
	return LOCAL_ID if offline else Fusion.get_local_player_id()


func is_master() -> bool:
	return offline or Fusion.is_master_client()


# RPC. В локальном тесте всё принадлежит нам: просьба к владельцу или к себе выполняется сразу, остальных нет.

## Выполнить у владельца объекта.
func rpc_to_owner(method: Callable, ...args: Array) -> void:
	if offline:
		method.callv(args)
	else:
		Fusion.rpc_to.callv([Fusion.TARGET_OWNER, method] + args)


## Выполнить у игрока player_id.
func rpc_to_player(player_id: int, method: Callable, ...args: Array) -> void:
	if not offline:
		Fusion.rpc_to_player.callv([player_id, method] + args)
	elif player_id == LOCAL_ID:
		method.callv(args)


## Разослать остальным игрокам. У себя вызывайте отдельно.
func rpc_to_others(method: Callable, ...args: Array) -> void:
	if not offline:
		Fusion.rpc.callv([method] + args)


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
	if offline:
		return
	var options := FusionRoomOptions.new()
	options.max_players = MAX_PLAYERS
	Fusion.join_or_create_room(_room_name, options)


func _on_room_joined(_a = null, _b = null) -> void:
	if not offline:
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
	_bind(&"crouch", KEY_C)  # пешком; за рулём та же C — блокировка
	_bind(&"view", KEY_V)
	_bind(&"free_camera", KEY_B)
	_bind(&"grade", KEY_F1)  # панель цвета и времени суток, только на дороге
	_bind(&"fps", KEY_F3)  # график времени кадра, работает везде, см. game/fps_graph.gd
	_bind(&"help", KEY_TAB)  # удержать — все клавиши на экране
	_bind(&"sound", KEY_P)  # работает и в меню, см. game/hud.gd; N занята камерой бота
	# Действия: что именно делает клавиша, решает взгляд, см. interaction/action_hold.gd
	_bind(&"use", KEY_F)
	_bind_mouse(&"hands", MOUSE_BUTTON_LEFT)
	_bind(&"extra", KEY_R)
	_bind(&"drop", KEY_G)
	# Машина: читаются только когда сидишь за рулём. С действиями не пересекаются.
	_bind(&"throttle", KEY_W)
	_bind(&"brake_reverse", KEY_S)
	_bind(&"steer_left", KEY_A)
	_bind(&"steer_right", KEY_D)
	_bind(&"handbrake", KEY_SPACE)
	_bind(&"boost", KEY_SHIFT)
	_bind(&"crawl", KEY_CTRL)
	_bind(&"gear_down", KEY_Q)
	_bind(&"gear_up", KEY_E)
	_bind(&"toggle_4wd", KEY_Z)
	_bind(&"toggle_low", KEY_X)
	_bind(&"toggle_lock", KEY_C)
	_bind(&"lights", KEY_L)
	_bind(&"high_beam", KEY_K)
	_bind(&"turn_left", KEY_COMMA)
	_bind(&"turn_right", KEY_PERIOD)
	_bind(&"hazard", KEY_H)
	_bind(&"respawn", KEY_T)
	_bind(&"reset_mud", KEY_M)


func _bind(action: StringName, key: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	_add_event(action, ev)


func _bind_mouse(action: StringName, button: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	_add_event(action, ev)


func _add_event(action: StringName, ev: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_add_event(action, ev)


## Как подписать клавишу действия в подсказке.
func key_name(action: StringName) -> String:
	var ev: InputEvent = InputMap.action_get_events(action)[0]
	if ev is InputEventMouseButton:
		return "ЛКМ"
	var key := (ev as InputEventKey).physical_keycode
	return KEY_NAMES[key] if KEY_NAMES.has(key) else OS.get_keycode_string(key)


## Подождать после получения владения, прежде чем менять сетевые поля.
## Именно по времени: при низком FPS несколько шагов физики проходят за один кадр, и такая пауза ничего не даёт.
func settle_authority() -> void:
	await get_tree().create_timer(0.1).timeout
	for _i in 2:
		await get_tree().process_frame
