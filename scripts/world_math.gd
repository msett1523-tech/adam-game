extends Node
## Deterministic spherical world definition shared by terrain, vegetation and landmarks.
## Planet radius is fixed at 30 km. Main-continent area is calibrated to 600 km^2
## with a deterministic Fibonacci-sphere sample; six outer islands are separate land masks.

const PLANET_RADIUS: float = 30000.0
const TARGET_MAIN_CONTINENT_KM2: float = 600.0
const MAIN_CENTER: Vector3 = Vector3(0.0, 0.35, 0.94)
const CAVE_SURFACE_DIR: Vector3 = Vector3(0.015, 0.362, 0.932)
const CAVE_CLEAR_RADIUS_M: float = 18.0

enum VegetationBiome { OCEAN, BEACH, GRASSLAND, FOREST, FOOTHILL, MOUNTAIN, ALPINE }

var _continent_noise := FastNoiseLite.new()
var _elevation_noise := FastNoiseLite.new()
var _moisture_noise := FastNoiseLite.new()
var _main_edge_threshold: float = 0.0
var _main_continent_area_estimate_km2: float = 0.0
var _ready_calibrated: bool = false
var _island_dirs: Array[Vector3] = []

func _ready() -> void:
	_continent_noise.seed = 620261
	_continent_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_continent_noise.frequency = 0.85
	_continent_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_continent_noise.fractal_octaves = 3
	_elevation_noise.seed = 99173
	_elevation_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_elevation_noise.frequency = 0.00075
	_elevation_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_elevation_noise.fractal_octaves = 4
	_moisture_noise.seed = 1337
	_moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_moisture_noise.frequency = 0.00038
	_moisture_noise.fractal_octaves = 2
	_island_dirs = [
		_direction_from_degrees(14.5, 44.6),
		_direction_from_degrees(-5.8, -48.3),
		_direction_from_degrees(-38.3, 163.6),
		_direction_from_degrees(31.3, -139.8),
		_direction_from_degrees(-18.7, 111.1),
		_direction_from_degrees(58.2, -159.8),
	]
	_calibrate_main_continent()
	_ready_calibrated = true

func _direction_from_degrees(lat_deg: float, lon_deg: float) -> Vector3:
	var lat := deg_to_rad(lat_deg)
	var lon := deg_to_rad(lon_deg)
	return Vector3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon)).normalized()

func _main_score(dir: Vector3) -> float:
	var angle := MAIN_CENTER.normalized().angle_to(dir)
	var warp := _continent_noise.get_noise_3d(dir.x * 3.0, dir.y * 3.0, dir.z * 3.0) * 0.035
	return angle - warp

func _calibrate_main_continent() -> void:
	# Fibonacci sphere: deterministic equal-area samples; binary-search the 600 km^2 quantile.
	const SAMPLE_COUNT: int = 48000
	var scores := PackedFloat32Array()
	scores.resize(SAMPLE_COUNT)
	var golden_angle := PI * (3.0 - sqrt(5.0))
	for i in range(SAMPLE_COUNT):
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(SAMPLE_COUNT)
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var phi := golden_angle * float(i)
		var dir := Vector3(cos(phi) * r, y, sin(phi) * r)
		scores[i] = _main_score(dir)
	scores.sort()
	var target_fraction := TARGET_MAIN_CONTINENT_KM2 / (4.0 * PI * PLANET_RADIUS * PLANET_RADIUS / 1_000_000.0)
	var index := clampi(int(round(target_fraction * float(SAMPLE_COUNT))), 0, SAMPLE_COUNT - 1)
	_main_edge_threshold = scores[index]
	_main_continent_area_estimate_km2 = float(index + 1) / float(SAMPLE_COUNT) * (4.0 * PI * PLANET_RADIUS * PLANET_RADIUS / 1_000_000.0)
	print("Main continent calibrated area estimate: %.2f km2 (target %.2f km2)." % [_main_continent_area_estimate_km2, TARGET_MAIN_CONTINENT_KM2])

func is_calibrated() -> bool:
	return _ready_calibrated

func get_main_continent_area_estimate_km2() -> float:
	return _main_continent_area_estimate_km2

func is_inside_cave_clearance(dir: Vector3) -> bool:
	return CAVE_SURFACE_DIR.angle_to(dir.normalized()) * PLANET_RADIUS < CAVE_CLEAR_RADIUS_M

func _island_radius(index: int) -> float:
	return 0.082 + 0.012 * sin(float(index + 1) * 2.17)

func get_land_region_center(region: int) -> Vector3:
	if region == 0:
		return MAIN_CENTER.normalized()
	if region > 0 and region <= _island_dirs.size():
		return _island_dirs[region - 1]
	return Vector3.ZERO

func get_land_region_angular_radius(region: int) -> float:
	if region == 0:
		return maxf(_main_edge_threshold + 0.04, 0.01)
	if region > 0 and region <= _island_dirs.size():
		return _island_radius(region - 1)
	return 0.0

func get_land_region(dir: Vector3) -> int:
	var d := dir.normalized()
	if _main_score(d) <= _main_edge_threshold:
		return 0
	for i in range(_island_dirs.size()):
		var radius := _island_radius(i)
		if _island_dirs[i].angle_to(d) <= radius:
			return i + 1
	return -1

func get_elevation(dir: Vector3) -> float:
	var d := dir.normalized()
	var region := get_land_region(d)
	if region < 0:
		# Dry-world foundation: solid ground at the reference radius.
		# Water, when introduced, must be a separate overlay, never the terrain surface.
		return 0.0
	var p := d * PLANET_RADIUS
	var n := _elevation_noise.get_noise_3d(p.x, p.y, p.z)
	var detail := _continent_noise.get_noise_3d(d.x * 2.0, d.y * 2.0, d.z * 2.0)
	var edge_score := _main_edge_threshold - _main_score(d) if region == 0 else _island_radius(region - 1) - _island_dirs[region - 1].angle_to(d)
	var edge_fade := smoothstep(0.0, 0.035 if region == 0 else 0.012, edge_score)
	var lowland := 24.0 + n * 16.0 + detail * 8.0
	var hills := 72.0 + absf(n) * 48.0
	var height := lerpf(lowland, hills, clampf((n + 0.15) * 0.8, 0.0, 1.0))
	if region == 0:
		# A broad central mountain spine, with forested foothills and open coastal lowlands.
		var spine_lon := absf(d.x - MAIN_CENTER.x) + absf(d.z - MAIN_CENTER.z) * 0.08
		var spine := exp(-pow(spine_lon / 0.12, 2.0)) * exp(-pow((d.y - 0.36) / 0.40, 2.0))
		height += spine * (110.0 + maxf(n, 0.0) * 110.0)
	else:
		height = 18.0 + absf(n) * 92.0 + maxf(detail, 0.0) * 22.0
	return maxf(0.1, height * edge_fade)

func get_surface_radius(dir: Vector3) -> float:
	return PLANET_RADIUS + get_elevation(dir)

func get_surface_normal(dir: Vector3) -> Vector3:
	var up := dir.normalized()
	var ref := Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT
	var tangent_a := up.cross(ref).normalized()
	var tangent_b := up.cross(tangent_a).normalized()
	var step_angle := 8.0 / PLANET_RADIUS
	var h_a := get_elevation((up + tangent_a * step_angle).normalized())
	var h_b := get_elevation((up - tangent_a * step_angle).normalized())
	var h_c := get_elevation((up + tangent_b * step_angle).normalized())
	var h_d := get_elevation((up - tangent_b * step_angle).normalized())
	var slope_a := (h_a - h_b) / 16.0
	var slope_b := (h_c - h_d) / 16.0
	return (up - tangent_a * slope_a - tangent_b * slope_b).normalized()

func get_moisture(dir: Vector3) -> float:
	var d := dir.normalized()
	var p := d * PLANET_RADIUS
	return clampf(_moisture_noise.get_noise_3d(p.x, p.y, p.z) * 0.5 + 0.5, 0.0, 1.0)

func get_vegetation_biome(dir: Vector3) -> int:
	if not dir.is_finite() or dir.length_squared() < 0.000001:
		return VegetationBiome.OCEAN
	var d := dir.normalized()
	if get_land_region(d) < 0:
		return VegetationBiome.OCEAN
	var elevation := get_elevation(d)
	if elevation <= 0.0:
		return VegetationBiome.OCEAN
	if elevation < 10.0:
		return VegetationBiome.BEACH
	if elevation < 85.0:
		return VegetationBiome.FOREST if get_moisture(d) >= 0.55 else VegetationBiome.GRASSLAND
	if elevation < 165.0:
		return VegetationBiome.FOOTHILL
	if elevation < 235.0:
		return VegetationBiome.MOUNTAIN
	return VegetationBiome.ALPINE

func is_vegetation_suitable(dir: Vector3) -> bool:
	if not _ready_calibrated or not dir.is_finite() or dir.length_squared() < 0.000001:
		return false
	var d := dir.normalized()
	var biome := get_vegetation_biome(d)
	if biome == VegetationBiome.OCEAN or biome == VegetationBiome.ALPINE:
		return false
	if is_inside_cave_clearance(d):
		return false
	var elevation := get_elevation(d)
	if elevation > 190.0:
		return false
	var normal := get_surface_normal(d)
	var minimum_radial_alignment := 0.94
	if biome == VegetationBiome.BEACH:
		minimum_radial_alignment = 0.90
	elif biome == VegetationBiome.FOOTHILL:
		minimum_radial_alignment = 0.975
	elif biome == VegetationBiome.MOUNTAIN:
		minimum_radial_alignment = 0.985
	return normal.is_finite() and normal.dot(d) >= minimum_radial_alignment

func is_lowland_suitable(dir: Vector3) -> bool:
	var d := dir.normalized()
	if get_land_region(d) < 0 or is_inside_cave_clearance(d):
		return false
	var elevation := get_elevation(d)
	if elevation < 10.0 or elevation > 85.0:
		return false
	var normal := get_surface_normal(d)
	return normal.dot(d) >= 0.94

func get_alignment_basis(up_vector: Vector3, yaw: float = 0.0) -> Basis:
	var up := up_vector.normalized()
	var reference := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x_axis := reference.cross(up).normalized()
	var z_axis := x_axis.cross(up).normalized()
	var aligned := Basis(x_axis, up, z_axis)
	return (Basis(up, yaw) * aligned).orthonormalized()
