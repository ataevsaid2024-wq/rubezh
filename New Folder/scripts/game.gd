extends Node3D
# Матч: связывает локального игрока, других игроков, HUD и сообщения сервера.

signal exit_requested

const Player := preload("res://scripts/player.gd")
const Remote := preload("res://scripts/remote_player.gd")
const Effects := preload("res://scripts/effects.gd")
const Hud := preload("res://scripts/hud.gd")
const Controls := preload("res://scripts/touch_controls.gd")

var joined := false
var player
var controls
var hud
var _remotes := {}
var _hp := 100
var _kills := 0
var _deaths := 0


func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	controls = Controls.new()
	layer.add_child(controls)
	controls.action.connect(_on_action)
	player = Player.new()
	player.controls = controls
	add_child(player)
	hud = Hud.new()
	hud.layer = 2
	add_child(hud)
	hud.set_center("Вход в бой…")
	Net.message.connect(_on_message)
	Net.send_msg({"t": "join", "skin": Settings.skin})


func leave() -> void:
	Net.send_msg({"t": "leave"})


func _on_action(id: String) -> void:
	match id:
		"switch": player.weapons.switch_weapon()
		"reload": player.weapons.start_reload()
		"inspect": player.weapons.inspect()
		"menu": exit_requested.emit()


func _process(_delta: float) -> void:
	hud.set_stats(_hp, player.weapons)
	hud.set_score(_kills, _deaths)


func _on_message(data: Dictionary) -> void:
	var type := str(data["t"])
	if type == "joined":
		joined = true
		for other in data["players"]:
			_add_remote(other)
		_spawn_me(data["you"], int(data["epoch"]))
		return
	if not joined:
		return
	match type:
		"snap":
			for p in data["players"]:
				var id := int(p["id"])
				if id != Net.my_id and _remotes.has(id):
					_remotes[id].apply(p)
		"join":
			_add_remote(data["player"])
			hud.add_feed("%s вошёл в бой" % str(data["player"]["name"]))
		"leave":
			var id := int(data["id"])
			if _remotes.has(id):
				hud.add_feed("%s вышел" % _remotes[id].nick)
				_remotes[id].queue_free()
				_remotes.erase(id)
		"attack":
			var id := int(data["id"])
			if _remotes.has(id):
				_remotes[id].play_attack()
				if str(data["w"]) == "rifle":
					_remote_shot(_remotes[id])
				Sfx.play_at(self, _remotes[id].position + Vector3.UP * 1.3, "shot" if str(data["w"]) == "rifle" else "slash")
		"hp":
			if int(data["id"]) == Net.my_id:
				_hp = int(data["hp"])
				hud.damage_flash()
				Sfx.play("hurt", -4.0)
			if int(data["by"]) == Net.my_id:
				hud.hit_marker()
				Sfx.play("hit", -4.0)
		"death":
			var id := int(data["id"])
			hud.add_feed("%s → %s" % [str(data["killer"]), str(data["victim"])])
			if int(data["by"]) == Net.my_id:
				_kills = int(data["k"])
				hud.hit_marker()
			if id == Net.my_id:
				_hp = 0
				_deaths = int(data["d"])
				player.active = false
				hud.damage_flash()
				hud.set_center("Вы убиты. Возрождение…")
			elif _remotes.has(id):
				_remotes[id].set_alive(false)
		"respawn":
			var info: Dictionary = data["player"]
			if int(info["id"]) == Net.my_id:
				_spawn_me(info, int(data["epoch"]))
			elif _remotes.has(int(info["id"])):
				_remotes[int(info["id"])].teleport(info)
		"correct":
			var p: Array = data["p"]
			player.global_position = Vector3(p[0], p[1], p[2])


func _remote_shot(remote) -> void:
	var from: Vector3 = remote.muzzle()
	var to: Vector3 = from + remote.forward() * 80.0
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))
	if not hit.is_empty():
		to = hit["position"]
		Effects.impact(self, to, hit["normal"], false)
	Effects.shot(self, from, to)


func _spawn_me(info: Dictionary, epoch: int) -> void:
	var p: Array = info["p"]
	_hp = int(info["hp"])
	player.spawn_at(Vector3(p[0], p[1], p[2]), epoch)
	hud.set_center("")


func _add_remote(info: Dictionary) -> void:
	var id := int(info["id"])
	if _remotes.has(id):
		return
	var remote = Remote.new()
	add_child(remote)
	remote.setup(info)
	_remotes[id] = remote
