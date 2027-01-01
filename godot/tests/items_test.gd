extends "res://tests/base_test.gd"
## Предметы: лежащий спит, пролежавший становится строкой списка (items/item_table.gd) и обратно, 3000 строк почти бесплатны.
##   godot --headless --fixed-fps 120 --path godot tests/items_test.tscn

const CanisterScene := preload("res://items/canister.tscn")
const PartScene := preload("res://parts/car_part.tscn")
const MANY := 3000
const TICK_MAX := 0.2 ## Столько мс в тике может стоить список из MANY строк
const FRAME_MAX := 0.1 ## И столько в кадре

var main: Node3D
var bus: Bukhanka
var me: NetPlayer
var table: ItemTable


func _run() -> void:
	main = load("res://game/road.tscn").instantiate()
	add_child(main)
	main.menu.play_alone()
	await _ticks(300)
	bus = get_tree().get_first_node_in_group(&"vehicles")
	me = Net.local_player
	table = ItemTable.live
	check("Список есть, строк нет", table != null and table.rev == 0 and table.rows.is_empty())
	if table == null:
		return
	await _sleep()
	ItemTable.returning = true
	await _there_and_back()
	await _rest_on()
	await _push()
	await _one_of_two()
	await _respawn()
	await _copy()
	await _many()


## Предмет на ровной земле в стороне от склада, в x метрах от игрока.
func _put(scene: PackedScene, x: float, up := 0.3) -> PickupItem:
	var item: PickupItem = main.spawner.spawn(scene)
	var p := me.global_position + Vector3(x, 0, 0)
	item.global_position = Vector3(p.x, Land.height(p.x, p.z) + up, p.z)
	return item


func _items() -> Array:
	return get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return not i.is_queued_for_deletion())


func _quiet(item: PickupItem) -> bool:
	return item.sleeping and not item.is_processing() and not item.is_physics_processing()


func _look_at(at: Vector3) -> void:
	var to := at - me.head.global_position
	me.net_yaw = atan2(-to.x, -to.z)
	me.net_pitch = atan2(to.y, Vector2(to.x, to.z).length())


func _sleep() -> void:
	check("Предметы склада улеглись, скрипты молчат", _items().size() == 6 and _items().all(_quiet))
	var can := _put(CanisterScene, 2.0)
	await _ticks(2)
	check("Падает — скрипт работает", not can.sleeping and can.is_physics_processing())
	await _ticks(360)
	check("Упал и уснул", _quiet(can), str(can.linear_velocity))
	can.apply_central_impulse(Vector3.UP * 30.0)
	await _ticks(3)
	check("Толкнули — проснулся", not can.sleeping and can.is_physics_processing())
	await _ticks(360)
	can.perform(me, can.use_area, &"take")
	await _ticks(2)
	check("В руке: считает каждый кадр", me.net_held == can and can.is_processing() and can.is_physics_processing() and can.freeze)
	can.drop(me)
	await _ticks(360)
	check("Бросил: упал и уснул снова", me.net_held == null and _quiet(can) and not can.freeze)
	can.global_position = Vector3(0, -50, 0)
	await _ticks(200)
	check("Провалился — вернулся на землю", can.global_position.y > Land.WATER, str(can.global_position))
	can.queue_free()
	await _ticks(2)


func _there_and_back() -> void:
	var n := _items().size()
	var can := _put(CanisterScene, 2.0)
	can.fill(Canister.Fluid.WATER)
	can.leave(7.5)
	await _ticks(240)
	var at := can.global_transform
	await _ticks((ItemTable.REST + 2) * 120)
	check("Пролежал — стал строкой, как и всё на складе", not is_instance_valid(can) and _items().is_empty() and table.rows.size() == n + 1, "строк %d, предметов %d" % [table.rows.size(), _items().size()])
	var row: ItemTable.Row = table.rows.values().filter(func(r: ItemTable.Row) -> bool: return r.at.origin.distance_to(at.origin) < 0.02)[0]
	check("Рядом со мной у строки спящее тело", row.body != null and row.body.sleeping and absf(row.body.mass - 10.5) < 0.01, str(row.body))
	me.net_crouch = true
	await _ticks(60)
	_look_at(at.origin)
	await _ticks(10)
	check("Взгляд находит строку", me._actions.any(func(a: Dictionary) -> bool: return a.text == "взять канистру с водой (7,5 л)"), str(me._actions.map(func(a: Dictionary) -> String: return a.text)))
	me._perform(me._actions.filter(func(a: Dictionary) -> bool: return a.id == &"take")[0])
	await _ticks(3)
	can = me.net_held as Canister
	check("Взял: предмет в руках, содержимое то же, строки нет", can != null and can.net_fluid == Canister.Fluid.WATER and can.net_amount == 7.5 and not table.rows.has(row.id) and table.rows.size() == n)
	me.net_crouch = false
	can.queue_free()
	me.net_held = null
	var doors := table.rows.values().filter(func(r: ItemTable.Row) -> bool: return r.kind == 1)
	check("Детали — тоже строки, износ на месте", doors.size() == 2 and doors.any(func(r: ItemTable.Row) -> bool: return bytes_to_var(r.state)[2] == PartLook.pack(13, 9, 6)))
	check("Полная и початая канистры рисуются одной пачкой", table._view(_row(7.0)) == table._view(_row(20.0)))
	var parts: Array[ItemTable.View] = []
	for it: Array in [[Bukhanka.Part.BATTERY, 255, 0], [Bukhanka.Part.BATTERY, 9, 0], [Bukhanka.Part.BATTERY, 255, 5], [Bukhanka.Part.WHEEL_FL, 0, 0], [Bukhanka.Part.WHEEL_FL, 1, 0]]:
		var part := ItemTable.Row.new()
		part.kind = 1
		part.state = var_to_bytes(it)
		parts.append(table._view(part))
	check("Заряд вида не меняет, износ и спущенная шина меняют", parts[0] == parts[1] and parts[0] != parts[2] and parts[3] != parts[4])


func _row(amount: float) -> ItemTable.Row:
	var row := ItemTable.Row.new()
	row.state = Canister.packed(Canister.Fluid.FUEL, amount)
	return row


## Из-под строки убрали опору — она падает. Строка на машине не заводится.
func _rest_on() -> void:
	var spot := me.global_position
	var road := Land.road_at(Land.road_s(spot) + 15.0) # здесь ровно
	me.global_position = road.origin + Vector3.UP * 0.1
	var low := _put(CanisterScene, 2.5)
	var high := _put(CanisterScene, 2.5)
	low.global_transform = road.translated_local(Vector3(2.0, 0.24, 0.0))
	high.global_transform = road.translated_local(Vector3(2.0, 0.7, 0.0))
	await _ticks((ItemTable.REST * 2 + 4) * 120)
	check("Стопка стала строками", not is_instance_valid(low) and not is_instance_valid(high))
	var pile := table.rows.values().filter(func(r: ItemTable.Row) -> bool: return r.body != null and r.at.origin.distance_to(me.global_position) < 3.2)
	pile.sort_custom(func(a: ItemTable.Row, b: ItemTable.Row) -> bool: return a.at.origin.y < b.at.origin.y)
	if pile.size() == 2 and pile[1].at.origin.y - pile[0].at.origin.y > 0.2:
		table._ask(pile[0], true)
		await _ticks(60)
		check("Нижнюю взяли — верхняя упала", _items().size() == 2 or not table.rows.has(pile[1].id), "предметов %d" % _items().size())
	else:
		check("Стопка устояла", false, str(pile.map(func(r: ItemTable.Row) -> Vector3: return r.at.origin)))
	_clear_items()
	table.scatter(1, 0)
	await _ticks(2)
	for way in 2: # нижний — строка, нижний — предмет
		low = _put(CanisterScene, 2.5)
		low.global_transform = road.translated_local(Vector3(2.0, 0.24, 0.0))
		await _ticks(200)
		if way == 0:
			table.put(low)
			await _ticks(40)
		high = _put(CanisterScene, 2.5)
		high.global_transform = road.translated_local(Vector3(2.0, 0.7, 0.0))
		await _ticks(200)
		var was := high.global_position.y
		if way == 0:
			table.rpc_ask(table.rows.keys()[0], 2)
		else:
			low.perform(me, low.use_area, &"take")
		await _ticks(90)
		check("Из-под предмета убрали %s — он упал" % ["строку", "предмет"][way], was - high.global_position.y > 0.3, "на %.2f м" % (was - high.global_position.y))
		_clear_items()
		table.scatter(1, 0)
		await _ticks(2)
	me.global_position = spot
	var roof := _put(CanisterScene, 0.0)
	roof.global_position = bus.global_transform * Vector3(0, 2.6, 0)
	await _ticks((ItemTable.REST + 4) * 120)
	check("Лежит на крыше — остаётся предметом", is_instance_valid(roof) and roof.net_row == 0, str(bus.to_local(roof.global_position)) if is_instance_valid(roof) else "")
	_clear_items()
	await _ticks(2)


func _clear_items() -> void:
	me.net_held = null
	for i in _items():
		i.queue_free()


func _push() -> void:
	table.scatter(1, 0)
	var at := me.global_position + Vector3(2, 0, 0)
	_lay_row(1, at)
	await _ticks(30)
	var row: ItemTable.Row = table.rows[ItemTable.ID_STEP * 9 + 1]
	check("Тело появилось и не дёрнулось", row.body != null and row.body.sleeping and table.rev == 2 + _was, "rev %d" % table.rev)
	if row.body == null:
		return
	row.body.apply_central_impulse(Vector3(30, 10, 0))
	await _ticks(20)
	var item: PickupItem = _items()[0] if _items() else null
	check("Толкнули — стал предметом и летит дальше", item != null and table.rows.is_empty() and item.net_row == row.id and item.linear_velocity.x > 0.5, str(item.linear_velocity) if item else "")
	_clear_items()


var _was := 0

## Строка, которую завёл другой игрок.
func _lay_row(n: int, at: Vector3) -> void:
	_was = table.rev - 1
	var row := ItemTable.Row.new()
	row.id = ItemTable.ID_STEP * 9 + n
	row.state = Canister.packed(Canister.Fluid.FUEL, 20.0)
	row.at = Transform3D(Basis.IDENTITY, Vector3(at.x, Land.height(at.x, at.z) + 0.24, at.z))
	var packet := StreamPeerBuffer.new()
	table._write(packet, row)
	table.rpc_put(packet.data_array)


func _one_of_two() -> void:
	_lay_row(2, me.global_position + Vector3(2, 0, 0))
	var id := ItemTable.ID_STEP * 9 + 2
	var was := table.rev
	table.rpc_ask(id, 2)
	table.rpc_ask(id, Net.local_id())
	check("Просят двое — строка у первого", table.rev == was + 1 and table._given[id].given == 2 and _items().is_empty())
	await _ticks(360)
	check("Взявший пропал, предмета не создал — строка вернулась", table.rows.has(id) and table._given.is_empty())
	table.scatter(1, 0)
	var can := _put(CanisterScene, 2.0, 1.5)
	await _ticks(5)
	table.put(can)
	await _ticks(5)
	check("Просился в список, но его толкнули — остался предметом", is_instance_valid(can) and can.net_row > 0 and table.rows.is_empty() and table._given.is_empty())
	can.net_row = 0
	table._asked[table._next_id + 1] = [false, table._tick] # просьба вернуть строку опоздала: её уже взял другой
	table.put(can)
	table.rpc_ask(table._next_id, 2)
	await _ticks(2)
	check("Просился в список, его толкнули, а строку взял другой — предмет не удвоился", not is_instance_valid(can) and table._given.size() == 1)
	table.scatter(1, 0)
	_lay_row(3, me.global_position + Vector3(2, 0, 0))
	id = ItemTable.ID_STEP * 9 + 3
	table.rpc_ask(id, 2)
	table._given[id].given = Net.local_id() # жив, но об отданной строке не узнал
	await _ticks(500)
	check("Кому отдали, не узнал об этом — строка вернулась", table.rows.has(id))
	can = _put(CanisterScene, 4.0)
	can.net_row = id
	await _ticks(130)
	check("Предмет уже взят, а строка его осталась — строку убрали", is_instance_valid(can) and not table.rows.has(id))
	can.net_row = 0
	can.can_sleep = false # как рядом с чужими копиями
	await _ticks((ItemTable.REST + 3) * 120)
	check("Лежит неподвижно, но не засыпает — всё равно стал строкой", not is_instance_valid(can) and table.rows.size() == 1)
	can = _put(CanisterScene, 4.0)
	can._calm = ItemTable.REST - 1
	check("Отдаём другому игроку — в список пока не просится", can._on_authority_requested(2) and can._calm == 0)
	_clear_items()


## Машину не ставит на лежащие предметы, хотя тел у них вдали нет.
func _respawn() -> void:
	table.scatter(1, 0)
	var t := Land.road_at(900.0)
	for i in 3:
		var at := t * Vector3(RoadPilot.LANE, 0, 0)
		_lay_row(10 + i, at)
		table.rows[ItemTable.ID_STEP * 9 + 10 + i].at.origin = at + Vector3.UP * (0.3 + i * 0.1)
	var spot := bus._free_spot(t.translated_local(Vector3(RoadPilot.LANE, 1.2, 0.0)))
	var away := Vector2(spot.origin.x - (t * Vector3(RoadPilot.LANE, 0, 0)).x, spot.origin.z - (t * Vector3(RoadPilot.LANE, 0, 0)).z).length()
	check("Место под машину — в стороне от предметов", away > 2.0, "%.1f м" % away)
	table.scatter(1, 0)
	await _ticks(2)


## Опоздавший: та же раскладка из одного числа плюс изменения.
func _copy() -> void:
	table.scatter(7, 400)
	for id: int in [1, 5, 400]:
		table.rpc_ask(id, 2)
	_lay_row(20, Land.road_at(500.0) * Vector3(8, 0, 0))
	await _ticks(600) # отданные пропавшему вернутся отдельными строками
	table.rpc_ask(7, 2)
	table.rpc_want_all(3)
	var parts: Array = table._guests[3][1]
	table._guests.clear()
	var other: ItemTable = load("res://items/item_table.tscn").instantiate()
	main.LocalSpawner.localize(other)
	add_child(other)
	other.process_mode = PROCESS_MODE_DISABLED
	ItemTable.live = table
	other._waiting = true
	for i in parts.size():
		other.rpc_all(1, i, parts[i])
	var same := other.rows.size() == table.rows.size() and other.rev == table.rev
	for id: int in table.rows:
		var b: ItemTable.Row = other.rows.get(id)
		same = same and b != null and b.at.origin.distance_to(table.rows[id].at.origin) < 0.001 and b.state == table.rows[id].state and b.at.basis.is_equal_approx(table.rows[id].at.basis.orthonormalized()) \
				or (same and b != null and b.at.basis.get_rotation_quaternion().angle_to(table.rows[id].at.basis.get_rotation_quaternion()) < 0.001 and b.state == table.rows[id].state)
	var bytes := 0
	for p: PackedByteArray in parts:
		bytes += p.size()
	check("Список целиком доходит до опоздавшего", same and not other._waiting, "строк %d и %d, %d байт" % [other.rows.size(), table.rows.size(), bytes])
	other.queue_free()
	await _ticks(3)


func _many() -> void:
	table.scatter(1, 0)
	await _ticks(60)
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var idle := _cost()
	var from := Time.get_ticks_usec()
	table.scatter(3, MANY)
	var lay := (Time.get_ticks_usec() - from) / 1000.0
	# И ещё три сотни рядом с игроком
	for i in 300:
		_lay_row(100 + i, me.global_position + Vector3(1 + i % 20, 0, i / 20 - 7))
	await _ticks(120)
	var full := _cost()
	check("Строки — не узлы", table.rows.size() == MANY + 300 and _items().is_empty() and Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes < 700,
			"узлов прибавилось %d, разложены за %.0f мс" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes, lay])
	check("3000 строк почти бесплатны", full.x - idle.x < TICK_MAX and full.y - idle.y < FRAME_MAX, "тик %.3f → %.3f мс, кадр %.3f → %.3f мс" % [idle.x, full.x, idle.y, full.y])


## Сколько список считает сам: [мс в тике, мс в кадре].
func _cost() -> Vector2:
	var from := Time.get_ticks_usec()
	for i in 240:
		table._physics_process(1.0 / 120.0)
	var mid := Time.get_ticks_usec()
	for i in 240:
		table._process(1.0 / 120.0)
	return Vector2(mid - from, Time.get_ticks_usec() - mid) / 240.0 / 1000.0
