class_name AdamMemory
extends RefCounted
## Three tiers: working events, places + episodes, consolidated causal rules.

const WORKING_MAX: int = 20
const EPISODE_MAX: int = 60
const PENDING_MAX: int = 80
const RULE_MAX: int = 120
const HIGH_SALIENCE: float = 0.7
const PLACE_MERGE_DIST: float = 15.0
## Seconds until an unvisited place is forgotten. 0 = never.
const PLACE_TTL: Dictionary = {"predator": 900.0, "prey": 900.0, "companion": 1800.0, "plant": 7200.0, "water": 0.0, "shelter": 0.0, "landmark": 0.0}

var working: Array = []
var places: Array = []
var episodes: Array = []
var rules: Dictionary = {}
var pending: Dictionary = {}


func remember_event(event: Dictionary, now: float) -> void:
	var entry: Dictionary = event.duplicate(true)
	entry.erase("position")
	entry["time"] = now
	working.append(entry)
	while working.size() > WORKING_MAX:
		working.pop_front()
	if float(event.get("intensity", 0.0)) >= HIGH_SALIENCE:
		episodes.append(entry.duplicate(true))
		while episodes.size() > EPISODE_MAX:
			episodes.pop_front()


func remember_place(category: String, kind: String, pos: Vector3, now: float, confidence: float = 0.6) -> void:
	for p: Dictionary in places:
		if p["kind"] == kind and _to_vec(p["pos"]).distance_to(pos) <= PLACE_MERGE_DIST:
			p["pos"] = [pos.x, pos.y, pos.z]
			p["last_seen"] = now
			p["confidence"] = maxf(float(p["confidence"]), confidence)
			return
	places.append({"category": category, "kind": kind, "pos": [pos.x, pos.y, pos.z], "last_seen": now, "confidence": confidence})


## Nearest remembered place of a category, or {} if none.
func recall_place(category: String, from: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for p: Dictionary in places:
		if p["category"] != category:
			continue
		var pos: Vector3 = _to_vec(p["pos"])
		var d: float = from.distance_to(pos)
		if d < best_d:
			best_d = d
			best = {"kind": p["kind"], "position": pos, "distance": d, "confidence": p["confidence"]}
	return best


func decay(now: float) -> void:
	for i: int in range(places.size() - 1, -1, -1):
		var ttl: float = float(PLACE_TTL.get(places[i]["category"], 3600.0))
		if ttl > 0.0 and now - float(places[i]["last_seen"]) > ttl:
			places.remove_at(i)
	# Unverified rules fade very slowly, never below 0.25.
	for r: Dictionary in rules.values():
		if now - float(r["last_verified"]) > 3600.0 and float(r["confidence"]) > 0.25:
			r["confidence"] = maxf(0.25, float(r["confidence"]) - 0.00002)


## Feed one observation. Returns the rule if it was newly learned, else {}.
## High salience: learned at once. Otherwise: needs two observations sharing cues.
func observe_pattern(cues: Array, outcome: String, strategy: String, salience: float, now: float) -> Dictionary:
	if cues.is_empty() or outcome.is_empty():
		return {}
	_contradict_opposite(cues, outcome)
	for r: Dictionary in rules.values():
		if r["outcome"] == outcome and match_score(r["triggers"], cues) >= 0.6:
			var before: float = float(r["confidence"])
			confirm_rule(r["id"], now)
			if salience >= HIGH_SALIENCE and before < 0.85:
				r["confidence"] = maxf(float(r["confidence"]), 0.85)
				r["salience"] = salience
				r["instinct"] = false
				return r
			return {}
	var key: String = outcome + "|" + strategy
	if salience >= HIGH_SALIENCE:
		pending.erase(key)
		return _add_rule(cues, outcome, strategy, 0.85, 1, salience, now)
	if pending.has(key):
		var common: Array = []
		for c: String in pending[key]["cues"]:
			if cues.has(c):
				common.append(c)
		if not common.is_empty():
			pending.erase(key)
			return _add_rule(common, outcome, strategy, 0.65, 2, salience, now)
	pending[key] = {"cues": cues.duplicate(), "time": now}
	if pending.size() > PENDING_MAX:
		pending.erase(pending.keys()[0])
	return {}


func add_instinct(triggers: Array, outcome: String, strategy: String, confidence: float) -> void:
	var r: Dictionary = _add_rule(triggers, outcome, strategy, confidence, 0, 0.3, 0.0)
	r["instinct"] = true


func confirm_rule(id: String, now: float) -> void:
	if not rules.has(id):
		return
	var r: Dictionary = rules[id]
	var c: float = float(r["confidence"])
	r["confidence"] = minf(0.98, c + (1.0 - c) * 0.3)
	r["evidence_count"] = int(r["evidence_count"]) + 1
	r["last_verified"] = now


func contradict_rule(id: String) -> void:
	if not rules.has(id):
		return
	var r: Dictionary = rules[id]
	r["confidence"] = float(r["confidence"]) * 0.65
	r["contradictions"] = int(r["contradictions"]) + 1
	if float(r["confidence"]) < 0.15:
		rules.erase(id)


## Share of a rule's triggers that are present now.
func match_score(triggers: Array, cues: Array) -> float:
	if triggers.is_empty():
		return 0.0
	var hits: int = 0
	for t: String in triggers:
		if cues.has(t):
			hits += 1
	return float(hits) / float(triggers.size())


## Best rule for an outcome given present cues: {} or {rule, level}.
func best_rule(outcome: String, cues: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_level: float = 0.0
	for r: Dictionary in rules.values():
		if r["outcome"] != outcome:
			continue
		var score: float = match_score(r["triggers"], cues)
		var level: float = score * float(r["confidence"])
		if score >= 0.6 and level > best_level:
			best_level = level
			best = {"rule": r, "level": level}
	return best


func serialize() -> Dictionary:
	return {"working": working.duplicate(true), "places": places.duplicate(true), "episodes": episodes.duplicate(true), "rules": rules.duplicate(true), "pending": pending.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	working = data.get("working", []).duplicate(true)
	places = data.get("places", []).duplicate(true)
	episodes = data.get("episodes", []).duplicate(true)
	rules = data.get("rules", {}).duplicate(true)
	pending = data.get("pending", {}).duplicate(true)


func _add_rule(cues: Array, outcome: String, strategy: String, confidence: float, shots: int, salience: float, now: float) -> Dictionary:
	var triggers: Array = cues.duplicate()
	triggers.sort()
	var id: String = "+".join(PackedStringArray(triggers)) + ">" + outcome
	var rule: Dictionary = {"id": id, "triggers": triggers, "outcome": outcome, "strategy": strategy, "confidence": confidence, "evidence_count": shots, "salience": salience, "last_verified": now, "contradictions": 0, "instinct": false}
	rules[id] = rule
	if rules.size() > RULE_MAX:
		_drop_weakest()
	return rule


func _drop_weakest() -> void:
	var worst: String = ""
	var worst_score: float = INF
	for id: String in rules:
		var s: float = float(rules[id]["confidence"]) + float(rules[id]["salience"])
		if s < worst_score:
			worst_score = s
			worst = id
	rules.erase(worst)


## "ok:x" contradicts "fail:x", "nourish:x" contradicts "sick:x".
func _contradict_opposite(cues: Array, outcome: String) -> void:
	var pairs: Dictionary = {"approach_ok": "approach_fail", "approach_fail": "approach_ok", "nourish": "sick", "sick": "nourish"}
	var parts: PackedStringArray = outcome.split(":")
	if parts.size() < 2 or not pairs.has(parts[0]):
		return
	var opposite: String = str(pairs[parts[0]]) + ":" + parts[1]
	for id: String in rules.keys():
		if rules[id]["outcome"] == opposite and match_score(rules[id]["triggers"], cues) >= 0.6:
			contradict_rule(id)


func _to_vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
