class_name MudField
extends Node3D
## Деформируемая грязь: карта высот поверх твёрдого дна.
##
## Каждая ячейка хранит высоту поверхности и «размешанность» (0 — целая, 1 — жижа).
## Колёса продавливают ячейки, часть объёма уходит в валики по бокам, крутые стенки оползают.
## Видеокарта читает ту же карту, поэтому картинка и физика всегда совпадают.
##
## Сеть. Грязь меняет только владелец машины. Поле разбито на плитки 16×16 ячеек: изменившиеся
## ячейки уходят остальным готовыми значениями (не приращениями), по 2 байта на ячейку.
## Поэтому карты не расходятся, а опоздавший получает снимок изменённых плиток.
## Пакеты возит машина (bukhanka.gd), здесь только упаковка: collect(), snapshot(), apply().
##
## Полей на карте может быть сколько угодно. Они не пересекаются, между соседними — не меньше длины машины (5 м).
## Землю под собой поле ищет рядом: узел Ground с методом height(x, z).

@export var size := Vector2(19.0, 56.0) ## Размер участка, м (центр — в позиции узла)
@export var cell := 0.1 ## Шаг сетки, м
@export var level := -0.07 ## Высота нетронутой поверхности, м
@export var water_level := -0.25 ## Вода проступает в колеях глубже этой отметки

@export_group("Свойства грязи")
@export var sink_at_load := 0.19 ## Глубина, на которую целая грязь пускает колесо с нагрузкой 6400 Н, м
@export var churn_softening := 0.68 ## Насколько жижа слабее целой грязи (0..1)
@export var deep_strength := 0.5 ## Прочность толстого слоя относительно тонкого
@export var resistance := 122000.0 ## Сопротивление раздвиганию, Н/м³
@export var slop_ease := 0.6 ## Насколько легче раздвигать жижу (0..1)
@export var grip := 0.46 ## Сцепление на целой грязи
@export var grip_churned := 0.32 ## Сцепление на жиже
@export var berm_share := 0.65 ## Доля выдавленного объёма, что уходит в валики (остальное уплотняется)
@export var berm_limit := 0.2 ## Предельная высота валика над исходной поверхностью, м

const TILE := 16
const STEP_Y := 0.0037 ## Точность высоты в пакете, м (один байт, до 0,94 м над дном)
const SEND_EVERY := 0.12 ## Одну плитку шлём не чаще, с
const PACKET := 900 ## Размер пакета, байт
const SEEN := 110.0 ## Дальше от края поле не рисуется: в котловане 213 тыс. треугольников, а вдали под ним видно такое же глиняное дно

var nx := 0
var nz := 0
var origin := Vector2.ZERO ## Мировые x, z нулевой ячейки
var data := PackedFloat32Array() ## Пары: высота, размешанность
var floor_y := PackedFloat32Array()
var rest_y := PackedFloat32Array()

var _ground: StaticBody3D ## С методом height(x, z)
var _image: Image
var _texture: ImageTexture
var _dirty := false
var _relax_row := 0
var _tiles_x := 0
var _tiles_z := 0
var _sent := PackedFloat32Array() ## Что сейчас видят остальные
var _queued := PackedByteArray() ## Плитка ждёт отправки
var _queue := PackedInt32Array()
var _sent_at := PackedFloat32Array()
var _touched := PackedByteArray() ## Плитка отличается от нетронутой грязи
var _packet := PackedByteArray()
var _packet_age := 0.0


func _ready() -> void:
	add_to_group(&"mud")
	_ground = get_parent().get_node("Ground")
	nx = int(size.x / cell) + 1
	nz = int(size.y / cell) + 1
	origin = Vector2(global_position.x, global_position.z) - size * 0.5
	floor_y.resize(nx * nz)
	rest_y.resize(nx * nz)
	data.resize(nx * nz * 2)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.35
	noise.fractal_octaves = 3
	for j in nz:
		for i in nx:
			var k := j * nx + i
			var x := origin.x + i * cell
			var z := origin.y + j * cell
			floor_y[k] = _ground.height(x, z)
			rest_y[k] = maxf(level + noise.get_noise_2d(x, z) * 0.07, floor_y[k])
	_tiles_x = ceili(float(nx) / TILE)
	_tiles_z = ceili(float(nz) / TILE)
	reset()
	_build_view()


## Все поля карты. Порядок — по пути узла, поэтому номер поля в пакетах одинаков у всех игроков.
static func all(tree: SceneTree) -> Array[MudField]:
	var out: Array[MudField] = []
	out.assign(tree.get_nodes_in_group(&"mud"))
	out.sort_custom(func(a: MudField, b: MudField) -> bool: return str(a.get_path()) < str(b.get_path()))
	return out


## Поле, в грязи которого лежит точка, или null.
static func under(tree: SceneTree, p: Vector3) -> MudField:
	for field: MudField in tree.get_nodes_in_group(&"mud"):
		if field.contains(p):
			return field
	return null


## Квадрат расстояния по горизонтали до края участка, м². Внутри — ноль.
func distance_squared(p: Vector3) -> float:
	var x := maxf(absf(p.x - origin.x - size.x * 0.5) - size.x * 0.5, 0.0)
	var z := maxf(absf(p.z - origin.y - size.y * 0.5) - size.y * 0.5, 0.0)
	return x * x + z * z


func reset() -> void:
	for k in nx * nz:
		data[k * 2] = rest_y[k]
		data[k * 2 + 1] = 0.0
	_sent = data.duplicate()
	var n := _tiles_x * _tiles_z
	_queued.resize(n)
	_queued.fill(0)
	_touched.resize(n)
	_touched.fill(0)
	_sent_at.resize(n)
	_sent_at.fill(-1.0)
	_queue.clear()
	_packet.clear()
	_dirty = true


func contains(p: Vector3) -> bool:
	var x := (p.x - origin.x) / cell
	var z := (p.z - origin.y) / cell
	if x < 1.0 or z < 1.0 or x >= nx - 2 or z >= nz - 2:
		return false
	var k := int(z) * nx + int(x)
	return maxf(rest_y[k], data[k * 2]) - floor_y[k] > 0.015


## Объём грязи, м³ (для тестов)
func volume() -> float:
	var v := 0.0
	for k in nx * nz:
		v += data[k * 2] - floor_y[k]
	return v * cell * cell


## Высота поверхности в точке, с интерполяцией. За границей участка — твёрдая земля.
func surface(x: float, z: float) -> float:
	var fx := (x - origin.x) / cell
	var fz := (z - origin.y) / cell
	if fx < 0.0 or fz < 0.0 or fx >= nx - 1 or fz >= nz - 1:
		return _ground.height(x, z)
	var i := int(fx)
	var j := int(fz)
	fx -= i
	fz -= j
	var k := (j * nx + i) * 2
	var m := k + nx * 2
	return lerpf(lerpf(data[k], data[k + 2], fx), lerpf(data[m], data[m + 2], fx), fz)


func _index(x: float, z: float) -> int:
	return clampi(roundi((z - origin.y) / cell), 0, nz - 1) * nx + clampi(roundi((x - origin.x) / cell), 0, nx - 1)


func bottom(x: float, z: float) -> float:
	return floor_y[_index(x, z)]


func rest(x: float, z: float) -> float:
	return rest_y[_index(x, z)]


func churn(x: float, z: float) -> float:
	return data[_index(x, z) * 2 + 1]


## Сопротивление раздвиганию в точке: жижа расступается легче целой грязи.
func push_resistance(x: float, z: float) -> float:
	return resistance * (1.0 - slop_ease * churn(x, z))


## Глубина, на которой грязь удержит такую нагрузку. Толстый слой не просыхает, поэтому он слабее.
func sink_depth(load_n: float, churned: float, thickness: float) -> float:
	var strength := (1.0 - churn_softening * churned) * lerpf(1.0, deep_strength, smoothstep(0.3, 0.65, thickness))
	return sink_at_load * pow(load_n / (6400.0 * strength), 0.85)


## Отпечаток колеса: низ на высоте bed, forward — направление качения (x, z).
func press_wheel(p: Vector3, forward: Vector2, bed: float, radius: float, half_width: float, stir: float) -> void:
	const REACH := 0.5
	var i0 := maxi(ceili((p.x - REACH - origin.x) / cell), 0)
	var i1 := mini(floori((p.x + REACH - origin.x) / cell), nx - 1)
	var j0 := maxi(ceili((p.z - REACH - origin.y) / cell), 0)
	var j1 := mini(floori((p.z + REACH - origin.y) / cell), nz - 1)
	var removed := 0.0
	var berm := PackedInt32Array()
	var weight := PackedFloat32Array()
	var weight_sum := 0.0
	for j in range(j0, j1 + 1):
		var dz := origin.y + j * cell - p.z
		for i in range(i0, i1 + 1):
			var dx := origin.x + i * cell - p.x
			var along := absf(dx * forward.x + dz * forward.y)
			var across := absf(dz * forward.x - dx * forward.y)
			if along > 0.37 or across > 0.45:
				continue
			var k := j * nx + i
			if across < half_width + 0.05:
				var y := bed + radius - sqrt(radius * radius - along * along) + maxf(across - half_width, 0.0)
				y = maxf(y, floor_y[k])
				var h := data[k * 2]
				if h > y:
					removed += h - y
					data[k * 2] = y
				if along < 0.2:
					data[k * 2 + 1] = minf(data[k * 2 + 1] + stir, 1.0)
			elif along < 0.3:
				var w := 1.0 - absf(across - half_width - 0.12) / 0.2
				if w > 0.0:
					berm.append(k)
					weight.append(w)
					weight_sum += w
	if removed > 0.0 and weight_sum > 0.0:
		var share := removed * berm_share / weight_sum
		for n in berm.size():
			var k := berm[n]
			var h := data[k * 2]
			var top := maxf(rest_y[k], floor_y[k]) + berm_limit
			if h < top:
				data[k * 2] = minf(h + share * weight[n], top)
				data[k * 2 + 1] = minf(data[k * 2 + 1] + share * weight[n] * 2.0, 1.0)
	_mark(i0, i1, j0, j1)
	_dirty = true


## Мост или редуктор сминает гребень между колеями до высоты y, но не быстрее чем на amount за раз.
func press_bar(p: Vector3, side: Vector2, half_length: float, y: float, amount: float) -> void:
	var steps := ceili(half_length / cell)
	for s in range(-steps, steps + 1):
		for t in [-cell, 0.0, cell]:
			var x: float = p.x + side.x * s * cell - side.y * t
			var z: float = p.z + side.y * s * cell + side.x * t
			var k := _index(x, z)
			if data[k * 2] > y:
				data[k * 2] = maxf(maxf(y, floor_y[k]), data[k * 2] - amount)
				@warning_ignore("integer_division")
				_mark(k % nx, k % nx, k / nx, k / nx)
	_dirty = true


## Оползание вокруг машины. За тик обрабатывается несколько рядов, чтобы не грузить кадр.
func relax_around(p: Vector3, rows := 3) -> void:
	const HX := 3.0
	const HZ := 4.5
	var i0 := maxi(int((p.x - HX - origin.x) / cell), 0)
	var i1 := mini(int((p.x + HX - origin.x) / cell), nx - 2)
	var j0 := maxi(int((p.z - HZ - origin.y) / cell), 0)
	var j1 := mini(int((p.z + HZ - origin.y) / cell), nz - 2)
	if i1 <= i0 or j1 <= j0:
		return
	for _r in rows:
		_relax_row += 1
		if _relax_row < j0 or _relax_row > j1:
			_relax_row = j0
		var base := _relax_row * nx
		var moved := false
		for i in range(i0, i1 + 1):
			var k := base + i
			var wet := data[k * 2 + 1]
			if wet < 0.02 and data[k * 2 + 3] < 0.02 and data[(k + nx) * 2 + 1] < 0.02:
				continue
			moved = _flow(k, k + 1, wet) or moved
			moved = _flow(k, k + nx, wet) or moved
		if moved:
			_mark(i0, i1 + 1, _relax_row, _relax_row + 1)
			_dirty = true


func _flow(a: int, b: int, wet: float) -> bool:
	var d := data[a * 2] - data[b * 2]
	if d < 0.0:
		d = -d
		var swap := a
		a = b
		b = swap
	# Круче ~45° стенка сыпется, размешанная грязь ещё и медленно растекается
	var steep := cell * (1.05 - 0.5 * wet)
	var m := maxf(d - steep, 0.0) * 0.3 + d * wet * 0.012
	m = minf(m, data[a * 2] - floor_y[a])
	if m > 0.0:
		data[a * 2] -= m
		data[b * 2] += m
		return true
	return false


# --- сеть -----------------------------------------------------------------

@warning_ignore_start("integer_division")
func _mark(i0: int, i1: int, j0: int, j1: int) -> void:
	for tz in range(j0 / TILE, j1 / TILE + 1):
		for tx in range(i0 / TILE, i1 / TILE + 1):
			var t := tz * _tiles_x + tx
			if not _queued[t]:
				_queued[t] = 1
				_queue.append(t)


## Владелец зовёт каждый тик: упаковывает пару изменившихся плиток.
## Возвращает пакет, когда его пора отправить, иначе пустой массив.
func collect(dt: float) -> PackedByteArray:
	var now := Time.get_ticks_msec() * 0.001
	for _n in 2:
		if _queue.is_empty() or now - _sent_at[_queue[0]] < SEND_EVERY:
			break
		var t := _queue[0]
		_queue.remove_at(0)
		_queued[t] = 0
		_sent_at[t] = now
		_pack_changes(t)
	_packet_age += dt
	if _packet.is_empty() or (_packet.size() < PACKET and _packet_age < 0.1):
		return PackedByteArray()
	return _flush()


func _flush() -> PackedByteArray:
	var out := _packet
	_packet = PackedByteArray()
	_packet_age = 0.0
	return out


## Плитка в пакете: номер (2 байта), маска ячеек (32), затем по 2 байта на ячейку.
func _pack_changes(t: int) -> void:
	var at := _packet.size()
	var x0 := (t % _tiles_x) * TILE
	var z0 := (t / _tiles_x) * TILE
	var any := false
	for j in range(z0, mini(z0 + TILE, nz)):
		for i in range(x0, mini(x0 + TILE, nx)):
			var k := j * nx + i
			if absf(data[k * 2] - _sent[k * 2]) < 0.004 and absf(data[k * 2 + 1] - _sent[k * 2 + 1]) < 0.04:
				continue
			if not any:
				any = true
				_open_tile(_packet, t)
			_put_cell(_packet, at, (j - z0) * TILE + i - x0, k, data)
			# Запоминаем ровно то, что получат остальные, с округлением
			_sent[k * 2] = floor_y[k] + _packet[-2] * STEP_Y
			_sent[k * 2 + 1] = _packet[-1] / 255.0
	if any:
		_touched[t] = 1


func _open_tile(to: PackedByteArray, t: int) -> void:
	var at := to.size()
	to.resize(at + 34)
	to.encode_u16(at, t)


func _put_cell(to: PackedByteArray, at: int, bit: int, k: int, from: PackedFloat32Array) -> void:
	to[at + 2 + (bit >> 3)] |= 1 << (bit & 7)
	to.append(clampi(roundi((from[k * 2] - floor_y[k]) / STEP_Y), 0, 255))
	to.append(clampi(roundi(from[k * 2 + 1] * 255.0), 0, 255))


func touched_tiles() -> PackedInt32Array:
	var out := PackedInt32Array()
	for t in _touched.size():
		if _touched[t]:
			out.append(t)
	return out


## Пакет для опоздавшего: берёт плитки с конца списка, пока пакет не наполнится.
func snapshot(tiles: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	while not tiles.is_empty() and out.size() < PACKET:
		var t := tiles[-1]
		tiles.remove_at(tiles.size() - 1)
		var at := out.size()
		_open_tile(out, t)
		var x0 := (t % _tiles_x) * TILE
		var z0 := (t / _tiles_x) * TILE
		for j in range(z0, mini(z0 + TILE, nz)):
			for i in range(x0, mini(x0 + TILE, nx)):
				var k := j * nx + i
				if _sent[k * 2] != rest_y[k] or _sent[k * 2 + 1] != 0.0:
					_put_cell(out, at, (j - z0) * TILE + i - x0, k, _sent)
	return out


## Принимает пакет от владельца.
func apply(bytes: PackedByteArray) -> void:
	var at := 0
	while at + 34 <= bytes.size():
		var t := bytes.decode_u16(at)
		var mask := at + 2
		at += 34
		if t >= _touched.size():
			return
		_touched[t] = 1
		var x0 := (t % _tiles_x) * TILE
		var z0 := (t / _tiles_x) * TILE
		for bit in TILE * TILE:
			if not bytes[mask + (bit >> 3)] & (1 << (bit & 7)):
				continue
			if at + 2 > bytes.size():
				return
			var k := (z0 + (bit >> 4)) * nx + x0 + (bit & 15)
			if k * 2 + 1 < data.size():
				var h := floor_y[k] + bytes[at] * STEP_Y
				var c := bytes[at + 1] / 255.0
				data[k * 2] = h
				data[k * 2 + 1] = c
				_sent[k * 2] = h
				_sent[k * 2 + 1] = c
			at += 2
	_dirty = true
@warning_ignore_restore("integer_division")


# --- картинка -------------------------------------------------------------

func _process(_dt: float) -> void:
	if _dirty:
		_dirty = false
		_image.set_data(nx, nz, false, Image.FORMAT_RGF, data.to_byte_array())
		_texture.update(_image)


func _build_view() -> void:
	_image = Image.create_from_data(nx, nz, false, Image.FORMAT_RGF, data.to_byte_array())
	_texture = ImageTexture.create_from_image(_image)
	var floor_image := Image.create_from_data(nx, nz, false, Image.FORMAT_RF, floor_y.to_byte_array())

	var mesh := PlaneMesh.new()
	mesh.size = Vector2(nx - 1, nz - 1) * cell
	mesh.subdivide_width = nx - 2
	mesh.subdivide_depth = nz - 2
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/mud.gdshader")
	mat.set_shader_parameter("field", _texture)
	mat.set_shader_parameter("floor_map", ImageTexture.create_from_image(floor_image))
	mat.set_shader_parameter("cell", cell)
	mat.set_shader_parameter("water_level", water_level)
	if Gfx.ultra:
		mat.set_shader_parameter("gain", 1.3)
	mesh.material = mat
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.top_level = true
	view.custom_aabb = AABB(Vector3(-size.x * 0.5, -2, -size.y * 0.5), Vector3(size.x, 4, size.y))
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.visibility_range_end = SEEN + size.length() * 0.5
	add_child(view)
	view.global_position = Vector3(origin.x + (nx - 1) * cell * 0.5, 0, origin.y + (nz - 1) * cell * 0.5)

	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	var wm := ShaderMaterial.new()
	wm.shader = preload("res://world/puddle.gdshader")
	wm.set_shader_parameter("field", _texture)
	plane.material = wm
	water.mesh = plane
	water.top_level = true
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.visibility_range_end = view.visibility_range_end
	add_child(water)
	water.global_position = Vector3(global_position.x, water_level, global_position.z)
