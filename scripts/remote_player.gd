extends Node3D
# Другой игрок: модель, имя, хитбокс и плавная интерполяция.

const Models := preload("res://scripts/models.gd")

var pid := 0
var nick := ""

var _body: Node3D
var _arms: Node3D
var _rifle: Node3D
var _knife: Node3D
var _hitbox: StaticBody3D
var _capsule: CapsuleShape3D
var _shape: CollisionShape3D
var _label: Label3D
var _target := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _crouched := false
var _anim := 0.0


func setup(data: Dictionary) -> void:
	pid = int(data["id"])
	nick = str(data["name"])
	var color := Color.from_hsv(fposmod(pid * 0.31, 1.0), 0.65, 0.85)
	var dark := Color(0.14, 0.15, 0.18)
	_body = Node3D.new()
	add_child(_body)
	for x in [-0.14, 0.14]:
		Models.box(_body, Vector3(0.22, 0.8, 0.26), Vector3(x, 0.4, 0), dark)
	Models.box(_body, Vector3(0.6, 0.66, 0.34), Vector3(0, 1.13, 0), color)
	Models.box(_body, Vector3(0.34, 0.34, 0.34), Vector3(0, 1.64, 0), Color(0.80, 0.60, 0.46))
	Models.box(_body, Vector3(0.36, 0.1, 0.02), Vector3(0, 1.68, -0.18), dark)
	_arms = Node3D.new()
	_arms.position = Vector3(0, 1.3, 0)
	_body.add_child(_arms)
	for x in [-0.36, 0.36]:
		Models.box(_arms, Vector3(0.13, 0.13, 0.5), Vector3(x * 0.85, -0.05, -0.18), color)
	_rifle = Models.rifle()
	_rifle.position = Vector3(0.14, -0.05, -0.42)
	_arms.add_child(_rifle)
	_knife = Models.knife()
	_knife.scale = Vector3.ONE * 1.3
	_knife.position = Vector3(0.3, -0.05, -0.5)
	_arms.add_child(_knife)

	_hitbox = StaticBody3D.new()
	_hitbox.collision_layer = 2
	_hitbox.collision_mask = 0
	_hitbox.set_meta("pid", pid)
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.38
	_capsule.height = 1.85
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = 0.925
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
	set_alive(bool(data["alive"]))


func apply(data: Dictionary) -> void:
	var p: Array = data["p"]
	_target = Vector3(p[0], p[1], p[2])
	_yaw = float(data["yaw"])
	_pitch = float(data["pitch"])
	_crouched = bool(data["c"])
	_rifle.visible = str(data["w"]) == "rifle"
	_knife.visible = not _rifle.visible


func teleport(data: Dictionary) -> void:
	apply(data)
	position = _target
	set_alive(true)


func set_alive(alive: bool) -> void:
	visible = alive
	_hitbox.collision_layer = 2 if alive else 0


func play_attack() -> void:
	_anim = 1.0


func _process(delta: float) -> void:
	var k := 1.0 - exp(-15.0 * delta)
	position = position.lerp(_target, k)
	rotation.y = lerp_angle(rotation.y, _yaw, k)
	_body.scale.y = lerpf(_body.scale.y, 0.68 if _crouched else 1.0, k)
	_capsule.height = 1.25 if _crouched else 1.85
	_shape.position.y = _capsule.height * 0.5
	_label.position.y = 1.55 if _crouched else 2.1
	_anim = move_toward(_anim, 0.0, delta * 5.0)
	_arms.rotation.x = _pitch + _anim * 0.12
	_arms.position.z = -sin(_anim * PI) * 0.18 if _knife.visible else _anim * 0.06
