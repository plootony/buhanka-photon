extends SceneTree
## Дальний уровень кустов: из bush_*_2 оставить треть листьев. Запускать после build_meshes.gd (нужна видеокарта):
##   godot --path godot -s res://cover/build/far_bush.gd

const LEAVES := 0.025 ## Та же доля, что thin.w у кустов в cover.gd


func _initialize() -> void:
	for k in 6:
		var from: ArrayMesh = load("res://cover/models/bush_%d_2.res" % k)
		var a := from.surface_get_arrays(0)
		var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var idx := PackedInt32Array()
		var old: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in range(0, old.size(), 3):
			if uv[old[i]].x < 0.5 or col[old[i]].a < LEAVES:
				idx.append_array(old.slice(i, i + 3))
		a[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		var tool := SurfaceTool.new() # выбросить вершины, на которые никто не ссылается
		tool.create_from(m, 0)
		tool.deindex()
		tool.index()
		m = tool.commit(null, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		print(k, "  треугольников ", old.size() / 3, " → ", idx.size() / 3, "  ", error_string(ResourceSaver.save(m, "res://cover/models/bush_%d_3.res" % k, ResourceSaver.FLAG_COMPRESS)))
	quit()
