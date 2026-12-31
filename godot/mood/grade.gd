class_name MoodGrade
extends RefCounted
## Ручки цветокора: сдвиги поверх таблиц atmosphere.gd, наборы, сохранение. Панель — mood/panel.gd (F1).

signal changed

## ключ: [подпись, от, до, ноль]. Где ноль равен 1 — это множитель к таблице.
const KNOBS := {
	brightness = ["Яркость", -1.5, 1.5, 0.0], # ступени экспозиции
	contrast = ["Контраст", -0.5, 0.5, 0.0],
	saturation = ["Насыщенность", 0.0, 2.0, 1.0],
	warmth = ["Теплота", -1.0, 1.0, 0.0],
	tint = ["Оттенок", -1.0, 1.0, 0.0],
	shadows = ["Глубина теней", -0.5, 0.8, 0.0],
	lights = ["Света", -1.0, 1.0, 0.0],
	fog = ["Туман", 0.0, 3.0, 1.0],
	gloom = ["Облака, мрак", 0.0, 2.0, 1.0],
	sun = ["Сила солнца", 0.0, 3.0, 1.0],
	glow = ["Свечение", 0.0, 3.0, 1.0],
	vignette = ["Виньетка", 0.0, 4.0, 1.0],
	grain = ["Зерно", 0.0, 4.0, 1.0],
	blur = ["Смаз", 0.0, 2.0, 1.0],
	wetness = ["Сырость", 0.0, 1.0, 1.0],
	shine = ["Отражения машины", 0.0, 2.0, 1.0],
}
## Цвет теней и светов: подпись, прибавка к теням, прибавка к светам, образец на кнопке
const TINTS: Array[Array] = [
	["без цвета", Vector3.ZERO, Vector3.ZERO, Color(0.5, 0.5, 0.5)],
	["синий", Vector3(-0.012, 0.0, 0.026), Vector3(-0.055, 0.0, 0.070), Color(0.30, 0.42, 0.66)],
	["зелёный", Vector3(-0.010, 0.012, 0.0), Vector3(-0.045, 0.030, -0.030), Color(0.33, 0.52, 0.38)],
	["сиреневый", Vector3(0.012, -0.006, 0.018), Vector3(0.038, -0.030, 0.045), Color(0.52, 0.38, 0.60)],
	["охра", Vector3(0.018, 0.006, -0.010), Vector3(0.060, 0.015, -0.070), Color(0.70, 0.52, 0.28)],
]
const PRESETS := {
	"Мрачный": {},
	"Как на кадрах": {old = 1.0},
	"Почти чёрно-белый": {saturation = 0.18, contrast = 0.10, grain = 1.6, sun = 0.8},
	"Холодный": {warmth = -0.42, saturation = 0.9, shadow_tint = 1, sun = 0.6, fog = 1.25, brightness = -0.1},
}
const FILE := "user://grade.cfg"
const SIZE := 33
const LUMA := Vector3(0.2126, 0.7152, 0.0722)

var values := defaults()
var plain := false: ## Показать без цветокора
	set(v):
		plain = v
		changed.emit()
var lut: Texture3D = Texture3DRD.new() if Gfx.ultra else ImageTexture3D.new()

var _rd: RenderingDevice
var _shader: RID
var _pipe: RID
var _tex: RID
var _set: RID
var _sent := PackedByteArray()


func _init() -> void:
	if Gfx.ultra:
		RenderingServer.call_on_render_thread(_setup)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		lut.texture_rd_rid = RID()
		for r: RID in [_tex, _shader]: # остальное уходит вместе с ними
			if r.is_valid():
				_rd.free_rid(r)


static func defaults() -> Dictionary:
	var d := {old = 0.0, shadow_tint = 0, light_tint = 0}
	for k: String in KNOBS:
		d[k] = KNOBS[k][3]
	return d


static func preset(name: String) -> Dictionary:
	return defaults().merged(PRESETS[name], true)


func put(key: String, value: Variant) -> void:
	values[key] = value
	changed.emit()


## Между двумя наборами: плавный переход по кнопке.
func blend(from: Dictionary, to: Dictionary, k: float) -> void:
	for key: String in to:
		values[key] = lerpf(from[key], to[key], k) if to[key] is float else to[key]
	changed.emit()


func save(path := FILE) -> Error:
	var f := ConfigFile.new()
	for k: String in values:
		f.set_value("grade", k, values[k])
	return f.save(path)


func restore(path := FILE) -> bool:
	var f := ConfigFile.new()
	if f.load(path) != OK:
		return false
	var base := defaults()
	for k: String in base:
		var v: Variant = f.get_value("grade", k, base[k])
		if not (v is float or v is int):
			continue
		if base[k] is int:
			values[k] = clampi(int(v), 0, TINTS.size() - 1)
		elif KNOBS.has(k):
			values[k] = clampf(v, KNOBS[k][1], KNOBS[k][2])
		else:
			values[k] = clampf(v, 0.0, 1.0)
	changed.emit()
	return true


## Строка для пересылки: только то, что сдвинуто.
func as_text(time: float) -> String:
	var parts := PackedStringArray(["time=%.2f" % time])
	var base := defaults()
	for k: String in values:
		if not is_equal_approx(values[k], base[k]):
			parts.append(("%s=%d" if values[k] is int else "%s=%.3f") % [k, values[k]])
	return "D2L цвет: " + (", ".join(parts))


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	_shader = _rd.shader_create_from_spirv((load("res://mood/grade.glsl") as RDShaderFile).get_spirv())
	_pipe = _rd.compute_pipeline_create(_shader)
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.width = SIZE
	f.height = SIZE
	f.depth = SIZE
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_tex = _rd.texture_create(f, RDTextureView.new())
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(_tex)
	_set = _rd.uniform_set_create([u], _shader, 0)
	lut.texture_rd_rid = _tex


## Пересчитать таблицу, если числа другие.
func bake() -> void:
	var v := values
	var s: Vector3 = TINTS[v.shadow_tint][1]
	var l: Vector3 = TINTS[v.light_tint][2]
	var push := PackedFloat32Array([s.x, s.y, s.z, v.shadows, l.x, l.y, l.z, v.lights,
		pow(2.0, v.contrast * 1.4), v.saturation, v.warmth, v.tint, v.old, 0.0 if plain else 1.0, 0, 0]).to_byte_array()
	if push != _sent:
		_sent = push
		if not Gfx.ultra:
			_bake_simple()
			return
		RenderingServer.call_on_render_thread(_run.bind(push))


## Potato: вычислительных шейдеров нет, таблица поменьше считается здесь. Формула та же, что в grade.glsl, без набора «Как на кадрах».
func _bake_simple() -> void:
	const N := 17
	var v := values
	var gain := Vector3(1.0 + 0.30 * v.warmth + 0.12 * v.tint, 1.0 - 0.16 * v.tint, 1.0 - 0.34 * v.warmth + 0.12 * v.tint)
	gain /= gain.dot(LUMA)
	var dark: Vector3 = TINTS[v.shadow_tint][1]
	var light: Vector3 = TINTS[v.light_tint][2]
	var k := pow(2.0, v.contrast * 1.4)
	var layers: Array[Image] = []
	for b in N:
		var img := Image.create_empty(N, N, false, Image.FORMAT_RGB8)
		for g in N:
			for r in N:
				var c := Vector3(r, g, b) / (N - 1.0)
				if not plain:
					c = _film(c)
					for i in 3:
						c[i] = _bend(clampf(pow(pow(maxf(c[i], 0.0), 2.2) * gain[i], 1.0 / 2.2), 0.0, 1.0), k)
					var l := c.dot(LUMA)
					c *= pow(minf((l + 0.04) / 0.42, 1.0), v.shadows)
					c *= 1.0 + v.lights * 0.45 * smoothstep(0.16, 0.60, l)
					l = c.dot(LUMA)
					c = Vector3(l, l, l).lerp(c, v.saturation)
					c += dark * pow(1.0 - minf(l, 1.0), 4.0) * smoothstep(-0.05, 0.12, l) + light * smoothstep(0.14, 0.55, l)
				img.set_pixel(r, g, Color(c.x, c.y, c.z).clamp())
		layers.append(img)
	var t := lut as ImageTexture3D
	if t.get_depth() == N:
		t.update(layers)
	else:
		t.create(Image.FORMAT_RGB8, N, N, N, false, layers)


func _film(c: Vector3) -> Vector3:
	c = c.lerp(c * c * (Vector3.ONE * 3.0 - 2.0 * c), 0.22)
	for i in 3:
		var over := maxf(c[i] - 0.62, 0.0)
		c[i] = minf(c[i], 0.62) + over / (1.0 + over * 0.9)
	var l := c.dot(LUMA)
	var top := maxf(c.x, maxf(c.y, c.z))
	var s := (top - minf(c.x, minf(c.y, c.z))) / maxf(top, 1e-3)
	var lamp := smoothstep(0.08, 0.26, c.x) * smoothstep(0.55, 0.75, s) * smoothstep(0.24, 0.12, absf(c.y - c.z) / maxf(c.x, 1e-3))
	c = Vector3(l, l, l).lerp(c, lerpf(lerpf(1.0, 0.70, smoothstep(0.25, 0.85, s)), 1.0, lamp) * lerpf(1.0, 0.72, smoothstep(0.45, 0.9, l)))
	return c * (1.0 + 0.28 * exp(-l * l / 0.022)) + Vector3(0.020, 0.022, 0.024) * pow(1.0 - l, 7.0)


func _bend(c: float, k: float) -> float:
	const MID := 0.32
	return MID * pow(c / MID, k) if c < MID else 1.0 - (1.0 - MID) * pow((1.0 - c) / (1.0 - MID), k)


func _run(push: PackedByteArray) -> void:
	if not _pipe.is_valid():
		return
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipe)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	var n := ceili(SIZE / 8.0)
	_rd.compute_list_dispatch(list, n, n, n)
	_rd.compute_list_end()
