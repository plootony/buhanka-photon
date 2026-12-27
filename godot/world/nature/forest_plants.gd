class_name ForestPlants
extends RefCounted
## Список растений леса и их размеры. Расстановка и столкновения берут числа только отсюда, а не из моделей:
## так они не зависят от графики. Модель обязана этим числам соответствовать.

enum Kind { BIRCH, PINE, SPRUCE, YOUNG, BUSH, STUMP, LOG, ROCK }

## Варианты: h — высота (у бревна длина), r — радиус ствола на высоте груди, wide — радиус веток ниже 3 м.
const SIZES := {
	Kind.BIRCH: [{h = 15.0, r = 0.11, wide = 0.3}, {h = 17.5, r = 0.14, wide = 0.3}, {h = 12.5, r = 0.09, wide = 0.4}],
	Kind.PINE: [{h = 20.0, r = 0.17, wide = 0.3}, {h = 22.5, r = 0.2, wide = 0.3}, {h = 18.0, r = 0.14, wide = 0.3}],
	Kind.SPRUCE: [{h = 18.0, r = 0.17, wide = 2.7}, {h = 13.5, r = 0.12, wide = 2.3}],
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
const SIDES := 4 ## С скольких сторон снята дальняя картинка дерева
const SINK := 0.35 ## Настолько модель уходит в землю
static var _shared := {}


static func title(kind: Kind, variant: int) -> String:
	return "%s_%d" % [(Kind.keys()[kind] as String).to_lower(), variant]


## Модель растения. level: 0 — подробная, 1 — простая, 2 — самая простая, только у деревьев. Собирает их tools/world/build.sh.
static func mesh(kind: Kind, variant: int, level := 1) -> Mesh:
	return load("%s%s_%d.res" % [MODELS, title(kind, variant), level])


## Текстуры всей природы одним набором слоёв.
static func layers(name: String) -> Texture2DArray:
	if not _shared.has(name):
		var tex := Texture2DArray.new()
		var images: Array[Image] = []
		images.assign((load(MODELS + name + ".res") as Resource).get_meta(&"images"))
		tex.create_from_images(images)
		_shared[name] = tex
	return _shared[name]


## Отпустить общие текстуры, когда леса больше нет.
static func forget() -> void:
	_shared.clear()


## Деревья по порядку столбцов дальней картинки: Vector2i(вид, вариант).
static func trees() -> Array[Vector2i]:
	var list: Array[Vector2i] = []
	for kind: Kind in SIZES:
		if is_tree(kind):
			for i: int in SIZES[kind].size():
				list.append(Vector2i(kind, i))
	return list


static func grass(i: int) -> Mesh:
	return load("%sgrass_%d_0.res" % [MODELS, i])


static func material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://world/nature/forest_plant.gdshader")
	mat.set_shader_parameter("color_map", layers("color_ultra" if Gfx.ultra else "color_potato"))
	if Gfx.ultra:
		mat.set_shader_parameter("bump_map", layers("bump_ultra"))
		mat.set_shader_parameter("bumpy", true)
		mat.set_shader_parameter("gain", 1.0)
		mat.set_shader_parameter("leaf_gain", 1.8)
	return mat
