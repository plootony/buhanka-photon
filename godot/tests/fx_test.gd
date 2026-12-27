extends Node3D
## Звуки мотора, пар и дым: сила эффектов на порогах, что играет и дымит в каждом состоянии, чужая копия, клавиша звука.
## Картинку и сам звук тест не проверяет.
##   godot --headless --fixed-fps 120 --path godot tests/fx_test.tscn

const Sound := preload("res://vehicle/engine_sound.gd")
const Smoke := preload("res://vehicle/engine_smoke.gd")
const LocalSync := preload("res://game/local_sync.gd")
const P := Bukhanka.Part


## Машина, у которой ресурс, свист и стартер задаёт тест.
class Worn extends Bukhanka:
	var fake_health := 1.0
	var fake_slip := 0.0
	var fake_refusal := ""

	func engine_health() -> float:
		return fake_health

	func belt_slip() -> float:
		return fake_slip

	func starter_refusal() -> String:
		return fake_refusal


## Владение по желанию теста.
class Owner extends LocalSync:
	var mine := true

	func has_authority() -> bool:
		return mine


var failed := 0
var bus: Worn
var camera := Camera3D.new()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_powers()
	_files()
	add_child(camera)
	camera.current = true
	camera.position = Vector3(6, 2, 0)
	bus = await _car(true)
	await _starting()
	await _running()
	await _boiling()
	await _smoking()
	await _cabin()
	await _click()
	await _mud_spray()
	await _mud_layer()
	bus.free()
	await _remote()
	await _key()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 120.0):
		await get_tree().process_frame


## Дождаться конца коротких звуков. Они идут по настоящему времени, а тест без окна — быстрее него.
func _quiet(car := bus) -> void:
	while [&"starter", &"stall", &"click"].any(func(id: StringName) -> bool: return _sound(id, car).playing):
		await get_tree().process_frame


## Стоит на месте и сама ничего не считает: состояние задаёт тест.
func _car(mine: bool) -> Worn:
	var car := (load("res://vehicle/bukhanka.tscn") as PackedScene).instantiate()
	car.set_script(Worn)
	var old := car.get_node(^"FusionSharedReplicator")
	car.remove_child(old)
	old.free()
	var sync := Owner.new()
	sync.mine = mine
	sync.name = "FusionSharedReplicator"
	car.add_child(sync)
	add_child(car)
	car.set_physics_process(false)
	(car as Bukhanka).freeze = true
	await _wait(0.05)
	return car


func _sound(id: StringName, car := bus) -> AudioStreamPlayer3D:
	return car.get_node(^"EngineSound").get_node(NodePath(id))


## Что сейчас играет, по порядку VOLUME.
func _playing(car := bus) -> Array:
	return Sound.VOLUME.keys().filter(func(id: StringName) -> bool: return _sound(id, car).playing)


func _hears(want: Array, title: String, car := bus) -> void:
	var got := _playing(car)
	check(title, got == want, str(got))


func _smoke(id: String, car := bus) -> GPUParticles3D:
	return car.get_node(^"EngineSmoke").get("_" + id)


func _shows(want: Array, title: String, car := bus) -> void:
	var got := ["front", "cover", "under", "puff", "pipe"].filter(func(id: String) -> bool: return _smoke(id, car).emitting)
	check(title, got == want, str(got))


# ---------------------------------------------------------------- Сила

func _powers() -> void:
	for it: Array in [[20.0, 0.0], [103.0, 0.0], [116.5, 0.5], [130.0, 1.0], [147.0, 1.0]]:
		check("Пар при %.1f °C" % it[0], is_equal_approx(Smoke.steam_power(it[0], true), it[1]))
		check("Кипение слышно при тех же %.1f °C" % it[0], is_equal_approx(Sound.boil_power(it[0], true), sqrt(it[1])))
	check("Без двигателя ни пара, ни кипения", Smoke.steam_power(130.0, false) == 0.0 and Sound.boil_power(130.0, false) == 0.0)
	check("Дым: с 0,6 и выше нет", Smoke.smoke_power(1.0, 1.0, true) == 0.0 and Smoke.smoke_power(0.6, 1.0, true) == 0.0)
	var last := 0.0
	var grows := true
	for i in 13:
		var now := Smoke.smoke_power(0.6 - i * 0.05, 0.5, true)
		grows = grows and (i == 0 or now > last)
		last = now
	check("Дым гуще с износом", grows)
	check("и с газом, полный — при нуле и полном газе", Smoke.smoke_power(0.3, 1.0, true) > Smoke.smoke_power(0.3, 0.0, true) and is_equal_approx(Smoke.smoke_power(0.0, 1.0, true), 1.0))
	check("Заглушенный не дымит", Smoke.smoke_power(0.0, 1.0, false) == 0.0 and Smoke.cold_power(20.0, false) == 0.0)
	check("Холодный выхлоп едва заметен, у прогретого его нет", Smoke.cold_power(20.0, true) > 0.0 and Smoke.cold_power(20.0, true) <= 0.15 and Smoke.cold_power(60.0, true) == 0.0)
	check("Стук: с 0,3 и выше нет, к нулю полный", Sound.knock_power(0.3, true) == 0.0 and is_equal_approx(Sound.knock_power(0.15, true), 0.5) and Sound.knock_power(0.0, true) == 1.0 and Sound.knock_power(0.0, false) == 0.0)
	check("Свист — по проскальзыванию и только на ходу мотора", Sound.belt_power(0.4, true) == 0.4 and Sound.belt_power(1.0, false) == 0.0)
	var low := Sound.engine_mix(800.0, 1.0)
	var mid := Sound.engine_mix((Sound.BLEND.x + Sound.BLEND.y) / 2.0, 1.0)
	var high := Sound.engine_mix(4000.0, 1.0)
	check("Холостые — низкая петля, высокие — высокая, между ними обе поровну", low.is_equal_approx(Vector2(1, 0)) and high.is_equal_approx(Vector2(0, 1)) and is_equal_approx(mid.x, mid.y) and is_equal_approx(mid.length(), 1.0))
	check("Под газом громче, чем на сбросе", Sound.engine_mix(3000.0, 1.0).length() > 1.5 * Sound.engine_mix(3000.0, 0.0).length())
	check("Стартер: на нейтрали и стоя нужен, катясь на передаче нет", Sound.needs_starter(0, 5.0) and Sound.needs_starter(1, 0.0) and not Sound.needs_starter(2, 3.0) and not Sound.needs_starter(-1, -3.0))
	check("Пар под днищем только на ходу", Smoke.trail_share(0.0) == 0.0 and Smoke.trail_share(-10.0) == 1.0)


func _files() -> void:
	for id: StringName in Sound.VOLUME:
		var s := load("res://audio/%s.wav" % id) as AudioStreamWAV
		var loop := id in [&"engine_low", &"engine_high", &"belt", &"knock", &"boil"]
		check("Звук %s: %s" % [id, "петля" if loop else "один раз"], s != null and not s.stereo and s.format == AudioStreamWAV.FORMAT_16_BITS
				and (s.loop_mode == AudioStreamWAV.LOOP_FORWARD) == loop, "%.2f с" % s.get_length())


# ---------------------------------------------------------------- Мотор

func _starting() -> void:
	_hears([], "Заглушен: тишина")
	_shows([], "и ни пара, ни дыма")
	bus.motor.temp = 85.0
	bus.engine_on = true
	await _wait(0.1)
	_hears([&"starter"], "Завели стоя: сначала один стартер")
	await _wait(0.7)
	check("Через 0,8 с слышно мотор", &"engine_low" in _playing(), str(_playing()))
	bus.engine_on = false
	await _wait(0.05)
	check("Заглох: короткий звук", &"stall" in _playing())
	await _wait(0.2)
	_hears([&"stall"], "и мотора уже не слышно")
	bus.gear = 2
	bus.speed = 3.0
	bus.engine_on = true
	await _wait(0.1)
	_hears([&"engine_low"], "Завели с хода: без стартера")
	bus.gear = 0
	bus.speed = 0.0
	bus.engine_on = false
	await _wait(0.2)
	bus.engine_on = true
	await _wait(0.2)
	bus.engine_on = false
	await _wait(0.05)
	_hears([&"stall"], "Заглушили, пока крутил стартер")
	bus.engine_on = true
	await _wait(1.5)
	await _quiet()


func _running() -> void:
	var low := _sound(&"engine_low")
	var high := _sound(&"engine_high")
	check("Холостые: высота как у петли", is_equal_approx(snappedf(low.pitch_scale, 0.01), 1.0) and not high.playing, "%.3f" % low.pitch_scale)
	bus.engine_rpm = 3600.0
	bus.net_throttle = 1.0
	await _wait(1.0)
	check("3600 об/мин: только высокая петля, в полтора раза выше", _playing() == [&"engine_high"] and is_equal_approx(snappedf(high.pitch_scale, 0.01), 1.5), "%.3f" % high.pitch_scale)
	var loud := high.volume_db
	var playback := high.get_stream_playback()
	bus.net_throttle = 0.0
	await _wait(1.0)
	check("Сброс газа: тише", high.volume_db < loud - 4.0, "%.1f → %.1f дБ" % [loud, high.volume_db])
	check("Плеер за это время не перезапускался", high.get_stream_playback() == playback)
	bus.fake_slip = 0.5
	bus.fake_health = 0.1
	await _wait(0.1)
	_hears([&"engine_high", &"belt", &"knock"], "Свистит ремень, стучит изношенный мотор")
	bus.fake_slip = 0.0
	bus.fake_health = 0.31
	await _wait(0.1)
	_hears([&"engine_high"], "Ремень подтянули, ресурс выше 0,3: снова только мотор")
	bus.fake_health = 1.0
	bus.engine_rpm = 800.0
	await _wait(1.0)


func _boiling() -> void:
	bus.motor.temp = 102.0
	await _wait(0.1)
	_shows([], "102 °C: пара нет")
	bus.motor.temp = 104.0
	await _wait(0.1)
	_shows(["front", "cover"], "104 °C: пар из-под передка и щелей кожуха")
	var thin := _smoke("front").amount_ratio
	check("Кипение слышно", &"boil" in _playing())
	bus.speed = 15.0
	bus.motor.temp = 130.0
	await _wait(0.1)
	_shows(["front", "cover", "under"], "130 °C на ходу: ещё и след под днищем")
	check("Пар густеет", _smoke("front").amount_ratio > 3.0 * thin, "%.2f → %.2f" % [thin, _smoke("front").amount_ratio])
	bus.speed = 0.0
	bus.engine_on = false
	await _wait(1.0)
	_shows(["front", "cover"], "Заглушен, но горячий: пар идёт")
	bus.net_doors |= 1 << Bukhanka.HOOD
	await _wait(0.1)
	_shows(["front", "cover", "puff"], "Открыли кожух: клуб")
	await _wait(1.2)
	check("через 1,3 с он ещё идёт", _smoke("puff").emitting)
	await _wait(0.4)
	_shows(["front", "cover"], "через 1,7 с кончился")
	bus.net_doors = 0
	await _wait(0.1)
	_shows(["front", "cover"], "Закрыли кожух: клуба нет")
	bus.net_parts &= ~(1 << P.RADIATOR)
	await _wait(0.1)
	check("Сняли радиатор: клуб спереди", _smoke("puff").emitting and _smoke("puff").position == Smoke.FRONT)
	bus.motor.temp = 90.0
	await _wait(1.6)
	await _quiet()
	_shows([], "Остыл: ничего")
	_hears([], "и не кипит")
	bus.net_parts = Bukhanka.ALL_PARTS
	bus.net_doors |= 1 << Bukhanka.HOOD
	await _wait(0.1)
	_shows([], "Кожух у остывшего: без клуба")
	bus.net_doors = 0
	bus.motor.temp = 120.0
	bus.net_parts &= ~(1 << P.ENGINE)
	await _wait(0.1)
	_shows([], "Двигатель сняли: парить нечему")
	bus.net_parts = Bukhanka.ALL_PARTS


func _smoking() -> void:
	bus.motor.temp = 85.0
	bus.engine_on = true
	await _wait(1.0)
	_shows([], "Исправный прогретый не дымит")
	bus.fake_health = 0.5
	await _wait(0.1)
	_shows(["pipe"], "Ресурс 0,5: дым из трубы")
	var thin := _smoke("pipe").amount_ratio
	bus.fake_health = 0.1
	await _wait(0.1)
	check("Ресурс 0,1: гуще", _smoke("pipe").amount_ratio > 2.0 * thin, "%.2f → %.2f" % [thin, _smoke("pipe").amount_ratio])
	bus.engine_on = false
	await _wait(0.1)
	_shows([], "Заглушили: дыма нет")
	bus.fake_health = 1.0


func _cabin() -> void:
	bus.engine_on = true
	var low := _sound(&"engine_low")
	check("Снаружи без фильтра", low.bus == &"Master")
	camera.position = bus.to_global(bus.seat_local(0).origin + Vector3.UP * 0.66)
	await _wait(0.05)
	check("С места водителя через кожух", low.bus == Sound.CABIN_BUS)
	bus.net_doors |= 1 << Bukhanka.HOOD
	await _wait(0.05)
	check("Кожух открыт: в полный голос", low.bus == &"Master")
	bus.net_doors = 0
	camera.position = bus.to_global(Vector3(0, 1.6, -1.8))
	await _wait(0.05)
	check("Из салона через кожух", low.bus == Sound.CABIN_BUS)
	camera.position = bus.to_global(Vector3(0, 2.6, -6.0))
	await _wait(0.05)
	check("Вид сзади — снаружи", low.bus == &"Master")
	bus.engine_on = false


func _click() -> void:
	Net.offline = true
	bus.net_seats[0] = Net.local_id()
	await _quiet()
	await _hands()
	_hears([], "Стартер исправен: щелчка нет")
	bus.fake_refusal = "Аккумулятор сел"
	await _hands()
	check("Аккумулятор сел: щелчок", &"click" in _playing(), str(_playing()))
	check("Мотор молчит", not _sound(&"engine_low").playing and not _sound(&"starter").playing)
	Net.offline = false


func _hands() -> void:
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		await _wait(0.02)


# ---------------------------------------------------------------- Брызги

func _mud_spray() -> void:
	var was := [bus.global_transform, bus.sink.duplicate(), bus.on_ground.duplicate(), bus.omega.duplicate(), bus.slip_speed.duplicate()]
	var spray: Array[GPUParticles3D] = bus.get_node(^"MudEffects")._spray
	bus.sink.fill(0.1)
	bus.on_ground.fill(1)
	for angle: float in [0.0, 90.0, 180.0]:
		bus.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(angle)), was[0].origin)
		for back: float in [1.0, -1.0]:
			bus.omega.fill(20.0 * back)
			bus.slip_speed.fill(6.0 * back)
			for i in 3:
				await get_tree().physics_frame
			var forward := -bus.frame().basis.z
			var far := 0.0
			var along := PackedFloat32Array()
			var ok := true
			for i in 4:
				var p := spray[i]
				var wheel := bus.get_node("Chassis/Wheel_" + ["FL", "FR", "RL", "RR"][i]) as Node3D
				var gap := p.global_position - wheel.global_position
				far = maxf(far, Vector2(gap.x, gap.z).length())
				var dir := p.global_basis * (p.process_material as ParticleProcessMaterial).direction
				along.append(snappedf(dir.dot(forward), 0.01))
				ok = ok and p.emitting and dir.dot(forward) * back < -0.5 and dir.y > 0.0
			var title := "Машина под %d°, колёса крутятся %s: " % [angle, "вперёд" if back > 0.0 else "назад"]
			check(title + "брызги у своих колёс", far <= 0.35, "до %.2f м" % far)
			check(title + "летят вверх и против движения", ok, str(along))
	bus.global_transform = was[0]
	bus.sink = was[1]
	bus.on_ground = was[2]
	bus.omega = was[3]
	bus.slip_speed = was[4]


# ---------------------------------------------------------------- Слой грязи

func _mud_layer() -> void:
	var mud := bus.mud_effects
	var layered := func() -> Array:
		for i in 2:
			await get_tree().physics_frame
		return bus.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.material_overlay != null).map(func(m: Node) -> String: return str(bus.get_path_to(m)))
	mud.clean()
	var got: Array = await layered.call()
	check("На чистой машине слоя грязи нет", got.is_empty(), str(got))
	mud._built = false
	got = await layered.call()
	check("Пока шейдер не собран, слой висит и на чистой машине", got.size() == 13, str(got))
	mud._built = true
	# Шину спустило, пока колесо чистое: слой появится позже и должен лечь по сплющенной
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	ground.add_child(shape)
	add_child(ground)
	ground.global_position = bus.wheels[2].global_position + Vector3.DOWN * 0.8  # верх куба в 0,3 м под ступицей
	bus.net_tires = bus.net_tires & ~(255 << 16) | Bukhanka.Tire.FLAT << 16
	await get_tree().physics_frame
	bus._apply_parts()
	bus._flatten_tires()
	mud.wheel_dirt[2] = 0.5
	got = await layered.call()
	check("Грязно одно колесо: слой на нём и на мосту", got == ["Chassis/Wheel_RL", "Chassis/Axle_R"], str(got))
	var tire := bus.wheels[2].get_surface_override_material(TireLook._tire_surface(bus.wheels[2].mesh)) as ShaderMaterial
	var layer := bus.wheels[2].material_overlay as ShaderMaterial
	var same := tire != null and layer != null and [&"ground", &"down", &"cut"].all(func(id: StringName) -> bool: return tire.get_shader_parameter(id) == layer.get_shader_parameter(id))
	check("Слой сплющен так же, как шина", same and absf(layer.get_shader_parameter(&"ground") - 0.3) < 0.01, str(layer.get_shader_parameter(&"ground")) if layer else "")
	mud.body_dirt = 0.5
	got = await layered.call()
	check("Грязен кузов: слой на нём и на дверях", got.size() == 8 and "BodyMesh" in got and "Doors/Door4/Mesh" in got, str(got))
	mud.clean()
	got = await layered.call()
	check("После мойки слоя нет", got.is_empty(), str(got))
	bus.sync.mine = false
	bus.net_dirt = 128
	got = await layered.call()
	check("У чужой машины слой по net_dirt", got.size() == 6 and "BodyMesh" in got, str(got))
	bus.sync.mine = true
	mud.clean()
	bus.net_tires = bus.net_tires & ~(255 << 16)
	bus._apply_parts()
	ground.free()

# ---------------------------------------------------------------- Чужая копия

func _remote() -> void:
	var far := await _car(false)
	var cabins := 0
	for i in AudioServer.bus_count:
		cabins += int(AudioServer.get_bus_name(i).begins_with(Sound.CABIN_BUS))
	check("Две машины создали одну шину кабины", cabins == 1, str(cabins))
	far.net_drive = 1 | 1 << 6
	var hot := EngineState.new()
	hot.temp = 125.0
	far.net_engine = hot.pack()
	far.net_doors = 1 << Bukhanka.HOOD
	far._receive(1.0 / 120.0)
	await _wait(0.3)
	_hears([&"engine_low", &"boil"], "Вошёл в игру к работающей машине: мотор без стартера", far)
	_shows(["front", "cover"], "пар есть, а клуба от давно открытого кожуха нет", far)
	await _wait(1.0)
	far.net_drive = 1
	far._receive(1.0 / 120.0)
	await _wait(0.3)
	_hears([&"stall", &"boil"], "Владелец заглушил: слышно и здесь", far)
	far.net_drive = 1 | 1 << 6
	far._receive(1.0 / 120.0)
	await _wait(0.1)
	_hears([&"starter", &"boil"], "и завёл", far)
	await _wait(1.0)
	await _quiet(far)
	var before := _playing(far)
	check("Стартер отыграл: слышно мотор", before == [&"engine_low", &"boil"], str(before))
	(far.sync as Owner).mine = true
	for i in 3:
		await _wait(0.1)
		_hears(before, "Машина стала своей: ни стартера, ни глушения", far)
	far.free()


# ---------------------------------------------------------------- Клавиша

func _key() -> void:
	var main: Node3D = load("res://game/main.tscn").instantiate()
	add_child(main)
	await _wait(0.1)
	var hud := main.get_node(^"HUD")
	check("Звук включён, клавиша подписана в меню", not AudioServer.is_bus_mute(0) and hud.keys_label.text == "P звук", hud.keys_label.text)
	var nick: LineEdit = main.nick_edit
	nick.clear()
	nick.grab_focus()
	nick.edit()
	_tap(KEY_P, "p".unicode_at(0))
	check("P в поле ника: буква, а не звук", nick.text == "p" and not AudioServer.is_bus_mute(0), nick.text)
	nick.clear()
	nick.release_focus()
	_tap(KEY_P)
	check("P в меню: выключен, с заметкой", AudioServer.is_bus_mute(0) and hud.toast_label.text == "Звук выключен")
	(main.get_node(^"HUD/Menu/Local") as Button).pressed.emit()
	await _wait(0.2)
	check("В игре остался выключен, подсказка на месте", AudioServer.is_bus_mute(0) and hud.keys_label.text.ends_with("P звук"), hud.keys_label.text)
	_tap(KEY_P)
	check("P ещё раз: включён", not AudioServer.is_bus_mute(0) and hud.toast_label.text == "Звук включён")
	var same := []
	for action in InputMap.get_actions():
		if action != &"sound" and not action.begins_with("ui_"):
			for e in InputMap.action_get_events(action):
				if e is InputEventKey and e.physical_keycode == KEY_P:
					same.append(action)
	check("Клавиша больше ничем не занята", same.is_empty(), str(same))


func _tap(key: Key, unicode := 0) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.unicode = unicode
		ev.pressed = down
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
