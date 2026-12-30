extends Node
# Главное меню: вращающаяся 3D-витрина и интерфейс.

signal play_requested

const Models := preload("res://scripts/models.gd")
const ACCENT := Color(1.0, 0.54, 0.24)

var _showcase: Node3D
var _spin: Node3D
var _camera: Camera3D
var _main: Control
var _server: Control
var _status: Array[Label] = []
var _address: LineEdit
var _nick: LineEdit
var _time := 0.0
var _music: AudioStreamPlayer
var _music_on := true


func _ready() -> void:
	_build_scene()
	_start_music()
	var layer := CanvasLayer.new()
	add_child(layer)
	_main = _column(layer, 90)
	_text(_main, "РУБЕЖ", 96, Color.WHITE)
	_text(_main, "минималистичный сетевой шутер", 22, Color(1, 1, 1, 0.65))
	_button(_main, "ИГРАТЬ", true, func(): play_requested.emit())
	_button(_main, "СЕРВЕР", false, func(): show_server(true))
	var music_button := _button(_main, "", false, _toggle_music)
	music_button.name = "MusicButton"
	music_button.text = _music_label()
	_status.append(_text(_main, "", 20, ACCENT))

	_server = _column(layer, 24)
	_text(_server, "СЕРВЕР", 44, Color.WHITE)
	_address = _field(_server, "Адрес, например rubezh.onrender.com", Net.url)
	_address.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	_button(_server, "ВСТАВИТЬ АДРЕС", false, func(): _address.text = DisplayServer.clipboard_get().strip_edges())
	_nick = _field(_server, "Ваше имя", Net.nickname)
	_nick.max_length = 16
	_button(_server, "ПОДКЛЮЧИТЬСЯ", true, connect_from_fields)
	_button(_server, "ОТКЛЮЧИТЬСЯ", false, func(): Net.close())
	_button(_server, "НАЗАД", false, func(): show_server(false))
	_status.append(_text(_server, "", 20, ACCENT))
	_server.visible = false

	Net.status_changed.connect(_refresh)
	_refresh()


func connect_from_fields() -> void:
	Net.connect_to(_address.text, _nick.text)
	_address.text = Net.url


func show_server(on: bool) -> void:
	_server.visible = on
	_main.visible = not on


func _refresh() -> void:
	for label in _status:
		label.text = "● " + Net.status_text


func _column(layer: CanvasLayer, top: float) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.position = Vector2(80, top)
	box.custom_minimum_size.x = 480
	box.add_theme_constant_override("separation", 10)
	layer.add_child(box)
	return box


func _text(parent: Control, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 480
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(14)
	s.content_margin_left = 20
	s.content_margin_right = 20
	return s


func _button(parent: Control, text: String, primary: bool, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(380, 74 if parent == _main else 54)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 28)
	var base := ACCENT if primary else Color(0.08, 0.10, 0.15, 0.85)
	b.add_theme_stylebox_override("normal", _style(base))
	b.add_theme_stylebox_override("hover", _style(base.lightened(0.08)))
	b.add_theme_stylebox_override("pressed", _style(base.darkened(0.25)))
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


func _field(parent: Control, hint: String, value: String) -> LineEdit:
	var f := LineEdit.new()
	f.placeholder_text = hint
	f.text = value
	f.custom_minimum_size = Vector2(480, 54)
	f.add_theme_font_size_override("font_size", 24)
	parent.add_child(f)
	return f


func _build_scene() -> void:
	_showcase = Node3D.new()
	_showcase.position = Vector3(0, 30, 0)
	add_child(_showcase)
	var pedestal := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.75
	cylinder.bottom_radius = 0.9
	cylinder.height = 0.18
	cylinder.radial_segments = 24
	pedestal.mesh = cylinder
	pedestal.material_override = Models.mat(Color(0.10, 0.12, 0.17))
	pedestal.position.y = -0.55
	_showcase.add_child(pedestal)
	_spin = Node3D.new()
	_showcase.add_child(_spin)
	var rifle: Node3D = Models.rifle()
	rifle.rotation_degrees.y = 90
	rifle.scale = Vector3.ONE * 1.25
	_spin.add_child(rifle)
	var knife: Node3D = Models.knife()
	knife.position = Vector3(0, -0.33, 0.1)
	knife.rotation_degrees.y = -90
	knife.scale = Vector3.ONE * 1.5
	_spin.add_child(knife)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	# Камера смотрит левее модели, чтобы модель оказалась справа от кнопок.
	_camera.position = Vector3(-0.75, 0.35, 2.4)
	_camera.rotation_degrees.x = -9
	_showcase.add_child(_camera)
	_camera.make_current()


func _process(delta: float) -> void:
	_time += delta
	_spin.rotation.y += delta * 0.6
	_spin.position.y = sin(_time * 1.4) * 0.05


# Музыка звучит только в меню: плеер удаляется вместе с ним.
func _start_music() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://audio.cfg") == OK:
		_music_on = bool(cfg.get_value("audio", "music", true))
	var stream: AudioStreamOggVorbis = load("res://audio/menu.ogg")
	stream.loop = true
	_music = AudioStreamPlayer.new()
	_music.stream = stream
	_music.volume_db = -8.0
	add_child(_music)
	if _music_on:
		_music.play()


func _music_label() -> String:
	return "МУЗЫКА: ВКЛ" if _music_on else "МУЗЫКА: ВЫКЛ"


func _toggle_music() -> void:
	_music_on = not _music_on
	if _music_on:
		_music.play()
	else:
		_music.stop()
	(_main.get_node("MusicButton") as Button).text = _music_label()
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music", _music_on)
	cfg.save("user://audio.cfg")
