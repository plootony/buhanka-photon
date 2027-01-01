extends Node3D
## Общее у всех тестов: проверка, итог, клавиши, ровная дорога, машина без сети. Сам тест — в _run().

const LocalSync := preload("res://game/local_sync.gd")
const DT := 1.0 / 120.0
const FAR := Vector3(2000, 0, 0) ## Вдали от мира: здесь кладут ровную дорогу


## Асфальт без земли под ним.
class Strip extends StaticBody3D:
	func get_surface(_p: Vector3) -> Vector2:
		return ForestGround.ROAD


## Владение по желанию теста.
class Owner extends LocalSync:
	var mine := true

	func has_authority() -> bool:
		return mine


## Машина с севшим аккумулятором.
class DeadBattery extends Bukhanka:
	## Та же машина из сцены; смена скрипта сбрасывает её настройки, поэтому возвращаем их.
	static func make() -> Node:
		var car: Node = load("res://vehicle/bukhanka.tscn").instantiate()
		var tuned := [&"wheel_radius", &"max_steer_deg", &"final_drive"].map(func(n: StringName) -> Array: return [n, car.get(n)])
		car.set_script(DeadBattery)
		for it: Array in tuned:
			car.set(it[0], it[1])
		return car

	func starter_refusal() -> String:
		return "Аккумулятор сел"


var failed := 0


func _ready() -> void:
	ItemTable.returning = false # тесты держат ссылки на лежащие предметы
	_test.call_deferred()


func _test() -> void:
	await _run()
	print("ИТОГ: ", "все проверки пройдены" if failed == 0 else "не пройдено: %d" % failed)
	get_tree().quit(failed)


func _run() -> void:
	pass


func check(title: String, ok: bool, info := "") -> void:
	if not ok:
		failed += 1
	print("[%s] %s  %s" % ["ok" if ok else "НЕТ", title, info])


func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _key(key: Key, down: bool, unicode := 0) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.unicode = unicode
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _tap(key: Key, unicode := 0) -> void:
	_key(key, true, unicode)
	_key(key, false, unicode)


## Полоса шириной size.x и длиной size.y, at — середина её верха, deg — уклон.
func _strip(size: Vector2, at := FAR, deg := 0.0) -> Strip:
	var strip := Strip.new()
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 1, size.y)
	col.shape = box
	strip.add_child(col)
	strip.rotation.x = deg_to_rad(deg)
	strip.position = at + strip.basis * Vector3.DOWN * 0.5
	add_child(strip)
	return strip


## Машина стоит на месте и сама ничего не считает: состояние задаёт тест.
func _still_car(mine: bool, script: GDScript = null) -> Bukhanka:
	var car: Node = load("res://vehicle/bukhanka.tscn").instantiate()
	if script:
		car.set_script(script)
	car.get_node(^"FusionSharedReplicator").free()
	var sync := Owner.new()
	sync.mine = mine
	sync.name = "FusionSharedReplicator"
	car.add_child(sync)
	add_child(car)
	car.set_physics_process(false)
	(car as Bukhanka).freeze = true
	return car
