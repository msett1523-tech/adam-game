extends Node
## Shared spherical gravity and alignment helper for Planet ADAM.
## Planet center is always (0, 0, 0).
## Radius and sea level are resolved lazily from the mandatory /root/WorldMath Autoload.

const GRAVITY_STRENGTH: float = 9.81

var _missing_world_math_logged: bool = false
var _uncalibrated_world_math_logged: bool = false
var _invalid_radius_logged: bool = false

var PLANET_RADIUS: float:
	get:
		return _get_world_math_radius()

var SEA_LEVEL: float:
	get:
		return _get_world_math_radius()

func has_world_math() -> bool:
	var wm: Node = get_node_or_null("/root/WorldMath")
	if wm == null or not ("PLANET_RADIUS" in wm):
		return false
	if not wm.has_method("is_calibrated") or not bool(wm.call("is_calibrated")):
		return false
	var raw_r: Variant = wm.get("PLANET_RADIUS")
	if not (raw_r is float or raw_r is int):
		return false
	var r: float = float(raw_r)
	return is_finite(r) and r > 0.0

func _get_world_math_radius() -> float:
	var wm: Node = get_node_or_null("/root/WorldMath")
	if wm == null or not ("PLANET_RADIUS" in wm):
		if not _missing_world_math_logged:
			_missing_world_math_logged = true
			push_error("SphericalGravity: mandatory /root/WorldMath Autoload is missing.")
		return NAN
	if not wm.has_method("is_calibrated") or not bool(wm.call("is_calibrated")):
		if not _uncalibrated_world_math_logged:
			_uncalibrated_world_math_logged = true
			push_error("SphericalGravity: /root/WorldMath is not calibrated.")
		return NAN
	var raw_r: Variant = wm.get("PLANET_RADIUS")
	if not (raw_r is float or raw_r is int):
		if not _invalid_radius_logged:
			_invalid_radius_logged = true
			push_error("SphericalGravity: WorldMath.PLANET_RADIUS is not numeric.")
		return NAN
	var r: float = float(raw_r)
	if not is_finite(r) or r <= 0.0:
		if not _invalid_radius_logged:
			_invalid_radius_logged = true
			push_error("SphericalGravity: WorldMath.PLANET_RADIUS is non-finite or <= 0.0.")
		return NAN
	return r

func get_up_vector(world_pos: Vector3) -> Vector3:
	if world_pos.length_squared() < 0.0001:
		return Vector3.UP
	return world_pos.normalized()

func get_gravity_vector(world_pos: Vector3) -> Vector3:
	return -get_up_vector(world_pos) * GRAVITY_STRENGTH

func get_altitude(world_pos: Vector3) -> float:
	var sea_r: float = SEA_LEVEL
	if not is_finite(sea_r) or sea_r <= 0.0:
		return NAN
	var pos_len: float = world_pos.length()
	if not is_finite(pos_len):
		return NAN
	return pos_len - sea_r

func align_basis_to_up(current_basis: Basis, target_up: Vector3, weight: float = 1.0) -> Basis:
	var current_up: Vector3 = current_basis.y.normalized()
	var axis: Vector3 = current_up.cross(target_up)
	if axis.length_squared() < 1e-6:
		return current_basis
	var angle: float = current_up.angle_to(target_up) * clampf(weight, 0.0, 1.0)
	var rot := Basis(axis.normalized(), angle)
	return (rot * current_basis).orthonormalized()
