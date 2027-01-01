class_name ItemRounds
extends Node
## Общий обход предметов и бочек: то, что проверяют изредка, — одним скриптом на всех, а не у каждого своим. Живёт в Net.

var _slow: Array[Node] = [] ## Каждого смотрим раз в секунду
var _fast: Array[Node] = [] ## А этих — пять раз
var _at := 0.0
var _at_fast := 0.0


## Вставший в обход получает зов look_round(), пока не уйдёт из дерева.
func join(who: Node, fast := false) -> void:
	var list := _fast if fast else _slow
	list.append(who)
	who.tree_exiting.connect(leave.bind(who), CONNECT_ONE_SHOT)


func leave(who: Node) -> void:
	_slow.erase(who)
	_fast.erase(who)


func _physics_process(delta: float) -> void:
	_at = _walk(_slow, _at, delta)
	_at_fast = _walk(_fast, _at_fast, delta * 5.0)


func _walk(list: Array[Node], from: float, share: float) -> float:
	var n := list.size()
	if n == 0:
		return 0.0
	var to := from + n * share
	for i in range(int(from), mini(int(to), n)):
		if i < list.size(): # зов мог кого-то убрать
			list[i].look_round()
	return to if to < n else 0.0
