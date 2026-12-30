extends Node3D
# Тестовая карта 40x40 м и освещение.

const Models := preload("res://scripts/models.gd")


func _ready() -> void:
	var env := Environment.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.26, 0.45)
	sky_material.sky_horizon_color = Color(0.80, 0.62, 0.48)
	sky_material.ground_horizon_color = Color(0.45, 0.38, 0.34)
	sky_material.ground_bottom_color = Color(0.12, 0.11, 0.11)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.60, 0.72)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.3
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.15
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_color = Color(1.0, 0.91, 0.78)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)
	var shadows := func(): sun.shadow_enabled = Settings.quality > 0
	shadows.call()
	Settings.changed.connect(shadows)

	var ground := Color(0.36, 0.40, 0.33)
	var wall := Color(0.55, 0.53, 0.50)
	var crate := Color(0.66, 0.45, 0.22)
	var accent := Color(0.85, 0.42, 0.20)
	var blue := Color(0.24, 0.40, 0.58)

	_block(Vector3(40, 1, 40), Vector3(0, -0.5, 0), ground)
	for side in [-1.0, 1.0]:
		_block(Vector3(41, 4, 1), Vector3(0, 2, 20.5 * side), wall)
		_block(Vector3(1, 4, 40), Vector3(20.5 * side, 2, 0), wall)
		_block(Vector3(8, 2.6, 0.6), Vector3(6 * side, 1.3, 8 * side), wall)      # укрытия
		_block(Vector3(0.6, 2.6, 8), Vector3(10 * side, 1.3, -6 * side), wall)
		_block(Vector3(1.6, 0.8, 1.6), Vector3(4 * side, 0.4, -4 * side), crate)  # на ящики можно запрыгнуть
		_block(Vector3(1.6, 1.6, 1.6), Vector3(5.6 * side, 0.8, -4 * side), crate)
		_block(Vector3(1.2, 1.2, 1.2), Vector3(13 * side, 0.6, 10 * side), crate)
		_block(Vector3(3, 1.1, 0.5), Vector3(0, 0.55, 13 * side), blue)
	_block(Vector3(3, 0.5, 3), Vector3(0, 0.25, 0), accent)                        # центральная площадка
	_block(Vector3(0.8, 4, 0.8), Vector3(0, 2.5, 0), blue)


func _block(size: Vector3, pos: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	var surface := "concrete"
	if color.is_equal_approx(Color(0.66, 0.45, 0.22)):
		surface = "wood"
	elif color.is_equal_approx(Color(0.24, 0.40, 0.58)):
		surface = "metal"
	body.set_meta("surface", surface)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var visual := Models.box(body, size, Vector3.ZERO, color)
	visual.material_override = Models.textured(color, surface)
	add_child(body)
