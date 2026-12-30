extends Control
# Мультитач: джойстик слева, обзор справа, экранные кнопки.

signal action(id: String)

const STICK_RADIUS := 100.0

var move := Vector2.ZERO
var fire := false
var crouch := false

var _look := Vector2.ZERO
var _jump := false
var _stick_finger := -1
var _stick_center := Vector2.ZERO
var _fingers := {}   # номер пальца -> "look" или id кнопки


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func take_look() -> Vector2:
	var v := _look
	_look = Vector2.ZERO
	return v


func take_jump() -> bool:
	var v := _jump
	_jump = false
	return v


func _buttons() -> Array:
	var w := size.x
	var h := size.y
	return [
		["fire", Vector2(w - 170, h - 210), 78.0, "ОГОНЬ"],
		["jump", Vector2(w - 330, h - 100), 58.0, "ПРЫЖОК"],
		["crouch", Vector2(w - 160, h - 75), 55.0, "СЕСТЬ"],
		["switch", Vector2(w - 100, 100), 55.0, "СМЕНА"],
		["inspect", Vector2(w - 365, 100), 50.0, "ОСМОТР"],
		["reload", Vector2(w - 235, 100), 50.0, "ЗАРЯД"],
		["menu", Vector2(75, 70), 42.0, "МЕНЮ"],
	]


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
		queue_redraw()
	elif event is InputEventScreenDrag:
		if event.index == _stick_finger:
			move = ((event.position - _stick_center) / STICK_RADIUS).limit_length(1.0)
			queue_redraw()
		elif _fingers.get(event.index, "") in ["look", "fire"]:
			_look += event.relative


func _press(index: int, pos: Vector2) -> void:
	for b in _buttons():
		if pos.distance_to(b[1]) <= b[2] * 1.15:
			var id: String = b[0]
			_fingers[index] = id
			match id:
				"fire": fire = true
				"jump": _jump = true
				"crouch": crouch = not crouch
				_: action.emit(id)
			return
	if pos.x < size.x * 0.45 and _stick_finger == -1:
		_stick_finger = index
		_stick_center = pos
	else:
		_fingers[index] = "look"


func _release(index: int) -> void:
	if index == _stick_finger:
		_stick_finger = -1
		move = Vector2.ZERO
	if _fingers.get(index, "") == "fire":
		fire = false
	_fingers.erase(index)


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var center := _stick_center if _stick_finger != -1 else Vector2(190, size.y - 180)
	draw_circle(center, STICK_RADIUS, Color(1, 1, 1, 0.08))
	draw_arc(center, STICK_RADIUS, 0, TAU, 40, Color(1, 1, 1, 0.35), 3.0)
	draw_circle(center + move * STICK_RADIUS, 42.0, Color(1, 1, 1, 0.35))
	for b in _buttons():
		var on: bool = b[0] in _fingers.values() or (b[0] == "crouch" and crouch)
		var pos: Vector2 = b[1]
		var radius: float = b[2]
		draw_circle(pos, radius, Color(1.0, 0.54, 0.24, 0.5) if on else Color(0, 0, 0, 0.3))
		draw_arc(pos, radius, 0, TAU, 32, Color(1, 1, 1, 0.45), 2.0)
		draw_string(font, pos + Vector2(-radius, 7), b[3], HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 20)
