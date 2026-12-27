extends SceneTree
## godot --headless --path . --script res://tests/test_adam_brain.gd

const MindScript := preload("res://scripts/adam/adam_mind.gd")

var failures: int = 0
var spoken: Array = []
var shots: Array = []
var minds: Array = []


func _init() -> void:
	_test_one_shot()
	_test_two_shot()
	_test_association()
	_test_curiosity()
	_test_voice()
	_test_tameable()
	_test_debug_snapshot()
	_test_quiet()
	_test_words()
	_test_save_load()
	for m: Node in minds:
		m.free()
	print("RESULT: %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)


func check(ok: bool, label: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + label)
	if not ok:
		failures += 1


func make() -> MindScript:
	var mind := MindScript.new()
	mind.thoughts.rng.seed = 7
	mind.thought_updated.connect(func(t: String, _m: String, _i: String, _c: float) -> void: spoken.append(t))
	mind.rule_learned.connect(_on_rule)
	minds.append(mind)
	return mind


func _on_rule(summary: String, _confidence: float, shot_count: int) -> void:
	shots.append(shot_count)
	spoken.append(summary)


func ent(kind: String, category: String, x: float) -> Dictionary:
	return {"id": kind, "kind": kind, "category": category, "position": Vector3(x, 0, 0), "distance": absf(x)}


func world(t: float, entities: Array = [], events: Array = [], sky: String = "clear", wind: float = 0.1) -> Dictionary:
	return {"time": t, "day_phase": "day", "position": Vector3.ZERO, "up": Vector3.UP, "entities": entities, "events": events, "weather": {"sky": sky, "wind": wind, "temperature": 0.6, "temp_trend": 0.0}}


func _test_one_shot() -> void:
	print("1-shot learning")
	var m := make()
	shots.clear()
	m.tick(world(1, [], [{"type": "poisoned", "subject": "red_berry", "intensity": 0.9}]))
	check(shots == [1], "poison learned from one event")
	m.needs["hunger"] = 0.9
	var cmd: Dictionary = m.tick(world(2, [ent("red_berry", "plant", 5)]))
	check(cmd["target_id"] != "red_berry", "poison berry is not targeted")


func _test_two_shot() -> void:
	print("2-shot consolidation")
	var m := make()
	shots.clear()
	var ev: Dictionary = {"type": "approach", "subject": "deer", "stance": "crouch", "success": true, "intensity": 0.3}
	m.tick(world(1, [], [ev]))
	check(shots.is_empty(), "no rule after one observation")
	m.tick(world(2, [], [ev]))
	check(shots == [2], "rule after two")
	m.needs["hunger"] = 0.7
	var cmd: Dictionary = m.tick(world(3, [ent("deer", "prey", 20)]))
	check(cmd["intent"] == "hunt_stalk" and cmd["animation_hint"] == "crouch", "stalks in a crouch")


func _test_association() -> void:
	print("associative reasoning")
	var m := make()
	var cave := ent("cave", "shelter", -30)
	m.tick(world(1, [cave], [], "dark_clouds", 0.7))
	m.tick(world(20, [], [{"type": "storm_caught", "subject": "sky", "intensity": 0.8}], "storm", 0.9))
	m.tick(world(1000))
	var cmd: Dictionary = {}
	for i: int in range(4):
		cmd = m.tick(world(1001 + i, [], [], "dark_clouds", 0.7))
	check(cmd["intent"] == "return_to_cave", "heads to cave before rain")
	check(cmd["move_direction"].x < 0.0, "moves toward remembered cave")


func _test_curiosity() -> void:
	print("curiosity")
	var m := make()
	var plant := ent("blue_reed", "plant", 8)
	var seen: Array = []
	for i: int in range(6):
		seen.append(m.tick(world(1 + i, [plant]))["intent"])
	check(seen[0] == "observe", "watches first")
	check(seen.has("test_hypothesis"), "then tests carefully")
	var cmd: Dictionary = m.tick(world(10, [plant, ent("wolf", "predator", -9)]))
	check(cmd["intent"] == "flee", "aborts when a wolf appears")


func _test_voice() -> void:
	print("sky voice")
	var m := make()
	var before: float = m.traits["trust_in_voice"]
	m.tick(world(1))
	m.receive_sky_voice("Beware, a storm comes", "warning")
	m.tick(world(5, [], [{"type": "storm_caught", "subject": "sky", "intensity": 0.8}], "storm", 0.9))
	var after_true: float = m.traits["trust_in_voice"]
	check(after_true > before, "true warning raises trust")
	m.receive_sky_voice("Beware of danger", "warning")
	m.tick(world(200))
	check(m.traits["trust_in_voice"] < after_true, "false warning lowers trust")
	m.receive_sky_voice("Go and drink water", "command")
	var cmd: Dictionary = m.tick(world(201, [ent("wolf", "predator", 5)]))
	check(cmd["intent"] == "flee", "does not obey blindly")


func _test_tameable() -> void:
	print("tameable animal")
	var m := make()
	var dog := ent("husky", "unknown", 6)
	dog["tameable"] = true
	m.tick(world(1, [], [{"type": "tested", "subject": "husky", "valence": 1.0, "intensity": 0.3}]))
	var ctx := world(2, [dog])
	ctx["inventory"] = {"food": 1}
	check(m.tick(ctx)["intent"] == "tame_attempt", "offers food to a known, tameable animal")


func _test_debug_snapshot() -> void:
	print("debug snapshot")
	var m := make()
	m.tick(world(1, [ent("wolf", "predator", 5)]))
	var snap: Dictionary = m.get_debug_snapshot()
	check(snap["intent"] == "flee" and snap["threat"] == "wolf", "shows intent and threat")
	check(snap["top_scores"][0]["intent"] == "flee", "shows why")
	snap["needs"]["hunger"] = 1.0
	check(m.needs["hunger"] < 1.0, "editing the copy changes nothing")


func _test_quiet() -> void:
	print("no repeated chatter")
	var m := make()
	var count_before: int = spoken.size()
	for i: int in range(30):
		m.tick(world(1 + i))
	check(spoken.size() - count_before <= 2, "unchanged scene stays quiet")


func _test_words() -> void:
	print("forbidden words")
	var m := make()
	check(not m.thoughts.is_clean("I am an AI in a game"), "filter catches banned words")
	check(m.thoughts.is_clean("The rain made the grass happen to shine"), "filter spares normal words")
	var all_clean: bool = true
	for key: String in m.thoughts.templates:
		for line: String in m.thoughts.templates[key]:
			all_clean = all_clean and m.thoughts.is_clean(line)
	for line: String in spoken:
		all_clean = all_clean and m.thoughts.is_clean(line)
	check(all_clean and not spoken.is_empty(), "templates and spoken thoughts are clean")


func _test_save_load() -> void:
	print("save / load")
	var a := make()
	a.tick(world(1, [ent("cave", "shelter", 12)], [{"type": "attacked", "subject": "wolf", "intensity": 0.9}]))
	var data: Dictionary = JSON.parse_string(JSON.stringify(a.save_state()))
	var b := make()
	b.load_state(data)
	check(b.memory.rules.has("see:wolf>harm:wolf"), "rule survives")
	check(is_equal_approx(b.memory.rules["see:wolf>harm:wolf"]["confidence"], a.memory.rules["see:wolf>harm:wolf"]["confidence"]), "confidence survives")
	check(not b.memory.recall_place("shelter", Vector3.ZERO).is_empty(), "cave survives")
	check(b.memory.episodes.size() == 1, "episode survives")
