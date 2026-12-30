extends Node3D
# Руки и оружие от первого лица. Дочерний узел камеры.

const Models := preload("res://scripts/models.gd")
const STATS := {
	"rifle": {"cooldown": 0.11, "range": 80.0},
	"knife": {"cooldown": 0.55, "range": 2.2},
}
const MAG := 30
const RELOAD_TIME := 2.2
const SWITCH_TIME := 0.4
const ATTACK_TIME := 0.45
const BASE := Vector3(0.078, -0.068, -0.232)
const RIFLE_PIVOT := Vector3(0, -0.03, 0)
const KNIFE_AT := Vector3(0.019, 0.0, 0.061)
const KNIFE_GRIP := Vector3(0, 0, 0.055)
const KNIFE_SCALE := 1.1667

# Ключевые кадры: [доля времени, смещение, поворот в градусах]
const RIFLE_INSPECT := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.18, Vector3(-0.12, 0.05, -0.06), Vector3(8, 35, -30)],
	[0.42, Vector3(-0.13, 0.06, -0.06), Vector3(12, 45, -42)],
	[0.62, Vector3(-0.16, 0.06, -0.05), Vector3(5, 25, 48)],
	[0.82, Vector3(-0.16, 0.05, -0.05), Vector3(0, 20, 60)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const KNIFE_INSPECT := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.18, Vector3(-0.12, 0.05, 0.0), Vector3(0, 40, 65)],
	[0.40, Vector3(-0.13, 0.06, 0.0), Vector3(5, 50, 80)],
	[0.58, Vector3(-0.12, 0.05, 0.0), Vector3(10, 55, -70)],
	[0.78, Vector3(-0.08, 0.02, 0.0), Vector3(35, 20, -25)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const SLASH := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.22, Vector3(0.07, 0.07, 0.02), Vector3(15, -30, -30)],
	[0.52, Vector3(-0.30, -0.08, -0.12), Vector3(-22, 58, 45)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const STAB := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.25, Vector3(0.03, -0.02, 0.10), Vector3(10, -10, 0)],
	[0.48, Vector3(-0.08, 0.04, -0.26), Vector3(-22, 14, 10)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const RELOAD_GUN := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.12, Vector3(-0.03, 0.03, 0), Vector3(12, 8, 24)],
	[0.74, Vector3(-0.03, 0.03, 0), Vector3(14, 8, 22)],
	[0.86, Vector3(0, 0, 0.02), Vector3(5, 0, -10)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const RELOAD_MAG := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.18, Vector3.ZERO, Vector3.ZERO],
	[0.32, Vector3(0, -0.34, 0.05), Vector3(-15, 0, 0)],
	[0.45, Vector3(-0.1, -0.65, 0.1), Vector3(-30, 0, 0)],
	[0.62, Vector3(0, -0.30, 0.02), Vector3(-10, 0, 0)],
	[0.72, Vector3.ZERO, Vector3.ZERO],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]
const RELOAD_HAND := [
	[0.0, Vector3.ZERO, Vector3.ZERO],
	[0.18, Vector3(0, -0.11, 0.19), Vector3.ZERO],
	[0.32, Vector3(0, -0.45, 0.24), Vector3.ZERO],
	[0.45, Vector3(-0.1, -0.75, 0.3), Vector3.ZERO],
	[0.62, Vector3(0, -0.41, 0.21), Vector3.ZERO],
	[0.72, Vector3(0, -0.11, 0.19), Vector3.ZERO],
	[0.80, Vector3(0.05, 0.07, 0.22), Vector3(0, 0, -20)],
	[0.87, Vector3(0.05, 0.07, 0.30), Vector3(0, 0, -20)],
	[1.0, Vector3.ZERO, Vector3.ZERO],
]

var current := "rifle"
var aiming := false
var ammo := MAG
var reloading := 0.0

var _rifle: Node3D
var _knife: Node3D
var _mag: Node3D
var _left: Node3D
var _flash: Node3D
var _cooldown := 0.0
var _switching := 0.0
var _kick := 0.0
var _attack := 0.0
var _attack_stab := false
var _inspect := 0.0
var _inspect_time := 3.2
var _flash_time := 0.0
var _idle := 0.0
var _aim := 0.0
var _long_sound: AudioStreamPlayer


func _ready() -> void:
	scale = Vector3.ONE * 0.36   # маленький масштаб — оружие реже проходит сквозь стены
	position = BASE

	_rifle = Node3D.new()
	var gun: Node3D = Models.rifle()
	_mag = gun.get_node("Mag")
	_rifle.add_child(gun)
	_rifle.add_child(Models.model("hand_rifle_r"))
	_left = Models.model("hand_rifle_l")
	_rifle.add_child(_left)
	add_child(_rifle)

	_knife = Node3D.new()
	_knife.add_child(Models.knife())
	_knife.add_child(Models.model("hand_knife"))
	add_child(_knife)

	_flash = Node3D.new()
	_flash.position = Vector3(0, 0.006, -0.82)
	for angle in [0.0, 60.0, 120.0]:
		var ray := Models.box(_flash, Vector3(0.17, 0.025, 0.05), Vector3.ZERO, Color.WHITE, Vector3(0, 0, angle))
		ray.material_override = Models.mat(Color(1.0, 0.75, 0.25), true)
	_flash.visible = false
	_rifle.add_child(_flash)
	_no_shadows(self)

	# Мягкая подсветка, чтобы руки не проваливались в тень.
	var fill := OmniLight3D.new()
	fill.position = Vector3(-0.35, 0.4, 0.25)
	fill.omni_range = 1.0
	fill.light_energy = 0.3
	fill.light_color = Color(1.0, 0.95, 0.9)
	add_child(fill)
	_show_current()


func _no_shadows(node: Node) -> void:
	if node is MeshInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_no_shadows(child)


func _show_current() -> void:
	_rifle.visible = current == "rifle"
	_knife.visible = current == "knife"


func reset() -> void:
	ammo = MAG
	reloading = 0.0
	_cooldown = 0.0
	_inspect = 0.0
	_attack = 0.0


func switch_weapon() -> void:
	if _switching > 0.0:
		return
	_stop_long()
	Sfx.play("switch", -4.0)
	_switching = SWITCH_TIME
	reloading = 0.0
	_inspect = 0.0


func start_reload() -> void:
	if current == "rifle" and reloading <= 0.0 and ammo < MAG and _switching <= 0.0:
		_stop_long()
		reloading = RELOAD_TIME
		_long_sound = Sfx.play("reload", -3.0, 0.0)
		_inspect = 0.0


func inspect() -> void:
	if reloading <= 0.0 and _switching <= 0.0 and _attack <= 0.0 and _inspect <= 0.0:
		_inspect_time = 3.2 if current == "rifle" else 2.6
		_inspect = _inspect_time
		_long_sound = Sfx.play("inspect", -6.0, 0.0)


func _stop_long() -> void:
	if _long_sound != null:
		_long_sound.stop()
		_long_sound = null


func attack_range() -> float:
	return STATS[current]["range"]


# true — выстрел или удар действительно произошёл.
func try_attack() -> bool:
	if _cooldown > 0.0 or _switching > 0.0 or reloading > 0.0:
		return false
	if current == "rifle":
		if ammo <= 0:
			Sfx.play("empty")
			start_reload()
			return false
		ammo -= 1
		Sfx.play("shot", -5.0)
		_kick = 1.0
		_flash_time = 0.045
		_flash.rotation.z = randf() * TAU
	else:
		Sfx.play("slash", -3.0, 0.1)
		_attack = ATTACK_TIME
		_attack_stab = not _attack_stab
	if _inspect > 0.0:
		_stop_long()
	_inspect = 0.0
	_cooldown = STATS[current]["cooldown"]
	return true


# Плавная выборка из ключевых кадров: [смещение, поворот в радианах].
func _sample(keys: Array, t: float) -> Array:
	for i in range(1, keys.size()):
		if t <= keys[i][0]:
			var a: Array = keys[i - 1]
			var b: Array = keys[i]
			var w := smoothstep(0.0, 1.0, (t - float(a[0])) / (float(b[0]) - float(a[0])))
			var from_pos: Vector3 = a[1]
			var from_rot: Vector3 = a[2]
			return [from_pos.lerp(b[1], w), from_rot.lerp(b[2], w) * (PI / 180.0)]
	return [Vector3.ZERO, Vector3.ZERO]


func animate(delta: float, bob: float, sway: Vector2) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_idle += delta
	if _switching > 0.0:
		var before := _switching
		_switching = maxf(0.0, _switching - delta)
		if before > SWITCH_TIME * 0.5 and _switching <= SWITCH_TIME * 0.5:
			current = "knife" if current == "rifle" else "rifle"
			_show_current()
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			ammo = MAG
	_attack = maxf(0.0, _attack - delta)
	_inspect = maxf(0.0, _inspect - delta)
	_kick = move_toward(_kick, 0.0, delta * 9.0)
	_flash_time -= delta
	_flash.visible = _flash_time > 0.0

	# Ожидание: дыхание и покачивание при ходьбе.
	var lower := 0.0
	if _switching > 0.0:
		lower = sin(PI * (1.0 - _switching / SWITCH_TIME)) * 0.2
	var breath := sin(_idle * 1.7)
	_aim = move_toward(_aim, 1.0 if aiming and current == "rifle" and reloading <= 0.0 else 0.0, delta * 6.0)
	var aim_weight := smoothstep(0.0, 1.0, _aim)
	var target := BASE.lerp(Vector3(0.0, -0.037, -0.2), aim_weight) + Vector3(sway.x + sin(bob) * 0.004, sway.y - absf(cos(bob)) * 0.004 - lower + breath * 0.0012, _kick * 0.018)
	target = target.lerp(Vector3(0.0, -0.037, -0.2 + _kick * 0.012), aim_weight)
	position = position.lerp(target, 1.0 - exp(-30.0 * delta))
	rotation = Vector3(_kick * 0.06 - lower * 1.5 + breath * 0.006, sin(_idle * 0.9) * 0.005, 0)

	var progress := 1.0 - _inspect / _inspect_time
	_pose_rifle(progress)
	_pose_knife(progress)


func _pose_rifle(progress: float) -> void:
	var gun := [Vector3.ZERO, Vector3.ZERO]
	var mag := [Vector3.ZERO, Vector3.ZERO]
	var hand := [Vector3.ZERO, Vector3.ZERO]
	if reloading > 0.0:
		var t := 1.0 - reloading / RELOAD_TIME
		gun = _sample(RELOAD_GUN, t)
		mag = _sample(RELOAD_MAG, t)
		hand = _sample(RELOAD_HAND, t)
	elif _inspect > 0.0:
		gun = _sample(RIFLE_INSPECT, progress)
	var turn := Basis.from_euler(gun[1])
	_rifle.transform = Transform3D(turn, gun[0] + RIFLE_PIVOT - turn * RIFLE_PIVOT)
	_mag.position = mag[0]
	_mag.rotation = mag[1]
	_left.position = hand[0]
	_left.rotation = hand[1]


func _pose_knife(progress: float) -> void:
	var pose := [Vector3.ZERO, Vector3.ZERO]
	if _attack > 0.0:
		pose = _sample(STAB if _attack_stab else SLASH, 1.0 - _attack / ATTACK_TIME)
	elif _inspect > 0.0:
		pose = _sample(KNIFE_INSPECT, progress)
	var base := Basis.from_euler(Vector3(deg_to_rad(28), deg_to_rad(28), deg_to_rad(-12)))
	var turn := Basis.from_euler(pose[1]) * base
	var scaled := turn * Basis.from_scale(Vector3.ONE * KNIFE_SCALE)
	_knife.transform = Transform3D(scaled, KNIFE_AT + pose[0] - scaled * KNIFE_GRIP)
