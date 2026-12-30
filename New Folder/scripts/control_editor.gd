extends Node
# Сцена настройки управления поверх игровой локации.

signal closed

const Controls := preload("res://scripts/touch_controls.gd")

var controls
var _size_slider: HSlider
var _alpha_slider: HSlider
var _hint: Label
var _syncing := false


func _ready() -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(-9, 3.2, 14)
	camera.rotation_degrees = Vector3(-10, -30, 0)
	camera.fov = 70.0
	add_child(camera)
	camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	controls = Controls.new()
	controls.edit_mode = true
	layer.add_child(controls)
	controls.selection_changed.connect(_sync)

	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -330
	top.offset_right = 330
	top.offset_top = 16
	top.add_theme_constant_override("separation", 14)
	layer.add_child(top)
	_button(top, "НАЗАД", func(): closed.emit())
	_button(top, "СОХРАНИТЬ", _save)
	_button(top, "СБРОСИТЬ", func(): controls.reset_layout())

	var panel := VBoxContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -200
	panel.offset_right = 200
	panel.offset_top = -170
	panel.offset_bottom = 30
	layer.add_child(panel)
	_hint = _label(panel, "")
	_label(panel, "Размер (или щипок двумя пальцами)")
	_size_slider = _slider(panel, 0.5, 2.2, "s")
	_label(panel, "Прозрачность")
	_alpha_slider = _slider(panel, 0.15, 1.0, "a")
	controls.blockers = [top, panel]
	_sync()


func _button(parent: Control, text: String, on_press: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(210, 64)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 24)
	b.pressed.connect(func(): Sfx.play("click"))
	b.pressed.connect(on_press)
	parent.add_child(b)


func _label(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _slider(parent: Control, low: float, high: float, key: String) -> HSlider:
	var s := HSlider.new()
	s.min_value = low
	s.max_value = high
	s.step = 0.05
	s.custom_minimum_size = Vector2(400, 44)
	s.value_changed.connect(func(v: float):
		if not _syncing and controls.selected != "":
			controls.change(controls.selected, key, v))
	parent.add_child(s)
	return s


func _sync() -> void:
	var id: String = controls.selected
	_hint.text = "Коснитесь кнопки, чтобы выбрать" if id == "" else "Выбрано: %s" % ("ДЖОЙСТИК" if id == "stick" else controls.BUTTONS[id][5])
	_size_slider.editable = id != ""
	_alpha_slider.editable = id != ""
	if id == "":
		return
	_syncing = true
	_size_slider.value = float(controls.item(id)["s"])
	_alpha_slider.value = float(controls.item(id)["a"])
	_syncing = false


func _save() -> void:
	Settings.layout = controls.layout.duplicate(true)
	Settings.save()
	_hint.text = "Раскладка сохранена"
