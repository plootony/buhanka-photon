class_name Horizon
extends MeshInstance3D
## Земля за краем карты: холмы на 2,5 км вокруг, чтобы края не было видно. Дальше стоят хребты неба.

const OUT: Array[float] = [-24.0, 0.0, 30.0, 80.0, 160.0, 280.0, 450.0, 700.0, 1100.0, 1700.0, 2600.0]
const STEP := 25.0


func _ready() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.0011
	noise.fractal_octaves = 4
	var r := Land.rect()
	var c := r.get_center()
	var edge := PackedVector2Array()
	var corners: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for k in 4:
		var a := corners[k]
		var b := corners[(k + 1) % 4]
		var n := int(a.distance_to(b) / STEP)
		for i in n:
			edge.append(a.lerp(b, float(i) / n))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in edge:
		var dir := ((p - c) / (r.size * 0.5)).normalized()
		var at_edge := Land.height(p.x, p.y)
		for d in OUT:
			var q := p + dir * d
			var hill := 34.0 + noise.get_noise_2dv(q) * 85.0 + clampf(d / 2600.0, 0.0, 1.0) * 45.0
			var y := lerpf(at_edge, hill, smoothstep(0.0, 420.0, d)) - (0.4 if d == 0.0 else 3.0 if d < 0.0 else 0.0)
			tool.add_vertex(Vector3(q.x, y, q.y))
	var m := OUT.size()
	for i in edge.size():
		var j := (i + 1) % edge.size()
		for k in m - 1:
			for v: int in [i * m + k, i * m + k + 1, j * m + k, j * m + k, i * m + k + 1, j * m + k + 1]:
				tool.add_index(v)
	tool.generate_normals()
	mesh = tool.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://mood/horizon.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
