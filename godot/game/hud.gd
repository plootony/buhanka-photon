extends CanvasLayer
## Действия справа от прицела, кольцо удержания вокруг него, приборы водителя снизу по центру,
## прочие клавиши в левом нижнем углу и всплывающие сообщения.

const BLOCKED := Color(1.0, 0.68, 0.55)  ## почему нельзя

@onready var prompt_label: Label = $Prompt
@onready var keys_label: Label = $Keys
@onready var actions_box: PanelContainer = $Actions
@onready var actions_list: VBoxContainer = $Actions/List
@onready var toast_label: Label = $Toast

@onready var ring: Control = $Ring

var _toast_time := 0.0
var _progress := 0.0


func _ready() -> void:
	add_to_group(&"hud")
	prompt_label.text = ""
	keys_label.text = sound_key()  # в меню других клавиш нет
	actions_box.hide()
	toast_label.text = ""
	ring.draw.connect(_draw_ring)


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			toast_label.text = ""


## Звук выключается целиком и для всех: в меню, пешком, за рулём.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"sound"):
		var off := not AudioServer.is_bus_mute(0)
		AudioServer.set_bus_mute(0, off)
		toast("Звук выключен" if off else "Звук включён")


static func sound_key() -> String:
	return "%s звук" % Net.key_name(&"sound")


## lines: строка -> true, если это причина запрета.
func set_actions(lines: Dictionary, progress: float) -> void:
	actions_box.visible = not lines.is_empty()
	while actions_list.get_child_count() < lines.size():
		actions_list.add_child(Label.new())
	for i in actions_list.get_child_count():
		var label := actions_list.get_child(i) as Label
		label.visible = i < lines.size()
		if label.visible:
			label.text = lines.keys()[i]
			label.modulate = BLOCKED if lines.values()[i] else Color.WHITE
	if progress != _progress:
		_progress = progress
		ring.queue_redraw()


## driver — приборы и клавиши водителя, keys — мелкая строка в углу.
func set_keys(driver: String, keys: String) -> void:
	prompt_label.text = driver
	keys_label.text = keys + ("   " if keys else "") + sound_key()


func _draw_ring() -> void:
	if _progress > 0.0:
		ring.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 48, Color(0, 0, 0, 0.45), 6.0, true)
		ring.draw_arc(Vector2.ZERO, 22.0, -PI / 2, -PI / 2 + TAU * _progress, 48, Color.WHITE, 4.0, true)


func toast(text: String) -> void:
	toast_label.text = text
	_toast_time = 3.0
