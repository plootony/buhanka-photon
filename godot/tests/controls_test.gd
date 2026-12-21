extends Node3D
## Проверки управления без сети: нажатие и удержание, что предлагает каждый объект машины, мотор, газ.
##   godot --headless --path godot tests/controls_test.tscn

const Hold := preload("res://interaction/action_hold.gd")
const DT := 1.0 / 120.0

var failed := 0
var _wheel := Node.new()  # две любые разные цели
var _door := Node.new()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_presses()
	_cancels()
	_priorities()
	_bus = load("res://vehicle/bukhanka.tscn").instantiate()
	add_child(_bus)
	_bus.set_physics_process(false)
	_bus.freeze = true
	await get_tree().physics_frame
	_objects()
	_seated()
	_blocked()
	_engine()
	_every_state()
	_gas()
	_wheel.free()
	_door.free()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


# ---------------------------------------------------------------- Нажатие и удержание

func _tap(id := &"open", target: Object = _door, blocked := "") -> Dictionary:
	return Hold.make(id, Hold.USE, "", 0.0, blocked, target)


func _long(id := &"enter", target: Object = _door, blocked := "") -> Dictionary:
	return Hold.make(id, Hold.USE, "", 1.0, blocked, target)


## Держит клавишу seconds, список действий и место меняет change(t). Возвращает, что сработало.
func _play(actions: Array, seconds: float, change := Callable()) -> Array:
	var h := Hold.new()
	var fired := []
	var add := func(a: Dictionary) -> void:
		if a:
			fired.append(a.id if a.blocked == "" else a.blocked)
	add.call(h.press(Hold.USE, actions, Vector3.ZERO))
	var now := actions
	for i in roundi(seconds / DT):
		var at := Vector3.ZERO
		if change.is_valid():
			var step: Array = change.call(i * DT)
			now = step[0]
			at = step[1]
		add.call(h.tick(DT, now, at))
	add.call(h.release(Hold.USE, now))
	check("После отпускания ничего не держится", not h.is_busy() and h.progress() == 0.0)
	return fired


func _presses() -> void:
	var both := [_tap(), _long()]
	for it: Array in [["Нажатие 0,1 с", both, 0.1, [&"open"]], ["Удержание", both, 1.1, [&"enter"]],
			["Держим втрое дольше: повтора нет", both, 3.0, [&"enter"]],
			["Отпустил на 90 %", both, 0.9, []], ["Отпустил сразу после порога", both, 0.3, []],
			["Только нажатие, держим долго", [_tap()], 2.0, [&"open"]],
			["Только удержание, нажали коротко", [_long()], 0.1, []],
			["Нечего делать", [], 1.0, []]]:
		var got := _play(it[1], it[2])
		check(it[0], got == it[3], str(got))
	var h := Hold.new()
	h.press(Hold.USE, both, Vector3.ZERO)
	h.tick(0.2, both, Vector3.ZERO)
	check("До порога кольца нет", h.progress() == 0.0)
	h.tick(0.3, both, Vector3.ZERO)
	check("Кольцо показывает долю", is_equal_approx(h.progress(), 0.5), "%.2f" % h.progress())
	check("Вторая клавиша во время удержания не мешает", h.press(Hold.EXTRA, [Hold.make(&"pat", Hold.EXTRA, "")], Vector3.ZERO).is_empty() and h.is_busy())
	check("Чужая клавиша удержание не отпускает", h.release(Hold.EXTRA, both).is_empty() and h.is_busy())
	var no := Hold.new().press(Hold.USE, [_long(&"enter", _door, "нельзя")], Vector3.ZERO)
	check("Запрет возвращается с причиной", no.get("blocked", "") == "нельзя")


func _cancels() -> void:
	var both := [_tap(), _long()]
	var gone := func(gap: float) -> Callable:
		return func(t: float) -> Array: return [[] if t > 0.4 and t < 0.4 + gap else both, Vector3.ZERO]
	check("Взгляд дрогнул на 0,1 с: не прерывает", _play(both, 1.2, gone.call(0.1)) == [&"enter"])
	check("Отвёл взгляд на 0,3 с: прервано", _play(both, 1.2, gone.call(0.3)) == [])
	check("Перевёл взгляд на другую дверь: прервано",
			_play(both, 1.2, func(t: float) -> Array: return [both if t < 0.4 else [_tap(&"open", _wheel), _long(&"enter", _wheel)], Vector3.ZERO]) == [])
	check("Действие стало запрещено: прервано",
			_play(both, 1.2, func(t: float) -> Array: return [both if t < 0.4 else [_tap(), _long(&"enter", _door, "машина едет")], Vector3.ZERO]) == ["машина едет"])
	var shut := [_tap(), _long(&"detach", _door, "нельзя")]
	check("Держим запрещённое: видим причину, нажатие не сработало", _play(shut, 1.0) == ["нельзя"])
	check("Коротко нажали рядом с запрещённым: нажатие сработало", _play(shut, 0.1) == [&"open"])
	check("Отошёл на 0,5 м: не прерывает", _play(both, 1.2, func(t: float) -> Array: return [both, Vector3(minf(t, 0.5), 0, 0)]) == [&"enter"])
	check("Отошёл на 0,7 м: прервано", _play(both, 1.2, func(t: float) -> Array: return [both, Vector3(minf(t * 2.0, 0.7), 0, 0)]) == [])
	check("Коротко нажал и перевёл взгляд: чужое действие не сработало",
			_play(both, 0.1, func(_t: float) -> Array: return [[_tap(&"open", _wheel)], Vector3.ZERO]) == [])
	var h := Hold.new()
	h.press(Hold.USE, both, Vector3.ZERO)
	h.tick(0.5, both, Vector3.ZERO)
	h.cancel()
	check("Отмена снаружи (мышь отпущена, окно свёрнуто)", h.tick(1.0, both, Vector3.ZERO).is_empty() and h.release(Hold.USE, both).is_empty())


func _priorities() -> void:
	var exit := Hold.make(&"exit", Hold.USE, "", 0.4)
	var stop := Hold.make(&"engine", Hold.HANDS, "")
	var install := Hold.make(&"install", Hold.HANDS, "", 2.0, "Сначала откройте кожух", _wheel)
	var ids := func(list: Array) -> Array: return Hold.resolve(list).map(func(a: Dictionary) -> StringName: return a.id)
	check("Снять агрегат важнее, чем выйти", ids.call([exit, _long(&"detach", _wheel)]) == [&"detach"])
	check("Открыть кожух и выйти уживаются", ids.call([exit, _tap(&"cover", _wheel)]) == [&"exit", &"cover"])
	check("Деталь у места не даёт заглушить мотор, даже если место закрыто", ids.call([stop, install]) == [&"install"])
	check("Без детали ЛКМ — мотор", ids.call([stop]) == [&"engine"])


# ---------------------------------------------------------------- Что предлагает машина

const CarPartScene := preload("res://parts/car_part.tscn")
const P := Bukhanka.Part

var _bus: Bukhanka


## Игрок без сети: только то, на что смотрит машина.
class Someone extends Node3D:
	var net_held: Node = null
	var net_seat := -1
	var inside := false
	func is_in_vehicle(_bus: Node = null) -> bool:
		return inside


func _who(seat := -1, inside := false, held := -1) -> Someone:
	var p := Someone.new()
	p.net_seat = seat
	p.inside = inside or seat >= 0
	add_child(p)
	if held >= 0:
		p.net_held = CarPartScene.instantiate()
		p.net_held.net_part = held
		p.net_held.set_physics_process(false)
		p.add_child(p.net_held)
	return p


func _use_of(part: int) -> Interactable:
	if part == P.COVER:
		return _bus.hood_use as Interactable
	if Bukhanka.is_unit(part):
		return _bus.unit_uses.get_child(part - P.ENGINE) as Interactable
	if Bukhanka.is_wheel(part):
		return _bus.get_node("WheelUses").get_child(part - P.WHEEL_FL) as Interactable
	return _bus.door_uses.get_child(part) as Interactable


func _seat_use(i: int) -> Interactable:
	return _bus.seat_marker(i).get_node(^"Use") as Interactable


func _reset() -> void:
	_bus.net_parts = Bukhanka.ALL_PARTS
	_bus.net_doors = 0
	_bus.net_tires = 0
	_bus.net_seats = [0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	_bus.engine_on = false
	_bus.linear_velocity = Vector3.ZERO
	_bus.speed = 0.0


## Список вида «use+ снять колесо»: клавиша, плюс — удержание, текст или причина отказа.
func _offer(p: Someone, it: Interactable) -> Array:
	var out := []
	for a: Dictionary in Hold.resolve(_bus.get_actions(p, it)):
		out.append("%s%s %s" % [a.key, "+" if a.hold > 0.0 else "", "! " + a.blocked if a.blocked else a.text])
	out.sort()
	return out


func _expect(title: String, p: Someone, it: Interactable, want: Array) -> void:
	want.sort()
	var got := _offer(p, it)
	check(title, got == want, str(got))
	p.free()


func _objects() -> void:
	_reset()
	_expect("Закрытая дверь", _who(), _use_of(P.DOOR_0), ["use открыть дверь"])
	_bus.net_doors = 31
	_expect("Открытая дверь водителя", _who(), _use_of(P.DOOR_0), ["use закрыть дверь", "use+ сесть за руль", "extra+ снять дверь"])
	_expect("Открытая дверь пассажира", _who(), _use_of(P.DOOR_1), ["use закрыть дверь", "use+ сесть", "extra+ снять дверь"])
	_expect("Открытая боковая", _who(), _use_of(P.DOOR_2), ["use закрыть дверь", "use+ залезть в салон", "extra+ снять дверь"])
	_expect("Она же из салона", _who(-1, true), _use_of(P.DOOR_2), ["use закрыть дверь", "use+ выйти", "extra+ снять дверь"])
	_bus.net_parts &= ~(1 << P.DOOR_0 | 1 << P.WHEEL_FL)
	_expect("Проём без двери", _who(), _use_of(P.DOOR_0), ["use+ сесть за руль"])
	_expect("Проём, в руках его дверь", _who(-1, false, P.DOOR_0), _use_of(P.DOOR_0), ["use+ сесть за руль", "hands+ поставить дверь"])
	_expect("Проём, в руках чужая дверь", _who(-1, false, P.DOOR_1), _use_of(P.DOOR_0), ["use+ сесть за руль"])
	_expect("Нет колеса", _who(), _use_of(P.WHEEL_FL), [" Здесь нет колеса"])
	_expect("Нет колеса, в руках другое", _who(-1, false, P.WHEEL_RR), _use_of(P.WHEEL_FL), ["hands+ поставить колесо"])
	for it: Array in [[UazBody.Tire.OK, "спустить"], [UazBody.Tire.FLAT, "накачать"], [UazBody.Tire.RIM, "надеть новую покрышку"]]:
		_bus.net_tires = it[0] << 24
		_expect("Колесо: " + it[1], _who(), _use_of(P.WHEEL_RR), ["use+ снять колесо", "extra+ " + it[1]])
	_expect("Колесо, руки заняты", _who(-1, false, P.DOOR_1), _use_of(P.WHEEL_FR), ["use+ снять колесо (руки заняты, ляжет рядом)", "extra+ спустить"])
	_reset()
	_expect("Закрытый кожух", _who(-1, true), _use_of(P.COVER), ["use открыть кожух мотора", "use+ снять кожух"])
	_expect("Аккумулятор", _who(), _use_of(P.BATTERY), ["use+ снять аккумулятор"])
	_expect("Бак", _who(), _use_of(P.FUEL_TANK), ["use+ снять бензобак"])
	_expect("Радиатор снаружи", _who(), _use_of(P.RADIATOR), ["use+ снять радиатор"])
	_bus.net_doors = 1 << Bukhanka.HOOD
	_expect("Открытый кожух", _who(-1, true), _use_of(P.COVER), ["use закрыть кожух", "use+ снять кожух"])
	_expect("Ремень", _who(-1, true), _use_of(P.BELT), ["use закрыть кожух", "use+ снять ремень"])
	_expect("Двигатель с ремнём", _who(-1, true), _use_of(P.ENGINE), ["use закрыть кожух", "use+ ! Сначала снимите ремень"])
	_bus.net_parts &= ~(1 << P.BELT)
	_expect("Двигатель без ремня", _who(-1, true), _use_of(P.ENGINE), ["use закрыть кожух", "use+ снять двигатель"])
	_expect("Место ремня", _who(-1, true, P.BELT), _use_of(P.BELT), ["hands+ поставить ремень"])
	_bus.net_parts &= ~(1 << P.ENGINE)
	_expect("Место ремня без двигателя", _who(-1, true, P.BELT), _use_of(P.BELT), ["hands+ ! Сначала поставьте двигатель"])
	_expect("Свободное сиденье", _who(-1, true), _seat_use(3), ["use сесть"])
	_expect("Свободное место водителя", _who(-1, true), _seat_use(0), ["use сесть за руль"])
	_bus.net_seats = [7, 0, 0, 7, 0, 0, 0, 0] as Array[int]
	_bus.net_doors = 1
	_expect("Занятое сиденье", _who(-1, true), _seat_use(3), [" Занято"])
	_expect("Дверь занятого водителя", _who(), _use_of(P.DOOR_0), ["use закрыть дверь", "use+ ! Место занято", "extra+ снять дверь"])


func _seated() -> void:
	_reset()
	_expect("Водитель: своя дверь", _who(0), _use_of(P.DOOR_0), ["use открыть дверь"])
	_expect("Водитель: чужая дверь", _who(0), _use_of(P.DOOR_1), [])
	_expect("Водитель: кожух", _who(0), _use_of(P.COVER), ["use открыть кожух мотора", "use+ снять кожух"])
	_expect("Водитель: колесо", _who(0), _use_of(P.WHEEL_FL), [])
	_expect("Из салона сидя до кожуха не достать", _who(4), _use_of(P.COVER), [])
	_expect("Пересесть", _who(4), _seat_use(5), ["use пересесть"])
	_expect("Пересесть за руль", _who(1), _seat_use(0), ["use пересесть за руль"])
	_bus.linear_velocity = Vector3(0, 0, 3)
	_expect("Водитель на ходу: кожух недоступен", _who(0), _use_of(P.COVER), [])
	_expect("Водитель на ходу: дверь", _who(0), _use_of(P.DOOR_0), ["use открыть дверь"])


func _blocked() -> void:
	_reset()
	_bus.net_doors = 1 | 1 << Bukhanka.HOOD
	_bus.linear_velocity = Vector3(0, 0, 3)
	var stop := "! Сначала остановите машину"
	_expect("На ходу: колесо", _who(), _use_of(P.WHEEL_FL), ["use+ " + stop, "extra+ " + stop])
	_expect("На ходу: дверь", _who(), _use_of(P.DOOR_0), ["use закрыть дверь", "use+ сесть за руль", "extra+ " + stop])
	_expect("На ходу: кожух из салона", _who(-1, true), _use_of(P.COVER), ["use закрыть кожух", "use+ " + stop])
	_bus.linear_velocity = Vector3.ZERO
	_bus.engine_on = true
	for part: int in [P.RADIATOR, P.BATTERY, P.FUEL_TANK, P.BELT]:
		check("Мотор работает, не снять: " + Bukhanka.UNITS[part - P.ENGINE][0], _bus.work_blocked(part) == "Сначала заглушите мотор")
	check("Мотор работает, колесо и кожух снять можно", _bus.work_blocked(P.WHEEL_FL) == "" and _bus.work_blocked(P.COVER) == "")
	check("Закрытую дверь владелец не отдаст", _bus.work_blocked(P.DOOR_1) == "Сначала откройте дверь")
	_bus.net_doors = 0
	check("Под закрытым кожухом ремень не снять", _bus.work_blocked(P.BELT) == "Сначала откройте кожух")


## Все сочетания деталей, дверей, мотора и рук: на одной клавише с одним способом нажатия одно действие.
func _every_state() -> void:
	var people: Array[Someone] = []
	for held: int in [-1, P.DOOR_0, P.WHEEL_FL, P.BELT, P.ENGINE, P.COVER]:
		for seat: int in [-1, 0, 1, 3]:
			people.append(_who(seat, false, held))
	var bad := 0
	var seen := 0
	for parts: int in [Bukhanka.ALL_PARTS, 0, Bukhanka.ALL_PARTS & ~(1 << P.BELT), Bukhanka.ALL_PARTS & ~(1 << P.COVER | 1 << P.WHEEL_FL | 1 << P.DOOR_0)]:
		for doors_open: int in [0, 63]:
			for engine: bool in [false, true]:
				_reset()
				_bus.net_parts = parts
				_bus.net_doors = doors_open
				_bus.engine_on = engine
				for p in people:
					for part in range(P.COVER + 1):
						if not Bukhanka.is_removable(part):
							continue
						var raw := _bus.get_actions(p, _use_of(part))
						for i in raw.size():
							seen += 1
							for k in i:
								if Hold.same_press(raw[i], raw[k]):
									bad += 1
	check("Действия одного объекта не спорят", bad == 0 and seen > 1000, "спорных %d из %d" % [bad, seen])
	for p in people:
		p.free()


# ---------------------------------------------------------------- Мотор и газ

func _engine() -> void:
	_reset()
	var act := func() -> Dictionary: return _bus.driver_actions()[0]
	var a: Dictionary = act.call()
	check("Заглушен: удержать, чтобы завести", a.hold == Hold.TIME.engine and a.blocked == "" and "заглушен" in _bus.dash_text(), _bus.dash_text())
	for it: Array in [[P.ENGINE, "двигателя"], [P.BELT, "ремня"], [P.BATTERY, "аккумулятора"], [P.FUEL_TANK, "бензобака"]]:
		_reset()
		_bus.engine_on = true
		_bus.net_parts &= ~(1 << it[0])
		_bus._engine_tick()
		a = act.call()
		check("Без %s глохнет и не заводится" % it[1], not _bus.engine_on and it[1] in a.blocked, a.blocked)
	_reset()
	_bus.engine_on = true
	_bus.speed = 7.0 / 3.6
	check("7 км/ч: можно заглушить", act.call().hold == 0.0 and act.call().blocked == "")
	_bus.speed = 9.0 / 3.6
	check("9 км/ч: нельзя", act.call().blocked != "", act.call().blocked)
	for it: Array in [[Vector3.ZERO, true, "стоит — мотор работает"], [Vector3(0, 0, 5), false, "едет — глохнет"]]:
		_reset()
		_bus.engine_on = true
		_bus.net_seats = [7, 0, 0, 0, 0, 0, 0, 0] as Array[int]
		_bus._engine_tick()
		_bus.linear_velocity = it[0]
		_bus.net_seats = [0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
		_bus._engine_tick()
		check("Водитель вышел, машина " + it[2], _bus.engine_on == it[1])


func _gas() -> void:
	for it: Array in [[&"throttle", [], 1, 0.8], [&"throttle", [&"boost"], 1, 1.0], [&"throttle", [&"crawl"], 1, 0.5],
			[&"brake_reverse", [], 1, -1.0], [&"brake_reverse", [], -1, -0.8], [&"throttle", [], -1, 1.0]]:
		_bus.gear = it[2]
		for a: StringName in [it[0]] + it[1]:
			Input.action_press(a)
		var got := _bus._pedals()
		for a: StringName in [it[0]] + it[1]:
			Input.action_release(a)
		check("Педали: %s %s, передача %d" % [it[0], it[1], it[2]], is_equal_approx(got, it[3]), "%.2f" % got)
