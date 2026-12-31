extends "res://tests/base_test.gd"
## Несколько полей грязи на одной карте: два поля на плоской самодельной земле, две копии мира и машины (игроки 1 и 2).
## Сети нет: вызовы Net записываются в почту, тест сам их вручает.
##   godot --headless --fixed-fps 120 --path godot tests/mud_test.tscn            (все подряд)
##   godot --headless --fixed-fps 120 --path godot tests/mud_test.tscn -- drive   (до этой группы включительно)

const GROUPS := {
	"order": ["_order"], "drive": ["_drive_first", "_drive_second"], "late": ["_late"], "owner": ["_owner"],
	"bad": ["_bad_packets"], "reset": ["_reset"],
}
const FIRST := 0  ## Mud
const SECOND := 1 ## MudPit


## Вместо автолоада Net: два игрока в одном процессе, письма копятся в mail.
class Post extends "res://autoload/net.gd":
	var me := 1
	var mail := [] ## [кому, метод, аргументы]

	func local_id() -> int:
		return me

	func rpc_to_others(method: Callable, ...args: Array) -> void:
		mail.append([3 - me, method.get_method(), args])

	func rpc_to_player(player_id: int, method: Callable, ...args: Array) -> void:
		mail.append([player_id, method.get_method(), args])

	func rpc_to_owner(method: Callable, ...args: Array) -> void:
		mail.append([3 - me, method.get_method(), args])


class Sync extends Node:
	var mine := false

	func has_authority() -> bool:
		return mine

	func get_owner_id() -> int:
		return 1

	func want_authority(_want: bool, _send_interval := 0) -> void:
		pass


## Две ровные площадки: вторая на 3 м ниже.
class Flat extends StaticBody3D:
	func height(_x: float, z: float) -> float:
		return -0.25 if z < 20.0 else -3.25

	func get_surface(_p: Vector3) -> Vector2:
		return Vector2(0.58, 0.03)


var cars: Array[Bukhanka] = [] ## Машины игроков 1 и 2
var driver := 0 ## Чья машина сейчас едет
var order := Vector3(0, 0, 1)
var robot := RobotDriver.new()
var highest := -INF


func _ready() -> void:
	Net.set_script(Post)
	for id in 2:
		var view := SubViewport.new()  # у каждого игрока свой мир физики
		view.own_world_3d = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(view)
		_build(view, id == 1)
	get_tree().physics_frame.connect(_tick)
	super()


## Поля у второго игрока созданы в обратном порядке: номера от этого зависеть не должны.
func _build(view: SubViewport, reverse: bool) -> void:
	var ground := Flat.new()
	ground.name = "Ground"
	for far: float in [0.0, 40.0]:
		var col := CollisionShape3D.new()
		col.shape = BoxShape3D.new()
		(col.shape as BoxShape3D).size = Vector3(60, 1, 40)
		col.position = Vector3(0, ground.height(0, far) - 0.5, far)
		ground.add_child(col)
	view.add_child(ground)
	var fields := ["MudPit", "Mud"]
	if reverse:
		fields.reverse()
	for title: String in fields:
		var mud := MudField.new()
		mud.name = title
		mud.size = Vector2(8, 16)
		if title == "MudPit":
			mud.size = Vector2(10, 18)
			mud.position.z = 40.0
			mud.level = -3.07
		view.add_child(mud)
	var car: Bukhanka = load("res://vehicle/bukhanka.tscn").instantiate()
	view.add_child(car)
	# Тик зовём сами
	car.set_physics_process(false)
	car.get_node(^"MudEffects").set_physics_process(false)
	car.muds = car.muds.filter(func(f: MudField) -> bool: return view.is_ancestor_of(f))
	car.mud = car.muds[0]
	car.sync = Sync.new()
	car.add_child(car.sync)
	car.sync.mine = cars.is_empty()
	car.freeze = not car.sync.mine
	car.engine_on = true
	cars.append(car)


func _run() -> void:
	await _ticks(2)
	var wanted := OS.get_cmdline_user_args()
	for g: String in GROUPS:  # группы продолжают друг друга
		for f: String in GROUPS[g]:
			await call(f)
		if g in wanted:
			break


func _tick() -> void:
	var car := cars[driver]
	robot.drive(car, order, DT)
	car._simulate(DT)
	highest = maxf(highest, car.global_position.y)
	_net_tick()


## Сетевая часть тика у обоих и доставка почты.
func _net_tick() -> void:
	for id in 2:
		Net.me = id + 1
		cars[id]._mud_tick(DT)
	_deliver()


func _deliver() -> void:
	while not Net.mail.is_empty():
		var letter: Array = Net.mail.pop_front()
		Net.me = letter[0]
		cars[letter[0] - 1].callv(letter[1], letter[2])


func _put(z: float) -> void:
	order = Vector3(0, 0, 1)
	var car := cars[driver]
	car.four_wheel_drive = true
	car.low_range = true
	car._set_gear(1)
	car.place(Transform3D(Basis.IDENTITY, Vector3(0, car.muds[FIRST]._ground.height(0, z) + 0.05, z)))
	await _ticks(120)


func _ride(seconds: float) -> void:
	order = Vector3(0.6, 0, 0)
	await _ticks(roundi(seconds / DT))
	order = Vector3(0, 0, 1)


## Дослать всё, что в очередях. Плитки шлются не чаще SEND_EVERY настоящего времени, поэтому ждём по часам.
func _settle() -> void:
	get_tree().physics_frame.disconnect(_tick)
	for _i in 400:
		_net_tick()
		OS.delay_msec(2)
	get_tree().physics_frame.connect(_tick)


func _data(id: int, field: int) -> PackedFloat32Array:
	return cars[id].muds[field].data.duplicate()


func _clean(id: int, field: int) -> bool:
	var mud := cars[id].muds[field]
	for k in mud.rest_y.size():
		if mud.data[k * 2] != mud.rest_y[k] or mud.data[k * 2 + 1] != 0.0:
			return false
	return mud.touched_tiles().is_empty()


## Наибольшая разница карт у двух игроков: высота, размешанность.
func _gap(field: int) -> Vector2:
	var a := cars[0].muds[field].data
	var b := cars[1].muds[field].data
	var out := Vector2.ZERO
	for k in range(0, a.size(), 2):
		out = out.max(Vector2(absf(a[k] - b[k]), absf(a[k + 1] - b[k + 1])))
	return out


## Карты совпали с точностью пакета, и поле при этом изъезжено.
## Мельче порога изменения не шлются. Если ячейку мяли owners владельцев подряд, их пороги складываются.
func _same(title: String, field: int, owners := 1) -> void:
	var gap := _gap(field)
	var tiles := cars[1].muds[field].touched_tiles()
	check(title, gap.x < 0.0041 * owners and gap.y < 0.041 * owners and tiles == cars[0].muds[field].touched_tiles() and not tiles.is_empty(),
		"плиток %d, расхождение %.4f м и %.3f" % [tiles.size(), gap.x, gap.y])


# ---------------------------------------------------------------- Проверки

func _order() -> void:
	var names := cars.map(func(c: Bukhanka) -> Array: return c.muds.map(func(f: MudField) -> String: return f.name))
	check("Номера полей одинаковы, хотя созданы в разном порядке", names[0] == ["Mud", "MudPit"] and names[1] == names[0], str(names))
	var tree := get_tree()
	check("Поле под точкой", MudField.under(tree, Vector3.ZERO).name == &"Mud" and MudField.under(tree, Vector3(0, 0, 40)).name == &"MudPit" and MudField.under(tree, Vector3(0, 0, 20)) == null)


func _drive_first() -> void:
	var second := _data(0, SECOND)
	await _put(3.0)
	await _ride(3.0)
	check("Колёса мнут поле, в котором стоит машина", cars[0].mud == cars[0].muds[FIRST] and not _clean(0, FIRST) and cars[0].sink[2] > 0.03, "утонула на %.2f м" % cars[0].sink[2])
	check("Второе не меняется", _data(0, SECOND) == second and _clean(0, SECOND) and _clean(1, SECOND))


func _drive_second() -> void:
	var left := cars[0].muds[FIRST]._queue.size()
	highest = -INF
	# Переезжаем сразу, хвост первого поля ещё в очереди
	await _put(43.0)
	check("Переставили в другое поле: встала без прыжка", left > 0 and highest < 0.0 and cars[0].mud == cars[0].muds[SECOND], "в очереди было плиток: %d, выше всего %.2f м" % [left, highest])
	var first := _data(0, FIRST)
	await _ride(3.0)
	check("Теперь мнётся второе", not _clean(0, SECOND) and cars[0].sink[2] > 0.03, "утонула на %.2f м" % cars[0].sink[2])
	check("Первое больше не меняется", _data(0, FIRST) == first)
	await _settle()
	_same("Хвост покинутого поля дослался", FIRST)
	_same("Второе поле у зрителя такое же", SECOND)
	# Зритель считает, насколько утонули колёса, по полю под машиной
	cars[0]._publish()
	cars[1].global_transform = cars[0].global_transform
	cars[1].net_travel = cars[0].net_travel
	for i in 120:
		cars[1]._receive(DT)
	check("Зритель видит колёса в том же поле", cars[1].mud == cars[1].muds[SECOND] and absf(cars[1].sink[2] - cars[0].sink[2]) < 0.03, "%.2f и %.2f м" % [cars[1].sink[2], cars[0].sink[2]])


func _late() -> void:
	for mud in cars[1].muds:
		mud.reset()
	cars[1]._mud_asked = false
	cars[1]._mud_timer = 0.0
	await _ride(2.0)  # снимок идёт, а машина едет дальше
	await _settle()
	check("Опоздавший получил снимок целиком", cars[1]._mud_asked and cars[0]._mud_guests.is_empty())
	_same("  первое поле", FIRST)
	_same("  второе поле", SECOND)


func _owner() -> void:
	cars[0].sync.mine = false
	cars[0].freeze = true
	cars[1].sync.mine = true
	cars[1].freeze = false
	cars[1]._take_over()
	driver = 1
	var before := _data(0, FIRST)
	await _put(5.0)
	await _ride(2.0)
	await _put(20.0)  # остановилась между полями
	await _settle()
	check("Новый владелец ездит, прежний получает", _data(0, FIRST) != before)
	_same("  первое поле", FIRST, 2)
	_same("  второе поле", SECOND, 2)


func _bad_packets() -> void:
	var was := [_data(0, FIRST), _data(0, SECOND)]
	var tiles := cars[1].muds[FIRST].touched_tiles()
	var packet := cars[1].muds[FIRST].snapshot(tiles)
	packet[-1] = packet[-1] ^ 0x55
	Net.me = 1
	for n: int in [-1, 2, 99, -9223372036854775808]:
		cars[0].rpc_mud(2, n, packet)
	cars[0].rpc_mud(1, FIRST, packet)
	var alien := PackedByteArray()
	alien.resize(40)
	alien.fill(255)
	for bytes: PackedByteArray in [PackedByteArray(), packet.slice(0, 20), alien]:
		cars[0].rpc_mud(2, FIRST, bytes)
	check("Чужой номер поля, своё эхо и битый пакет пропущены", [_data(0, FIRST), _data(0, SECOND)] == was)
	cars[0].rpc_mud(2, FIRST, packet)
	check("  а с верным номером тот же пакет принят", _data(0, FIRST) != was[FIRST] and _data(0, SECOND) == was[SECOND])


func _reset() -> void:
	get_tree().physics_frame.disconnect(_tick)
	Net.me = 2
	cars[1].perform_driver(&"reset_mud")
	_deliver()
	check("Сброс ровняет все поля у обоих", _clean(0, FIRST) and _clean(0, SECOND) and _clean(1, FIRST) and _clean(1, SECOND))
	get_tree().physics_frame.connect(_tick)
	await _settle()
	check("  и после него ничего не приходит", _clean(0, FIRST) and _clean(0, SECOND))
