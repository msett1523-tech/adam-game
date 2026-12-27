extends SceneTree
## Run after: godot --headless --path . --import
const Store := preload("res://scripts/persistence/atomic_store.gd")
const Sim := preload("res://scripts/persistence/simulation_state.gd")
const Mind := preload("res://scripts/adam/adam_mind.gd")
const Eco := preload("res://scripts/ecosystem/ecosystem_manager.gd")
const PATH: String = "user://test_world"
var failures: int = 0


func _init() -> void:
	_clean()
	check(Store.save_data(PATH, {"n": 1}) == OK and Store.save_data(PATH, {"n": 2}) == OK, "two saves")
	check(Store.load_data(PATH)["data"]["n"] == 2, "loads newest")
	var f: FileAccess = FileAccess.open(PATH + ".b", FileAccess.WRITE)
	f.store_string("broken")
	f.close()
	var r: Dictionary = Store.load_data(PATH)
	check(r["ok"] and r["data"]["n"] == 1 and r["recovered"], "falls back to last valid")

	_clean()
	var eco := Eco.new()
	var id: int = eco.spawn_animal(&"deer", Vector3(0, 30000, 0))
	eco.animals[id]["pregnant"] = true
	eco.animals[id]["gestation_timer"] = 1.0
	eco._tick_bucket(id % 4, 2.0)
	check(eco.count_alive() == 2, "gestation ends in birth")
	var sim := Sim.new()
	sim.save_path = PATH
	sim.register("eco", eco)
	sim.step(5.0)
	sim.freeze()
	sim.step(100.0)
	check(is_equal_approx(sim.sim_clock, 5.0), "frozen clock does not move")
	var eco2 := Eco.new()
	var sim2 := Sim.new()
	sim2.save_path = PATH
	sim2.register("eco", eco2)
	check(sim2.load_now() and eco2.animals == eco.animals and eco2.chunk_to_animals == eco.chunk_to_animals, "ecosystem restored exactly")

	var a := Mind.new()
	a.thoughts.rng.seed = 3
	for i: int in range(20):
		a.tick(world(i + 1))
	var b := Mind.new()
	b.load_state(bytes_to_var(var_to_bytes(a.save_state())))
	var same: bool = true
	for i: int in range(20, 60):
		var x: Dictionary = a.tick(world(i + 1))
		var y: Dictionary = b.tick(world(i + 1))
		same = same and x["intent"] == y["intent"] and x["thought"] == y["thought"]
	check(same and a.needs == b.needs, "mind continues exactly")

	for n: Node in [eco, eco2, sim, sim2, a, b]:
		n.free()
	_clean()
	print("RESULT: %s" % ("PASS" if failures == 0 else "FAIL"))
	quit(0 if failures == 0 else 1)


func world(t: int) -> Dictionary:
	var wolf: Dictionary = {"id": "w", "kind": "wolf", "category": "predator", "position": Vector3(25, 0, 0), "distance": 25.0}
	return {"time": float(t), "position": Vector3.ZERO, "up": Vector3.UP, "entities": [wolf] if t % 17 == 0 else [], "events": [], "weather": {"sky": "clear", "wind": 0.2}}


func check(ok: bool, label: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + label)
	if not ok:
		failures += 1


func _clean() -> void:
	for suffix: String in [".a", ".b"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + suffix))
