extends CanvasLayer
# Прицел, здоровье, патроны, счёт и лента событий.

var _root: Control
var _hp: Label
var _ammo: Label
var _score: Label
var _feed: Label
var _center: Label
var _cross: Label
var _flash: ColorRect
var _lines: Array[String] = []
var _feed_time := 0.0
var _hit_time := 0.0


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_flash = ColorRect.new()
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 0, 0, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)
	_cross = _label(Control.PRESET_CENTER, Rect2(-30, -30, 60, 60), 34)
	_cross.text = "+"
	_hp = _label(Control.PRESET_CENTER_BOTTOM, Rect2(-260, -70, 240, 50), 36)
	_ammo = _label(Control.PRESET_CENTER_BOTTOM, Rect2(20, -70, 240, 50), 36)
	_score = _label(Control.PRESET_CENTER_TOP, Rect2(-250, 16, 500, 40), 24)
	_feed = _label(Control.PRESET_CENTER_TOP, Rect2(-300, 58, 600, 120), 20)
	_center = _label(Control.PRESET_CENTER, Rect2(-350, -130, 700, 60), 36)


func _label(preset: int, rect: Rect2, font_size: int) -> Label:
	var l := Label.new()
	l.set_anchors_preset(preset)
	l.offset_left = rect.position.x
	l.offset_top = rect.position.y
	l.offset_right = rect.end.x
	l.offset_bottom = rect.end.y
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	_root.add_child(l)
	return l


func set_stats(hp: int, weapons) -> void:
	_hp.text = "HP %d" % hp
	if weapons.current == "knife":
		_ammo.text = "Нож M9"
	elif weapons.reloading > 0.0:
		_ammo.text = "Перезарядка"
	else:
		_ammo.text = "АКР %d/30" % weapons.ammo


func set_score(kills: int, deaths: int) -> void:
	_score.text = "Убийства: %d   Смерти: %d   %s" % [kills, deaths, Net.status_text.get_slice(" · ", 1)]


func set_center(text: String) -> void:
	_center.text = text


func add_feed(line: String) -> void:
	_lines.append(line)
	if _lines.size() > 4:
		_lines.pop_front()
	_feed.text = "\n".join(_lines)
	_feed_time = 5.0


func hit_marker() -> void:
	_hit_time = 0.18


func damage_flash() -> void:
	_flash.color.a = 0.35


func _process(delta: float) -> void:
	_flash.color.a = move_toward(_flash.color.a, 0.0, delta * 0.9)
	_hit_time -= delta
	_cross.text = "✕" if _hit_time > 0.0 else "+"
	_cross.modulate = Color(1.0, 0.4, 0.3) if _hit_time > 0.0 else Color.WHITE
	_feed_time -= delta
	if _feed_time <= 0.0 and not _lines.is_empty():
		_lines.clear()
		_feed.text = ""
