extends "res://tests/engine_test.gd"
## Поломки: перекрутка, ремень, аккумулятор, ресурс мотора, починка. Сначала чистый расчёт (EngineState),
## потом настоящая игра в локальном режиме.
##   godot --headless --fixed-fps 120 --path godot tests/wear_test.tscn

const S := preload("res://vehicle/engine_state.gd")

var said := [] ## Что сказали водителю


func _run() -> void:
	await _ticks(2)
	_wear_packing()
	_over_rev()
	_charging()
	_heat_wear()
	_worn_engine()
	await _start_game()
	if bus and me:
		_strip(Vector2(400, 6000))
		me.request_seat(bus, 0)
		await _ticks(5)
		await _calm_ride()
		await _neutral()
		await _first_gear()
		await _seize()
		await _idle()
		await _starter()
		_widest()
		await _scald()
		await _mend()
		await _parts()
		await _wet_wheels()
		_net()


# ---------------------------------------------------------------- Расчёт

func _near(a: float, b: float, by := 0.01) -> bool:
	return absf(a - b) <= by


## Мотор на этих оборотах seconds секунд: температура и масло не мешают.
func _spin(s: EngineState, rpm: float, seconds: float, has_belt := true, gas := 1.0, running := true) -> void:
	for i in roundi(seconds / DT):
		s.temp = 85.0
		s.fuel = 28.0
		s.oil = 1.0
		s.step(DT, running, 0.0, rpm, 0.0, true, 1.0, has_belt, gas)


func _wear_packing() -> void:
	var s := S.new()
	check("Старт: всё новое", s.health == 1.0 and s.belt == 1.0 and s.charge == 1.0 and s.over_rev == 0.0)
	var worst := 0.0
	var stable := true
	for i in 500:
		s.health = randf()
		s.belt = randf()
		s.charge = randf()
		var rpm := randf() * 4700.0
		var t := S.new()
		t.unpack_wear(s.pack_wear(rpm))
		var got := S.packed_rpm(s.pack_wear(rpm))
		worst = maxf(worst, maxf(maxf(absf(t.health - s.health), absf(t.belt - s.belt)), absf(t.charge - s.charge)))
		stable = stable and absf(got - rpm) <= 10.01 and t.pack_wear(got) == s.pack_wear(rpm)
	check("Упаковка туда и обратно", worst < 0.005 and stable, "погрешность %.4f" % worst)
	var ends := []
	for h: float in [0.0, 0.00001, 1.0]:
		s.health = h
		s.unpack_wear(s.pack_wear(0.0))
		ends.append(s.health)
	check("Ноль — только у мёртвого, новый остаётся новым", ends[0] == 0.0 and ends[1] > 0.0 and ends[2] == 1.0, str(ends))


func _over_rev() -> void:
	var s := S.new()
	_spin(s, 3900.0, 600.0)
	check("Десять минут на 3900: ничего", s.health == 1.0 and s.belt == 1.0 and s.over_rev == 0.0)
	_spin(s, 4400.0, 9.9)
	check("9,9 с перекрутки: без последствий", s.health == 1.0 and s.belt == 1.0 and s.squeal(4400.0) == 0.0)
	_spin(s, 2000.0, 15.0)
	check("Счёт убывает втрое медленнее", _near(s.over_rev, 4.9, 0.05), "%.2f с" % s.over_rev)
	s = S.new()
	_spin(s, 4400.0, 15.0)
	check("15 с: свистит вполсилы, на малых оборотах молчит", _near(s.squeal(4400.0), 0.5) and s.squeal(2000.0) == 0.0, "%.2f" % s.squeal(4400.0))
	_spin(s, 4400.0, 5.0)
	check("20 с: в полную силу", _near(s.squeal(4400.0), 1.0))
	_spin(s, 4400.0, 5.0)
	check("25 с: ремня половина", _near(s.belt, 0.5), "%.2f" % s.belt)
	_spin(s, 4400.0, 14.5)
	var last := s.belt
	_spin(s, 4400.0, 1.0)
	check("Рвётся на 40-й секунде", last > 0.0 and s.belt == 0.0)
	s = S.new()
	_spin(s, 4400.0, 160.0, false)
	check("150 с сверх первых десяти: половина ресурса", _near(s.health, 0.5), "%.3f" % s.health)
	s = S.new()
	_spin(s, 4400.0, 60.0, true, 1.0, false)
	check("Заглушенный не изнашивается", s.health == 1.0 and s.belt == 1.0 and s.charge == 1.0)


func _charging() -> void:
	var s := S.new()
	s.charge = 0.0
	_spin(s, 2250.0, 150.0)
	check("Зарядка на средних: половина за 2,5 мин", _near(s.charge, 0.5), "%.2f" % s.charge)
	s.charge = 0.0
	_spin(s, 800.0, 150.0)
	check("На холостых медленнее", s.charge > 0.1 and s.charge < 0.25, "%.2f" % s.charge)
	s.charge = 1.0
	_spin(s, 2250.0, 180.0, false)
	check("Без ремня за 3 мин уходит половина", _near(s.charge, 0.5), "%.2f" % s.charge)
	_spin(s, 2250.0, 181.0, false)
	check("За 6 мин — весь", s.charge == 0.0)
	s.charge = 1.0
	s.crank()
	check("Пуск стоит 4 %", _near(s.charge, 0.96, 0.0001))
	s.charge = 0.11
	var before := s.can_crank()
	s.crank()
	check("Ниже 10 % стартер не крутит", before and not s.can_crank())


func _heat_wear() -> void:
	var lost := func(temp: float, seconds: float) -> float:
		var s := S.new()
		for i in roundi(seconds / DT):
			s.temp = temp
			s.step(DT, true, 0.0, 800.0, 0.0, true)
		return 1.0 - s.health
	check("До 120 °C ресурс цел, на 125 °C — 1 % в секунду", lost.call(119.0, 10.0) == 0.0 and _near(lost.call(125.0, 10.0), 0.1, 0.002), "%.3f за 10 с" % lost.call(125.0, 10.0))
	var s := S.new()
	s.temp = 130.5
	s.step(DT, true, 0.0, 800.0, 0.0, true)
	var once := s.health
	for i in 600:
		s.temp = 130.5
		s.step(DT, false, 0.0, 0.0, 0.0, true)
	check("Остановка на 130 °C: ещё 15 % один раз", s.overheated and _near(once, 0.85, 0.001) and s.health == once, "%.3f" % s.health)
	s = _at(110.4)
	var cold := s.is_scalding()
	s.temp = 111.0
	s.quench()
	check("Холодная вода в раскалённый: минус 10 %", not cold and s.is_scalding() and _near(s.health, 0.9, 0.0001))
	s = _at(85.0)
	for i in roundi(300.0 / DT):
		s.step(DT, true, 20000.0, 2500.0, 12.0, true, 1.0, false)
		if s.temp >= 120.0:
			break
	check("Без ремня радиатор не охлаждает", s.temp >= 120.0)


func _worn_engine() -> void:
	var got := []
	for it: Array in [[1.0, 1.0], [0.6, 1.0], [0.45, 0.9], [0.3, 0.8], [0.15, 0.65], [0.0, 0.5]]:
		var s := S.new()
		s.health = it[0]
		got.append(s.strength())
		check("Ресурс %.2f: тяга %.2f" % it, _near(s.strength(), it[1], 0.0001))
		s.temp = 125.0
		check("  и половина от неё на 125 °C", _near(s.strength(), it[1] / 2.0, 0.0001))
	var s := S.new()
	s.health = 0.29
	_spin(s, 800.0, 5.9, true, 0.0)
	var held := s.idle_time < S.IDLE_STALL
	_spin(s, 800.0, 0.2, true, 0.0)
	check("Изношенный держит холостые 6 с", held and s.idle_time >= S.IDLE_STALL)
	_spin(s, 800.0, 0.1, true, 0.5)
	check("С газом счёт сначала", s.idle_time == 0.0)
	s.health = 0.31
	_spin(s, 800.0, 20.0, true, 0.0)
	check("Выше 0,3 холостые держит", s.idle_time == 0.0)


# ---------------------------------------------------------------- На машине

## Новая машина на ровной дороге, я за рулём, мотор работает.
func _fresh(gear := 0) -> void:
	bus.net_parts = Bukhanka.ALL_PARTS
	bus.motor = S.new()
	bus.motor.temp = 85.0
	bus._stage = 0
	bus.engine_on = false
	bus.engine_strength = 1.0
	bus.override_input = Vector3.ZERO
	bus.place(Transform3D(Basis(), FAR + Vector3(0, 0.45, 2900)))
	bus.gear = gear
	bus.engine_rpm = 800.0
	bus.engine_on = true
	said.clear()
	_hud().toast("")


func _hud() -> Node:
	return get_tree().get_first_node_in_group(&"hud")


## Ждёт seconds или пока done не вернёт true. Запоминает сообщения. Возвращает, сколько прошло.
func _drive_for(seconds: float, done := func() -> bool: return false) -> float:
	for i in roundi(seconds / DT):
		await get_tree().physics_frame
		var text: String = _hud().toast_label.text
		if text != "" and (said.is_empty() or said[-1] != text):
			said.append(text)
		if done.call():
			return i * DT
	return seconds


func _calm_ride() -> void:
	_fresh()
	var robot_driver := RobotDriver.new()
	var peak := 0.0
	for i in roundi(90.0 / DT):
		robot_driver.drive(bus, Vector3(1, 0, 0), DT)
		await get_tree().physics_frame
		peak = maxf(peak, bus.engine_rpm)
	check("Разгон 1→4 и минута максималки: износа нет", bus.gear == 4 and bus.motor.health == 1.0 and bus.motor.belt == 1.0 and bus.motor.over_rev == 0.0,
			"%.0f км/ч, не выше %.0f об/мин, %.0f °C" % [bus.speed * 3.6, peak, bus.engine_temp()])


func _neutral() -> void:
	_fresh()
	bus.override_input = Vector3(1, 0, 0)
	await _drive_for(9.0)
	check("9 с газа на нейтрали: тихо", bus.engine_rpm > 3900.0 and bus.belt_slip() == 0.0 and bus.motor.belt == 1.0, "%.0f об/мин" % bus.engine_rpm)
	await _drive_for(9.0)
	check("18 с: ремень свистит", bus.belt_slip() > 0.6 and "ремень свистит" in bus.dash_text(), "%.2f" % bus.belt_slip())
	var items := get_tree().get_nodes_in_group(&"items").size()
	var t := 18.0 + await _drive_for(40.0, func() -> bool: return not bus.has_part(P.BELT))
	check("Ремень порвался примерно на 40-й секунде", t > 37.0 and t < 44.0, "%.1f с" % t)
	await _drive_for(0.1)
	check("Сказали водителю, предмета нет, мотор работает", "Ремень порвался" in said and get_tree().get_nodes_in_group(&"items").size() == items and bus.engine_on and bus.belt_slip() == 0.0, str(said))
	check("В приборах нет зарядки", "нет зарядки" in bus.dash_text(), bus.dash_text())
	bus.override_input = Vector3.ZERO
	var temp := bus.engine_temp()
	var charge := bus.motor.charge
	await _drive_for(20.0)
	check("Без ремня греется и разряжается", bus.engine_temp() > temp + 5.0 and _near(charge - bus.motor.charge, 20.0 / 360.0, 0.002), "%.0f → %.0f °C, заряд %.2f" % [temp, bus.engine_temp(), bus.motor.charge])
	bus.motor.temp = 85.0
	bus.motor.charge = 0.001
	await _drive_for(1.0)
	check("Заряд кончился: заглох", not bus.engine_on and "Мотор заглох: аккумулятор сел" in said and bus.engine_refusal() == "Аккумулятор сел, а без ремня нет зарядки", str(said))
	_fresh()
	bus.motor.charge = 0.0
	await _drive_for(1.0)
	check("С ремнём работает и при пустом", bus.engine_on and bus.engine_refusal() == "" and bus.motor.charge > 0.0)


func _first_gear() -> void:
	_fresh(1)
	bus.override_input = Vector3(1, 0, 0)
	var t := await _drive_for(60.0, func() -> bool: return not bus.has_part(P.BELT))
	check("На 1-й в отсечку ремень рвётся так же", t > 38.0 and t < 48.0 and bus.gear == 1 and bus.motor.health < 0.95, "%.1f с, %.0f км/ч, ресурс %.2f" % [t, bus.speed * 3.6, bus.motor.health])


func _seize() -> void:
	_fresh()
	bus.motor.health = 0.603
	bus.motor.over_rev = 20.0
	bus.override_input = Vector3(1, 0, 0)
	await _drive_for(4.0)
	check("Порог 0,6: «Мотор дымит»", said == ["Мотор дымит"] and "мотор дымит" in bus.dash_text() and bus.engine_health() < 0.6, str(said))
	bus.motor.health = 0.303
	await _drive_for(3.0)
	check("Порог 0,3: «Мотор стучит»", said == ["Мотор дымит", "Мотор стучит"] and "мотор стучит" in bus.dash_text(), str(said))
	bus.motor.health = 0.004
	await _drive_for(4.0)
	check("Ноль: заклинил", not bus.engine_on and said[-1] == "Мотор заклинил" and bus.engine_health() == 0.0, str(said))
	bus.request_engine(true)
	await _drive_for(0.1)
	check("И больше не заводится", not bus.engine_on and said[-1] == "Мотор заклинил, нужен другой")
	_fresh()
	bus.motor.temp = 129.9
	bus.motor.water = 0.0
	bus.override_input = Vector3(1, 0, 0)
	await _drive_for(3.0)
	check("Перегрев на машине: заглох, минус 15 % с лишним", not bus.engine_on and said[-1] == "Мотор перегрелся и заглох" and bus.engine_health() < 0.851 and bus.engine_health() > 0.8, "%.3f" % bus.engine_health())


func _idle() -> void:
	_fresh()
	bus.motor.health = 0.25
	bus._stage = 2
	var t := await _drive_for(12.0, func() -> bool: return not bus.engine_on)
	await _drive_for(0.1)
	check("Изношенный глохнет на холостых", t > 5.5 and t < 8.0 and said == ["Мотор заглох на холостых"], "%.1f с, %s" % [t, said])
	_fresh()
	bus.motor.health = 0.25
	bus._stage = 2
	bus.override_input = Vector3(0.3, 0, 0)
	await _drive_for(10.0)
	check("С газом держится", bus.engine_on)


func _starter() -> void:
	_fresh()
	bus.engine_on = false
	bus.motor.charge = 0.5
	bus.request_engine(true)
	bus.request_engine(true)
	check("Пуск берёт 4 % один раз", bus.engine_on and _near(bus.motor.charge, 0.46, 0.0001), "%.3f" % bus.motor.charge)
	bus.engine_on = false
	bus.motor.charge = 0.05
	bus.request_engine(true)
	await _drive_for(0.1)
	check("Севший: владелец отказал", not bus.engine_on and said == ["Аккумулятор сел: включите 2-ю и разгоните машину"] and bus.motor.charge == 0.05, str(said))
	# Почти мёртвый мотор крутят долго, и водитель слышит стартер всё это время
	await _fresh()
	bus.engine_on = false
	bus.motor.health = 0.05
	var starter: AudioStreamPlayer3D = bus.get_node("EngineSound")._player(&"starter")
	await _ticks(150)
	for early: bool in [true, false]:
		me._hold.press(&"hands", me._actions, me._spot())
		await _ticks(180)
		check("1,5 с: крутит, но ещё не завёлся", starter.playing and not bus.engine_on)
		if early:
			me._hold.release(&"hands", me._actions)
			await _ticks(72)
			check("Отпустил рано: стартер замолчал", not starter.playing and not bus.engine_on)
	await _ticks(130)
	check("Додержал: завёлся", bus.engine_on, "%.1f с" % bus.motor.start_time())
	# Аккумулятор сел совсем: стартер не крутит, а с хода на 2-й заводится и сам заряжает
	await _fresh(2)
	bus.engine_on = false
	bus.motor.charge = 0.0
	check("Сел: на месте с хода не завести", bus.driver_actions()[0].id == &"roll" and bus.driver_actions()[0].blocked != "")
	bus.linear_velocity = -bus.frame().basis.z * 10.0 / 3.6
	for i in 4:
		bus.omega[i] = 10.0 / 3.6 / bus.wheel_radius
	await _ticks(10)
	check("На 10 км/ч можно", bus.driver_actions()[0].blocked == "", bus.driver_actions()[0].blocked)
	bus.request_engine(true)
	await _ticks(2)
	check("Завёлся с хода без траты заряда", bus.engine_on and bus.motor.charge >= 0.0 and bus.motor.charge < 0.01)
	await _ticks(240)
	check("И не глохнет: заряжает генератор", bus.engine_on and bus.motor.charge > 0.0, "%.4f, %.0f об/мин" % [bus.motor.charge, bus.engine_rpm])


## Самые длинные строки приборов.
func _widest() -> void:
	_fresh()
	bus.low_range = true
	bus.diff_lock = true
	bus.four_wheel_drive = true
	bus.motor.temp = 129.0
	bus.motor.fuel = 5.0
	bus.motor.radiator = 0.0
	bus.motor.water = 5.0
	bus.motor.charge = 0.19
	bus.motor.oil = 0.0
	bus.motor.over_rev = 20.0
	bus.engine_rpm = 4400.0
	bus.net_tires = 0x02020202
	var label := _hud().prompt_label as Label
	var wide := 0.0
	var worst := ""
	for belt: bool in [true, false]:
		for health: float in [0.5, 0.2, 0.0]:
			for on: bool in [true, false]:
				bus.net_parts = Bukhanka.ALL_PARTS if belt else Bukhanka.ALL_PARTS & ~(1 << P.BELT)
				bus.motor.health = health
				bus.engine_on = on
				for it: Array in [[100.0 / 3.6, 4, 56.0], [0.0, 0, 5.0]]:
					bus.speed = it[0]
					bus.gear = it[1]
					bus.motor.fuel = it[2]
					for line: String in bus.dash_text().split("\n"):
						var w := label.get_theme_font(&"font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x
						if w > wide:
							wide = w
							worst = line
				if belt and on and health == 0.5:
					print("     ", bus.dash_text().split("\n")[1])
	check("Приборы со всеми бедами уже 1260", wide < 1260.0, "%.0f px: %s" % [wide, worst])
	bus.low_range = false
	bus.diff_lock = false
	bus.four_wheel_drive = false
	bus.net_tires = 0
	bus.speed = 0.0
	bus.gear = 0


## Дальше стою снаружи, машина заглушена.
func _parked() -> void:
	_fresh()
	bus.engine_on = false
	bus.override_input = Vector3(0, 0, 1)
	bus.net_doors = 1 << Bukhanka.HOOD
	if me.net_seat >= 0:
		me.stand_up()
	await _ticks(300)  # подвеска успокоилась


func _scald() -> void:
	await _parked()
	var can: Canister = _cans().filter(func(c: Canister) -> bool: return c.net_fluid == WATER)[0]
	await _beside(Vector3(0.0, 0.0, 3.0))
	_take(can)
	for it: Array in [[90.0, 1.0], [115.0, 0.9]]:
		bus.motor.temp = it[0]
		bus.motor.water = 10.0
		me.pour_held(bus, P.RADIATOR)
		await _ticks(2)
		check("Долил при %.0f °C: ресурс %.1f" % it, bus.motor.water > 12.9 and _near(bus.motor.health, it[1], 0.0001), "%.3f" % bus.motor.health)
	bus.motor.water = 10.0
	bus.net_parts &= ~(1 << P.ENGINE | 1 << P.BELT)
	me.pour_held(bus, P.RADIATOR)
	check("Двигателя нет: портить нечего", _near(bus.motor.health, 0.9, 0.0001))
	can.drop(me)


func _mend() -> void:
	await _parked()
	var id := me.player_id()
	await _beside(Vector3(2.0, 0.0, 1.0))
	bus.motor.health = 0.2
	bus.request_mend(id)
	check("Горячий владелец не чинит", bus.motor.health == 0.2)
	bus.motor.temp = 40.0
	bus.net_doors = 0
	bus.request_mend(id)
	check("Под закрытым кожухом тоже", bus.motor.health == 0.2)
	bus.net_doors = 1 << Bukhanka.HOOD
	bus.request_mend(id)
	check("Подлатал до половины", bus.motor.health == 0.5)
	for h: float in [0.0, 0.7]:
		bus.motor.health = h
		bus.request_mend(id)
		check("Ресурс %.1f не меняется" % h, bus.motor.health == h)
	bus.motor.health = 0.2
	await _beside(Vector3(9.0, 0.0, 0.0))
	bus.request_mend(id)
	check("Издалека не чинит", bus.motor.health == 0.2)


func _parts() -> void:
	await _parked()
	var id := me.player_id()
	for it: Array in [[P.BELT, 0.4, 102, "изношенный ремень"], [P.BATTERY, 0.07, 18, "севший аккумулятор"], [P.ENGINE, 0.55, 141 | 0xFF00, "изношенный двигатель"], [P.ENGINE, 0.0, 0xFF00, "заклинивший двигатель"]]:
		var part: int = it[0]
		await _beside(Vector3(2.0, 0.0, 1.0))
		bus.net_doors = bus.net_doors & ~1 | int(part == P.BATTERY)  # он за сиденьем водителя: снаружи достают через открытую дверь
		bus.motor = S.new()
		bus.motor.temp = 128.0
		bus.motor.overheated = true
		var field: String = {P.BELT: "belt", P.BATTERY: "charge", P.ENGINE: "health"}[part]
		bus.motor.set(field, it[1])
		bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.BELT) if part == P.ENGINE else Bukhanka.ALL_PARTS
		if part == P.ENGINE:
			bus.request_detach(part, id)
			await _ticks(2)
			check("Раскалённый двигатель не снять", bus.has_part(part) and me.net_held == null and bus.work_blocked(part) == "Мотор горячий, дайте остыть")
			bus.motor.temp = 99.0
		bus.request_detach(part, id)
		await _ticks(2)
		var item := me.net_held as CarPart
		check("Снял: %s" % it[3], item != null and item.net_state == it[2] and item.display_name == it[3], "%d, %s" % [item.net_state, item.display_name] if item else "пусто")
		if item == null:
			continue
		if part == P.ENGINE:
			check("Вентилятор у снятого один", item.find_children("Fan*", "MeshInstance3D", true, false).size() == 1)
		bus.motor.set(field, 1.0)
		me.install_held(bus, part)
		await _ticks(2)
		check("Поставил: такой же", bus.has_part(part) and me.net_held == null and _near(bus.motor.get(field), it[1], 0.005), "%.3f" % bus.motor.get(field))
		check("Холодный — только двигатель", (bus.motor.temp < 21.0 and not bus.motor.overheated) == (part == P.ENGINE), "%.0f °C" % bus.motor.temp)
	bus.net_parts = Bukhanka.ALL_PARTS


## Вид мокрых колёс. Сколько на них воды, считает узел Water: здесь он стоит, числа задаём сами.
func _wet_wheels() -> void:
	var water := bus.get_node(^"Water")
	water.process_mode = Node.PROCESS_MODE_DISABLED
	water.wet.fill(0.0)
	var tire := func(i: int) -> ShaderMaterial:
		return bus.wheels[i].get_surface_override_material(TireLook._tire_surface(bus.wheels[i].mesh)) as ShaderMaterial
	var shown := func() -> Array:
		return range(4).map(func(i: int) -> float: return snappedf(tire.call(i).get_shader_parameter(&"wet"), 0.01) if tire.call(i) else -1.0)
	await _ticks(2)
	check("Сухие колёса рисует обычный материал модели", shown.call() == [-1.0, -1.0, -1.0, -1.0], str(shown.call()))
	water.wet[1] = 0.8
	await _ticks(2)
	check("Мокнет только то колесо, что было в луже", shown.call() == [-1.0, 0.8, -1.0, -1.0], str(shown.call()))
	water.wet[3] = 0.3
	await _ticks(2)
	check("У каждого колеса свой материал", shown.call() == [-1.0, 0.8, -1.0, 0.3] and tire.call(1) != tire.call(3), str(shown.call()))
	var layer: ShaderMaterial = bus.mud_effects.wheel_layer(1)
	check("Грязь на мокром колесе сырая", is_equal_approx(layer.get_shader_parameter(&"wet"), 0.8))
	bus.net_tires = Bukhanka.Tire.FLAT << 8
	await _ticks(2)
	check("Спущенная шина мокрая", shown.call()[1] == 0.8, str(shown.call()))
	water.wet.fill(0.0)
	await _ticks(2)
	check("Высохли: спущенная сухая, на целых ничего", shown.call() == [-1.0, 0.0, -1.0, -1.0], str(shown.call()))
	bus.net_tires = 0
	water.wet[1] = 0.8
	await _ticks(2)
	check("Новая шина на том же колесе мокрая", shown.call()[1] == 0.8, str(shown.call()))
	bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.WHEEL_FR)
	water.process_mode = Node.PROCESS_MODE_INHERIT  # снятое сушит сам узел
	await _ticks(2)
	check("Снятое колесо воды не держит", shown.call()[1] == -1.0 and layer.get_shader_parameter(&"wet") == 0.0, str(shown.call()))
	bus.net_parts = Bukhanka.ALL_PARTS
	await _ticks(2)
	check("Поставили другое: сухое", shown.call() == [-1.0, -1.0, -1.0, -1.0], str(shown.call()))


func _net() -> void:
	bus.motor = S.new()
	bus.motor.health = 0.42
	bus.motor.belt = 0.7
	bus.motor.charge = 0.33
	bus.engine_on = true
	bus.gear = 0
	bus.engine_rpm = 4400.0
	bus._publish()
	bus.motor = S.new()
	bus.engine_rpm = 800.0
	for i in roundi(15.0 / DT):
		bus._receive(DT)
	check("Чужая копия видит обороты на нейтрали и слышит свист", _near(bus.engine_rpm, 4400.0, 1.0) and _near(bus.belt_slip(), 0.5, 0.05), "%.0f об/мин, свист %.2f" % [bus.engine_rpm, bus.belt_slip()])
	check("И износ", _near(bus.engine_health(), 0.42, 0.005) and _near(bus.motor.belt, 0.7, 0.005) and _near(bus.motor.charge, 0.33, 0.005))
	bus.motor = S.new()
	bus.engine_rpm = 800.0
	bus._stage = 0
	bus.motor.idle_time = 5.9
	bus._take_over()
	check("Новый владелец продолжает с тех же чисел", _near(bus.motor.health, 0.42, 0.005) and _near(bus.motor.belt, 0.7, 0.005) and _near(bus.motor.charge, 0.33, 0.005) and bus.engine_rpm == 4400.0 and bus._stage == 1)
	check("Счёт холостых у нового владельца с нуля", bus.motor.idle_time == 0.0)
