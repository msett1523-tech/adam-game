class_name AdamMind
extends Node
## Call tick(world_context) once per second. See INTERFACE_CONTRACT.md.

signal thought_updated(thought_text: String, mood: String, intent: String, confidence: float)
signal rule_learned(rule_summary: String, confidence: float, shot_count: int)
signal action_decided(command: Dictionary)

const MemoryScript := preload("res://scripts/adam/adam_memory.gd")
const ReasonerScript := preload("res://scripts/adam/adam_reasoner.gd")
const PlannerScript := preload("res://scripts/adam/adam_utility_planner.gd")
const ThoughtScript := preload("res://scripts/adam/adam_thought_engine.gd")
const PERSONALITY_PATH: String = "res://data/adam_personality.json"
const ADVICE_WINDOW: float = 90.0
const REPEAT_COOLDOWN: float = 120.0  # same thought not again within this
const MIN_GAP: float = 6.0  # between ordinary thoughts
const REPLY_GAP: float = 20.0  # between answers to voice or cue
const VOICE_WORDS: Dictionary = {
	"flee": ["run", "flee", "away"], "return_to_cave": ["cave", "shelter", "home"], "seek_water": ["water", "drink"],
	"forage": ["eat", "food", "gather"], "sleep": ["sleep", "rest"], "warm_up": ["warm"], "feed_animal": ["feed"],
	"observe": ["look", "watch"], "explore": ["explore", "seek", "walk"]}
const DANGER_WORDS: Array = ["beware", "danger", "storm", "wolf", "wolves", "careful"]

var memory := MemoryScript.new()
var reasoner := ReasonerScript.new()
var planner := PlannerScript.new()
var thoughts := ThoughtScript.new()
var needs: Dictionary = {}
var traits: Dictionary = {}
var need_rates: Dictionary = {}
var hypotheses: Dictionary = {}  # kind -> {looks, tested, result}
var known_kinds: Dictionary = {}
var clock: float = 0.0
var last_command: Dictionary = {}
var last_prediction: Dictionary = {}
var _advice: Array = []  # {intent, warning, strength, expires}
var _expected_storm: Dictionary = {}  # {rule, deadline}
var _said_key: String = ""
var _said_at: float = -1000.0
var _spoken: Dictionary = {}  # key -> time last said
var _replied_at: float = -1000.0


func _init() -> void:
	_load_personality()
	thoughts.enriched.connect(_on_enriched)


func tick(context: Dictionary) -> Dictionary:
	var now: float = float(context.get("time", clock + 1.0))
	var dt: float = clampf(now - clock, 0.0, 5.0)
	clock = now
	var cues: Array = reasoner.extract_cues(context, now)
	var learned: bool = false
	for event: Dictionary in context.get("events", []):
		learned = _process_event(event, context, now) or learned
	_observe_world(context, now)
	var prediction: Dictionary = reasoner.evaluate(context, cues, memory, known_kinds)
	last_prediction = prediction
	_update_needs(context, prediction, dt)
	_check_expectations(prediction, str(context.get("weather", {}).get("sky", "clear")), now)

	var choice: Dictionary = planner.plan({"needs": needs, "traits": traits, "prediction": prediction, "context": context, "memory": memory, "hypotheses": hypotheses, "advice": _advice_bonus(now)})
	var intent: String = choice["intent"]
	var target: Dictionary = choice["target"]
	_advance_hypothesis(intent, target)

	var mood: String = _mood(prediction)
	var confidence: float = clampf(float(choice["score"]), 0.0, 1.0)
	var thought: String = _compose_thought(intent, target, prediction, learned, choice["emergency"])
	if not thought.is_empty():
		thought_updated.emit(thought, mood, intent, confidence)
		thoughts.request_enrichment({"draft": thought, "mood": mood, "intent": intent})

	last_command = _command(intent, target, context, confidence, mood, thought, choice["emergency"])
	action_decided.emit(last_command)
	if int(now) % 30 == 0:
		memory.decay(now)
	return last_command


func receive_sky_voice(text: String, tone: String) -> void:
	_add_advice(text, 1.0 if tone in ["warning", "urgent", "command"] else 0.7)
	var key: String = "voice_trust" if float(traits["trust_in_voice"]) >= 0.5 else "voice_doubt"
	_reply(key, float(traits["trust_in_voice"]))


func push_subconscious_cue(cue: String, intensity: float) -> void:
	_add_advice(cue, 0.5 * clampf(intensity, 0.0, 1.0))
	if intensity >= 0.4:
		_reply("inner", clampf(intensity, 0.0, 1.0))


## Read-only copy of what is going on inside, for a debug panel.
func get_debug_snapshot(max_rules: int = 8) -> Dictionary:
	var scores: Array = []
	for intent: String in planner.last_scores:
		scores.append({"intent": intent, "score": planner.last_scores[intent]})
	scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])
	var rules: Array = memory.rules.values().duplicate(true)
	rules.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["confidence"] > b["confidence"])
	return {
		"clock": clock,
		"intent": planner.current,
		"mood": last_command.get("mood", ""),
		"top_scores": scores.slice(0, 3),
		"needs": needs.duplicate(),
		"trust_in_voice": traits.get("trust_in_voice", 0.0),
		"danger": last_prediction.get("danger", 0.0),
		"threat": last_prediction.get("threat", {}).get("kind", ""),
		"storm": last_prediction.get("storm", 0.0),
		"rules": rules.slice(0, max_rules),
		"rule_count": memory.rules.size(),
		"pending_count": memory.pending.size(),
		"place_count": memory.places.size(),
		"recent_events": memory.working.slice(-5).duplicate(true)}


func set_slow_brain(brain: Object) -> void:
	thoughts.slow_brain = brain


func save_state() -> Dictionary:
	var runtime: Dictionary = {
		"intent": planner.current, "held": planner.held, "scores": planner.last_scores.duplicate(),
		"advice": _advice.duplicate(true), "storm": _expected_storm.duplicate(),
		"said_key": _said_key, "said_at": _said_at, "spoken": _spoken.duplicate(), "replied_at": _replied_at,
		"mood": last_command.get("mood", ""), "wind": reasoner._last_wind,
		"rng": str(thoughts.rng.state), "lines": thoughts._last.duplicate(),
		"danger": last_prediction.get("danger", 0.0), "storm_level": last_prediction.get("storm", 0.0),
		"threat": last_prediction.get("threat", {}).get("kind", "")}
	return {"runtime": runtime, "version": 1, "clock": clock, "needs": needs.duplicate(), "traits": traits.duplicate(), "hypotheses": hypotheses.duplicate(true), "known_kinds": known_kinds.duplicate(), "cues": reasoner.recent_cues.duplicate(), "memory": memory.serialize()}


func load_state(data: Dictionary) -> void:
	clock = float(data.get("clock", 0.0))
	needs.merge(data.get("needs", {}), true)
	traits.merge(data.get("traits", {}), true)
	hypotheses = data.get("hypotheses", {}).duplicate(true)
	known_kinds = data.get("known_kinds", {}).duplicate()
	reasoner.recent_cues = data.get("cues", {}).duplicate()
	memory.deserialize(data.get("memory", {}))
	var r: Dictionary = data.get("runtime", {})
	if r.is_empty():
		return
	planner.current = r["intent"]
	planner.held = int(r["held"])
	planner.last_scores = r["scores"].duplicate()
	_advice = r["advice"].duplicate(true)
	_expected_storm = r["storm"].duplicate()
	_said_key = r["said_key"]
	_said_at = float(r["said_at"])
	_spoken = r["spoken"].duplicate()
	_replied_at = float(r["replied_at"])
	last_command = {"mood": r["mood"]}
	last_prediction = {"danger": r["danger"], "storm": r["storm_level"], "threat": {"kind": r["threat"]}}
	reasoner._last_wind = float(r["wind"])
	thoughts.rng.state = str(r["rng"]).to_int()
	thoughts._last = r["lines"].duplicate()


func _load_personality() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PERSONALITY_PATH))
	if not parsed is Dictionary:
		push_error("Personality file missing or invalid: " + PERSONALITY_PATH)
		return
	var data: Dictionary = parsed
	needs = data["needs"].duplicate()
	traits = data["traits"].duplicate()
	need_rates = data["need_rates"]
	planner.weights = data["action_weights"]
	reasoner.predators = data["predators"]
	thoughts.templates = data["thoughts"]
	for i: Dictionary in data["instincts"]:
		memory.add_instinct(i["triggers"], i["outcome"], i["strategy"], float(i["confidence"]))


func _process_event(event: Dictionary, context: Dictionary, now: float) -> bool:
	var type: String = str(event.get("type", ""))
	var subject: String = str(event.get("subject", ""))
	var intensity: float = float(event.get("intensity", 0.3))
	var pos: Vector3 = event.get("position", context.get("position", Vector3.ZERO))
	memory.remember_event(event, now)
	match type:
		"drank":
			_ease("thirst", 0.6)
			memory.remember_place("water", "water", pos, now, maxf(0.6, intensity))
		"found_water":
			memory.remember_place("water", "water", pos, now, maxf(0.6, intensity))
		"found_shelter":
			memory.remember_place("shelter", "cave", pos, now, maxf(0.6, intensity))
		"ate":
			if float(event.get("valence", 1.0)) > 0.0:
				_ease("hunger", 0.4)
			known_kinds[subject] = true
		"poisoned":
			known_kinds[subject] = true
		"attacked":
			needs["safety"] = 1.0
			memory.remember_place("predator", subject, pos, now, 0.9)
		"slept":
			_ease("sleep", 0.7)
		"tested":
			known_kinds[subject] = true
			hypotheses[subject] = {"looks": 2, "tested": true, "result": float(event.get("valence", 0.0))}
		"fed", "bonded", "tamed":
			_ease("loneliness", 0.4)
	if type in ["attacked", "predator_sighted", "storm_caught", "rain_started"]:
		_resolve_warnings(true)
		if type in ["storm_caught", "rain_started"]:
			_expected_storm.clear()
	elif type in ["drank", "found_water", "found_shelter", "ate"] and float(event.get("valence", 1.0)) > 0.0:
		_resolve_action_advice(type)
	var lesson: Dictionary = reasoner.interpret_event(event, now)
	if lesson.is_empty():
		return false
	var rule: Dictionary = memory.observe_pattern(lesson["cues"], lesson["outcome"], lesson["strategy"], lesson["salience"], now)
	if rule.is_empty():
		return false
	var summary: String = "%s -> %s, so %s" % [" + ".join(PackedStringArray(rule["triggers"])), rule["outcome"], rule["strategy"]]
	summary = summary.replace("_", " ")
	if thoughts.is_clean(summary):
		rule_learned.emit(summary, rule["confidence"], rule["evidence_count"])
	return true


func _observe_world(context: Dictionary, now: float) -> void:
	for e: Dictionary in context.get("entities", []):
		var category: String = str(e.get("category", ""))
		if MemoryScript.PLACE_TTL.has(category) and e.has("position"):
			memory.remember_place(category, str(e.get("kind", category)), e["position"], now)


func _update_needs(context: Dictionary, prediction: Dictionary, dt: float) -> void:
	for key: String in need_rates:
		needs[key] = clampf(float(needs[key]) + float(need_rates[key]) * dt, 0.0, 1.0)
	var temperature: float = float(context.get("weather", {}).get("temperature", 0.6))
	var cold: float = clampf((0.5 - temperature) * 2.0, 0.0, 1.0)
	if bool(context.get("sheltered", false)):
		cold *= 0.3
	needs["warmth"] = lerpf(float(needs["warmth"]), cold, 0.2)
	var threat: float = maxf(float(prediction["danger"]), float(prediction["storm"]) * (0.3 if context.get("sheltered", false) else 0.8))
	needs["safety"] = maxf(threat, float(needs["safety"]) - 0.05 * dt)
	for e: Dictionary in context.get("entities", []):
		if str(e.get("category", "")) == "companion" and float(e.get("distance", INF)) < 8.0:
			_ease("loneliness", 0.01)


func _check_expectations(prediction: Dictionary, sky: String, now: float) -> void:
	var rule: String = prediction["storm_rule"]
	if sky in ["rain", "storm"]:
		if not _expected_storm.is_empty():
			memory.confirm_rule(_expected_storm["rule"], now)
			_expected_storm.clear()
			_resolve_warnings(true)
	elif not _expected_storm.is_empty() and now > float(_expected_storm["deadline"]):
		memory.contradict_rule(_expected_storm["rule"])
		_expected_storm.clear()
	elif _expected_storm.is_empty() and not rule.is_empty():
		_expected_storm = {"rule": rule, "deadline": now + 300.0}
	_expire_advice(now)


func _add_advice(text: String, strength: float) -> void:
	var words: PackedStringArray = text.to_lower().replace(",", " ").replace(".", " ").replace("!", " ").split(" ", false)
	var intent: String = ""
	for key: String in VOICE_WORDS:
		for w: String in VOICE_WORDS[key]:
			if intent.is_empty() and words.has(w):
				intent = key
	var warning: bool = false
	for w: String in DANGER_WORDS:
		warning = warning or words.has(w)
	if intent.is_empty() and not warning:
		return
	if intent.is_empty():
		intent = "return_to_cave"
	_advice.append({"intent": intent, "warning": warning, "strength": strength, "expires": clock + ADVICE_WINDOW})
	while _advice.size() > 4:
		_advice.pop_front()


## A nudge only: at most 0.35, so real danger and pressing needs can outweigh it.
func _advice_bonus(now: float) -> Dictionary:
	var out: Dictionary = {}
	for a: Dictionary in _advice:
		if now <= float(a["expires"]):
			out[a["intent"]] = 0.35 * float(traits["trust_in_voice"]) * float(a["strength"])
	return out


func _resolve_warnings(came_true: bool) -> void:
	for i: int in range(_advice.size() - 1, -1, -1):
		if _advice[i]["warning"]:
			_shift_trust(0.12 if came_true else -0.08)
			_advice.remove_at(i)


func _resolve_action_advice(type: String) -> void:
	var proves: Dictionary = {"drank": "seek_water", "found_water": "seek_water", "found_shelter": "return_to_cave", "ate": "forage"}
	for i: int in range(_advice.size() - 1, -1, -1):
		if not _advice[i]["warning"] and _advice[i]["intent"] == proves.get(type, ""):
			_shift_trust(0.08)
			_advice.remove_at(i)


func _expire_advice(now: float) -> void:
	for i: int in range(_advice.size() - 1, -1, -1):
		if now > float(_advice[i]["expires"]):
			_shift_trust(-0.08 if _advice[i]["warning"] else -0.04)
			_advice.remove_at(i)


func _shift_trust(amount: float) -> void:
	traits["trust_in_voice"] = clampf(float(traits["trust_in_voice"]) + amount, 0.05, 0.95)


func _ease(need: String, amount: float) -> void:
	needs[need] = clampf(float(needs[need]) - amount, 0.0, 1.0)


func _advance_hypothesis(intent: String, target: Dictionary) -> void:
	if intent != "observe" and intent != "test_hypothesis":
		return
	var kind: String = str(target.get("kind", ""))
	var h: Dictionary = hypotheses.get(kind, {"looks": 0, "tested": false, "result": 0.0})
	if intent == "observe":
		h["looks"] = int(h["looks"]) + 1
	hypotheses[kind] = h
	_ease("curiosity", 0.03)


func _mood(prediction: Dictionary) -> String:
	if float(prediction["danger"]) > 0.4 or float(prediction["storm"]) > 0.6:
		return "afraid"
	if float(needs["hunger"]) > 0.65 or float(needs["thirst"]) > 0.65:
		return "hungry"
	if float(needs["sleep"]) > 0.7:
		return "weary"
	if float(needs["loneliness"]) > 0.7:
		return "lonely"
	if not prediction["unknown"].is_empty():
		return "curious"
	return "content"


## Speaks only when something has really changed.
func _compose_thought(intent: String, target: Dictionary, prediction: Dictionary, learned: bool, emergency: bool) -> String:
	var key: String = intent + "|" + str(target.get("kind", ""))
	if not learned:
		if key == _said_key or clock - float(_spoken.get(key, -1000.0)) < REPEAT_COOLDOWN:
			return ""
		if not emergency and clock - _said_at < MIN_GAP:
			return ""
	_said_key = key
	_said_at = clock
	_spoken[key] = clock
	if learned:
		return thoughts.think("learned")
	if intent in ["return_to_cave", "guide_companion"] and not str(prediction["storm_rule"]).is_empty():
		return thoughts.think("predict_storm")
	if intent == "hunt_stalk" and float(prediction["prey"]) > 0.3:
		return thoughts.think("predict_prey")
	if intent == "reflect" and thoughts.rng.randf() < 0.05:
		return thoughts.think("wonder")
	return thoughts.think(intent, str(target.get("kind", "")))


func _reply(key: String, confidence: float) -> void:
	if clock - _replied_at < REPLY_GAP:
		return
	_replied_at = clock
	thought_updated.emit(thoughts.think(key), "curious", planner.current, confidence)


func _command(intent: String, target: Dictionary, context: Dictionary, confidence: float, mood: String, thought: String, emergency: bool) -> Dictionary:
	var here: Vector3 = context.get("position", Vector3.ZERO)
	var up: Vector3 = context.get("up", Vector3.UP)
	var goal: Vector3 = target.get("position", here)
	var direction: Vector3 = goal - here
	if intent == "flee":
		direction = here - goal
		var cave: Dictionary = memory.recall_place("shelter", here)
		if not cave.is_empty():
			var to_cave: Vector3 = cave["position"] - here
			if to_cave.normalized().dot(direction.normalized()) > 0.2:
				direction = to_cave
				goal = cave["position"]
	elif intent == "explore" or (target.is_empty() and intent in ["seek_water", "forage"]):
		# A heading that drifts every 30 seconds.
		direction = Vector3.FORWARD.rotated(Vector3.UP, floorf(clock / 30.0) * 2.4)
		goal = here
	direction = (direction - up * direction.dot(up)).normalized()  # tangent to the planet
	var animation: String = PlannerScript.ANIMATION[intent]
	if intent == "forage" and not target.is_empty() and float(target.get("distance", INF)) <= 1.5:
		animation = "eat"
	var method: String = "smell_and_touch" if intent == "test_hypothesis" else ""
	return {"intent": intent, "animation_hint": animation, "target_id": str(target.get("id", "")), "target_position": goal, "move_direction": direction, "speed": {"run": 1.0, "walk": 0.5, "crouch": 0.25}.get(animation, 0.0), "urgency": 1.0 if emergency else confidence, "method": method, "mood": mood, "thought": thought}


func _on_enriched(text: String) -> void:
	thought_updated.emit(text, str(last_command.get("mood", "content")), planner.current, 0.5)
