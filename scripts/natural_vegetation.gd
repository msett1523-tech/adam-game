extends Node3D
## Deterministic, quality-scaled spherical lowland vegetation using MultiMeshInstance3D.
## Asset folders are auto-scanned; procedural fallback meshes are used when no verified
## imported meshes exist. No guessed FBX filenames are referenced.

@export var planet: Node3D
@export var adam: Node3D
@export var seed: int = 8042026
@export var max_attempts: int = 120000

const QUALITY_COUNTS := {
	0: {"forest": 60, "bush": 180, "grass": 700, "visibility": 420.0},
	1: {"forest": 120, "bush": 360, "grass": 1400, "visibility": 850.0},
	2: {"forest": 240, "bush": 650, "grass": 2600, "visibility": 1700.0},
}
const CAVE_SURFACE_DIR: Vector3 = Vector3(0.015, 0.362, 0.932)
const CAVE_CLEAR_RADIUS: float = 18.0

var _forest_instance: MultiMeshInstance3D
var _bush_instance: MultiMeshInstance3D
var _grass_instance: MultiMeshInstance3D
var _forest_mesh: Mesh
var _bush_mesh: Mesh
var _grass_mesh: Mesh
var _last_quality: int = -1
var bush_instance_count: int = 0
var grass_instance_count: int = 0
var _asset_paths: Array[String] = []

func _ready() -> void:
	_discover_asset_folders()
	_forest_mesh = _load_first_asset_mesh(["res://trees"])
	if _forest_mesh == null:
		_forest_mesh = _make_forest_mesh()
	_bush_mesh = _load_first_asset_mesh(["res://bushes"])
	_grass_mesh = _load_first_asset_mesh(["res://grass"])
	if _bush_mesh == null:
		_bush_mesh = _make_bush_mesh()
	if _grass_mesh == null:
		_grass_mesh = _make_grass_mesh()
	_forest_instance = MultiMeshInstance3D.new()
	_forest_instance.name = "ForestTreeMultiMesh"
	_forest_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_forest_instance)
	_bush_instance = MultiMeshInstance3D.new()
	_bush_instance.name = "BushMultiMesh"
	_bush_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_bush_instance)
	_grass_instance = MultiMeshInstance3D.new()
	_grass_instance.name = "GrassMultiMesh"
	_grass_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grass_instance)
	if planet and planet.has_signal("quality_changed"):
		planet.quality_changed.connect(_on_quality_changed)
	call_deferred("_apply_current_quality")

func _discover_asset_folders() -> void:
	for folder in ["res://trees", "res://rocks", "res://bushes", "res://grass"]:
		var dir := DirAccess.open(folder)
		if dir == null:
			continue
		dir.list_dir_begin()
		var file := dir.get_next()
		while file != "":
			if not dir.current_is_dir() and file.get_extension().to_lower() in ["fbx", "glb", "gltf", "tscn"]:
				_asset_paths.append(folder.path_join(file))
			file = dir.get_next()
		dir.list_dir_end()
	print("Vegetation asset discovery: %d verified mesh candidates." % _asset_paths.size())

func _load_first_asset_mesh(folders: Array[String]) -> Mesh:
	for folder in folders:
		var dir := DirAccess.open(folder)
		if dir == null:
			continue
		dir.list_dir_begin()
		var file := dir.get_next()
		while file != "":
			if not dir.current_is_dir() and file.get_extension().to_lower() in ["fbx", "glb", "gltf", "tscn"]:
				var resource := load(folder.path_join(file))
				if resource is PackedScene:
					var instance := (resource as PackedScene).instantiate()
					var found := _find_mesh_instance(instance)
					if found != null and found.mesh != null:
						var result: Mesh = found.mesh
						instance.free()
						dir.list_dir_end()
						print("Using imported vegetation mesh: %s" % folder.path_join(file))
						return result
					instance.free()
				elif resource is Mesh:
					dir.list_dir_end()
					return resource
			file = dir.get_next()
		dir.list_dir_end()
	return null

func _find_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var result := _find_mesh_instance(child)
		if result != null:
			return result
	return null

func _make_forest_mesh() -> Mesh:
	var combined := ArrayMesh.new()
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.25, 0.15, 0.085)
	bark.roughness = 0.96
	var leaves := StandardMaterial3D.new()
	leaves.albedo_color = Color(0.17, 0.34, 0.11)
	leaves.roughness = 0.92
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.16
	trunk.bottom_radius = 0.30
	trunk.height = 3.0
	trunk.radial_segments = 7
	var trunk_arrays := trunk.get_mesh_arrays()
	var trunk_vertices: PackedVector3Array = trunk_arrays[Mesh.ARRAY_VERTEX]
	for i in range(trunk_vertices.size()):
		trunk_vertices[i].y += 1.5
	trunk_arrays[Mesh.ARRAY_VERTEX] = trunk_vertices
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk_arrays)
	combined.surface_set_material(0, bark)
	var crown := SphereMesh.new()
	crown.radius = 1.0
	crown.height = 2.25
	crown.radial_segments = 9
	crown.rings = 6
	var crown_arrays := crown.get_mesh_arrays()
	var crown_vertices: PackedVector3Array = crown_arrays[Mesh.ARRAY_VERTEX]
	for i in range(crown_vertices.size()):
		crown_vertices[i].y += 3.45
	crown_arrays[Mesh.ARRAY_VERTEX] = crown_vertices
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, crown_arrays)
	combined.surface_set_material(1, leaves)
	return combined

func _make_bush_mesh() -> Mesh:
	var root := ArrayMesh.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.72
	sphere.height = 1.3
	sphere.radial_segments = 8
	sphere.rings = 5
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.19, 0.34, 0.12)
	material.roughness = 0.95
	sphere.material = material
	var arrays := sphere.get_mesh_arrays()
	root.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	root.surface_set_material(0, material)
	return root

func _make_grass_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.37, 0.49, 0.16)
	mat.roughness = 1.0
	st.set_material(mat)
	for blade in range(3):
		var angle := float(blade) * TAU / 3.0
		var side := Vector3(cos(angle), 0.0, sin(angle)) * 0.12
		var tip := Vector3(cos(angle + 0.4), 0.55 + float(blade % 2) * 0.12, sin(angle + 0.4)) * 0.13
		var base := Vector3.ZERO
		st.add_vertex(base - side)
		st.add_vertex(base + side)
		st.add_vertex(tip)
	st.generate_normals()
	return st.commit()

func _on_quality_changed(preset_name: String) -> void:
	var q := 1
	match preset_name:
		"LOW": q = 0
		"MEDIUM": q = 1
		"HIGH": q = 2
	_rebuild_for_quality(q)

func _apply_current_quality() -> void:
	var q := 1
	if planet:
		q = int(planet.get("current_quality"))
	_rebuild_for_quality(q)

func _rebuild_for_quality(q: int) -> void:
	if q == _last_quality:
		return
	_last_quality = q
	var settings: Dictionary = QUALITY_COUNTS.get(q, QUALITY_COUNTS[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + q * 1009
	var forest_points := _sample_points(int(settings.forest), 8.0, rng)
	var bush_points := _sample_points(int(settings.bush), 3.2, rng, forest_points, 5.5)
	var reserved_for_grass: Array[Dictionary] = []
	reserved_for_grass.append_array(forest_points)
	reserved_for_grass.append_array(bush_points)
	var grass_points := _sample_points(int(settings.grass), 1.15, rng, reserved_for_grass, 1.6)
	_configure_multimesh(_forest_instance, _forest_mesh, forest_points, rng, 0.82, 1.18, float(settings.visibility), true)
	_configure_multimesh(_bush_instance, _bush_mesh, bush_points, rng, 0.72, 1.28, float(settings.visibility), true)
	_configure_multimesh(_grass_instance, _grass_mesh, grass_points, rng, 0.78, 1.24, float(settings.visibility) * 0.72, false)
	bush_instance_count = bush_points.size()
	grass_instance_count = grass_points.size()
	print("Vegetation %s: %d trees, %d bushes, %d grass clumps." % [str(q), forest_points.size(), bush_instance_count, grass_instance_count])

func _sample_points(target_count: int, min_spacing: float, rng: RandomNumberGenerator, reserved_points: Array[Dictionary] = [], reserved_spacing: float = 0.0) -> Array[Dictionary]:
	var accepted: Array[Dictionary] = []
	var spatial: Dictionary = {}
	var reserved_spatial: Dictionary = {}
	var cave_dir := CAVE_SURFACE_DIR.normalized()
	var cell_size := min_spacing
	for reserved in reserved_points:
		var reserved_pos: Vector3 = reserved.position
		var reserved_cell := Vector3i(floori(reserved_pos.x / cell_size), floori(reserved_pos.y / cell_size), floori(reserved_pos.z / cell_size))
		if not reserved_spatial.has(reserved_cell):
			reserved_spatial[reserved_cell] = []
		reserved_spatial[reserved_cell].append(reserved_pos)
	var attempts := 0
	while accepted.size() < target_count and attempts < max_attempts:
		attempts += 1
		var y := rng.randf_range(-1.0, 1.0)
		var phi := rng.randf_range(0.0, TAU)
		var ring := sqrt(maxf(0.0, 1.0 - y * y))
		var direction := Vector3(cos(phi) * ring, y, sin(phi) * ring).normalized()
		if WorldMath.get_land_region(direction) < 0:
			continue
		if cave_dir.angle_to(direction) * WorldMath.PLANET_RADIUS < CAVE_CLEAR_RADIUS:
			continue
		if not WorldMath.is_lowland_suitable(direction):
			continue
		var radius := WorldMath.get_surface_radius(direction)
		var world_pos := direction * (radius - 0.35)
		var cell := Vector3i(floori(world_pos.x / cell_size), floori(world_pos.y / cell_size), floori(world_pos.z / cell_size))
		var overlaps := false
		var own_range := 1
		for dx in range(-own_range, own_range + 1):
			for dy in range(-own_range, own_range + 1):
				for dz in range(-own_range, own_range + 1):
					var key := Vector3i(cell.x + dx, cell.y + dy, cell.z + dz)
					if not spatial.has(key):
						continue
					for other in spatial[key]:
						if world_pos.distance_to(other) < min_spacing:
							overlaps = true
							break
					if overlaps:
						break
				if overlaps:
					break
			if overlaps:
				break
		if not overlaps and reserved_spacing > 0.0:
			var reserved_range := ceili(reserved_spacing / cell_size)
			for dx in range(-reserved_range, reserved_range + 1):
				for dy in range(-reserved_range, reserved_range + 1):
					for dz in range(-reserved_range, reserved_range + 1):
						var key := Vector3i(cell.x + dx, cell.y + dy, cell.z + dz)
						if not reserved_spatial.has(key):
							continue
						for other in reserved_spatial[key]:
							if world_pos.distance_to(other) < reserved_spacing:
								overlaps = true
								break
						if overlaps:
							break
					if overlaps:
						break
				if overlaps:
					break
		if overlaps:
			continue
		if not spatial.has(cell):
			spatial[cell] = []
		spatial[cell].append(world_pos)
		accepted.append({"position":world_pos, "direction":direction})
	return accepted

func _configure_multimesh(instance: MultiMeshInstance3D, source_mesh: Mesh, points: Array[Dictionary], rng: RandomNumberGenerator, min_scale: float, max_scale: float, visibility_end: float, cast_shadow: bool) -> void:
	if source_mesh == null:
		push_error("%s: source mesh is null; MultiMesh was not configured." % instance.name)
		return
	if source_mesh.get_surface_count() <= 0:
		push_error("%s: source mesh has no surfaces; MultiMesh was not configured." % instance.name)
		return
	print("%s mesh validation: %s, %d surfaces, %d points." % [instance.name, source_mesh.get_class(), source_mesh.get_surface_count(), points.size()])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = source_mesh
	mm.instance_count = points.size()
	for i in range(points.size()):
		var entry: Dictionary = points[i]
		var direction: Vector3 = entry.direction
		var position: Vector3 = entry.position
		var up := SphericalGravity.get_up_vector(position)
		var yaw := rng.randf_range(0.0, TAU)
		var basis := WorldMath.get_alignment_basis(up, yaw)
		var scale_value := rng.randf_range(min_scale, max_scale)
		basis = basis.scaled(Vector3(scale_value, scale_value, scale_value))
		mm.set_instance_transform(i, Transform3D(basis, position))
	instance.multimesh = mm
	instance.visibility_range_end = visibility_end
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
