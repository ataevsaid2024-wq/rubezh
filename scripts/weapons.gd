extends Node3D
# Оружие в руках от первого лица и его анимации. Дочерний узел камеры.

const Models := preload("res://scripts/models.gd")
const STATS := {
	"rifle": {"cooldown": 0.11, "range": 80.0},
	"knife": {"cooldown": 0.55, "range": 2.2},
}
const MAG := 30
const RELOAD_TIME := 1.6
const SWITCH_TIME := 0.35
const BASE := Vector3(0.085, -0.082, -0.19)

var current := "rifle"
var ammo := MAG
var reloading := 0.0

var _models := {}
var _cooldown := 0.0
var _switching := 0.0
var _kick := 0.0
var _swing := 0.0
var _flash: MeshInstance3D
var _flash_time := 0.0


func _ready() -> void:
	scale = Vector3.ONE * 0.36   # маленький масштаб — оружие реже проходит сквозь стены
	position = BASE
	for key in STATS:
		var holder := Node3D.new()
		var model: Node3D = Models.rifle() if key == "rifle" else Models.knife()
		holder.add_child(model)
		_hands(holder, key)
		_no_shadows(holder)
		add_child(holder)
		_models[key] = holder
	_flash = Models.box(_models["rifle"], Vector3(0.09, 0.09, 0.12), Vector3(0, 0.008, -0.70), Color.WHITE)
	_flash.material_override = Models.mat(Color(1.0, 0.75, 0.25), true)
	_flash.visible = false
	_show_current()


func _hands(holder: Node3D, key: String) -> void:
	var sleeve := Color(0.22, 0.28, 0.20)
	var skin := Color(0.80, 0.60, 0.46)
	var grip := Vector3(0, -0.11, 0.13) if key == "rifle" else Vector3(0, -0.02, 0.06)
	Models.box(holder, Vector3(0.09, 0.08, 0.09), grip, skin)
	Models.box(holder, Vector3(0.11, 0.11, 0.42), grip + Vector3(0.07, -0.09, 0.22), sleeve, Vector3(20, 18, 0))
	if key == "rifle":
		Models.box(holder, Vector3(0.09, 0.07, 0.10), Vector3(-0.01, -0.06, -0.27), skin)
		Models.box(holder, Vector3(0.10, 0.10, 0.50), Vector3(-0.14, -0.18, -0.08), sleeve, Vector3(25, -30, 0))


func _no_shadows(node: Node) -> void:
	if node is MeshInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_no_shadows(child)


func _show_current() -> void:
	for key in _models:
		_models[key].visible = key == current


func reset() -> void:
	ammo = MAG
	reloading = 0.0
	_cooldown = 0.0


func switch_weapon() -> void:
	if _switching > 0.0:
		return
	_switching = SWITCH_TIME
	reloading = 0.0


func start_reload() -> void:
	if current == "rifle" and reloading <= 0.0 and ammo < MAG and _switching <= 0.0:
		reloading = RELOAD_TIME


func attack_range() -> float:
	return STATS[current]["range"]


# true — выстрел или удар действительно произошёл.
func try_attack() -> bool:
	if _cooldown > 0.0 or _switching > 0.0 or reloading > 0.0:
		return false
	if current == "rifle":
		if ammo <= 0:
			start_reload()
			return false
		ammo -= 1
		_kick = 1.0
		_flash_time = 0.045
	else:
		_swing = 1.0
	_cooldown = STATS[current]["cooldown"]
	return true


func animate(delta: float, bob: float, sway: Vector2) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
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
	_kick = move_toward(_kick, 0.0, delta * 9.0)
	_swing = move_toward(_swing, 0.0, delta * 3.2)
	_flash_time -= delta
	_flash.visible = _flash_time > 0.0

	var lower := 0.0
	if _switching > 0.0:
		lower = sin(PI * (1.0 - _switching / SWITCH_TIME)) * 0.16
	if reloading > 0.0:
		lower += sin(PI * (1.0 - reloading / RELOAD_TIME)) * 0.07
	var slash := sin(_swing * PI)
	var target := BASE + Vector3(sway.x + sin(bob) * 0.004, sway.y - absf(cos(bob)) * 0.004 - lower, _kick * 0.018)
	target += Vector3(-0.09, 0.02, -0.07) * slash
	position = position.lerp(target, 1.0 - exp(-30.0 * delta))
	rotation = Vector3(_kick * 0.07 - lower * 2.0, slash * 0.9, slash * 0.7)
