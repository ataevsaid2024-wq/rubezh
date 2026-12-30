extends CharacterBody3D
# Локальный игрок: камера, движение, стрельба и отправка своего состояния.

const Weapons := preload("res://scripts/weapons.gd")
const SPEED := 5.0
const CROUCH_SPEED := 2.6
const JUMP := 5.6
const GRAVITY := 15.0

var controls          # touch_controls.gd
var weapons           # weapons.gd
var camera: Camera3D
var active := false   # false — ещё не вошли в мир или убиты
var epoch := 0

var _head: Node3D
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _yaw := 0.0
var _pitch := 0.0
var _crouched := false
var _bob := 0.0
var _sway := Vector2.ZERO
var _send_timer := 0.0


func _ready() -> void:
	collision_layer = 4
	collision_mask = 1
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.35
	_capsule.height = 1.8
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	_shape.position.y = 0.9
	add_child(_shape)
	_head = Node3D.new()
	_head.position.y = 1.6
	add_child(_head)
	camera = Camera3D.new()
	camera.fov = 75.0
	camera.near = 0.02
	camera.far = 90.0
	_head.add_child(camera)
	weapons = Weapons.new()
	camera.add_child(weapons)
	camera.make_current()


func spawn_at(pos: Vector3, new_epoch: int) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	epoch = new_epoch
	# Смотрим в центр карты.
	_yaw = atan2(pos.x, pos.z)
	_pitch = 0.0
	rotation.y = _yaw
	_head.rotation.x = 0.0
	weapons.reset()
	active = true


func add_look(delta_pixels: Vector2) -> void:
	_yaw -= delta_pixels.x * 0.0045
	_pitch = clampf(_pitch - delta_pixels.y * 0.0045, -1.45, 1.45)


func _unhandled_input(event: InputEvent) -> void:
	# Управление для проверки на компьютере.
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		add_look(event.relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_Q: weapons.switch_weapon()
			KEY_R: weapons.start_reload()
			KEY_V: weapons.inspect()
			KEY_C: controls.crouch = not controls.crouch


func _process(delta: float) -> void:
	var look: Vector2 = controls.take_look()
	add_look(look)
	var smooth := 1.0 - exp(-35.0 * delta)
	rotation.y = lerp_angle(rotation.y, _yaw, smooth)
	_head.rotation.x = lerpf(_head.rotation.x, _pitch, smooth)
	_head.position.y = lerpf(_head.position.y, 1.0 if _crouched else 1.6, 1.0 - exp(-12.0 * delta))
	_sway = _sway.lerp(Vector2(-look.x, look.y) * 0.0004, 1.0 - exp(-10.0 * delta))
	var flat := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and flat > 0.5:
		_bob += delta * flat * 2.0
	camera.position.y = sin(_bob * 2.0) * 0.022 if is_on_floor() and flat > 0.5 else lerpf(camera.position.y, 0.0, smooth)
	weapons.animate(delta, _bob, _sway.limit_length(0.02))
	if active and (controls.fire or Input.is_physical_key_pressed(KEY_F)):
		_attack()


func _physics_process(delta: float) -> void:
	if not active:
		return
	_update_crouch()
	var input: Vector2 = controls.move
	var keys := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if keys != Vector2.ZERO:
		input = keys.normalized()
	var wish := basis * Vector3(input.x, 0, input.y)
	var speed := CROUCH_SPEED if _crouched else SPEED
	var accel := 40.0 if is_on_floor() else 8.0
	velocity.x = move_toward(velocity.x, wish.x * speed, accel * delta)
	velocity.z = move_toward(velocity.z, wish.z * speed, accel * delta)
	var jump: bool = controls.take_jump() or Input.is_physical_key_pressed(KEY_SPACE)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif jump and not _crouched:
		velocity.y = JUMP
	move_and_slide()

	_send_timer -= delta
	if _send_timer <= 0.0:
		_send_timer = 0.05
		Net.send_msg({
			"t": "state", "e": epoch,
			"p": [global_position.x, global_position.y, global_position.z],
			"yaw": rotation.y, "pitch": _head.rotation.x,
			"c": _crouched, "w": weapons.current,
		})


func _update_crouch() -> void:
	var wanted: bool = controls.crouch
	if wanted == _crouched:
		return
	# Нельзя встать, если над головой препятствие.
	if not wanted and test_move(global_transform, Vector3.UP * 0.6):
		return
	_crouched = wanted
	_capsule.height = 1.2 if _crouched else 1.8
	_shape.position.y = _capsule.height * 0.5


func _attack() -> void:
	if not weapons.try_attack():
		return
	var from := camera.global_position
	var to: Vector3 = from - camera.global_transform.basis.z * weapons.attack_range()
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := 0
	if not hit.is_empty() and hit["collider"].has_meta("pid"):
		target = int(hit["collider"].get_meta("pid"))
	Net.send_msg({"t": "attack", "w": weapons.current, "target": target})
