extends Node3D
## Деревья в ряд под светом игры, для проверки вблизи: снимки в папку.
##   godot --path godot res://trees/look.tscn -- <папка> <порода,порода> <даль,даль> [время 0..6] [sun|away] [clear]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(args[0])
	Mood.go(args[3].to_float() if args.size() > 3 else 0.0, true, float(args.has("clear")))
	var away := args.size() > 4 and args[4] == "away"
	add_child(load("res://mood/atmosphere.tscn").instantiate())
	add_child(load("res://surface/surface.tscn").instantiate())
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 6000.0
	add_child(cam)
	var at := Vector3(40, 0, -940)
	at.y = Land.height(at.x, at.z)
	var dir := Vector3(0.42, 0, -0.9).normalized() * (-1.0 if away else 1.0)
	for name: String in args[1].split(","):
		for d: String in args[2].split(","):
			var far := d.to_float()
			var tree: Node3D = load("res://trees/trees.gd").new()
			tree.bare = true
			add_child(tree)
			tree.plant([[name, Transform3D(Basis(), at)]], false)
			var h: float = tree.info[tree.kinds.find(name)].height
			cam.position = at - dir.rotated(Vector3.UP, 0.12) * far
			cam.position.y = Land.height(cam.position.x, cam.position.z) + 1.7
			cam.look_at(at + Vector3.UP * (minf(h * 0.45, far * 0.55) if far > 6.0 else 2.6))
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [args[0], name, d])
			tree.queue_free()
	get_tree().quit()
