extends Node3D
# Персонаж со скелетом: плавное смешивание ходьбы, бега, приседа, прыжка и смерти.

const Models := preload("res://scripts/models.gd")
const NAMES := ["Мика", "Рен", "Сора"]

var velocity_local := Vector3.ZERO   # скорость относительно взгляда персонажа
var crouched := false
var airborne := false
var dead := false
var pitch := 0.0
var knife_out := false
var legs_only := false

var _skin := 0
var _model: Node3D
var _skeleton: Skeleton3D
var _weapon: Node3D
var _rifle: Node3D
var _knife: Node3D
var _speed := 0.0
var _phase := 0.0
var _idle := 0.0
var _crouch := 0.0
var _air := 0.0
var _death := 0.0
var _blade := 0.0
var _attack := 0.0


static func create(skin: int, only_legs: bool = false) -> Node3D:
	var node: Node3D = load("res://scripts/character.gd").new()
	node._skin = posmod(skin, NAMES.size())
	node.legs_only = only_legs
	return node


func _ready() -> void:
	_model = (load("res://models/char%d.glb" % _skin) as PackedScene).instantiate()
	add_child(_model)
	_skeleton = _model.find_children("*", "Skeleton3D", true, false)[0]
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.75
	material.rim_enabled = true
	material.rim = 0.25
	for mesh in _model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		if legs_only:
			mesh.visible = str(mesh.name).begins_with("legs")
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if legs_only:
		return
	_weapon = Node3D.new()
	_model.add_child(_weapon)
	_rifle = Models.rifle()
	_weapon.add_child(_rifle)
	_knife = Models.knife()
	_weapon.add_child(_knife)


func attack() -> void:
	_attack = 1.0


func revive() -> void:
	dead = false
	_death = 0.0


func _bone(bone_name: String) -> int:
	return _skeleton.find_bone(bone_name)


func _turn(bone_name: String, x: float, z: float = 0.0) -> void:
	var i := _bone(bone_name)
	if i >= 0:
		_skeleton.set_bone_pose_rotation(i, Quaternion.from_euler(Vector3(x, 0.0, z)))


func _process(delta: float) -> void:
	var k := 1.0 - exp(-10.0 * delta)
	var flat := Vector2(velocity_local.x, velocity_local.z)
	_speed = lerpf(_speed, minf(flat.length(), 6.0), k)
	_crouch = lerpf(_crouch, 1.0 if crouched else 0.0, k)
	_air = lerpf(_air, 1.0 if airborne else 0.0, k)
	_blade = lerpf(_blade, 1.0 if knife_out else 0.0, 1.0 - exp(-14.0 * delta))
	_death = move_toward(_death, 1.0 if dead else 0.0, delta * 1.6)
	_attack = move_toward(_attack, 0.0, delta * 4.0)
	_idle += delta

	var direction := -1.0 if velocity_local.z > 0.3 else 1.0
	_phase += delta * _speed * 2.3 * direction
	var move := clampf(_speed / 2.0, 0.0, 1.0) * (1.0 - _air)
	var run := clampf((_speed - 2.5) / 2.5, 0.0, 1.0)
	var swing := move * lerpf(0.42, 0.78, run)
	var alive := 1.0 - _death

	for side in [["l", 0.0], ["r", PI]]:
		var p: float = _phase + side[1]
		var thigh := sin(p) * swing
		var shin := -maxf(0.0, cos(p)) * swing * 1.7 - 0.04
		thigh = lerpf(thigh, sin(p) * swing * 0.45 + 1.1, _crouch)
		shin = lerpf(shin, -1.9 - maxf(0.0, cos(p)) * swing * 0.5, _crouch)
		var jump_thigh := 0.75 if side[0] == "l" else 0.2
		var jump_shin := -1.2 if side[0] == "l" else -0.55
		thigh = lerpf(thigh, jump_thigh, _air) * alive
		shin = lerpf(shin, jump_shin, _air) * alive - 0.5 * sin(_death * PI)
		var roll := clampf(velocity_local.x / 5.0, -1.0, 1.0) * 0.18 * sin(p) * alive
		_turn("thigh_" + side[0], thigh, roll)
		_turn("shin_" + side[0], shin)
		_turn("foot_" + side[0], -(thigh + shin) * 0.8)

	var bob := absf(cos(_phase)) * 0.045 * move * (1.0 - _crouch)
	var breath := sin(_idle * 1.8)
	var hips := _bone("hips")
	_skeleton.set_bone_pose_position(hips, Vector3(0, 0.93 - 0.34 * _crouch + bob - 0.02 * move + breath * 0.003, 0))
	var lean := (-0.16 * run * direction - 0.28 * _crouch) * alive
	_turn("spine", lean + breath * 0.012, sin(_phase) * 0.04 * move)
	_turn("chest", (pitch * 0.35 + breath * 0.008) * alive)
	_turn("neck", pitch * 0.2 * alive - lean * 0.5)
	_turn("head", pitch * 0.35 * alive - lean * 0.5 + 0.35 * _death)

	# Падение назад при смерти: поворот вокруг ступней.
	var fall := _death * _death
	_model.rotation.x = fall * PI * 0.5
	_model.position.y = fall * 0.12

	if not legs_only:
		_hold_weapon(breath)


func _hold_weapon(breath: float) -> void:
	var chest := _skeleton.get_bone_global_pose(_bone("chest"))
	var aim := Basis.from_euler(Vector3(pitch, 0, 0))
	var pivot := chest.origin + Vector3(0, 0.10, 0)
	var stab := sin(_attack * PI)
	var gun := Transform3D(aim, pivot + aim * Vector3(0.09, -0.07 + breath * 0.004, -0.22 + _attack * 0.03))
	var right := gun * Vector3(0.04, -0.07, 0.17)
	var left := gun * Vector3(-0.05, -0.06, -0.14)
	var blade_hand := pivot + aim * Vector3(0.20 - stab * 0.16, -0.17 + stab * 0.08, -0.26 - stab * 0.2)
	right = right.lerp(blade_hand, _blade)
	left = left.lerp(chest.origin + Vector3(-0.24, -0.22, -0.12 - sin(_phase) * 0.1), _blade)

	_weapon.visible = _death < 0.3
	_rifle.visible = _blade < 0.5
	_knife.visible = not _rifle.visible
	_weapon.transform = gun
	_knife.position = gun.affine_inverse() * (right + aim * Vector3(0, -0.03, -0.09))
	_reach("r", right, Vector3(0.6, -1.0, 0.3), chest)
	_reach("l", left, Vector3(-0.6, -1.0, 0.2), chest)


# Двухзвенная обратная кинематика руки. В позе покоя кости не повёрнуты.
func _reach(side: String, target: Vector3, pole: Vector3, chest: Transform3D) -> void:
	var upper := _bone("upper_" + side)
	var fore := _bone("fore_" + side)
	var hand := _bone("hand_" + side)
	var upper_offset := _skeleton.get_bone_rest(upper).origin
	var fore_offset := _skeleton.get_bone_rest(fore).origin
	var hand_offset := _skeleton.get_bone_rest(hand).origin
	var a := fore_offset.length()
	var b := hand_offset.length()
	var shoulder := chest * upper_offset
	var to := target - shoulder
	var d := clampf(to.length(), 0.08, a + b - 0.002)
	var dir := to.normalized()
	var angle := acos(clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0))
	var bend := (pole - dir * pole.dot(dir)).normalized()
	var elbow := shoulder + (dir * cos(angle) + bend * sin(angle)) * a
	var upper_turn := Quaternion(fore_offset.normalized(), (elbow - shoulder).normalized())
	var fore_turn := Quaternion(hand_offset.normalized(), (shoulder + dir * d - elbow).normalized())
	var base := chest.basis.get_rotation_quaternion()
	var relaxed := Quaternion.IDENTITY
	_skeleton.set_bone_pose_rotation(upper, (base.inverse() * upper_turn).slerp(relaxed, _death))
	_skeleton.set_bone_pose_rotation(fore, (upper_turn.inverse() * fore_turn).slerp(relaxed, _death))
