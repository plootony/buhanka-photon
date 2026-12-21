extends CanvasLayer
## Подсказка с клавишами по центру снизу, кольцо удержания у прицела и всплывающие сообщения.

@onready var prompt_label: Label = $Prompt
@onready var toast_label: Label = $Toast

@onready var ring: Control = $Ring

var _toast_time := 0.0
var _progress := 0.0


func _ready() -> void:
	add_to_group(&"hud")
	prompt_label.text = ""
	toast_label.text = ""
	ring.draw.connect(_draw_ring)


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			toast_label.text = ""


func set_actions(text: String, progress: float) -> void:
	prompt_label.text = text
	if progress != _progress:
		_progress = progress
		ring.queue_redraw()


func _draw_ring() -> void:
	if _progress > 0.0:
		ring.draw_arc(Vector2.ZERO, 22.0, 0.0, TAU, 48, Color(0, 0, 0, 0.45), 6.0, true)
		ring.draw_arc(Vector2.ZERO, 22.0, -PI / 2, -PI / 2 + TAU * _progress, 48, Color.WHITE, 4.0, true)


func toast(text: String) -> void:
	toast_label.text = text
	_toast_time = 3.0
