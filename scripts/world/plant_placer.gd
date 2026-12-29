class_name PlantPlacer
extends RefCounted
## Validates manual placement with hard integrity rules vs soft force_god_override.

const HARD_MAX_SLOPE_DEG: float = 65.0
const SURFACE_TOLERANCE_M: float = 2.0


static func validate_and_place(
	registry: PlantRegistry,
	manifest_plants: Dictionary,
	species_id: StringName,
	pos: Vector3,
	terrain_height: float,
	terrain_normal: Vector3,
	scale: float,
	yaw: float,
	in_cave_exclusion: bool,
	in_freshwater: bool,
	habitat_score: float,
	force_god_override: bool = false
) -> Dictionary:
	var s_key := String(species_id)
	# Hard checks (NEVER bypassed by force_god_override)
	if registry == null or not manifest_plants.has(s_key) or not manifest_plants[s_key] is Dictionary:
		return {"ok": false, "error_code": &"INVALID_SPECIES", "reason": "Unknown or malformed species_id.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	if not pos.is_finite() or pos.length_squared() < 0.000001:
		return {"ok": false, "error_code": &"INVALID_POSITION", "reason": "Non-finite position.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	if in_cave_exclusion:
		return {"ok": false, "error_code": &"CAVE_EXCLUSION", "reason": "Cannot place inside cave exclusion volume.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	if not is_finite(terrain_height) or terrain_height <= 0.0 or in_freshwater:
		return {"ok": false, "error_code": &"UNDERWATER", "reason": "Cannot place terrestrial plant in water.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	if not terrain_normal.is_finite() or terrain_normal.length_squared() < 0.000001:
		return {"ok": false, "error_code": &"INVALID_NORMAL", "reason": "Terrain normal is invalid.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	if not is_finite(scale) or scale <= 0.0 or not is_finite(yaw) or not is_finite(habitat_score):
		return {"ok": false, "error_code": &"INVALID_VALUE", "reason": "Scale, yaw or habitat score is invalid.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	var expected_r := FoliageStreamer.PLANET_RADIUS + terrain_height
	if absf(pos.length() - expected_r) > SURFACE_TOLERANCE_M:
		return {"ok": false, "error_code": &"INVALID_SURFACE", "reason": "Position not snapped to terrain surface.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	var up := pos.normalized()
	var slope_deg := rad_to_deg(acos(clampf(terrain_normal.normalized().dot(up), -1.0, 1.0)))
	if slope_deg > HARD_MAX_SLOPE_DEG:
		return {"ok": false, "error_code": &"SLOPE_TOO_STEEP", "reason": "Slope exceeds hard cliff limit (65 deg).", "plant_id": -1, "snapped_pos": Vector3.ZERO}

	# Soft ecological checks (MAY be bypassed with force_god_override)
	var spec: Dictionary = manifest_plants[s_key]
	if not force_god_override:
		if slope_deg > float(spec.get("max_slope_deg", 45.0)):
			return {"ok": false, "error_code": &"SOFT_SLOPE_EXCEEDED", "reason": "Slope exceeds species preference.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
		if habitat_score < 0.35:
			return {"ok": false, "error_code": &"POOR_HABITAT", "reason": "Habitat suitability below 0.35.", "plant_id": -1, "snapped_pos": Vector3.ZERO}

	var cid := FoliageStreamer.dir_to_chunk_id(up)
	var pid := registry.next_player_plant_id(cid)
	if pid < 0:
		return {"ok": false, "error_code": &"CHUNK_FULL", "reason": "Player-placed ID limit reached for chunk.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	var snapped := up * expected_r
	var pflags := PlantRegistry.FLAG_PLAYER_PLACED | PlantRegistry.FLAG_MODIFIED
	if bool(spec.get("harvestable", false)):
		pflags |= PlantRegistry.FLAG_HARVESTABLE
	var slot := registry.add_record(pid, s_key, snapped, maxf(scale, 0.1), yaw, cid, pflags)
	if slot < 0:
		return {"ok": false, "error_code": &"PLACE_FAILED", "reason": "Registry rejected the plant record.", "plant_id": -1, "snapped_pos": Vector3.ZERO}
	return {"ok": true, "error_code": &"", "reason": "", "plant_id": pid, "snapped_pos": snapped}
