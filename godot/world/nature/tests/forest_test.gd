extends Node3D
## Проверки карты — леса и поляны полигона: настоящая main.tscn в локальном режиме, без окна.
##   godot --headless --fixed-fps 120 --path godot res://world/nature/tests/forest_test.tscn
##   ... -- layout | drive | spur | hit        (одна группа: их можно гонять одновременно)

const GROUPS := {
	"layout": ["_height", "_relief", "_same_forest", "_graphics", "_road_free", "_yard", "_models"],
	"drive": ["_drive_through"],
	"spur": ["_drive_to_yard"],
	"hit": ["_car_hits_trunk", "_player_hits_trunk", "_respawn_by_trunk"],
}

var main: Node3D
var ground: ForestGround
var bus: Bukhanka
var me: NetPlayer
var failed := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	main = load("res://game/polygon.tscn").instantiate()
	add_child(main)
	Net.start_local("")
	await _ticks(60)
	ground = main.get_node(^"Ground") as ForestGround
	bus = get_tree().get_first_node_in_group(&"vehicles") as Bukhanka
	me = Net.local_player as NetPlayer
	check("Игра запустилась в лесу", ground != null and bus != null and me != null)
	var wanted := OS.get_cmdline_user_args()
	for g: String in GROUPS:
		if wanted.is_empty() or g in wanted:
			for f: String in GROUPS[g]:
				await call(f)
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Луч сверху вниз. Стволы лежат на том же слое, поэтому всё, что не земля, пропускаем.
func _ray_y(x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 40, z), Vector3(x, -10, z), Net.LAYER_WORLD)
	var skip: Array[RID] = []
	for k in 8:
		q.exclude = skip
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return NAN
		if hit.collider == ground:
			return hit.position.y
		skip.append(hit.rid)
	return NAN


# ---------------------------------------------------------------- Земля и лес

func _height() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var worst := 0.0
	var missed := 0
	var land := ForestGround.LAND.grow(-3.0)
	for i in 1000:
		# Половина точек — по всей карте, остальные у дороги и у просеки
		var z := rng.randf_range(land.position.y, land.end.y)
		var x := rng.randf_range(land.position.x, land.end.x)
		if i % 4 == 1:
			x = ground.road.x_at(z) + rng.randf_range(-5.0, 5.0)
		elif i % 4 == 3:
			x = rng.randf_range(ForestGround.SPUR_FROM.x, ForestGround.SPUR_TO.y)
			z = ground.spur.x_at(x) + rng.randf_range(-5.0, 5.0)
		var y := _ray_y(x, z)
		if is_nan(y):
			missed += 1
		else:
			worst = maxf(worst, absf(y - ground.height(x, z)))
	check("height() совпадает со столкновением в 1000 точках", missed == 0 and worst < 0.02, "худшее %.4f м, мимо %d" % [worst, missed])
	# Меш: вершины подробных кусков лежат на той же высоте
	worst = 0.0
	for node: MeshInstance3D in ground.get_node(^"View").find_children("*", "MeshInstance3D", false, false):
		if node.visibility_range_end > 0.0:
			var v: PackedVector3Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var m := int(sqrt(v.size()))
			for k in range(m + 1, v.size() - m, 37):
				if k % m != 0 and k % m != m - 1:
					worst = maxf(worst, absf(v[k].y - ground.height(v[k].x, v[k].z)))
	check("Меш совпадает с height()", worst < 0.02, "худшее %.4f м" % worst)
	var pit_at := ProvingLanes.PIT_AT + Vector2(ProvingLanes.AT.x, ProvingLanes.AT.z)
	for it: Array in [[^"Mud", ForestGround.MUD_AT, ForestGround.MUD_SIZE], [^"MudPit", pit_at, ProvingLanes.PIT_SIZE]]:
		var mud: MudField = main.get_node(it[0])
		var leak := 0
		for j in mud.nz:
			for i in mud.nx:
				if (i == 0 or j == 0 or i == mud.nx - 1 or j == mud.nz - 1) and mud.rest_y[j * mud.nx + i] - mud.floor_y[j * mud.nx + i] > 0.001:
					leak += 1
		check("%s: грязь не вытекает за край поля" % it[0], leak == 0 and mud.size == it[2] and Vector2(mud.position.x, mud.position.z) == it[1], "ячеек с грязью на краю: %d" % leak)
	check("Первое поле грязи — лесное", get_tree().get_first_node_in_group(&"mud") == main.get_node(^"Mud"))


func _relief() -> void:
	var road := ground.road
	var length := road.way_at(-90.0) - road.way_at(90.0)
	check("Дорога не короче 200 м", length >= 200.0, "%.0f м" % length)
	# Подъём меряем на отрезках по 10 м
	var climb := 0.0
	for z: int in range(60, -80, -1):
		var a := road.z_after(z, 10.0)
		climb = maxf(climb, rad_to_deg(atan((ground.height(road.x_at(a), a) - ground.height(road.x_at(z), z)) / 10.0)))
	check("Есть подъём 8–12°", climb >= 8.0 and climb <= 12.0, "%.1f°" % climb)
	var at := ForestGround.MUD_AT
	var deep := [ground.mud_depth(at.x - 1.8, at.y), ground.mud_depth(at.x + 1.8, at.y)]
	check("Низина под грязь 0,35–0,7 м", deep.min() >= 0.35 and deep.max() <= 0.7, str(deep))
	check("Поверхности", ground.get_surface(Vector3(road.x_at(5.0), 0, 5.0)) == ForestGround.DIRT and ground.get_surface(Vector3(at.x, 0, at.y)) == ForestGround.MUD
		and ground.get_surface(Vector3(-80, 0, 0)) == ForestGround.GRASS)
	var o := ProvingLanes.AT
	var pit := o + Vector3(ProvingLanes.PIT_AT.x, -0.5, ProvingLanes.PIT_AT.y)
	check("Поверхности поляны", ground.get_surface(o) == ForestGround.ROAD and ground.get_surface(o + Vector3(ProvingLanes.LANE_HILLS, 0, 20)) == ForestGround.DIRT
		and ground.get_surface(pit) == ForestGround.MUD and ground.get_surface(o + Vector3(-45, 0, 20)) == ForestGround.GRASS
		and ground.get_surface(Vector3(40.0, 0, ground.spur.x_at(40.0))) == ForestGround.DIRT)
	# Просека пологая: проедет и задний привод
	climb = 0.0
	for x in range(8, 88):
		climb = maxf(climb, rad_to_deg(atan(absf(ground.height(x + 4.0, ground.spur.x_at(x + 4.0)) - ground.height(x, ground.spur.x_at(x))) / 4.0)))
	check("Просека положе 5°", climb < 5.0, "%.1f°" % climb)


func _same_forest() -> void:
	var here := ground.layout.fingerprint()
	var again := ForestLayout.new(ground, ground.forest_seed)
	check("Тот же seed — тот же лес", again.fingerprint() == here)
	check("Другой seed — другой лес", ForestLayout.new(ground, ground.forest_seed + 1).fingerprint() != here)
	# Участки в обратном порядке и по одному
	var back := ForestLayout.new(ground, ground.forest_seed, false)
	var order := ground.layout.tiles.keys()
	order.reverse()
	for tile: Vector2i in order:
		back.build_tile(tile)
	check("Порядок участков не важен", back.fingerprint() == here)
	var one := ForestLayout.new(ground, ground.forest_seed, false)
	var alone := one.build_tile(Vector2i(1, -2))
	var same: Array = ground.layout.tiles[Vector2i(1, -2)]
	var equal := alone.size() == same.size()
	for i in mini(alone.size(), same.size()):
		equal = equal and alone[i].at == same[i].at and alone[i].kind == same[i].kind
	check("Один участок строится без соседей", equal and alone.size() > 0, "растений %d" % alone.size())
	var k := ForestPlants.Kind
	var trees := ground.layout.count([k.BIRCH, k.PINE, k.SPRUCE], Rect2(-100, -100, 200, 200))
	check("Деревьев 1000–1500 на 200 × 200 м леса", trees >= 1000 and trees <= 1500, "%d; на всей карте берёз %d, сосен %d, елей %d, молодняка %d, кустов %d, пней %d, брёвен %d, камней %d" % [trees,
		ground.layout.count([k.BIRCH]), ground.layout.count([k.PINE]), ground.layout.count([k.SPRUCE]), ground.layout.count([k.YOUNG]),
		ground.layout.count([k.BUSH]), ground.layout.count([k.STUMP]), ground.layout.count([k.LOG]), ground.layout.count([k.ROCK])])


func _solids(g: ForestGround) -> Array:
	var out := []
	for body: Node in g.get_children():
		if body is StaticBody3D and body.name.begins_with("Trunks"):
			for id: int in (body as StaticBody3D).get_shape_owners():
				out.append([(body as StaticBody3D).shape_owner_get_transform(id), (body as StaticBody3D).shape_owner_get_shape(id, 0).get("radius")])
	return out


## Строим лес ещё раз с другой графикой и сравниваем сами тела столкновений, а не только расстановку.
func _graphics() -> void:
	var was: bool = Gfx.ultra
	var mine := _solids(ground)
	Gfx.ultra = not was
	var other := ForestGround.new()
	other.position.y = -500.0
	add_child(other)
	var theirs := _solids(other)
	Gfx.ultra = was
	check("Столкновения одинаковы в potato и ultra", mine.size() > 1000 and mine == theirs, "форм %d и %d" % [mine.size(), theirs.size()])
	other.queue_free()
	await _ticks(2)


## Насколько точка вбок от ближайшей дороги: лесной или просеки.
func _aside(x: float, z: float) -> float:
	var spur := ground.spur_at(x, z)
	return minf(absf(ground.road.nearest(x, z).x), absf(spur.x) if spur.y > 0.0 else INF)


## Над дорогой и просекой: на полосе 2×1,9 м не выше 2,5 м не должно быть ни вершин моделей, ни столкновений.
func _road_free() -> void:
	var trunks := 0
	var branches := 0
	var worst := ""
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			var at := item.at.origin
			if absf(at.z) > 96.0 or _aside(at.x, at.z) > 9.0:
				continue
			if item.radius > 0.0 and _aside(at.x, at.z) - item.radius < ForestRoad.HALF_WIDTH:
				trunks += 1
			var faces := ForestPlants.mesh(item.kind, item.variant).get_faces()
			for i in range(0, faces.size(), 3):
				# Кроме вершин берём середину треугольника: у болванок они длинные
				for p: Vector3 in [faces[i], (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0]:
					var v := item.at * p
					if _aside(v.x, v.z) < 1.9 and v.y - ground.height(v.x, v.z) < 2.5 and v.y > ground.height(v.x, v.z):
						branches += 1
						worst = "%s z=%.0f" % [ForestPlants.title(item.kind, item.variant), at.z]
	check("На дороге нет стволов", trunks == 0, str(trunks))
	check("Над дорогой свободно 2,5 м", branches == 0, "точек %d %s" % [branches, worst])
	# То же физикой: кузов-ящик проходит по всей оси
	var box := BoxShape3D.new()
	box.size = Vector3(3.6, 1.8, 1.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = Net.LAYER_WORLD
	q.exclude = [ground.get_rid(), bus.get_rid()]
	var hits := 0
	var stops: Array[Array] = []
	for z: int in range(-94, 80):
		stops.append([Vector3(ground.road.x_at(z), 0, z), ground.road.heading(z)])
	for x: int in range(9, 90):
		var way := ground.spur.heading(x)
		stops.append([Vector3(x, 0, ground.spur.x_at(x)), Vector2(way.y, way.x)])  # в просеке x и z поменяны местами
	for it in stops:
		var at: Vector3 = it[0]
		q.transform = Transform3D(Basis(Vector3.UP, atan2(-it[1].x, -it[1].y)), at + Vector3.UP * (ground.height(at.x, at.z) + 1.5))
		hits += get_world_3d().direct_space_state.intersect_shape(q, 1).size()
	check("Ящик 3,6×2,4 м проходит по всей дороге и просеке", hits == 0, "касаний %d" % hits)


## Поляна полигона пустая, вокруг неё лес, рельеф — ровно по формуле полос.
func _yard() -> void:
	var inside := 0
	var around := 0
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			var out := ProvingLanes.outside(item.at.origin.x - ProvingLanes.AT.x, item.at.origin.z)
			if out <= 0.0:
				inside += 1
			elif out < 30.0 and ForestPlants.is_tree(item.kind):
				around += 1
	check("На полосах ничего не растёт", inside == 0, str(inside))
	check("Вокруг поляны стоит лес", around > 300, "деревьев ближе 30 м: %d" % around)
	var worst := 0.0
	var yard := ProvingLanes.YARD
	for j in int(yard.size.y / ForestGround.CELL) + 1:
		for i in int(yard.size.x / ForestGround.CELL) + 1:
			var x := yard.position.x + i * ForestGround.CELL
			var z := yard.position.y + j * ForestGround.CELL
			worst = maxf(worst, absf(ground.height(x + ProvingLanes.AT.x, z) - ground.lanes.height(x, z)))
	check("Рельеф полос не искажён", worst < 0.001, "худшее %.6f м" % worst)


# ---------------------------------------------------------------- Езда

func _models() -> void:
	var bad: Array[String] = []
	for kind: ForestPlants.Kind in ForestPlants.SIZES:
		for i: int in ForestPlants.SIZES[kind].size():
			var size: Dictionary = ForestPlants.SIZES[kind][i]
			var mesh := ForestPlants.mesh(kind, i, 0)
			var box := mesh.get_aabb()
			var tall := box.size.x if kind == ForestPlants.Kind.LOG else box.end.y
			var low := 0.0
			var trunk := 0.0  # толщина ствола от его собственной оси: он бывает кривым
			var ring := PackedVector2Array()
			for v: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var r := Vector2(v.x, v.z).length()
				if v.y > 0.1 and v.y < 3.0:
					low = maxf(low, r)
				if v.y > 0.8 and v.y < 1.8 and r < 0.6:
					ring.append(Vector2(v.x, v.z))
			if kind in [ForestPlants.Kind.BIRCH, ForestPlants.Kind.PINE] and not ring.is_empty():
				var mid := Vector2.ZERO
				for p in ring:
					mid += p / ring.size()
				for p in ring:
					trunk += p.distance_to(mid) / ring.size()
				if absf(trunk - size.r) > 0.05:
					bad.append("%s ствол %.2f вместо %.2f" % [ForestPlants.title(kind, i), trunk, size.r])
			if absf(tall - size.h) > size.h * 0.12:
				bad.append("%s высота %.2f вместо %.2f" % [ForestPlants.title(kind, i), tall, size.h])
			if ForestPlants.is_tree(kind) and low > size.wide + 0.15:
				bad.append("%s внизу %.2f вместо %.2f" % [ForestPlants.title(kind, i), low, size.wide])
	check("Модели совпадают с размерами в списке", bad.is_empty(), ", ".join(bad))


func _drive_through() -> void:
	var robot := RobotDriver.new()
	await _sit_and_start()
	bus.four_wheel_drive = true
	var road := ground.road
	var seconds := 0.0
	var off := 0.0
	var tilt := 0.0
	var mud_time := 0.0
	while seconds < 110.0 and bus.global_position.z > -86.0:
		var f := bus.frame()
		var in_mud := absf(f.origin.z - ForestGround.MUD_AT.y) < ForestGround.MUD_SIZE.y * 0.5 + 3.0
		bus.low_range = in_mud
		bus.diff_lock = in_mud
		# Целимся в точку оси впереди
		var z := road.z_after(road.nearest(f.origin.x, f.origin.z).y, 4.0 + absf(bus.speed) * 0.4)
		var aim := f.affine_inverse() * Vector3(road.x_at(z), f.origin.y, z)
		var want := 4.5 if in_mud else 6.5
		robot.drive(bus, Vector3(0.8 if bus.speed < want else -0.3 if bus.speed > want + 1.0 else 0.0, clampf(atan2(aim.x, -aim.z) * 2.2, -1.0, 1.0), 0.0), 1.0 / 120.0)
		await _ticks(1)
		seconds += 1.0 / 120.0
		mud_time += 1.0 / 120.0 if in_mud else 0.0
		off = maxf(off, absf(road.nearest(f.origin.x, f.origin.z).x))
		tilt = maxf(tilt, rad_to_deg(bus.global_basis.y.angle_to(Vector3.UP)))
	check("Робот проехал дорогу до конца", bus.global_position.z <= -86.0, "за %.0f с, в низине %.0f с, z=%.1f" % [seconds, mud_time, bus.global_position.z])
	check("С дороги не съехал, не опрокинулся", off < 1.8 and tilt < 25.0, "вбок до %.1f м, крен до %.0f°" % [off, tilt])
	bus.override_input = null


## С площадки у старта по просеке до бетонки полигона, на заднем приводе.
func _drive_to_yard() -> void:
	var robot := RobotDriver.new()
	await _sit_and_start()
	bus.four_wheel_drive = false
	bus.low_range = false
	bus.diff_lock = false
	bus.place(Transform3D(Basis.IDENTITY, main.bus_spawn.global_position))  # носом к -Z, как стоит со старта
	await _ticks(120)
	var seconds := 0.0
	var off := 0.0
	var tilt := 0.0
	while seconds < 60.0 and bus.global_position.x < ProvingLanes.AT.x:
		var f := bus.frame()
		var x := maxf(f.origin.x + 5.0 + absf(bus.speed) * 0.4, ForestGround.SPUR_FROM.x)
		var aim := f.affine_inverse() * Vector3(x, f.origin.y, ground.spur.x_at(x))
		robot.drive(bus, Vector3(0.6 if bus.speed < 6.5 else 0.0, clampf(atan2(aim.x, -aim.z) * 2.2, -1.0, 1.0), 0.0), 1.0 / 120.0)
		await _ticks(1)
		seconds += 1.0 / 120.0
		if f.origin.x > 20.0:
			off = maxf(off, absf(f.origin.z - ground.spur.x_at(f.origin.x)))
		tilt = maxf(tilt, rad_to_deg(bus.global_basis.y.angle_to(Vector3.UP)))
	check("Робот доехал от старта до бетонки", bus.global_position.x >= ProvingLanes.AT.x, "за %.0f с, x=%.1f" % [seconds, bus.global_position.x])
	check("С просеки не съехал, не опрокинулся", off < 1.8 and tilt < 15.0, "вбок до %.1f м, крен до %.0f°" % [off, tilt])
	bus.override_input = null
	me.stand_up()
	await _ticks(10)


func _sit_and_start() -> void:
	me.request_seat(bus, 0)
	for i in 120:
		if me.net_seat == 0:
			break
		await _ticks(1)
	bus.request_engine(true)
	bus.override_input = Vector3.ZERO
	await _ticks(100)


# ---------------------------------------------------------------- Удары

## Ствол, к которому есть свободный подъезд: [растение, направление к нему]. Ищем вдали от других тел и без уклона.
func _lone_trunk(run: float, width: float) -> Array:
	var box := BoxShape3D.new()
	box.size = Vector3(width, 1.6, run)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = Net.LAYER_WORLD
	q.exclude = [ground.get_rid()]
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			if not ForestPlants.is_tree(item.kind) or item.radius < 0.1 or maxf(absf(item.at.origin.x), absf(item.at.origin.z)) > 70.0:
				continue
			for k in 12:
				var way := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 12.0)
				var at := item.at.origin
				var a := at - way * (run + 0.6)
				if absf(ground.height(a.x, a.z) - at.y) > 0.4 or ground.mud_depth(a.x, a.z) > 0.0:
					continue
				var mid := at - way * (run * 0.5 + 0.6)
				q.transform = Transform3D(Basis.looking_at(way), Vector3(mid.x, ground.height(mid.x, mid.z) + 1.4, mid.z))
				if get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
					return [item, way]
	return []


func _car_hits_trunk() -> void:
	var found := _lone_trunk(8.0, 2.4)
	check("Нашёлся ствол для удара", not found.is_empty())
	if found.is_empty():
		return
	var item: ForestLayout.Item = found[0]
	var way: Vector3 = found[1]
	var at := item.at.origin
	await _sit_and_start()
	var start := at - way * 6.5
	bus.place(Transform3D(Basis.looking_at(way), Vector3(start.x, ground.height(start.x, start.z) + 0.2, start.z)))
	await _ticks(60)
	bus.linear_velocity = way * 8.0
	var nearest := 99.0
	var fastest := 0.0
	for i in 360:
		await _ticks(1)
		fastest = maxf(fastest, bus.linear_velocity.length())
		nearest = minf(nearest, (at - bus.global_position).dot(way))
	check("Машина бьётся о ствол и не проходит насквозь", nearest > 1.4 and fastest > 5.0, "радиус %.2f м, удар %.0f км/ч, середина машины не ближе %.1f м" % [item.radius, fastest * 3.6, nearest])
	bus.override_input = null
	me.stand_up()
	await _ticks(10)


func _player_hits_trunk() -> void:
	var found := _lone_trunk(4.0, 1.0)
	check("Нашёлся ствол для игрока", not found.is_empty())
	if found.is_empty():
		return
	var at: Vector3 = found[0].at.origin
	var way: Vector3 = found[1]
	var from := at - way * 3.0
	me.global_position = Vector3(from.x, ground.height(from.x, from.z) + 0.05, from.z)
	me.velocity = Vector3.ZERO
	await _ticks(20)
	var nearest := 99.0
	var moved := 0.0
	for i in 240:
		me.net_yaw = atan2(-way.x, -way.z)
		Input.action_press(&"move_forward")
		await _ticks(1)
		# Скользнуть вдоль ствола можно, пройти сквозь — нет: считаем расстояние до оси ствола
		var off := me.global_position - at
		off.y = 0.0
		nearest = minf(nearest, off.length())
		moved = maxf(moved, (me.global_position - from).length())
	Input.action_release(&"move_forward")
	check("Игрок упирается в ствол", nearest > found[0].radius + 0.2 and nearest < 1.0 and moved > 1.5, "до оси не ближе %.2f м при радиусе %.2f, прошёл %.1f м" % [nearest, found[0].radius, moved])


## Респавн прямо на стволе: машина обязана отойти от деревьев и встать на землю.
func _respawn_by_trunk() -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 1.6, 4.4)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = Net.LAYER_WORLD
	q.exclude = [ground.get_rid(), bus.get_rid()]
	var inside := 0
	var above := 0
	var tried := 0
	for items: Array in ground.layout.tiles.values():
		for item: ForestLayout.Item in items:
			var at := item.at.origin
			if tried >= 40 or not ForestPlants.is_tree(item.kind) or item.radius < 0.1 or absf(ground.road.nearest(at.x, at.z).x) > 7.0 or absf(at.z) > 80.0 or absf(at.x) > 80.0:
				continue
			tried += 1
			var h := ground.road.heading(at.z)
			bus.place(Transform3D(Basis(Vector3.UP, atan2(-h.x, -h.y)), at + Vector3.UP * 0.5))
			bus.respawn()
			await _ticks(1)
			var o := bus.frame().origin
			above += int(o.y - ground.height(o.x, o.z) > 1.6)
			q.transform = Transform3D(bus.frame().basis, o + Vector3.UP * 1.2)
			inside += int(not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty())
	check("Респавн не ставит машину в дерево и на дерево", tried > 20 and inside == 0 and above == 0, "стволов у дороги %d, в дереве %d, над землёй %d" % [tried, inside, above])
