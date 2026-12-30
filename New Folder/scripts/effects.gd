extends RefCounted
# Лёгкие эффекты на CPU-частицах: искры, дым, трассеры.

static var _materials := {}


static func _material(billboard: bool) -> StandardMaterial3D:
	if not _materials.has(billboard):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		if billboard:
			m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			var gradient := Gradient.new()
			gradient.set_color(0, Color(1, 1, 1, 1))
			gradient.set_color(1, Color(1, 1, 1, 0))
			var soft := GradientTexture2D.new()
			soft.gradient = gradient
			soft.width = 32
			soft.height = 32
			soft.fill = GradientTexture2D.FILL_RADIAL
			soft.fill_from = Vector2(0.5, 0.5)
			soft.fill_to = Vector2(1.0, 0.5)
			m.albedo_texture = soft
		_materials[billboard] = m
	return _materials[billboard]


static func burst(parent: Node, pos: Vector3, direction: Vector3, color: Color, amount: int, size: float, speed: float, life: float, gravity: float) -> void:
	var p := CPUParticles3D.new()
	var mesh := QuadMesh.new()
	mesh.size = Vector2(size, size)
	mesh.material = _material(true)
	p.mesh = mesh
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	p.direction = direction
	p.spread = 35.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, gravity, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = fade
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	parent.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)


static func impact(parent: Node, pos: Vector3, normal: Vector3, player_hit: bool) -> void:
	if player_hit:
		burst(parent, pos, normal, Color(1.0, 0.45, 0.6), 14, 0.09, 3.0, 0.35, -5.0)
		return
	burst(parent, pos + normal * 0.02, normal, Color(1.0, 0.75, 0.3), 9, 0.04, 5.0, 0.25, -9.0)
	burst(parent, pos + normal * 0.05, normal, Color(0.65, 0.62, 0.58, 0.55), 6, 0.28, 0.9, 0.7, 0.4)


static func shot(parent: Node, from: Vector3, to: Vector3) -> void:
	burst(parent, from, (to - from).normalized(), Color(0.8, 0.8, 0.82, 0.25), 4, 0.12, 0.6, 0.6, 0.5)
	var length := from.distance_to(to)
	if length < 1.5:
		return
	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.012, 0.012, 1.2)
	tracer.mesh = mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.82, 0.45)
	tracer.material_override = m
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := (to - from) / length
	tracer.position = from + dir * 0.8
	parent.add_child(tracer)
	tracer.look_at(to, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT)
	var tween := tracer.create_tween()
	tween.tween_property(tracer, "position", to - dir * 0.6, minf(0.12, length / 180.0))
	tween.tween_callback(tracer.queue_free)
