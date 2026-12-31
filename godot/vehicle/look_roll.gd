class_name LookRoll
extends RefCounted
## Начальный износ машины: одно зерно — одни и те же детали. Бросает хозяин, когда создаёт машину,
## остальные получают готовое в Bukhanka.net_looks.

enum Mode { WORN, RUSTY, PERFECT, MIXED }
const NAMES: Array[String] = ["потрёпанная", "ржавая", "идеальная", "вразнобой"]

## Средние ржавчина, царапины и пятна.
const BASE := {Mode.WORN: Vector3(4.5, 5.0, 4.5), Mode.RUSTY: Vector3(10.0, 8.0, 7.0)}
const TILT := 0.15 ## Насколько один борт или конец машины может быть хуже другого
const VISIBLE: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, Bukhanka.LOOK_COVER] ## Из них выбивающаяся деталь: её когда-то заменили

## По порядку net_looks: место (x — влево, y — вперёд, доли машины) и во сколько раз больше среднего ржавчины, царапин, пятен.
const SPOTS := [
	[Vector2(1, 0.8), Vector3(1.25, 1.2, 1.0)], [Vector2(-1, 0.8), Vector3(1.25, 1.2, 1.0)], [Vector2(-1, 0), Vector3(1.15, 1.2, 1.0)],
	[Vector2(0.4, -1), Vector3(1.05, 1.0, 1.1)], [Vector2(-0.4, -1), Vector3(1.05, 1.0, 1.1)],
	[Vector2(1, 0.7), Vector3(1.1, 1.2, 1.2)], [Vector2(-1, 0.7), Vector3(1.1, 1.2, 1.2)],
	[Vector2(1, -0.7), Vector3(1.1, 1.2, 1.2)], [Vector2(-1, -0.7), Vector3(1.1, 1.2, 1.2)],
	[Vector2(0, 0.5), Vector3(0.7, 0.4, 1.6)], [Vector2(0, 1), Vector3(0.9, 0.6, 1.0)], [Vector2(0.8, 0.3), Vector3(0.4, 0.6, 1.0)],
	[Vector2(0, 0.7), Vector3(0, 0.6, 1.0)], [Vector2(0.7, 0), Vector3(0.9, 0.7, 1.1)],
	[Vector2(0, 0.4), Vector3(0.5, 1.0, 1.1)], [Vector2(0, 0.3), Vector3(0.4, 0.6, 1.2)],
	[Vector2(0, 1), Vector3(1.35, 1.3, 1.1)], [Vector2(1, 0), Vector3(1.15, 1.1, 1.0)], [Vector2(-1, 0), Vector3(1.15, 1.1, 1.0)],
	[Vector2(0, -1), Vector3(1.0, 1.0, 1.1)], [Vector2(0, 0), Vector3(0.5, 0.4, 0.8)],
	[Vector2(0, 0), Vector3(1.4, 0.8, 1.5)],
]


static func roll(mode: int, from_seed: int) -> Array[int]:
	var rng := RandomNumberGenerator.new()
	rng.seed = from_seed
	var out: Array[int] = []
	out.resize(Bukhanka.LOOK_COUNT)
	if mode == Mode.MIXED:
		for i in out.size():
			out[i] = _any(rng, i)
	elif BASE.has(mode):
		var tilts: Array[Vector2] = []
		for k in 3:
			tilts.append(Vector2(rng.randf_range(-TILT, TILT), rng.randf_range(-TILT, TILT)))
		for i in out.size():
			var level := Vector3.ZERO
			for k in 3:
				var mean: float = BASE[mode][k] * SPOTS[i][1][k]
				if mean > 0.0:
					level[k] = mean * (1.0 + tilts[k].dot(SPOTS[i][0])) + rng.randf_range(-1.0, 1.0)
			out[i] = PartLook.pack(roundi(level.x), roundi(level.y), roundi(level.z))
		_swap_some(rng, out, mode)
	return out


## Одну-две детали когда-то заменили: на почти новую или, у потрёпанной, на совсем ржавую.
static func _swap_some(rng: RandomNumberGenerator, out: Array[int], mode: int) -> void:
	var left := VISIBLE.duplicate()
	for n in rng.randi_range(1, 2):
		var i: int = left.pop_at(rng.randi_range(0, left.size() - 1))
		if mode == Mode.WORN and rng.randf() < 0.5:
			out[i] = PartLook.pack(rng.randi_range(12, 14), rng.randi_range(9, 12), rng.randi_range(6, 9))
		else:
			out[i] = PartLook.pack(0, rng.randi_range(0, 2), rng.randi_range(0, 1))


## Вразнобой: для проверки вида, поэтому попадаются все стадии, начатый ремонт и чужой цвет.
static func _any(rng: RandomNumberGenerator, i: int) -> int:
	if rng.randf() < 0.2 or i in [Bukhanka.LOOK_PARTS.find(Bukhanka.Part.BELT), Bukhanka.LOOK_PARTS.find(Bukhanka.Part.CLUTCH)]:  # у ремня и диска сцепления износа не видно
		return 0
	var painted := i <= Bukhanka.Part.WHEEL_RR or (i >= Bukhanka.LOOK_BODY and i < Bukhanka.LOOK_CHASSIS)
	var rust := rng.randi_range(0, 15) if SPOTS[i][1].x > 0.0 else 0
	var prep := rng.randi_range(1, 2) if painted and rust > 0 and rng.randf() < 0.3 else 0
	var stain := 0 if prep else rng.randi_range(0, 15)  # шкурят и шпаклюют только чистое
	return PartLook.pack(rust, rng.randi_range(0, 15), stain, prep, rng.randi_range(1, 15) if painted and rng.randf() < 0.35 else 0)
