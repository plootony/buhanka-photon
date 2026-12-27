extends "res://tests/wear_test.gd"
## Масло: расход, давление, заливка, снятый двигатель, бочка, сеть. Сначала чистый расчёт (EngineState),
## потом настоящая игра в локальном режиме.
##   godot --headless --fixed-fps 120 --path godot tests/oil_test.tscn

const NO_PRESSURE := "Нет давления масла: заглушите мотор и долейте"


func _run() -> void:
	await _ticks(2)
	_oil_packing()
	_burning()
	_dry_engine()
	await _start_game()
	if bus and me:
		_can_and_drum()
		var strip := Strip.new()
		var col := CollisionShape3D.new()
		col.shape = BoxShape3D.new()
		(col.shape as BoxShape3D).size = Vector3(400, 1, 6000)
		strip.add_child(col)
		strip.position = FAR + Vector3.DOWN * 0.5
		add_child(strip)
		me.request_seat(bus, 0)
		await _ticks(5)
		await _riding()
		await _pressure()
		_texts_of_oil()
		await _topping_up()
		await _swap()
		await _store()
		_copy()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


# ---------------------------------------------------------------- Расчёт

## Мотор на этих оборотах и температуре, пока не пройдёт seconds или done. Возвращает, сколько прошло.
func _work(s: EngineState, rpm: float, seconds: float, temp := 85.0, done := func() -> bool: return false, running := true) -> float:
	for i in roundi(seconds / DT):
		s.temp = temp
		s.fuel = 28.0
		s.step(DT, running, 0.0, rpm, 0.0, true)
		if done.call():
			return i * DT
	return seconds


func _oiled(oil: float, health := 1.0) -> EngineState:
	var s := S.new()
	s.oil = oil
	s.health = health
	return s


func _oil_packing() -> void:
	var worst := 0.0
	var stable := true
	for i in 500:
		var s := _oiled(randf(), randf())
		var t := S.new()
		t.unpack_extra(s.pack_extra())
		var e := S.new()
		e.new_engine(s.pack_engine())
		worst = maxf(worst, maxf(absf(t.oil - s.oil), maxf(absf(e.oil - s.oil), absf(e.health - s.health))))
		stable = stable and t.pack_extra() == s.pack_extra() and e.pack_engine() == s.pack_engine() and t.is_dry() == s.is_dry() and t.is_oil_low() == s.is_oil_low()
	check("Упаковка туда и обратно, пороги у всех одни", worst < 0.005 and stable, "погрешность %.4f" % worst)
	check("Новый двигатель: полный ресурс и картер", S.new().oil == 1.0 and S.new().pack_engine() == S.NEW_ENGINE and S.NEW_ENGINE == 0xFFFF)
	check("Пороги: 40 и 25 %", not _oiled(0.4).is_oil_low() and _oiled(0.395).is_oil_low() and not _oiled(0.25).is_dry() and _oiled(0.246).is_dry())


func _burning() -> void:
	var s := S.new()
	_work(s, 3500.0, 3600.0)
	check("Исправный: за час ни капли", s.oil == 1.0 and s.health == 1.0)
	s = _oiled(1.0, 0.6)
	_work(s, 2250.0, 600.0)
	check("Ресурс ровно 0,6: не убывает", s.oil == 1.0)
	var empty := func(health: float) -> float:
		var e := _oiled(1.0, health)
		return _work(e, 800.0, 2400.0, 85.0, func() -> bool:
			e.health = health  # без давления он падал бы, а меряем только расход
			return e.oil <= 0.0)
	var slow: float = empty.call(0.599)
	var half: float = empty.call(0.3)
	var fast: float = empty.call(0.001)
	check("Полный картер уходит: у порога за полчаса, у почти мёртвого за 5 минут", absf(slow - 1800.0) < 30.0 and absf(fast - 300.0) < 5.0 and half < slow and half > fast, "%.0f, при 0,3 — %.0f, %.0f с" % [slow, half, fast])
	s = _oiled(1.0, 0.1)
	_work(s, 0.0, 60.0, 85.0, func() -> bool: return false, false)
	check("Заглушенный не тратит", s.oil == 1.0)
	s = S.new()
	_work(s, 4400.0, 9.9)
	var free := s.oil
	_work(s, 4400.0, 20.1)
	check("Перекрутка: 10 с бесплатно, дальше 1 % в секунду", free == 1.0 and _near(s.oil, 0.8, 0.002), "%.3f" % s.oil)
	s = S.new()
	_work(s, 2000.0, 10.0, 120.0)
	var warm := s.oil
	_work(s, 2000.0, 10.0, 125.0)
	check("Выше 120 °C убывает", warm == 1.0 and _near(s.oil, 0.95, 0.001), "10 с на 125 °C: %.3f" % s.oil)


func _dry_engine() -> void:
	var lost := func(oil: float, rpm: float, seconds: float) -> float:
		var s := S.new()
		_work(s, rpm, seconds, 85.0, func() -> bool:
			s.oil = oil
			return false)
		return 1.0 - s.health
	check("На 26 % ресурс цел", lost.call(0.26, 2250.0, 60.0) == 0.0)
	var edge: float = lost.call(0.245, 2250.0, 30.0)
	check("Чуть ниже порога — медленно", edge > 0.03 and edge < 0.09, "%.3f за 30 с" % edge)
	var s := _oiled(0.0)
	var t := _work(s, 2250.0, 200.0, 85.0, func() -> bool: return s.health <= 0.0)
	check("Без масла на 2250 об/мин — минута", absf(t - 60.0) < 2.0, "%.1f с" % t)
	check("Зависит от оборотов", _near(lost.call(0.0, 1125.0, 20.0) * 2.0, lost.call(0.0, 2250.0, 20.0), 0.005), "%.3f и %.3f за 20 с" % [lost.call(0.0, 1125.0, 20.0), lost.call(0.0, 2250.0, 20.0)])
	var warm := []
	for oil: float in [1.0, 0.0]:
		s = _at(40.0)
		s.oil = oil
		for i in roundi(20.0 / DT):
			s.step(DT, true, 10000.0, 2250.0, 0.0, true)
		warm.append(s.temp)
	check("Без масла греется сильнее", warm[1] > warm[0] + 8.0, "за 20 с с 40 °C: %.0f и %.0f °C" % warm)


# ---------------------------------------------------------------- Канистра и бочка

func _oil_can() -> Canister:
	return _cans().filter(func(c: Canister) -> bool: return c.net_fluid == OIL)[0]


func _said_by(actions: Array) -> Array:
	return actions.map(func(a: Dictionary) -> String: return a.blocked if a.blocked else a.text)


func _can_and_drum() -> void:
	var can := _oil_can()
	check("Канистра с маслом: имя, вес, своя краска", can.display_name == "канистру с маслом (20 л)" and is_equal_approx(can.mass, 21.0)
			and Canister.COLORS.count(Canister.COLORS[OIL]) == 1, "%s, %.1f кг" % [can.display_name, can.mass])
	var drums := {}
	for it: Array in [["FuelSource", FUEL, "Бензин"], ["WaterSource", WATER, "Вода"], ["OilSource", OIL, "Масло"]]:
		var drum := get_node(NodePath("Main/" + it[0])) as FluidSource
		drums[it[1]] = drum
		check("Бочка «%s»" % it[2], drum.fluid == it[1] and (drum.get_node(^"Label") as Label3D).text == it[2])
	var oil: FluidSource = drums[OIL]
	var use := oil.get_node(^"Use") as Interactable
	var spots := get_node(^"Main").get_children().filter(func(n: Node) -> bool: return n is FluidSource or n is PartSource or n is Canister)
	var tight := INF
	for i in spots.size():
		for k in i:
			tight = minf(tight, spots[i].global_position.distance_to(spots[k].global_position))
	check("Бочки, склад и канистры друг на друге не стоят", spots.size() >= 11 and tight > 0.9 and (get_node(^"Main/ProvingGround") as ProvingGround).get_surface(oil.global_position) == ProvingGround.GRASS, "ближайшие в %.2f м" % tight)
	check("Без канистры бочка подсказывает", _said_by(oil.get_actions(me, use)) == ["Бочка с маслом, нужна канистра"])
	_take(can)
	check("Полная", _said_by(oil.get_actions(me, use)) == ["Канистра полная"])
	check("Маслом нельзя разбавить", _said_by(drums[FUEL].get_actions(me, use)) == ["Канистра занята: в ней не бензин"] and _said_by(drums[WATER].get_actions(me, use)) == ["Канистра занята: в ней не вода"])
	can.leave(3.0)
	check("Начатую доливают", _said_by(oil.get_actions(me, use)) == ["наполнить канистру маслом"])
	oil.perform(me, use, &"fill")
	check("Долил", can.net_amount == 20.0 and can.net_fluid == OIL)
	can.leave(0.0)
	oil.perform(me, use, &"fill")
	check("Пустую тоже", can.net_amount == 20.0 and can.net_fluid == OIL)
	_take(_cans()[2])
	check("Канистра с водой: масла не налить", _said_by(oil.get_actions(me, use)) == ["Канистра занята: в ней не масло"])
	oil.perform(me, use, &"fill")
	check("И не налилось", _cans()[2].net_fluid == WATER)
	me.net_held.drop(me)


# ---------------------------------------------------------------- На машине

func _riding() -> void:
	_fresh()
	var robot_driver := RobotDriver.new()
	for i in roundi(60.0 / DT):
		robot_driver.drive(bus, Vector3(1, 0, 0), DT)
		await get_tree().physics_frame
	check("Минута полного газа с переключениями: масло и ресурс целы", bus.oil_share() == 1.0 and bus.engine_health() == 1.0, "%.0f км/ч" % (bus.speed * 3.6))
	_fresh()
	bus.override_input = Vector3(1, 0, 0)
	await _drive_for(30.0)
	check("30 с газа на нейтрали: масло убыло", bus.oil_share() < 0.85 and bus.oil_share() > 0.75, "%.2f" % bus.oil_share())


func _pressure() -> void:
	_fresh()
	bus._dry = false
	bus.motor.oil = 0.41
	await _drive_for(0.1)
	check("41 %: тихо", "масл" not in bus.dash_text() and not bus.oil_pressure_low())
	bus.motor.oil = 0.39
	await _drive_for(0.1)
	check("39 %: «мало масла»", "мало масла" in bus.dash_text() and not bus.oil_pressure_low() and said.is_empty(), bus.dash_text())
	# Порог проходим сами: изношенный мотор тратит масло
	bus.motor.health = 0.59
	bus._stage = 1
	bus.motor.oil = 0.2475
	await _drive_for(3.0)
	check("Прошёл 25 %: сообщение и строка", bus.oil_pressure_low() and said == [NO_PRESSURE] and "нет давления масла" in bus.dash_text() and "мало масла" not in bus.dash_text(), str(said))
	said.clear()
	_hud().toast("")
	await _drive_for(3.0)
	check("Второй раз не говорит", said.is_empty(), str(said))
	bus.engine_on = false
	check("Заглушен: давления и не ждём, но масла мало", not bus.oil_pressure_low() and "нет давления" not in bus.dash_text() and "мало масла" in bus.dash_text(), bus.dash_text())
	bus.motor.oil = 1.0
	await _drive_for(0.1)
	bus.engine_on = true
	bus.motor.oil = 0.1
	await _drive_for(0.1)
	check("Долили и снова потеряли: говорит снова", said == [NO_PRESSURE], str(said))
	bus.engine_on = false
	await _drive_for(0.1)
	said.clear()
	_hud().toast("")
	await _drive_for(0.1)
	check("Заглушен без давления: молчит", not bus.engine_on and bus.motor.is_dry() and said.is_empty(), str(said))
	bus.engine_on = true
	await _drive_for(0.1)
	check("Завели без давления: говорит", said == [NO_PRESSURE], str(said))
	said.clear()
	_hud().toast("")
	await _drive_for(1.0)
	check("И только один раз", bus.oil_pressure_low() and said.is_empty(), str(said))
	_fresh()
	bus._dry = false
	bus.motor.oil = 0.0
	bus.override_input = Vector3(0.3, 0, 0)
	var t := await _drive_for(150.0, func() -> bool: return not bus.engine_on)
	await _drive_for(0.1)
	check("Сухой мотор на машине заклинило", t > 20.0 and t < 120.0 and bus.engine_health() == 0.0 and said[-1] == "Мотор заклинил", "%.0f с, %s" % [t, said])


func _texts_of_oil() -> void:
	check("Щуп", Bukhanka.wear_text(P.ENGINE, 0.8, 0.6) == "Ресурс 80 %, масло 60 %", Bukhanka.wear_text(P.ENGINE, 0.8, 0.6))
	check("У других деталей масла нет", Bukhanka.wear_text(P.BATTERY, 0.8) == "Заряд 80 %" and Bukhanka.wear_text(P.BELT, 0.8) == "Ремень 80 %" and Bukhanka.wear_text(P.RADIATOR, 0.8) == "")


func _topping_up() -> void:
	await _parked()
	var can := _oil_can()
	var use := bus.unit_uses.get_child(0) as Interactable
	can.fill(OIL)
	await _beside(Vector3(1.6, 0.0, 1.0))
	bus.motor.oil = 0.6
	bus.motor.health = 0.8
	check("Уровень виден с пустыми руками", "Ресурс 80 %, масло 60 %" in _said_by(bus.get_actions(me, use)), str(_said_by(bus.get_actions(me, use))))
	_take(can)
	bus.motor.temp = 118.0
	check("С ремнём и горячий: долить можно", bus.has_part(P.BELT) and _said_by(bus.get_actions(me, use)) == ["долить масло", "Ресурс 80 %, масло 60 %"], str(_said_by(bus.get_actions(me, use))))
	check("А снять нельзя", bus.work_blocked(P.ENGINE) != "")
	me.pour_held(bus, P.ENGINE)
	check("Долил: вошло 2,32 л, ресурс тот же", _near(bus.motor.oil, 1.0, 0.002) and _near(can.net_amount, 17.68, 0.011) and bus.motor.health == 0.8, "%.3f, в канистре %.2f л" % [bus.motor.oil, can.net_amount])
	# Отказы: и подсказка, и владелец
	var refuse := func(what: String, why: String) -> void:
		var before := bus.motor.oil
		var had := can.net_amount
		var hint := _said_by(bus.get_actions(me, use))
		_hud().toast("")
		me.pour_held(bus, P.ENGINE)
		check("%s: «%s»" % [what, why], why in hint and _hud().toast_label.text == why and bus.motor.oil == before and can.net_amount == had and me._pour.is_empty(), "%s, %s" % [hint, _hud().toast_label.text])
	refuse.call("Полный", "Картер полный")
	bus.motor.oil = 0.3
	bus.engine_on = true
	refuse.call("Работает", "Сначала заглушите мотор")
	bus.engine_on = false
	bus.net_doors = 0
	refuse.call("Кожух закрыт", "Сначала откройте кожух")
	bus.net_parts &= ~(1 << P.COVER)
	check("Кожух снят: можно", bus._pour_blocked(P.ENGINE) == "")
	bus.net_parts = Bukhanka.ALL_PARTS
	bus.net_doors = 1 << Bukhanka.HOOD
	bus.linear_velocity = Vector3(0, 0, 3)
	refuse.call("Едет", "Сначала остановите машину")
	bus.linear_velocity = Vector3.ZERO
	bus.net_parts &= ~(1 << P.ENGINE | 1 << P.BELT)
	refuse.call("Двигателя нет", "Здесь нет двигателя")
	bus.net_parts = Bukhanka.ALL_PARTS
	await _beside(Vector3(9.0, 0.0, 0.0))
	_hud().toast("")
	me.pour_held(bus, P.ENGINE)
	check("Издалека не примет", bus.motor.oil == 0.3 and _hud().toast_label.text == "Слишком далеко", _hud().toast_label.text)
	await _beside(Vector3(1.6, 0.0, 1.0))
	var water: Canister = _cans().filter(func(c: Canister) -> bool: return c.net_fluid == WATER)[0]
	_take(water)
	me.pour_held(bus, P.ENGINE)
	check("Воду в двигатель не льют", bus.motor.oil == 0.3 and "долить масло" not in _said_by(bus.get_actions(me, use)) and _hud().toast_label.text == "В руках нет нужной канистры")
	_take(can)
	bus.motor.water = 5.0
	me.pour_held(bus, P.RADIATOR)
	check("Масло в радиатор тоже", bus.motor.water == 5.0 and _hud().toast_label.text == "В руках нет нужной канистры")
	can.leave(1.0)
	me.pour_held(bus, P.ENGINE)
	check("Мало в канистре: вошло всё, она пуста", _near(bus.motor.oil, 0.3 + 1.0 / 5.8, 0.001) and can.net_fluid == Canister.Fluid.NONE, "%.3f, %s" % [bus.motor.oil, can.display_name])
	# Ответ потерялся: та же просьба второй раз, в том числе у нового владельца
	can.fill(OIL)
	bus.motor.oil = 0.5
	var id := me.player_id()
	bus.request_pour(P.ENGINE, 1.0, 200, id)
	var once := bus.motor.oil
	bus.request_pour(P.ENGINE, 1.0, 200, id)
	var twice := bus.motor.oil
	bus._publish()
	bus._take_over()
	bus.request_pour(P.ENGINE, 1.0, 200, id)
	check("Повторная просьба не наливает второй раз", twice == once and _near(bus.motor.oil, once, 0.005) and _near(once, 0.5 + 1.0 / 5.8, 0.001), "%.3f" % bus.motor.oil)
	bus._pours.clear()
	can.drop(me)


# ---------------------------------------------------------------- Снять и поставить

func _swap() -> void:
	await _parked()
	var id := me.player_id()
	for it: Array in [[0.8, 0.6, "двигатель"], [0.5, 0.1, "изношенный двигатель"], [0.0, 0.7, "заклинивший двигатель"], [1.0, 0.0, "двигатель"]]:
		await _beside(Vector3(2.0, 0.0, 1.0))
		bus.motor = S.new()
		bus.motor.health = it[0]
		bus.motor.oil = it[1]
		bus._stage = bus.motor.wear_stage()
		bus._dry = false
		bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.BELT)
		bus.request_detach(P.ENGINE, id)
		await _ticks(2)
		var item := me.net_held as CarPart
		var bits: int = S.share_byte(it[0]) | S.share_byte(it[1]) << 8
		check("Снял: ресурс %.1f, масло %.1f, %s" % it, item != null and item.net_state == bits and item.display_name == it[2], "%d, %s" % [item.net_state, item.display_name] if item else "пусто")
		if item == null:
			continue
		check("В машине масла не осталось, и она не жалуется", bus.oil_share() == 0.0 and "масл" not in bus.dash_text() and not bus.oil_pressure_low(), bus.dash_text())
		item.drop(me)
		await _ticks(2)
		var note := "Ресурс %d %%, масло %d %%" % [roundi(it[0] * 100.0), roundi(it[1] * 100.0)]
		check("Щуп у снятого", note in _said_by(item.get_actions(me, item.use_area)), str(_said_by(item.get_actions(me, item.use_area))))
		_take(item)
		said.clear()
		_hud().toast("")
		await _beside(Vector3(2.0, 0.0, 1.0))
		me.install_held(bus, P.ENGINE)
		await _drive_for(0.1)
		check("Поставил: такой же", bus.has_part(P.ENGINE) and me.net_held == null and _near(bus.engine_health(), it[0], 0.005) and _near(bus.oil_share(), it[1], 0.005) and said.is_empty(), "%.3f, %.3f, %s" % [bus.engine_health(), bus.oil_share(), said])
	# Остальные детали по-прежнему носят один байт и масла не трогают
	for it: Array in [[P.BATTERY, "charge"], [P.BELT, "belt"], [P.RADIATOR, "radiator"], [P.FUEL_TANK, "fuel"]]:
		bus.net_parts = Bukhanka.ALL_PARTS
		bus.motor = S.new()
		bus.motor.oil = 0.7
		bus.motor.set(it[1], 0.5 * (S.TANK if it[0] == P.FUEL_TANK else 1.0))
		await _beside(Vector3(2.0, 0.0, 0.5))
		bus.net_doors = bus.net_doors & ~1 | int(it[0] == P.BATTERY)  # он за сиденьем водителя: снаружи достают через открытую дверь
		bus.request_detach(it[0], id)
		await _ticks(2)
		var item := me.net_held as CarPart
		var state := item.net_state if item else -1
		me.install_held(bus, it[0])
		await _ticks(2)
		check("Без изменений: %s" % Bukhanka.UNITS[it[0] - P.ENGINE][0], state == 128 and bus.motor.oil == 0.7 and bus.has_part(it[0]), str(state))


func _store() -> void:
	for it: Array in [["EngineSource", 0xFFFF], ["RadiatorSource", 255], ["BatterySource", 255], ["BeltSource", 255]]:
		var source := get_node(NodePath("Main/" + it[0])) as PartSource
		var use := source.get_node(^"Use") as Interactable
		source.perform(me, use, &"take")
		var item := me.net_held as CarPart
		check("Новый со склада: %s" % it[0], item != null and item.net_state == it[1], str(item.net_state) if item else "пусто")
		if it[0] == "EngineSource":
			bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.ENGINE | 1 << P.BELT)
			await _beside(Vector3(2.0, 0.0, 1.0))
			me.install_held(bus, P.ENGINE)
			await _ticks(2)
			check("Поставил новый: ресурс и масло полные", bus.engine_health() == 1.0 and bus.oil_share() == 1.0 and bus.has_part(P.ENGINE))
		else:
			source.perform(me, use, &"return")
			await _ticks(2)
	bus.net_parts = Bukhanka.ALL_PARTS


# ---------------------------------------------------------------- Сеть

func _copy() -> void:
	for it: Array in [[0.6, false, false], [0.35, true, false], [0.2501, true, false], [0.2469, true, true], [0.1, true, true], [0.0, true, true]]:
		bus.motor = S.new()
		bus.motor.oil = it[0]
		bus.engine_on = true
		bus._publish()
		var own := [bus.oil_pressure_low(), bus.motor.is_oil_low(), bus.engine_text()]
		bus.motor = S.new()
		bus.engine_on = false
		bus._receive(DT)
		check("Масло %.4f: у чужой копии то же" % it[0], _near(bus.oil_share(), it[0], 0.005) and own == [it[2], it[1], own[2]] and own == [bus.oil_pressure_low(), bus.motor.is_oil_low(), bus.engine_text()], str(own))
	# Прежний владелец о давлении уже сказал
	bus.motor = S.new()
	bus.motor.oil = 0.2
	bus.engine_on = true
	bus.net_seats = [me.player_id(), 0, 0, 0, 0, 0, 0, 0] as Array[int]
	bus._publish()
	bus.motor = S.new()
	bus._dry = false
	_hud().toast("")
	bus._take_over()
	check("Новый владелец продолжает с того же масла", _near(bus.oil_share(), 0.2, 0.005), "%.3f" % bus.oil_share())
	bus._heat_tick(DT)
	check("И второй раз не говорит", _hud().toast_label.text == "" and bus.oil_pressure_low(), _hud().toast_label.text)
	bus.net_seats = [0, 0, 0, 0, 0, 0, 0, 0] as Array[int]
	bus.engine_on = false
