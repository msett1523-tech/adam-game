extends Node3D
class_name AnimalSystem
## Manages wild populations, hunting, taming, breeding, births and carcass resources.

const HABITATS := {
	"deer": [2, 3, 4],
	"boar": [2, 3],
	"rabbit": [1, 2, 3]
}

@export var adam: Node3D
@export_range(0, 48, 1) var initial_population: int = 12
@export_range(1, 96, 1) var max_population: int = 48
@export var spawn_seed: int = 8042027

var _animals: Array[AnimalAgent] = []
var _rng := RandomNumberGenerator.new()
var _spawn_counter: int = 0

func _ready() -> void:
	_rng.seed = spawn_seed
	call_deferred("_spawn_initial_population")

func _spawn_initial_population() -> void:
	if adam == null or initial_population <= 0:
		return
	var world_math := _get_world_math()
	if world_math == null:
		return
	var origin := adam.global_position.normalized()
	var reference := Vector3.UP if absf(origin.y) < 0.9 else Vector3.RIGHT
	var tangent_a := origin.cross(reference).normalized()
	var tangent_b := origin.cross(tangent_a).normalized()
	var candidate_pool: Array[Dictionary] = []
	var candidate_attempts := maxi(360, initial_population * 45)
	for _attempt in range(candidate_attempts):
		var angle := _rng.randf_range(0.025, 0.16)
		var azimuth := _rng.randf_range(0.0, TAU)
		var tangent := tangent_a * cos(azimuth) + tangent_b * sin(azimuth)
		var direction := (origin * cos(angle) + tangent * sin(angle)).normalized()
		if world_math.get_land_region(direction) < 0 or world_math.is_inside_cave_clearance(direction):
			continue
		var biome := int(world_math.get_vegetation_biome(direction))
		var habitat_available := false
		for species_key in HABITATS.keys():
			if HABITATS[species_key].has(biome):
				habitat_available = true
				break
		if habitat_available:
			candidate_pool.append({"direction": direction, "biome": biome})
	var species_order: Array[String] = ["deer", "rabbit", "boar"]
	var spawned := 0
	while spawned < initial_population and not candidate_pool.is_empty():
		var desired_species := species_order[spawned % species_order.size()]
		var chosen_index := -1
		var chosen_species := desired_species
		for i in range(candidate_pool.size()):
			var biome := int(candidate_pool[i].biome)
			if HABITATS[desired_species].has(biome) and not _is_crowded(candidate_pool[i].direction):
				chosen_index = i
				break
		if chosen_index < 0:
			for i in range(candidate_pool.size()):
				var biome := int(candidate_pool[i].biome)
				var alternatives: Array[String] = []
				for species_key in HABITATS.keys():
					if HABITATS[species_key].has(biome):
						alternatives.append(String(species_key))
				if not alternatives.is_empty() and not _is_crowded(candidate_pool[i].direction):
					chosen_index = i
					chosen_species = alternatives[spawned % alternatives.size()]
					break
		if chosen_index < 0:
			break
		var candidate: Dictionary = candidate_pool.pop_at(chosen_index)
		var sex := "male" if spawned % 2 == 0 else "female"
		if _spawn_animal(chosen_species, sex, candidate.direction, AnimalAgent.ADULT_AGE_SECONDS + _rng.randf_range(0.0, 900.0)):
			spawned += 1
	print("AnimalSystem: spawned %d of %d initial animals." % [spawned, initial_population])

func _is_crowded(direction: Vector3) -> bool:
	var world_math := _get_world_math()
	if world_math == null:
		return true
	for animal in _animals:
		if is_instance_valid(animal) and animal.is_alive():
			var distance := animal.global_position.normalized().angle_to(direction.normalized()) * float(world_math.get("PLANET_RADIUS"))
			if distance < 12.0:
				return true
	return false

func _get_world_math() -> Node:
	return get_node_or_null("/root/WorldMath")

func _sample_spawn_direction(species: String) -> Vector3:
	var world_math := _get_world_math()
	if world_math == null or adam == null:
		return Vector3.ZERO
	var origin := adam.global_position.normalized()
	var reference := Vector3.UP if absf(origin.y) < 0.9 else Vector3.RIGHT
	var tangent_a := origin.cross(reference).normalized()
	var tangent_b := origin.cross(tangent_a).normalized()
	var allowed: Array = HABITATS.get(species, [2, 3])
	for _attempt in range(180):
		var angle := _rng.randf_range(0.025, 0.16)
		var azimuth := _rng.randf_range(0.0, TAU)
		var tangent := tangent_a * cos(azimuth) + tangent_b * sin(azimuth)
		var direction := (origin * cos(angle) + tangent * sin(angle)).normalized()
		if world_math.get_land_region(direction) < 0 or world_math.is_inside_cave_clearance(direction):
			continue
		if not allowed.has(int(world_math.get_vegetation_biome(direction))):
			continue
		if world_math.get_elevation(direction) <= 0.0:
			continue
		var crowded := false
		for animal in _animals:
			if is_instance_valid(animal) and animal.is_alive() and animal.global_position.normalized().angle_to(direction) * float(world_math.get("PLANET_RADIUS")) < 12.0:
				crowded = true
				break
		if crowded:
			continue
		return direction
	return Vector3.ZERO

func _spawn_animal(species: String, sex: String, direction: Vector3, age_seconds: float) -> AnimalAgent:
	var world_math := _get_world_math()
	if world_math == null or _animals.size() >= max_population or direction.length_squared() < 0.5:
		return null
	var radius: float = float(world_math.call("get_surface_radius", direction))
	if not is_finite(radius) or radius <= 0.0:
		return null
	_spawn_counter += 1
	var animal := AnimalAgent.new()
	animal.configure("animal_%04d" % _spawn_counter, species, sex, spawn_seed + _spawn_counter * 7919, age_seconds)
	animal.owner_adam = adam
	animal.position = direction.normalized() * (radius - 0.08)
	animal.died.connect(_on_animal_died)
	animal.offspring_ready.connect(_on_offspring_ready)
	add_child(animal)
	_animals.append(animal)
	return animal

func get_animals() -> Array[AnimalAgent]:
	var valid: Array[AnimalAgent] = []
	for animal in _animals:
		if is_instance_valid(animal):
			valid.append(animal)
	return valid

func get_nearest_animal(from_position: Vector3, required_state: int = -1) -> AnimalAgent:
	var nearest: AnimalAgent
	var best_distance := INF
	for animal in _animals:
		if not is_instance_valid(animal):
			continue
		if required_state >= 0 and int(animal.life_state) != required_state:
			continue
		if animal.life_state == AnimalAgent.LifeState.DEAD:
			continue
		var distance := from_position.distance_to(animal.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = animal
	return nearest

func hunt_nearest() -> String:
	if adam == null:
		return "Adam is unavailable."
	var target := get_nearest_animal(adam.global_position, AnimalAgent.LifeState.WILD)
	if target == null:
		return "No wild animal is nearby."
	var distance := adam.global_position.distance_to(target.global_position)
	if distance > 4.0:
		adam.set_intent("Hunting", target.global_position.normalized(), true)
		return "Closing in on %s." % target.species_id
	target.take_damage(35.0, adam.global_position)
	return "%s hit: %.0f health remains." % [target.species_id, target.health] if target.is_alive() else "%s is down. Harvest the carcass." % target.species_id

func tame_nearest() -> String:
	if adam == null:
		return "Adam is unavailable."
	var inventory := adam.get_node_or_null("Inventory")
	if inventory == null:
		return "Adam has no inventory."
	if not inventory.has_item("berries", 1):
		return "Find berries before trying to tame an animal."
	var target := get_nearest_animal(adam.global_position, AnimalAgent.LifeState.WILD)
	if target == null:
		return "No wild animal is nearby."
	if adam.global_position.distance_to(target.global_position) > 4.0:
		adam.set_intent("Approaching animal", target.global_position.normalized(), false)
		return "Approaching the %s." % target.species_id
	inventory.remove_item("berries", 1)
	target.feed(22.0, "adam")
	if target.life_state == AnimalAgent.LifeState.DOMESTICATED:
		return "The %s is now domesticated." % target.species_id
	return "Taming %s: %.0f%%." % [target.species_id, target.domestication_progress]

func breed_nearest_pair() -> String:
	if adam == null:
		return "Adam is unavailable."
	var best_female: AnimalAgent
	var best_male: AnimalAgent
	var best_distance := INF
	for female in _animals:
		if not is_instance_valid(female) or female.life_state != AnimalAgent.LifeState.DOMESTICATED or female.sex != "female" or female.pregnant or not female.is_adult():
			continue
		for male in _animals:
			if not is_instance_valid(male) or male.life_state != AnimalAgent.LifeState.DOMESTICATED or male.sex != "male" or not male.is_adult():
				continue
			if female.species_id != male.species_id:
				continue
			var pair_distance := female.global_position.distance_to(male.global_position)
			if pair_distance <= 18.0 and pair_distance < best_distance:
				best_distance = pair_distance
				best_female = female
				best_male = male
	if best_female == null or best_male == null:
		return "Need two adult, domesticated animals of the same species nearby."
	if adam.global_position.distance_to(best_female.global_position) > 20.0:
		adam.set_intent("Approaching herd", best_female.global_position.normalized(), false)
		return "Approaching the herd."
	if best_female.start_pregnancy(best_male):
		return "%s is expecting offspring." % best_female.species_id
	return "This pair cannot breed right now."

func harvest_nearest_carcass() -> String:
	if adam == null:
		return "Adam is unavailable."
	var target: AnimalAgent
	var best_distance := INF
	for animal in _animals:
		if not is_instance_valid(animal) or not animal.is_harvestable():
			continue
		var distance := adam.global_position.distance_to(animal.global_position)
		if distance < best_distance:
			best_distance = distance
			target = animal
	if target == null:
		return "No unharvested carcass is nearby."
	if best_distance > 4.0:
		adam.set_intent("Approaching carcass", target.global_position.normalized(), false)
		return "Approaching the carcass."
	var resources: Dictionary = target.harvest()
	var inventory := adam.get_node_or_null("Inventory")
	if inventory:
		inventory.add_item("meat", int(resources.get("meat", 0)))
		inventory.add_item("hide", int(resources.get("hide", 0)))
		inventory.add_item("bones", int(resources.get("bones", 0)))
	var needs := adam.get_node_or_null("Needs")
	if needs:
		needs.restore_need("hunger", minf(45.0, float(resources.get("food_energy", 0.0)) * 0.35))
	return "Collected %d meat, %d hide, %d bones." % [
		int(resources.get("meat", 0)), int(resources.get("hide", 0)), int(resources.get("bones", 0))
	]

func _on_animal_died(id: String) -> void:
	print("Animal died: %s. Carcass resources remain harvestable." % id)

func _on_offspring_ready(species: String, direction: Vector3, parent_id: String) -> void:
	var world_math := _get_world_math()
	if world_math == null or _animals.size() >= max_population:
		print("Birth deferred: animal population cap reached.")
		return
	var sex := "male" if _rng.randf() < 0.5 else "female"
	var spawn_direction := direction
	var radius: float = float(world_math.call("get_surface_radius", spawn_direction))
	if world_math.get_land_region(spawn_direction) < 0 or not is_finite(radius) or radius <= 0.0:
		spawn_direction = _sample_spawn_direction(species)
	if spawn_direction.length_squared() > 0.5:
		var baby := _spawn_animal(species, sex, spawn_direction, 0.0)
		if baby:
			print("New %s born to %s." % [species, parent_id])

func get_population_summary() -> Dictionary:
	var summary := {"wild": 0, "domesticated": 0, "dead": 0, "pregnant": 0, "total": 0}
	for animal in _animals:
		if not is_instance_valid(animal):
			continue
		summary.total += 1
		match animal.life_state:
			AnimalAgent.LifeState.WILD: summary.wild += 1
			AnimalAgent.LifeState.DOMESTICATED: summary.domesticated += 1
			AnimalAgent.LifeState.DEAD: summary.dead += 1
		if animal.pregnant:
			summary.pregnant += 1
	return summary

func capture_state() -> Dictionary:
	var states: Array[Dictionary] = []
	for animal in _animals:
		if is_instance_valid(animal):
			states.append(animal.capture_state())
	return {
		"spawn_counter": _spawn_counter,
		"rng_state": _rng.state,
		"spawn_seed": spawn_seed,
		"initial_population": initial_population,
		"max_population": max_population,
		"animals": states
	}

func restore_state(state: Dictionary) -> bool:
	var raw_animals: Variant = state.get("animals", null)
	if not raw_animals is Array:
		return false
	for raw in raw_animals:
		if not raw is Dictionary or not AnimalAgent.validate_state(raw):
			return false
	for animal in _animals:
		if is_instance_valid(animal):
			animal.queue_free()
	_animals.clear()
	_spawn_counter = max(0, int(state.get("spawn_counter", 0)))
	spawn_seed = int(state.get("spawn_seed", spawn_seed))
	initial_population = clampi(int(state.get("initial_population", initial_population)), 0, 48)
	max_population = clampi(int(state.get("max_population", max_population)), 1, 96)
	_rng.state = int(state.get("rng_state", spawn_seed))
	for raw in raw_animals:
		var animal := AnimalAgent.new()
		if not animal.restore_state(raw):
			animal.free()
			return false
		animal.owner_adam = adam
		animal.died.connect(_on_animal_died)
		animal.offspring_ready.connect(_on_offspring_ready)
		add_child(animal)
		_animals.append(animal)
	return true
