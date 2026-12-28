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

func _find_lowland(world_math: Node) -> Vector3:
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

	var center := _find_lowland(world_math)
	var radius := float(world_math.get("PLANET_RADIUS"))
	var biome := int(world_math.call("get_vegetation_biome", center))
	var moisture := float(world_math.call("get_moisture", center))
	_check(center.length_squared() > 0.99 and biome in [2, 3, 4, 5], "Main continent has a valid vegetated lowland or foothill sample")
	_check(moisture >= 0.0 and moisture <= 1.0, "Terrain moisture remains normalized")
	_check(bool(world_math.call("is_vegetation_suitable", center)), "Main continent center is vegetation-suitable")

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

	if _failures > 0:
		push_error("Phase B foundation tests FAILED (%d failures)." % _failures)
		quit(1)
	else:
		print("ALL PHASE B FOUNDATION CHECKS PASSED.")
		quit(0)
