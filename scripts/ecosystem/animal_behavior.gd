extends RefCounted
## One step per second: flee, hunt, wander, starve. Deterministic given its saved RNG state.

const SENSE: float = 30.0
const BITE: float = 2.5

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var adam_position: Vector3 = Vector3.INF


func _init() -> void:
	rng.seed = 1337


func capture_state() -> Dictionary:
	return {"rng": rng.state, "adam": adam_position}


func restore_state(state: Dictionary) -> void:
	rng.state = state["rng"]
	adam_position = state["adam"]


## Returns events Adam experienced.
func step(eco: Object, dt: float) -> Array:
	var events: Array = []
	var animals: Dictionary = eco.get("animals")
	for id: int in animals.keys():
		var rec: Dictionary = animals[id]
		if not rec["alive"]:
			continue
		var spec: Dictionary = eco.call("species_spec", rec["species_id"])
		var pos: Vector3 = rec["position"]
		var up: Vector3 = pos.normalized()
		var predator: bool = spec.get("default_category", "") == "predator"
		var direction: Vector3 = Vector3.ZERO
		var action: StringName = &"idle"
		var pace: float = 1.0
		var other: Dictionary = _nearest(eco, pos, id, not predator)
		if not predator and not other.is_empty() and rec["tame_status"] != &"tamed":
			direction = pos - other["position"]  # flee
			action = &"run"
		elif predator and float(rec["hunger"]) > 0.5:
			var target: Vector3 = other.get("position", Vector3.INF)
			var adam: bool = adam_position.is_finite() and pos.distance_to(adam_position) < minf(SENSE, pos.distance_to(target))
			if adam:
				target = adam_position
			if target.is_finite() and pos.distance_to(target) <= SENSE:
				direction = target - pos
				action = &"run"
				if pos.distance_to(target) <= BITE:
					direction = Vector3.ZERO
					action = &"attack"
					if adam:
						events.append({"type": "attacked", "subject": str(rec["species_id"]), "intensity": 0.85, "position": pos})
					else:
						var prey: Dictionary = animals[other["id"]]
						prey["health"] = maxf(0.0, float(prey["health"]) - 0.35)
						if prey["health"] <= 0.0:
							_die(eco, prey)
							rec["hunger"] = 0.1
		if action == &"idle" and rng.randf() < 0.3:
			direction = Vector3(rng.randf() - 0.5, rng.randf() - 0.5, rng.randf() - 0.5)
			action = &"walk"
			pace = 0.25
		direction -= up * direction.dot(up)
		if direction.length() > 0.001:
			direction = direction.normalized()
			var next: Vector3 = (pos + direction * float(spec.get("speed", 4.0)) * pace * dt).normalized() * pos.length()
			eco.call("move_animal", id, next, direction)
		rec["action"] = action
		if float(rec["hunger"]) >= 1.0:
			rec["health"] = maxf(0.0, float(rec["health"]) - 0.002 * dt)
			if rec["health"] <= 0.0:
				_die(eco, rec)
		elif not predator:
			rec["hunger"] = maxf(0.0, float(rec["hunger"]) - 0.003 * dt)  # grazing (placeholder)
	return events


func _die(eco: Object, rec: Dictionary) -> void:
	rec["alive"] = false
	rec["action"] = &"death"
	rec["death_time"] = eco.get("world_time")


## Nearest living predator (want_predator) or non-predator within SENSE.
func _nearest(eco: Object, pos: Vector3, self_id: int, want_predator: bool) -> Dictionary:
	var best: Dictionary = {}
	var nearby: Array = eco.call("get_nearby_animals", pos, SENSE)
	for other: Dictionary in nearby:
		if other["id"] == self_id or not other["alive"]:
			continue
		var spec: Dictionary = eco.call("species_spec", other["species_id"])
		if (spec.get("default_category", "") == "predator") == want_predator:
			if best.is_empty() or other["distance"] < best["distance"]:
				best = other
	return best
