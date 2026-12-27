extends Node
## Локальный тест: стоит на месте FusionSharedReplicator под тем же именем.
## Сети нет, поэтому всё и всегда принадлежит единственному игроку, просьбы о владении ни к чему не ведут.
## Сигналы владения нужны только для подписки: владелец не меняется, и они не приходят.

signal spawned
@warning_ignore_start("unused_signal")
signal authority_changed(has_authority: bool)
signal authority_requested(requester_id: int)
signal authority_response(accepted: bool)
@warning_ignore_restore("unused_signal")


func has_authority() -> bool:
	return true


func get_owner_id() -> int:
	return Net.LOCAL_ID


func want_authority(_want: bool, _send_interval := 0) -> void:
	pass


## Зовёт LocalSpawner, когда тот, кто создал объект, уже поставил его на место.
func announce() -> void:
	spawned.emit()
