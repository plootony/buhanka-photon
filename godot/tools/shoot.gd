extends Node3D
## Снимки машины для сравнения «до» и «после»: кузов, днище, колёса во всех состояниях, салон, кабина, кожух, двери.
## Нужен рендер, поэтому в окне, не headless. Режим графики — какой выбран в игре (override.cfg).
##   godot --path godot --resolution 1280x720 tools/shoot.tscn -- <папка> [начало имени снимка ...]
## Ещё печатает треугольники и уровни LOD каждого меша. Игру не меняет, сеть не нужна.

const GROUND_Y := 0.0
const STAND := 0.051  ## Высота корня машины, когда целые колёса радиусом 0,372 стоят на земле
const FLAT_DROP := 0.055  ## Насколько ниже ступица спущенного колеса

var car: Bukhanka
var cam := Camera3D.new()
var out := "user://shots"
var only: PackedStringArray = []


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
		only = args.slice(1)
	DirAccess.make_dir_recursive_absolute(out)
	_world()
	car = load("res://vehicle/bukhanka.tscn").instantiate()
	add_child(car)
	car.freeze = true
	car.set_physics_process(false)
	car.get_node("MudEffects").set_physics_process(false)
	add_child(cam)
	cam.near = 0.03
	cam.current = true
	_shoot.call_deferred()


func _world() -> void:
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(0.3, 0.45, 0.65)
	sky.sky_horizon_color = Color(0.72, 0.77, 0.8)
	sky.ground_horizon_color = Color(0.72, 0.77, 0.8)
	sky.ground_bottom_color = Color(0.25, 0.25, 0.2)
	var env := Environment.new()  # как в game/polygon.tscn
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1, 0.95, 0.86)
	sun.light_energy = 1.5
	sun.basis = Basis.from_euler(Vector3(-0.75, 0.7, 0))
	add_child(sun)
	Gfx.setup_world(env, sun)
	var ground := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = GROUND_Y - 0.5
	ground.add_child(shape)
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.4, 0.34)
	mat.roughness = 0.95
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	ground.add_child(mi)
	add_child(ground)


## Состояние машины: двери и кожух (биты net_doors), состояние каждого колеса, грязь, крен, высота.
func pose(doors := 0, tire := UazBody.Tire.OK, dirt := 0.0, on_side := false) -> void:
	car.net_doors = doors
	var tires := 0
	var parts := car.ALL_PARTS
	for i in 4:
		if tire == UazBody.Tire.NONE:
			parts &= ~(1 << (Bukhanka.Part.WHEEL_FL + i))
		else:
			tires |= int(tire) << (i * 8)
	car.net_tires = tires
	car.net_parts = parts
	car._apply_parts()
	car.travel = PackedFloat32Array([0, 0, 0, 0])
	var y := STAND - (FLAT_DROP if tire == UazBody.Tire.FLAT else 0.155 if tire == UazBody.Tire.RIM else 0.0)
	car.transform = Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(1.2, 1.0, 0)) if on_side else Transform3D(Basis.IDENTITY, Vector3(0, y, 0))
	if tire == UazBody.Tire.NONE and not on_side:
		car.position.y = 0.30  # как на подставках: ступицы видно
	var mud := car.get_node("MudEffects")
	for m: ShaderMaterial in mud._body_mat + mud._wheel_mat + mud._hub_mat:
		mud.show_dirt(m, dirt)


## Снимок. from, to — в осях машины (x влево, y вверх, z вперёд), если машина не на боку.
func snap(shot: String, from: Vector3, to: Vector3, fov := 50.0, in_car := true) -> void:
	if not only.is_empty() and not Array(only).any(func(p: String) -> bool: return shot.begins_with(p)):
		return
	var t := car.global_transform if in_car else Transform3D.IDENTITY
	cam.fov = fov
	cam.global_position = t * from
	cam.look_at(t * to, Vector3.UP if absf((t * to - t * from).normalized().y) < 0.99 else Vector3.BACK)
	for i in 45:  # двери доезжают, спущенные шины и тени успокаиваются
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_tree().root.get_texture().get_image().save_png(out.path_join(shot + ".png"))
	print("SHOT ", shot, " err=", err, " ", get_tree().root.get_texture().get_size())


func _shoot() -> void:
	_report()
	Engine.max_fps = 0
	pose()
	await snap("body_front34", Vector3(3.4, 1.7, 5.0), Vector3(0.1, 0.95, 0.2))
	await snap("body_side_left", Vector3(6.4, 1.2, 0.0), Vector3(0, 1.0, 0.0), 45)
	await snap("body_side_right", Vector3(-6.4, 1.2, 0.0), Vector3(0, 1.0, 0.0), 45)
	await snap("body_rear34", Vector3(-3.3, 1.7, -5.2), Vector3(0, 0.95, -0.3))
	await snap("body_front", Vector3(0, 1.1, 5.6), Vector3(0, 1.0, 0), 40)
	await snap("body_rear", Vector3(0, 1.1, -5.6), Vector3(0, 1.0, 0), 40)
	await snap("body_top", Vector3(2.2, 4.8, -2.6), Vector3(0, 1.6, -0.1))
	await snap("body_front_close", Vector3(1.25, 1.25, 3.3), Vector3(0.3, 0.8, 1.9))
	await snap("body_rear_close", Vector3(1.35, 1.2, -3.5), Vector3(0.35, 0.8, -2.2))
	await snap("body_side_close", Vector3(2.4, 1.35, 0.4), Vector3(0.9, 1.0, -0.6))
	pose(0, UazBody.Tire.OK, 0.75)
	await snap("body_dirt_front34", Vector3(3.4, 1.7, 5.0), Vector3(0.1, 0.95, 0.2))
	await snap("body_dirt_rear34", Vector3(-3.3, 1.7, -5.2), Vector3(0, 0.95, -0.3))
	pose(0, UazBody.Tire.OK, 0.0, true)  # левым бортом вверх: днище смотрит на −x мира… камера — в мировых осях
	var c := car.global_position
	var bottom := car.global_basis * Vector3.DOWN
	await snap("under_all", c + bottom * 4.2 + Vector3(0, 0.9, 0), c + bottom * 0.1, 60, false)
	await snap("under_front", c + bottom * 2.0 + Vector3(0, 0.4, 2.0), c + Vector3(0, 0.0, 1.1), 55, false)
	await snap("under_mid", c + bottom * 1.9 + Vector3(0, 0.4, 0.0), c + Vector3(0, 0.0, 0.0), 60, false)
	await snap("under_rear", c + bottom * 2.0 + Vector3(0, 0.4, -2.0), c + Vector3(0, 0.0, -1.1), 55, false)
	await _wheels()
	pose()
	await snap("salon_from_rear", Vector3(0.0, 1.55, -2.1), Vector3(0, 1.15, 0.4), 80)
	await snap("salon_to_rear", Vector3(0.0, 1.55, 0.05), Vector3(0, 1.1, -2.2), 80)
	await snap("salon_ceiling", Vector3(0.0, 1.0, -1.7), Vector3(0, 1.9, -0.5), 80)
	await snap("cabin_driver", Vector3(0.6, 1.6, 0.98), Vector3(0.45, 1.25, 2.2), 75)
	await snap("cabin_passenger", Vector3(-0.6, 1.6, 0.9), Vector3(0.4, 1.05, 1.7), 75)
	pose(1 << 5)
	await snap("hood_open", Vector3(-0.45, 1.65, 1.45), Vector3(0.05, 0.75, 0.95), 75)
	await snap("hood_open_front", Vector3(0.5, 1.55, 1.5), Vector3(0, 0.75, 0.9), 75)
	pose(31)
	await snap("doors_front_left", Vector3(3.2, 1.4, 2.6), Vector3(0.6, 0.95, 1.1))
	await snap("doors_front_right", Vector3(-3.4, 1.4, 2.4), Vector3(-0.6, 0.95, 0.5))
	await snap("door_inside_left", Vector3(1.8, 1.15, 0.3), Vector3(1.4, 0.85, 1.8), 60)  # обивка открытой двери и вырез под арку
	await snap("doors_rear", Vector3(1.4, 1.5, -5.0), Vector3(0, 0.95, -1.8))
	await snap("doors_side", Vector3(-3.0, 1.3, -1.2), Vector3(-0.6, 0.95, -0.4))
	pose()
	await snap("gap_front_left", Vector3(2.3, 1.2, 1.6), Vector3(0.9, 1.0, 1.2))
	await snap("door_corner_left", Vector3(1.6, 1.35, 2.3), Vector3(0.97, 1.2, 1.55), 50)  # обивка не выходит сквозь борт у петли
	await snap("pillar_left", Vector3(2.3, 1.6, 1.5), Vector3(0.6, 1.4, 1.35), 50)  # стойка между лобовым и дверным стеклом
	await snap("pillar_right", Vector3(-2.3, 1.6, 1.5), Vector3(-0.6, 1.4, 1.35), 50)
	await snap("pillar_front", Vector3(1.5, 1.6, 3.2), Vector3(0.5, 1.4, 1.5), 45)
	await snap("pillar_inside", Vector3(0.1, 1.55, 0.75), Vector3(0.85, 1.4, 1.6), 75)
	await snap("gap_front_right", Vector3(-2.3, 1.2, 1.6), Vector3(-0.9, 1.0, 1.2))
	await snap("gap_side", Vector3(-2.6, 1.1, -0.3), Vector3(-0.9, 1.0, -0.3))
	await snap("gap_rear", Vector3(0, 1.2, -4.0), Vector3(0, 1.15, -2.2), 45)
	get_tree().quit()


func _wheels() -> void:
	var states := {"ok": UazBody.Tire.OK, "flat": UazBody.Tire.FLAT, "rim": UazBody.Tire.RIM, "none": UazBody.Tire.NONE}
	var spots := {"FL": Vector3(1, 0.32, 1.09), "FR": Vector3(-1, 0.32, 1.09), "RL": Vector3(1, 0.32, -1.21), "RR": Vector3(-1, 0.32, -1.21)}
	for state: String in states:
		for dirt: float in [0.0, 0.7]:
			pose(0, states[state], dirt)
			for spot: String in spots:
				var at: Vector3 = spots[spot]
				var side := signf(at.x)
				var tag := "wheel_%s_%s%s" % [state, spot, "_dirt" if dirt > 0.0 else ""]
				await snap(tag, at + Vector3(side * 0.95, 0.22, 0.5), Vector3(side * 0.75, 0.32, at.z), 50)
	pose()  # внутренняя боковина и тормоз: из-под машины
	await snap("wheel_inner_FL", Vector3(-0.1, 0.12, 0.3), Vector3(0.7, 0.3, 1.09), 55)
	await snap("wheel_inner_RL", Vector3(-0.1, 0.12, -0.35), Vector3(0.7, 0.3, -1.21), 55)
	await snap("wheel_tread", Vector3(1.1, 0.35, 2.2), Vector3(0.75, 0.3, 1.2), 35)


## Треугольники и уровни LOD у показанных мешей.
func _report() -> void:
	var total := 0
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var tris := 0
		var lods: Array = []
		for s in mi.mesh.get_surface_count():
			var d := RenderingServer.mesh_get_surface(mi.mesh.get_rid(), s)
			tris += int(d.get("index_count", d["vertex_count"])) / 3
			lods.append((d.get("lods", []) as Array).size())
		total += tris
		print("MESH %-34s %7d tris  lods %s  %s" % [car.get_path_to(mi), tris, lods, mi.mesh.get_aabb().size.snappedf(0.001)])
	print("MESH TOTAL ultra=%s %d" % [Gfx.ultra, total])
