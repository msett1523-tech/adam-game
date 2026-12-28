extends Node
## Geodesic exclusion zones shared by natural vegetation and future world systems.
## Roads, trails, settlements and gameplay areas register zones here; no caller needs
## to duplicate spherical-distance math.

signal zones_changed

var _zones: Dictionary = {}

func register_zone(zone_id: String, category: String, center_direction: Vector3, radius_m: float) -> bool:
	var clean_id := zone_id.strip_edges()
	var clean_category := category.strip_edges().to_lower()
	if clean_id.is_empty() or clean_category.is_empty():
		push_warning("VegetationExclusions: zone id and category must be non-empty.")
		return false
	if not center_direction.is_finite() or center_direction.length_squared() < 0.000001:
		push_warning("VegetationExclusions: refusing invalid zone direction.")
		return false
	if not is_finite(radius_m) or radius_m <= 0.0:
		push_warning("VegetationExclusions: refusing invalid zone radius.")
		return false
	_zones[clean_id] = {
		"category": clean_category,
		"direction": center_direction.normalized(),
		"radius_m": radius_m
	}
	zones_changed.emit()
	return true

func unregister_zone(zone_id: String) -> bool:
	var removed: bool = _zones.erase(zone_id.strip_edges())
	if removed:
		zones_changed.emit()
	return removed

func clear_category(category: String) -> void:
	var target := category.strip_edges().to_lower()
	var changed := false
	for zone_id in _zones.keys():
		if String(_zones[zone_id].category) == target:
			_zones.erase(zone_id)
			changed = true
	if changed:
		zones_changed.emit()

func is_excluded(direction: Vector3, margin_m: float = 0.0) -> bool:
	if not direction.is_finite() or direction.length_squared() < 0.000001:
		return true
	if not is_finite(margin_m) or margin_m < 0.0:
		return true
	var world_math := get_node_or_null("/root/WorldMath")
	if world_math == null or not world_math.has_method("is_calibrated") or not bool(world_math.call("is_calibrated")):
		return true
	var normalized := direction.normalized()
	if bool(world_math.call("is_inside_cave_clearance", normalized)):
		return true
	var planet_radius := float(world_math.get("PLANET_RADIUS"))
	if not is_finite(planet_radius) or planet_radius <= 0.0:
		return true
	for zone in _zones.values():
		var center: Vector3 = zone.direction
		var exclusion_radius := float(zone.radius_m) + margin_m
		if normalized.angle_to(center) * planet_radius <= exclusion_radius:
			return true
	return false

func get_zone_count() -> int:
	return _zones.size()

func has_zone(zone_id: String) -> bool:
	return _zones.has(zone_id.strip_edges())
