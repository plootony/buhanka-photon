extends Node
## Снимки игры на дороге: локальный тест, за рулём игрок, машина едет сама.
##   godot --path godot res://tools/road_shots.tscn -- <папка> [ключ=значение ...] [--fps]
## Ключи: places=1,2,3,4,5 (места Places); s=1200,1300 time=0..6 (свои точки; 0 вечер, 1 сумерки, 2 ночь, 3 рассвет, 4 утро, 5 день); clear=1 — ясно (вместе с time=5); kmh=50 (0 — стоит); ride=2.5 (с езды до снимка);
## view=chase (своя камера за машиной, как в проекте атмосферы) | eyes (глаза водителя) | third (камера игры за спиной) | walk (пешком сзади машины, стоит)
## | menu (меню при запуске, один снимок)
## | x,y,z,tx,ty,tz (камера и цель в осях машины: +Z вперёд, +X левый борт); look=ржавчина,царапины,пятна (0–15 всем деталям);
## beam=0|1|2|3 огни: нет, фары, дальний, габариты; turn=left|right|both; stop=1 тормозит; dome=1 свет в салоне;
## pitch, yaw — взгляд игрока от носа машины, °; steer=-1..1 руль на стоящей машине; seat=0..3 где сидит; gear=-1 задний ход, стоя; map=polygon — стоя на полигоне, places не нужны; doors=биты net_doors; fov=55; frames=12 — ещё столько кадров подряд; name=имя файла;
## to=3,4,5,0 — после снимка плавно идти к этим временам (clear — ясный день), кадр каждые 0,25 с; panel=1 — с открытой панелью F1; preset="Как на кадрах" — набор цветокора;
## tires=0,2 — спустить эти колёса;
## set=shadows:0,water:1 — ручки настроек (autoload/prefs.gd: TABLE).

var opt := {places = "", s = "", time = "", clear = "0", kmh = "50", ride = "2.5", view = "chase", look = "", beam = "1", turn = "", stop = "", dome = "", pitch = "", yaw = "", steer = "0", tires = "", seat = "0", gear = "", map = "road", doors = "", fov = "55", frames = "0", to = "", panel = "", preset = "", name = "", set = ""}
var bus: Bukhanka
var pilot := RoadPilot.new()
var riding := false
var _cam := Camera3D.new()
var _left := 0.0 ## До снимка, с


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args else "shots"
	for a in args.slice(1):
		var p := a.split("=")
		if p.size() == 2:
			opt[p[0]] = p[1]
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0 # в potato стоит предел 60
	for it in (opt.set as String).split(",", false):
		Prefs.put(it.get_slice(":", 0), str_to_var(it.get_slice(":", 1)))
	var main: Node = load("res://game/%s.tscn" % opt.map).instantiate()
	add_child(main)
	if opt.view == "menu":
		await get_tree().create_timer(3.0).timeout
		await _snap("%s/%smenu.png" % [out, opt.name])
		get_tree().quit()
		return
	Net.start_local("")
	for i in 5:
		await get_tree().physics_frame
	bus = get_tree().get_first_node_in_group(&"vehicles")
	var player: NetPlayer = Net.local_player
	player.request_seat(bus, int(opt.seat))
	var left := 240
	while player.net_seat != int(opt.seat) and left > 0: # дверь закрыта — садимся минуя её
		left -= 1
		if left == 200:
			bus.net_doors |= 31
			player.request_seat(bus, int(opt.seat))
		await get_tree().physics_frame
	bus.net_doors = int(opt.doors)
	bus.engine_on = true
	bus.handbrake = 0.0
	for it in (opt.tires as String).split(",", false):
		bus._set_tire(int(it), UazBody.Tire.FLAT)
	if opt.look != "":
		var l: PackedStringArray = opt.look.split(",")
		for i in bus.net_looks.size():
			bus.net_looks[i] = PartLook.pack(int(l[0]), int(l[1]), int(l[2]))
	bus.net_lights = [0, 2, 2 | CarLights.HIGH_BEAM, 1][int(opt.beam)] | {left = CarLights.LEFT, right = CarLights.RIGHT, both = CarLights.HAZARD}.get(opt.turn, 0)
	if opt.dome != "":
		bus.net_doors |= 1 << Bukhanka.DOME
	add_child(_cam)
	_cam.far = 4000.0
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_cam.fov = float(opt.fov)
	process_priority = 500
	var spots: Array[Dictionary] = []
	for n in (opt.places as String).split(",", false):
		spots.append(Places.ALL[int(n) - 1])
	for s in (opt.s as String).split(",", false):
		spots.append({ref = s, s = float(s), time = 0.0})
	if spots.is_empty():
		spots = Places.ALL.duplicate()
	if opt.map != "road":
		opt.kmh = "0"
		spots = [{ref = opt.map, s = 0.0, time = 0.0}]
	var sky := get_tree().get_first_node_in_group(&"atmosphere") as Atmosphere
	if opt.panel != "":
		sky.toggle_panel()
	if opt.preset != "":
		sky.grade.blend(sky.grade.values, MoodGrade.preset(opt.preset), 1.0)
	riding = true
	for p: Dictionary in spots:
		if opt.map == "road":
			Mood.go(float(opt.time) if opt.time != "" else p.time, true, float(opt.clear))
		var kmh := float(opt.kmh) if opt.view != "walk" else 0.0
		if opt.map == "road":
			await get_tree().physics_frame # сразу после отрисовки кадра перенос не срабатывает
			RoadPilot.put(bus, p.s - kmh / 3.6 * float(opt.ride), kmh)
		if opt.view == "walk":
			await _walk(player)
		_left = float(opt.ride)
		await get_tree().create_timer(_left).timeout
		if opt.turn != "":
			while bus.lights._phase < 0.3 or bus.lights._phase > 0.5: # лампы поворотника горят
				await get_tree().process_frame
		await _snap("%s/%s%s.png" % [out, opt.name, p.ref])
		for i in int(opt.frames): # кадры подряд: рябь и мигание видно по разнице соседних
			await _snap("%s/%s%s_%02d.png" % [out, opt.name, p.ref, i])
		for to in (opt.to as String).split(",", false):
			Mood.go(Mood.DAY if to == "clear" else float(to), false, float(to == "clear"))
			var step := 0
			while Mood.time != Mood.goal() or Mood.clear != Mood.clear_goal():
				await get_tree().create_timer(0.25).timeout
				await _snap("%s/%s%s_%s_%02d_%03d.png" % [out, opt.name, p.ref, to, step, roundi(Mood.time * 100.0)])
				step += 1
		if args.has("--fps"):
			var from := Time.get_ticks_usec()
			var frames := 0
			while Time.get_ticks_usec() - from < 3000000:
				await get_tree().process_frame
				frames += 1
			print("%s: %.0f к/с, вызовов %d, тыс. треугольников %d" % [p.ref, frames / 3.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])
	get_tree().quit()


func _snap(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file)
	print(file)


## Выйти и встать на обочине в шести метрах за машиной, глядя на неё; в руках канистра.
func _walk(player: NetPlayer) -> void:
	riding = false
	bus.override_input = Vector3(0, 0, 1)
	await get_tree().create_timer(0.5).timeout
	var at := bus.frame() * Vector3(1.6, 0, 6.0)
	at.y = Land.height(at.x, at.z) + 0.1
	if player.net_seat >= 0:
		player.exit_vehicle(at)
	player.global_position = at
	player.reset_physics_interpolation()
	var to := bus.frame().origin - at
	player.net_yaw = atan2(-to.x, -to.z)
	player.net_pitch = deg_to_rad(-6.0)
	if player.net_held == null:
		for it: PickupItem in get_tree().get_nodes_in_group(&"items"):
			if it is Canister:
				it.perform(player, null, &"take")
				break


func _physics_process(delta: float) -> void:
	if riding:
		_left -= delta
		pilot.cruise = float(opt.kmh) / 3.6
		if pilot.cruise > 0.0:
			pilot.drive(bus, delta)
		else:
			bus.override_input = Vector3(0, float(opt.steer), 1)
			if opt.gear != "":
				bus.gear = int(opt.gear)
		if opt.stop != "" and _left < 0.5:
			bus.override_input = Vector3(-1, bus.override_input.y, 0)


func _process(_delta: float) -> void:
	if not riding:
		return
	var player: NetPlayer = Net.local_player
	var view: String = opt.view
	if opt.pitch + opt.yaw != "":
		player.net_pitch = deg_to_rad(float(opt.pitch))
		player.net_yaw = wrapf(PI + deg_to_rad(float(opt.yaw)), -PI, PI)
	player.outside_camera = view == "chase" or "," in view
	player._third_person = view == "third"
	if not player.outside_camera:
		player.camera.current = true
		return
	_cam.current = true
	var t := Mood.car_at() if Mood.car else bus.global_transform
	if view == "chase":
		var f := t * UazBody.FRAME
		_cam.global_transform = f * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(NetPlayer.CHASE_BUS_PITCH)), NetPlayer.CHASE_BUS)
	else:
		var v := view.split_floats(",")
		_cam.look_at_from_position(t * Vector3(v[0], v[1], v[2]), t * Vector3(v[3], v[4], v[5]))
