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
var diagnosis := ""

var _http: HTTPRequest

var _ws: WebSocketPeer
var _total := 0.0
var _attempt := 0.0
var _retry_wait := 0.0
var _ping_timer := 0.0
var _silence := 0.0


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 75.0
	add_child(_http)
	_http.request_completed.connect(_on_probe)
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG) == OK:
		url = str(cfg.get_value("net", "url", ""))
		nickname = str(cfg.get_value("net", "name", ""))
	if url == "" and FileAccess.file_exists("res://server_url.txt"):
		url = FileAccess.get_file_as_string("res://server_url.txt").strip_edges()


static func normalize(text: String) -> String:
	# Клавиатура телефона любит заглавную первую букву, пробелы и переносы.
	var u := text.to_lower().replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	if u == "":
		return ""
	var scheme := ""
	var at := u.find("://")
	if at >= 0:
		scheme = u.substr(0, at)
		u = u.substr(at + 3)
	u = u.get_slice("/", 0).trim_suffix(".")
	if scheme == "https" or scheme == "wss" or u.ends_with(".onrender.com"):
		return "wss://" + u
	if scheme == "http" or scheme == "ws":
		return "ws://" + u
	# Адрес с портом считаем своим сервером без TLS, доменное имя без порта — с TLS.
	return ("ws://" if u.contains(":") else "wss://") + u


# Что не так с адресом; пустая строка — всё в порядке.
static func address_problem(u: String) -> String:
	var host := u.get_slice("://", 1)
	for i in host.length():
		if host.unicode_at(i) > 127:
			return "В адресе есть русские буквы"
	if host.begins_with("dashboard.render.com") or host == "render.com":
		return "Это адрес панели Render. Нужен адрес вида имя.onrender.com"
	if host.begins_with("github.com") or host.ends_with(".github.dev"):
		return "Это адрес GitHub, а нужен адрес сервера .onrender.com"
	if not host.contains(".") and not host.begins_with("localhost"):
		return "Неполный адрес. Пример: имя.onrender.com"
	return ""


# Обычный HTTP-запрос к тому же адресу: показывает, на каком этапе обрыв.
func _probe() -> void:
	diagnosis = ""
	_http.cancel_request()
	_http.request(url.replace("wss://", "https://").replace("ws://", "http://") + "/")


func _on_probe(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if state != CONNECTING:
		return
	match result:
		HTTPRequest.RESULT_CANT_RESOLVE:
			diagnosis = "адрес не найден (ошибка в адресе или DNS)"
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_NO_RESPONSE:
			diagnosis = "сеть не пускает к серверу, попробуйте VPN или другую сеть"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			diagnosis = "ошибка защищённого соединения, проверьте дату на телефоне и VPN"
		HTTPRequest.RESULT_TIMEOUT:
			diagnosis = "сервер не ответил вовремя"
		HTTPRequest.RESULT_SUCCESS:
			if code == 404:
				close("По этому адресу нет сервера (404). Проверьте адрес в Render")
			elif code >= 400:
				diagnosis = "сервер отвечает ошибкой %d, откройте Logs в Render" % code
			elif body.get_string_from_utf8().contains("rubezh"):
				diagnosis = "сервер доступен, не открывается игровой канал"
			else:
				diagnosis = "по адресу отвечает не игровой сервер (или он ещё просыпается)"
		_:
			diagnosis = "ошибка сети %d" % result


func online() -> bool:
	return state == ONLINE


func connect_to(address: String, player_name: String) -> void:
	close()
	url = normalize(address)
	nickname = player_name.strip_edges()
	if url == "":
		_set_status(OFF, "Укажите адрес сервера (кнопка СЕРВЕР)")
		return
	var problem := address_problem(url)
	if problem != "":
		_set_status(OFF, problem)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("net", "url", url)
	cfg.set_value("net", "name", nickname)
	cfg.save(CONFIG)
	_total = 0.0
	_set_status(CONNECTING, "Подключение…")
	_probe()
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
			close("Нет связи с %s: %s" % [url, diagnosis if diagnosis != "" else "нет ответа"])
			return
		if _ws == null:
			_retry_wait -= delta
			if _retry_wait <= 0.0:
				_open()
			return
		if _total > 6.0:
			_set_status(CONNECTING, "Подключение %d с… %s" % [int(_total), diagnosis if diagnosis != "" else "сервер может просыпаться"])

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
