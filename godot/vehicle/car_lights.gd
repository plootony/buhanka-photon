class_name CarLights
extends Node3D
## Огни Буханки: переключатели, свечение стёкол и настоящий свет от них. Стоит в осях узла машины (+Z вперёд, +X — левый борт).
## Переключатели лежат в Bukhanka.net_lights, их меняет водитель; вид каждый считает у себя по сетевым данным машины.

const MATS := "res://vehicle/model_ultra/mat_%s.tres"
const LOW := preload("res://vehicle/lights/beam_low.png")
const HIGH := preload("res://vehicle/lights/beam_high.png")
const BLINK := 1.5 ## Гц
const WARM := Color("ffdfb2") ## Лампа накаливания
const RED := Color(1.0, 0.003, 0.003)
const AMBER := Color(1.0, 0.42, 0.06)
const HEAD_ENERGY := Vector2(480.0, 620.0) ## Ближний, дальний

const DASH := Color(1.0, 0.86, 0.50) ## Подсветка приборов
const DOME := Color(1.0, 0.80, 0.52) ## Плафоны салона
const DOME_ENERGY := 0.4

## Биты net_lights: младшие два — Mode, дальше дальний, поворотники и аварийка.
enum Mode { OFF, SIDE, HEAD }
const MODE := 3
const HIGH_BEAM := 4
const LEFT := 8
const RIGHT := 16
const HAZARD := 32
const CANCEL := Vector2(0.10, 0.035) ## Поворотник гаснет, когда руль был повёрнут сильнее x и вернулся до y, рад
## Доля от расхода фар (EngineState.LAMP_TIME): габариты, поворотники и плафоны.
const SIDE_LOAD := 1.0 / 3.0
const BLINK_LOAD := 0.1
const DOME_LOAD := 0.1

## Свои у каждой машины: у снятой детали остаётся общий материал, поэтому в руках она не горит.
const OWN: Array[String] = ["tailred", "tailmiddle", "tailamber", "lensamber", "lensred", "lensclear", "reverseglass", "lampinside",
	"lamp", "cabinface", "cabinicon", "cabinneedle"]

signal relay(on: bool) ## Щёлкнуло реле поворотников

var blink_on := false ## Сейчас лампы поворотника горят (для контрольной лампы)

var _car: Bukhanka
@onready var _plate: MeshInstance3D = $"../Doors/Door3/PlateRear"
var _phase := 0.0
var _turned := false ## Руль уже повернули в сторону включённого поворотника
var _heads: Array[SpotLight3D] = []
var _tails: Array[SpotLight3D] = []
var _turns: Array[OmniLight3D] = [] ## Перед левый, правый, зад левый, правый
var _back: SpotLight3D ## На задней левой двери: ездит и снимается с ней
var _halos: Array[MeshInstance3D] = [] ## Ореолы: зад левый, фара левая, зад правый, фара правая
var _dash: OmniLight3D
var _over: SpotLight3D
var _fill: SpotLight3D
var _domes: Array[OmniLight3D] = []
var _worn: Array[Array] = [] ## [меш, поверхность], где стоят свои материалы
var _mats := {}
var _lit := {side = 0.0, head = 0.0, stop = 0.0, left = 0.0, right = 0.0, back = 0.0, dome = 0.0} ## Накал ламп, 0..1


func _ready() -> void:
	_car = get_parent()
	set_process(false)
	await _car.ready  # полные модели и слои машина расставляет в своём _ready
	_own_materials()
	_build()
	set_process(true)


# ---------------------------------------------------------------- Переключатели

func mode() -> int:
	return _car.net_lights & MODE


func is_high() -> bool:
	return mode() == Mode.HEAD and _car.net_lights & HIGH_BEAM != 0


## -1 — левый, 1 — правый, 0 — выключен.
func turn() -> int:
	return int(_car.net_lights & RIGHT != 0) - int(_car.net_lights & LEFT != 0)


func is_hazard() -> bool:
	return _car.net_lights & HAZARD != 0


## Одна клавиша по кругу: выключено, габариты, фары. Вместе с фарами гаснет и дальний.
func next_mode() -> void:
	_car.net_lights = _car.net_lights & ~(MODE | HIGH_BEAM) | (mode() + 1) % 3


## Дальний и ближний. С выключенными фарами сразу включает дальний.
func toggle_high() -> void:
	_car.net_lights = _car.net_lights & ~(MODE | HIGH_BEAM) | Mode.HEAD | (0 if is_high() else HIGH_BEAM)


func toggle_turn(side: int) -> void:
	var bit := RIGHT if side > 0 else LEFT
	var on := _car.net_lights & bit == 0
	_car.net_lights = _car.net_lights & ~(LEFT | RIGHT) | (bit if on else 0)
	_turned = false


func toggle_hazard() -> void:
	_car.net_lights ^= HAZARD


## Клавиши водителя. Зовёт машина, когда за рулём владелец и клавиши свободны.
func press(event: InputEvent) -> void:
	if event.is_action_pressed(&"lights"):
		next_mode()
	elif event.is_action_pressed(&"high_beam"):
		toggle_high()
	elif event.is_action_pressed(&"turn_left"):
		toggle_turn(-1)
	elif event.is_action_pressed(&"turn_right"):
		toggle_turn(1)
	elif event.is_action_pressed(&"hazard"):
		toggle_hazard()


## Повернули и вернули руль — поворотник гаснет сам. Каждый тик у владельца.
func cancel_turn() -> void:
	if turn() == 0:
		return
	var bent := _car.steer * turn()
	# На скорости руль крутят на малые углы: порог меньше вместе с пределом руля
	var base: float = _car._hub[UazBody.RL].z - _car._hub[UazBody.FL].z
	var limit := atan(base * _car._grip_now * _car.steer_grip_share * UazBody.G / maxf(_car.speed * _car.speed, 1.0)) + 0.02
	if bent > minf(CANCEL.x, limit * 0.7):
		_turned = true
	elif _turned and bent < minf(CANCEL.y, limit * 0.25):
		_car.net_lights &= ~(LEFT | RIGHT)
		_turned = false


# ---------------------------------------------------------------- Что горит

## Стоп-сигнал: педаль, а не ручник. Ручник затянут — в net_brake его уже не отличить.
func is_stopping() -> bool:
	return _car.has_power() and _car.net_brake > 0.05 and not _car.is_parked()


## Задний ход — при включённом зажигании: мотор работает или водитель за рулём.
func is_reversing() -> bool:
	return _car.has_power() and _car.gear == -1 and (_car.engine_on or _car.net_seats[0] != 0)


func is_side_lit() -> bool:
	return _car.has_power() and mode() != Mode.OFF


func is_dome_lit() -> bool:
	return _car.has_power() and _car.is_dome_on()


## Сколько тока берут включённые лампы, доля от фар.
func load_share() -> float:
	return [0.0, SIDE_LOAD, 1.0][mode() % 3] + (BLINK_LOAD if is_hazard() or turn() != 0 else 0.0) + (DOME_LOAD if _car.is_dome_on() else 0.0)


# ---------------------------------------------------------------- Устройство

## Свои материалы снимаем раньше, чем они освободятся: иначе безоконный режим сыплет ошибками.
func _exit_tree() -> void:
	for it: Array in _worn:
		if is_instance_valid(it[0]):
			(it[0] as MeshInstance3D).set_surface_override_material(it[1], null)
	_worn.clear()


func _own_materials() -> void:
	for mi: MeshInstance3D in [_car.get_node(^"BodyMesh")] + _car.doors.find_children("*", "MeshInstance3D") + _car.get_node(^"Cab").find_children("*", "MeshInstance3D"):
		for s in mi.mesh.get_surface_count() if mi.mesh else 0:
			var mat := mi.mesh.surface_get_material(s)
			var id := mat.resource_path.get_file().trim_prefix("mat_").trim_suffix(".tres") if mat else ""
			if id in OWN:
				if not _mats.has(id):
					_mats[id] = mat.duplicate()
				mi.set_surface_override_material(s, _mats[id])
				_worn.append([mi, s])
	var lamp: StandardMaterial3D = _mats.lamp
	lamp.emission_enabled = true
	lamp.emission = DOME


func _build() -> void:
	if Gfx.ultra:
		# Невидимая лампа держит картинку дальнего в атласе с первого кадра: переключение света его не пересобирает
		var keep := _spot(Vector3.ZERO, Vector3.FORWARD, 1.0, 0.01, WARM)
		keep.light_projector = HIGH
		keep.light_energy = 0.0
		keep.visible = false
	for side: float in [1.0, -1.0]:
		var h := _spot(Vector3(0.609 * side, 1.12, 2.02), Vector3(0, 0, 1), 38.0, 95.0, WARM)
		h.spot_attenuation = 0.75
		h.spot_angle_attenuation = 8.0
		h.light_volumetric_fog_energy = 0.045
		h.light_specular = 0.6
		if Gfx.ultra:
			h.light_projector = LOW
			h.shadow_enabled = true
			h.shadow_bias = 0.04
			h.shadow_blur = 0.6
		_heads.append(h)
		var t := _spot(Vector3(0.80 * side, 0.50, -2.35), Vector3(0.0, -1.0, -0.45), 82.0, 7.0, RED) # низко, чтобы блик мокрого асфальта лёг под самый бампер
		t.spot_attenuation = 1.0
		t.spot_angle_attenuation = 0.8
		t.light_cull_mask = 0xFFFFF & ~CarShine.LAYER
		t.light_specular = 1.6
		t.light_volumetric_fog_energy = 2.5
		_tails.append(t)
		_halos.append(_halo(Vector3(0.855 * side, 0.875, -2.25), Vector3.BACK, 0.62, RED))
		_halos.append(_halo(Vector3(0.609 * side, 0.986, 2.03), Vector3.FORWARD, 0.9, WARM))
	for at: Vector3 in [Vector3(0.70, 0.77, 2.06), Vector3(-0.70, 0.77, 2.06), Vector3(0.90, 0.99, -2.32), Vector3(-0.90, 0.99, -2.32)]:
		var o := _omni(at, 5.0, Color(1.0, 0.62, 0.2)) # светлее стекла: от AMBER дорога красная
		o.omni_attenuation = 1.3
		o.light_specular = 0.25
		o.light_cull_mask = 0xFFFFF & ~CarShine.LAYER
		_turns.append(o)
	# Свет в кабине: шкала тёплым на панель, обод и руки; небо через лобовое — холодным сверху на обод, руки и полку;
	# небо через боковое стекло — на стойки и двери. Без него в темноте не видно формы
	_dash = _omni(Vector3(0.16, 1.33, 1.16), 0.8, DASH)
	_dash.omni_attenuation = 0.8
	_over = _spot(Vector3(0.45, 1.84, 1.22), Vector3(-0.02, -1.0, -0.12), 62.0, 1.5, Color("aab2cc"))
	_fill = _spot(Vector3(-0.75, 1.62, 0.35), Vector3(1.0, -0.12, 0.75), 60.0, 2.6, Color("9fabcc"))
	for l: Light3D in [_dash, _over, _fill]:
		l.light_cull_mask = CarShine.LAYER
		l.light_specular = 0.0 if l == _dash else 0.35 # щиток иначе светит точкой на лобовом стекле
		l.light_volumetric_fog_energy = 0.0
	_over.spot_attenuation = 0.8
	_fill.spot_attenuation = 0.4
	# Плафоны: над кабиной (светит и под открытый кожух) и в салоне
	for at: Vector3 in [Vector3(0, 1.85, 1.15), Vector3(0, 1.86, -0.75)]:
		var o := _omni(at, 2.6, DOME)
		o.omni_attenuation = 0.9
		o.light_specular = 0.05
		o.light_volumetric_fog_energy = 0.0
		o.shadow_enabled = Gfx.ultra  # иначе светит сквозь пол и борта на землю
		o.shadow_blur = 2.0
		_domes.append(o)
	_back = _spot(Vector3(0.45, 0.99, -2.32), Vector3(0, -0.35, -1), 62.0, 12.0, Color("ffe2b8"))
	_back.light_specular = 0.3
	_back.reparent(_car.doors.get_child(3))


func _omni(at: Vector3, reach: float, color: Color) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = at
	l.omni_range = reach
	l.light_color = color
	add_child(l)
	return l


func _spot(at: Vector3, dir: Vector3, angle: float, reach: float, color: Color) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.transform = Transform3D(Basis.looking_at(dir), at)
	l.spot_angle = angle
	l.spot_range = reach
	l.light_color = color
	add_child(l)
	return l


## Ореол лампы в сыром воздухе: мягкое пятно, видно только с той стороны, куда лампа светит.
func _halo(at: Vector3, face: Vector3, size: float, color: Color) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = preload("res://vehicle/halo.gdshader")
	m.set_shader_parameter(&"color", color)
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var h := MeshInstance3D.new()
	h.mesh = q
	h.material_override = m
	h.transform = Transform3D(Basis.looking_at(face), at)
	h.layers = Mirror.HIDDEN
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(h)
	return h


func _process(delta: float) -> void:
	var power := _car.has_power()
	var side := 0 if is_hazard() else turn()
	var blinking := power and (is_hazard() or side != 0)
	_phase = fposmod(_phase + delta * BLINK, 1.0) if blinking else 0.0
	var now := blinking and _phase < 0.55
	if now != blink_on:
		blink_on = now
		relay.emit(now)
	_glow(&"side", is_side_lit(), delta)
	_glow(&"head", power and mode() == Mode.HEAD, delta)
	_glow(&"stop", is_stopping(), delta)
	_glow(&"back", is_reversing(), delta)
	_glow(&"left", now and side <= 0, delta)
	_glow(&"right", now and side >= 0, delta)
	_glow(&"dome", is_dome_lit(), delta)
	_show()


## Нить разгорается и гаснет не мгновенно.
func _glow(lamp: StringName, on: bool, delta: float) -> void:
	_lit[lamp] = move_toward(_lit[lamp], 1.0 if on else 0.0, delta / (0.06 if on else 0.10))


func _show() -> void:
	var high := is_high()
	var tail: float = _lit.side * 0.8 + _lit.stop * 2.0
	var blink := Vector4(_lit.left, _lit.right, _lit.left, _lit.right) * 1.6
	_level(&"tailred", Vector4(tail, tail, 0, 0))
	_level(&"tailmiddle", Vector4(tail, tail, 0, 0) * 0.35)
	_level(&"tailamber", blink)
	_level(&"lensamber", blink)
	_level(&"lensred", Vector4(1, 1, 0, 0) * _lit.stop * 1.4)
	var head: float = _lit.head * (2.6 if high else 1.7)
	_level(&"lensclear", Vector4(head, head, _lit.side * 0.8, _lit.side * 0.8))
	_level(&"reverseglass", Vector4.ONE * _lit.back)
	TireLook.set_param(_plate.material_override, &"light", _lit.side * 0.5)
	(_mats.lampinside as StandardMaterial3D).emission_energy_multiplier = 0.02 + _lit.head * 6.0
	for l in _heads:
		l.visible = _lit.head > 0.0
		l.light_energy = (HEAD_ENERGY.y if high else HEAD_ENERGY.x) * _lit.head * (1.0 if Gfx.ultra else 0.2) # без картинки луча пятно не прижато к дороге
		l.spot_range = 170.0 if high else 95.0
		if Gfx.ultra:
			l.light_projector = HIGH if high else LOW
	for l in _tails:
		l.visible = tail > 0.0
		l.light_energy = _lit.side * lerpf(0.16, 0.28, Mood.dark()) + _lit.stop * 1.75
		l.spot_range = lerpf(2.4, 5.0, _lit.stop) # габарит — пятно метра в полтора, стоп бьёт дальше
	for i in 4:
		var p: float = (0.05 + 0.05 * float(high)) * _lit.head if i & 1 else 0.11 * tail
		_halos[i].visible = p > 0.0
		TireLook.set_param(_halos[i].material_override, &"power", p)
	for i in 4:
		var e: float = _lit.right if i & 1 else _lit.left
		_turns[i].visible = e > 0.0
		_turns[i].light_energy = e * 1.3
	_back.visible = _lit.back > 0.0
	_back.light_energy = _lit.back * 4.0
	_show_cabin()


## Контрольные лампы щитка — в dash_lamps.gd, экран, кроме яркости, — в bukhanka.gd.
func _show_cabin() -> void:
	var night := Mood.night()
	var power := float(_car.has_power())
	_dash.visible = _lit.side > 0.0 and night > 0.0
	_dash.light_energy = _lit.side * night * 0.075
	var sky := 1.0 + 1.6 * Mood.bright() + 1.6 * Mood.sunny() # свет неба из окон
	_fill.light_energy = lerpf(0.30, 0.22, night) * sky
	_over.light_energy = lerpf(0.34, 0.24, night) * sky
	for l in _domes:
		l.visible = _lit.dome > 0.0
		l.light_energy = _lit.dome * DOME_ENERGY
	(_mats.lamp as StandardMaterial3D).emission_energy_multiplier = _lit.dome * 0.8
	TireLook.set_param(_mats.cabinface, &"light", _lit.side * lerpf(0.9, 0.95, night))
	TireLook.set_param(_mats.cabinicon, &"light", power * lerpf(1.0, 0.4, night))
	(_mats.cabinneedle as StandardMaterial3D).emission_energy_multiplier = _lit.side * lerpf(0.9, 0.5, night)
	TireLook.set_param(_car._screen, &"light", (0.25 + 0.75 * _lit.side) * lerpf(1.0, 0.35, night))


func _level(mat: String, v: Vector4) -> void:
	TireLook.set_param(_mats[mat], &"levels", v)
