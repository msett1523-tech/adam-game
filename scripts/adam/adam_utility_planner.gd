class_name AdamUtilityPlanner
extends RefCounted
## Scores every intent; hysteresis stops jitter.

const MemoryScript := preload("res://scripts/adam/adam_memory.gd")
const HYSTERESIS: float = 0.12
const MIN_HOLD: int = 3
const ANIMATION: Dictionary = {
	"explore": "walk", "seek_water": "walk", "forage": "walk", "hunt_stalk": "crouch", "hunt_strike": "attack",
	"flee": "run", "return_to_cave": "walk", "sleep": "sleep", "warm_up": "walk", "observe": "idle",
	"test_hypothesis": "crouch", "tame_attempt": "crouch", "feed_animal": "pet", "guide_companion": "walk",
	"breed_pair": "pet", "reflect": "idle"}

var current: String = "reflect"
var held: int = 0
var weights: Dictionary = {}
var last_scores: Dictionary = {}  # intent -> score, for debugging


## state: needs, traits, prediction, context, memory, hypotheses, advice {intent: bonus}
## Returns {intent, score, target, emergency}
func plan(state: Dictionary) -> Dictionary:
	var scored: Dictionary = _score(state)
	var advice: Dictionary = state["advice"]
	for intent: String in scored:
		var item: Dictionary = scored[intent]
		var bonus: float = float(advice.get(intent, 0.0))
		item["score"] = (float(item["score"]) + bonus) * float(weights.get(intent, 1.0))
	last_scores = {}
	for intent: String in scored:
		last_scores[intent] = float(scored[intent]["score"])
	var best: String = "reflect"
	for intent: String in scored:
		if not scored.has(best) or float(scored[intent]["score"]) > float(scored[best]["score"]):
			best = intent
	var emergency: bool = best == "flee" and float(state["prediction"]["danger"]) >= 0.45
	if best != current and scored.has(current) and not emergency:
		var gap: float = float(scored[best]["score"]) - float(scored[current]["score"])
		if gap < HYSTERESIS or (held < MIN_HOLD and gap < 0.35):
			best = current
	held = held + 1 if best == current else 0
	current = best
	var chosen: Dictionary = scored[best]
	return {"intent": best, "score": chosen["score"], "target": chosen.get("target", {}), "emergency": emergency}


func _score(state: Dictionary) -> Dictionary:
	var n: Dictionary = state["needs"]
	var t: Dictionary = state["traits"]
	var p: Dictionary = state["prediction"]
	var ctx: Dictionary = state["context"]
	var mem: MemoryScript = state["memory"]
	var here: Vector3 = ctx.get("position", Vector3.ZERO)
	var danger: float = p["danger"]
	var storm: float = p["storm"]
	var calm: float = 1.0 - danger
	var food_held: int = int(ctx.get("inventory", {}).get("food", 0))
	var sheltered: bool = bool(ctx.get("sheltered", false))
	var out: Dictionary = {}

	out["reflect"] = {"score": 0.1 + 0.1 * float(t["patience"]) * calm}
	out["explore"] = {"score": (0.15 + 0.2 * float(t["curiosity_drive"]) * float(n["curiosity"])) * calm * (1.0 - storm * 0.7)}

	if danger > 0.2:
		var flee_score: float = danger * (0.9 + 0.4 * float(t["caution"]))
		out["flee"] = {"score": flee_score, "target": p["threat"]}

	var cave: Dictionary = _nearest(ctx, "shelter", mem, here)
	if not cave.is_empty() and not sheltered:
		var night: float = 0.25 if str(ctx.get("day_phase", "")) in ["dusk", "night"] else 0.0
		out["return_to_cave"] = {"score": storm * (0.6 + 0.5 * float(t["caution"])) + night + 0.3 * float(n["safety"]), "target": cave}
		if float(n["warmth"]) > 0.2:
			out["warm_up"] = {"score": float(n["warmth"]) * 1.2, "target": cave}

	out["sleep"] = {"score": pow(float(n["sleep"]), 2.0) * (1.2 if sheltered else 0.8) * calm}

	if float(n["thirst"]) > 0.25:
		var water: Dictionary = _nearest(ctx, "water", mem, here)
		var w: float = float(n["thirst"]) * (1.1 if not water.is_empty() else 0.8)
		out["seek_water"] = {"score": w, "target": water}

	if float(n["hunger"]) > 0.25:
		var plant: Dictionary = _safe_food(ctx, mem)
		var f: float = float(n["hunger"]) * (1.0 if not plant.is_empty() else 0.6)
		out["forage"] = {"score": f, "target": plant}

	for e: Dictionary in ctx.get("entities", []):
		var category: String = str(e.get("category", ""))
		var dist: float = float(e.get("distance", INF))
		var kind: String = str(e.get("kind", ""))
		if category == "prey":
			var skill: float = 0.0
			var learned: Dictionary = mem.best_rule("approach_ok:" + kind, ["stance:crouch", "kind:" + kind])
			if not learned.is_empty():
				skill = 0.2 * float(learned["level"])
			var drive: float = (float(n["hunger"]) * 0.9 + skill + 0.15 * float(p["prey"])) * calm
			var action: String = "hunt_strike" if dist <= 3.0 else "hunt_stalk"
			_keep_best(out, action, drive + (0.2 if dist <= 3.0 else 0.0), e)
			if food_held > 0 and float(n["hunger"]) < 0.5 and not bool(e.get("tamed", false)):
				_keep_best(out, "tame_attempt", (0.2 + float(n["loneliness"]) * float(t["empathy"])) * calm, e)
		elif category == "unknown" and bool(e.get("tameable", false)) and not bool(e.get("tamed", false)):
			# Only once the kind is no longer a mystery (a "tested" event was received).
			if food_held > 0 and not p["unknown"].has(e):
				_keep_best(out, "tame_attempt", (0.35 + float(n["loneliness"]) * float(t["empathy"])) * calm, e)
		elif category == "companion":
			if food_held > 0 and not bool(e.get("fed", false)):
				_keep_best(out, "feed_animal", 0.55 * float(t["empathy"]) * calm, e)
			var exposed: float = maxf(storm, danger)
			if bool(e.get("weak", false)):
				exposed += 0.15
			if exposed > 0.3 and not cave.is_empty():
				_keep_best(out, "guide_companion", exposed * (0.5 + 0.7 * float(t["empathy"])), e)
	if _has_breeding_pair(ctx):
		out["breed_pair"] = {"score": 0.35 * float(t["empathy"]) * calm * (1.0 - storm)}

	for e: Dictionary in p["unknown"]:
		var h: Dictionary = state["hypotheses"].get(str(e.get("kind", "")), {})
		if danger > 0.3 or storm > 0.6:
			break
		var base: float = (0.25 + 0.6 * float(t["curiosity_drive"]) * float(n["curiosity"])) * calm
		if int(h.get("looks", 0)) < 2:
			_keep_best(out, "observe", base, e)
		else:
			_keep_best(out, "test_hypothesis", base + 0.15, e)
	return out


func _keep_best(out: Dictionary, intent: String, score: float, target: Dictionary) -> void:
	if not out.has(intent) or score > float(out[intent]["score"]):
		out[intent] = {"score": score, "target": target}


func _nearest(ctx: Dictionary, category: String, mem: MemoryScript, here: Vector3) -> Dictionary:
	var best: Dictionary = {}
	for e: Dictionary in ctx.get("entities", []):
		if str(e.get("category", "")) == category:
			if best.is_empty() or float(e.get("distance", INF)) < float(best.get("distance", INF)):
				best = e
	return best if not best.is_empty() else mem.recall_place(category, here)


## Only food already known to nourish, and never food known to sicken.
func _safe_food(ctx: Dictionary, mem: MemoryScript) -> Dictionary:
	for e: Dictionary in ctx.get("entities", []):
		if str(e.get("category", "")) != "plant":
			continue
		var kind: String = str(e.get("kind", ""))
		var cues: Array = ["eat:" + kind]
		if mem.best_rule("sick:" + kind, cues).is_empty() and not mem.best_rule("nourish:" + kind, cues).is_empty():
			return e
	return {}


func _has_breeding_pair(ctx: Dictionary) -> bool:
	var seen: Dictionary = {}
	for e: Dictionary in ctx.get("entities", []):
		if str(e.get("category", "")) != "companion" or not bool(e.get("adult", false)) or bool(e.get("weak", false)):
			continue
		var kind: String = str(e.get("kind", ""))
		var sex: String = str(e.get("sex", ""))
		if seen.has(kind) and seen[kind] != sex:
			return true
		seen[kind] = sex
	return false
