extends "res://tests/base_test.gd"
## Лужи под колёсами: где мокро, плеск при въезде, мокрые шины, чужая копия. Картинку и сам звук тест не проверяет.
##   godot --headless --fixed-fps 120 --path godot tests/water_test.tscn


var hits: Array[int] = []
var powers: Array[float] = []


func _run() -> void:
	Land.live = true
	Mood.live = true
	Mood.wetness = 1.0
	_pools()
	var car := await _car(true)
	var water: CarWater = car.get_node(^"Water")
	water.splash.connect(func(i: int, power: float) -> void:
		hits.append(i)
		powers.append(power))
	_entry(car, water)
	_edge(car, water)
	_missing(car, water)
	_moved(car, water)
	_tires(car, water)
	await _effects(car, water)
	car.free()
	await _remote()
	Land.live = false
	Mood.live = false


## Стоит на месте и сама ничего не считает: движение задаёт тест.
func _car(mine: bool) -> Bukhanka:
	var car := _still_car(mine)
	car.get_node(^"Water").set_physics_process(false)
	for i in 6:
		await get_tree().process_frame
	return car


## Колёса правого борта идут по u = 2,5, левого — по 1,0.
func _put(car: Bukhanka, s: float, speed: float) -> void:
	var t := Land.road_at(s) * Transform3D(Basis(), Vector3(1.77, car.wheel_radius - 0.377, 0))
	car.global_transform = t * Bukhanka.FRAME.affine_inverse()
	car.speed = speed
	for i in 4:
		car.on_ground[i] = 1
		car.travel[i] = 0.0
		car.omega[i] = speed / car.wheel_radius


## Проехать от s до s со скоростью speed, шагами физики.. До 1152: дальше у левой колеи вторая лужа
func _ride(car: Bukhanka, water: CarWater, from: float, to: float, speed: float) -> void:
	hits.clear()
	powers.clear()
	_stand(car, water, from, speed, 1.0)
	var s := from
	while s < to:
		_put(car, s, speed)
		water._physics_process(DT)
		s += speed * DT


func _stand(car: Bukhanka, water: CarWater, s: float, speed: float, time: float) -> void:
	_put(car, s, speed)
	for i in roundi(time / DT):
		water._physics_process(DT)


func _on(s: float, u: float) -> float:
	return Pools.depth(Land.road_at(s) * Vector3(u, 0, 0))


func _pools() -> void:
	check("Лужа в правой колее у озера", _on(1156.0, 2.5) == 1.0 and _on(1156.0, 1.0) == 1.0)
	check("Рядом сухо", _on(1140.0, 2.5) == 0.0 and _on(480.0, 2.5) == 0.0)
	check("Гребень оси сухой", _on(520.0, 0.0) == 0.0)
	var ditch := 0
	var field := 0.0
	for i in 400:
		var s := 100.0 + i * 5.0
		for u: float in [-8.0, 8.0, 30.0]:
			var p := Land.road_at(s) * Vector3(u, 0, 0)
			p.y = Land.height(p.x, p.z)
			if u == 30.0:
				field = maxf(field, Pools.depth(p) if p.y > 0.1 else 0.0)
			else:
				ditch += int(Pools.depth(p) > 0.5)
	check("В кювете лужи есть, но не везде", ditch > 20 and ditch < 500, "%d из 800" % ditch)
	check("Вдали от дороги сухо", field == 0.0)
	check("Над лужей сухо", Pools.depth(Land.road_at(1156.0) * Vector3(2.5, 1.0, 0)) == 0.0)
	Mood.wetness = 0.0
	check("Без сырости луж нет", _on(1156.0, 2.5) == 0.0)
	Mood.wetness = 1.0
	Land.live = false
	check("На полигоне луж нет", _on(1156.0, 2.5) == 0.0)
	Land.live = true
	var at: Array[Vector3] = []
	for i in 4000:
		at.append(Land.road_at(500.0 + i * 0.3) * Vector3([1.0, 2.5, 7.0, 8.0][i % 4], 0, 0))
	var from := Time.get_ticks_usec()
	for p in at:
		Pools.depth(p)
	var spent := (Time.get_ticks_usec() - from) / 1000.0
	check("Четыре колеса дешевле 0,05 мс (с запасом на загруженный ПК — 0,2)", spent < 200.0, "%.3f мс" % (spent / 1000.0))


func _entry(car: Bukhanka, water: CarWater) -> void:
	_ride(car, water, 1140.0, 1152.0, 10.0)
	var all := hits.duplicate()
	all.sort()
	check("Въезд: по одному плеску на колесо", all == [0, 1, 2, 3], str(hits))
	check("Передние раньше задних", hits.size() == 4 and maxi(hits[0], hits[1]) < 2)
	var slow := powers[0] if powers else 0.0
	hits.clear()
	_stand(car, water, 1156.0, 0.0, 3.0)
	check("Стоя в луже — ни одного", hits.is_empty() and water.pool[1] == 1.0)
	_ride(car, water, 1140.0, 1152.0, 18.0)
	check("Быстрее — сильнее", hits.size() == 4 and powers[0] > slow + 0.2, "%.2f и %.2f" % [slow, powers[0] if powers else 0.0])
	_ride(car, water, 1145.0, 1152.0, 0.7)
	check("Медленнее 3 км/ч плеска почти нет", powers.all(func(p: float) -> bool: return p < 0.02), str(powers))


## Колесо дрожит на краю и подпрыгивает.
func _edge(car: Bukhanka, water: CarWater) -> void:
	_ride(car, water, 1140.0, 1152.0, 10.0)
	hits.clear()
	for k in 240:
		_put(car, 1156.0, 10.0)
		if k % 12 < 6:
			car.on_ground.fill(0)
		water._physics_process(DT)
	check("Подпрыгивает в луже — без трещотки", hits.is_empty(), str(hits))


func _missing(car: Bukhanka, water: CarWater) -> void:
	hits.clear()
	_stand(car, water, 1140.0, 10.0, 1.0)
	for k in 160:
		_put(car, 1140.0 + k * 0.1, 12.0)
		car.on_ground.fill(0)
		water._physics_process(DT)
	check("В воздухе плеска нет", hits.is_empty() and water.pool == PackedFloat32Array([0, 0, 0, 0]))
	var parts := car.net_parts
	car.net_parts &= ~(1 << Bukhanka.Part.WHEEL_FR)
	_ride(car, water, 1140.0, 1152.0, 10.0)
	check("Без колеса нет ни плеска, ни сырости", hits.size() == 3 and not 1 in hits and water.pool[1] == 0.0 and water.wet[1] == 0.0, str(hits))
	car.net_parts = parts


func _moved(car: Bukhanka, water: CarWater) -> void:
	_stand(car, water, 1140.0, 15.0, 1.0)
	hits.clear()
	_stand(car, water, 1156.0, 15.0, 1.0)
	check("Машину перенесли в лужу — тихо", hits.is_empty(), str(hits))


func _tires(car: Bukhanka, water: CarWater) -> void:
	water.wet.fill(0.0)
	_stand(car, water, 1140.0, 0.0, DT)
	check("На мокрой дороге шина чуть сырая", is_equal_approx(water.wet[0], CarWater.DAMP))
	var turn := TAU * car.wheel_radius / 5.0 # один оборот на 5 м/с, с
	_stand(car, water, 1156.0, 5.0, turn)
	check("Оборот в луже — мокрая вся", water.wet[0] > 0.95, "%.2f" % water.wet[0])
	Mood.wetness = 0.0
	_stand(car, water, 1140.0, 10.0, 20.0)
	check("20 с езды — высохла наполовину", absf(water.wet[0] - 0.5) < 0.05, "%.2f" % water.wet[0])
	_stand(car, water, 1140.0, 0.0, 30.0)
	check("Стоя сохнет втрое медленнее", absf(water.wet[0] - 0.25) < 0.05, "%.2f" % water.wet[0])
	Mood.wetness = 1.0


func _effects(car: Bukhanka, water: CarWater) -> void:
	var fans: Array[GPUParticles3D] = car.get_node(^"Spray")._fans
	_ride(car, water, 1140.0, 1152.0, 10.0)
	_stand(car, water, 1156.0, 10.0, DT)
	for i in 3:
		await get_tree().process_frame
	check("В луже летят брызги и слышно воду", fans.all(func(p: GPUParticles3D) -> bool: return p.emitting) \
			and water._rolls.all(func(p: AudioStreamPlayer3D) -> bool: return p.playing) and water._hits.all(func(p: AudioStreamPlayer3D) -> bool: return p.stream != null))
	_stand(car, water, 1140.0, 10.0, 0.5)
	for i in 60:
		await get_tree().process_frame
	check("Выехали — кончились", not fans.any(func(p: GPUParticles3D) -> bool: return p.emitting) \
			and not water._rolls.any(func(p: AudioStreamPlayer3D) -> bool: return p.playing))


## Чужая копия берёт ход подвески и обороты из сети, скорость — из своего движения.
func _remote() -> void:
	var from := await _car(true)
	var far := await _car(false)
	var water: CarWater = far.get_node(^"Water")
	water.splash.connect(func(i: int, _power: float) -> void: hits.append(i))
	hits.clear()
	var s := 1130.0
	while s < 1152.0:
		_put(from, s, 10.0)
		from._publish()
		far.net_travel = from.net_travel
		far.net_omega = from.net_omega
		far.global_transform = from.global_transform
		far.linear_velocity = -far.frame().basis.z * 10.0
		far._receive(DT)
		water._physics_process(DT)
		s += 10.0 * DT
	var all := hits.duplicate()
	all.sort()
	check("Чужая копия: те же четыре плеска", all == [0, 1, 2, 3], "%s, скорость %.1f" % [hits, far.speed])
	check("и мокрые шины", water.wet[3] > 0.9, "%.2f" % water.wet[3])
	from.free()
	far.free()
