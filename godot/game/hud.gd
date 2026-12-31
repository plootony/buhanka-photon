extends CanvasLayer
## Действия справа от прицела, кольцо удержания вокруг него, приборы водителя снизу по центру,
## клавиши водителя вверху слева, прочие — в левом нижнем углу, над ними график к/с (F3), и всплывающие сообщения.

const FpsGraph := preload("res://game/fps_graph.gd")
const WARM := Color(0.93, 0.90, 0.84)  ## цвет всех подписей
const BLOCKED := Color(1.0, 0.68, 0.55)  ## почему нельзя

@onready var prompt_label: Label = $Prompt
@onready var keys_label: Label = $Keys
@onready var help_label: Label = $Help
@onready var actions_box: PanelContainer = $Actions
@onready var actions_list: VBoxContainer = $Actions/List
@onready var toast_label: Label = $Toast

@onready var ring: Control = $Ring

var _toast_time := 0.0
var _progress := 0.0


func _ready() -> void:
	add_to_group(&"hud")
	prompt_label.text = ""
	help_label.text = ""
	keys_label.text = common_keys()
	add_child(FpsGraph.new())
	actions_box.hide()
	toast_label.text = ""
	ring.draw.connect(_draw_ring)
	$Menu.visibility_changed.connect(ring.queue_redraw)  # в меню прицела нет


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


## Клавиши, которые работают везде, и в меню.
static func common_keys() -> String:
	return "%s график fps   %s звук" % [&"fps", &"sound"].map(Net.key_name)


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
			label.modulate = BLOCKED if lines.values()[i] else WARM
	if progress != _progress:
		_progress = progress
		ring.queue_redraw()


## driver — приборы водителя, keys — мелкая строка в углу, help — все клавиши водителя.
func set_keys(driver: String, keys: String, help := "") -> void:
	help_label.text = help
	prompt_label.text = driver
	if get_tree().get_first_node_in_group(&"atmosphere"):
		keys += ("   " if keys else "") + "%s цвет и время" % Net.key_name(&"grade")
	keys_label.text = keys + ("   " if keys else "") + common_keys()


## Прицел — бледная точка ровно в середине экрана.
func _draw_ring() -> void:
	if $Menu.visible:
		return
	ring.draw_circle(Vector2.ZERO, 2.2, Color(0, 0, 0, 0.25), true, -1.0, true)
	ring.draw_circle(Vector2.ZERO, 1.4, Color(WARM, 0.55), true, -1.0, true)
	if _progress > 0.0:
		ring.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 48, Color(0, 0, 0, 0.35), 5.0, true)
		ring.draw_arc(Vector2.ZERO, 22.0, -PI / 2, -PI / 2 + TAU * _progress, 48, Color(WARM, 0.9), 3.0, true)


func toast(text: String) -> void:
	toast_label.text = text
	_toast_time = 3.0
