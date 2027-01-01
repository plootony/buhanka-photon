extends Node
## Автолоад Net: подключение к Photon, комната, кто я, общие константы.
## Всё, что касается комнаты и синглтона Fusion, живёт здесь:
## если API Fusion поменяется, править нужно в одном месте.

signal session_started
signal session_failed(reason: String)
signal session_lost ## Связь пропала посреди игры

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

var rounds := ItemRounds.new()  # общий обход предметов и бочек

var _room_name := ""
var _status := 0 ## Fusion.STATUS_*, как сообщил сам Fusion
var _online := false ## Подключаемся к комнате или уже в ней: сами просили
var _playing := false ## Уже в ней


func _ready() -> void:
	add_child(rounds)
	Fusion.connected_to_photon.connect(_on_connected)
	Fusion.room_joined.connect(_on_room_joined)
	Fusion.connection_failed.connect(_on_connection_failed)
	Fusion.connection_status_changed.connect(_on_status)


func start(room_name: String, nick: String) -> void:
	if Fusion.get_configured_app_id() == "":
		session_failed.emit("впишите App ID: Project Settings → Fusion → Connection → app_id")
		return
	nickname = nick if nick != "" else "Игрок"
	_room_name = room_name
	_online = true
	_playing = false
	_status = Fusion.STATUS_CONNECTING_TO_PHOTON # сам Fusion скажет об этом кадром позже
	# user_id должен быть уникальным, ник может совпадать.
	Fusion.connect_to_photon("%s_%d" % [nickname, randi() % 1000000])


## Локальный тест без Photon: играем одни, как мастер комнаты.
func start_local(nick: String) -> void:
	offline = true
	nickname = nick if nick != "" else "Игрок"
	session_started.emit()


## Выйти из игры или бросить подключение. Ждёт, пока Fusion отключится: раньше заново не войти.
func stop() -> void:
	_online = false
	offline = false
	local_player = null
	if _status == Fusion.STATUS_DISCONNECTED:
		return
	if Fusion.is_in_room():
		Fusion.leave_room()
	Fusion.disconnect_from_photon()
	var until := Time.get_ticks_msec() + 3000 # после ошибки Fusion может и не ответить
	while _status != Fusion.STATUS_DISCONNECTED and Time.get_ticks_msec() < until: # get_connection_status() говорит «отключено» раньше, чем это правда
		await get_tree().process_frame
	await get_tree().create_timer(0.2).timeout # подключение сразу после отключения Fusion молча теряет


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
	if not _online:
		return
	var options := FusionRoomOptions.new()
	options.max_players = MAX_PLAYERS
	Fusion.join_or_create_room(_room_name, options)


func _on_room_joined(_a = null, _b = null) -> void:
	if _online:
		_playing = true
		session_started.emit()


func _on_connection_failed(error: String) -> void:
	_fail("нет связи с сервером, проверьте интернет" if error.begins_with("Connection error") else error)


func _on_status(status: int) -> void:
	_status = status
	if status in [Fusion.STATUS_DISCONNECTED, Fusion.STATUS_ERROR]:
		_fail.call_deferred("нет связи с сервером") # если Fusion назовёт причину сам, она придёт раньше


## Связь оборвалась не по нашей просьбе.
func _fail(reason: String) -> void:
	if not _online:
		return
	_online = false
	if _playing:
		session_lost.emit()
		return
	await stop()
	session_failed.emit(reason)


## Подождать после получения владения, прежде чем менять сетевые поля.
## Именно по времени: при низком FPS несколько шагов физики проходят за один кадр, и такая пауза ничего не даёт.
func settle_authority() -> void:
	await get_tree().create_timer(0.1).timeout
	for _i in 2:
		await get_tree().process_frame
