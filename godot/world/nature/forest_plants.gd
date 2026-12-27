class_name ForestPlants
extends RefCounted
## Список растений леса и их размеры. Расстановка и столкновения берут числа только отсюда, а не из моделей:
## так они не зависят от графики. Модель обязана этим числам соответствовать.

enum Kind { BIRCH, PINE, SPRUCE, YOUNG, BUSH, STUMP, LOG, ROCK }

## Варианты: h — высота (у бревна длина), r — радиус ствола на высоте груди, wide — радиус веток ниже 3 м.
const SIZES := {
	Kind.BIRCH: [{h = 15.0, r = 0.11, wide = 0.3}, {h = 17.5, r = 0.14, wide = 0.3}, {h = 12.5, r = 0.09, wide = 0.4}],
	Kind.PINE: [{h = 20.0, r = 0.17, wide = 0.3}, {h = 22.5, r = 0.2, wide = 0.3}, {h = 18.0, r = 0.14, wide = 0.3}],
	Kind.SPRUCE: [{h = 18.0, r = 0.17, wide = 2.6}, {h = 13.5, r = 0.12, wide = 2.1}],
	Kind.YOUNG: [{h = 2.2, r = 0.0, wide = 0.9}, {h = 2.8, r = 0.0, wide = 0.7}],
	Kind.BUSH: [{h = 1.8, r = 0.0, wide = 1.1}, {h = 2.4, r = 0.0, wide = 1.3}],
	Kind.STUMP: [{h = 0.45, r = 0.2, wide = 0.3}, {h = 0.6, r = 0.26, wide = 0.4}],
	Kind.LOG: [{h = 6.0, r = 0.13, wide = 3.0}, {h = 7.5, r = 0.17, wide = 3.8}],
	Kind.ROCK: [{h = 0.45, r = 0.3, wide = 0.3}, {h = 0.7, r = 0.45, wide = 0.5}, {h = 0.3, r = 0.2, wide = 0.2}],
}
const TRUNK_TOP := 5.0 ## Столкновение ствола до этой высоты: выше машина и игрок не достают
const TRUNK_ROOT := 0.5 ## и настолько уходит в землю
const ROCK_MIN := 0.15 ## Радиус камня, с которого в него упираются (камень от 0,3 м)


static func is_tree(kind: Kind) -> bool:
	return kind <= Kind.SPRUCE


static func is_round(kind: Kind) -> bool:
	return kind == Kind.ROCK


# --- модели ---------------------------------------------------------------

const MODELS := "res://world/nature/plants/"
static var _stubs := {}


static func title(kind: Kind, variant: int) -> String:
	return "%s_%d" % [(Kind.keys()[kind] as String).to_lower(), variant]


static func ready_made() -> bool:
	return ResourceLoader.exists(MODELS + title(Kind.BIRCH, 0) + ".res")


## Модель растения. Пока они не собраны (tools/world), вместо них простая болванка тех же размеров.
static func mesh(kind: Kind, variant: int) -> Mesh:
	var name := title(kind, variant)
	if ResourceLoader.exists(MODELS + name + ".res"):
		return load(MODELS + name + ".res")
	if not _stubs.has(name):
		_stubs[name] = _stub(kind, SIZES[kind][variant])
	return _stubs[name]


static func _stub(kind: Kind, info: Dictionary) -> Mesh:
	var st := SurfaceTool.new()
	var h: float = info.h
	var bark := {Kind.BIRCH: Color(0.62, 0.6, 0.56), Kind.PINE: Color(0.36, 0.22, 0.13), Kind.BUSH: Color(0.2, 0.15, 0.11)}.get(kind, Color(0.17, 0.13, 0.1)) as Color
	var green := Color(0.05, 0.085, 0.045)
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		Kind.ROCK:
			var ball := SphereMesh.new()
			ball.radius = info.r
			ball.height = info.r * 2.0
			ball.radial_segments = 8
			ball.rings = 4
			_add(st, ball, Transform3D(Basis(), Vector3.UP * (h - info.r)), Color(0.24, 0.24, 0.23))
		Kind.LOG:
			_add(st, _cone(info.r, info.r * 0.8, h), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO), bark)
		Kind.STUMP:
			_add(st, _cone(info.r * 1.2, info.r, h + 0.2), Transform3D(Basis(), Vector3.UP * (h - 0.2) * 0.5), bark)
		Kind.BUSH:
			for k in 7:
				var out := Basis(Vector3.UP, k * 2.4) * Basis(Vector3.BACK, 0.12 + 0.07 * k)
				_add(st, _cone(0.015, 0.004, h), Transform3D(out, out.y * h * 0.5), bark)
		_:
			var r := maxf(info.r, 0.02)
			_add(st, _cone(r * 1.25, r * 0.2, h + 0.3), Transform3D(Basis(), Vector3.UP * (h - 0.3) * 0.5), bark)
			if kind == Kind.PINE:
				_add(st, _cone(h * 0.09, h * 0.03, h * 0.3), Transform3D(Basis(), Vector3.UP * h * 0.86), green)
			elif kind == Kind.SPRUCE or (kind == Kind.YOUNG and info.h < 2.5):
				_add(st, _cone(info.wide, 0.02, h * 0.92), Transform3D(Basis(), Vector3.UP * h * 0.55), green)
			else:
				for k in 9:
					var y := h * (0.42 + 0.055 * k)
					var out := Basis(Vector3.UP, k * 2.4) * Basis(Vector3.BACK, 0.75)
					var l := h * (0.2 - 0.012 * k)
					_add(st, _cone(r * 0.35, 0.005, l), Transform3D(out, Vector3.UP * y + out.y * l * 0.5), bark)
	return st.commit()


static func _cone(low: float, top: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.bottom_radius = low
	m.top_radius = top
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	m.cap_bottom = false
	return m


static func _add(st: SurfaceTool, part: PrimitiveMesh, at: Transform3D, color: Color) -> void:
	var a := part.get_mesh_arrays()
	for i: int in a[Mesh.ARRAY_INDEX]:
		st.set_color(color)
		st.set_normal((at.basis * (a[Mesh.ARRAY_NORMAL][i] as Vector3)).normalized())
		st.add_vertex(at * (a[Mesh.ARRAY_VERTEX][i] as Vector3))
