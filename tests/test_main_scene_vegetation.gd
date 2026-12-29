extends SceneTree
## Boots the real main scene, waits for its default MEDIUM vegetation build,
## verifies live gameplay exclusions, then tears the scene down cleanly.

var _failures: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: %s" % label)
	else:
		_failures += 1
		push_error("FAIL: %s" % label)

func _run() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "Main scene resource loads")
	if packed == null:
		quit(1)
		return

	var main: Node = packed.instantiate()
	var animal_system_for_test: Node3D = main.get_node_or_null("AnimalSystem")
	if animal_system_for_test:
		animal_system_for_test.visible = false
		animal_system_for_test.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(main)
	current_scene = main

	var vegetation: Node = main.get_node_or_null("NaturalVegetation")
	_check(vegetation != null, "NaturalVegetation is part of the actual main scene")
	if vegetation == null:
		main.queue_free()
		await process_frame
		quit(1)
		return

	var frames := 0
	while frames < 1200 and not bool(vegetation.get("generation_complete")):
		await process_frame
		frames += 1

	_check(bool(vegetation.get("generation_complete")), "Default MEDIUM vegetation build completes within 1,200 frames")
	var total := int(vegetation.get("tree_instance_count")) + int(vegetation.get("bush_instance_count")) + int(vegetation.get("grass_instance_count"))
	_check(total == 1988, "Actual main scene creates exactly 1,988 MEDIUM one-acre vegetation instances")
	_check(int(vegetation.get("tree_instance_count")) > 0, "Actual main scene includes trees")
	_check(int(vegetation.get("bush_instance_count")) > 0, "Actual main scene includes bushes")
	_check(int(vegetation.get("grass_instance_count")) > 0, "Actual main scene includes grass")
	var exclusions := root.get_node_or_null("VegetationExclusions")
	_check(exclusions != null and int(exclusions.call("get_zone_count")) >= 10, "Landmarks and gameplay objects register vegetation exclusions")
	var animal_system: Node = main.get_node_or_null("AnimalSystem")
	var animal_summary: Dictionary = animal_system.call("get_population_summary") if animal_system else {}
	print("Main scene initial animal population: %d" % int(animal_summary.get("total", 0)))
	_check(animal_system != null and int(animal_summary.get("total", 0)) >= 8, "Actual main scene spawns a viable wild animal population")
	print("Main scene animal population batch validated.")

	main.queue_free()
	current_scene = null
	await process_frame

	if _failures > 0:
		push_error("Main scene vegetation validation FAILED (%d failures)." % _failures)
		quit(1)
	else:
		print("ALL MAIN SCENE VEGETATION CHECKS PASSED.")
		quit(0)
