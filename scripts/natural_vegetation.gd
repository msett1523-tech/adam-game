extends Node3D
## Deterministic, quality-scaled one-acre vegetation test area using MultiMeshInstance3D.
## Asset folders are auto-scanned; procedural fallback meshes are used when no verified
## imported meshes exist. No guessed FBX filenames are referenced.

@export var planet: Node3D
@export var adam: Node3D
@export var seed: int = 8042026
@export var max_attempts: int = 450000
@export var generation_batch_size: int = 2500
@export_range(20.0, 100.0, 0.1) var local_world_radius_m: float = 35.9 # Circular footprint ~= 1 acre.

const QUALITY_COUNTS := {
	0: {"forest": 30, "bush": 80, "grass": 900, "visibility": 180.0},
	1: {"forest": 48, "bush": 140, "grass": 1800, "visibility": 180.0},
	2: {"forest": 70, "bush": 210, "grass": 2800, "visibility": 180.0},
}
const TREE_CLUSTER_RADIUS_M: float = 25.0
const BUSH_CLUSTER_RADIUS_M: float = 15.0
const GRASS_CLUSTER_RADIUS_M: float = 8.0

var _forest_instance: MultiMeshInstance3D
var _bush_instance: MultiMeshInstance3D
var _grass_instance: MultiMeshInstance3D
var _forest_mesh: Mesh
var _bush_mesh: Mesh
var _grass_mesh: Mesh
var _last_quality: int = -1
var tree_instance_count: int = 0
var bush_instance_count: int = 0
var grass_instance_count: int = 0
var generation_complete: bool = false
var _generation_token: int = 0
var _exclusion_refresh_queued: bool = false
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
	if adam and adam.global_position.length_squared() > 1.0:
		VegetationExclusions.register_zone("adam_initial_spawn", "gameplay", adam.global_position.normalized(), 18.0)
	if VegetationExclusions.has_signal("zones_changed"):
		VegetationExclusions.zones_changed.connect(_on_exclusion_zones_changed)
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
	print("Vegetation asset discovery: %d asset file candidates." % _asset_paths.size())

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
	leaves.vertex_color_use_as_albedo = true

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

	# Five overlapping, offset canopy lobes create an irregular broadleaf silhouette.
	var offsets: Array[Vector3] = [
		Vector3(0.0, 3.35, 0.0),
		Vector3(-0.62, 3.12, 0.10),
		Vector3(0.58, 3.28, 0.14),
		Vector3(0.08, 3.18, -0.58),
		Vector3(-0.08, 4.05, -0.05),
		Vector3(-0.55, 3.72, -0.48),
		Vector3(0.54, 3.78, -0.42),
		Vector3(0.48, 3.55, 0.55),
		Vector3(-0.48, 3.62, 0.52)
	]
	var scales: Array[Vector3] = [
		Vector3(1.0, 1.0, 1.0),
		Vector3(0.78, 0.76, 0.82),
		Vector3(0.82, 0.82, 0.76),
		Vector3(0.76, 0.72, 0.80),
		Vector3(0.72, 0.76, 0.72),
		Vector3(0.66, 0.68, 0.70),
		Vector3(0.70, 0.72, 0.68),
		Vector3(0.68, 0.64, 0.72),
		Vector3(0.64, 0.68, 0.66)
	]
	for i in range(offsets.size()):
		var crown := SphereMesh.new()
		crown.radius = 1.0
		crown.height = 2.0
		crown.radial_segments = 8
		crown.rings = 6
		var arrays := crown.get_mesh_arrays()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for j in range(vertices.size()):
			vertices[j] = Vector3(
				vertices[j].x * scales[i].x,
				vertices[j].y * scales[i].y,
				vertices[j].z * scales[i].z
			) + offsets[i]
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var surface_index := combined.get_surface_count()
		combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		combined.surface_set_material(surface_index, leaves)
	return combined

func _make_bush_mesh() -> Mesh:
	var combined := ArrayMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.19, 0.34, 0.12)
	material.roughness = 0.95
	material.vertex_color_use_as_albedo = true
	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.42, 0.0),
		Vector3(-0.38, 0.30, 0.16),
		Vector3(0.34, 0.32, -0.18)
	]
	var scales: Array[Vector3] = [
		Vector3(1.0, 0.78, 0.92),
		Vector3(0.78, 0.68, 0.78),
		Vector3(0.74, 0.72, 0.82)
	]
	for i in range(offsets.size()):
		var sphere := SphereMesh.new()
		sphere.radius = 0.68
		sphere.height = 1.25
		sphere.radial_segments = 8
		sphere.rings = 5
		var arrays := sphere.get_mesh_arrays()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for j in range(vertices.size()):
			vertices[j] = Vector3(
				vertices[j].x * scales[i].x,
				vertices[j].y * scales[i].y,
				vertices[j].z * scales[i].z
			) + offsets[i]
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var surface_index := combined.get_surface_count()
		combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		combined.surface_set_material(surface_index, material)
	return combined

func _make_grass_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.37, 0.49, 0.16)
	mat.roughness = 1.0
	mat.vertex_color_use_as_albedo = true
	st.set_material(mat)
	for blade in range(7):
		var angle := float(blade) * TAU / 7.0
		var width := 0.075 + float(blade % 3) * 0.018
		var side := Vector3(cos(angle), 0.0, sin(angle)) * width
		var height := 0.42 + float((blade * 3) % 5) * 0.075
		var bend := angle + 0.32
		var tip := Vector3(cos(bend), height, sin(bend)) * (0.12 + float(blade % 2) * 0.035)
		var left := -side
		var right := side
		st.add_vertex(left)
		st.add_vertex(right)
		st.add_vertex(tip)
		st.add_vertex(right)
		st.add_vertex(left)
		st.add_vertex(tip)
	st.generate_normals()
	return st.commit()

func _on_exclusion_zones_changed() -> void:
	if _last_quality < 0 or _exclusion_refresh_queued:
		return
	_exclusion_refresh_queued = true
	call_deferred("_refresh_for_exclusion_changes")

func _refresh_for_exclusion_changes() -> void:
	_exclusion_refresh_queued = false
	if not is_inside_tree() or _last_quality < 0:
		return
	var quality := _last_quality
	_last_quality = -1
	_rebuild_for_quality(quality)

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
	_generation_token += 1
	var token := _generation_token
	generation_complete = false
	tree_instance_count = 0
	bush_instance_count = 0
	grass_instance_count = 0
	var settings: Dictionary = QUALITY_COUNTS.get(q, QUALITY_COUNTS[1])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + q * 1009

	var forest_points: Array[Dictionary] = await _sample_clustered_points(
		int(settings.forest), 5.2, TREE_CLUSTER_RADIUS_M, 8, 18,
		"tree", rng, [], 0.0, 1.5, token
	)
	if token != _generation_token:
		return
	var bush_points: Array[Dictionary] = await _sample_clustered_points(
		int(settings.bush), 2.2, BUSH_CLUSTER_RADIUS_M, 18, 42,
		"bush", rng, forest_points, 5.0, 0.8, token
	)
	if token != _generation_token:
		return
	var reserved_for_grass: Array[Dictionary] = []
	reserved_for_grass.append_array(forest_points)
	reserved_for_grass.append_array(bush_points)
	var grass_points: Array[Dictionary] = await _sample_clustered_points(
		int(settings.grass), 0.65, GRASS_CLUSTER_RADIUS_M, 40, 90,
		"grass", rng, reserved_for_grass, 1.25, 0.25, token
	)
	if token != _generation_token:
		return

	_configure_multimesh(_forest_instance, _forest_mesh, forest_points, rng, 0.82, 1.18, float(settings.visibility), true)
	_configure_multimesh(_bush_instance, _bush_mesh, bush_points, rng, 0.72, 1.28, float(settings.visibility), false)
	_configure_multimesh(_grass_instance, _grass_mesh, grass_points, rng, 0.78, 1.24, float(settings.visibility) * 0.9, false)
	tree_instance_count = forest_points.size()
	bush_instance_count = bush_points.size()
	grass_instance_count = grass_points.size()
	var total := tree_instance_count + bush_instance_count + grass_instance_count
	generation_complete = tree_instance_count >= int(settings.forest) and bush_instance_count >= int(settings.bush) and grass_instance_count >= int(settings.grass)
	if not generation_complete:
		push_warning("Vegetation target incomplete: %d / %d instances." % [total, get_quality_target_total(q)])
	print("Vegetation quality %d complete: %d trees, %d bushes, %d grass clumps (%d / %d target)." % [
		q, tree_instance_count, bush_instance_count, grass_instance_count, total,
		int(settings.forest) + int(settings.bush) + int(settings.grass)
	])

func get_quality_target_total(q: int) -> int:
	var settings: Dictionary = QUALITY_COUNTS.get(q, QUALITY_COUNTS[1])
	return int(settings.forest) + int(settings.bush) + int(settings.grass)

func _random_land_direction(rng: RandomNumberGenerator, progress: float = -1.0) -> Vector3:
	# Autonomous planter expands in concentric bands from Adam toward the local boundary.
	var center: Vector3 = adam.global_position.normalized() if adam != null and adam.global_position.length_squared() > 1.0 else WorldMath.MAIN_CENTER.normalized()
	var reference := Vector3.UP if absf(center.y) < 0.9 else Vector3.RIGHT
	var tangent_a := center.cross(reference).normalized()
	var tangent_b := center.cross(tangent_a).normalized()
	var radius_limit := maxf(local_world_radius_m, 10.0)
	var radius_m := sqrt(rng.randf()) * radius_limit if progress < 0.0 else lerpf(5.0, radius_limit, sqrt(clampf(progress, 0.0, 1.0))) + rng.randf_range(-4.0, 4.0)
	radius_m = clampf(radius_m, 3.0, radius_limit)
	var angle := radius_m / WorldMath.PLANET_RADIUS
	var azimuth := rng.randf_range(0.0, TAU)
	return (center * cos(angle) + (tangent_a * cos(azimuth) + tangent_b * sin(azimuth)) * sin(angle)).normalized()

func _random_cluster_direction(center: Vector3, radius_m: float, rng: RandomNumberGenerator) -> Vector3:
	var reference := Vector3.UP if absf(center.y) < 0.9 else Vector3.RIGHT
	var tangent_a := center.cross(reference).normalized()
	var tangent_b := center.cross(tangent_a).normalized()
	var angle := sqrt(rng.randf()) * radius_m / WorldMath.PLANET_RADIUS
	var azimuth := rng.randf_range(0.0, TAU)
	var tangent := tangent_a * cos(azimuth) + tangent_b * sin(azimuth)
	return (center * cos(angle) + tangent * sin(angle)).normalized()

func _species_biome_weight(species: String, biome: int) -> float:
	match species:
		"tree":
			match biome:
				WorldMath.VegetationBiome.FOREST: return 1.0
				WorldMath.VegetationBiome.GRASSLAND: return 0.20
				WorldMath.VegetationBiome.FOOTHILL: return 0.06
		"bush":
			match biome:
				WorldMath.VegetationBiome.FOREST: return 0.82
				WorldMath.VegetationBiome.GRASSLAND: return 0.72
				WorldMath.VegetationBiome.BEACH: return 0.12
				WorldMath.VegetationBiome.FOOTHILL: return 0.34
				WorldMath.VegetationBiome.MOUNTAIN: return 0.05
		"grass":
			match biome:
				WorldMath.VegetationBiome.GRASSLAND: return 1.0
				WorldMath.VegetationBiome.FOREST: return 0.76
				WorldMath.VegetationBiome.BEACH: return 0.22
				WorldMath.VegetationBiome.FOOTHILL: return 0.22
				WorldMath.VegetationBiome.MOUNTAIN: return 0.025
	return 0.0

func _biome_instance_tint(species: String, biome: int, rng: RandomNumberGenerator) -> Color:
	var tint := Color.WHITE
	match species:
		"tree":
			match biome:
				WorldMath.VegetationBiome.FOREST: tint = Color(0.82, 0.94, 0.78)
				WorldMath.VegetationBiome.GRASSLAND: tint = Color(0.96, 0.98, 0.78)
				WorldMath.VegetationBiome.FOOTHILL: tint = Color(0.90, 0.90, 0.80)
		"bush":
			match biome:
				WorldMath.VegetationBiome.BEACH: tint = Color(0.94, 0.91, 0.76)
				WorldMath.VegetationBiome.FOREST: tint = Color(0.80, 0.94, 0.76)
				WorldMath.VegetationBiome.GRASSLAND: tint = Color(0.96, 0.98, 0.78)
				WorldMath.VegetationBiome.FOOTHILL: tint = Color(0.88, 0.90, 0.78)
				WorldMath.VegetationBiome.MOUNTAIN: tint = Color(0.82, 0.86, 0.78)
		"grass":
			match biome:
				WorldMath.VegetationBiome.BEACH: tint = Color(0.98, 0.91, 0.70)
				WorldMath.VegetationBiome.FOREST: tint = Color(0.80, 0.94, 0.74)
				WorldMath.VegetationBiome.GRASSLAND: tint = Color(0.98, 1.0, 0.78)
				WorldMath.VegetationBiome.FOOTHILL: tint = Color(0.90, 0.88, 0.76)
				WorldMath.VegetationBiome.MOUNTAIN: tint = Color(0.82, 0.86, 0.78)
	var variation := rng.randf_range(0.94, 1.06)
	return Color(tint.r * variation, tint.g * variation, tint.b * variation, 1.0)

func _cell_for(position: Vector3, cell_size: float) -> Vector3i:
	return Vector3i(floori(position.x / cell_size), floori(position.y / cell_size), floori(position.z / cell_size))

func _has_spacing_conflict(position: Vector3, spatial: Dictionary, cell_size: float, spacing: float) -> bool:
	var cell := _cell_for(position, cell_size)
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var key := Vector3i(cell.x + dx, cell.y + dy, cell.z + dz)
				if not spatial.has(key):
					continue
				for other in spatial[key]:
					if position.distance_to(other) < spacing:
						return true
	return false

func _add_to_spatial(position: Vector3, spatial: Dictionary, cell_size: float) -> void:
	var cell := _cell_for(position, cell_size)
	if not spatial.has(cell):
		spatial[cell] = []
	spatial[cell].append(position)

func _sample_clustered_points(
	target_count: int,
	min_spacing: float,
	cluster_radius: float,
	cluster_min: int,
	cluster_max: int,
	species: String,
	rng: RandomNumberGenerator,
	reserved_points: Array[Dictionary],
	reserved_spacing: float,
	exclusion_margin: float,
	token: int
) -> Array[Dictionary]:
	var accepted: Array[Dictionary] = []
	var own_spatial: Dictionary = {}
	var reserved_spatial: Dictionary = {}
	var reserved_cell_size := maxf(min_spacing, reserved_spacing)
	if reserved_spacing > 0.0:
		for reserved in reserved_points:
			_add_to_spatial(reserved.position, reserved_spatial, reserved_cell_size)

	var attempts := 0
	var cluster_center := Vector3.ZERO
	var cluster_remaining := 0
	while accepted.size() < target_count and attempts < max_attempts:
		attempts += 1
		var direction := _random_land_direction(rng, float(attempts) / maxf(float(max_attempts), 1.0)) if cluster_remaining <= 0 else _random_cluster_direction(cluster_center, cluster_radius, rng)
		if direction.length_squared() < 0.5:
			continue
		if not WorldMath.is_vegetation_suitable(direction):
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue
		var biome := int(WorldMath.get_vegetation_biome(direction))
		if rng.randf() > _species_biome_weight(species, biome):
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue
		if VegetationExclusions.is_excluded(direction, exclusion_margin):
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue

		var surface_radius := WorldMath.get_surface_radius(direction)
		if not is_finite(surface_radius) or surface_radius <= 0.0:
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue
		var world_position := direction * (surface_radius + 0.02)
		if _has_spacing_conflict(world_position, own_spatial, min_spacing, min_spacing):
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue
		if reserved_spacing > 0.0 and _has_spacing_conflict(world_position, reserved_spatial, reserved_cell_size, reserved_spacing):
			if cluster_remaining > 0:
				cluster_remaining -= 1
			continue

		_add_to_spatial(world_position, own_spatial, min_spacing)
		accepted.append({"position": world_position, "direction": direction, "biome": biome})
		if cluster_remaining <= 0:
			cluster_center = direction
			cluster_remaining = rng.randi_range(cluster_min, cluster_max)
		else:
			cluster_remaining -= 1

		if attempts % generation_batch_size == 0:
			await get_tree().process_frame
			if token != _generation_token:
				return accepted

	if accepted.size() < target_count:
		push_warning("Vegetation %s reached %d / %d after %d candidate attempts." % [species, accepted.size(), target_count, attempts])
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
	mm.use_colors = true
	mm.mesh = source_mesh
	mm.instance_count = points.size()
	var species := "tree"
	if instance == _bush_instance:
		species = "bush"
	elif instance == _grass_instance:
		species = "grass"
	for i in range(points.size()):
		var entry: Dictionary = points[i]
		var direction: Vector3 = entry.direction
		var position: Vector3 = entry.position
		var up: Vector3 = WorldMath.get_surface_normal(direction)
		var yaw := rng.randf_range(0.0, TAU)
		var basis := WorldMath.get_alignment_basis(up, yaw)
		var scale_value := rng.randf_range(min_scale, max_scale)
		basis = basis.scaled(Vector3(scale_value, scale_value, scale_value))
		mm.set_instance_transform(i, Transform3D(basis, position))
		mm.set_instance_color(i, _biome_instance_tint(species, int(entry.biome), rng))
	instance.multimesh = mm
	instance.visibility_range_begin = 0.0
	instance.visibility_range_end = visibility_end
	instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
