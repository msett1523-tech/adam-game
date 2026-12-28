extends SceneTree
## Phase C validation: inventory, hunting, carcass resources, taming, breeding and state capture.

var _failures: int = 0
var _finished: bool = false

func _init() -> void:
	call_deferred("_watchdog")
	call_deferred("_run")

func _watchdog() -> void:
	await create_timer(120.0).timeout
	if not _finished:
		push_error("Phase C animal test watchdog timed out; inspect the last PHASE C progress marker.")
		quit(1)

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: %s" % label)
	else:
		_failures += 1
		push_error("FAIL: %s" % label)

func _find_vegetated_land(world_math: Node) -> Vector3:
	const samples := 12000
	var golden_angle := PI * (3.0 - sqrt(5.0))
	for i in range(samples):
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(samples)
		var ring := sqrt(maxf(0.0, 1.0 - y * y))
		var phi := golden_angle * float(i)
		var direction := Vector3(cos(phi) * ring, y, sin(phi) * ring).normalized()
		if int(world_math.call("get_land_region", direction)) == 0 and bool(world_math.call("is_vegetation_suitable", direction)):
			return direction
	return Vector3.ZERO

func _offset(center: Vector3, tangent: Vector3, distance_m: float, radius: float) -> Vector3:
	var angle := distance_m / radius
	return (center.normalized() * cos(angle) + tangent.normalized() * sin(angle)).normalized()

func _run() -> void:
	var world_math := root.get_node_or_null("WorldMath")
	_check(world_math != null and bool(world_math.call("is_calibrated")), "WorldMath is calibrated")
	if world_math == null:
		quit(1)
		return

	# Inventory arithmetic and checkpoint-safe serialization.
	var inventory: Node = load("res://scripts/adam_inventory.gd").new()
	root.add_child(inventory)
	_check(bool(inventory.call("add_item", "berries", 3)), "Inventory accepts forage resources")
	_check(bool(inventory.call("has_item", "berries", 3)), "Inventory checks resource quantities")
	_check(bool(inventory.call("remove_item", "berries", 1)) and int(inventory.call("get_item_count", "berries")) == 2, "Inventory consumes resources exactly")
	var inventory_state: Dictionary = inventory.call("capture_state")
	var inventory_copy: Node = load("res://scripts/adam_inventory.gd").new()
	root.add_child(inventory_copy)
	_check(bool(inventory_copy.call("restore_state", inventory_state)) and int(inventory_copy.call("get_item_count", "berries")) == 2, "Inventory state restores exactly")

	print("PHASE C: inventory validation complete.")
	var direction := _find_vegetated_land(world_math)
	_check(direction.length_squared() > 0.99, "Test habitat is valid dry land")
	if direction.length_squared() < 0.5:
		quit(1)
		return
	print("PHASE C: suitable land sample found.")
	var radius := float(world_math.get("PLANET_RADIUS"))
	var reference := Vector3.UP if absf(direction.y) < 0.9 else Vector3.RIGHT
	var tangent := direction.cross(reference).normalized()

	# Lightweight owner node keeps this lifecycle test independent of Adam physics.
	var adam := Node3D.new()
	adam.name = "AdamTestOwner"
	adam.position = direction * (float(world_math.call("get_surface_radius", direction)) - 0.08)
	var adam_inventory: Node = load("res://scripts/adam_inventory.gd").new()
	adam_inventory.name = "Inventory"
	adam.add_child(adam_inventory)
	root.add_child(adam)
	print("PHASE C: lightweight owner and inventory added.")
	var system := AnimalSystem.new()
	system.adam = adam
	system.initial_population = 6
	system.max_population = 24
	system.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(system)
	print("PHASE C: AnimalSystem added.")
	system.call("_spawn_initial_population")
	var initial_population: Dictionary = system.call("get_population_summary")
	_check(int(initial_population.get("total", 0)) >= 4, "AnimalSystem creates a viable population using batched habitat sampling")
	system.initial_population = 0
	var sampled_animal_habitat: Vector3 = system.call("_sample_spawn_direction", "deer")
	_check(sampled_animal_habitat.length_squared() > 0.5, "AnimalSystem finds valid species-specific habitat for spawning")
	print("PHASE C: inventory and habitat checks complete.")

	# Hunting must kill a wild animal; a dead animal must yield usable resources once.
	var deer: AnimalAgent = system.call("_spawn_animal", "deer", "male", direction, AnimalAgent.ADULT_AGE_SECONDS + 400.0)
	_check(deer != null and deer.is_alive(), "Wild deer spawns alive on land")
	var deer_surface_radius := float(world_math.call("get_surface_radius", deer.global_position.normalized()))
	_check(absf(deer.global_position.length() - (deer_surface_radius - 0.08)) <= 0.05, "Animal spawn is grounded to the WorldMath surface radius")
	print("PHASE C: deer spawned.")
	if deer == null:
		quit(1)
		return
	_check(not String(system.call("hunt_nearest")).is_empty() and deer.health < 80.0, "Hunt interaction damages the nearest wild animal")
	system.call("hunt_nearest")
	system.call("hunt_nearest")
	_check(not deer.is_alive(), "Animal dies when health reaches zero")
	print("PHASE C: hunting checks complete.")
	var carcass: Dictionary = deer.harvest()
	_check(int(carcass.get("meat", 0)) > 0 and int(carcass.get("hide", 0)) > 0 and int(carcass.get("bones", 0)) > 0, "Carcass yields meat, hide and bones")
	_check(deer.harvest().is_empty(), "Carcass cannot be harvested twice")
	print("PHASE C: carcass resources harvested.")

	# The actual interaction path consumes berries and domesticate a wild animal.
	adam_inventory.call("add_item", "berries", 3)
	var rabbit_direction := _offset(direction, tangent, 2.0, radius)
	var rabbit: AnimalAgent = system.call("_spawn_animal", "rabbit", "female", rabbit_direction, AnimalAgent.ADULT_AGE_SECONDS + 100.0)
	_check(rabbit != null, "Wild rabbit spawns")
	print("PHASE C: rabbit spawned.")
	for _i in range(3):
		system.call("tame_nearest")
	_check(rabbit.life_state == AnimalAgent.LifeState.DOMESTICATED and rabbit.owner_id == "adam", "Three feed interactions domesticate the rabbit")
	_check(int(adam_inventory.call("get_item_count", "berries")) == 0, "Taming consumes stored berries")
	var rabbit_follow_direction := _offset(direction, tangent, 30.0, radius)
	rabbit.position = rabbit_follow_direction * (float(world_math.call("get_surface_radius", rabbit_follow_direction)) - 0.08)
	rabbit._choose_behavior()
	var rabbit_up := rabbit.global_position.normalized()
	var toward_adam := (adam.global_position - rabbit.global_position).slide(rabbit_up).normalized()
	_check(rabbit._target_direction.slide(rabbit_up).normalized().dot(toward_adam) > 0.9, "Domesticated animal follows Adam when separated")
	var boar_direction := _offset(direction, tangent, 20.0, radius)
	var wild_boar: AnimalAgent = system.call("_spawn_animal", "boar", "male", boar_direction, AnimalAgent.ADULT_AGE_SECONDS)
	wild_boar._choose_behavior()
	var boar_up := wild_boar.global_position.normalized()
	var away_from_adam := (wild_boar.global_position - adam.global_position).slide(boar_up).normalized()
	_check(wild_boar._target_direction.slide(boar_up).normalized().dot(away_from_adam) > 0.9, "Wild animal flees when Adam approaches")
	print("PHASE C: taming and animal behavior checks complete.")

	# Breeding requires an adult domesticated pair of the same species.
	var female_direction := _offset(direction, tangent, 4.0, radius)
	var male_direction := _offset(direction, tangent, 8.0, radius)
	var female: AnimalAgent = system.call("_spawn_animal", "deer", "female", female_direction, AnimalAgent.ADULT_AGE_SECONDS + 500.0)
	var male: AnimalAgent = system.call("_spawn_animal", "deer", "male", male_direction, AnimalAgent.ADULT_AGE_SECONDS + 500.0)
	for _i in range(3):
		female.feed()
		male.feed()
	var breeding_message := String(system.call("breed_nearest_pair"))
	_check(female.pregnant and breeding_message.contains("expecting"), "Domesticated compatible pair can breed")
	print("PHASE C: breeding started.")
	var summary_before: Dictionary = system.call("get_population_summary")
	var before_birth := int(summary_before.get("total", 0))
	female._process(AnimalAgent.GESTATION_SECONDS + 1.0)
	var summary_after: Dictionary = system.call("get_population_summary")
	var after_birth := int(summary_after.get("total", 0))
	_check(not female.pregnant and after_birth == before_birth + 1, "Gestation produces a new offspring")
	var animals_after_birth: Array = system.call("get_animals")
	var baby: AnimalAgent = animals_after_birth[animals_after_birth.size() - 1]
	_check(not baby.is_adult() and baby.get_growth_factor() < 1.0, "Newborn animal starts as a visibly smaller juvenile")
	baby.age_seconds = AnimalAgent.ADULT_AGE_SECONDS - 1.0
	baby._process(2.0)
	_check(baby.is_adult() and is_equal_approx(baby.get_growth_factor(), 1.0), "Juvenile grows into adult size over simulation time")
	print("PHASE C: juvenile growth complete.")
	var grazer_direction := direction
	var grazer: AnimalAgent = system.call("_spawn_animal", "deer", "male", grazer_direction, AnimalAgent.ADULT_AGE_SECONDS)
	grazer.hunger = 50.0
	grazer.energy = 40.0
	grazer._process(0.1)
	_check(grazer.hunger > 50.0 and grazer.energy > 40.0, "Wild animals graze to replenish hunger and energy")

	# Animal and inventory states are serializable for the later world checkpoint phase.
	var animal_state: Dictionary = system.call("capture_state")
	var summary_before_restore: Dictionary = system.call("get_population_summary")
	var population_before_restore := int(summary_before_restore.get("total", 0))
	_check(animal_state.has("animals") and animal_state.animals.size() == population_before_restore, "AnimalSystem captures every animal state")
	var invalid_state := animal_state.duplicate(true)
	var invalid_animal: Dictionary = invalid_state.animals[0]
	invalid_animal["health"] = NAN
	invalid_state.animals[0] = invalid_animal
	_check(not bool(system.call("restore_state", invalid_state)), "AnimalSystem rejects non-finite checkpoint values")
	var summary_after_rejected_restore: Dictionary = system.call("get_population_summary")
	_check(int(summary_after_rejected_restore.get("total", 0)) == population_before_restore, "Rejected checkpoint leaves live animal population untouched")
	_check(bool(system.call("restore_state", animal_state)), "AnimalSystem restores saved animal population")
	var summary_after_restore: Dictionary = system.call("get_population_summary")
	_check(int(summary_after_restore.get("total", 0)) == population_before_restore, "Animal population count survives restore")
	print("PHASE C: animal checkpoint restore complete.")
	_check(bool(inventory.call("restore_state", inventory_state)), "Inventory can be restored after animal operations")

	_finished = true
	system.free()
	adam.free()
	inventory.free()
	inventory_copy.free()
	if _failures > 0:
		push_error("Phase C animal tests FAILED (%d failures)." % _failures)
		quit(1)
	else:
		print("ALL PHASE C ANIMAL CHECKS PASSED.")
		quit(0)
