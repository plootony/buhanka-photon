extends CanvasLayer
## Подсказка «E — ...» по центру снизу и всплывающие сообщения.

@onready var prompt_label: Label = $Prompt
@onready var toast_label: Label = $Toast

var _toast_time := 0.0


func _ready() -> void:
	add_to_group(&"hud")
	prompt_label.text = ""
	toast_label.text = ""


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			toast_label.text = ""


func set_prompt(text: String) -> void:
	prompt_label.text = text


func toast(text: String) -> void:
	toast_label.text = text
	_toast_time = 3.0
