extends Node3D
# Другой игрок: персонаж, имя, хитбокс и плавная интерполяция.

const Character := preload("res://scripts/character.gd")

var pid := 0
var nick := ""

var _character
var _hitbox: StaticBody3D
var _capsule: CapsuleShape3D
var _shape: CollisionShape3D
var _label: Label3D
var _target := Vector3.ZERO
var _yaw := 0.0
var _velocity := Vector3.ZERO
var _air_time := 0.0
var _stride := 0.0
var _dead_time := 0.0


func setup(data: Dictionary) -> void:
	pid = int(data["id"])
	nick = str(data["name"])
	_character = Character.create(int(data.get("s", pid)))
	add_child(_character)

	_hitbox = StaticBody3D.new()
	_hitbox.collision_layer = 2
	_hitbox.collision_mask = 0
	_hitbox.set_meta("pid", pid)
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.34
	_capsule.height = 1.8
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = 0.9
	_hitbox.add_child(_shape)
	add_child(_hitbox)

	_label = Label3D.new()
	_label.text = nick
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 48
	_label.pixel_size = 0.005
	_label.outline_size = 12
	_label.position.y = 2.1
	add_child(_label)

	apply(data)
	position = _target
	rotation.y = _yaw
	if not bool(data["alive"]):
		set_alive(false)
		visible = false


func apply(data: Dictionary) -> void:
	var p: Array = data["p"]
	_target = Vector3(p[0], p[1], p[2])
	_yaw = float(data["yaw"])
	_character.pitch = float(data["pitch"])
	_character.crouched = bool(data["c"])
	_character.knife_out = str(data["w"]) == "knife"


func teleport(data: Dictionary) -> void:
	apply(data)
	position = _target
	set_alive(true)


func set_alive(alive: bool) -> void:
	if alive:
		visible = true
		_character.revive()
	else:
		_character.dead = true
		_dead_time = 0.0
	_label.visible = alive
	_hitbox.collision_layer = 2 if alive else 0


func play_attack() -> void:
	_character.attack()


# Точка дула и направление взгляда — для трассеров.
func muzzle() -> Vector3:
	return global_transform * Vector3(0.1, 1.0 if _character.crouched else 1.3, -0.7)


func forward() -> Vector3:
	return Basis.from_euler(Vector3(_character.pitch, rotation.y, 0)) * Vector3.FORWARD


func _process(delta: float) -> void:
	var k := 1.0 - exp(-15.0 * delta)
	var before := position
	position = position.lerp(_target, k)
	rotation.y = lerp_angle(rotation.y, _yaw, k)
	var moved := position - before
	_velocity = _velocity.lerp(moved / maxf(delta, 0.001), 1.0 - exp(-12.0 * delta))
	_air_time = 0.18 if absf(_velocity.y) > 1.2 else _air_time - delta
	_character.airborne = _air_time > 0.0
	_character.velocity_local = basis.inverse() * Vector3(_velocity.x, 0, _velocity.z)

	_stride += Vector2(moved.x, moved.z).length()
	if _stride > 2.0 and visible and not _character.dead:
		_stride = 0.0
		if not _character.airborne:
			Sfx.play_at(get_parent(), position, "step_concrete%d" % randi_range(1, 2), -8.0 if _character.crouched else 0.0)

	if _character.dead:
		_dead_time += delta
		if _dead_time > 2.6:
			visible = false
	_capsule.height = 1.25 if _character.crouched else 1.8
	_shape.position.y = _capsule.height * 0.5
	_label.position.y = 1.55 if _character.crouched else 2.05
