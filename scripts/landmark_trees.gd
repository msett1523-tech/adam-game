extends Node3D
## Ten named, deterministic spherical landmark trees. All bases sit on WorldMath terrain
## and each tree's local +Y is aligned to the exact radial gravity-up vector.

const LANDMARKS: Array[Dictionary] = [
	{"id":"T01","name":"Dawn Banyan","lat":22.8,"lon":3.2,"scale":1.15,"height":17.0},
	{"id":"T02","name":"Cave Watcher","lat":19.6,"lon":-3.4,"scale":1.05,"height":15.5},
	{"id":"T03","name":"Skyward Giant","lat":28.4,"lon":-6.5,"scale":1.25,"height":21.0},
	{"id":"T04","name":"Golden Canopy","lat":15.8,"lon":8.4,"scale":1.12,"height":16.5},
	{"id":"T05","name":"East Isle Oak","lat":14.5,"lon":44.6,"scale":1.18,"height":17.5},
	{"id":"T06","name":"West Isle Pine","lat":-5.8,"lon":-48.3,"scale":1.16,"height":18.0},
	{"id":"T07","name":"South Atoll Tree","lat":-38.3,"lon":163.6,"scale":1.22,"height":16.0},
	{"id":"T08","name":"Mist Isle Ancient","lat":31.3,"lon":-139.8,"scale":1.14,"height":19.0},
	{"id":"T09","name":"Sunset Isle Titan","lat":-18.7,"lon":111.1,"scale":1.12,"height":18.5},
	{"id":"T10","name":"North Spire","lat":58.2,"lon":-159.8,"scale":1.20,"height":20.0},
]

var landmark_world_positions: Dictionary = {}
var _sway_pivots: Array[Node3D] = []
var _sway_phases: Array[float] = []
var _elapsed: float = 0.0
var _bark := StandardMaterial3D.new()
var _leaf_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	_bark.albedo_color = Color(0.25, 0.15, 0.085)
	_bark.roughness = 0.94
	for color in [Color(0.16,0.31,0.10), Color(0.22,0.37,0.13), Color(0.31,0.39,0.14)]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.88
		_leaf_materials.append(material)
	for i in range(LANDMARKS.size()):
		_create_landmark(LANDMARKS[i], i)

func _process(delta: float) -> void:
	_elapsed += delta
	for i in range(_sway_pivots.size()):
		var phase: float = _sway_phases[i]
		var pivot := _sway_pivots[i]
		pivot.rotation.z = sin(_elapsed * 0.42 + phase) * 0.025
		pivot.rotation.x = cos(_elapsed * 0.31 + phase * 1.7) * 0.018

func _lat_lon_to_direction(lat_deg: float, lon_deg: float) -> Vector3:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon)).normalized()

func _find_nearest_dry_direction(original: Vector3) -> Vector3:
	if WorldMath.get_elevation(original) > 0.0:
		return original
	var ref := Vector3.UP if absf(original.y) < 0.9 else Vector3.RIGHT
	var tangent_a := original.cross(ref).normalized()
	var tangent_b := original.cross(tangent_a).normalized()
	for ring in range(1, 81):
		var radius := float(ring) * 0.0015
		for sample in range(48):
			var angle := TAU * float(sample) / 48.0
			var candidate := (original + tangent_a * cos(angle) * radius + tangent_b * sin(angle) * radius).normalized()
			if WorldMath.get_elevation(candidate) > 0.0:
				return candidate
	return original

func _create_landmark(data: Dictionary, index: int) -> void:
	var original := _lat_lon_to_direction(float(data.lat), float(data.lon))
	var direction := _find_nearest_dry_direction(original)
	var elevation := WorldMath.get_elevation(direction)
	if elevation <= 0.0:
		push_warning("%s (%s) has no dry-land sample near requested coordinate." % [data.id, data.name])
		return
	if direction.angle_to(original) > 0.000001:
		var final_lat := rad_to_deg(asin(direction.y))
		var final_lon := rad_to_deg(atan2(direction.x, direction.z))
		print("%s nudged from %.4f, %.4f to %.4f, %.4f (elevation %.2f m, land region %d)" % [data.id, data.lat, data.lon, final_lat, final_lon, elevation, WorldMath.get_land_region(direction)])
	else:
		print("%s verified at %.4f, %.4f (elevation %.2f m, land region %d)" % [data.id, data.lat, data.lon, elevation, WorldMath.get_land_region(direction)])

	var radius := WorldMath.get_surface_radius(direction)
	var up := SphericalGravity.get_up_vector(direction * radius)
	var tree_root := Node3D.new()
	tree_root.name = "%s_%s" % [data.id, data.name.replace(" ", "")]
	add_child(tree_root)
	tree_root.global_position = direction * (radius - 0.35)
	var yaw := fposmod(float(index) * 2.399963, TAU)
	tree_root.global_basis = WorldMath.get_alignment_basis(up, yaw)
	tree_root.scale = Vector3.ONE * float(data.scale)
	landmark_world_positions[String(data.id)] = tree_root.global_position
	if VegetationExclusions != null:
		VegetationExclusions.register_zone("landmark_%s" % String(data.id), "gameplay", direction, 14.0)

	var height := float(data.height)
	var trunk := MeshInstance3D.new()
	trunk.name = "LandmarkTrunk"
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.38
	trunk_mesh.bottom_radius = 0.72
	trunk_mesh.height = height * 0.72
	trunk_mesh.radial_segments = 9
	trunk.mesh = trunk_mesh
	trunk.material_override = _bark
	trunk.position.y = height * 0.36
	tree_root.add_child(trunk)

	var canopy_pivot := Node3D.new()
	canopy_pivot.name = "CanopyWindPivot"
	canopy_pivot.position.y = height * 0.66
	tree_root.add_child(canopy_pivot)
	var canopy_count := 4 if index in [0,2,6,7,9] else 3
	for layer in range(canopy_count):
		var canopy := MeshInstance3D.new()
		var crown := SphereMesh.new()
		crown.radius = 1.0
		crown.height = 1.75
		crown.radial_segments = 12
		crown.rings = 8
		canopy.mesh = crown
		canopy.material_override = _leaf_materials[(index + layer) % _leaf_materials.size()]
		var spread := 1.0 - float(layer) * 0.13
		canopy.scale = Vector3(2.2 * spread, 1.35 * spread, 2.0 * spread)
		canopy.position = Vector3(sin(float(layer) * 2.4) * 0.48, float(layer) * 0.72, cos(float(layer) * 2.1) * 0.38)
		canopy_pivot.add_child(canopy)
	_sway_pivots.append(canopy_pivot)
	_sway_phases.append(float(index) * 1.6180339)
