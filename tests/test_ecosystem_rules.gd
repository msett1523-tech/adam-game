extends SceneTree

func _init() -> void:
	var eco := EcosystemManager.new()
	var pos := Vector3(0, 0, 30010)
	var deer := eco.spawn_animal(&"deer", pos, &"female")
	if deer <= 0:
		push_error("FAIL: spawn deer failed")
		quit(1)
		return
	var h1 := eco.hunt_animal(deer, 1.5, pos)
	if not bool(h1["ok"]) or not bool(h1["delta"]["killed"]):
		push_error("FAIL: hunt kill failed")
		quit(1)
		return
	var hv1 := eco.harvest_animal(deer, pos)
	if not bool(hv1["ok"]):
		push_error("FAIL: first harvest failed")
		quit(1)
		return
	var hv2 := eco.harvest_animal(deer, pos)
	if bool(hv2["ok"]):
		push_error("FAIL: duplicate harvest should fail")
		quit(1)
		return
	print("PASS: test_ecosystem_rules (carcass lifecycle + anti-duplicate harvest)")
	quit(0)
