extends Node3D
## Проверки управления без сети: нажатие и удержание, что предлагает каждый объект машины, мотор, газ,
## и настоящий игрок с настоящими клавишами: присед, двери, пересадка, камеры.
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
	await get_tree().process_frame  # машина расставила двери и козырьки
	await get_tree().process_frame
	_objects()
	_seated()
	_own_door()
	_visors()
	_gauges()
	_fluids()
	_blocked()
	_worn()
	_engine()
	_roll_start()
	_part_source()
	_every_state()
	_gas()
	_gear_net()
	await _live()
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
	var exit := Hold.make(&"exit", Hold.USE, "")
	var stop := Hold.make(&"engine", Hold.HANDS, "")
	var install := Hold.make(&"install", Hold.USE, "", 2.0, "Сначала откройте кожух", _wheel)
	var ids := func(list: Array) -> Array: return Hold.resolve(list).map(func(a: Dictionary) -> StringName: return a.id)
	check("Дверь под прицелом важнее, чем выйти без цели", ids.call([exit, _tap(&"leave", _door)]) == [&"leave"])
	check("Открыть кожух и выйти уживаются", ids.call([exit, _long(&"open", _wheel)]) == [&"exit", &"open"])
	check("Поставить деталь, выйти и мотор уживаются", ids.call([stop, exit, install]) == [&"engine", &"exit", &"install"])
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
		p.net_held.net_state = 255 if Bukhanka.is_unit(held) else 0
		p.net_held.set_physics_process(false)
		p.add_child(p.net_held)
	return p


func _use_of(part: int) -> Interactable:
	if part == P.COVER:
		return _bus.hood_use as Interactable
	if Bukhanka.is_unit(part):
		return _bus.unit_uses.get_child(Bukhanka.unit_index(part)) as Interactable
	if Bukhanka.is_wheel(part):
		return _bus.get_node("WheelUses").get_child(part - P.WHEEL_FL) as Interactable
	return _bus.door_uses.get_child(part) as Interactable


func _seat_use(i: int) -> Interactable:
	return _bus.seat_marker(i).get_node(^"Use") as Interactable


func _reset() -> void:
	_bus.net_parts = Bukhanka.ALL_PARTS
	_bus.net_doors = 0
	_bus.net_tires = 0
	_bus.net_seats = [0, 0, 0, 0] as Array[int]
	_bus.engine_on = false
	_bus.linear_velocity = Vector3.ZERO
	_bus.speed = 0.0
	_bus.motor = EngineState.new()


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


## Стоит снаружи у двери.
func _at_door(door: int) -> Someone:
	var p := _who()
	p.global_position = _bus.door_outside_world(door)
	return p


func _objects() -> void:
	_reset()
	var config: Resource = load("res://vehicle/bukhanka_sync.tres")
	var room := range(config.property_count).filter(func(i: int) -> bool: return config.get("properties/%d/path" % i) == ^".:net_seats") \
			.map(func(i: int) -> int: return config.get("properties/%d/max_array_capacity" % i))
	check("Мест поровну в сцене, в машине и в сети", _bus.seats.get_child_count() == Bukhanka.SEAT_COUNT and _bus.net_seats.size() == Bukhanka.SEAT_COUNT
			and room == [Bukhanka.SEAT_COUNT], str(room))
	_expect("Закрытая дверь", _who(), _use_of(P.DOOR_0), ["use+ открыть дверь"])
	_expect("Закрытая боковая", _who(), _use_of(P.DOOR_2), ["use+ открыть дверь"])
	_expect("Она же из салона", _who(-1, true), _use_of(P.DOOR_2), ["use+ открыть дверь"])
	_expect("Закрытая дверь водителя из салона", _who(-1, true), _use_of(P.DOOR_0), ["use+ открыть дверь"])
	_bus.net_doors = 31
	_expect("Открытая дверь водителя", _who(), _use_of(P.DOOR_0), ["use сесть за руль", "use+ закрыть дверь", "extra+ снять дверь"])
	_expect("Открытая дверь пассажира", _who(), _use_of(P.DOOR_1), ["use сесть", "use+ закрыть дверь", "extra+ снять дверь"])
	_expect("Открытая боковая", _who(), _use_of(P.DOOR_2), ["use залезть в салон", "use+ закрыть дверь", "extra+ снять дверь"])
	_expect("Открытая боковая из салона", _who(-1, true), _use_of(P.DOOR_2), ["use выйти", "use+ закрыть дверь", "extra+ снять дверь"])
	_bus.net_parts &= ~(1 << P.DOOR_0 | 1 << P.WHEEL_FL)
	_expect("Проём без двери", _who(), _use_of(P.DOOR_0), ["use сесть за руль"])
	_expect("Проём, в руках его дверь", _who(-1, false, P.DOOR_0), _use_of(P.DOOR_0), ["use сесть за руль", "use+ поставить дверь"])
	_expect("Проём, в руках чужая дверь", _who(-1, false, P.DOOR_1), _use_of(P.DOOR_0), ["use сесть за руль"])
	_expect("Нет колеса", _who(), _use_of(P.WHEEL_FL), [" Здесь нет колеса"])
	_expect("Нет колеса, в руках другое", _who(-1, false, P.WHEEL_RR), _use_of(P.WHEEL_FL), ["use+ поставить колесо"])
	for it: Array in [[UazBody.Tire.OK, "спустить"], [UazBody.Tire.FLAT, "накачать"], [UazBody.Tire.RIM, "надеть новую покрышку"]]:
		_bus.net_tires = it[0] << 24
		_expect("Колесо: " + it[1], _who(), _use_of(P.WHEEL_RR), ["use+ снять колесо", "extra+ " + it[1]])
	_expect("Колесо, руки заняты", _who(-1, false, P.DOOR_1), _use_of(P.WHEEL_FR), ["use+ снять колесо (руки заняты, ляжет рядом)", "extra+ спустить"])
	_reset()
	_expect("Закрытый кожух", _who(-1, true), _use_of(P.COVER), ["use+ открыть кожух мотора", "extra+ снять кожух"])
	_expect("Аккумулятор из салона", _who(-1, true), _use_of(P.BATTERY), ["use+ снять аккумулятор", " Заряд 100 %"])
	_expect("Сквозь закрытый борт аккумулятора нет", _at_door(0), _use_of(P.BATTERY), [])
	for i in Bukhanka.DOOR_COUNT:  # до него дотягиваются через передние и боковую двери
		_bus.net_doors = 1 << i
		_expect("Аккумулятор у открытой двери %d" % i, _at_door(i), _use_of(P.BATTERY), ["use+ снять аккумулятор", " Заряд 100 %"] if i < 3 else [])
	_bus.net_doors = 1
	_expect("Дверь открыта, но стою у другой", _at_door(4), _use_of(P.BATTERY), [])
	_bus.net_doors = 0
	_expect("Бак", _who(), _use_of(P.FUEL_TANK), ["use+ снять бензобак", " Бензин 28 л из 56"])
	_expect("Радиатор снаружи", _who(), _use_of(P.RADIATOR), ["use+ снять радиатор", " Вода 100 %"])
	_bus.net_doors = 1 << Bukhanka.HOOD
	_expect("Открытый кожух", _who(-1, true), _use_of(P.COVER), ["use+ закрыть кожух мотора", "extra+ снять кожух"])
	_expect("Ремень", _who(-1, true), _use_of(P.BELT), ["use+ снять ремень", " Ремень 100 %"])
	_expect("Двигатель с ремнём", _who(-1, true), _use_of(P.ENGINE), ["use+ ! Сначала снимите ремень", " Ресурс 100 %, масло 100 %"])
	_bus.net_parts &= ~(1 << P.BELT)
	_expect("Двигатель без ремня", _who(-1, true), _use_of(P.ENGINE), ["use+ снять двигатель", " Ресурс 100 %, масло 100 %"])
	_expect("Место ремня", _who(-1, true, P.BELT), _use_of(P.BELT), ["use+ поставить ремень"])
	_bus.net_parts &= ~(1 << P.ENGINE)
	_expect("Место ремня без двигателя", _who(-1, true, P.BELT), _use_of(P.BELT), ["use+ ! Сначала поставьте двигатель"])
	_expect("Свободное сиденье", _who(-1, true), _seat_use(3), ["use сесть"])
	_expect("Свободное место водителя", _who(-1, true), _seat_use(0), ["use сесть за руль"])
	_bus.net_doors = 0
	for i in Bukhanka.SEAT_COUNT:
		_expect("Сквозь закрытый борт: место %d" % i, _who(), _seat_use(i), [])
	_bus.net_doors = 2
	_expect("Открыта чужая дверь: за руль снаружи не сесть", _who(), _seat_use(0), [])
	_bus.net_doors = 1
	_expect("Открыта своя: сесть за руль", _who(), _seat_use(0), ["use сесть за руль"])
	_bus.net_doors = 31
	_expect("Все двери открыты: место салона снаружи не предлагается", _who(), _seat_use(2), [])
	_bus.net_seats = [7, 0, 0, 7] as Array[int]
	_bus.net_doors = 1
	_expect("Занятое сиденье", _who(-1, true), _seat_use(3), [" Занято"])
	_expect("Дверь занятого водителя", _who(), _use_of(P.DOOR_0), ["use ! Место занято", "use+ закрыть дверь", "extra+ снять дверь"])


func _seated() -> void:
	_reset()
	_expect("Водитель: своя дверь", _who(0), _use_of(P.DOOR_0), ["use+ открыть дверь"])
	_expect("Водитель: чужая дверь", _who(0), _use_of(P.DOOR_1), [])
	_expect("Водитель: кожух", _who(0), _use_of(P.COVER), ["use+ открыть кожух мотора", "extra+ снять кожух"])
	_expect("Водитель: агрегат", _who(0), _use_of(P.BATTERY), ["use+ снять аккумулятор", " Заряд 100 %"])
	_expect("Водитель: колесо", _who(0), _use_of(P.WHEEL_FL), [])
	_expect("Из салона сидя до кожуха не достать", _who(2), _use_of(P.COVER), [])
	_expect("Сидя на лавке до аккумулятора не достать", _who(2), _use_of(P.BATTERY), [])
	_expect("Пересесть", _who(2), _seat_use(3), ["use+ пересесть"])
	_expect("Пересесть за руль", _who(1), _seat_use(0), ["use+ пересесть за руль"])
	_bus.linear_velocity = Vector3(0, 0, 3)
	_expect("Водитель на ходу: кожух недоступен", _who(0), _use_of(P.COVER), [])
	_expect("Водитель на ходу: аккумулятор недоступен", _who(0), _use_of(P.BATTERY), [])
	_expect("Водитель на ходу: дверь", _who(0), _use_of(P.DOOR_0), ["use+ открыть дверь"])


func _with_can(fluid: Canister.Fluid, seat := -1, inside := false) -> Someone:
	var p := _who(seat, inside)
	var can: Canister = load("res://items/canister.tscn").instantiate()
	can.set_physics_process(false)
	p.add_child(can)
	if fluid != Canister.Fluid.NONE:
		can.fill(fluid)
	p.net_held = can
	return p


## Обе горловины ведут в один бак и предлагают одно и то же. who создаёт игрока: _expect его удаляет.
func _expect_filler(title: String, who: Callable, want: Array) -> void:
	for it: Interactable in _bus.filler_uses.get_children():
		_expect("%s, %s" % [title, "справа" if it.index else "слева"], who.call(), it, want.duplicate())


## Бак, горловины и радиатор: уровень, заливка из канистры, ремонт.
func _fluids() -> void:
	const FUEL := Canister.Fluid.FUEL
	const WATER := Canister.Fluid.WATER
	var busy := " (руки заняты, ляжет рядом)"
	_reset()
	_expect_filler("Горловина без канистры", func() -> Someone: return _who(), [" Бензин 28 л из 56"])
	_expect_filler("Горловина, в руках бензин", func() -> Someone: return _with_can(FUEL), ["use+ залить бензин", " Бензин 28 л из 56"])
	_expect_filler("Горловина, в руках вода", func() -> Someone: return _with_can(WATER), [" Бензин 28 л из 56"])
	_expect_filler("Горловина, канистра пустая", func() -> Someone: return _with_can(Canister.Fluid.NONE), [" Бензин 28 л из 56"])
	_expect_filler("Горловина из салона", func() -> Someone: return _with_can(FUEL, -1, true), [])
	_expect_filler("Горловина с места водителя", func() -> Someone: return _with_can(FUEL, 0), [])
	_expect("Бак, в руках бензин: залить вместо снять", _with_can(FUEL), _use_of(P.FUEL_TANK), ["use+ залить бензин", " Бензин 28 л из 56"])
	_expect("Бак из салона, в руках бензин", _with_can(FUEL, -1, true), _use_of(P.FUEL_TANK), ["use+ ! Бензин заливают снаружи", " Бензин 28 л из 56"])
	_expect("Бак, в руках вода", _with_can(WATER), _use_of(P.FUEL_TANK), ["use+ снять бензобак" + busy, " Бензин 28 л из 56"])
	_expect("Полный радиатор, в руках вода", _with_can(WATER), _use_of(P.RADIATOR), ["use+ ! Радиатор полный", " Вода 100 %"])
	_bus.motor.water = 0.4 * EngineState.SYSTEM
	_bus.motor.radiator = 0.5
	var level := " Вода 40 %, пробит"
	_expect("Пробитый радиатор", _who(), _use_of(P.RADIATOR), ["use+ снять радиатор", "extra+ запаять радиатор", level])
	_expect("Он же, в руках вода", _with_can(WATER), _use_of(P.RADIATOR), ["use+ долить воду", "extra+ запаять радиатор", level])
	_expect("Он же с места водителя", _with_can(WATER, 0), _use_of(P.RADIATOR), ["use+ долить воду", "extra+ запаять радиатор", level])
	_expect("Он же, в руках бензин", _with_can(FUEL), _use_of(P.RADIATOR), ["use+ снять радиатор" + busy, "extra+ запаять радиатор", level])
	_bus.motor.radiator = 0.95
	_expect("Помятый радиатор не течёт, но чинится", _who(), _use_of(P.RADIATOR), ["use+ снять радиатор", "extra+ запаять радиатор", " Вода 40 %, помят"])
	_bus.motor.radiator = 0.5
	_bus.motor.fuel = EngineState.TANK
	_expect_filler("Полный бак", func() -> Someone: return _with_can(FUEL), ["use+ ! Бак полный", " Бензин 56 л из 56"])
	_bus.motor.fuel = 10.0
	_bus.engine_on = true
	var stop := "! Сначала заглушите мотор"
	_expect_filler("Мотор работает: не залить", func() -> Someone: return _with_can(FUEL), ["use+ " + stop, " Бензин 10 л из 56"])
	_expect("Мотор работает: не запаять", _with_can(WATER), _use_of(P.RADIATOR), ["use+ " + stop, "extra+ " + stop, level])
	_bus.engine_on = false
	_bus.linear_velocity = Vector3(0, 0, 3)
	_expect_filler("На ходу: не залить", func() -> Someone: return _with_can(FUEL), ["use+ ! Сначала остановите машину", " Бензин 10 л из 56"])
	_bus.linear_velocity = Vector3.ZERO
	_bus.net_parts &= ~(1 << P.FUEL_TANK)
	_expect_filler("Бака нет", func() -> Someone: return _with_can(FUEL), [" Здесь нет бензобака"])


## Что можно с переднего места, никуда не целясь.
func _own_door() -> void:
	_reset()
	var ids := func(seat: int) -> Array:
		var p := _who(seat)
		var out := _bus.seat_actions(p).map(func(a: Dictionary) -> String: return "%s %s" % [a.id, a.text])
		p.free()
		return out
	for seat: int in [0, 1]:
		_bus.net_doors = 0
		check("Место %d, дверь закрыта" % seat, ids.call(seat) == ["open открыть дверь"], str(ids.call(seat)))
		_bus.net_doors = 1 << (1 - seat)
		check("Место %d, открыта чужая" % seat, ids.call(seat) == ["open открыть дверь"], str(ids.call(seat)))
		_bus.net_doors = 1 << seat
		check("Место %d, дверь открыта" % seat, ids.call(seat) == ["stand выйти", "shut закрыть дверь"], str(ids.call(seat)))
		_bus.net_parts &= ~(1 << seat)
		_bus.net_doors = 0
		check("Место %d, дверь снята" % seat, ids.call(seat) == ["stand выйти"], str(ids.call(seat)))
	check("С места в салоне встают при любых дверях", ids.call(4) == ["stand встать"])
	_reset()
	_bus.linear_velocity = Vector3(0, 0, 3)
	check("На ходу дверь открывается, но подсказка не висит", ids.call(0) == ["open "], str(ids.call(0)))
	_bus.net_doors = 1
	check("На ходу с открытой дверью подсказки видны", ids.call(0) == ["stand выйти", "shut закрыть дверь"], str(ids.call(0)))
	_bus.linear_velocity = Vector3.ZERO


func _visor_use(i: int) -> Interactable:
	return _bus.visors[i].get_node(^"Use") as Interactable


func _visors() -> void:
	_reset()
	check("Козырьки по умолчанию подняты", not _bus.is_visor_down(0) and not _bus.is_visor_down(1)
			and _bus.visors.all(func(v: Node3D) -> bool: return is_equal_approx(rad_to_deg(v.rotation.x), Bukhanka.VISOR_ANGLE)))
	for speed: float in [0.0, 10.0]:
		_bus.linear_velocity = Vector3(0, 0, speed)
		for i in Bukhanka.VISOR_COUNT:
			_bus.net_doors = 0
			for p: Array in [[0, true], [1, true], [-1, true]]:
				_expect("Поднятый козырёк %d с места %d, %d м/с" % [i, p[0], speed], _who(p[0], p[1]), _visor_use(i), ["use+ опустить козырёк"])
			_bus.net_doors = 1 << (Bukhanka.VISOR + i)
			_expect("Опущенный козырёк %d, %d м/с" % [i, speed], _who(0), _visor_use(i), ["use+ поднять козырёк"])
	_bus.net_doors = 31
	_expect("Снаружи до козырька не достать", _who(), _visor_use(0), [])
	_expect("И сидя в салоне", _who(4), _visor_use(0), [])
	var bits := []
	for i in Bukhanka.VISOR + Bukhanka.VISOR_COUNT + 2:
		_bus.net_doors = 0
		_bus.rpc_door(i, true)
		bits.append(_bus.net_doors)
	check("Каждая просьба меняет только свой бит, лишние не проходят", bits == [1, 2, 4, 8, 16, 32, 64, 128, 0, 0], str(bits))
	_bus.net_doors = 255
	_bus.rpc_door(Bukhanka.VISOR, false)
	check("Поднял козырёк водителя: остальное как было", _bus.net_doors == 255 & ~64 and _bus.is_hood_open() and _bus.is_visor_down(1))
	_bus.rpc_door(Bukhanka.HOOD, false)
	check("Закрыл кожух: козырёк и двери как были", _bus.net_doors == 128 | 31)


func _gauges() -> void:
	_reset()
	var shown := func(fuel: float, temp: float) -> Array:  # столбики экрана в процентах и лампы, когда всё успокоилось
		_bus._show_gauges(100.0, fuel, temp)
		return [roundi(_bus.fuel_bar * 100.0), roundi(_bus.temp_bar * 100.0), _bus.dash_lamps.fuel.visible, _bus.dash_lamps.temp.visible]
	for it: Array in [["пусто и холодно", 0.0, 40.0, [0, 0, true, false]], ["середина", 0.5, 80.0, [50, 50, false, false]],
			["полный бак, 120 °C", 1.0, 120.0, [100, 100, false, true]], ["за краями вниз", -0.5, -30.0, [0, 0, true, false]],
			["за краями вверх", 1.5, 300.0, [100, 100, false, true]], ["на порогах ламп", 0.1, 105.0, [10, 81, false, false]]]:
		var got: Array = shown.call(it[1], it[2])
		check("Приборы: %s" % it[0], got == it[3], str(got))
	_bus.net_parts &= ~(1 << P.BATTERY)
	var dead: Array = [shown.call(1.0, 120.0), shown.call(0.0, 120.0)]
	check("Приборы без аккумулятора: ноль, лампы не горят", dead == [[0, 0, false, false], [0, 0, false, false]], str(dead))
	_reset()
	_bus._show_gauges(0.5, 1.0, 120.0)
	check("Столбик идёт плавно, за полсекунды почти на месте", _bus.fuel_bar > 0.9 and _bus.fuel_bar < 0.999, "%.2f" % _bus.fuel_bar)
	_bus._animate(100.0)
	check("Приборы показывают топливо и температуру машины", is_equal_approx(_bus.fuel_bar, _bus.fuel_share())
			and is_equal_approx(_bus.temp_bar, clampf((_bus.engine_temp() - 40.0) / 80.0, 0.0, 1.0)))


func _blocked() -> void:
	_reset()
	_bus.net_doors = 1 | 1 << Bukhanka.HOOD
	_bus.linear_velocity = Vector3(0, 0, 3)
	var stop := "! Сначала остановите машину"
	_expect("На ходу: колесо", _who(), _use_of(P.WHEEL_FL), ["use+ " + stop, "extra+ " + stop])
	_expect("На ходу: дверь", _who(), _use_of(P.DOOR_0), ["use сесть за руль", "use+ закрыть дверь", "extra+ " + stop])
	_expect("На ходу: кожух из салона", _who(-1, true), _use_of(P.COVER), ["use+ закрыть кожух мотора", "extra+ " + stop])
	_bus.linear_velocity = Vector3.ZERO
	_bus.engine_on = true
	for part: int in [P.RADIATOR, P.BATTERY, P.FUEL_TANK, P.BELT]:
		check("Мотор работает, не снять: " + Bukhanka.UNITS[Bukhanka.unit_index(part)][0], _bus.work_blocked(part) == "Сначала заглушите мотор")
	check("Мотор работает, колесо и кожух снять можно", _bus.work_blocked(P.WHEEL_FL) == "" and _bus.work_blocked(P.COVER) == "")
	check("Закрытую дверь владелец не отдаст", _bus.work_blocked(P.DOOR_1) == "Сначала откройте дверь")
	_bus.net_doors = 0
	check("Под закрытым кожухом ремень не снять", _bus.work_blocked(P.BELT) == "Сначала откройте кожух")


## Изношенный мотор: ремонт, раскалённый радиатор, стартер, имена снятых деталей.
func _worn() -> void:
	_reset()
	_bus.net_doors = 1 << Bukhanka.HOOD
	var belt := "use+ ! Сначала снимите ремень"
	for it: Array in [[0.5, [belt, " Ресурс 50 %, масло 100 %"]], [0.45, [belt, "extra+ подлатать мотор", " Ресурс 45 %, масло 100 %"]],
			[0.001, [belt, "extra+ подлатать мотор", " Ресурс 1 %, масло 100 %"]], [0.0, [belt, " Ресурс 0 %, масло 100 %"]]]:
		_bus.motor.health = it[0]
		_expect("Двигатель, ресурс %.3f" % it[0], _who(-1, true), _use_of(P.ENGINE), it[1])
	_bus.motor.health = 0.4
	_expect("С места водителя тоже чинят", _who(0), _use_of(P.ENGINE), [belt, "extra+ подлатать мотор", " Ресурс 40 %, масло 100 %"])
	_bus.motor.temp = 60.0
	_expect("Горячий не чинят", _who(-1, true), _use_of(P.ENGINE), [belt, "extra+ ! Мотор горячий, дайте остыть до 60 °C", " Ресурс 40 %, масло 100 %"])
	_bus.motor.temp = 59.0
	_bus.engine_on = true
	_expect("Работающий не чинят", _who(-1, true), _use_of(P.ENGINE), ["use+ ! Сначала снимите ремень", "extra+ ! Сначала заглушите мотор", " Ресурс 40 %, масло 100 %"])
	_bus.engine_on = false
	_bus.motor.water = 0.0
	for it: Array in [[110.0, "use+ долить воду"], [111.0, "use+ долить воду (мотор раскалён, лучше остудить)"]]:
		_bus.motor.temp = it[0]
		_expect("Долить при %.0f °C" % it[0], _with_can(Canister.Fluid.WATER), _use_of(P.RADIATOR), [it[1], " Вода 0 %"])
	var a: Dictionary
	for it: Array in [[1.0, 0.5], [0.6, 0.5], [0.3, 1.5], [0.001, 2.5]]:
		_reset()
		_bus.motor.health = it[0]
		a = _bus.driver_actions()[0]
		check("Пуск с ресурсом %.1f: держать %.1f с" % it, is_equal_approx(a.hold, it[1]) and a.blocked == "", "%.2f" % a.hold)
	_bus.motor.health = 0.0
	a = _bus.driver_actions()[0]
	check("Заклинил: не завести", a.blocked == "Мотор заклинил, нужен другой" and "мотор заклинил" in _bus.dash_text(), a.blocked)
	_reset()
	_bus.motor.charge = 0.09
	a = _bus.driver_actions()[0]
	check("Аккумулятор сел: видно в подсказке", a.text != "" and a.id == &"roll" and a.blocked == "Аккумулятор сел: включите 2-ю и разгоните машину" and _bus.engine_refusal() == "", a.blocked)
	for it: Array in [[P.ENGINE, 0, "заклинивший двигатель"], [P.ENGINE, 152, "изношенный двигатель"], [P.ENGINE, 153, "двигатель"],
			[P.BATTERY, 25, "севший аккумулятор"], [P.BATTERY, 26, "аккумулятор"], [P.BELT, 127, "изношенный ремень"], [P.BELT, 128, "ремень"],
			[P.CLUTCH, 0, "сгоревший диск сцепления"], [P.CLUTCH, 127, "изношенный диск сцепления"], [P.CLUTCH, 128, "диск сцепления"]]:
		var p := _who(-1, false, it[0])
		p.net_held.net_state = it[1]
		check("Деталь с байтом %d: %s" % [it[1], it[2]], p.net_held.display_name == it[2], p.net_held.display_name)
		check("И заметка", p.net_held.get_actions(p, p.net_held.use_area).size() == 2 and p.net_held.get_actions(p, p.net_held.use_area)[1].text == Bukhanka.wear_text(it[0], it[1] / 255.0),
				Bukhanka.wear_text(it[0], it[1] / 255.0))
		p.free()


## Все сочетания деталей, дверей, мотора и рук: на одной клавише с одним способом нажатия одно действие.
func _every_state() -> void:
	var people: Array[Someone] = []
	for held: int in [-1, P.DOOR_0, P.WHEEL_FL, P.BELT, P.ENGINE, P.COVER, P.CLUTCH]:
		for seat: int in [-1, 0, 1, 3]:
			people.append(_who(seat, false, held))
	for fluid: Canister.Fluid in [Canister.Fluid.FUEL, Canister.Fluid.WATER, Canister.Fluid.OIL]:
		people.append(_with_can(fluid))
		people.append(_with_can(fluid, 0))
	var bad := 0
	var seen := 0
	for parts: int in [Bukhanka.ALL_PARTS, 0, Bukhanka.ALL_PARTS & ~(1 << P.BELT), Bukhanka.ALL_PARTS & ~(1 << P.ENGINE | 1 << P.BELT),
			Bukhanka.ALL_PARTS & ~(1 << P.COVER | 1 << P.WHEEL_FL | 1 << P.DOOR_0)]:
		for doors_open: int in [0, 255]:
			for engine: bool in [false, true]:
				_reset()
				_bus.net_parts = parts
				_bus.net_doors = doors_open
				_bus.engine_on = engine
				_bus.motor.radiator = 0.5
				_bus.motor.health = 0.4
				for p in people:
					for part in range(P.CLUTCH + 1):
						if not Bukhanka.is_removable(part):
							continue
						var raw := _bus.get_actions(p, _use_of(part))
						for i in raw.size():
							seen += 1
							for k in i:
								if Hold.same_press(raw[i], raw[k]):
									bad += 1
					if p.net_seat >= 0:
						var own := _bus.seat_actions(p)
						bad += int(own.size() == 2 and Hold.same_press(own[0], own[1]))
	check("Действия одного объекта не спорят", bad == 0 and seen > 1000, "спорных %d из %d" % [bad, seen])
	for p in people:
		p.free()


# ---------------------------------------------------------------- Мотор и газ

func _engine() -> void:
	_reset()
	var act := func() -> Dictionary: return _bus.driver_actions()[0]
	var a: Dictionary = act.call()
	check("Заглушен: удержать, чтобы завести", a.hold == Hold.TIME.engine and a.blocked == "" and "заглушен" in _bus.dash_text(), _bus.dash_text())
	for it: Array in [[P.ENGINE, "двигателя"], [P.BATTERY, "аккумулятора"], [P.FUEL_TANK, "бензобака"]]:
		_reset()
		_bus.engine_on = true
		_bus.net_parts &= ~(1 << it[0])
		_bus._engine_tick()
		a = act.call()
		check("Без %s глохнет и не заводится" % it[1], not _bus.engine_on and it[1] in a.blocked, a.blocked)
	_reset()
	_bus.engine_on = true
	_bus.net_parts &= ~(1 << P.BELT)
	_bus._engine_tick()
	check("Без ремня работает, но зарядки нет", _bus.engine_on and "нет зарядки" in _bus.dash_text(), _bus.dash_text())
	_bus.engine_on = false
	check("И заводится", act.call().blocked == "")
	for it: Array in [[0.0, 20.0, false, "Мотор не заведётся: нет бензина"], [28.0, 120.0, true, "Мотор перегрет, дайте остыть"]]:
		_reset()
		_bus.engine_on = true
		_bus.motor.fuel = it[0]
		_bus.motor.temp = it[1]
		_bus.motor.overheated = it[2]
		_bus._engine_tick()
		check("Глохнет и не заводится: %s" % it[3], not _bus.engine_on and act.call().blocked == it[3], act.call().blocked)
	_reset()
	_bus.engine_on = true
	_bus.speed = 7.0 / 3.6
	check("7 км/ч: можно заглушить", act.call().hold == 0.0 and act.call().blocked == "")
	_bus.speed = 9.0 / 3.6
	check("9 км/ч: нельзя", act.call().blocked != "", act.call().blocked)
	for it: Array in [[Vector3.ZERO, true, "стоит — мотор работает"], [Vector3(0, 0, 5), false, "едет — глохнет"]]:
		_reset()
		_bus.engine_on = true
		_bus.net_seats = [7, 0, 0, 0] as Array[int]
		_bus._engine_tick()
		_bus.linear_velocity = it[0]
		_bus.net_seats = [0, 0, 0, 0] as Array[int]
		_bus._engine_tick()
		check("Водитель вышел, машина " + it[2], _bus.engine_on == it[1])


## Машина, у которой не крутит стартер.
class DeadBattery extends Bukhanka:
	## Та же машина из сцены; смена скрипта сбрасывает её настройки, поэтому возвращаем их.
	static func make() -> Node:
		var car: Node = load("res://vehicle/bukhanka.tscn").instantiate()
		var tuned := [&"wheel_radius", &"max_steer_deg", &"final_drive"].map(func(n: StringName) -> Array: return [n, car.get(n)])
		car.set_script(DeadBattery)
		for it: Array in tuned:
			car.set(it[0], it[1])
		return car

	func starter_refusal() -> String:
		return "Аккумулятор сел"


## Стартер не крутит: на той же ЛКМ вместо «завести мотор» — «завести с хода».
func _roll_start() -> void:
	var car := DeadBattery.make()
	add_child(car)
	car.set_physics_process(false)
	car.freeze = true
	for it: Array in [[0, 0.0, "Аккумулятор сел: включите 2-ю и разгоните машину"], [0, 30.0, "Аккумулятор сел: включите 2-ю и разгоните машину"],
			[2, 0.0, "Разгоните машину: ещё 5 км/ч"], [2, 4.5, "Разгоните машину: ещё 1 км/ч"], [2, 5.1, ""], [1, 3.3, ""], [4, 10.0, "Разгоните машину: ещё 3 км/ч"],
			[-1, -2.7, ""], [-1, 10.0, "Разгоните машину: ещё 13 км/ч"], [2, -10.0, "Разгоните машину: ещё 15 км/ч"]]:
		car.gear = it[0]
		car.speed = it[1] / 3.6
		for i in 4:
			car.omega[i] = car.speed / car.wheel_radius
		var a: Dictionary = car.driver_actions()[0]
		check("Стартер мёртв, передача %d, %.1f км/ч" % [it[0], it[1]], a.key == Hold.HANDS and a.hold == Hold.TIME.roll and a.text == "завести с хода" and a.blocked == it[2], a.blocked)
	car.gear = 2
	car.speed = 3.0
	for i in 4:
		car.omega[i] = 0.0
	check("Юзом мотор не завести", car.roll_refusal() != "", car.roll_refusal())
	car.motor.fuel = 0.0
	check("Нет бензина: причина та же, что и у стартера", car.driver_actions()[0].blocked == car.engine_refusal() and car.driver_actions()[0].text == "")
	for on: bool in [false, true]:
		car.engine_on = on
		var all: Array = car.driver_actions()
		check("У водителя на клавише одно действие, мотор %s" % on, Hold.resolve(all).size() == all.size() and all.size() == 3)
	car.free()


func _part_source() -> void:
	var source: PartSource = load("res://props/part_source.tscn").instantiate()
	source.part = P.BATTERY
	add_child(source)
	var use := source.get_node(^"Use") as Interactable
	for it: Array in [["руки пусты", _who(), "взять аккумулятор", ""], ["такая же деталь", _who(-1, false, P.BATTERY), "сдать аккумулятор", ""],
			["другая деталь", _who(-1, false, P.BELT), "взять аккумулятор", "Руки заняты"], ["канистра", _with_can(Canister.Fluid.FUEL), "взять аккумулятор", "Руки заняты"]]:
		var acts: Array = use.get_actions(it[1])
		check("Склад, %s" % it[0], acts.size() == 1 and acts[0].key == Hold.USE and acts[0].text == it[2] and acts[0].blocked == it[3]
				and acts[0].hold == Bukhanka.work_time(P.BATTERY), str(acts))
		it[1].free()
	source.free()


func _gas() -> void:
	for it: Array in [[&"throttle", [], 1, 0.8], [&"throttle", [&"boost"], 1, 1.0], [&"throttle", [&"crawl"], 1, 0.5],
			[&"brake_reverse", [], 1, -1.0], [&"brake_reverse", [&"boost"], 1, -1.0], [&"brake_reverse", [], -1, -1.0],
			[&"throttle", [], -1, 0.8], [&"throttle", [&"boost"], -1, 1.0], [&"throttle", [&"crawl"], -1, 0.5], [&"throttle", [], 0, 0.8]]:
		_bus.gear = it[2]
		for a: StringName in [it[0]] + it[1]:
			Input.action_press(a)
		var got := _bus._pedals()
		for a: StringName in [it[0]] + it[1]:
			Input.action_release(a)
		check("Педали: %s %s, передача %d" % [it[0], it[1], it[2]], is_equal_approx(got, it[3]), "%.2f" % got)


# ---------------------------------------------------------------- Настоящий игрок: клавиши, двери, камеры

var _me: NetPlayer


func _live() -> void:
	_reset()
	_bus.net_vid = 1
	_block(Vector3(0, -0.5, 0), Vector3(100, 1, 100))
	_me = load("res://player/player.tscn").instantiate()
	add_child(_me)
	_me._on_spawned()
	# Тик машины целиком здесь не нужен: только зоны взаимодействия.
	get_tree().physics_frame.connect(func() -> void: _bus._update_unit_uses())
	await _crouch()
	await _doors()
	await _passenger()
	await _through_side()
	await _reseat()
	await _salon_floor()
	await _live_visors()
	await _gear_keys()
	await _salon_item()
	await _push_notes()
	await _cameras()
	Net.local_player = null
	_me.free()


func _block(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	body.position = at
	add_child(body)
	return body


func _wait(seconds: float) -> void:
	for i in roundi(seconds / DT):
		await get_tree().physics_frame
	await get_tree().process_frame


func _key(key: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _press(key: Key, seconds := 0.05) -> void:
	_key(key, true)
	await _wait(seconds)
	_key(key, false)
	await _wait(0.05)


func _stand_at(at: Vector3) -> void:
	_me.global_position = at
	_me.velocity = Vector3.ZERO
	await _wait(0.2)


func _look(at: Vector3) -> void:
	var d := at - _me.head.global_position
	_me.net_yaw = atan2(-d.x, -d.z)  # машина в проверке не повёрнута, поэтому годится и внутри неё
	_me.net_pitch = atan2(d.y, Vector2(d.x, d.z).length())
	await _wait(0.1)


func _capsule() -> float:
	return (_me.shape.shape as CapsuleShape3D).height


func _crouch() -> void:
	await _stand_at(Vector3(20, 0.01, 20))
	check("Стоя: рост и глаза", is_equal_approx(_capsule(), _me.body_height) and is_equal_approx(_me.head.position.y, _me.head_height))
	_key(KEY_C, true)
	_key(KEY_C, false)
	await _wait(0.05)
	var mid := _me.head.position.y
	await _wait(0.2)
	check("C: присел", _me.net_crouch and is_equal_approx(_capsule(), _me.salon_body_height) and is_equal_approx(_me.head.position.y, _me.salon_head_height)
			and _me.mannequin.pose == Mannequin.Pose.CROUCH, "глаза %.2f" % _me.head.position.y)
	check("Глаза опускаются плавно", mid < _me.head_height and mid > _me.salon_head_height, "через 0,05 с %.2f" % mid)
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	await _wait(0.2)
	var v := Vector2(_me.velocity.x, _me.velocity.z).length()
	_key(KEY_SHIFT, false)
	_key(KEY_W, false)
	check("В приседе 1,5 м/с, Shift не помогает", is_equal_approx(v, 1.5), "%.2f" % v)
	await _wait(0.1)
	_key(KEY_SPACE, true)
	await _wait(0.03)
	var hop := _me.velocity.y
	_key(KEY_SPACE, false)
	await _wait(0.25)
	check("Пробел: встал, а не прыгнул", not _me.net_crouch and hop <= 0.0 and is_equal_approx(_capsule(), _me.body_height) and is_equal_approx(_me.head.position.y, _me.head_height))
	await _press(KEY_C)
	var lid := _block(_me.global_position + Vector3(0, 1.5, 0), Vector3(1, 0.2, 1))
	await _wait(0.05)
	await _press(KEY_C)
	check("Под препятствием C не поднимает", _me.net_crouch and is_equal_approx(_capsule(), _me.salon_body_height))
	await _press(KEY_SPACE)
	check("И Пробел тоже", _me.net_crouch)
	lid.free()
	await _wait(0.05)
	await _press(KEY_C)
	check("Препятствия нет: C поднимает", not _me.net_crouch)


func _open(door: int) -> bool:
	return _bus.net_doors & (1 << door) != 0


func _texts() -> Array:
	return _me._actions.map(func(a: Dictionary) -> String: return ("+" if a.hold > 0.0 else "") + a.text)


func _doors() -> void:
	var out := _bus.door_outside_world(0)
	out.y = 0.01
	var door := _use_of(P.DOOR_0)
	await _stand_at(out)
	await _look(door.global_position)
	check("Закрытая дверь водителя: только открыть", _me._focus == door and _texts() == ["+открыть дверь"], str(_texts()))
	await _press(KEY_F)
	await _wait(0.5)
	check("Нажал F на закрытой: ничего", _me.net_vehicle_id == 0 and _me._pending_bus == null and not _open(0) and _bus.net_seats[0] == 0)
	await _press(KEY_F, 0.6)
	check("Удержал F: дверь открыта, я снаружи", _open(0) and _me.net_vehicle_id == 0)
	await _wait(1.0)
	check("Сама не закрывается", _open(0))
	await _press(KEY_F, 0.6)
	check("Удержал F ещё раз: закрыта", not _open(0) and _me.net_vehicle_id == 0)
	await _press(KEY_F, 0.6)
	await _press(KEY_C)
	await _look(door.global_position)
	await _press(KEY_F)
	check("Нажал F на открытой: сел за руль", _me.net_seat == 0 and _open(0))
	check("Посадка сбросила присед", not _me.net_crouch)
	await _press(KEY_C)
	check("За рулём C не приседает", not _me.net_crouch)
	await _wait(1.0)
	check("Дверь за спиной осталась открытой", _open(0))
	await _look(_me.head.global_position + Vector3.BACK)
	check("Сидя без цели, дверь открыта: выйти или закрыть", _me._focus == null and _texts().slice(0, 2) == ["выйти", "+закрыть дверь"], str(_texts()))
	await _press(KEY_F, 0.6)
	check("Удержал F, не целясь: закрыл и сижу", not _open(0) and _me.net_seat == 0)
	check("Дверь закрыта: выйти не предлагают", "выйти" not in _texts() and "+открыть дверь" in _texts(), str(_texts()))
	await _press(KEY_F)
	check("Нажал F: через закрытую не вышел", _me.net_seat == 0 and _me.net_vehicle_id == 1 and not _open(0))
	await _look(door.global_position)
	await _press(KEY_F)
	check("И глядя на неё тоже", _me._focus == door and _me.net_seat == 0 and not _open(0))
	await _press(KEY_F, 0.6)
	check("Сидя удержал F на своей двери: открыл и сижу", _open(0) and _me.net_seat == 0)
	await _press(KEY_F)
	check("Нажал F: вышел", _me.net_vehicle_id == 0 and _me.net_seat == -1 and _bus.net_seats[0] == 0 and _open(0))
	# Дверь захлопнули между подсказкой и нажатием.
	_bus.net_doors = 0
	door.perform(_me, &"sit")
	check("Запоздалое «сесть» в закрытую дверь не проходит", _me._pending_bus == null and _bus.net_seats[0] == 0)
	_seat_use(0).perform(_me, &"sit")
	_seat_use(2).perform(_me, &"sit")
	check("И на сиденье сквозь борт", _me._pending_bus == null)
	_use_of(P.DOOR_2).perform(_me, &"enter")
	check("И «залезть»", _me.net_vehicle_id == 0)
	_me.request_seat(_bus, 0)
	await _wait(0.1)
	_bus.perform_seat(_me, &"stand")
	check("Запоздалое «выйти» тоже", _me.net_seat == 0)
	_bus.net_parts &= ~(1 << P.DOOR_0)
	await _look(_me.head.global_position + Vector3.BACK)
	await _press(KEY_F)
	check("Двери нет: вышел в проём", _me.net_vehicle_id == 0)
	_bus.net_parts = Bukhanka.ALL_PARTS


## Пассажир впереди: у него своя дверь.
func _passenger() -> void:
	_bus.net_doors = 1
	_me.request_seat(_bus, 1)
	await _wait(0.1)
	await _look(_me.head.global_position + Vector3.BACK)
	await _press(KEY_F)
	check("Пассажир: через дверь водителя не выйти", _me.net_seat == 1)
	await _press(KEY_F, 0.6)
	check("Удержал F: открыл свою", _open(1) and _open(0) and _me.net_seat == 1)
	await _press(KEY_F)
	check("Нажал F: вышел на свою сторону", _me.net_vehicle_id == 0 and _me.global_position.x < -1.0)
	_bus.net_doors = 0


## Из точки рядом с бортом луч проходит кузов насквозь, но сесть не предлагают.
func _through_side() -> void:
	for it: Array in [[Vector3(-1.4, 0.01, 0.26), 3], [Vector3(1.4, 0.01, 0.26), 2]]:
		await _stand_at(it[0])
		await _look((_seat_use(it[1]).get_node(^"Shape") as Node3D).global_position)
		check("Смотрю сквозь борт на место %d" % it[1], _me._focus == _seat_use(it[1]) and _me._actions.is_empty(), str(_texts()))
		await _press(KEY_F)
		check("Нажал F: остался снаружи", _me.net_vehicle_id == 0 and _me._pending_bus == null)


func _reseat() -> void:
	var side := _bus.door_outside_world(2)
	side.y = 0.01
	await _stand_at(side)
	await _look(_use_of(P.DOOR_2).global_position)
	await _press(KEY_F)
	check("Нажал F на закрытой боковой: снаружи", _me.net_vehicle_id == 0 and not _open(2))
	await _press(KEY_F, 0.6)
	await _press(KEY_F)
	check("Открыл и нажал F: стою в салоне", _me.net_vehicle_id == 1 and _me.net_seat == -1 and _open(2))
	await _wait(1.0)
	check("Боковая сама не закрылась", _open(2))
	await _press(KEY_C)
	check("В салоне C ничего не делает", not _me.net_crouch)
	_bus.net_doors = 0
	await _battery()
	_me.global_position = _bus.local_to_interior(Vector3(0.0, 0.68, -0.3))  # у лавки: перегородки нет, вперёд всё открыто
	await _wait(0.1)
	for i in [2, 3]:
		await _look((_seat_use(i).get_node(^"Shape") as Node3D).global_position)
		check("Из салона место %d на лавке под прицелом" % i, _me._focus == _seat_use(i) and _me._actions.size() == 1, str(_texts()))
	for i in [1, 0]:
		await _look((_seat_use(i).get_node(^"Back") as Node3D).global_position)
		check("Из салона переднее место %d под прицелом" % i, _me._focus == _seat_use(i) and _me._actions.size() == 1, str(_me._focus))
	await _press(KEY_F)
	check("Пересел вперёд при закрытых дверях", _me.net_seat == 0)
	_bus.request_seat(-1, _me.player_id())
	_me.net_seat = -1
	_me._apply_layers()
	_me.global_position = _bus.local_to_interior(_bus.seat_stand_local(3))
	await _wait(0.1)
	await _look((_seat_use(3).get_node(^"Shape") as Node3D).global_position)
	await _press(KEY_F)
	check("Стоя нажал F на сиденье: сел", _me.net_seat == 3)
	await _look((_seat_use(2).get_node(^"Shape") as Node3D).global_position)
	check("Сидя вижу соседнее место", _me._focus == _seat_use(2))
	await _press(KEY_F, 0.6)
	check("Удержал F: пересел", _me.net_seat == 2 and _bus.net_seats[3] == 0)
	await _look((_seat_use(3).get_node(^"Shape") as Node3D).global_position)
	await _press(KEY_F)
	check("Нажал F, глядя на место: встал, хотя двери закрыты", _me.net_seat == -1 and _me.net_vehicle_id == 1)
	_me.global_position = _bus.local_to_interior(_bus.door_inside_local(2))
	await _wait(0.1)
	await _look(_use_of(P.DOOR_2).global_position)
	await _press(KEY_F)
	_use_of(P.DOOR_2).perform(_me, &"leave")
	check("Нажал F на закрытой изнутри: остался в салоне", _me.net_vehicle_id == 1 and not _open(2))
	await _press(KEY_F, 0.6)
	await _press(KEY_F)
	check("Открыл и нажал F: вышел", _me.net_vehicle_id == 0 and _open(2))
	_bus.net_doors = 0


## Сзади в салоне пусто: до задних дверей ходят свободно, а рычажок боковой двери виден отовсюду.
func _salon_floor() -> void:
	const LEVER := Vector3(-0.9, 1.161, -0.607)  # tools/build_body.py: fit.lever у Door2
	_me.enter_vehicle(_bus, Vector3(0.0, 0.68, -0.3))
	_me.net_yaw = 0.0  # лицом к задним дверям
	_key(KEY_W, true)
	await _wait(1.0)
	check("Дошёл до задних дверей", absf(_me.net_local_pos.z + 1.856) < 0.05, str(_me.net_local_pos))
	_me.net_yaw = -PI / 2
	await _wait(0.5)
	check("И в угол к борту", absf(_me.net_local_pos.x - 0.609) < 0.05 and absf(_me.net_local_pos.z + 1.856) < 0.05, str(_me.net_local_pos))
	_me.net_yaw = PI
	await _wait(0.5)
	check("Кожух колеса не пускает сквозь себя", _me.net_local_pos.z < -1.5 and absf(_me.net_local_pos.y - Bukhanka.FLOOR_Y) < 0.05, str(_me.net_local_pos))
	_key(KEY_SPACE, true)
	await _wait(0.5)
	_key(KEY_SPACE, false)
	await _wait(0.5)
	check("И с прыжка на нём не застрять", _me.net_local_pos.z < -1.5 and absf(_me.net_local_pos.y - Bukhanka.FLOOR_Y) < 0.05, str(_me.net_local_pos))
	_key(KEY_W, false)
	for at: Vector3 in [Vector3(-0.55, 0.68, -1.8), Vector3(0.0, 0.68, -1.8), Vector3(0.55, 0.68, -1.8), Vector3(-0.2, 0.68, -1.2)]:
		_me.global_position = _bus.local_to_interior(at)
		await _wait(0.1)
		await _look(_bus.to_global(LEVER))
		check("Рычажок боковой двери под прицелом от %s" % at, _me._focus == _use_of(P.DOOR_2), str(_texts()))
		await _press(KEY_F, 0.6)
		check("И дверь открывается", _open(2))
		_bus.net_doors = 0
	_me.exit_vehicle(_bus.door_outside_world(2))


## Аккумулятор на полу за сиденьем водителя: из салона он под прицелом, а сквозь борт владелец его не отдаст.
func _battery() -> void:
	var use := _use_of(P.BATTERY)
	_me.global_position = _bus.local_to_interior(Vector3(0.45, 0.68, -0.35))
	await _wait(0.1)
	await _look(use.global_position)
	check("Из салона аккумулятор под прицелом", _me._focus == use and "+снять аккумулятор" in _texts(), str(_texts()))
	_me.exit_vehicle(_bus.door_outside_world(0))
	await _wait(0.1)
	_bus.request_detach(P.BATTERY, _me.player_id())
	await _wait(0.1)
	check("Сквозь закрытый борт владелец его не отдаст", _bus.has_part(P.BATTERY))
	_me.enter_vehicle(_bus, _bus.door_inside_local(2))
	await _wait(0.1)


func _live_visors() -> void:
	for seat: int in [0, 1]:
		_me.request_seat(_bus, seat)
		await _wait(0.1)
		_bus.linear_velocity = Vector3(0, 0, 10)  # на ходу
		await _look(_me.head.global_position + Vector3.BACK)
		check("Место %d: прямо вперёд козырёк не мешает" % seat, _me._focus == null)
		for i: int in [seat, 1 - seat]:
			var middle := func() -> Vector3: return (_visor_use(i).get_node(^"Shape") as Node3D).global_position
			await _look(middle.call())
			check("Место %d: поднятый козырёк %d под прицелом" % [seat, i], _me._focus == _visor_use(i) and "+опустить козырёк" in _texts(), str(_texts()))
			await _press(KEY_F)
			check("Короткое F его не трогает", _bus.net_doors == 0)
			await _press(KEY_F, 0.6)
			await _wait(0.6)
			check("Удержал F: опустил только его", _bus.net_doors == 1 << (Bukhanka.VISOR + i) and is_zero_approx(_bus.visors[i].rotation.x)
					and _bus.visors[1 - i].rotation.x > 2.0, "биты %d" % _bus.net_doors)
			await _look(middle.call())
			check("Опущенный тоже под прицелом", _me._focus == _visor_use(i) and "+поднять козырёк" in _texts(), str(_texts()))
			await _press(KEY_F, 0.6)
			await _wait(0.6)
			check("Удержал F: поднял", _bus.net_doors == 0 and is_equal_approx(rad_to_deg(_bus.visors[i].rotation.x), Bukhanka.VISOR_ANGLE))
		_bus.linear_velocity = Vector3.ZERO
		_me.stand_up()
		await _wait(0.1)
	_me.enter_vehicle(_bus, Vector3(0.2, 0.68, 0.0))
	await _wait(0.1)
	await _look((_visor_use(0).get_node(^"Shape") as Node3D).global_position)
	await _press(KEY_F, 0.6)
	check("Стоя в салоне дотянулся до козырька", _bus.net_doors == 1 << Bukhanka.VISOR, str(_texts()))
	_bus.net_doors = 0
	_me.exit_vehicle(_bus.door_outside_world(2))
	await _stand_at(Vector3(0.39, 0.6, 2.6))
	await _look((_visor_use(0).get_node(^"Shape") as Node3D).global_position)
	await _press(KEY_F, 0.6)
	check("Снаружи через лобовое — нет", _bus.net_doors == 0 and _me._actions.is_empty(), str(_texts()))


## Передачу получают остальные, а новый владелец едет дальше на ней же.
func _gear_net() -> void:
	check("До первого пакета у чужой копии нейтраль", (_bus.net_drive & 7) - 1 == 0)
	var got := []
	for g: int in [-1, 0, 1, 4]:
		_bus.gear = g
		_bus._publish()
		_bus.gear = 2
		_bus._receive(DT)
		_bus._take_over()
		got.append(_bus.gear)
	check("Передача дошла и пережила смену владельца", got == [-1, 0, 1, 4], str(got))
	_bus.gear = 0
	_bus._publish()


func _gear_keys() -> void:
	_bus.gear = 0
	_bus.speed = 0.0
	_me.request_seat(_bus, 0)
	await _wait(0.1)
	var seen := []
	for key: Key in [KEY_E, KEY_E, KEY_E, KEY_E, KEY_E, KEY_Q, KEY_Q, KEY_Q, KEY_Q, KEY_Q, KEY_Q]:
		await _press(key)
		seen.append(_bus.gear)
	check("Водитель: E вверх, Q вниз, по одной, упоры 4 и R", seen == [1, 2, 3, 4, 4, 3, 2, 1, 0, -1, -1], str(seen))
	_key(KEY_SHIFT, true)
	await _press(KEY_E, 0.6)
	_key(KEY_SHIFT, false)
	check("Держит E вместе с Shift: одна передача", _bus.gear == 0)
	# Самые длинные строки приборов: всё включено, мотор заглушен, детали нет, все покрышки битые
	var hud: Node = load("res://game/main.tscn").instantiate()
	var label := hud.get_node(^"HUD/Prompt") as Label
	label.get_parent().remove_child(label)
	add_child(label)
	hud.free()
	_bus.low_range = true
	_bus.diff_lock = true
	_bus.four_wheel_drive = true
	_bus.speed = 20.0
	for i in 4:
		_bus._set_tire(i, UazBody.Tire.FLAT)
	var worst := 0.0
	for state in 3:
		_bus.engine_on = state == 0
		_bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.BATTERY) if state == 2 else Bukhanka.ALL_PARTS
		label.text = _bus.dash_text() + "\n" + _me.driver_keys()
		worst = maxf(worst, label.get_minimum_size().x)
		check("Передача в приборах видна", "передача N" in _bus.dash_text(), _bus.dash_text())
	check("Приборы и подсказки влезают в 1280", worst <= 1280.0 and "[Q, E] передача" in _me.driver_keys(), "%.0f px" % worst)
	label.free()
	_reset()
	_bus.four_wheel_drive = false
	_bus.low_range = false
	_bus.diff_lock = false
	_bus.net_seats = [0, 0, 0, 0] as Array[int]
	_me.request_seat(_bus, 1)
	await _wait(0.1)
	await _press(KEY_E)
	await _press(KEY_Q)
	await _press(KEY_Q)
	check("Пассажир передачи не трогает", _me.net_seat == 1 and _bus.gear == 0, "место %d, передача %d" % [_me.net_seat, _bus.gear])
	_me.stand_up()
	await _wait(0.1)
	_me.exit_vehicle(_bus.door_outside_world(2))


## Вещь в салоне снаружи берут только через открытую дверь.
func _salon_item() -> void:
	var item: PickupItem = load("res://items/canister.tscn").instantiate()
	add_child(item)
	item.net_vehicle_id = 1
	item.net_local_pos = Vector3(-0.3, 1.0, -0.4)
	var side := _bus.door_outside_world(2)
	side.y = 0.01
	await _stand_at(side)
	check("Двери закрыты: вещь из салона не взять", item.get_actions(_me, item.use_area).is_empty())
	item.perform(_me, item.use_area, &"take")
	check("И запоздалое «взять» не проходит", _me.net_held == null and not item._want_pickup)
	_bus.net_doors = 1 << 2
	check("Боковая открыта: можно", item.get_actions(_me, item.use_area).size() == 1)
	await _stand_at(Vector3(1.8, 0.01, -0.4))
	check("С другого борта — нет", item.get_actions(_me, item.use_area).is_empty())
	_me.enter_vehicle(_bus, _bus.door_inside_local(2))
	_bus.net_doors = 0
	check("Изнутри можно всегда", item.get_actions(_me, item.use_area).size() == 1)
	_me.exit_vehicle(_bus.door_outside_world(2))
	item.free()


## Заметка «толкать» — только когда больше показать нечего.
func _push_notes() -> void:
	const FREE := "Толкать: нужен водитель, машина на ручнике"
	await _stand_at(Vector3(0.6, 0.01, 3.4))
	await _look(Vector3(0.6, 0.7, 2.08))
	check("Смотрю на передок: как толкать", _texts() == [FREE], str(_texts()))
	_bus.net_seats = [7, 0, 0, 0] as Array[int]
	await _wait(0.05)
	check("Водитель за рулём", _texts() == ["Упритесь и идите — толкать машину"], str(_texts()))
	_bus.net_seats = [0, 0, 0, 0] as Array[int]
	await _look(_use_of(P.RADIATOR).global_position)
	check("На радиаторе её нет", FREE not in _texts() and "+снять радиатор" in _texts(), str(_texts()))
	await _look(Vector3(0.6, 1.7, 1.6))
	check("На лобовом стекле тоже", _texts().is_empty(), str(_texts()))
	await _stand_at(Vector3(0.4, 0.01, -3.0))
	await _look(_use_of(P.DOOR_3).global_position)
	check("На задней двери только дверь", _texts() == ["+открыть дверь"], str(_texts()))
	_key(KEY_W, true)
	await _wait(0.5)
	check("Упёрся без водителя: причина рядом с дверью", _texts() == [FREE, "+открыть дверь"] and _me.net_push == 0, str(_texts()))
	_key(KEY_W, false)
	await _wait(0.1)


func _cameras() -> void:
	var cam := _me.camera
	var door := _use_of(P.DOOR_0)
	var out := _bus.door_outside_world(0)
	out.y = 0.01
	await _stand_at(out + Vector3(0.4, 0, 0))
	await _look(door.global_position)
	check("Из глаз: тела не видно, камера в голове", not _me.mannequin.visible and cam.global_position.is_equal_approx(_me.head.global_position))
	var hand := _me.hand_transform()
	await _press(KEY_V)
	await _wait(0.8)
	var away := cam.global_position.distance_to(_me.head.global_position)
	check("V: камера за спиной, тело видно", _me.mannequin.visible and absf(away - 3.0) < 0.2, "%.2f м" % away)
	check("Рука осталась у персонажа", _me.hand_transform().is_equal_approx(hand))
	# Камера за плечом: наводим прицел на дверь, как это сделал бы игрок.
	for i in 5:
		var d := door.global_position - cam.global_position
		_me.net_yaw = atan2(-d.x, -d.z)
		_me.net_pitch = atan2(d.y, Vector2(d.x, d.z).length())
		await _wait(0.05)
	check("От третьего лица дверь под прицелом", _me._focus == door)
	await _press(KEY_F, 0.6)
	check("И открывается", _open(0))
	_bus.net_doors = 0
	var wall := _block(_me.global_position + Vector3(1.5, 1, 0), Vector3(0.2, 6, 20))
	await _wait(0.2)
	check("Стена за спиной: камера перед ней", cam.global_position.x < wall.position.x - 0.1, "%.2f м до головы" % cam.global_position.distance_to(_me.head.global_position))
	wall.free()
	await _stand_at(out + Vector3(3, 0, 0))
	check("С четырёх метров до двери не достать", _me._focus == null)
	_me.request_seat(_bus, 0)
	await _wait(1.0)
	away = cam.global_position.distance_to(_bus.global_position + Vector3.UP * NetPlayer.CHASE_BUS_UP)
	check("За рулём камера снаружи машины", _me.net_seat == 0 and absf(away - 6.5) < 0.2 and _me.mannequin.visible, "%.2f м" % away)

	_bus.engine_on = true
	_key(KEY_W, true)
	await _wait(0.05)
	var gas: Vector3 = _bus._driver_input()
	var from := cam.global_position
	await _press(KEY_B)
	await _wait(0.3)
	check("B: свободная камера улетела, газа нет", _me.free_camera and gas.x > 0.0 and _bus._driver_input() == Vector3.ZERO
			and cam.global_position.distance_to(from) > 1.0, "%.2f м" % cam.global_position.distance_to(from))
	check("Действий и подсказок нет, override_input не тронут", _me._actions.is_empty() and _me._focus == null and _bus.override_input == null)
	var gears := [_bus.four_wheel_drive, _bus.low_range, _bus.diff_lock, _bus.gear]
	for key: Key in [KEY_Z, KEY_X, KEY_C, KEY_E, KEY_E, KEY_Q, KEY_F, KEY_V]:
		await _press(key)
	check("Z, X, C, Q, E, F и V не срабатывают", gears == [_bus.four_wheel_drive, _bus.low_range, _bus.diff_lock, _bus.gear] and _me.net_seat == 0 and _me._third_person)
	_key(KEY_W, false)
	await _press(KEY_B)
	await _wait(0.1)
	await _press(KEY_F, 0.6)
	check("От третьего лица открыл свою дверь, не целясь", _open(0) and _me.net_seat == 0)
	check("B ещё раз: прежний вид", not _me.free_camera and absf(cam.global_position.distance_to(from)) < 0.3)
	_me.stand_up()
	await _wait(0.2)
	await _look(_me.head.global_position + Vector3(5, 0, 0))
	_key(KEY_F, true)
	await _press(KEY_B)
	var at := _me.global_position
	_key(KEY_W, true)
	await _wait(0.3)
	_key(KEY_W, false)
	_key(KEY_F, false)
	check("Пешком в свободной камере персонаж стоит", at.distance_to(_me.global_position) < 0.01 and not _me._hold.is_busy())
	_me.outside_camera = true
	await _press(KEY_V)
	await _press(KEY_B)
	check("Камера бота: V и B не мешают", not _me.free_camera and _me._third_person and _me.mannequin.visible)
	_me.outside_camera = false
	await _press(KEY_V)
	check("V: снова из глаз", not _me._third_person and not _me.mannequin.visible and cam.global_position.is_equal_approx(_me.head.global_position))
