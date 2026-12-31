extends "res://tests/base_test.gd"
## Износ деталей: число look, правила ремонта, начальная раздача, потом настоящая игра в локальном режиме —
## деталь уносит свой износ и приносит обратно, склад, вышедший игрок, чужая копия.
##   godot --headless --fixed-fps 120 --path godot tests/look_test.tscn

const P := Bukhanka.Part
const ActionHold := preload("res://interaction/action_hold.gd")
const BAD := 13 | 9 << 4 | 6 << 8

var main: Node3D
var bus: Bukhanka
var me: NetPlayer


## Машина чужая. once — только на первый вопрос: так просьба идёт через Net, а решает её тут же «владелец».
class Foreign extends LocalSync:
	var once := false
	var _asked := false
	func has_authority() -> bool:
		var mine := once and _asked
		_asked = true
		return mine
	func get_owner_id() -> int:
		return 2


func _run() -> void:
	_fields()
	_care()
	_roll()
	_configs()
	await _start()
	if bus and me:
		await _spares()
		await _each_part()
		await _swap_doors()
		await _wheels()
		await _belt()
		await _store()
		await _left()
		await _refusals()
		await _by_net()
		_notes()
		await _copy()


# ---------------------------------------------------------------- Расчёт

func _fields() -> void:
	var bad := 0
	for i in 500:
		var f := [randi_range(0, 15), randi_range(0, 15), randi_range(0, 15), randi_range(0, 2), randi_range(0, 15)]
		var look := PartLook.pack(f[0], f[1], f[2], f[3], f[4])
		bad += int([PartLook.rust(look), PartLook.scuff(look), PartLook.stain(look), PartLook.prep(look), PartLook.paint(look)] != f)
	check("Поля туда и обратно", bad == 0)
	check("Биты по договору", PartLook.pack(1, 2, 3, 1, 5) == 1 | 2 << 4 | 3 << 8 | 1 << 12 | 5 << 14 and PartLook.pack(13, 9, 6) == BAD)
	check("Лишнее обрезается, целая — ноль", PartLook.pack(20, -3, 0) == 15 and PartLook.pack(0, 0, 0) == 0)


func _care() -> void:
	var look := PartLook.pack(12, 7, 9, 0, 3)
	check("Грязную не шкурят, не шпаклюют, не красят", PartCare.sanded(look) == look and PartCare.filled(look) == look and PartCare.painted(look, 5) == look
			and PartCare.sand_blocked(look) == "Сначала помойте" and PartCare.fill_blocked(look) == "Сначала снимите ржавчину" and PartCare.paint_blocked(look, 5) == "Сначала помойте")
	look = PartCare.washed(look)
	check("Помыли: пятен нет, остальное как было", look == PartLook.pack(12, 7, 0, 0, 3) and PartCare.wash_blocked(look) == "Деталь чистая")
	check("По ржавчине не шпаклюют и не красят", PartCare.filled(look) == look and PartCare.painted(look, 5) == look and PartCare.paint_blocked(look, 5) == "Сначала снимите ржавчину")
	look = PartCare.sanded(look)
	check("Зашкурили: ржавчина помнит место", look == PartLook.pack(12, 7, 0, 1, 3) and PartCare.sand_blocked(look) == "Ржавчина уже снята")
	check("По голому металлу не красят", PartCare.painted(look, 5) == look and PartCare.paint_blocked(look, 5) == "Сначала зашпаклюйте")
	look = PartCare.filled(look)
	check("Зашпаклевали", look == PartLook.pack(12, 7, 0, 2, 3) and PartCare.fill_blocked(look) == "Уже зашпаклёвано" and PartCare.sanded(look) == look)
	var dusty := look | 4 << 8
	check("Запачкалась посреди ремонта: сначала помыть", PartCare.paint_blocked(dusty, 5) == "Сначала помойте" and PartCare.washed(dusty) == look)
	look = PartCare.painted(look, 5)
	check("Покрасили: целая, своего цвета", look == PartLook.pack(0, 0, 0, 0, 5) and PartCare.text(look) == "")
	check("Второй раз тем же цветом незачем, другим можно", PartCare.paint_blocked(look, 5) != "" and PartCare.paint_blocked(look, 0) == "" and PartCare.painted(look, 0) == 0)
	check("Чужой номер краски", PartCare.paint_blocked(look, 16) == "Нет такой краски" and PartCare.painted(look, 16) == look)
	var scratched := PartLook.pack(0, 8, 0)
	check("Царапины без ржавчины закрывает покраска", PartCare.sand_blocked(scratched) == "Ржавчины нет" and PartCare.fill_blocked(scratched) == "Шпаклевать нечего" and PartCare.painted(scratched, 0) == 0)
	var names := {0: "", PartLook.pack(3, 9, 2): "местами ржавая", PartLook.pack(8, 0, 0): "ржавая", BAD: "сильно ржавая, в пятнах",
			PartLook.pack(0, 5, 0): "слегка поцарапанная", PartLook.pack(0, 6, 3): "поцарапанная", PartLook.pack(0, 0, 1): "в пятнах",
			PartLook.pack(12, 7, 0, 1): "зашкурена", PartLook.pack(12, 7, 0, 2): "зашпаклёвана"}
	check("Имена состояний", names.keys().all(func(k: int) -> bool: return PartCare.text(k) == names[k]), str(names.keys().map(PartCare.text)))
	check("Заметка одна на всё", PartCare.note(0) == "" and PartCare.note(0, "Заряд 5 %") == "Заряд 5 %" and PartCare.note(11) == "Деталь сильно ржавая" and PartCare.note(11, "Заряд 5 %") == "Заряд 5 %. Деталь сильно ржавая")
	check("О слабом износе молчит, о ремонте говорит", PartCare.note(10) == "" and PartCare.note(10, "Заряд 5 %") == "Заряд 5 %" and PartCare.note(PartLook.pack(4, 0, 0, 1)) == "Деталь зашкурена")
	check("Называет тот дефект, что сильный", PartCare.note(PartLook.pack(2, 12, 0)) == "Деталь сильно поцарапанная" and PartCare.note(PartLook.pack(0, 2, 12)) == "Деталь в пятнах")


func _roll() -> void:
	for mode in LookRoll.NAMES.size():
		var sum: Array[Vector3] = []
		sum.resize(Bukhanka.LOOK_COUNT)
		var same := true
		var other := 0
		var roof_worse := 0
		var odd := 0
		var bad := 0
		for s in 300:
			var a := LookRoll.roll(mode, s)
			same = same and a == LookRoll.roll(mode, s) and a.size() == Bukhanka.LOOK_COUNT
			other += int(a != LookRoll.roll(mode, s + 1))
			for i in a.size():
				var l := a[i]
				sum[i] += Vector3(PartLook.rust(l), PartLook.scuff(l), PartLook.stain(l)) / 300.0
				bad += int(PartLook.prep(l) == 3 or (PartLook.prep(l) > 0 and (PartLook.rust(l) == 0 or PartLook.stain(l) > 0)) or l >> 18 != 0)
			roof_worse += int(PartLook.rust(a[20]) >= PartLook.rust(a[16]))
			var out := 0
			for i: int in LookRoll.VISIBLE:
				var usual: float = LookRoll.BASE.get(mode, Vector3.ZERO).x * LookRoll.SPOTS[i][1].x
				out += int(absf(PartLook.rust(a[i]) - usual) > usual * 0.3 + 2.0 or (PartLook.scuff(a[i]) <= 2 and PartLook.stain(a[i]) <= 1))
			odd += int(out >= 1 and out <= 2)
		check("%s: зерно решает всё" % LookRoll.NAMES[mode], same and bad == 0 and other == (0 if mode == LookRoll.Mode.PERFECT else 300))
		if LookRoll.BASE.has(mode):
			check("%s: крыша лучше переда, выбиваются одна-две" % LookRoll.NAMES[mode], roof_worse == 0 and odd >= 295, "%d, %d из 300" % [roof_worse, odd])
		print("    ржавчина/царапины/пятна: ", ", ".join(sum.map(func(v: Vector3) -> String: return "%.0f/%.0f/%.0f" % [v.x, v.y, v.z])))


func _configs() -> void:
	var car: FusionReplicationConfig = load("res://vehicle/bukhanka_sync.tres")
	var part: FusionReplicationConfig = load("res://parts/part_sync.tres")
	var i := car.find_property_index(^".:net_looks")
	check("Поля в списках сети", i >= 0 and car.get_property_max_array_capacity(i) == Bukhanka.LOOK_COUNT and part.find_property_index(^".:net_look") >= 0)


# ---------------------------------------------------------------- Игра

func _start() -> void:
	main = load("res://game/polygon.tscn").instantiate()
	add_child(main)
	await _ticks(2)
	var pick: OptionButton = main.look_pick
	check("Меню: четыре состояния, сначала потрёпанная", pick.item_count == 4 and pick.selected == LookRoll.Mode.WORN and pick.text == "потрёпанная", pick.text)
	(main.get_node(^"HUD/Menu/Local") as Button).pressed.emit()
	await _ticks(60)
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer
	check("Машина потрёпанная", bus != null and bus.net_looks.size() == 22 and PartLook.rust(bus.net_looks[16]) > 2 and PartLook.rust(bus.net_looks[21]) > 2, str(bus.net_looks))
	check("Номер на снятой двери там же, где на машине", bus.get_node(^"Doors/Door3/PlateRear").transform.is_equal_approx(CarPart.PLATE_AT))
	var names := bus._look_meshes.map(func(a: Array) -> int: return a.size())
	check("Каждому числу свой меш, кузов отдельно", names == [1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 15], str(names))
	check("Номера кожуха, кузова, ходовой", Bukhanka.LOOK_PARTS[Bukhanka.LOOK_COVER] == P.COVER and Bukhanka.LOOK_PARTS.size() == Bukhanka.LOOK_BODY
			and range(P.CLUTCH + 1).filter(func(p: int) -> bool: return Bukhanka.is_removable(p)) == Array(Bukhanka.LOOK_PARTS))


func _loose() -> Array:
	return get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return i is CarPart and not i.is_queued_for_deletion())


func _beside(part: int) -> void:
	bus.net_doors = 31 | 1 << Bukhanka.HOOD
	var at := bus.to_local(bus.part_transform(part).origin)
	me.global_position = bus.to_global(Vector3(1.9 if at.x >= 0.0 else -1.9, 0.1, at.z) if absf(at.z) < 1.8 else Vector3(at.x, 0.1, at.z + signf(at.z)))
	if part == P.BATTERY:
		me.global_position = bus.door_outside_world(0)
	me.velocity = Vector3.ZERO
	await _ticks(2)


func _detach(part: int) -> CarPart:
	await _beside(part)
	bus.request_detach(part, me.player_id())
	await _ticks(2)
	return me.net_held as CarPart


func _attach(slot: int) -> void:
	await _beside(slot)
	me._install_timer = 0.0
	me.install_held(bus, slot)
	await _ticks(3)


func _take(item: CarPart) -> void:
	item.perform(me, item.use_area, &"take")
	await _ticks(2)


## Разные числа на всех местах, чтобы перепутанное было видно.
func _mark() -> void:
	var looks: Array[int] = []
	for i in Bukhanka.LOOK_COUNT:
		looks.append(PartLook.pack(i % 15 + 1, i / 2, 3, 0, i % 16))
	bus.net_looks = looks
	bus.net_parts = Bukhanka.ALL_PARTS


func _spares() -> void:
	var doors := _loose()
	check("Две запасные двери: идеальная и ржавая", doors.size() == 2 and doors[0].net_part == P.DOOR_0 and doors[1].net_part == P.DOOR_0 and [doors[0].net_look, doors[1].net_look] == [0, BAD])
	await _ticks(240)
	var near := INF
	for d: CarPart in doors:
		for n: Node in main.get_children():
			if n is PartSource or n is FluidSource or n is Canister or n == bus:
				near = minf(near, Vector2(n.global_position.x - d.to_global(d.center_of_mass).x, n.global_position.z - d.to_global(d.center_of_mass).z).length())
	check("Лежат ровно, спокойно и никому не мешают", near > 1.5 and doors.all(func(d: CarPart) -> bool: return d.linear_velocity.length() < 0.05 and d.global_basis.x.y > 0.98 and absf(d.to_global(d.center_of_mass).y) < 0.3),
			"до соседа %.2f м, %s" % [near, doors.map(func(d: CarPart) -> Vector3: return d.to_global(d.center_of_mass))])


func _each_part() -> void:
	for part in Bukhanka.LOOK_PARTS:
		_mark()
		if part == P.ENGINE or part == P.CLUTCH:
			bus.net_parts &= ~(1 << P.BELT)
		if part == P.CLUTCH:
			bus.net_parts &= ~(1 << P.ENGINE)
		var before := bus.net_looks.duplicate()
		var i := Bukhanka.LOOK_PARTS.find(part)
		var item := await _detach(part)
		var off := before.duplicate()
		off[i] = 0
		var gone: bool = item != null and item.net_part == part and item.net_look == before[i] and bus.net_looks == off
		await _attach(part)
		check("Снял и поставил, износ с ней: деталь %d" % part, gone and bus.has_part(part) and me.net_held == null and bus.net_looks == before and bus._shown_looks == before)
	bus.net_parts = Bukhanka.ALL_PARTS


func _swap_doors() -> void:
	_mark()
	var own := bus.look_of(P.DOOR_0)
	var spare: CarPart = _loose()[1]
	var old := await _detach(P.DOOR_0)
	old.drop(me)
	await _ticks(2)
	await _take(spare)
	await _attach(P.DOOR_0)
	check("Ржавая запасная на машине, своя лежит со своим износом", bus.look_of(P.DOOR_0) == BAD and old.net_look == own and not is_instance_valid(spare) and _loose().size() == 2)
	var bad := await _detach(P.DOOR_0)
	check("Сняли запасную: её износ при ней", bad.net_look == BAD)
	bad.drop(me)
	await _ticks(2)
	await _take(old)
	await _attach(P.DOOR_0)
	check("Своя вернулась", bus.look_of(P.DOOR_0) == own and bad.net_look == BAD)


func _wheels() -> void:
	_mark()
	var fl := bus.look_of(P.WHEEL_FL)
	var rr := bus.look_of(P.WHEEL_RR)
	var a := await _detach(P.WHEEL_FL)
	a.drop(me)
	await _ticks(2)
	await _detach(P.WHEEL_RR)
	await _attach(P.WHEEL_FL)
	await _take(a)
	await _attach(P.WHEEL_RR)
	check("Колёса поменялись местами вместе с износом", bus.look_of(P.WHEEL_FL) == rr and bus.look_of(P.WHEEL_RR) == fl and fl != rr and bus.net_parts == Bukhanka.ALL_PARTS)
	var before := bus.net_looks.duplicate()
	bus._set_tire(0, UazBody.Tire.RIM)
	bus.request_tire(0, me.player_id())
	await _ticks(3)
	check("Новая покрышка: диск прежний", bus.tire_state(0) == UazBody.Tire.OK and bus.net_looks == before)


func _belt() -> void:
	_mark()
	var before := bus.net_looks.duplicate()
	before[12] = 0
	bus.motor.belt = 0.0
	await _ticks(3)
	check("Ремень порвался: его износа больше нет, чужой цел", not bus.has_part(P.BELT) and bus.net_looks == before)
	bus.motor = EngineState.new()


func _store() -> void:
	_mark()
	bus.net_parts &= ~(1 << P.BELT)
	var stand := main.get_node(^"BeltSource") as PartSource
	var use := stand.get_node(^"Use") as Interactable
	stand.perform(me, use, &"take")
	await _ticks(2)
	check("Со склада новая без износа", me.net_held is CarPart and me.net_held.net_look == 0)
	await _attach(P.BELT)
	check("И на машине тоже", bus.has_part(P.BELT) and bus.look_of(P.BELT) == 0)
	_mark()
	var old := await _detach(P.BELT)
	stand.perform(me, use, &"return")
	await _ticks(2)
	check("Сданная исчезла вместе с износом", not is_instance_valid(old) and me.net_held == null and bus.look_of(P.BELT) == 0)


func _left() -> void:
	_mark()
	var own := bus.look_of(P.DOOR_1)
	var item := await _detach(P.DOOR_1)
	me.net_held = null
	item.net_holder_id = 2  # державший вышел из игры: игрока 2 нет
	await _ticks(180)
	check("Державший вышел: деталь осталась со своим износом", item.net_holder_id == 0 and item.net_look == own)
	await _take(item)
	await _beside(P.DOOR_1)
	bus.rpc_attach(P.DOOR_1, P.DOOR_1, item.net_state, item.net_look, me.player_id())
	await _ticks(3)
	check("Поставил", bus.look_of(P.DOOR_1) == own and me.net_held == null)
	item = await _detach(P.DOOR_1)
	me.net_held = null
	item.net_holder_id = 2
	bus._set_look(P.DOOR_1, own)
	bus.net_parts = Bukhanka.ALL_PARTS
	bus._installs.append([item, 2])
	await _ticks(3)
	check("Вышел, не убрав поставленную: предмет убран, износ на машине", not is_instance_valid(item) and bus.look_of(P.DOOR_1) == own)


func _refusals() -> void:
	_mark()
	var before := bus.net_looks.duplicate()
	var spare: CarPart = _loose()[1]
	await _take(spare)
	await _attach(P.DOOR_0)
	check("Место занято: ничего не изменилось", bus.net_looks == before and me.net_held == spare and spare.net_look == BAD)
	bus.net_parts &= ~1
	await _beside(P.DOOR_0)
	bus.request_attach(P.DOOR_0, P.DOOR_0, 0, BAD, me.player_id())
	bus.request_attach(P.DOOR_0, P.DOOR_0, 0, 7, me.player_id())
	await _ticks(3)
	check("Повтор просьбы поставить износа не меняет", bus.look_of(P.DOOR_0) == BAD and me.net_held == null)
	var count := _loose().size()
	bus.request_detach(P.DOOR_0, me.player_id())
	bus.request_detach(P.DOOR_0, me.player_id())
	await _ticks(3)
	check("Повтор просьбы снять: деталь одна, износ её", _loose().size() == count + 1 and me.net_held.net_look == BAD)
	await _attach(P.DOOR_0)


## Машина чужая: просьба уходит через Net, решает владелец.
func _by_net() -> void:
	_mark()
	var own := bus.look_of(P.DOOR_2)
	var mine := bus.sync
	await _beside(P.DOOR_2)
	for attach: bool in [false, true]:
		var asked := Foreign.new()
		asked.once = true
		bus.sync = asked
		if attach:
			me._install_timer = 0.0
			me.install_held(bus, P.DOOR_2)
		else:
			bus.request_detach(P.DOOR_2, me.player_id())
		bus.sync = mine
		asked.free()
		await _ticks(3)
		check("Просьба к владельцу: %s" % ("поставить" if attach else "снять"), bus.look_of(P.DOOR_2) == own and me.net_held == null if attach else bus.look_of(P.DOOR_2) == 0 and me.net_held.net_look == own)


func _notes() -> void:
	_mark()
	var texts := func(it: Interactable) -> Array: return ActionHold.resolve(bus.get_actions(me, it)).map(func(a: Dictionary) -> String: return a.text)
	var weak: Array = [bus.door_uses.get_child(0), bus.get_node(^"WheelUses/WheelUse2")].map(texts)
	check("О слабом износе у прицела ни слова", not weak.any(func(t: Array) -> bool: return t.any(func(line: String) -> bool: return "Деталь" in line)), str(weak))
	var looks := bus.net_looks.duplicate()
	for i in looks.size():
		looks[i] |= 15
	bus.net_looks = looks
	var uses := {bus.door_uses.get_child(0): "Деталь сильно ржавая", bus.get_node(^"WheelUses/WheelUse2"): "Деталь сильно ржавая",
			bus.unit_uses.get_child(0): "Ресурс 100 %, масло 100 %. Деталь сильно ржавая", bus.hood_use: "Деталь сильно ржавая"}
	check("Заметки у прицела", uses.keys().all(func(it: Interactable) -> bool: return uses[it] in texts.call(it)), str(uses.keys().map(texts)))
	bus.net_looks = Bukhanka._no_looks()
	check("У целых ничего нового", uses.keys().all(func(it: Interactable) -> bool: return not texts.call(it).any(func(t: String) -> bool: return "ржав" in t or "Деталь" in t)), str(uses.keys().map(texts)))
	var door: CarPart = _loose()[0]
	var said := func() -> Array: return door.get_actions(me, door.use_area).map(func(a: Dictionary) -> String: return a.text)
	check("У лежащей целой двери тоже", door.net_look == 0 and said.call() == ["взять дверь"], str(said.call()))
	door.net_look = BAD
	check("А ржавая говорит", said.call() == ["взять дверь", "Деталь сильно ржавая"], str(said.call()))


## Чужая копия и опоздавший: показывают то, что пришло, и сами ничего не меняют. Новый владелец продолжает с того же.
func _copy() -> void:
	var copy: Bukhanka = main.spawner.spawn(load("res://vehicle/bukhanka.tscn"))
	copy.global_position = ProvingLanes.AT + Vector3(0, 0.3, 60)
	check("До данных чистая", copy.net_looks == Bukhanka._no_looks())
	var mine := copy.sync
	var foreign := Foreign.new()
	copy.sync = foreign
	var got := LookRoll.roll(LookRoll.Mode.RUSTY, 7)
	copy.net_looks = got.duplicate()
	await _ticks(5)
	check("Показывает пришедшее", copy._shown_looks == got and copy.net_looks == got)
	copy.rpc_attach(P.DOOR_0, P.DOOR_0, 0, 5, me.player_id())
	copy.rpc_detach(P.DOOR_0, me.player_id())
	check("Не владелец ничего не решает", copy.net_looks == got)
	copy.sync = mine
	copy._on_authority_changed(true)
	await _ticks(60)
	check("Стал владельцем: износ тот же", copy.net_looks == got)
	foreign.free()
	copy.queue_free()
	await _ticks(2)
