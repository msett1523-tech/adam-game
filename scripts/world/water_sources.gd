class_name WaterSources
extends RefCounted
## Separates drinkable freshwater sources from saline ocean (altitude <= 0.0).

enum Kind { SPRING = 0, POND = 1, STREAM = 2, RAIN_POOL = 3 }

var sources: Array[Dictionary] = []


func add_source(id: StringName, kind: int, pos: Vector3, radius: float, volume: float, max_volume: float) -> void:
	sources.append({
		"id": id,
		"kind": kind,
		"pos": pos,
		"radius": radius,
		"volume": clampf(volume, 0.0, max_volume),
		"max_volume": max_volume,
		"salinity": 0.0,
	})


func get_nearest_freshwater(pos: Vector3, max_radius: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d := max_radius
	for s in sources:
		if float(s["salinity"]) > 0.0 or float(s["volume"]) <= 0.0:
			continue
		var d := FoliageStreamer.geodesic_distance(pos, s["pos"])
		if d <= best_d:
			best_d = d
			best = s
	return best


func consume(source_id: StringName, amount_l: float, actor_pos: Vector3, interact_radius: float = 12.0) -> Dictionary:
	if source_id == &"ocean" or source_id == &"sea":
		return {"ok": false, "error_code": &"SALINE_WATER", "reason": "Ocean water is saline and undrinkable.", "consumed_l": 0.0, "remaining_l": 0.0}
	for s in sources:
		if s["id"] == source_id:
			var d := FoliageStreamer.geodesic_distance(actor_pos, s["pos"])
			if d > float(s["radius"]) + interact_radius:
				return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Too far from water source.", "consumed_l": 0.0, "remaining_l": float(s["volume"])}
			if float(s["volume"]) <= 0.0:
				return {"ok": false, "error_code": &"DEPLETED", "reason": "Freshwater source is empty.", "consumed_l": 0.0, "remaining_l": 0.0}
			var taken := minf(maxf(amount_l, 0.0), float(s["volume"]))
			s["volume"] = float(s["volume"]) - taken
			return {"ok": true, "error_code": &"", "reason": "", "consumed_l": taken, "remaining_l": float(s["volume"])}
	return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Freshwater source not found.", "consumed_l": 0.0, "remaining_l": 0.0}


func update_weather(weather_sky: String, dt: float) -> void:
	var is_raining := weather_sky == "rain" or weather_sky == "storm"
	for s in sources:
		var k := int(s["kind"])
		var mx := float(s["max_volume"])
		var v := float(s["volume"])
		if is_raining:
			var rate := 0.5 if k == Kind.RAIN_POOL else 0.15
			s["volume"] = minf(mx, v + rate * dt)
		elif k == Kind.RAIN_POOL and weather_sky == "clear":
			s["volume"] = maxf(0.0, v - 0.05 * dt)
