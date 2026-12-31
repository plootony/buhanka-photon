extends Node
## Снимки городка свободной камерой и замер карты:
##   godot --path godot res://town/look.tscn -- <папка> [cost] имя:время:x,y,z:tx,ty,tz …
## y и ty — от двора. cost — ещё миллисекунды карты с городком и без него, вызовы отрисовки, треугольники, видеопамять.

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	DirAccess.make_dir_recursive_absolute(out)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Node3D = load("res://game/road.tscn").instantiate()
	add_child(main)
	Net.start_local("")
	main.get_node(^"HUD").hide()
	for i in 5:
		await get_tree().physics_frame
	RoadPilot.put(get_tree().get_first_node_in_group(&"vehicles"), 3300.0, 0.0)
	Net.local_player.process_mode = Node.PROCESS_MODE_DISABLED # иначе игрок возвращает свою камеру
	var camera := Camera3D.new()
	camera.far = 4000.0
	camera.fov = 55.0
	add_child(camera)
	camera.make_current()
	var town: Node3D = main.get_node("Town")
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await get_tree().create_timer(0.5).timeout
	for i in range(1, args.size()):
		var p := args[i].split(":")
		if p.size() < 4:
			continue
		Mood.go(p[1].to_float(), true)
		var a := p[2].split_floats(",")
		var b := p[3].split_floats(",")
		camera.look_at_from_position(Vector3(a[0], a[1] + 8.75, a[2]), Vector3(b[0], b[1] + 8.75, b[2]))
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, p[0]])
		if args.has("cost"):
			var row := "%s:" % p[0]
			for on in [true, false]:
				town.visible = on
				town.set_process(on)
				await get_tree().create_timer(0.3).timeout
				var gpu := 0.0
				var cpu := 0.0
				for k in 120:
					await get_tree().process_frame
					gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid) / 120.0
					cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid) / 120.0
				row += "  %s карта %.2f мс, проц %.2f мс, вызовов %d, тыс. треуг. %d, память %d МБ" % ["С" if on else "БЕЗ", gpu, cpu, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0]
			town.visible = true
			town.set_process(true)
			print(row)
	get_tree().quit()
