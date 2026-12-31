class_name PartCare
extends RefCounted
## Правила восстановления детали над числом look (part_look.gd), строго по порядку: помыть, снять ржавчину,
## зашпаклевать, покрасить. Без сцены и сети: спрашивать и в подсказке, и у владельца.
## *_blocked — почему сейчас нельзя ("" — можно). Само действие при запрете возвращает look без изменений.

const RAW := 0    ## prep: ржавчину не трогали
const SANDED := 1 ## на её месте голый металл
const FILLED := 2 ## там же шпаклёвка


static func wash_blocked(look: int) -> String:
	return "" if PartLook.stain(look) > 0 else "Деталь чистая"


static func sand_blocked(look: int) -> String:
	if PartLook.rust(look) == 0:
		return "Ржавчины нет"
	if PartLook.prep(look) != RAW:
		return "Ржавчина уже снята"
	return _dirty(look)


static func fill_blocked(look: int) -> String:
	if PartLook.rust(look) == 0:
		return "Шпаклевать нечего"
	if PartLook.prep(look) == RAW:
		return "Сначала снимите ржавчину"
	if PartLook.prep(look) == FILLED:
		return "Уже зашпаклёвано"
	return _dirty(look)


static func paint_blocked(look: int, color: int) -> String:
	if color < 0 or color > 15:
		return "Нет такой краски"
	if _dirty(look) != "":
		return _dirty(look)
	if PartLook.rust(look) > 0 and PartLook.prep(look) == RAW:
		return "Сначала снимите ржавчину"
	if PartLook.prep(look) == SANDED:
		return "Сначала зашпаклюйте"
	return "Деталь и так целая и этого цвета" if look == PartLook.pack(0, 0, 0, 0, color) else ""


static func washed(look: int) -> int:
	return look if wash_blocked(look) else _with(look, 0, PartLook.prep(look))


static func sanded(look: int) -> int:
	return look if sand_blocked(look) else _with(look, 0, SANDED)


static func filled(look: int) -> int:
	return look if fill_blocked(look) else _with(look, 0, FILLED)


static func painted(look: int, color: int) -> int:
	return look if paint_blocked(look, color) else PartLook.pack(0, 0, 0, 0, color)


## Состояние одним-двумя словами, о детали в женском роде ("" — целая).
static func text(look: int) -> String:
	var rust := PartLook.rust(look)
	var scuff := PartLook.scuff(look)
	var stain := PartLook.stain(look)
	var main := ""
	if PartLook.prep(look) != RAW:
		main = "зашкурена" if PartLook.prep(look) == SANDED else "зашпаклёвана"
	elif rust > 0:
		main = ["местами ржавая", "ржавая", "сильно ржавая"][_stage(rust)]
	elif scuff > 0:
		main = ["слегка поцарапанная", "поцарапанная", "сильно поцарапанная"][_stage(scuff)]
	if stain > (5 if main else 0):  # лёгкие пятна рядом с другим дефектом не называем
		return main + (", " if main else "") + "в пятнах"
	return main


## Заметка у прицела ("" — сказать нечего). wear — исправность агрегата: у прицела помещается одна заметка.
## Говорим только о сильном износе и начатом ремонте, остальное видно и так: на ржавой машине заметка висела бы на каждой детали.
static func note(look: int, wear := "") -> String:
	if PartLook.prep(look) == RAW:
		var levels := [PartLook.rust(look), PartLook.scuff(look), PartLook.stain(look)].map(func(level: int) -> int: return level if level > 10 else 0)
		look = PartLook.pack(levels[0], levels[1], levels[2])
	var state := text(look)
	if state == "":
		return wear
	return (wear + ". " if wear else "") + "Деталь " + state  # не через запятую: вышло бы «Вода 50 %, ржавая»


static func _dirty(look: int) -> String:
	return "Сначала помойте" if PartLook.stain(look) > 0 else ""


## 0, 1, 2 — стадия дефекта: 1–5, 6–10, 11–15.
static func _stage(level: int) -> int:
	return clampi((level - 1) / 5, 0, 2)


static func _with(look: int, stain: int, prep: int) -> int:
	return PartLook.pack(PartLook.rust(look), PartLook.scuff(look), stain, prep, PartLook.paint(look))
