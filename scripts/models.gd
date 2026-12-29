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


# Автомат типа АК, ствол смотрит в -Z.
static func rifle() -> Node3D:
	var root := Node3D.new()
	var metal := Color(0.13, 0.14, 0.16)
	var wood := Color(0.48, 0.24, 0.09)
	box(root, Vector3(0.07, 0.10, 0.36), Vector3(0, 0, 0), metal)                  # ствольная коробка
	box(root, Vector3(0.06, 0.035, 0.24), Vector3(0, 0.065, -0.02), metal)         # крышка
	box(root, Vector3(0.076, 0.07, 0.20), Vector3(0, -0.005, -0.27), wood)         # цевьё
	box(root, Vector3(0.04, 0.035, 0.20), Vector3(0, 0.05, -0.27), wood)           # накладка
	box(root, Vector3(0.028, 0.028, 0.30), Vector3(0, 0.008, -0.50), metal)        # ствол
	box(root, Vector3(0.02, 0.075, 0.02), Vector3(0, 0.055, -0.60), metal)         # мушка
	box(root, Vector3(0.05, 0.13, 0.07), Vector3(0, -0.105, -0.07), metal, Vector3(18, 0, 0))
	box(root, Vector3(0.048, 0.11, 0.07), Vector3(0, -0.20, -0.125), metal, Vector3(38, 0, 0))  # изогнутый магазин
	box(root, Vector3(0.05, 0.13, 0.06), Vector3(0, -0.10, 0.12), wood, Vector3(-20, 0, 0))     # рукоять
	box(root, Vector3(0.06, 0.10, 0.28), Vector3(0, -0.035, 0.31), wood, Vector3(8, 0, 0))      # приклад
	return root


# Штык-нож типа M9, клинок смотрит в -Z.
static func knife() -> Node3D:
	var root := Node3D.new()
	var steel := Color(0.72, 0.75, 0.80)
	var dark := Color(0.16, 0.20, 0.14)
	box(root, Vector3(0.042, 0.05, 0.14), Vector3(0, 0, 0.05), dark)               # рукоять
	box(root, Vector3(0.05, 0.06, 0.02), Vector3(0, 0, 0.13), steel)               # навершие
	box(root, Vector3(0.03, 0.10, 0.018), Vector3(0, 0, -0.028), dark)             # гарда
	box(root, Vector3(0.012, 0.052, 0.20), Vector3(0, 0, -0.14), steel)            # клинок
	box(root, Vector3(0.012, 0.037, 0.037), Vector3(0, -0.007, -0.24), steel, Vector3(45, 0, 0))  # остриё
	for i in 4:
		box(root, Vector3(0.014, 0.012, 0.012), Vector3(0, 0.03, -0.06 - i * 0.022), dark)        # пила на обухе
	return root
