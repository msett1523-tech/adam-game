class_name AdamReasoner
extends RefCounted
## Turns context into cues, events into lessons, and cues + rules into predictions.

const MemoryScript := preload("res://scripts/adam/adam_memory.gd")
const CUE_WINDOW: float = 120.0
const DANGER_RANGE: float = 40.0

var predators: Array = ["wolf", "bear", "tiger", "snake"]
var recent_cues: Dictionary = {}  # cue -> last time noticed
var _last_wind: float = 0.0


## Cues present right now. Also stamps them for later cause linking.
func extract_cues(context: Dictionary, now: float) -> Array:
	var cues: Array = []
	var weather: Dictionary = context.get("weather", {})
	var sky: String = str(weather.get("sky", "clear"))
	var wind: float = float(weather.get("wind", 0.0))
	cues.append("sky:" + sky)
	if wind >= 0.5 or wind - _last_wind > 0.1:
		cues.append("wind:rising")
	_last_wind = wind
	if float(weather.get("temp_trend", 0.0)) < -0.05:
		cues.append("temp:falling")
	cues.append("phase:" + str(context.get("day_phase", "day")))
	for e: Dictionary in context.get("entities", []):
		if float(e.get("distance", INF)) > DANGER_RANGE:
			continue
		var kind: String = str(e.get("kind", ""))
		var prefix: String = "sign:" if str(e.get("category", "")) == "sign" else "see:"
		if not cues.has(prefix + kind):
			cues.append(prefix + kind)
	for c: String in cues:
		recent_cues[c] = now
	return cues


func recent(prefixes: Array, now: float) -> Array:
	var out: Array = []
	for c: String in recent_cues:
		if now - float(recent_cues[c]) > CUE_WINDOW:
			continue
		for p: String in prefixes:
			if c.begins_with(p):
				out.append(c)
				break
	return out


## Event -> {cues, outcome, strategy, salience}, or {} when nothing to learn.
## Only cues that could plausibly cause the outcome are linked (avoids superstition).
func interpret_event(event: Dictionary, now: float) -> Dictionary:
	var type: String = str(event.get("type", ""))
	var subject: String = str(event.get("subject", ""))
	var salience: float = float(event.get("intensity", 0.3))
	var cues: Array = []
	var outcome: String = ""
	var strategy: String = ""
	match type:
		"attacked":
			cues = ["see:" + subject]
			outcome = "harm:" + subject
			strategy = "avoid"
		"poisoned", "ate":
			cues = ["eat:" + subject]
			var bad: bool = type == "poisoned" or float(event.get("valence", 1.0)) < 0.0
			outcome = ("sick:" if bad else "nourish:") + subject
			strategy = "avoid" if bad else "seek_again"
		"storm_caught", "rain_started":
			cues = recent(["sky:", "wind:", "temp:"], now)
			cues.erase("sky:clear")
			cues.erase("sky:rain")
			cues.erase("sky:storm")
			outcome = "storm"
			strategy = "shelter_early"
		"approach":
			var stance: String = str(event.get("stance", "walk"))
			var ok: bool = bool(event.get("success", false))
			cues = ["stance:" + stance, "kind:" + subject]
			outcome = ("approach_ok:" if ok else "approach_fail:") + subject
			strategy = ("use_stance:" if ok else "avoid_stance:") + stance
		"prey_found":
			cues = recent(["sign:"], now)
			outcome = "prey_near"
			strategy = "crouch_stalk"
	if outcome.is_empty():
		return {}
	return {"cues": cues, "outcome": outcome, "strategy": strategy, "salience": salience}


## Predictions: {danger, threat, storm, storm_rule, prey, prey_rule, unknown[]}
func evaluate(context: Dictionary, cues: Array, memory: MemoryScript, known_kinds: Dictionary) -> Dictionary:
	var result: Dictionary = {"danger": 0.0, "threat": {}, "storm": 0.0, "storm_rule": "", "prey": 0.0, "prey_rule": "", "unknown": []}
	var dusk: bool = str(context.get("day_phase", "")) in ["dusk", "night"]
	var weak_friend: bool = false
	for e: Dictionary in context.get("entities", []):
		if str(e.get("category", "")) == "companion" and bool(e.get("weak", false)):
			weak_friend = true
	for e: Dictionary in context.get("entities", []):
		var kind: String = str(e.get("kind", ""))
		var dist: float = float(e.get("distance", INF))
		var category: String = str(e.get("category", "unknown"))
		if category == "predator" or predators.has(kind):
			if dist > DANGER_RANGE:
				continue
			var level: float = clampf(1.0 - dist / DANGER_RANGE, 0.0, 1.0)
			var learned: Dictionary = memory.best_rule("harm:" + kind, cues)
			if not learned.is_empty():
				level += 0.25 * float(learned["level"])
			if dusk:
				level += 0.1
			if weak_friend:
				level += 0.1
			level = minf(level, 1.0)
			if level > float(result["danger"]):
				result["danger"] = level
				result["threat"] = e
		elif category in ["plant", "unknown", "landmark"] and not known_kinds.has(kind):
			result["unknown"].append(e)
	var sky: String = str(context.get("weather", {}).get("sky", "clear"))
	if sky in ["rain", "storm"]:
		result["storm"] = 0.9
	else:
		var storm: Dictionary = memory.best_rule("storm", cues)
		if not storm.is_empty():
			result["storm"] = storm["level"]
			result["storm_rule"] = storm["rule"]["id"]
	var prey: Dictionary = memory.best_rule("prey_near", cues)
	if not prey.is_empty():
		result["prey"] = prey["level"]
		result["prey_rule"] = prey["rule"]["id"]
	return result
