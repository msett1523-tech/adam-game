extends Node3D
## Places procedural forage plants on nearby spherical terrain.

@export var planet: Node3D
@export var adam: Node3D
@export var plant_scene: PackedScene
@export var plant_count: int = 18

var _plants: Array[Node3D] = []

func _ready() -> void:
	call_deferred("_spawn_plants")

func _spawn_plants() -> void:
	if not planet or not adam or not plant_scene:
		return
	var origin: Vector3 = adam.global_position.normalized()
	var rng := RandomNumberGenerator.new()
	rng.seed = 80421
	var accepted_dirs: Array[Vector3] = []
	var attempts := 0
	while _plants.size() < plant_count and attempts < plant_count * 30:
		attempts += 1
		var tangent := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		tangent = tangent.slide(origin).normalized()
		if tangent.length_squared() < 0.01:
			tangent = origin.cross(Vector3.RIGHT).normalized()
		var angle := rng.randf_range(0.025, 0.16)
		var direction := (origin * cos(angle) + tangent * sin(angle)).normalized()
		if not WorldMath.is_lowland_suitable(direction):
			continue
		var too_close := false
		for previous in accepted_dirs:
			if previous.angle_to(direction) * WorldMath.PLANET_RADIUS < 2.5:
				too_close = true
				break
		if too_close:
			continue
		var plant := plant_scene.instantiate() as Node3D
		add_child(plant)
		var radius := WorldMath.get_surface_radius(direction)
		var position := direction * (radius - 0.35)
		var up := SphericalGravity.get_up_vector(position)
		plant.global_position = position
		plant.global_basis = WorldMath.get_alignment_basis(up, rng.randf_range(0.0, TAU))
		_plants.append(plant)
		accepted_dirs.append(direction)
		VegetationExclusions.register_zone("forage_%02d" % _plants.size(), "gameplay", direction, 3.0)

func find_nearest_resource(from_position: Vector3) -> Node3D:
	var nearest: Node3D
	var best := INF
	for plant in _plants:
		if is_instance_valid(plant) and plant.available:
			var distance := from_position.distance_to(plant.global_position)
			if distance < best:
				best = distance
				nearest = plant
	return nearest
