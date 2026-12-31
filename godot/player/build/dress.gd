extends SceneTree
## Одевает манекен: player/model/mannequin.glb → player/model/mannequin.res, меш с подробностями (LOD). Скелет и веса — из .glb.
## После build_mannequin.py, smooth.py и импорта:
##   godot --headless --path godot -s res://player/build/dress.gd

const SLEEVE_END := 0.655 ## Край манжеты вдоль руки в Т-позе, м

var skel: Skeleton3D


func _init() -> void:
	var model := (load("res://player/model/mannequin.glb") as PackedScene).instantiate()
	skel = model.find_children("*", "Skeleton3D")[0]
	var mesh := _dress(model.find_children("*", "MeshInstance3D")[0])
	print("mannequin.res ", error_string(ResourceSaver.save(mesh, "res://player/model/mannequin.res", ResourceSaver.FLAG_COMPRESS)))
	model.free()
	quit()


## Одежда: свитер, штаны и ботинки по месту вершины в позе покоя, чуть толще тела. Кожа остаётся на голове и кистях,
## рукава — отдельные трубы: у тела на руках слишком редкая сетка для складок и ровного края.
func _dress(node: MeshInstance3D) -> ArrayMesh:
	var a := node.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var wrist := absf(skel.get_bone_global_rest(skel.find_bone("LeftHand")).origin.x)
	var neck := skel.get_bone_global_rest(skel.find_bone("Neck")).origin.y
	var hips := skel.get_bone_global_rest(skel.find_bone("Hips")).origin.y
	var skin := node.skin
	var size := 1.0 / absf(skin.get_bind_pose(0).basis.determinant()) ** (1.0 / 3.0) if skin else 1.0
	var c := PackedColorArray()
	var rest := PackedFloat32Array()
	for i in v.size():
		var p := v[i] * size
		var out := absf(p.x)
		rest.append_array([p.x, p.y, p.z])
		var kind := 0.0 # кожа
		if p.y < hips - 0.03 and out < 0.4:
			kind = 0.66 if p.y > 0.13 else 1.0
		elif (p.y < neck + 0.02 or out > 0.2) and out < wrist - 0.015:
			kind = 0.33
			if out < 0.5: # на руках рукав отдельной сеткой
				v[i] += n[i] * (0.009 + 0.0035 * sin(p.x * 90.0 + p.y * 31.0) * sin(p.y * 45.0)) / size
		c.append(Color(kind, 1.0 if out < 0.21 and p.y > hips + 0.12 else 0.0, 0))
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_CUSTOM0] = rest
	var keep := PackedInt32Array() # тело под рукавом не рисуем: оно бы лезло сквозь складки
	var tris: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	for i in range(0, tris.size(), 3):
		var x := [absf(rest[tris[i] * 3]), absf(rest[tris[i + 1] * 3]), absf(rest[tris[i + 2] * 3])]
		if x.min() < 0.225 or x.max() > 0.632:
			keep.append_array([tris[i], tris[i + 1], tris[i + 2]])
	a[Mesh.ARRAY_INDEX] = keep
	var mesh := ImporterMesh.new()
	for part: Array in [a, _sleeve(1.0, size, skin), _sleeve(-1.0, size, skin)]:
		mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, part, [], {}, null, "", Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var bones: Array[Transform3D] = [] # вершины не в метрах: без костей ошибка упрощения считалась бы не в том масштабе
	for i in skin.get_bind_count():
		bones.append(skel.get_bone_global_rest(skel.find_bone(skin.get_bind_name(i))) * skin.get_bind_pose(i))
	mesh.generate_lods(60.0, 25.0, bones)
	return mesh.get_mesh()


## Рукав свитера: труба вокруг руки в Т-позе, складки на сгибе локтя и гармошка над манжетой.
func _sleeve(side: float, size: float, skin: Skin) -> Array:
	const ROUND := 40
	const STEP := 0.005
	var rings := roundi((SLEEVE_END - 0.17) / STEP) + 5 # последние заворачивают край внутрь
	var arm := "Left" if side > 0.0 else "Right"
	var bones := [_bind(skin, arm + "Arm"), _bind(skin, arm + "ForeArm")]
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var rest := PackedFloat32Array()
	var b := PackedInt32Array()
	var w := PackedFloat32Array()
	var tri := PackedInt32Array()
	for i in rings:
		var x := minf(0.17 + i * STEP, SLEEVE_END)
		var inward := maxi(i - (rings - 5), 0) # 0 — снаружи
		if inward > 1:
			x -= 0.006 * (inward - 1)
		for k in ROUND + 1:
			var turn := TAU * k / ROUND
			var p := _cloth(x, turn, inward)
			var by_x := _cloth(x + 0.002, turn, inward) - p
			var by_turn := _cloth(x, turn + 0.05, inward) - p
			var normal := by_turn.cross(by_x).normalized()
			if normal.dot(p - _cloth_axis(x)) < 0.0:
				normal = -normal
			if inward > 1:
				normal = -normal
			elif inward == 1:
				normal = Vector3.RIGHT
			v.append(Vector3(p.x * side, p.y, p.z) / size)
			n.append(Vector3(normal.x * side, normal.y, normal.z))
			uv.append(Vector2(k / float(ROUND), x))
			c.append(Color(0.33, 0.0, 1.0, clampf(0.55 + _fold(x, turn) * 90.0, 0.0, 1.0)))
			rest.append_array([p.x, p.y, p.z])
			var fore := smoothstep(0.395, 0.485, x)
			b.append_array([bones[0], bones[1], 0, 0])
			w.append_array([1.0 - fore, fore, 0.0, 0.0])
			if i < rings - 1 and k < ROUND:
				var q := i * (ROUND + 1) + k
				if side < 0.0:
					tri.append_array([q, q + 1, q + ROUND + 1, q + 1, q + ROUND + 2, q + ROUND + 1])
				else: # зеркальная рука: обход обратный, иначе рукав наизнанку и чёрный
					tri.append_array([q, q + ROUND + 1, q + 1, q + 1, q + ROUND + 1, q + ROUND + 2])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_CUSTOM0] = rest
	a[Mesh.ARRAY_BONES] = b
	a[Mesh.ARRAY_WEIGHTS] = w
	a[Mesh.ARRAY_INDEX] = tri
	return a


func _bind(skin: Skin, bone: String) -> int:
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == bone or (skin.get_bind_bone(i) >= 0 and skel.get_bone_name(skin.get_bind_bone(i)) == bone):
			return i
	return 0


## Ось руки в Т-позе на расстоянии x от середины тела (промерено по модели).
func _cloth_axis(x: float) -> Vector3:
	return Vector3(x, lerpf(1.419, 1.4125, smoothstep(0.2, 0.45, x)) + 0.0085 * smoothstep(0.5, 0.66, x), lerpf(-0.031, -0.045, smoothstep(0.2, 0.5, x)) + 0.009 * smoothstep(0.52, 0.66, x))


func _cloth(x: float, turn: float, inward: int) -> Vector3:
	var high := lerpf(0.050, 0.0400, smoothstep(0.2, 0.32, x)) - 0.0165 * smoothstep(0.50, 0.66, x)
	var wide := lerpf(0.054, 0.0335, smoothstep(0.24, 0.52, x)) - 0.0065 * smoothstep(0.54, 0.66, x)
	var cuff := smoothstep(0.600, 0.608, x)
	var loose := lerpf(0.011, 0.0075, cuff) + 0.006 * smoothstep(0.54, 0.585, x) * (1.0 - cuff)
	loose += _fold(x, turn) * (1.0 - cuff) - 0.0022 * maxi(inward - 1, 0) - 0.001 * float(inward == 1)
	return _cloth_axis(x) + Vector3(0.0, cos(turn) * (high + loose), sin(turn) * (wide + loose))


## Высота складок ткани, м.
func _fold(x: float, turn: float) -> float:
	var elbow := exp(-pow((x - 0.44) / 0.055, 2.0))
	var over := exp(-pow((x - 0.578) / 0.022, 2.0)) # над манжетой ткань собрана
	var skew := x + 0.010 * sin(turn + 0.7) + 0.004 * sin(turn * 3.0 + x * 40.0)
	var f := 0.0042 * elbow * sin(skew * 265.0) * (0.6 + 0.4 * sin(turn * 2.0 + 1.0))
	f += 0.0022 * over * sin(skew * 420.0 + 1.3 * sin(turn * 2.0))
	f += 0.0024 * sin(x * 62.0 + turn * 2.0 + 1.5 * sin(turn + x * 23.0)) * smoothstep(0.62, 0.56, x) # косые заломы вдоль всей руки
	return f
