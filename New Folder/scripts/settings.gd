extends Node
# Настройки игрока. Автозагрузка "Settings".

signal changed

const PATH := "user://game.cfg"
const FPS_OPTIONS := [30, 45, 60, 90]
const QUALITY_NAMES := ["Низкое", "Среднее", "Высокое"]

var sens := 1.0
var aim_sens := 0.6
var music := 0.8
var sfx := 0.9
var quality := 1
var fps := 60
var skin := 0
var layout := {}   # id кнопки -> {x, y, s, a}; x и y — доли экрана


func _ready() -> void:
	for bus_name in ["Music", "SFX"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		sens = float(cfg.get_value("game", "sens", sens))
		aim_sens = float(cfg.get_value("game", "aim_sens", aim_sens))
		music = float(cfg.get_value("game", "music", music))
		sfx = float(cfg.get_value("game", "sfx", sfx))
		quality = clampi(int(cfg.get_value("game", "quality", quality)), 0, 2)
		fps = int(cfg.get_value("game", "fps", fps))
		skin = int(cfg.get_value("game", "skin", skin))
		var saved = cfg.get_value("game", "layout", {})
		if saved is Dictionary:
			layout = saved
	apply()


func apply() -> void:
	Engine.max_fps = fps
	_volume("Music", music)
	_volume("SFX", sfx)
	var view := get_tree().root
	view.scaling_3d_scale = [0.6, 0.8, 1.0][quality]
	view.msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	changed.emit()


func _volume(bus_name: String, value: float) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_mute(bus, value <= 0.01)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(value, 0.01)))


func save() -> void:
	var cfg := ConfigFile.new()
	for key in ["sens", "aim_sens", "music", "sfx", "quality", "fps", "skin", "layout"]:
		cfg.set_value("game", key, get(key))
	cfg.save(PATH)
