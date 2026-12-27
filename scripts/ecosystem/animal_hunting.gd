class_name AnimalHunting
extends RefCounted
## Authoritative hunting damage and atomic anti-duplicate carcass harvesting.

const STRIKE_RANGE: float = 4.0
const HARVEST_RANGE: float = 4.0


static func apply_strike(rec: Dictionary, strike_power: float, actor_pos: Vector3, world_time: float) -> Dictionary:
	if not bool(rec.get("alive", false)):
		return {"ok": false, "error_code": &"DEAD", "reason": "Animal is already dead.", "delta": {}}
	if strike_power <= 0.0:
		return {"ok": false, "error_code": &"INVALID_POWER", "reason": "strike_power must be > 0.", "delta": {}}
	if float(rec.get("cooldown_timer", 0.0)) > 0.0:
		return {"ok": false, "error_code": &"COOLDOWN", "reason": "Target action on cooldown.", "delta": {}}
	if actor_pos.distance_to(rec["position"]) > STRIKE_RANGE:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Target outside strike range.", "delta": {}}
	var hp := maxf(0.0, float(rec["health"]) - strike_power)
	rec["health"] = hp
	rec["cooldown_timer"] = 0.5
	var killed := hp <= 0.0
	if killed:
		rec["alive"] = false
		rec["harvested"] = false
		rec["death_time"] = world_time
		rec["action"] = &"death"
	return {"ok": true, "error_code": &"", "reason": "", "delta": {"health": hp, "killed": killed}}


static func harvest_carcass(rec: Dictionary, actor_pos: Vector3) -> Dictionary:
	if bool(rec.get("alive", false)):
		return {"ok": false, "error_code": &"STILL_ALIVE", "reason": "Cannot harvest living animal.", "items": {}, "nutrition": 0.0}
	if bool(rec.get("harvested", false)):
		return {"ok": false, "error_code": &"ALREADY_HARVESTED", "reason": "Carcass already harvested.", "items": {}, "nutrition": 0.0}
	if actor_pos.distance_to(rec["position"]) > HARVEST_RANGE:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Too far from carcass.", "items": {}, "nutrition": 0.0}
	# Atomic flip before returning yields
	rec["harvested"] = true
	var spec := AnimalSpecies.get_spec(StringName(rec["species_id"]))
	var meat := int(spec.get("meat", 1))
	var hide := int(spec.get("hide", 1))
	return {"ok": true, "error_code": &"", "reason": "", "items": {"meat": meat, "hide": hide}, "nutrition": 0.25 * float(meat)}
