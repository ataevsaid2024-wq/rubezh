extends Node
# Сетевой клиент: WebSocket + JSON. Автозагрузка "Net".

signal status_changed
signal message(data: Dictionary)
signal disconnected

enum { OFF, CONNECTING, ONLINE }

const PROTOCOL := 1
const TOTAL_TIMEOUT := 100.0   # бесплатный сервер может просыпаться около минуты
const ATTEMPT_TIMEOUT := 20.0
const CONFIG := "user://settings.cfg"

var state: int = OFF
var status_text := "Не подключено"
var url := ""
var nickname := ""
var my_id := 0
var ping_ms := -1
var online_count := 0

var _ws: WebSocketPeer
var _total := 0.0
var _attempt := 0.0
var _retry_wait := 0.0
var _ping_timer := 0.0
var _silence := 0.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		url = str(cfg.get_value("net", "url", ""))
		nickname = str(cfg.get_value("net", "name", ""))
	if url == "" and FileAccess.file_exists("res://server_url.txt"):
		url = FileAccess.get_file_as_string("res://server_url.txt").strip_edges()


static func normalize(text: String) -> String:
	var u := text.strip_edges().trim_suffix("/")
	if u == "":
		return ""
	if u.begins_with("https://"):
		return "wss://" + u.substr(8)
	if u.begins_with("http://"):
		return "ws://" + u.substr(7)
	if u.begins_with("ws://") or u.begins_with("wss://"):
		return u
	# Адрес с портом считаем своим сервером без TLS, доменное имя без порта — с TLS.
	return ("ws://" if u.contains(":") else "wss://") + u


func online() -> bool:
	return state == ONLINE


func connect_to(address: String, player_name: String) -> void:
	close()
	url = normalize(address)
	nickname = player_name.strip_edges()
	if url == "":
		_set_status(OFF, "Укажите адрес сервера (кнопка СЕРВЕР)")
		return
	var cfg := ConfigFile.new()
	cfg.set_value("net", "url", url)
	cfg.set_value("net", "name", nickname)
	cfg.save(CONFIG)
	_total = 0.0
	_set_status(CONNECTING, "Подключение…")
	_open()


func close(reason: String = "Не подключено") -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	my_id = 0
	ping_ms = -1
	var was_online := state == ONLINE
	_set_status(OFF, reason)
	if was_online:
		disconnected.emit()


func send_msg(data: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(data))


func _set_status(new_state: int, text: String) -> void:
	state = new_state
	status_text = text
	status_changed.emit()


func _open() -> void:
	_attempt = 0.0
	_retry_wait = 0.0
	_ws = WebSocketPeer.new()
	if _ws.connect_to_url(url) != OK:
		close("Неверный адрес сервера")


func _process(delta: float) -> void:
	if state == OFF:
		return
	if state == CONNECTING:
		_total += delta
		if _total > TOTAL_TIMEOUT:
			close("Сервер не отвечает. Проверьте адрес и интернет")
			return
		if _ws == null:
			_retry_wait -= delta
			if _retry_wait <= 0.0:
				_open()
			return
		if _total > 6.0:
			_set_status(CONNECTING, "Сервер просыпается… %d с" % int(_total))

	_ws.poll()
	var ready_state := _ws.get_ready_state()

	if ready_state == WebSocketPeer.STATE_OPEN:
		if state == CONNECTING and _attempt >= 0.0:
			_attempt = -1.0   # приветствие отправляется один раз
			_silence = 0.0
			send_msg({"t": "hello", "v": PROTOCOL, "name": nickname})
		while _ws != null and _ws.get_available_packet_count() > 0:
			var data = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if data is Dictionary:
				_on_data(data)
		if state == ONLINE:
			_silence += delta
			_ping_timer -= delta
			if _ping_timer <= 0.0:
				_ping_timer = 2.0
				send_msg({"t": "ping", "ts": Time.get_ticks_msec()})
			if _silence > 12.0:
				close("Связь с сервером потеряна")
	elif ready_state == WebSocketPeer.STATE_CLOSED:
		if state == ONLINE:
			close("Соединение с сервером разорвано")
		else:
			_ws = null
			_retry_wait = 2.0
	elif state == CONNECTING and _attempt >= 0.0:
		_attempt += delta
		if _attempt > ATTEMPT_TIMEOUT:
			_ws.close()
			_ws = null
			_retry_wait = 1.0


func _on_data(data: Dictionary) -> void:
	_silence = 0.0
	match str(data.get("t", "")):
		"welcome":
			my_id = int(data["id"])
			_ping_timer = 0.0
			_set_status(ONLINE, "Подключено")
		"pong":
			ping_ms = Time.get_ticks_msec() - int(data["ts"])
			online_count = int(data["online"])
			_set_status(ONLINE, "Подключено · %d мс · в бою: %d" % [ping_ms, online_count])
		"error":
			close(str(data.get("msg", "Ошибка сервера")))
		_:
			message.emit(data)
