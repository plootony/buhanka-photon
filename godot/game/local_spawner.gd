extends Node
## Локальный тест: создаёт и убирает объекты вместо FusionSpawner, без сети.
## Зовут его так же, а у каждого объекта FusionSharedReplicator заменён на LocalSync.

const LocalSync := preload("res://game/local_sync.gd")
const SYNC := ^"FusionSharedReplicator"

var _scenes: Array[PackedScene] = []


## Встать на место сетевого спавнера: то же имя, те же группы и сцены.
static func replace(net_spawner: Node) -> Node:
	var local := new()
	for i in net_spawner.get_spawnable_scene_count():
		local.add_spawnable_scene(net_spawner.get_spawnable_scene(i))
	var parent := net_spawner.get_parent()
	local.name = net_spawner.name
	parent.remove_child(net_spawner)
	net_spawner.queue_free()
	local.add_to_group(&"spawner")
	parent.add_child(local)
	return local


func add_spawnable_scene(scene: PackedScene) -> void:
	_scenes.append(scene)


func spawn(scene: PackedScene) -> Node:
	if scene not in _scenes:
		push_error("Сцена не зарегистрирована в спавнере: %s" % scene.resource_path)  # в сети она бы тоже не появилась
		return null
	var node := scene.instantiate()
	# До добавления в дерево: в _ready объект уже берёт sync и подписывается на его сигналы.
	var old := node.get_node(SYNC)
	var sync := LocalSync.new()
	sync.name = old.name
	node.remove_child(old)
	old.free()
	node.add_child(sync)
	get_parent().add_child(node, true)
	# Место и поля задают сразу после spawn(), поэтому сообщаем о появлении чуть позже.
	sync.announce.call_deferred()
	return node


func despawn(node: Node) -> void:
	node.queue_free()
