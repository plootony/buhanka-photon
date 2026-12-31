class_name Pools
## Где лужи — для процессора. Формулы те же, что рисуют road.gdshader (низины полотна) и land.gdshaderinc (кювет);
## опущен только мелкий шум, который рвёт край. Меняешь там — меняй и здесь.

const LEVEL := Vector2(0.745, 0.555) ## Порог лужи: вдали от озера и у озера, меньше — луж больше
const FINE := 256 ## Точек шума на сторону
const SOFT := 64 ## Для низин полотна: шейдер берёт шум без мелочи, уровень 4,3
const CELL := 16.0 ## Дальше от дороги луж нет, м
const OFF := 0.35 ## Выше или ниже поверхности на столько — уже не в луже, м

static var _fine: PackedFloat32Array ## Все четыре канала подряд
static var _soft: PackedFloat32Array
static var _near := {} ## Клетка CELL × CELL → точка дороги, от которой искать ближайшую


## Лужа под точкой: 0 — сухо, 1 — полная.
static func depth(p: Vector3) -> float:
	if not Land.live:
		return 0.0
	if p.y < Land.WATER and Land.shore_distance(p.x, p.z) < 2.0: # озеро
		return smoothstep(0.0, 0.05, Land.WATER - p.y)
	var wet := clampf(Mood.wetness, 0.0, 1.0)
	if wet == 0.0:
		return 0.0
	prepare()
	var cell := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _near.has(cell):
		return 0.0
	var road := Land.road
	var last := road.size() - 2
	var i := mini(Land.slide(p, _near[cell]), last)
	var a := road[i]
	var along := road[i + 1] - a
	if i > 0 and (p.x - a.x) * along.x + (p.z - a.z) * along.z < 0.0:
		i -= 1
		a = road[i]
		along = road[i + 1] - a
	var flat := along.x * along.x + along.z * along.z
	var t := ((p.x - a.x) * along.x + (p.z - a.z) * along.z) / flat
	var u := ((p.z - a.z) * along.x - (p.x - a.x) * along.z) / sqrt(flat)
	var side := absf(u)
	var pool := 0.0
	if side < 4.6:
		if absf(p.y - a.y - along.y * t) < OFF:
			var s := (i + t) * Land.road_step
			var slope := absf((road[mini(i + 2, last)] - road[maxi(i - 1, 0)]).normalized().y)
			var pass_ := _pass(s)
			pool = smoothstep(0.0, 0.022, deep(u, s, slope, wet)) * (1.0 - smoothstep(3.6 - 0.8 * pass_, 4.6 - 0.9 * pass_, side))
	if side > 4.2 and side < 12.0:
		pool = maxf(pool, _ditch(p, side, wet) * smoothstep(4.2, 5.8, side))
	return pool


## Насколько полотно ниже уровня воды: больше нуля — лужа. u, s — метры поперёк и вдоль, slope — уклон.
static func deep(u: float, s: float, slope: float, wet := 1.0) -> float:
	prepare()
	var rut := exp(-pow((absf(absf(u) - 1.75) - 0.78) / 0.32, 2.0))
	var low := _soft_at(u / 12.0, s / 29.0) * 0.62 + _at(u / 47.0 + 0.3, s / 117.0, 2) * 0.38 \
			+ 0.05 * rut - 0.05 * exp(-u * u * 4.0) + 0.05 * smoothstep(2.0, 3.3, absf(u))
	var lake := smoothstep(880.0, 1000.0, s) * (1.0 - smoothstep(1520.0, 1650.0, s))
	return low - lerpf(lerpf(LEVEL.x, LEVEL.y, lake), 1.0, smoothstep(0.025, 0.08, slope)) - 0.10 * _pass(s) - (1.0 - wet) * 0.6


## Низины земли, 0..1: вода стоит примерно с 0,7.
static func level(x: float, z: float) -> float:
	prepare()
	return _at(z / 47.0, x / 47.0, 0) * 0.55 + _at(x / 310.0, z / 310.0, 1) * 0.45 + 0.10 * _at(x / 9.0, z / 9.0, 2)


## Распаковать шум и разложить дорогу по клеткам. Зовёт surface.gd при загрузке, чтобы не дёрнуло на ходу.
static func prepare() -> void:
	if not _fine.is_empty():
		return
	var img := preload("res://surface/tex/noise.png").get_image()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	while img.get_width() > FINE:
		img.shrink_x2()
	_fine = _floats(img)
	while img.get_width() > SOFT:
		img.shrink_x2()
	var half := img.duplicate() as Image
	half.shrink_x2()
	var blur := _floats(half)
	var all := _floats(img)
	_soft.resize(SOFT * SOFT)
	for y in SOFT:
		for x in SOFT: # между уровнями 4 и 5, как в шейдере
			_soft[y * SOFT + x] = lerpf(all[(y * SOFT + x) * 4], _mix(blur, SOFT >> 1, (x + 0.5) / SOFT, (y + 0.5) / SOFT, 4, 0), 0.3)
	for i in Land.road.size() - 1:
		var c := Vector2i(floori(Land.road[i].x / CELL), floori(Land.road[i].z / CELL))
		for k in 9:
			var to := c + Vector2i(k % 3 - 1, k / 3 - 1)
			if not _near.has(to):
				_near[to] = i


## Кювет: лужи в низинах ровной земли.
static func _ditch(p: Vector3, side: float, wet: float) -> float:
	var ragged := _at(p.z / 47.0, p.x / 47.0, 2) * 0.6 + _at(p.x / 9.0, p.z / 9.0, 1) * 0.4
	var ditch := side + (ragged - 0.5) * 3.0
	var pool := wet * smoothstep(6.2, 7.6, ditch) * (1.0 - smoothstep(8.5, 10.5, ditch))
	if pool < 0.25:
		return 0.0
	pool *= smoothstep(0.66, 0.78, level(p.x, p.z))
	if pool < 0.25 or absf(p.y - Land.height(p.x, p.z)) > OFF:
		return 0.0
	var n := Vector3(Land.height(p.x - 2.0, p.z) - Land.height(p.x + 2.0, p.z), 4.0, Land.height(p.x, p.z - 2.0) - Land.height(p.x, p.z + 2.0))
	return smoothstep(0.25, 0.4, pool * smoothstep(0.985, 0.995, n.normalized().y))


## Перевал: асфальт под грязью.
static func _pass(s: float) -> float:
	return smoothstep(1925.0, 1965.0, s) * (1.0 - smoothstep(2085.0, 2130.0, s))


static func _floats(img: Image) -> PackedFloat32Array:
	var copy := img.duplicate() as Image
	copy.convert(Image.FORMAT_RGBAF)
	return copy.get_data().to_float32_array()


static func _at(u: float, v: float, channel: int) -> float:
	return _mix(_fine, FINE, u, v, 4, channel)


static func _soft_at(u: float, v: float) -> float:
	return _mix(_soft, SOFT, u, v, 1, 0)


## Выборка с повтором, как filter_linear. n — степень двойки.
static func _mix(from: PackedFloat32Array, n: int, u: float, v: float, step: int, channel: int) -> float:
	var x := u * n - 0.5
	var y := v * n - 0.5
	var i := floori(x)
	var j := floori(y)
	x -= i
	y -= j
	var i1 := (i + 1) & (n - 1)
	var row := (j & (n - 1)) * n
	var row1 := ((j + 1) & (n - 1)) * n
	i &= n - 1
	return lerpf(lerpf(from[(row + i) * step + channel], from[(row + i1) * step + channel], x),
			lerpf(from[(row1 + i) * step + channel], from[(row1 + i1) * step + channel], x), y)
