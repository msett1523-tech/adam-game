extends RefCounted
## Legacy 0..100 <-> Mind 0..1 pressure. Polarity must be stated per key; nothing is guessed.
## mapping = {"legacy_key": {"to": "hunger", "full_is_urgent": bool}}


static func to_mind(legacy: Dictionary, mapping: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in mapping:
		var rule: Dictionary = mapping[key]
		if legacy.has(key) and rule.has("to") and rule.has("full_is_urgent"):
			var v: float = clampf(float(legacy[key]) / 100.0, 0.0, 1.0)
			out[rule["to"]] = v if rule["full_is_urgent"] else 1.0 - v
	return out


static func to_legacy(needs: Dictionary, mapping: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in mapping:
		var rule: Dictionary = mapping[key]
		if rule.has("to") and rule.has("full_is_urgent") and needs.has(rule["to"]):
			var v: float = needs[rule["to"]]
			out[key] = (v if rule["full_is_urgent"] else 1.0 - v) * 100.0
	return out
