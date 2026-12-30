extends Control
# Экранное управление: в бою нажимает кнопки, в редакторе двигает и масштабирует их.

signal action(id: String)
signal selection_changed

# id: [якорь X, якорь Y, отступ X, отступ Y, радиус, подпись]
const BUTTONS := {
	"stick": [0, 1, 190, -180, 100, ""],
	"fire": [1, 1, -170, -210, 78, "ОГОНЬ"],
	"aim": [1, 1, -335, -250, 55, "ПРИЦЕЛ"],
	"jump": [1, 1, -330, -100, 58, "ПРЫЖОК"],
	"crouch": [1, 1, -160, -75, 55, "СЕСТЬ"],
	"switch": [1, 0, -100, 100, 55, "СМЕНА"],
	"reload": [1, 0, -235, 100, 50, "ЗАРЯД"],
	"inspect": [1, 0, -365, 100, 50, "ОСМОТР"],
	"menu": [0, 0, 75, 70, 42, "МЕНЮ"],
}

var edit_mode := false
var layout := {}
var blockers: Array[Control] = []   # элементы редактора поверх кнопок
var selected := ""

var move := Vector2.ZERO
var fire := false
var crouch := false
var aim := false

var _look := Vector2.ZERO
var _jump := false
var _stick_finger := -1
var _stick_center := Vector2.ZERO
var _fingers := {}   # номер пальца -> "look" или id кнопки
var _points := {}    # положения пальцев в редакторе
var _drag_finger := -1
var _drag_offset := Vector2.ZERO
var _pinch_distance := 0.0
var _pinch_scale := 1.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout = Settings.layout.duplicate(true)
	resized.connect(queue_redraw)


func item(id: String) -> Dictionary:
	if layout.has(id):
		return layout[id]
	var d: Array = BUTTONS[id]
	var w := maxf(size.x, 1.0)
	var h := maxf(size.y, 1.0)
	return {"x": (float(d[0]) * w + float(d[2])) / w, "y": (float(d[1]) * h + float(d[3])) / h, "s": 1.0, "a": 1.0}


func radius_of(id: String) -> float:
	return float(BUTTONS[id][4]) * float(item(id)["s"])


func center_of(id: String) -> Vector2:
	var it := item(id)
	var r := radius_of(id)
	# Кнопка не может уйти за край на другом соотношении сторон.
	return Vector2(
		clampf(float(it["x"]) * size.x, r, maxf(r, size.x - r)),
		clampf(float(it["y"]) * size.y, r, maxf(r, size.y - r)))


func change(id: String, key: String, value: float) -> void:
	var it := item(id).duplicate()
	it[key] = value
	layout[id] = it
	queue_redraw()


func reset_layout() -> void:
	layout = {}
	selected = ""
	selection_changed.emit()
	queue_redraw()


func take_look() -> Vector2:
	var v := _look
	_look = Vector2.ZERO
	return v


func take_jump() -> bool:
	var v := _jump
	_jump = false
	return v


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if edit_mode:
			_edit_touch(event.index, event.position, event.pressed)
		elif event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
		queue_redraw()
	elif event is InputEventScreenDrag:
		if edit_mode:
			_edit_drag(event.index, event.position)
		elif event.index == _stick_finger:
			move = ((event.position - _stick_center) / radius_of("stick")).limit_length(1.0)
			queue_redraw()
		elif _fingers.get(event.index, "") in ["look", "fire"]:
			_look += event.relative


func _button_at(pos: Vector2) -> String:
	for id in BUTTONS:
		if id != "stick" and pos.distance_to(center_of(id)) <= radius_of(id) * 1.1:
			return id
	return ""


func _press(index: int, pos: Vector2) -> void:
	var id := _button_at(pos)
	if id != "":
		_fingers[index] = id
		match id:
			"fire": fire = true
			"jump": _jump = true
			"crouch": crouch = not crouch
			"aim": aim = not aim
			_: action.emit(id)
		return
	var near_stick := pos.distance_to(center_of("stick")) <= radius_of("stick") * 1.6
	if _stick_finger == -1 and (near_stick or pos.x < size.x * 0.4):
		_stick_finger = index
		_stick_center = center_of("stick") if near_stick else pos
		move = ((pos - _stick_center) / radius_of("stick")).limit_length(1.0)
	else:
		_fingers[index] = "look"


func _release(index: int) -> void:
	if index == _stick_finger:
		_stick_finger = -1
		move = Vector2.ZERO
	if _fingers.get(index, "") == "fire":
		fire = false
	_fingers.erase(index)


func _edit_touch(index: int, pos: Vector2, pressed: bool) -> void:
	if not pressed:
		_points.erase(index)
		_pinch_distance = 0.0
		if index == _drag_finger:
			_drag_finger = -1
		return
	for c in blockers:
		if c.get_global_rect().has_point(pos):
			return
	_points[index] = pos
	if _points.size() == 2 and selected != "":
		# Второй палец — масштабирование щипком.
		var p: Array = _points.values()
		_pinch_distance = maxf(30.0, p[0].distance_to(p[1]))
		_pinch_scale = float(item(selected)["s"])
		_drag_finger = -1
		return
	var id := _button_at(pos)
	if id == "" and pos.distance_to(center_of("stick")) <= radius_of("stick"):
		id = "stick"
	if id != "":
		selected = id
		_drag_finger = index
		_drag_offset = center_of(id) - pos
		selection_changed.emit()


func _edit_drag(index: int, pos: Vector2) -> void:
	if not _points.has(index):
		return
	_points[index] = pos
	if _pinch_distance > 0.0 and _points.size() >= 2:
		var p: Array = _points.values()
		change(selected, "s", clampf(_pinch_scale * p[0].distance_to(p[1]) / _pinch_distance, 0.5, 2.2))
		selection_changed.emit()
	elif index == _drag_finger:
		var target := pos + _drag_offset
		change(selected, "x", clampf(target.x / size.x, 0.0, 1.0))
		change(selected, "y", clampf(target.y / size.y, 0.0, 1.0))


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for id in BUTTONS:
		var alpha := float(item(id)["a"])
		var radius := radius_of(id)
		var pos := center_of(id)
		var outline := Color(1, 1, 1, 0.45 * alpha)
		if edit_mode and id == selected:
			outline = Color(1.0, 0.54, 0.24, 1.0)
		if id == "stick":
			if _stick_finger != -1:
				pos = _stick_center
			draw_circle(pos, radius, Color(1, 1, 1, 0.09 * alpha))
			draw_arc(pos, radius, 0, TAU, 40, outline, 3.0)
			draw_circle(pos + move * radius, radius * 0.42, Color(1, 1, 1, 0.35 * alpha))
			continue
		var on: bool = id in _fingers.values() or (id == "crouch" and crouch) or (id == "aim" and aim)
		draw_circle(pos, radius, Color(1.0, 0.54, 0.24, 0.55 * alpha) if on else Color(0, 0, 0, 0.35 * alpha))
		draw_arc(pos, radius, 0, TAU, 32, outline, 3.0)
		draw_string(font, pos + Vector2(-radius, 7), BUTTONS[id][5], HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, int(clampf(radius * 0.36, 12.0, 34.0)), Color(1, 1, 1, alpha))
