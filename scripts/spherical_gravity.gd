extends Node
## Shared spherical gravity and alignment helper for Planet ADAM.
## Planet center is always (0, 0, 0).

const PLANET_RADIUS: float = 6910.0  # ~600 km^2 surface area (Yangon scale)
const SEA_LEVEL: float = 6910.0
const GRAVITY_STRENGTH: float = 9.81

func get_up_vector(world_pos: Vector3) -> Vector3:
	if world_pos.length_squared() < 0.0001:
		return Vector3.UP
	return world_pos.normalized()

func get_gravity_vector(world_pos: Vector3) -> Vector3:
	return -get_up_vector(world_pos) * GRAVITY_STRENGTH

func get_altitude(world_pos: Vector3) -> float:
	return world_pos.length() - SEA_LEVEL

func align_basis_to_up(current_basis: Basis, target_up: Vector3, weight: float = 1.0) -> Basis:
	var current_up: Vector3 = current_basis.y.normalized()
	var axis: Vector3 = current_up.cross(target_up)
	if axis.length_squared() < 1e-6:
		return current_basis
	var angle: float = current_up.angle_to(target_up) * clampf(weight, 0.0, 1.0)
	var rot := Basis(axis.normalized(), angle)
	return (rot * current_basis).orthonormalized()
