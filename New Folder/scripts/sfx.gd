extends Node
# Воспроизведение эффектов. Автозагрузка "Sfx".

var _cache := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)


func _stream(file: String) -> AudioStream:
	if not _cache.has(file):
		_cache[file] = load("res://audio/sfx/%s.wav" % file)
	return _cache[file]


func play(file: String, volume_db: float = 0.0, vary: float = 0.04) -> AudioStreamPlayer:
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _stream(file)
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-vary, vary)
	p.play()
	return p


# Пространственный звук в точке мира.
func play_at(parent: Node, pos: Vector3, file: String, volume_db: float = 0.0) -> void:
	var p := AudioStreamPlayer3D.new()
	p.bus = "SFX"
	p.stream = _stream(file)
	p.volume_db = volume_db
	p.unit_size = 8.0
	p.max_distance = 50.0
	p.pitch_scale = randf_range(0.95, 1.05)
	p.position = pos
	p.finished.connect(p.queue_free)
	parent.add_child(p)
	p.play()
