class_name Town
extends Node3D
## Городок D2L (s 3442…3892). План и сетки делает build/plan.py; здесь только расстановка, лампы и выбор подробности.
## Подробность решает расстояние до края предмета: дома — подъезд вблизи, подъезд подальше, дом целиком; весь городок издали — одна коробочная сетка.

const DATA := "res://town/data/"
const NEAR := 58.0 ## До стольких метров подъезды и мелочь со всеми подробностями
const MIDDLE := 170.0 ## До стольких — дом по подъездам, дальше — целиком
const SMALL := 230.0 ## Дальше мелочи нет
const FAR := 640.0 ## От середины городка: дальше только силуэт
const CENTER := Vector3(90, 8.75, -3335)
const LAMP_POWER := 13.0
const RECT := Vector4(-80, -3560, 315, 450) ## Площадка: x, z, ширина, длина — как в build/plan.py
static var _mask: Image

var _wall := _material("wall")
var _glass := _material("glass")
var _ground := _material("ground")
var _plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + "plan.json"))
var _parts: Array = [] ## [узел, середина, радиус, от, до]
var _houses: Array = [] ## [середина, поворот, полразмера, узел целиком, [подъезды: [середина, вблизи, подальше]]]
var _near := Node3D.new() ## Всё, кроме силуэта
var _far := MeshInstance3D.new()
var _lights: Array[SpotLight3D] = []
var _halos := MultiMeshInstance3D.new()
var _last := Vector3.INF


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 950 # после камеры
	add_child(_near)
	_build_houses()
	_build_ground()
	_build_parts()
	_build_lamps()
	_build_solids()
	_plant()
	_plant_bushes()
	_far.mesh = _mesh("far")
	_far.material_override = _material("far")
	_far.position = Vector3(90, _plan.y - 0.03, -3335)
	_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_far)
	_build_far_lights()
	Mood.changed.connect(_light_up)
	_light_up()


## Маска городка: R асфальт, G земля, B — здесь ничего не растёт, A — свет ламп. Берёт её и трава (cover).
static func mask_image() -> Texture2D:
	return load(DATA + "mask.res")


## Дом, двор или проезд: кустам, камням и столбикам здесь не место.
static func blocks(p: Vector3) -> bool:
	if p.z > RECT.y + RECT.w or p.z < RECT.y or p.x < RECT.x or p.x > RECT.x + RECT.z:
		return false
	if _mask == null:
		_mask = mask_image().get_image()
	return _mask.get_pixel(int((p.x - RECT.x) / RECT.z * (_mask.get_width() - 1)), int((p.z - RECT.y) / RECT.w * (_mask.get_height() - 1))).b > 0.3


func _material(kind: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://town/%s.gdshader" % kind)
	match kind:
		"wall":
			m.set_shader_parameter(&"color_map", load(DATA + "color.res"))
			m.set_shader_parameter(&"bump_map", load(DATA + "bump.res"))
			m.set_shader_parameter(&"dirt_map", load(DATA + "dirt.res"))
		"glass":
			m.set_shader_parameter(&"color_map", load(DATA + "color.res"))
		"ground":
			m.set_shader_parameter(&"mask", mask_image())
			m.set_shader_parameter(&"noise", load("res://surface/tex/noise.png"))
			for k: Array in [["asphalt", "worn_asphalt"], ["dirt", "stony_dirt_path"]]:
				m.set_shader_parameter(k[0] + "_c", load("res://surface/tex/%s_c.png" % k[1]))
				m.set_shader_parameter(k[0] + "_n", load("res://surface/tex/%s_n.png" % k[1]))
			m.set_shader_parameter(&"sod_c", load("res://surface/tex/sod_c.png"))
	return m


func _mesh(name_: String) -> ArrayMesh:
	var mesh: ArrayMesh = load(DATA + name_ + ".res")
	for i in mesh.get_surface_count():
		mesh.surface_set_material(i, _glass if mesh.surface_get_name(i) == "glass" else _wall)
	return mesh


func _put(mesh: Mesh, at: Array, yaw := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = Vector3(at[0], at[1], at[2])
	m.rotation.y = deg_to_rad(yaw)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_near.add_child(m)
	return m


func _build_houses() -> void:
	var whole := {}
	for g: Dictionary in _plan.ground:
		if g.get("ground"):
			continue
		var m := _put(_mesh(g.name), g.at, g.yaw)
		var box := m.mesh.get_aabb()
		whole[g.name[2]] = [m.position, deg_to_rad(g.yaw), box.size * 0.5, m, []]
		_houses.append(whole[g.name[2]])
	for h: Dictionary in _plan.houses:
		var set_: Array = []
		for lod: float in h.lods:
			set_.append(_put(_mesh("h_%s_%d" % [h.name, lod]), h.at, h.yaw))
		if set_.size() == 1:
			set_.append(set_[0])
		var half := (set_[0].mesh as Mesh).get_aabb().get_center()
		whole[h.name[0]][4].append([set_[0].transform * half, set_[0], set_[1]])
	var shade := _put(load(DATA + "shadow.res"), [0, 0, 0])
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	# Отсечения за домами (OccluderInstance3D) нет нарочно: Embree падал при езде, а городок и так стоит меньше 0,3 мс


func _build_ground() -> void:
	_ground.set_shader_parameter(&"rect", RECT)
	var body := Yard.new()
	body.collision_mask = 0
	add_child(body)
	for g: Dictionary in _plan.ground:
		if not g.get("ground"):
			continue
		var m := _put(load(DATA + g.name + ".res"), g.at)
		m.material_override = _ground
		m.layers = Mirror.HIDDEN
		var c := CollisionShape3D.new()
		c.shape = m.mesh.create_trimesh_shape()
		c.position = m.position
		body.add_child(c)


func _build_parts() -> void:
	var wires: Array[ShaderMaterial] = []
	for r: float in [0.011, 0.02]: # толщина из build/props.py
		var mat := ShaderMaterial.new()
		mat.shader = load("res://town/wire.gdshader")
		mat.set_shader_parameter(&"radius", r)
		wires.append(mat)
	for c: Dictionary in _plan.clusters:
		for lod in 2:
			var m := _put(_mesh("%s_%d" % [c.name, lod]), c.at)
			var wire: bool = c.name.begins_with("p_wire")
			if wire:
				m.material_override = wires[lod]
				m.extra_cull_margin = 0.5
			_parts.append([m, m.position, c.radius, [-INF, NEAR][lod], [NEAR, INF if wire or c.name == "p_boiler" else SMALL][lod]])
	# Повторы — пачками по 60 м
	for k: Dictionary in _plan.many:
		var lods := 1 if k.name.begins_with("m_curb") or k.name == "m_hatch" else 2
		var cells := {}
		for t: Array in k.items:
			var key := Vector2i(floori(t[0] / 60.0), floori(t[2] / 60.0))
			if not cells.has(key):
				cells[key] = []
			cells[key].append(Transform3D(Basis.from_euler(Vector3(deg_to_rad(t[4]), deg_to_rad(t[3]), deg_to_rad(t[5]))), Vector3(t[0], t[1], t[2])))
		for list: Array in cells.values():
			var middle := Vector3.ZERO
			for t: Transform3D in list:
				middle += t.origin / list.size()
			var radius := 0.0
			for t: Transform3D in list:
				radius = maxf(radius, middle.distance_to(t.origin) + 3.0)
			for lod in lods:
				var node := Gfx.batch_at(_mesh("%s_%d" % [k.name, lod]), list)
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_near.add_child(node)
				var end := 130.0 if lods == 1 else 420.0 if k.name == "m_lamp" else 260.0
				_parts.append([node, middle, radius, [-INF, NEAR][lod], end if lod == lods - 1 else NEAR])


func _build_lamps() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = ShaderMaterial.new()
	quad.material.shader = load("res://town/halo.gdshader")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = _plan.halos.size()
	for i: int in mm.instance_count:
		var h: Array = _plan.halos[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(h[0], h[1], h[2]) - CENTER))
		mm.set_instance_custom_data(i, Color(h[3], h[4], 0, 0))
	_halos.multimesh = mm
	_halos.position = CENTER
	_halos.custom_aabb = AABB(Vector3(-160, -5, -240), Vector3(320, 40, 480))
	_halos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_halos) # видны и издали
	for p: Array in _plan.lamps:
		var l := SpotLight3D.new()
		l.position = Vector3(p[0], p[1] - 0.05, p[2])
		l.rotation.x = -PI / 2
		l.light_color = Color("#ffd3a0")
		l.spot_range = 19.0
		l.spot_angle = 68.0
		l.spot_angle_attenuation = 0.8
		l.light_specular = 0.35
		l.light_volumetric_fog_energy = 1.4
		l.distance_fade_enabled = true
		l.distance_fade_begin = 105.0
		l.distance_fade_length = 45.0
		_near.add_child(l)
		_lights.append(l)


func _build_far_lights() -> void:
	var quad := QuadMesh.new()
	quad.material = _material("far")
	quad.material.set_shader_parameter(&"lights", true)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = _plan.far_lights.size()
	for i: int in mm.instance_count:
		var p: Array = _plan.far_lights[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(p[0], p[1], p[2]) - _far.position))
		mm.set_instance_custom_data(i, Color(p[3], 0, 0, 0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.custom_aabb = AABB(Vector3(-160, -5, -240), Vector3(320, 60, 480))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_far.add_child(node)


func _light_up() -> void:
	var on := smoothstep(0.10, 0.35, Mood.night()) # как в halo.gdshader
	_halos.visible = on > 0.0
	for l in _lights:
		l.visible = on > 0.0
		l.light_energy = LAMP_POWER * on


func _build_solids() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1 | Net.LAYER_HOUSE
	body.collision_mask = 0
	add_child(body)
	for b: Array in _plan.boxes:
		var box := BoxShape3D.new()
		box.size = Vector3(b[3], b[4], b[5])
		var c := CollisionShape3D.new()
		c.shape = box
		c.position = Vector3(b[0], b[1], b[2])
		c.rotation.y = deg_to_rad(b[6])
		body.add_child(c)


## Деревья двора сажает сам лес (trees).
func _plant() -> void:
	var trees := get_node_or_null(^"../Trees")
	if trees == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var list: Array = []
	for t: Array in _plan.trees:
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * t[4])
		b.y += Vector3(rng.randfn(0.0, 0.03), 0, rng.randfn(0.0, 0.03))
		list.append([t[0], Transform3D(b, Vector3(t[1], t[2] - 0.05, t[3]))])
	trees.plant(list)


## Голые кусты палисадников, вдоль заборов и тротуара — модели напочвенного покрова (cover).
func _plant_bushes() -> void:
	var cover := get_node_or_null(^"../Cover")
	if cover == null:
		return
	var set_: Scatter = cover._scatter(30.0, 230.0, 0.0, Mirror.HIDDEN)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for b: Array in _plan.bushes:
		var p := Vector3(b[0], 0, b[1])
		p.y = Land.height(p.x, p.z) - 0.05
		if not blocks(p):
			set_.put(int(b[2]), Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * b[3]), p))
	var leaf := [["5c482c", "3e3020"], ["54402c", "382820"], ["5a4a2c", "40331e"]]
	var kinds := []
	for k in 6:
		kinds.append([cover._levels("bush_%d" % k), cover._material("plant", {leaf_a = Color(leaf[k % 3][0]), leaf_b = Color(leaf[k % 3][1])})])
	set_.build(kinds)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_squared_to(_last) < 1.0:
		return
	_last = camera.global_position
	var away := _last.distance_to(CENTER)
	var inside := away < FAR
	_far.visible = not inside
	_near.visible = inside
	if not inside:
		return
	for h: Array in _houses:
		var q := (_last - (h[0] as Vector3)).rotated(Vector3.UP, -h[1]).abs() - (h[2] as Vector3) * Vector3(1, 2, 1)
		var parts := q.max(Vector3.ZERO).length() < MIDDLE
		h[3].visible = not parts
		for s: Array in h[4]:
			var close := parts and _last.distance_to(s[0]) < NEAR + 12.0
			s[1].visible = close
			s[2].visible = parts if s[1] == s[2] else parts and not close
	for p: Array in _parts:
		var d := _last.distance_to(p[1]) - p[2] as float
		p[0].visible = d >= p[3] and d < p[4]


class Yard extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return Vector2(0.75, 0.025)
