extends Node3D
## Places the walkable Adam Mountain Cavern on the verified spherical land surface.

const CAVE_SCRIPT = preload("res://scripts/procedural_cave.gd")
const CAVE_DIRECTION: Vector3 = Vector3(0.015, 0.362, 0.932)

var cave_world_position: Vector3 = Vector3.ZERO

func _ready() -> void:
	var direction := CAVE_DIRECTION.normalized()
	var region := WorldMath.get_land_region(direction)
	var elevation := WorldMath.get_elevation(direction)
	if region < 0 or elevation <= 0.0:
		push_error("Adam Mountain Cavern direction is not dry land; refusing invalid placement.")
		return
	var surface_radius := WorldMath.get_surface_radius(direction)
	var surface_position := direction * (surface_radius - 0.35)
	var up := SphericalGravity.get_up_vector(surface_position)
	var cave: Node3D = CAVE_SCRIPT.new()
	cave.name = "AdamsMountainCavern"
	cave.position = surface_position
	cave.basis = WorldMath.get_alignment_basis(up, 0.0)
	add_child(cave)
	cave_world_position = surface_position
	print("Adam Mountain Cavern placed: elevation %.2f m, land region %d, radius %.2f m." % [elevation, region, surface_radius])
