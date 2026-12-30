extends Node
# Точка входа: переключение между меню и матчем.

const World := preload("res://scripts/world.gd")
const Menu := preload("res://scripts/menu.gd")
const Game := preload("res://scripts/game.gd")

var _menu
var _game
var _play_pending := false


func _ready() -> void:
	add_child(World.new())
	_open_menu()
	Net.status_changed.connect(_on_status)
	Net.disconnected.connect(_close_game)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--smoke="):
			_smoke(arg.trim_prefix("--smoke="))


func _open_menu() -> void:
	_menu = Menu.new()
	add_child(_menu)
	_menu.play_requested.connect(_on_play)


func _on_play() -> void:
	if Net.online():
		_start_game()
		return
	if Net.url == "":
		_menu.show_server(true)
	elif Net.state == Net.OFF:
		Net.connect_to(Net.url, Net.nickname)
	# Ставим после connect_to: он сначала сбрасывает соединение.
	_play_pending = Net.state != Net.OFF or Net.url == ""


func _on_status() -> void:
	if _play_pending and Net.online():
		_start_game.call_deferred()
	elif Net.state == Net.OFF:
		_play_pending = false


func _start_game() -> void:
	if _game != null or not Net.online():
		return
	_play_pending = false
	_menu.queue_free()
	_menu = null
	_game = Game.new()
	add_child(_game)
	_game.exit_requested.connect(func(): _close_game.call_deferred())


func _close_game() -> void:
	if _game == null:
		return
	_game.leave()
	Net.message.disconnect(_game._on_message)
	_game.queue_free()
	_game = null
	_open_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _game != null:
			_close_game()
		else:
			get_tree().quit()


# Автопроверка для CI: вход на настоящий сервер, бой, выход в меню.
func _smoke(address: String) -> void:
	await get_tree().create_timer(0.5).timeout
	Net.connect_to(address, "CI")
	_play_pending = true
	await get_tree().create_timer(4.0).timeout
	var ok: bool = _game != null and _game.joined
	if ok:
		_game.controls.fire = true
		await get_tree().create_timer(0.5).timeout
		_game.controls.fire = false
		_game.player.weapons.start_reload()
		await get_tree().create_timer(2.5).timeout
		_game.player.weapons.inspect()
		await get_tree().create_timer(0.5).timeout
		_game.player.weapons.switch_weapon()
		_game.controls.crouch = true
		_game.controls.move = Vector2(0, -1)
		await get_tree().create_timer(1.0).timeout
		ok = _game.player.weapons.current == "knife" and Net.online()
		_close_game()
		await get_tree().create_timer(0.5).timeout
	print("SMOKE OK" if ok else "SMOKE FAIL")
	get_tree().quit(0 if ok else 1)
