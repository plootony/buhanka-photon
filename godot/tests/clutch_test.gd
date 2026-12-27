extends "res://tests/wear_test.gd"
## Сцепление: нагрев и износ диска, пробуксовка, езда со сгоревшим и без диска, замена, склад, сеть.
##   godot --headless --fixed-fps 120 --path godot tests/clutch_test.tscn

var hills := {} ## Уклон, градусы -> дорога


func _run() -> void:
	await _ticks(2)
	_calc()
	await _start_game()
	if bus and me:
		for deg: float in [0.0, 5.0, 8.0, 15.0]:
			_road(deg)
		me.request_seat(bus, 0)
		await _ticks(5)
		await _launches()
		await _shifts()
		await _fourth()
		await _burn()
		await _stuck()
		await _hold_by_gas()
		await _worn()
		await _burnt()
		await _missing()
		_texts_fit()
		_net_clutch()
		await _change()
		await _aim()
		await _store()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


# ---------------------------------------------------------------- Расчёт

func _rub(s: EngineState, power: float, seconds: float) -> void:
	for i in roundi(seconds / DT):
		s.heat_clutch(DT, power)


func _calc() -> void:
	var s := S.new()
	check("Новый диск холодный и держит полностью", s.clutch == 1.0 and s.clutch_heat == 0.0 and s.clutch_grip() == 1.0)
	_rub(s, S.CLUTCH_ENERGY / S.CLUTCH_COOLING * 0.49, 600.0)
	check("Десять минут чуть ниже порога: износа нет", s.clutch == 1.0 and _near(s.clutch_heat, 0.49) and s.clutch_grip() == 1.0, "нагрев %.2f" % s.clutch_heat)
	s.clutch_heat = 1.0
	_rub(s, 0.0, 35.0)
	check("Раскалённый остывает за 30–40 с", s.clutch_heat < 0.06, "%.3f" % s.clutch_heat)
	var lost := []
	for power: float in [7000.0, 9000.0, 20000.0]:
		s = S.new()
		_rub(s, power, 60.0)
		s.clutch = 1.0
		_rub(s, power, 10.0)
		lost.append(1.0 - s.clutch)
	check("Чем горячее, тем быстрее сгорает", lost[0] > 0.0 and lost[1] > lost[0] * 1.5 and lost[2] > lost[1] * 1.2 and _near(lost[2], 10.0 / S.CLUTCH_BURN), str(lost))
	_rub(s, 60000.0, 60.0)
	check("Ниже нуля не уходит", s.clutch == 0.0 and s.clutch_heat == 1.0)
	var grip := func(share: float, heat: float) -> float:
		s.clutch = share
		s.clutch_heat = heat
		return s.clutch_grip()
	check("Горячий держит хуже, холодный — снова как раньше", grip.call(1.0, 1.0) < 0.7 and grip.call(1.0, 0.0) == 1.0)
	check("Сгоревший держит немного, раскалённый сгоревший — почти ничего", _near(grip.call(0.0, 0.0), 0.08) and grip.call(0.0, 1.0) < 0.01)
	var last := 0.0
	var grows := true
	for i in 101:
		grows = grows and grip.call(i / 100.0, 0.0) > last
		last = grip.call(i / 100.0, 0.0)
	check("Чем целее, тем крепче", grows)


# ---------------------------------------------------------------- На машине

func _road(deg: float) -> void:
	var strip := Strip.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	(col.shape as BoxShape3D).size = Vector3(60, 1, 6000)
	strip.add_child(col)
	strip.rotation.x = deg_to_rad(deg)
	strip.position = FAR + Vector3(100.0 * hills.size(), 0, 0) + strip.basis * Vector3.DOWN * 0.5
	add_child(strip)
	hills[deg] = strip


## Новая машина на дороге с уклоном deg носом вверх, передача включена, мотор работает.
func _on_road(deg: float, gear: int, loaded := false) -> void:
	_fresh(gear)
	bus.cargo = 800.0 if loaded else 0.0
	var road: Node3D = hills[deg]
	bus.override_input = Vector3(0, 0, 1)
	bus.handbrake = 1.0
	bus.place(Transform3D(road.basis, road.position + road.basis * Vector3(0, 0.95, 2900 if deg == 0.0 else 0)))
	await _ticks(150)
	bus.motor.clutch_heat = 0.0
	said.clear()


## Полсекунды до касания педали уже прошли: трогаемся и seconds секунд держим газ. Возвращает наибольший нагрев.
func _go(gas: float, seconds: float, done := func() -> bool: return false) -> float:
	var top := [0.0]
	bus.override_input = Vector3(gas, 0, 0)
	await _drive_for(seconds, func() -> bool:
		top[0] = maxf(top[0], bus.clutch_heat())
		return done.call())
	return top[0]


func _launches() -> void:
	for it: Array in [[0.0, 1, 1.0, false], [0.0, 1, 1.0, true], [0.0, 2, 0.8, false], [0.0, 2, 1.0, true], [5.0, 2, 1.0, true],
			[8.0, 1, 1.0, true], [8.0, 2, 1.0, false], [0.0, 3, 0.8, false], [0.0, -1, 1.0, true]]:
		await _on_road(it[0], it[1], it[3])
		var top := await _go(it[2], 8.0)
		check("Трогание: %d-я, газ %.1f, подъём %.0f°%s" % [it[1], it[2], it[0], ", груз" if it[3] else ""],
				top < EngineState.CLUTCH_HOT and bus.motor.clutch == 1.0 and said.is_empty() and absf(bus.speed) > 3.0, "нагрев до %.2f, %.0f км/ч" % [top, bus.speed * 3.6])
	bus.cargo = 0.0


## Вверх до 4-й и сразу вниз до 1-й, с полным газом.
func _shifts() -> void:
	await _on_road(0.0, 1)
	var top := 0.0
	for g in 3:
		top = maxf(top, await _go(1.0, 25.0, func() -> bool: return bus.engine_rpm > 3500.0 and bus.speed > 3.0))
		bus.shift(1)
		top = maxf(top, await _go(1.0, 1.2))
	for g in 3:
		await _go(-0.4, 25.0, func() -> bool: return not bus._too_fast(bus.gear - 1))
		bus.shift(-1)
		top = maxf(top, await _go(0.0, 1.5))
	check("Все передачи вверх и вниз", top < 0.4 and bus.gear == 1 and bus.motor.clutch == 1.0, "нагрев до %.2f" % top)


func _fourth() -> void:
	await _on_road(0.0, 4)
	var t := await _drive_hot(1.0, 15.0)
	check("С 4-й и полным газом: предупреждение на 5–8-й секунде", t > 5.0 and t < 8.0, "%.1f с" % t)
	await _go(1.0, 12.0)
	await _drive_for(0.1)
	check("Сказали один раз, строка есть, диск чуть потерял", said == ["Сцепление горит: отпустите газ или включите передачу ниже"] and bus.motor.clutch < 1.0 and bus.motor.clutch > 0.7, "%s, исправность %.2f" % [said, bus.motor.clutch])
	bus.override_input = Vector3.ZERO
	var heat := bus.clutch_heat()
	var share := bus.motor.clutch
	bus.shift(-1)
	await _drive_for(30.0)
	check("Остыл, износ остался, строки нет", bus.clutch_heat() < 0.1 and bus.motor.clutch >= share - 0.02 and "сцепление" not in bus.dash_text(), "%.2f → %.2f" % [heat, bus.clutch_heat()])


## Газ до надписи «сцепление горит». Возвращает, сколько ждали.
func _drive_hot(gas: float, limit: float) -> float:
	bus.override_input = Vector3(gas, 0, 0)
	return await _drive_for(limit, func() -> bool: return "сцепление горит" in bus.dash_text())


func _burn() -> void:
	await _on_road(5.0, 4)
	var warn := await _drive_hot(1.0, 15.0)
	var burn := await _drive_for(70.0, func() -> bool: return bus.motor.clutch <= 0.0)
	await _drive_for(0.1)
	check("Упорно на 4-й в пологую горку: горит на 5–8-й секунде", warn > 4.5 and warn < 8.0, "%.1f с" % warn)
	check("и сгорает примерно ещё за 40 с", burn > 32.0 and burn < 48.0, "%.1f с" % burn)
	check("Сказали оба раза по одному", said == ["Сцепление горит: отпустите газ или включите передачу ниже", "Сцепление сгорело, дайте остыть"], str(said))
	check("Сгорел раскалённым: не держит", bus.clutch_grip < 0.04 and "сцепление сгорело, дайте остыть" in bus.dash_text(), "%.3f от нового" % bus.clutch_grip)


func _stuck() -> void:
	await _on_road(0.0, 1)
	var wall := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	(col.shape as BoxShape3D).size = Vector3(6, 3, 1)
	wall.add_child(col)
	wall.collision_layer = Net.LAYER_WORLD
	add_child(wall)
	wall.global_position = bus.to_global(Vector3(0, 0.5, 2.75))
	var t := await _drive_hot(1.0, 20.0)
	check("Упёрся в стену и газует на 1-й: горит", t > 3.0 and t < 12.0 and absf(bus.speed) < 0.5, "%.1f с" % t)
	wall.queue_free()


func _hold_by_gas() -> void:
	await _on_road(15.0, 2)
	var t := await _drive_hot(0.8, 20.0)
	check("Крутой подъём не по передаче: горит", t < 12.0 and bus.speed < 2.0, "%.1f с, %.1f км/ч" % [t, bus.speed * 3.6])
	await _on_road(15.0, 1)
	# Держит машину на месте одним газом: педаль ходит за скоростью
	bus.override_input = Vector3(0.3, 0, 0)
	var drift := [0.0, 0.3]
	var held := await _drive_for(30.0, func() -> bool:
		drift[0] = maxf(drift[0], absf(bus.speed))
		drift[1] = clampf(drift[1] - bus.speed * 0.02, 0.1, 1.0)
		bus.override_input = Vector3(clampf(drift[1] - bus.speed * 0.8, 0.0, 1.0), 0, 0)
		return "сцепление горит" in bus.dash_text())
	check("Держит газом на 15°: горит", held < 30.0 and drift[0] < 1.0, "%.1f с, скорость до %.2f м/с" % [held, drift[0]])


## Катится на передаче gear со скоростью kmh, диск изношен до share. seconds с полным газом.
func _pull(gear: int, kmh: float, share: float, seconds: float) -> float:
	await _on_road(0.0, gear)
	bus.motor.clutch = share
	bus.linear_velocity = -bus.frame().basis.z * kmh / 3.6
	for i in 4:
		bus.omega[i] = kmh / 3.6 / bus.wheel_radius
	bus.engine_rpm = kmh / 3.6 / bus.wheel_radius * bus.total_ratio(gear) * bus.RAD_TO_RPM
	bus.override_input = Vector3(1, 0, 0)
	bus.handbrake = 0.0
	await _drive_for(seconds)
	return bus.speed * 3.6


func _worn() -> void:
	var got := {}
	for share: float in [1.0, 0.5, 0.25]:
		var v := await _pull(4, 50.0, share, 8.0)
		got[share] = [v, bus.clutch_slip(), "сцепление буксует" in bus.dash_text() or "сцепление горит" in bus.dash_text()]
	check("Половина исправности: тяга почти та же", absf(got[1.0][0] - got[0.5][0]) < 1.0 and absf(got[0.5][1]) < 50.0 and not got[0.5][2], str(got[0.5]))
	check("Четверть: на 4-й обороты растут, машина нет", got[0.25][0] < got[1.0][0] - 3.0 and got[0.25][1] > 800.0 and got[0.25][2], "новый %s, изношенный %s" % [got[1.0], got[0.25]])
	await _pull(4, 50.0, 0.3, 1.5)
	check("Строка «сцепление буксует»", "сцепление буксует" in bus.dash_text(), "%.0f об/мин сверх" % bus.clutch_slip())
	var time := {}
	for share: float in [1.0, 0.5]:
		await _on_road(0.0, 1)
		bus.motor.clutch = share
		bus.override_input = Vector3(1, 0, 0)
		time[share] = await _drive_for(20.0, func() -> bool: return bus.speed * 3.6 > 25.0)
	check("До 25 км/ч на 1-й: новый и полуизношенный", absf(time[0.5] / time[1.0] - 1.0) < 0.1, str(time))


func _burnt() -> void:
	await _on_road(0.0, 1)
	bus.motor.clutch = 0.0
	await _drive_for(0.1)
	var top := await _go(0.4, 40.0)
	check("Сгоревший и остывший: по ровному ползёт", bus.speed * 3.6 > 5.0, "%.1f км/ч, нагрев до %.2f" % [bus.speed * 3.6, top])
	await _on_road(8.0, 1)
	bus.motor.clutch = 0.0
	await _go(1.0, 5.0)
	check("В горку нет", bus.speed < 0.1, "%.1f км/ч" % (bus.speed * 3.6))
	await _on_road(0.0, 1)
	bus.motor.clutch = 0.0
	bus.motor.clutch_heat = 1.0
	await _go(0.4, 3.0)
	check("Раскалённый не держит", bus.speed < 0.2, "%.2f м/с" % bus.speed)


func _missing() -> void:
	await _on_road(0.0, 1)
	bus.net_parts &= ~(1 << P.CLUTCH)
	await _ticks(2)
	bus.override_input = Vector3(1, 0, 0)
	await _drive_for(4.0)
	check("Без диска мотор крутится, машина стоит", bus.engine_on and bus.engine_rpm > 3000.0 and absf(bus.speed) < 0.05, "%.0f об/мин, %.2f м/с" % [bus.engine_rpm, bus.speed])
	check("Строка «нет сцепления», нагрева нет", "нет сцепления" in bus.dash_text() and bus.clutch_heat() == 0.0)
	bus.override_input = Vector3.ZERO
	bus.engine_on = false
	bus.motor.charge = 0.0
	bus.shift(1)
	bus.linear_velocity = -bus.frame().basis.z * 15.0 / 3.6
	for i in 4:
		bus.omega[i] = 15.0 / 3.6 / bus.wheel_radius
	await _ticks(10)
	said.clear()
	bus.request_engine(true)
	await _drive_for(0.1)
	check("С хода не заводится", not bus.engine_on and said == ["Нет сцепления: с хода не завести"], str(said))
	bus.net_parts |= 1 << P.CLUTCH
	await _ticks(2)
	bus.request_engine(true)
	check("С диском на той же скорости заводится", bus.engine_on)


## Строки о сцеплении вместе с другими бедами влезают в экран.
func _texts_fit() -> void:
	_fresh(4)
	bus.motor.temp = 129.0
	bus.motor.fuel = 5.0
	bus.motor.radiator = 0.0
	bus.motor.water = 5.0
	bus.motor.charge = 0.19
	bus.motor.over_rev = 20.0
	bus.motor.health = 0.2
	bus.engine_rpm = 4400.0
	bus.motor.oil = 0.0
	bus.motor.clutch = 0.0
	bus._clutch_hot = true
	var label := _hud().prompt_label as Label
	var wide := 0.0
	for line: String in bus.dash_text().split("\n"):
		wide = maxf(wide, label.get_theme_font(&"font").get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x)
	check("Приборы со всеми бедами уже 1260", wide < 1260.0, "%.0f px: %s" % [wide, bus.dash_text().split("\n")[1]])


## Чужая копия и смена владельца: те же числа, а сообщения второй раз не приходят.
func _net_clutch() -> void:
	_fresh(4)
	bus.motor.clutch = 0.42
	bus.motor.clutch_heat = 0.8
	bus.engine_rpm = 3500.0
	bus._publish()
	bus.motor = S.new()
	bus._clutch_hot = false
	bus._receive(DT)
	check("Чужая копия видит износ и нагрев", _near(bus.motor.clutch, 0.42, 0.005) and _near(bus.clutch_heat(), 0.8, 0.005) and "сцепление горит" in bus.dash_text(), bus.dash_text())
	bus.motor = S.new()
	bus._clutch_hot = false
	bus._take_over()
	check("Новый владелец продолжает и молчит", _near(bus.motor.clutch, 0.42, 0.005) and _near(bus.motor.clutch_heat, 0.8, 0.005) and bus._clutch_news() == "")
	bus.motor.clutch = 0.0
	check("О новом скажет он", bus._clutch_news() == "Сцепление сгорело, дайте остыть" and bus._clutch_news() == "")
	bus.motor.clutch_heat = 0.29
	check("Остыл и снова раскалился: скажет снова", bus._clutch_news() == "" and not bus._clutch_hot)
	bus.motor.clutch_heat = 0.51
	check("  и один раз", bus._clutch_news() == "Сцепление горит: отпустите газ или включите передачу ниже" and bus._clutch_news() == "")


# ---------------------------------------------------------------- Замена

func _change() -> void:
	await _parked()
	bus.cargo = 0.0
	var id := me.player_id()
	check("Снимать и ставить 4 с", Bukhanka.work_time(P.CLUTCH) == 4.0)
	await _beside(Vector3(2.0, 0.0, 1.0))
	bus.motor.clutch = 0.4
	bus.request_detach(P.CLUTCH, id)
	await _drive_for(0.1)
	check("Мотор мешает", bus.has_part(P.CLUTCH) and me.net_held == null and said.has("Сначала снимите двигатель"), str(said))
	bus.net_parts &= ~(1 << P.ENGINE | 1 << P.BELT)
	bus.net_doors = 0
	check("Под закрытым кожухом не достать", bus.work_blocked(P.CLUTCH) == "Сначала откройте кожух")
	bus.net_doors = 1 << Bukhanka.HOOD
	for it: Array in [[0.4, 102, "изношенный диск сцепления", "Сцепление 40 %"], [0.0, 0, "сгоревший диск сцепления", "Сцепление 0 %"], [1.0, 255, "диск сцепления", "Сцепление 100 %"]]:
		await _beside(Vector3(2.0, 0.0, 1.0))
		bus.motor.clutch = it[0]
		bus.motor.clutch_heat = 0.9
		var weight := bus.mass
		bus.request_detach(P.CLUTCH, id)
		await _ticks(2)
		var item := me.net_held as CarPart
		check("Снял: %s" % it[2], item != null and item.net_state == it[1] and item.display_name == it[2] and item.mass == 5.0 and not bus.has_part(P.CLUTCH)
				and absf(weight - 5.0 - bus.mass) < 0.01 and Bukhanka.wear_text(P.CLUTCH, it[0]) == it[3], "%d, %s" % [item.net_state, item.display_name] if item else "пусто")
		if item == null:
			continue
		bus.net_parts |= 1 << P.ENGINE
		me.install_held(bus, P.CLUTCH)
		await _drive_for(0.1)
		check("При моторе не поставить", me.net_held == item and not bus.has_part(P.CLUTCH) and _hud().toast_label.text == "Сначала снимите двигатель")
		bus.net_parts &= ~(1 << P.ENGINE)
		bus.motor.clutch = 0.7
		me.install_held(bus, P.CLUTCH)
		await _ticks(2)
		check("Поставил: такой же и холодный", bus.has_part(P.CLUTCH) and me.net_held == null and _near(bus.motor.clutch, it[0], 0.005) and bus.clutch_heat() == 0.0, "%.3f" % bus.motor.clutch)
	bus.net_parts &= ~(1 << P.CLUTCH)
	check("Двигатель ставится и без диска", bus.work_blocked(P.ENGINE) == "")
	bus.net_parts = Bukhanka.ALL_PARTS


## Луч из камеры в точку at попадает в зону use, и до неё можно дотянуться.
func _sees(title: String, use: Interactable, at: Vector3) -> void:
	var from: Vector3 = me.camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, at, Net.LAYER_INTERACT)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := bus.get_world_3d().direct_space_state.intersect_ray(query)
	check(title, hit.get("collider") == use and from.distance_to(hit.position) < 2.0,
			"%s, %.2f м" % [hit.collider.name, from.distance_to(hit.position)] if hit else "пусто")


## Настоящим взглядом сверху в моторный отсек: с места водителя и пассажира.
func _aim() -> void:
	await _parked()
	bus.net_doors = 1 << Bukhanka.HOOD
	bus.net_parts = Bukhanka.ALL_PARTS & ~(1 << P.ENGINE | 1 << P.BELT)
	var use := bus.unit_uses.get_child(Bukhanka.unit_index(P.CLUTCH)) as Interactable
	for seat in 2:
		me.request_seat(bus, seat)
		await _ticks(10)
		_sees("С места %d диск под прицелом" % seat, use, bus.part_transform(P.CLUTCH).origin)
		var middle := Vector3(0, 0.6, 1.0)
		_sees("И в середине пустого отсека", use, bus.to_global(middle))
		var texts := bus.get_actions(me, use).map(func(a: Dictionary) -> String: return a.text)
		check("Подсказка", texts == ["снять диск сцепления", "Сцепление 100 %"], str(texts))
		bus.request_detach(P.CLUTCH, me.player_id())
		await _ticks(10)
		check("Диск в руках", me.net_held is CarPart and me.net_held.net_part == P.CLUTCH and not bus.has_part(P.CLUTCH))
		_sees("Диска нет, он в руках: место в середине отсека", use, bus.to_global(middle))
		texts = bus.get_actions(me, use).map(func(a: Dictionary) -> String: return a.text)
		check("Подсказка", texts == ["поставить диск сцепления"], str(texts))
		me.install_held(bus, P.CLUTCH)
		await _ticks(10)
		bus.net_parts |= 1 << P.ENGINE
		bus.request_detach(P.ENGINE, me.player_id())
		await _ticks(10)
		check("Двигатель в руках: зона диска выключена", me.net_held is CarPart and me.net_held.net_part == P.ENGINE
				and not bus.has_part(P.ENGINE) and bus.has_part(P.CLUTCH) and use.collision_layer == 0)
		me.install_held(bus, P.ENGINE)
		await _ticks(10)
		check("Руки пусты", me.net_held == null and bus.has_part(P.ENGINE) and bus.has_part(P.CLUTCH))
		bus.net_parts &= ~(1 << P.ENGINE)
	_take(_cans()[0])
	bus.request_detach(P.CLUTCH, me.player_id())
	await _ticks(30)
	var loose := get_tree().get_nodes_in_group(&"items").filter(func(i: Node) -> bool: return i is CarPart)
	check("Снял с сиденья, руки заняты: диск на полу салона", loose.size() == 1 and loose[0].net_vehicle_id == bus.net_vid
			and absf(loose[0].net_local_pos.y - loose[0].rest_height(bus)) < 0.01 and me.net_held is Canister, str(loose[0].net_local_pos) if loose else "пусто")
	for item: Node in loose:
		get_tree().get_first_node_in_group(&"spawner").despawn(item)
	me.net_held.drop(me)
	me.stand_up()
	bus.net_parts = Bukhanka.ALL_PARTS
	await _ticks(3)
	check("За двигателем диск не нащупать", use.collision_layer == 0)


func _store() -> void:
	var main := get_tree().get_first_node_in_group(&"spawner").get_parent()
	var stand := main.get_node(^"ClutchSource") as PartSource
	var use := stand.get_node(^"Use") as Interactable
	check("Склад: взять диск сцепления", use.get_actions(me)[0].text == "взять диск сцепления" and use.get_actions(me)[0].hold == 4.0, use.get_actions(me)[0].text)
	stand.perform(me, use, &"take")
	await _ticks(2)
	var item := me.net_held as CarPart
	check("Взял новый", item != null and item.net_part == P.CLUTCH and item.net_state == 255 and item.display_name == "диск сцепления")
	check("С ним в руках — сдать", use.get_actions(me)[0].text == "сдать диск сцепления")
	stand.perform(me, use, &"return")
	await _ticks(2)
	check("Сдал", me.net_held == null and not is_instance_valid(item))
	var near := INF
	for other: Node3D in main.get_children().filter(func(n: Node) -> bool: return n != stand and (n is PartSource or n is FluidSource)):
		near = minf(near, stand.position.distance_to(other.position))
	check("Подставка ни с кем не пересекается", near > 0.45 + 0.36 + 0.2, "до соседней %.2f м" % near)
	var ground := main.get_node(^"ProvingGround") as ProvingGround
	var low := INF
	var high := -INF
	for x: float in [-0.45, 0.45]:
		for z: float in [-0.45, 0.45]:
			var h := ground.height(stand.position.x + x, stand.position.z + z)
			low = minf(low, h)
			high = maxf(high, h)
	check("Стоит на ровном", high - low < 0.02 and absf(high) < 0.02, "%.3f…%.3f м" % [low, high])
