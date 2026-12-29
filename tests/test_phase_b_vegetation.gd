extends SceneTree
## Phase B vegetation foundation tests: terrain biomes and geodesic exclusion registry.

var _failures: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: %s" % label)
	else:
		_failures += 1
		push_error("FAIL: %s" % label)

func _offset(center: Vector3, tangent: Vector3, distance_m: float, radius: float) -> Vector3:
	var angle := distance_m / radius
	return (center.normalized() * cos(angle) + tangent.normalized() * sin(angle)).normalized()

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

func _run() -> void:
	var world_math := root.get_node_or_null("WorldMath")
	var exclusions := root.get_node_or_null("VegetationExclusions")
	_check(world_math != null and bool(world_math.call("is_calibrated")), "WorldMath is calibrated")
	_check(exclusions != null, "VegetationExclusions autoload is present")
	if world_math == null or exclusions == null:
		quit(1)
		return

	var center := _find_vegetated_land(world_math)
	var radius := float(world_math.get("PLANET_RADIUS"))
	var biome := int(world_math.call("get_vegetation_biome", center))
	var moisture := float(world_math.call("get_moisture", center))
	_check(center.length_squared() > 0.99 and biome >= 1 and biome <= 5, "Main continent has a valid vegetation biome sample")
	_check(moisture >= 0.0 and moisture <= 1.0, "Terrain moisture remains normalized")
	_check(bool(world_math.call("is_vegetation_suitable", center)), "Sampled main-continent candidate is vegetation-suitable")

	var ocean := Vector3(0.0, -0.35, -0.94).normalized()
	_check(int(world_math.call("get_vegetation_biome", ocean)) == 0, "Ocean is classified as non-vegetated")
	_check(not bool(world_math.call("is_vegetation_suitable", ocean)), "Ocean cannot receive vegetation")

	var cave: Vector3 = (world_math.get("CAVE_SURFACE_DIR") as Vector3).normalized()
	_check(bool(exclusions.call("is_excluded", cave)), "Cave clearance is automatically excluded")

	var reference := Vector3.UP if absf(center.y) < 0.9 else Vector3.RIGHT
	var tangent := center.cross(reference).normalized()
	var inside := _offset(center, tangent, 39.0, radius)
	var outside := _offset(center, tangent, 41.0, radius)
	_check(bool(exclusions.call("register_zone", "phase_b_test_road", "road", center, 40.0)), "Road exclusion zone registers")
	_check(bool(exclusions.call("is_excluded", center)), "Road center is excluded")
	_check(bool(exclusions.call("is_excluded", inside)), "Road buffer uses geodesic distance")
	_check(not bool(exclusions.call("is_excluded", outside)), "Vegetation is allowed outside road buffer")
	_check(bool(exclusions.call("unregister_zone", "phase_b_test_road")), "Exclusion zone unregisters")
	_check(not bool(exclusions.call("is_excluded", center)), "Removing zone restores eligible land")
	_check(bool(exclusions.call("register_zone", "phase_b_test_trail", "trail", center, 25.0)), "Trail exclusion zone registers")
	exclusions.call("clear_category", "trail")
	_check(not bool(exclusions.call("has_zone", "phase_b_test_trail")), "Category cleanup removes registered zones")
	_check(not bool(exclusions.call("register_zone", "phase_b_invalid", "road", Vector3.ZERO, -1.0)), "Invalid exclusion zone is rejected")
	_check(bool(exclusions.call("is_excluded", Vector3.ZERO)), "Invalid candidate direction fails closed")

	# Exercise the actual clustered sampler with a small deterministic batch.
	var vegetation_script: Script = load("res://scripts/natural_vegetation.gd")
	var vegetation: Node3D = vegetation_script.new()
	vegetation.set("_last_quality", 1)
	root.add_child(vegetation)
	await process_frame
	_check(int(vegetation.call("get_quality_target_total", 2)) == 3080, "HIGH quality one-acre target is exactly 3,080 vegetation instances")
	var zone_callback := Callable(vegetation, "_on_exclusion_zones_changed")
	_check(exclusions.is_connected("zones_changed", zone_callback), "Vegetation rebuilds when new exclusion zones are registered")
	var tint_rng := RandomNumberGenerator.new()
	tint_rng.seed = 90210
	var beach_tint: Color = vegetation.call("_biome_instance_tint", "grass", 1, tint_rng)
	var grassland_tint: Color = vegetation.call("_biome_instance_tint", "grass", 2, tint_rng)
	_check(not beach_tint.is_equal_approx(grassland_tint), "Beach and grassland vegetation receive different color palettes")

	var empty_reserved: Array[Dictionary] = []
	var rng_a := RandomNumberGenerator.new()
	rng_a.seed = 482901
	var points_a: Array = await vegetation.call(
		"_sample_clustered_points", 120, 0.8, 28.0, 32, 76,
		"grass", rng_a, empty_reserved, 0.0, 0.0, 0
	)
	_check(points_a.size() == 120, "Clustered vegetation sampler reaches requested validation count")
	var all_valid := true
	for entry in points_a:
		var point_direction: Vector3 = entry.direction
		if not bool(world_math.call("is_vegetation_suitable", point_direction)):
			all_valid = false
			break
		if bool(exclusions.call("is_excluded", point_direction)):
			all_valid = false
			break
	_check(all_valid, "Generated grass candidates obey terrain and exclusion rules")

	var nearby_pair := false
	for i in range(points_a.size()):
		for j in range(i + 1, points_a.size()):
			var a: Vector3 = points_a[i].direction
			var b: Vector3 = points_a[j].direction
			if a.angle_to(b) * radius < 65.0:
				nearby_pair = true
				break
		if nearby_pair:
			break
	_check(nearby_pair, "Generated vegetation forms spatial clusters rather than uniform scatter")

	var rng_b := RandomNumberGenerator.new()
	rng_b.seed = 482901
	var points_b: Array = await vegetation.call(
		"_sample_clustered_points", 120, 0.8, 28.0, 32, 76,
		"grass", rng_b, empty_reserved, 0.0, 0.0, 0
	)
	var deterministic := points_a.size() == points_b.size()
	if deterministic:
		for i in range(points_a.size()):
			if not points_a[i].direction.is_equal_approx(points_b[i].direction):
				deterministic = false
				break
	_check(deterministic, "Clustered vegetation generation is deterministic for a fixed seed")
	# Full high-quality build proves the one-acre target is actually reachable, not just configured.
	await vegetation.call("_rebuild_for_quality", 2)
	var generated_total := int(vegetation.get("tree_instance_count")) + int(vegetation.get("bush_instance_count")) + int(vegetation.get("grass_instance_count"))
	_check(bool(vegetation.get("generation_complete")) and generated_total == 3080, "HIGH quality one-acre generation completes exactly 3,080 vegetation instances")
	var grass_multimesh := vegetation.get("_grass_instance") as MultiMeshInstance3D
	_check(grass_multimesh != null and grass_multimesh.multimesh != null and grass_multimesh.multimesh.use_colors, "Biome-specific instance colors are enabled in the rendered MultiMesh")
	var tree_mesh: Mesh = vegetation.get("_forest_mesh")
	_check(tree_mesh != null and tree_mesh.get_surface_count() == 10, "Broadleaf tree mesh has a trunk and nine overlapping crown lobes")

	vegetation.queue_free()
	await process_frame

	if _failures > 0:
		push_error("Phase B foundation tests FAILED (%d failures)." % _failures)
		quit(1)
	else:
		print("ALL PHASE B FOUNDATION CHECKS PASSED.")
		quit(0)
