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
	for i in range(plant_count):
		var tangent := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		tangent = tangent.slide(origin).normalized()
		if tangent.length_squared() < 0.01:
			tangent = origin.cross(Vector3.RIGHT).normalized()
		var angle := rng.randf_range(0.025, 0.16)
		var direction := (origin * cos(angle) + tangent * sin(angle)).normalized()
		var plant := plant_scene.instantiate() as Node3D
		add_child(plant)
		var radius: float = planet.get_surface_radius(direction) if planet.has_method("get_surface_radius") else SphericalGravity.PLANET_RADIUS
		plant.global_position = direction * (radius + 0.1)
		var forward := direction.cross(Vector3.RIGHT).normalized()
		if forward.length_squared() < 0.01:
			forward = direction.cross(Vector3.FORWARD).normalized()
		plant.global_basis = Basis.looking_at(forward, direction)
		_plants.append(plant)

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
