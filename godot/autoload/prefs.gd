extends Node
## Автолоад Prefs: настройки игрока — графика, управление, звук. Меню строит себя из TABLE, игра читает value() и слушает changed.
## Одинаковы для всего компьютера и лежат в user://settings.cfg вместе с клавишами (Keys) и словами, введёнными в меню.
## Общее для всей игры (экран, частота, громкость) применяется здесь, остальное — там, где живёт.

signal changed(key: StringName) ## Значение поменялось и уже применено

const PAGES := {&"graphics": "Графика", &"controls": "Управление", &"sound": "Звук"}
const FILE := "user://settings.cfg"
const FPS: Array[int] = [30, 60, 90, 120, 144, 0]
const TABLE: Dictionary[StringName, Dictionary] = {
	window = {page = &"graphics", group = "Экран", title = "Окно", kind = &"choice", options = ["В окне", "Во весь экран"], default = 0,
		hint = "Во весь экран — в разрешении рабочего стола."},
	vsync = {page = &"graphics", group = "Экран", title = "Вертикальная синхронизация", kind = &"toggle", default = true,
		hint = "Картинка не рвётся на поворотах. Кадров не больше, чем показывает монитор."},
	max_fps = {page = &"graphics", group = "Экран", title = "Предел кадров в секунду", kind = &"choice", options = ["30", "60", "90", "120", "144", "Без предела"], default = 1,
		hint = "Меньше кадров — тише и холоднее компьютер."},
	fov = {page = &"graphics", group = "Экран", title = "Угол обзора", kind = &"slider", from = 60.0, to = 90.0, step = 1.0, unit = "°", default = 70.0,
		hint = "Из глаз: больше — видно шире, но всё кажется дальше."},
	scale = {page = &"graphics", group = "Картинка", title = "Разрешение картинки", kind = &"slider", from = 50.0, to = 100.0, step = 5.0, unit = "%", default = 100.0,
		hint = "Сильно влияет на скорость. Мир рисуется мельче и растягивается, надписи остаются чёткими."},
	shadows = {page = &"graphics", group = "Свет и тени", title = "Тени", kind = &"choice", options = ["Низкие", "Средние", "Высокие"], default = 1, ultra = true,
		hint = "Чёткость теней и как далеко они видны. Высокие заметно медленнее в ясный день."},
	water = {page = &"graphics", group = "Отражения", title = "В лужах и озере", kind = &"choice", options = ["Выключены", "Низкие", "Высокие"], default = 2, ultra = true,
		hint = "Выключены — вода отражает только небо. Рядом с озером заметно влияет на скорость."},
	car_mirror = {page = &"graphics", group = "Отражения", title = "На машине", kind = &"toggle", default = true, ultra = true,
		hint = "Деревья, фонари и дорога в краске и стёклах. На скорость почти не влияет."},
	grass = {page = &"graphics", group = "Природа", title = "Трава и листья", kind = &"choice", options = ["Мало", "Средне", "Много"], default = 1, ultra = true,
		hint = "Как густо и как далеко растут трава и кусты. Немного влияет на скорость."},
	forest = {page = &"graphics", group = "Природа", title = "Подробность леса", kind = &"choice", options = ["Низкая", "Средняя", "Высокая"], default = 1, ultra = true,
		hint = "Как далеко стоят подробные деревья, дальше их заменяют картинки. Немного влияет на скорость."},
	mouse_speed = {page = &"controls", group = "Мышь", title = "Чувствительность", kind = &"slider", from = 0.2, to = 3.0, step = 0.05, unit = "×", default = 1.0,
		hint = "Насколько быстро поворачивается взгляд."},
	mouse_flip = {page = &"controls", group = "Мышь", title = "Перевернуть по вертикали", kind = &"toggle", default = false,
		hint = "Мышь от себя — взгляд вниз."},
	volume = {page = &"sound", group = "Звук", title = "Громкость", kind = &"slider", from = 0.0, to = 100.0, step = 5.0, unit = "%", default = 100.0,
		hint = "Общая громкость игры."},
}

var _picked: Dictionary[StringName, Variant] = {} ## Что игрок выбрал сам, даже если это совпало с умолчанием: у potato и ultra умолчания разные
var _typed: Dictionary[StringName, Variant] = {}
var _path := "" ## Пусто, пока не звали restore(): на диск ничего не пишем
var _later := Timer.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # настройки меняют и на паузе
	_later.one_shot = true
	_later.wait_time = 0.5
	_later.timeout.connect(_write)
	add_child(_later)
	Keys.changed.connect(_touch)


func _exit_tree() -> void:
	_flush()


## Ручки страницы, которые действуют при нынешней графике, по порядку.
func rows(page: StringName) -> Array[StringName]:
	return TABLE.keys().filter(func(k: StringName) -> bool: return TABLE[k].page == page and (Gfx.ultra or not TABLE[k].get("ultra", false)))


## Описание ручки: page, group, title, hint, kind (&"choice" с options, &"slider" с from, to, step, unit, &"toggle"), default, ultra.
func about(key: StringName) -> Dictionary:
	return {ultra = false}.merged(TABLE[key]).merged({default = _base(key)}, true)


func value(key: StringName) -> Variant:
	if _picked.has(key) and (Gfx.ultra or not TABLE[key].get("ultra", false)):
		return _picked[key]
	return _base(key)


func _base(key: StringName) -> Variant:
	return FPS.find(0) if key == &"max_fps" and Gfx.ultra else TABLE[key].default # в ultra частоту держит монитор


## Поменять. Действует сразу, в файл попадает чуть погодя.
func put(key: StringName, v: Variant) -> void:
	v = _fit(key, v)
	if v == null:
		return
	var old: Variant = value(key)
	_picked[key] = v
	_told(key, old)
	_touch()


## Вернуть страницу к умолчаниям (только то, что на ней видно).
func reset(page: StringName) -> void:
	for key in rows(page):
		var old: Variant = value(key)
		_picked.erase(key)
		_told(key, old)
	_touch()


## Прочитать файл и применить. Зовёт game.gd, когда он сам — игра, а не часть теста.
func restore(path := FILE) -> void:
	_flush()
	var f := ConfigFile.new()
	f.load(path) # нет или испорчен — останутся умолчания
	var old := {}
	for key in TABLE:
		old[key] = value(key)
	_picked.clear()
	for key in _section(f, "prefs"):
		if TABLE.has(key):
			var v: Variant = _fit(key, f.get_value("prefs", key))
			if v != null:
				_picked[key] = v
	for key in TABLE:
		_told(key, old[key])
	_typed.clear()
	for key in _section(f, "typed"):
		_typed[key] = f.get_value("typed", key)
	var keys := {}
	for key in _section(f, "keys"):
		keys[key] = f.get_value("keys", key)
	Keys.restore(keys)
	_path = path
	_later.stop() # только что прочитанное писать незачем


## Запомнить слово, введённое в меню.
func note(key: StringName, v: Variant) -> void:
	_typed[key] = v
	_touch()


func noted(key: StringName, base: Variant) -> Variant:
	var v: Variant = _typed.get(key, base)
	return v if typeof(v) == typeof(base) else base


func _section(f: ConfigFile, name: String) -> PackedStringArray:
	return f.get_section_keys(name) if f.has_section(name) else PackedStringArray()


## Годное значение нужного вида или null.
func _fit(key: StringName, v: Variant) -> Variant:
	var a := TABLE[key]
	match a.kind:
		&"toggle":
			return v if v is bool else null
		&"choice":
			return v if v is int and v >= 0 and v < a.options.size() else null
	return clampf(snappedf(v, a.step), a.from, a.to) if (v is float or v is int) and is_finite(v) else null


func _told(key: StringName, old: Variant) -> void:
	if value(key) != old:
		_apply(key)
		changed.emit(key)


func _apply(key: StringName) -> void:
	var v: Variant = value(key)
	match key:
		&"window":
			get_window().mode = Window.MODE_FULLSCREEN if v == 1 else Window.MODE_WINDOWED
		&"vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if v else DisplayServer.VSYNC_DISABLED)
		&"max_fps":
			Engine.max_fps = FPS[v]
		&"scale":
			# FSR 1 чётче простого растягивания, а сглаживание остаётся своим. FSR 2 заменил бы TAA, под который сделаны туман, лес и трава
			get_tree().root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if Gfx.ultra and v < 100.0 else Viewport.SCALING_3D_MODE_BILINEAR
			get_tree().root.scaling_3d_scale = v / 100.0
		&"volume":
			AudioServer.set_bus_volume_linear(0, pow(v / 100.0, 2.0)) # на слух громкость идёт не по амплитуде


func _touch() -> void:
	if _path != "":
		_later.start()


func _flush() -> void:
	if not _later.is_stopped():
		_later.stop()
		_write()


func _write() -> void:
	var f := ConfigFile.new()
	for part: Array in [["prefs", _picked], ["keys", Keys.stored()], ["typed", _typed]]:
		for key: StringName in part[1]:
			f.set_value(part[0], key, part[1][key])
	# Сперва рядом: выключат компьютер посреди записи — останется прежний файл
	var err := f.save(_path + ".new")
	if err == OK:
		err = DirAccess.rename_absolute(_path + ".new", _path)
	if err != OK:
		push_warning("Настройки не записаны: %s" % error_string(err))
