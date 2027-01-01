class_name Carpet
extends Node3D
## Ковёр листьев на земле вокруг камеры: неподвижные плитки 10 м с одним узором, а что где лежит, решает leaf.gdshader по карте.

const TILE := 10.0
const SIDE := 4 ## Через столько плиток узор повторяется
const PER_SIDE := 16 ## Листьев на сторону плитки
const NEAR := 10.0 ## Дальше сетка попроще

var _sets := {} ## Vector3i(i, j, 0 — вблизи, 1 — подальше) → MultiMesh
var _tiles := {} ## Vector2i(i, j) → MultiMeshInstance3D
var _bounds := {} ## Vector2i участка SIDE × SIDE плиток → Vector2 (низ, верх) или Vector2.ZERO — пусто
var _last := Vector3.INF
var _reach := 34.0
var _material: ShaderMaterial


func _init(material: ShaderMaterial, near: Mesh, far: Mesh) -> void:
	_material = material
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var n := PER_SIDE * PER_SIDE
	var step := TILE / PER_SIDE
	for k in SIDE * SIDE:
		var order := range(n)
		for i in range(n - 1, 0, -1): # перемешать своим генератором, чтобы узор был постоянным
			var j := rng.randi_range(0, i)
			var t: int = order[i]
			order[i] = order[j]
			order[j] = t
		var buf := PackedFloat32Array()
		buf.resize(n * 16)
		for r in n:
			var c: int = order[r]
			var a := rng.randf() * TAU
			var o := r * 16
			buf[o] = cos(a)
			buf[o + 2] = sin(a)
			buf[o + 3] = (c % PER_SIDE + rng.randf()) * step
			buf[o + 5] = 1.0
			buf[o + 8] = -sin(a)
			buf[o + 10] = cos(a)
			buf[o + 11] = (c / PER_SIDE + rng.randf()) * step
			buf[o + 12] = (r + 0.5) / n
			buf[o + 13] = rng.randf()
			buf[o + 14] = rng.randf()
			buf[o + 15] = rng.randf()
		_sets[Vector3i(k % SIDE, k / SIDE, 0)] = Gfx.batch(near, buf)
		_sets[Vector3i(k % SIDE, k / SIDE, 1)] = Gfx.batch(far, buf)


## Другая дальность. Лист съёживается к ней сам, см. leaf.gdshader.
func spread(new_reach: float) -> void:
	_reach = new_reach
	_material.set_shader_parameter(&"reach", _reach)
	_last = Vector3.INF


## Расставить плитки вокруг точки. Дёшево: работает, только когда камера сдвинулась на метр.
func follow(eye: Vector3) -> void:
	if eye.distance_squared_to(_last) < 1.0:
		return
	_last = eye
	var live := {}
	var at := Vector2(eye.x, eye.z)
	for j in range(floori((at.y - _reach) / TILE), floori((at.y + _reach) / TILE) + 1):
		for i in range(floori((at.x - _reach) / TILE), floori((at.x + _reach) / TILE) + 1):
			var key := Vector2i(i, j)
			var from := Vector2(key) * TILE
			var d := at.distance_to(at.clamp(from, from + Vector2(TILE, TILE)))
			var y := _height(Vector2i((Vector2(key) / SIDE).floor()))
			if d >= _reach or y == Vector2.ZERO:
				continue
			live[key] = true
			var node: MultiMeshInstance3D = _tiles.get(key)
			if node == null:
				node = MultiMeshInstance3D.new()
				node.material_override = _material
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.layers = Mirror.HIDDEN
				node.position = Vector3(from.x, 0.0, from.y)
				node.custom_aabb = AABB(Vector3(-0.8, y.x - 0.5, -0.8), Vector3(TILE + 1.6, y.y - y.x + 2.5, TILE + 1.6))
				add_child(node)
				_tiles[key] = node
			var m: MultiMesh = _sets[Vector3i(posmod(i, SIDE), posmod(j, SIDE), 0 if d < NEAR else 1)]
			if node.multimesh != m:
				node.multimesh = m
	for key: Vector2i in _tiles.keys():
		if not live.has(key):
			_tiles[key].queue_free()
			_tiles.erase(key)


## Низ и верх земли в участке SIDE × SIDE плиток; ноль — вода или край карты.
func _height(k: Vector2i) -> Vector2:
	if _bounds.has(k):
		return _bounds[k]
	var span := TILE * SIDE
	var y := Vector2(INF, -INF)
	for b in 9:
		for a in 9:
			var h := Land.height((k.x + a / 8.0) * span, (k.y + b / 8.0) * span)
			y = Vector2(minf(y.x, h), maxf(y.y, h))
	if y.y < -0.5 or not Land.rect().intersects(Rect2(Vector2(k) * span, Vector2(span, span))):
		y = Vector2.ZERO
	_bounds[k] = y
	return y
