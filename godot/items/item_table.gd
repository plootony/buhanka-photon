class_name ItemTable
extends Node3D
## Список лежащих предметов. Пока предмет никто не трогает, он не узел и не сетевой объект, а строка: вид, место, состояние.
##
## Сеть. Список ведёт владелец этого узла, то есть мастер комнаты. Начальную раскладку все строят сами из одного числа (LAYOUT),
## дальше по сети идут только изменения (ADD, GIVE), у каждого свой номер rev. Не сошёлся с net_rev — опоздавший
## или потерявший пакет просит список целиком; поэтому же смена мастера ничего не теряет.
##   - Взять или столкнуть: просьба rpc_ask, строку отдают одному (GIVE), он и создаёт обычный PickupItem с net_row = номер строки.
##     Остальные рисуют строку, пока предмет до них не дойдёт. Взявший вышел, не успев создать, — строку возвращает мастер.
##   - Предмет пролежал REST секунд: его владелец выбирает новый номер, пишет его в net_row с минусом и шлёт rpc_put. Строка появилась — убирает предмет.
##
## У себя каждый рисует строки пачками по ячейкам, а рядом со своим игроком и своей машиной ставит им спящие тела (RowBody):
## об них спотыкаются, их сталкивают. Сдвинутое тело просит строку себе и продолжает катиться уже предметом.

const LocalSpawner := preload("res://game/local_spawner.gd")
const CELL := 16.0 ## Сторона ячейки, м
const REST := 5 ## Столько секунд предмет лежит спокойно, прежде чем стать строкой
const MOVED := 0.015 ## Тело сдвинулось на столько, м, — строку пора превращать в предмет
const SEEN := 120.0 ## Видно на столько своих размеров
const SHADED := 60.0 ## И на столько бросает тень
const SHADE_FROM := 0.35 ## Мельче этого, м, тени нет вовсе
const FADE := 8.0 ## Исчезает плавно на стольких метрах
const SECOND := 120 ## Тиков в секунде
const PACKET := 900 ## байт
const ID_STEP := 1 << 20 ## Номера строк, которые завёл игрок, начинаются с его номера × ID_STEP, раскладка — с единицы

enum { LAYOUT, ADD, GIVE }

## Какие сцены бывают строками. Порядок у всех одинаковый: по сети идёт номер.
static var kinds: Array[PackedScene] = []
## Что и в каком состоянии раскладывает scatter(): [номер вида, состояние].
static var scattered: Array[Array] = []
static var returning := true ## Возвращать ли предметы в список. Тесты выключают, когда держат ссылку на лежащий предмет
static var live: ItemTable


class Row:
	var id := 0
	var kind := 0
	var at := Transform3D.IDENTITY
	var state := PackedByteArray()
	var view: View
	var cell: Cell
	var body: RowBody
	var back := false ## Пришла отдельно (ADD), а не раскладкой
	var given := 0 ## Кому отдана: предмет вот-вот появится
	var since := 0 ## Когда, по счёту _tick


## Вид строки: образец предмета и всё, что с него снято.
class View:
	var sample: PickupItem
	var parts: Array[Array] = [] ## [сетка, материал, место]. Пусто — рисуем каждую строку своей копией образца
	var box := AABB() ## Куда целиться, чтобы взять
	var seen := 0.0
	var shaded := 0.0


class Cell:
	var middle := Vector3.ZERO
	var rows: Array[Row] = []
	var nodes := {} ## View → Array[Node3D]: нарисованное сейчас
	var shade := {} ## View → с тенью ли


## Тело строки. Спит, пока не толкнут.
class RowBody extends RigidBody3D:
	var row: Row
	var asked := 0 ## Когда просили строку


@onready var sync: Node = $FusionSharedReplicator

var net_rev := -1 ## Номер последнего изменения у мастера

var rev := -1 ## И у меня. Меньше нуля — список ещё не пришёл
var rows: Dictionary[int, Row] = {} ## Лежащие
var _given: Dictionary[int, Row] = {} ## Отданные, но предмета ещё не видно
var _seed := 0
var _count := 0
var _cells: Dictionary[Vector2i, Cell] = {}
var _order: Array[Cell] = [] ## Ячейки по порядку обхода
var _at := 0.0
var _place := 0
var _views: Array[Dictionary] = [] ## По видам: look_key → View
var _dirty := {} ## [ячейка, вид] → перерисовать
var _asked: Dictionary[int, Array] = {} ## Мои просьбы: номер строки → [взять ли в руки, когда просили]
var _news := StreamPeerBuffer.new()
var _told := 0 ## Каким был rev до этих изменений
var _next_id := 0
var _bodies: Array[RowBody] = []
var _awake: Array[RowBody] = []
var _fresh: Array[RowBody] = [] ## Поставлены в этом тике
var _queue: Array[Row] = [] ## Ждут тела
var _near: Array[Row] = [] ## До чего может дотянуться свой игрок
var _use: Interactable ## На что он смотрит
var _tick := 0
var _off := 0 ## Сколько секунд список не сходится с мастером
var _stuck := 0 ## Каким rev был секунду назад
var _guests: Dictionary[int, Array] = {} ## Кому отправляем список целиком
var _waiting := false ## Сами его попросили
var _parts: Array[PackedByteArray] = [] ## Что уже пришло
var _got := 0 ## Сколько было секунду назад
var _stream := 0 ## Из какой отправки: повторную с прежней не мешаем
var _late: Array[PackedByteArray] = [] ## Изменения, пришедшие посреди него


## Заполнить kinds и scattered. Не preload: PickupItem знает этот класс, а сцены — PickupItem.
static func know_kinds() -> void:
	if kinds.is_empty():
		kinds.assign([load("res://items/canister.tscn"), load("res://parts/car_part.tscn")])
		for fluid: Canister.Fluid in [Canister.Fluid.NONE, Canister.Fluid.FUEL, Canister.Fluid.WATER, Canister.Fluid.OIL]:
			scattered.append([0, Canister.packed(fluid, Canister.CAPACITY if fluid else 0.0)])


func _enter_tree() -> void:
	know_kinds()
	live = self


func _exit_tree() -> void:
	if live == self:
		live = null


func _ready() -> void:
	process_priority = 30 # после предметов: строка пропадает в том же кадре, где появился предмет
	_next_id = Net.local_id() * ID_STEP
	sync.authority_requested.connect(func(_id: int) -> bool: return true)


## Начать список. Зовёт тот, кто создал этот узел.
func begin() -> void:
	rev = 0
	net_rev = 0


## Разложить count предметов вдоль дороги; всё прежнее пропадает. Только у мастера и один раз за игру: взятое из прежней раскладки помнит свои номера.
func scatter(from_seed: int, count: int) -> void:
	var news := _change(LAYOUT)
	news.put_u32(from_seed)
	news.put_u32(count)
	_lay(from_seed, count)


func _lay(from_seed: int, count: int) -> void:
	for row: Row in rows.values() + _given.values():
		_erase(row)
	_seed = from_seed
	_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = from_seed
	for id in range(1, count + 1): # ноль — «без строки» в net_row
		var what: Array = scattered[rng.randi() % scattered.size()]
		var row := Row.new()
		row.id = id
		row.kind = what[0]
		row.state = what[1]
		var p := Vector3.ZERO
		for i in 20:
			p = Land.road_at(rng.randf_range(20.0, Land.road_length - 20.0)) * Vector3(rng.randf_range(6.5, 30.0) * (1.0 if rng.randf() < 0.5 else -1.0), 0.0, 0.0)
			p.y = Land.height(p.x, p.z)
			if p.y > Land.WATER + 0.3:
				break
		var up := Land.normal(p.x, p.z)
		var turn := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, rng.randf() * TAU)
		row.at = Transform3D(turn, p - up * _view(row).sample.rest_box().position.y)
		_insert(row)


# ---------------------------------------------------------------- Строки

func _insert(row: Row) -> void:
	rows[row.id] = row
	row.given = 0
	row.view = _view(row)
	var key := Vector2i((Vector2(row.at.origin.x, row.at.origin.z) / CELL).floor())
	if not _cells.has(key):
		var cell := Cell.new()
		cell.middle = Vector3((key.x + 0.5) * CELL, row.at.origin.y, (key.y + 0.5) * CELL)
		_cells[key] = cell
		_order.append(cell)
	row.cell = _cells[key]
	row.cell.rows.append(row)
	_dirty[[row.cell, row.view]] = true


## Строки больше нет нигде: ни в списке, ни на картинке, ни в физике.
func _erase(row: Row) -> void:
	rows.erase(row.id)
	_given.erase(row.id)
	_asked.erase(row.id)
	row.cell.rows.erase(row)
	_dirty[[row.cell, row.view]] = true
	_near.erase(row)
	_drop_body(row)


func _view(row: Row) -> View:
	while _views.size() <= row.kind:
		_views.append({})
	var known := _views[row.kind]
	if known:
		var old: View = known.get((known.values()[0] as View).sample.look_key(row.state))
		if old:
			return old
	var item := LocalSpawner.localize(kinds[row.kind].instantiate()) as PickupItem
	add_child(item)
	item.become_sample()
	item.unpack(row.state)
	var view := View.new()
	view.sample = item
	var size := item.rest_box().size.length()
	view.seen = clampf(size * SEEN, 30.0, 150.0)
	view.shaded = minf(size * SHADED, view.seen) if size > SHADE_FROM else 0.0
	var use := item.use_area.get_node(^"Shape") as CollisionShape3D
	view.box = use.transform * _bounds(use.shape)
	var meshes: Array[Node] = [item.get_node(^"Mesh")]
	meshes.append_array(meshes[0].find_children("*", "MeshInstance3D", true, false))
	for m: MeshInstance3D in meshes:
		var own := m.has_meta(&"look")
		for s in m.get_surface_override_material_count():
			own = own or m.get_surface_override_material(s) != null
		if own: # свой износ или спущенная шина: в пачку не сложить
			view.parts.clear()
			break
		view.parts.append([m.mesh, m.material_override, item.global_transform.affine_inverse() * m.global_transform])
	known[item.look_key(row.state)] = view
	return view


## Не get_debug_mesh(): с ним Godot собирает отладочный шейдер, при пустом кеше это кадр в 30–60 мс.
static func _bounds(shape: Shape3D) -> AABB:
	var size := Vector3.ZERO
	if shape is BoxShape3D:
		size = shape.size
	elif shape is SphereShape3D:
		size = Vector3.ONE * shape.radius * 2.0
	elif shape is CylinderShape3D or shape is CapsuleShape3D:
		size = Vector3(shape.radius * 2.0, shape.height, shape.radius * 2.0)
	else:
		return shape.get_debug_mesh().get_aabb()
	return AABB(size * -0.5, size)


# ---------------------------------------------------------------- Изменения по сети

## Следующее изменение: сюда дописывают, какое. За тик их копится один пакет.
func _change(what: int) -> StreamPeerBuffer:
	if _news.get_size() > PACKET:
		_send_news()
	if _news.get_size() == 0:
		_told = rev
	rev += 1
	net_rev = rev
	_news.put_u8(what)
	return _news


func _write(to: StreamPeerBuffer, row: Row) -> void:
	to.put_u32(row.id)
	to.put_u8(row.kind)
	var p := row.at.origin
	for v: float in [p.x, p.y, p.z]:
		to.put_float(v)
	var q := row.at.basis.get_rotation_quaternion()
	for v: float in [q.x, q.y, q.z, q.w]:
		to.put_16(roundi(v * 32767.0))
	to.put_u8(row.state.size())
	to.put_data(row.state)


func _read(from: StreamPeerBuffer) -> Row:
	var row := Row.new()
	row.back = true
	row.id = from.get_u32()
	row.kind = from.get_u8()
	var p := Vector3(from.get_float(), from.get_float(), from.get_float())
	var q := Quaternion(from.get_16(), from.get_16(), from.get_16(), from.get_16()).normalized()
	row.at = Transform3D(Basis(q), p)
	row.state = from.get_data(from.get_u8())[1]
	return row


## Строка появилась.
func _add(row: Row) -> void:
	for old: Row in [rows.get(row.id), _given.get(row.id)]:
		if old:
			_erase(old)
	_insert(row)
	var item := _item_of(-row.id)
	if item and item.sync.has_authority():
		replace(item)


## Строку отдали игроку.
func _give(id: int, player_id: int) -> void:
	var row: Row = rows.get(id)
	if row == null:
		return
	rows.erase(id)
	_given[id] = row
	row.given = player_id
	row.since = _tick
	_near.erase(row)
	var old := _item_of(-id)
	if _item_of(id):
		_erase(row)
	elif player_id == Net.local_id() and old and old.sync.has_authority():
		old.net_row = id # забрал строку назад, см. replace()
	elif player_id == Net.local_id():
		_make(row)
	else:
		_asked.erase(id)
		_drop_body(row) # сдвинул не я: дальше его ведёт тот, кому досталось
		if old and old.sync.has_authority(): # мой предмет не успел исчезнуть, а строку уже взяли: их стало бы два
			get_tree().get_first_node_in_group(&"spawner").despawn(old)
		wake_around(row.at.origin)


## Строка моя: вместо неё обычный предмет.
func _make(row: Row) -> void:
	var in_hands: bool = _asked.get(row.id, [false])[0]
	var item: PickupItem = get_tree().get_first_node_in_group(&"spawner").spawn(kinds[row.kind])
	item.unpack(row.state)
	item.global_transform = row.at
	if is_instance_valid(row.body):
		item.global_transform = row.body.global_transform
		item.linear_velocity = row.body.linear_velocity
		item.angular_velocity = row.body.angular_velocity
	item.reset_physics_interpolation()
	item.net_row = row.id # здесь пропадают строка и её тело, см. arrived()
	if in_hands and Net.local_player:
		item.deliver(Net.local_id())
	wake_around(row.at.origin)


func _item_of(id: int) -> PickupItem:
	for item: PickupItem in get_tree().get_nodes_in_group(&"items"):
		if item.net_row == id and not item.is_queued_for_deletion():
			return item
	return null


## Предмет дошёл до нас: его строку больше не рисуем.
func arrived(item: PickupItem) -> void:
	var row: Row = _given.get(item.net_row)
	if row:
		_erase(row)


## Строка этого предмета уже есть: убираем предмет. А если его успели толкнуть — забираем назад строку.
func replace(item: PickupItem) -> void:
	var row := rows[-item.net_row]
	if item.can_lie() and item.global_position.distance_to(row.at.origin) < 0.02:
		get_tree().get_first_node_in_group(&"spawner").despawn(item)
	elif not _asked.has(row.id):
		_ask(row, false)


@rpc("any_peer")
func rpc_news(packet: PackedByteArray) -> void:
	if _waiting:
		_late.append(packet)
	elif not sync.has_authority():
		_apply(packet)


func _apply(packet: PackedByteArray) -> void:
	var from := StreamPeerBuffer.new()
	from.data_array = packet
	if from.get_32() != rev:
		return # пропустили что-то: look_over() попросит весь список
	while from.get_position() < from.get_size():
		match from.get_u8():
			LAYOUT:
				_lay(from.get_u32(), from.get_u32())
			ADD:
				_add(_read(from))
			GIVE:
				_give(from.get_u32(), from.get_u16())
		rev += 1


func _send_news() -> void:
	if _news.get_size() == 0:
		return
	var packet := PackedByteArray([0, 0, 0, 0])
	packet.encode_s32(0, _told)
	packet.append_array(_news.data_array)
	_news.clear()
	Net.rpc_to_others(rpc_news, packet)


# ---------------------------------------------------------------- Просьбы

## Строку — мне: в руки или потому, что я её сдвинул.
func _ask(row: Row, in_hands: bool) -> void:
	_asked[row.id] = [in_hands, _tick]
	Net.rpc_to_owner(rpc_ask, row.id, Net.local_id())


@rpc("any_peer")
func rpc_ask(id: int, player_id: int) -> void:
	if not sync.has_authority() or not rows.has(id):
		return # уже отдана другому
	var news := _change(GIVE)
	news.put_u32(id)
	news.put_u16(player_id)
	_give(id, player_id)


## Предмет успокоился: просим завести строку. Он исчезнет, когда она появится.
func put(item: PickupItem) -> void:
	var row := Row.new()
	if item.net_row >= 0:
		_next_id += 1
		item.net_row = -_next_id
	row.id = -item.net_row
	row.kind = kind_of(item)
	row.at = item.global_transform.orthonormalized()
	row.state = item.pack()
	var packet := StreamPeerBuffer.new()
	_write(packet, row)
	Net.rpc_to_owner(rpc_put, packet.data_array)


@rpc("any_peer")
func rpc_put(packet: PackedByteArray) -> void:
	var from := StreamPeerBuffer.new()
	from.data_array = packet
	var row := _read(from)
	if sync.has_authority() and rev >= 0 and not rows.has(row.id) and not _given.has(row.id):
		_publish(row)


func _publish(row: Row) -> void:
	_write(_change(ADD), row)
	_add(row)


func kind_of(item: PickupItem) -> int:
	return kinds.find_custom(func(k: PackedScene) -> bool: return k.resource_path == item.scene_file_path)


# ---------------------------------------------------------------- Список целиком: опоздавшему и отставшему

## Раз в секунду.
func _look_over() -> void:
	var mine: bool = sync.has_authority()
	if not mine and sync.get_owner_id() == 0 and Net.is_master():
		sync.want_authority(true)
	_off = _off + 1 if rev < 0 or (not mine and rev != net_rev and rev == _stuck) else 0 # меняется — значит, просто ещё в пути
	_stuck = rev
	if mine and rev >= 0:
		net_rev = rev
	elif mine and _off > 3: # мастером стал тот, кто сам не успел получить список, и взять его не у кого
		rev = 0
	elif _off % 3 == (1 if rev < 0 else 2) and _parts.size() == _got: # если список уже идёт, не перебиваем
		_waiting = true
		_parts.clear()
		if mine:
			Net.rpc_to_others(rpc_want_all, Net.local_id())
		elif sync.get_owner_id() != 0:
			Net.rpc_to_owner(rpc_want_all, Net.local_id())
	_got = _parts.size()
	for id: int in _asked.keys():
		if _tick - _asked[id][1] > 2 * SECOND:
			_asked.erase(id) # просьба пропала вместе с прежним мастером
	for row: Row in _given.values():
		var gone: bool = Net.player_by_id(row.given) == null
		if mine and _tick - row.since > (1.5 if gone else 3.0) * SECOND: # взявший вышел или не узнал, что строка его
			_publish(row)
		elif _tick - row.since > 6 * SECOND:
			_erase(row)


@rpc("any_peer")
func rpc_want_all(player_id: int) -> void:
	if rev < 0:
		return
	_send_news() # иначе они пришли бы ему второй раз
	var out := StreamPeerBuffer.new()
	out.put_32(rev)
	out.put_u32(_seed)
	out.put_u32(_count)
	var left := PackedByteArray() # что осталось от раскладки, по биту на строку
	left.resize(ceili(_count / 8.0))
	var added: Array[Row] = []
	for row: Row in rows.values():
		if row.id <= _count and not row.back:
			left[row.id - 1 >> 3] |= 1 << (row.id - 1 & 7)
		else:
			added.append(row)
	out.put_data(left)
	out.put_u32(added.size())
	for row in added:
		_write(out, row)
	var all := out.data_array
	var parts := range(0, all.size(), PACKET).map(func(i: int) -> PackedByteArray: return all.slice(i, i + PACKET))
	_guests[player_id] = [0, parts + [PackedByteArray()], randi()] # пустой пакет — конец


@rpc("any_peer")
func rpc_all(stream: int, number: int, part: PackedByteArray) -> void:
	if not _waiting or number != _parts.size() or (number > 0 and stream != _stream):
		return # уже получили или это хвост прежней отправки
	_stream = stream
	_parts.append(part)
	if not part.is_empty():
		return
	var from := StreamPeerBuffer.new()
	var all := PackedByteArray()
	for p in _parts:
		all.append_array(p)
	_parts.clear()
	from.data_array = all
	var number_now := from.get_32()
	_lay(from.get_u32(), from.get_u32())
	var left: PackedByteArray = from.get_data(ceili(_count / 8.0))[1]
	for i in _count:
		if not left[i >> 3] & 1 << (i & 7):
			_erase(rows[i + 1])
	for i in from.get_u32():
		_add(_read(from))
	rev = number_now
	_off = 0
	_waiting = false
	for packet in _late:
		_apply(packet)
	_late.clear()


func _send_all() -> void:
	for id: int in _guests.keys():
		var work := _guests[id] # [номер пакета, пакеты, номер отправки]
		for i in 2:
			Net.rpc_to_player(id, rpc_all, work[2], work[0], work[1][work[0]])
			work[0] += 1
			if work[0] == work[1].size():
				_guests.erase(id)
				break


# ---------------------------------------------------------------- Каждый тик

func _physics_process(_delta: float) -> void:
	_tick += 1
	if _tick % SECOND == 0:
		_look_over()
	if _tick % 4 == 0:
		_send_all()
	if _tick % 12 == 0:
		_find_near()
	_lull()
	for i in mini(_queue.size(), 4):
		_embody(_queue.pop_back())
	for i in range(_awake.size() - 1, -1, -1):
		_follow(_awake[i])
	_send_news()


## Кому рядом нужны настоящие тела: своему игроку, своей машине и предметам, которые ещё катятся. [где, как далеко]
func _spots() -> Array[Array]:
	var out: Array[Array] = []
	var me := Net.local_player
	if me and me.net_vehicle_id == 0:
		out.append([me.global_position, 3.5])
	for bus: Bukhanka in get_tree().get_nodes_in_group(&"vehicles"):
		if bus.sync.has_authority():
			out.append([bus.global_position + bus.linear_velocity * 0.3, 6.0 + bus.linear_velocity.length() * 0.3])
	for item: PickupItem in get_tree().get_nodes_in_group(&"items"):
		if item.is_moving():
			out.append([item.global_position + item.linear_velocity * 0.1, 1.5 + item.linear_velocity.length() * 0.1])
	return out


func _find_near() -> void:
	_queue.clear()
	var spots := _spots()
	for body: RowBody in _bodies.duplicate():
		if body.sleeping and not _asked.has(body.row.id) and not spots.any(func(s: Array) -> bool: return body.global_position.distance_to(s[0]) < s[1] + 2.0):
			_drop_body(body.row)
	for s in spots:
		_queue.append_array(_within(s[0], s[1]).filter(func(row: Row) -> bool: return row.body == null and row not in _queue))
	_near.clear()
	var me := Net.local_player
	if me:
		_near = _within(me.head.global_position, me.REACH + 1.5)


func _within(at: Vector3, far: float) -> Array[Row]:
	var out: Array[Row] = []
	var from := Vector2i((Vector2(at.x - far, at.z - far) / CELL).floor())
	var to := Vector2i((Vector2(at.x + far, at.z + far) / CELL).floor())
	for i in range(from.x, to.x + 1):
		for j in range(from.y, to.y + 1):
			var cell: Cell = _cells.get(Vector2i(i, j))
			if cell:
				for row in cell.rows:
					if row.given == 0 and row.at.origin.distance_squared_to(at) < far * far:
						out.append(row)
	return out


# ---------------------------------------------------------------- Тела

## Поставить тела сразу: сюда сейчас переставят машину, и ей нужно увидеть, что место занято.
func crowd(at: Vector3, far: float) -> void:
	for row in _within(at, far):
		if row.body == null:
			_embody(row)


func _embody(row: Row) -> void:
	for item: PickupItem in get_tree().get_nodes_in_group(&"items"):
		if item.global_position.distance_to(row.at.origin) < 0.1:
			return # прежний предмет ещё не исчез, два тела в одном месте вытолкнули бы друг друга
	var sample := row.view.sample
	sample.unpack(row.state)
	var body := RowBody.new()
	body.row = row
	body.mass = sample.mass
	body.center_of_mass_mode = sample.center_of_mass_mode
	body.center_of_mass = sample.center_of_mass
	body.continuous_cd = sample.continuous_cd
	body.physics_material_override = sample.physics_material_override
	body.collision_layer = Net.LAYER_ITEMS
	body.collision_mask = 0
	body.gravity_scale = 0.0
	for child in sample.get_children():
		if child is CollisionShape3D:
			var shape := CollisionShape3D.new()
			shape.shape = child.shape
			shape.transform = child.transform
			body.add_child(shape)
	body.transform = row.at
	row.body = body
	add_child(body)
	_bodies.append(body)
	_fresh.append(body)


## Jolt будит каждое новое тело, усыпить его можно только тиком позже. Этот тик оно никуда не падает и ни во что не упирается.
func _lull() -> void:
	for body in _fresh:
		if is_instance_valid(body) and not body.is_queued_for_deletion():
			body.gravity_scale = 1.0
			body.collision_mask = Net.LAYER_WORLD | Net.LAYER_ITEMS
			body.sleeping = true
			body.sleeping_state_changed.connect(_on_body_woke.bind(body))
	_fresh.clear()


func _on_body_woke(body: RowBody) -> void:
	if not body.sleeping and body not in _awake:
		_awake.append(body)


## Разбуженное тело: сдвинулось — просим строку себе, улеглось на место — забываем.
func _follow(body: RowBody) -> void:
	var row := body.row
	if body.asked == 0 and body.global_position.distance_to(row.at.origin) < MOVED and body.global_basis.y.dot(row.at.basis.y) > 0.999:
		if body.sleeping:
			_awake.erase(body)
		return
	if body.asked == 0: # дальше его видно там, где тело, а не там, где строка
		body.add_child(row.view.sample.get_node(^"Mesh").duplicate())
		_dirty[[row.cell, row.view]] = true
	if body.asked == 0 or _tick - body.asked > 2 * SECOND:
		body.asked = _tick
		if not _asked.has(row.id):
			_ask(row, false)


func _drop_body(row: Row) -> void:
	if row.body == null:
		return
	var body := row.body
	row.body = null
	if body.asked:
		_dirty[[row.cell, row.view]] = true
	_bodies.erase(body)
	_awake.erase(body)
	body.queue_free()


## Отсюда что-то убрали: то, что на нём лежало, должно упасть.
func wake_around(at: Vector3) -> void:
	for body in _bodies:
		if body.global_position.distance_to(at) < 1.0 and body not in _fresh:
			body.sleeping = false
			_on_body_woke(body)
	for item: PickupItem in get_tree().get_nodes_in_group(&"items"):
		if item.sleeping and not item.freeze and item.sync.has_authority() and item.global_position.distance_to(at) < 1.0:
			item._wake()


# ---------------------------------------------------------------- Взаимодействие

## Первая строка на отрезке от from до to и место попадания: [зона, место] или [].
func aim(from: Vector3, to: Vector3) -> Array:
	var found: Row = null
	for row in _near:
		var back := row.at.affine_inverse()
		var hit: Variant = row.view.box.intersects_segment(back * from, back * to)
		if hit != null:
			found = row
			to = row.at * (hit as Vector3)
	if found == null:
		return []
	if not is_instance_valid(_use) or _use.index != found.id:
		if is_instance_valid(_use):
			_use.queue_free()
		_use = Interactable.new()
		_use.index = found.id
		add_child(_use)
	return [_use, to]


func get_actions(player: Node, it: Interactable) -> Array:
	var row: Row = rows.get(it.index)
	if row == null or _asked.has(row.id):
		return []
	row.view.sample.unpack(row.state)
	return row.view.sample.get_actions(player, it)


func perform(player: Node, it: Interactable, _id: StringName) -> void:
	var row: Row = rows.get(it.index)
	if row and player.net_held == null and not _asked.has(row.id) and not _asked.values().any(func(a: Array) -> bool: return a[0]):
		_ask(row, true)


# ---------------------------------------------------------------- Вид

func _process(delta: float) -> void:
	var eye := get_viewport().get_camera_3d()
	if eye:
		_at += _order.size() * minf(delta * 4.0, 1.0) # все ячейки за четверть секунды
		while _at >= 1.0:
			_at -= 1.0
			_place = (_place + 1) % _order.size()
			_look_at_cell(_order[_place], eye.global_position)
	for key: Array in _dirty:
		if (key[0] as Cell).nodes.has(key[1]):
			_draw(key[0], key[1])
	_dirty.clear()


func _look_at_cell(cell: Cell, eye: Vector3) -> void:
	var far := (Vector2(eye.x - cell.middle.x, eye.z - cell.middle.z).abs() - Vector2.ONE * CELL * 0.5).max(Vector2.ZERO).length()
	for view: View in cell.nodes.keys():
		if far > view.seen + CELL:
			_clear(cell, view)
	for row in cell.rows:
		var view := row.view
		if far < view.seen + FADE and not cell.nodes.has(view):
			_draw(cell, view)
	for view: View in cell.nodes:
		var shade := far < view.shaded
		if cell.shade.get(view) != shade:
			cell.shade[view] = shade
			for node: Node3D in cell.nodes[view]:
				_shade(node, shade)


func _shade(node: Node3D, on: bool) -> void:
	for g: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false) + ([node] if node is GeometryInstance3D else []):
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _clear(cell: Cell, view: View) -> void:
	for node: Node3D in cell.nodes.get(view, []):
		node.queue_free()
	cell.nodes.erase(view)
	cell.shade.erase(view)


## Нарисовать в ячейке все строки этого вида заново.
func _draw(cell: Cell, view: View) -> void:
	var shade: bool = cell.shade.get(view, false)
	_clear(cell, view)
	var places: Array[Transform3D] = []
	for row in cell.rows:
		if row.view == view and not (row.body and row.body.asked):
			places.append(Transform3D(row.at.basis, row.at.origin - cell.middle))
	if places.is_empty():
		return
	var out: Array[Node3D] = []
	for part in view.parts:
		var m := MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = not Gfx.ultra # как в Gfx.batch: без цвета пачки OpenGL портит цвет вершин
		m.mesh = part[0]
		m.instance_count = places.size()
		for i in places.size():
			m.set_instance_transform(i, places[i] * part[2])
			if m.use_colors:
				m.set_instance_color(i, Color.WHITE)
		var node := MultiMeshInstance3D.new()
		node.multimesh = m
		node.material_override = part[1]
		out.append(node)
	if view.parts.is_empty():
		for place in places:
			var node := view.sample.get_node(^"Mesh").duplicate() as Node3D
			node.transform = place * node.transform
			out.append(node)
	for node in out:
		node.position += cell.middle
		for g: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false) + ([node] if node is GeometryInstance3D else []):
			g.visibility_range_end = view.seen
			g.visibility_range_end_margin = FADE
			g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_shade(node, shade)
		add_child(node)
	cell.nodes[view] = out
	cell.shade[view] = shade
