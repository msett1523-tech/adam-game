extends Node
## ADAM's bounded 30-acre island. Spherical coordinates are retained for stable gravity,
## but all playable land is one small island rather than a planet-spanning continent.

const PLANET_RADIUS: float = 1000.0
const TARGET_ISLAND_AREA_M2: float = 121405.0
const ISLAND_RADIUS_M: float = 196.5
const MAIN_CENTER: Vector3 = Vector3(0.0, 0.35, 0.94)
const CAVE_SURFACE_DIR: Vector3 = Vector3(0.0, 0.35, 0.94)
const CAVE_CLEAR_RADIUS_M: float = 0.0

enum VegetationBiome { OCEAN, BEACH, GRASSLAND, FOREST, FOOTHILL, MOUNTAIN, ALPINE }

var _ready_calibrated := false
var _island_center := Vector3.ZERO
var _east := Vector3.ZERO
var _north := Vector3.ZERO

func _ready() -> void:
	_island_center = MAIN_CENTER.normalized()
	var reference := Vector3.UP if absf(_island_center.y) < 0.9 else Vector3.RIGHT
	_east = _island_center.cross(reference).normalized()
	_north = _east.cross(_island_center).normalized()
	_ready_calibrated = true
	print("ADAM island calibrated: %.0f m² (%.2f acres)." % [TARGET_ISLAND_AREA_M2, TARGET_ISLAND_AREA_M2 / 4046.8564224])

func is_calibrated() -> bool:
	return _ready_calibrated

func get_main_continent_area_estimate_km2() -> float:
	return TARGET_ISLAND_AREA_M2 / 1000000.0

func get_island_area_m2() -> float:
	return TARGET_ISLAND_AREA_M2

func get_island_radius_m() -> float:
	return ISLAND_RADIUS_M

func get_land_region_center(_region: int) -> Vector3:
	return _island_center

func get_land_region_angular_radius(_region: int) -> float:
	return ISLAND_RADIUS_M / PLANET_RADIUS

func direction_at_local(x: float, z: float) -> Vector3:
	return (_island_center + _east * (x / PLANET_RADIUS) + _north * (z / PLANET_RADIUS)).normalized()

func get_local_coordinates(dir: Vector3) -> Vector2:
	var d := dir.normalized()
	var forward := d.dot(_island_center)
	if forward <= 0.0:
		return Vector2(1000000.0, 1000000.0)
	return Vector2(d.dot(_east) / forward * PLANET_RADIUS, d.dot(_north) / forward * PLANET_RADIUS)

func get_land_region(dir: Vector3) -> int:
	if not _ready_calibrated or not dir.is_finite() or dir.length_squared() < 0.000001:
		return -1
	var p := get_local_coordinates(dir)
	var angle := atan2(p.y, p.x)
	var edge_wobble := 1.0 + 0.025 * sin(angle * 3.0 + 0.4) + 0.012 * sin(angle * 7.0 - 1.1)
	return 0 if p.length() <= ISLAND_RADIUS_M * edge_wobble else -1

func _mountain_center() -> Vector2:
	# The mountain is deliberately near the eastern outer edge, never in the island centre.
	return Vector2(150.0, 0.0)

func get_elevation(dir: Vector3) -> float:
	var p := get_local_coordinates(dir)
	if get_land_region(dir) < 0:
		return 0.0
	var r := p.length()
	var angle := atan2(p.y, p.x)
	var rolling := 2.2 * sin(p.x * 0.035) * cos(p.y * 0.029) + 1.4 * sin(angle * 4.0 + r * 0.018)
	var coastal_lift := 1.2 + 2.0 * smoothstep(0.0, ISLAND_RADIUS_M, r)
	var mountain_dist := p.distance_to(_mountain_center())
	var mountain := 145.0 * exp(-pow(mountain_dist / 43.0, 2.0))
	var foothill := 18.0 * exp(-pow(mountain_dist / 78.0, 2.0))
	# Three shallow stream valleys cut from the outer mountain slope toward the coast.
	var stream_valley := 0.0
	for i in range(3):
		var a := 2.45 + float(i) * 0.85
		var start := _mountain_center() + Vector2(cos(a), sin(a)) * 18.0
		var end := Vector2(cos(a + 1.1), sin(a + 1.1)) * 188.0
		var ab := end - start
		var t := clampf((p - start).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var nearest := start + ab * t
		stream_valley += 3.2 * exp(-pow(p.distance_to(nearest) / 5.0, 2.0))
	return maxf(0.8, coastal_lift + rolling + foothill + mountain - stream_valley)

func get_surface_radius(dir: Vector3) -> float:
	return PLANET_RADIUS + get_elevation(dir)

func get_surface_normal(dir: Vector3) -> Vector3:
	var up := dir.normalized()
	var ref := Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT
	var tangent_a := up.cross(ref).normalized()
	var tangent_b := up.cross(tangent_a).normalized()
	var step_angle := 1.5 / PLANET_RADIUS
	var h_a := get_elevation((up + tangent_a * step_angle).normalized())
	var h_b := get_elevation((up - tangent_a * step_angle).normalized())
	var h_c := get_elevation((up + tangent_b * step_angle).normalized())
	var h_d := get_elevation((up - tangent_b * step_angle).normalized())
	return (up - tangent_a * ((h_a - h_b) / 3.0) - tangent_b * ((h_c - h_d) / 3.0)).normalized()

func get_moisture(dir: Vector3) -> float:
	var p := get_local_coordinates(dir)
	return clampf(0.52 + 0.22 * sin(p.x * 0.018) + 0.18 * cos(p.y * 0.021), 0.0, 1.0)

func get_vegetation_biome(dir: Vector3) -> int:
	if get_land_region(dir) < 0:
		return VegetationBiome.OCEAN
	var p := get_local_coordinates(dir)
	var e := get_elevation(dir)
	if p.length() > ISLAND_RADIUS_M - 17.0:
		return VegetationBiome.BEACH
	if e >= 145.0: return VegetationBiome.ALPINE
	if e >= 115.0: return VegetationBiome.MOUNTAIN
	if e >= 78.0: return VegetationBiome.FOOTHILL
	return VegetationBiome.FOREST if get_moisture(dir) >= 0.48 else VegetationBiome.GRASSLAND

func is_vegetation_suitable(dir: Vector3) -> bool:
	if get_land_region(dir) < 0 or is_inside_cave_clearance(dir):
		return false
	var e := get_elevation(dir)
	if e > 125.0:
		return false
	var p := get_local_coordinates(dir)
	# Keep a walkable coastal ring and stream corridors clear for paths and water.
	if p.length() > ISLAND_RADIUS_M - 4.0:
		return false
	for i in range(3):
		var a := -0.72 + float(i) * 0.72
		var start := _mountain_center() + Vector2(cos(a), sin(a)) * 18.0
		var end := Vector2(cos(a + 1.1), sin(a + 1.1)) * 188.0
		var ab := end - start
		var t := clampf((p - start).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		if p.distance_to(start + ab * t) < 4.5:
			return false
	return get_surface_normal(dir).dot(dir.normalized()) >= 0.78

func is_lowland_suitable(dir: Vector3) -> bool:
	return is_vegetation_suitable(dir) and get_local_coordinates(dir).length() < ISLAND_RADIUS_M - 18.0 and get_elevation(dir) <= 55.0

func is_inside_cave_clearance(_dir: Vector3) -> bool:
	return false

func get_alignment_basis(up_vector: Vector3, yaw: float = 0.0) -> Basis:
	var up := up_vector.normalized()
	var reference := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x_axis := reference.cross(up).normalized()
	var z_axis := x_axis.cross(up).normalized()
	return (Basis(up, yaw) * Basis(x_axis, up, z_axis)).orthonormalized()
