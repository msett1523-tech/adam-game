extends Node3D
## Procedural fruiting plant; no external textures or imported resources.

var available: bool = true
var hunger_value: float = 28.0
var thirst_value: float = 16.0

func _ready() -> void:
	_build_plant()

func _mat(color: Color, roughness: float = 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m

func _build_plant() -> void:
	var stem_mat := _mat(Color(0.20, 0.34, 0.13))
	var leaf_mat := _mat(Color(0.24, 0.52, 0.19))
	var fruit_mat := _mat(Color(0.82, 0.20, 0.12), 0.35)
	var stem := MeshInstance3D.new()
	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.035
	stem_mesh.bottom_radius = 0.055
	stem_mesh.height = 0.8
	stem.mesh = stem_mesh
	stem.material_override = stem_mat
	stem.position.y = 0.4
	add_child(stem)
	for i in range(3):
		var leaf := MeshInstance3D.new()
		var leaf_mesh := SphereMesh.new()
		leaf_mesh.radius = 0.25
		leaf.mesh = leaf_mesh
		leaf.material_override = leaf_mat
		leaf.scale = Vector3(1.0, 0.24, 0.55)
		leaf.position = Vector3(0.2 if i % 2 == 0 else -0.2, 0.45 + i * 0.12, 0.0)
		leaf.rotation.z = 0.5 if i % 2 == 0 else -0.5
		add_child(leaf)
	for i in range(3):
		var fruit := MeshInstance3D.new()
		var fruit_mesh := SphereMesh.new()
		fruit_mesh.radius = 0.13
		fruit.mesh = fruit_mesh
		fruit.material_override = fruit_mat
		fruit.position = Vector3(cos(float(i) * TAU / 3.0) * 0.19, 0.82, sin(float(i) * TAU / 3.0) * 0.19)
		add_child(fruit)

func harvest() -> Dictionary:
	if not available:
		return {"hunger": 0.0, "thirst": 0.0}
	available = false
	for child in get_children():
		if child is MeshInstance3D:
			child.visible = false
	return {"hunger": hunger_value, "thirst": thirst_value}
