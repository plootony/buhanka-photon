class_name PartLook
extends RefCounted
## Вид детали по её износу: ржавчина, царапины, пятна, шлифовка, шпаклёвка и цвет краски — одно целое число look.
## Идеальная деталь (0) рисуется обычными материалами модели. У изношенной на тех же поверхностях стоят материалы износа:
## они уже лежат в модели (метаданные wear меша, tools/extract_model.gd), уровни у каждой детали свои.

const ZONES := 5
const MAX := 15 ## Наибольший уровень ржавчины, царапин и пятен

const ZONE_NAMES: Array[StringName] = [&"front", &"left", &"right", &"back", &"roof"]

## Краски из баллончика; 0 — заводской вишнёвый, его задаёт сама модель.
const PAINTS: Array[Color] = [
	Color(0.325, 0.075, 0.125), Color(0.84, 0.83, 0.79), Color(0.58, 0.60, 0.60), Color(0.72, 0.64, 0.47),
	Color(0.80, 0.58, 0.12), Color(0.75, 0.31, 0.08), Color(0.56, 0.09, 0.07), Color(0.30, 0.06, 0.08),
	Color(0.47, 0.62, 0.70), Color(0.13, 0.29, 0.50), Color(0.08, 0.13, 0.26), Color(0.44, 0.56, 0.44),
	Color(0.10, 0.23, 0.14), Color(0.30, 0.20, 0.13), Color(0.27, 0.28, 0.30), Color(0.055, 0.055, 0.06),
]


static func pack(rust_: int, scuff_: int, stain_: int, prep_ := 0, paint_ := 0) -> int:
	return clampi(rust_, 0, MAX) | clampi(scuff_, 0, MAX) << 4 | clampi(stain_, 0, MAX) << 8 | clampi(prep_, 0, 2) << 12 | clampi(paint_, 0, 15) << 14


static func rust(look: int) -> int:
	return look & 15


static func scuff(look: int) -> int:
	return look >> 4 & 15


static func stain(look: int) -> int:
	return look >> 8 & 15


static func prep(look: int) -> int:
	return look >> 12 & 3


static func paint(look: int) -> int:
	return look >> 14 & 15


## Показать износ: одно число у обычной детали, пять у кузова (ZONE_NAMES). Вызывать можно каждый кадр: то же значение ничего не стоит.
static func apply(mesh: MeshInstance3D, looks: PackedInt32Array) -> void:
	if mesh.mesh == null or looks.is_empty():
		return
	var shown: Array = mesh.get_meta(&"look", [])
	if shown.size() == 2 and shown[0] == mesh.mesh and shown[1] == looks:
		return
	mesh.set_meta(&"look", [mesh.mesh, looks.duplicate()])
	mesh.set_instance_shader_parameter(&"at", mesh.mesh.get_meta(&"at", Vector3.ZERO))  # вид детали не зависит от того, где она: на машине, в руках, на земле
	var worn := false
	for look in looks:
		worn = worn or look != 0
	var wear: Array = mesh.mesh.get_meta(&"wear", [])
	for s in wear.size():
		if wear[s]:
			mesh.set_surface_override_material(s, wear[s] if worn else null)
	if not worn:
		_warm(mesh, wear)
		return
	for zone in ZONES:
		var look := looks[zone if looks.size() == ZONES else 0]
		mesh.set_instance_shader_parameter("look_" + ZONE_NAMES[zone], Vector4(rust(look), scuff(look), stain(look), prep(look) * MAX) / MAX)
		var color := PAINTS[paint(look)].srgb_to_linear()
		mesh.set_instance_shader_parameter("tint_" + ZONE_NAMES[zone], Vector4(color.r, color.g, color.b, 0.0 if paint(look) == 0 else 1.0))


static var _warmed := {}

## Шейдер износа собирается при первом показе, без этого игра замирала на полсекунды и дольше, когда на целую машину ставили ржавую деталь.
## Поэтому первая же целая деталь с таким шейдером три кадра рисуется им с нулевым износом: вид тот же, а сборка попадает на загрузку.
static func _warm(mesh: MeshInstance3D, wear: Array) -> void:
	if DisplayServer.get_name() == "headless" or not mesh.is_visible_in_tree():
		return
	var fresh := false
	for m: ShaderMaterial in wear:
		if m and not _warmed.has(m.shader):
			_warmed[m.shader] = true
			fresh = true
	if not fresh:
		return
	mesh.extra_cull_margin = 10000.0  # рисуется, даже если камера смотрит в другую сторону
	for zone in ZONE_NAMES:
		mesh.set_instance_shader_parameter("look_" + zone, Vector4.ZERO)
		mesh.set_instance_shader_parameter("tint_" + zone, Vector4.ZERO)
	for s in wear.size():
		if wear[s]:
			mesh.set_surface_override_material(s, wear[s])
	for i in 3:
		await RenderingServer.frame_post_draw
	if not is_instance_valid(mesh):
		return
	mesh.extra_cull_margin = 0.0
	var shown: Array = mesh.get_meta(&"look", [])
	if shown.size() == 2 and shown[0] == mesh.mesh and Array(shown[1]).all(func(look: int) -> bool: return look == 0):
		for s in wear.size():
			if wear[s]:
				mesh.set_surface_override_material(s, null)
