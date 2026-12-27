class_name AnimalReproduction
extends RefCounted
## Trust progression, pairing validation, gestation, and cap enforcement.

const INTERACT_RANGE: float = 6.0
const PAIR_RANGE: float = 10.0


static func trust_to_status(trust: float) -> StringName:
	if trust >= 0.90: return &"tamed"
	if trust >= 0.60: return &"calm"
	if trust >= 0.25: return &"wary"
	return &"wild"


static func attempt_tame(rec: Dictionary, approach_quality: float, actor_pos: Vector3) -> Dictionary:
	if not bool(rec.get("alive", false)):
		return {"ok": false, "error_code": &"DEAD", "reason": "Target is dead.", "delta": {}}
	var spec := AnimalSpecies.get_spec(StringName(rec["species_id"]))
	if not bool(spec.get("tameable", false)):
		return {"ok": false, "error_code": &"NOT_TAMEABLE", "reason": "Species is not tameable.", "delta": {}}
	if rec.get("tame_status", &"wild") == &"tamed":
		return {"ok": false, "error_code": &"ALREADY_TAMED", "reason": "Already tamed.", "delta": {}}
	if actor_pos.distance_to(rec["position"]) > INTERACT_RANGE:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Too far to tame.", "delta": {}}
	if float(rec.get("cooldown_timer", 0.0)) > 0.0:
		return {"ok": false, "error_code": &"COOLDOWN", "reason": "Cooldown active.", "delta": {}}
	var new_trust := clampf(float(rec.get("trust", 0.0)) + clampf(approach_quality, 0.05, 0.5), 0.0, 1.0)
	rec["trust"] = new_trust
	rec["tame_status"] = trust_to_status(new_trust)
	rec["cooldown_timer"] = 2.0
	return {"ok": true, "error_code": &"", "reason": "", "delta": {"trust": new_trust, "tame_status": rec["tame_status"]}}


static func validate_pair(a: Dictionary, b: Dictionary, species_alive: int, total_alive: int, global_cap: int) -> Dictionary:
	if not bool(a.get("alive", false)) or not bool(b.get("alive", false)):
		return {"ok": false, "error_code": &"DEAD", "reason": "Both animals must be alive."}
	if int(a["id"]) == int(b["id"]):
		return {"ok": false, "error_code": &"INVALID_PAIR", "reason": "Cannot pair animal with itself."}
	if a["species_id"] != b["species_id"]:
		return {"ok": false, "error_code": &"SPECIES_MISMATCH", "reason": "Species must match."}
	if a["growth_stage"] != &"adult" or b["growth_stage"] != &"adult":
		return {"ok": false, "error_code": &"NOT_ADULT", "reason": "Both animals must be adults."}
	if a["sex"] == b["sex"]:
		return {"ok": false, "error_code": &"INVALID_PAIR", "reason": "Opposite sex required."}
	if a["position"].distance_to(b["position"]) > PAIR_RANGE:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Pair too far apart."}
	if bool(a.get("pregnant", false)) or bool(b.get("pregnant", false)):
		return {"ok": false, "error_code": &"COOLDOWN", "reason": "Already pregnant."}
	var spec := AnimalSpecies.get_spec(StringName(a["species_id"]))
	if species_alive >= int(spec.get("cap", 20)):
		return {"ok": false, "error_code": &"SPECIES_CAPPED", "reason": "Species population cap reached."}
	if total_alive >= global_cap:
		return {"ok": false, "error_code": &"GLOBAL_CAPPED", "reason": "Global population cap reached."}
	return {"ok": true, "error_code": &"", "reason": ""}
