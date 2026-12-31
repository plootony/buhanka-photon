extends Control
## График времени кадра (F3), слева внизу, а в меню — справа. Скрытый не стоит ничего: ни _process, ни измерений.
## Столбики рисует шейдер по картинке в одну строку: столбик — кусочек времени STEP, в нём худший кадр из попавших.
## Надписи — один _draw два раза в секунду.

const WINDOW := 5000.0 ## Сколько видно, мс
const COLS := 250 ## Столбиков
const STEP := WINDOW / COLS
const TOP := 50.0 ## Верх шкалы, мс. Постоянный: шкала не прыгает, кадр длиннее упирается в край
const KEEP := 8192 ## Кадров в памяти, хватает до 1600 к/с
const EVERY := 500.0 ## Как часто менять числа, мс
const PLOT := Rect2(10, 36, COLS, 60)
const BOX := Vector2(308, 142)
const INK := Color(0.93, 0.90, 0.84, 0.9)
const DIM := Color(0.93, 0.90, 0.84, 0.6)
const SHADER := "shader_type canvas_item;
uniform sampler2D frames : filter_nearest;
uniform int head;
uniform vec2 plot; // столбиков, единиц в высоту
uniform float top;
void fragment() {
	int cols = int(plot.x);
	float ms = texelFetch(frames, ivec2((min(int(UV.x * plot.x), cols - 1) + head + 1) % cols, 0), 0).r;
	float y = (1.0 - UV.y) * top;
	// Запас 0,8 мс: при ровных 60 и 30 к/с кадр дрожит около черты, цвет мигать не должен
	vec3 c = ms < 17.5 ? vec3(0.62, 0.68, 0.62) : ms < 34.1 ? vec3(0.93, 0.74, 0.30) : vec3(0.90, 0.32, 0.24);
	COLOR = y < ms ? vec4(c, 0.9) : vec4(1.0, 1.0, 1.0, 0.04);
	float line = min(abs(y - 1000.0 / 60.0), abs(y - 1000.0 / 30.0));
	if (line < 0.5 * top / plot.y)
		COLOR = mix(COLOR, vec4(0.93, 0.90, 0.84, 1.0), 0.45);
}"

static var _open := false ## Переживает смену карты

var now := 0.0 ## К/с за последние полсекунды
var average := 0.0 ## К/с за всё окно
var low := 0.0 ## К/с по худшему проценту кадров окна
var worst := 0.0 ## Самый долгий кадр окна, мс
var cpu := 0.0 ## Отрисовка на процессоре, мс
var gpu := 0.0 ## Отрисовка на видеокарте, мс

var _times := PackedFloat32Array() ## Кадры окна по кругу, мс
var _next := 0
var _count := 0
var _sum := 0.0
var _last := 0 ## Когда был прошлый кадр, мкс; 0 — ещё не было
var _part := Vector4.ZERO ## С прошлой смены чисел: мс, кадров, процессор, видеокарта
var _row := Image.create_empty(COLS, 1, false, Image.FORMAT_RF)
var _picture: ImageTexture
var _paint := ShaderMaterial.new()
var _head := 0 ## Столбик, который сейчас заполняется
var _fill := 0.0 ## Сколько в нём уже набралось, мс
var _peak := 0.0 ## Худший кадр в нём, мс
var _back := StyleBoxFlat.new()
var _view: RID


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	mouse_filter = MOUSE_FILTER_IGNORE
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_bottom = -38.0 # ниже строка клавиш
	offset_top = offset_bottom - BOX.y
	to_side(false)
	_times.resize(KEEP)
	_picture = ImageTexture.create_from_image(_row)
	_back.bg_color = Color(0.035, 0.04, 0.045, 0.80)
	_back.set_corner_radius_all(6)
	_paint.shader = Shader.new()
	_paint.shader.code = SHADER
	_paint.set_shader_parameter(&"frames", _picture)
	_paint.set_shader_parameter(&"plot", PLOT.size)
	_paint.set_shader_parameter(&"top", TOP)
	var bars := ColorRect.new()
	bars.mouse_filter = MOUSE_FILTER_IGNORE
	bars.material = _paint
	bars.position = PLOT.position
	bars.size = PLOT.size
	add_child(bars)
	_view = get_viewport().get_viewport_rid()
	_show(_open)


## В меню график справа: слева столбик меню.
func to_side(right: bool) -> void:
	anchor_left = float(right)
	anchor_right = anchor_left
	offset_left = -14.0 - BOX.x if right else 14.0
	offset_right = offset_left + BOX.x


func _exit_tree() -> void:
	if _open:
		RenderingServer.viewport_set_measure_render_time(_view, false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"fps"):
		_open = not _open
		_show(_open)


func _show(on: bool) -> void:
	visible = on
	set_process(on)
	RenderingServer.viewport_set_measure_render_time(_view, on)
	if not on:
		return
	_next = 0
	_count = 0
	_sum = 0.0
	_last = 0
	_part = Vector4.ZERO
	_head = 0
	_fill = 0.0
	_peak = 0.0
	now = 0.0
	_row.fill(Color.BLACK)
	queue_redraw()


## delta не годится: движок её сглаживает.
func _process(_delta: float) -> void:
	var t := Time.get_ticks_usec()
	if _last > 0:
		_add((t - _last) / 1000.0)
	_last = t


func _add(ms: float) -> void:
	_times[_next] = ms
	_next = (_next + 1) % KEEP
	_count += 1
	_sum += ms
	while _count > 1 and (_sum > WINDOW or _count > KEEP - 1):
		_sum -= _times[posmod(_next - _count, KEEP)]
		_count -= 1

	_peak = maxf(_peak, ms)
	_row.set_pixel(_head, 0, Color(_peak, 0, 0))
	_fill += minf(ms, WINDOW)
	while _fill >= STEP: # долгий кадр занимает столько столбиков, сколько длился
		_fill -= STEP
		_head = (_head + 1) % COLS
		_peak = ms if _fill > 0.0 else 0.0
		_row.set_pixel(_head, 0, Color(_peak, 0, 0))
	_picture.update(_row)
	_paint.set_shader_parameter(&"head", _head)

	_part += Vector4(ms, 1.0,
			RenderingServer.viewport_get_measured_render_time_cpu(_view) + RenderingServer.get_frame_setup_time_cpu(),
			RenderingServer.viewport_get_measured_render_time_gpu(_view))
	if _part.x >= EVERY:
		_count_up()


func _count_up() -> void:
	now = _part.y * 1000.0 / _part.x
	cpu = _part.z / _part.y
	gpu = _part.w / _part.y
	_part = Vector4.ZERO
	var from := posmod(_next - _count, KEEP)
	var all := _times.slice(from, mini(from + _count, KEEP))
	if from + _count > KEEP:
		all.append_array(_times.slice(0, _next))
	all.sort()
	average = _count * 1000.0 / _sum
	worst = all[-1]
	var few := ceili(_count * 0.01)
	var long := 0.0
	for i in few:
		long += all[_count - 1 - i]
	low = few * 1000.0 / long
	queue_redraw()


func _draw() -> void:
	draw_style_box(_back, Rect2(Vector2.ZERO, BOX))
	var ready := now > 0.0
	_text(Vector2(10, 26), "%.0f к/с" % now if ready else "— к/с", 20, INK)
	_text(Vector2(100, 25), "среднее %s" % (_num(average) if ready else "—"), 12, DIM)
	_text(Vector2(196, 25), "1 %% худших %s" % (_num(low) if ready else "—"), 12, DIM)
	for fps: int in [60, 30]:
		_text(Vector2(PLOT.end.x + 7, PLOT.end.y - 1000.0 / fps / TOP * PLOT.size.y + 4), str(fps), 11, DIM)
	_text(Vector2(10, 114), "худший кадр %s мс" % (_num(worst) if ready else "—"), 12, DIM)
	_text(Vector2(10, 132), "отрисовка, мс: процессор %s, видеокарта %s" % ([_num(cpu), _num(gpu)] if ready else ["—", "—"]), 12, DIM)


func _text(at: Vector2, text: String, size_px: int, color: Color) -> void:
	draw_string(get_theme_default_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, color)


func _num(v: float) -> String:
	return ("%.1f" % v if v < 100.0 else "%.0f" % v).replace(".", ",")
