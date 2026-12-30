extends RefCounted
# Низкополигональные модели из примитивов. Материалы общие — меньше переключений.

static var _materials := {}


static func mat(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key := color.to_html() + str(unshaded)
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.8
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_materials[key] = m
	return _materials[key]


static func textured(color: Color, kind: String) -> StandardMaterial3D:
	var key := "world" + color.to_html() + kind
	if not _materials.has(key):
		var file: String = {"wood": "cloth", "metal": "metal"}.get(kind, "polymer")
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.albedo_texture = _texture("res://models/%s.png" % file)
		m.normal_enabled = true
		m.normal_texture = _texture("res://models/%s_n.png" % file)
		m.metallic = 0.35 if kind == "metal" else 0.0
		m.roughness = 0.5 if kind == "metal" else 0.85
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * (0.8 if kind == "wood" else 0.45)
		_materials[key] = m
	return _materials[key]


static func box(parent: Node, size: Vector3, pos: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = mat(color)
	node.position = pos
	node.rotation_degrees = rot
	parent.add_child(node)
	return node


# Готовые модели из res://models (генератор: tools/make_models.py).
# имя материала: [текстура, металличность, шероховатость, повторов на метр]
const SURFACES := {
	"skin": ["skin", 0.0, 0.62, 9.0],
	"cloth": ["cloth", 0.0, 0.95, 14.0],
	"metal": ["metal", 0.6, 0.42, 6.0],
	"steel": ["metal", 0.85, 0.26, 5.0],
	"polymer": ["polymer", 0.05, 0.55, 11.0],
}

static var _surface_materials := {}
static var _textures := {}


static func _texture(path: String) -> Texture2D:
	if not _textures.has(path):
		var image: Image = (load(path) as Texture2D).get_image()
		if image.is_compressed():
			image.decompress()
		image.generate_mipmaps()
		_textures[path] = ImageTexture.create_from_image(image)
	return _textures[path]


static func surface(kind: String) -> StandardMaterial3D:
	if not _surface_materials.has(kind):
		var info: Array = SURFACES[kind]
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.albedo_texture = _texture("res://models/%s.png" % info[0])
		m.normal_enabled = true
		m.normal_texture = _texture("res://models/%s_n.png" % info[0])
		m.normal_scale = 0.6
		m.metallic = info[1]
		m.roughness = info[2]
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * float(info[3])
		_surface_materials[kind] = m
	return _surface_materials[kind]


static func _paint(node: Node) -> void:
	if node is MeshInstance3D:
		var kind := str(node.name)
		node.material_override = surface(kind if SURFACES.has(kind) else "polymer")
	for child in node.get_children():
		_paint(child)


static func model(file: String) -> Node3D:
	var node: Node3D = (load("res://models/%s.glb" % file) as PackedScene).instantiate()
	_paint(node)
	return node


# Автомат типа АК, ствол смотрит в -Z. Магазин — отдельный узел "Mag".
static func rifle() -> Node3D:
	var root := Node3D.new()
	root.add_child(model("rifle"))
	var mag := model("rifle_mag")
	mag.name = "Mag"
	root.add_child(mag)
	return root


# Штык-нож M9, клинок смотрит в -Z.
static func knife() -> Node3D:
	return model("knife")
