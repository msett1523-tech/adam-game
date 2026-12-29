extends SceneTree
## Validation for ADAM's bounded 30-acre island.

var failures := 0

func _init() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _run() -> void:
	var wm: Node = root.get_node_or_null("WorldMath")
	_check(wm != null, "WorldMath autoload exists")
	if wm == null:
		quit(1)
		return
	_check(bool(wm.call("is_calibrated")), "Island world calibrated")
	_check(absf(float(wm.get("PLANET_RADIUS")) - 1000.0) < 0.01, "Local island coordinate scale is active")
	var acres := float(wm.call("get_island_area_m2")) / 4046.8564224
	_check(absf(acres - 30.0) < 0.1, "Playable land target is 30 acres")
	var center: Vector3 = (wm.get("MAIN_CENTER") as Vector3).normalized()
	_check(int(wm.call("get_land_region", center)) == 0, "One main island exists at the spawn region")
	_check(int(wm.call("get_land_region", -center)) == -1, "No opposite-side second island exists")
	_check(float(wm.call("get_elevation", -center)) == 0.0, "Ocean foundation remains solid at sea radius")
	var mountain_dir: Vector3 = wm.call("direction_at_local", 150.0, 0.0)
	var mountain_height := float(wm.call("get_elevation", mountain_dir))
	_check(mountain_height > 130.0, "High mountain is placed near the outer edge")
	_check(int(wm.call("get_land_region", mountain_dir)) == 0, "Mountain remains inside the island boundary")
	var center_height := float(wm.call("get_elevation", center))
	_check(mountain_height > center_height + 100.0, "Mountain is not in the island centre")
	var stream_checks := 0
	for i in range(3):
		var a := 2.45 + float(i) * 0.85
		var start := Vector2(150.0, 0.0) + Vector2(cos(a), sin(a)) * 18.0
		var finish := Vector2(cos(a + 1.1), sin(a + 1.1)) * 188.0
		var p := start.lerp(finish, 0.65)
		var d: Vector3 = wm.call("direction_at_local", p.x, p.y)
		if int(wm.call("get_land_region", d)) == 0 and float(wm.call("get_elevation", d)) < 25.0:
			stream_checks += 1
	_check(stream_checks == 3, "Three stream valleys run from mountain-side toward coast")
	var sampled_land := 0
	var samples := 0
	for z in range(-210, 211, 5):
		for x in range(-210, 211, 5):
			samples += 1
			var d: Vector3 = wm.call("direction_at_local", float(x), float(z))
			if int(wm.call("get_land_region", d)) == 0:
				sampled_land += 1
	var sampled_area := float(sampled_land) * 25.0
	_check(absf(sampled_area - 121405.0) / 121405.0 < 0.12, "Sampled island footprint is approximately 30 acres")
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	_check(main_scene != null, "Main scene resource loads")
	_check(load("res://scripts/planet_terrain.gd") != null, "Island terrain generator script loads")
	_check(load("res://scripts/island_features.gd") != null, "Three-stream and trail generator script loads")
	var vegetation_script: Script = load("res://scripts/natural_vegetation.gd")
	_check(vegetation_script != null, "Dense island vegetation generator script loads")
	# Run the actual island planter and wait for its complete medium-quality population.
	var vegetation: Node3D = vegetation_script.new()
	root.add_child(vegetation)
	var waited_frames := 0
	while not bool(vegetation.get("generation_complete")) and waited_frames < 3600:
		await process_frame
		waited_frames += 1
	var tree_count := int(vegetation.get("tree_instance_count"))
	var bush_count := int(vegetation.get("bush_instance_count"))
	var grass_count := int(vegetation.get("grass_instance_count"))
	_check(bool(vegetation.get("generation_complete")), "Island vegetation generation completes")
	_check(tree_count >= 1100 and bush_count >= 2500 and grass_count >= 16000, "Full medium vegetation population is present (%d trees, %d bushes, %d grass clumps)" % [tree_count, bush_count, grass_count])
	# Leave generated MultiMeshes alive until SceneTree shutdown; freeing them in the
	# dummy renderer can produce false null-mesh teardown errors.

	if failures > 0:
		push_error("ISLAND VALIDATION FAILED: %d" % failures)
		quit(1)
	else:
		print("ALL 30-ACRE ISLAND CHECKS PASSED.")
		quit(0)
