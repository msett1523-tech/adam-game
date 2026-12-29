class_name PlantPatches
extends RefCounted
## Groups individually addressable PlantRegistry records into editable patches.
## Every group operation is all-or-nothing: one invalid plant rejects the whole edit.

const PATCH_SIZE: int = 10
const PATCH_RADIUS_M: float = 6.0
const MIN_SPACING_M: float = 1.6
const MIN_SCALE: float = 0.5
const MAX_SCALE: float = 1.5
const JITTER_M: float = 0.6
const MAX_PATCH_PLANTS: int = 30
const MAX_OFFSET_M: float = 50.0
const DEFAULT_MIX: Array[String] = ["canopy_tree", "canopy_tree", "fruit_tree", "tropical_bush", "tropical_bush", "wild_flower", "wild_flower", "grass_clump", "grass_clump", "grass_clump"]

var registry: PlantRegistry
var species: Dictionary
var world: Node
var patches: Dictionary = {}
var _next_patch_id: int = 1
var selected_patch_id: int = -1


func _init(p_registry: PlantRegistry, p_species: Dictionary, p_world: Node) -> void:
	registry = p_registry
	species = p_species
	world = p_world


## Returns &"" when a plant of this species may stand at this direction.
func check(species_id: String, dir: Vector3) -> StringName:
	if not _ready_to_edit():
		return &"NOT_READY"
	if not _valid_dir(dir):
		return &"INVALID_POSITION"
	if not species.has(species_id) or not species[species_id] is Dictionary:
		return &"INVALID_SPECIES"
	if world.is_inside_cave_clearance(dir):
		return &"CAVE_EXCLUSION"
	if world.get_land_region(dir) < 0:
		return &"OUT_OF_BOUNDS"
	if world.get_elevation(dir) <= 0.0:
		return &"UNDERWATER"
	var cos_slope := clampf(world.get_surface_normal(dir).dot(dir.normalized()), -1.0, 1.0)
	if rad_to_deg(acos(cos_slope)) > float(species[species_id].get("max_slope_deg", 45.0)):
		return &"SLOPE_TOO_STEEP"
	if not world.is_lowland_suitable(dir):
		return &"UNSUITABLE_BIOME"
	return &""


func create_patch(center: Vector3, seed_value: int) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	if not _valid_dir(center):
		return _fail(&"INVALID_POSITION")
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var layout: Array = []
	var attempts := 0
	while layout.size() < PATCH_SIZE and attempts < 500:
		attempts += 1
		var offset := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * PATCH_RADIUS_M
		if layout.any(func(p): return p.offset.distance_to(offset) < MIN_SPACING_M):
			continue
		layout.append({
			"species": DEFAULT_MIX[rng.randi() % DEFAULT_MIX.size()],
			"offset": offset,
			"scale": rng.randf_range(0.8, 1.2),
			"yaw": rng.randf() * TAU,
		})
	if layout.size() != PATCH_SIZE:
		return _fail(&"LAYOUT_FAILED")
	return paste(layout, center)


## Layout of a patch relative to its centre, for paste().
func copy(patch_id: int) -> Array:
	var out: Array = []
	if not _ready_to_edit() or _members(patch_id).is_empty():
		return out
	var center := get_center(patch_id)
	if not _valid_dir(center):
		return out
	var frame: Basis = world.get_alignment_basis(center)
	for pid in _members(patch_id):
		var info := registry.get_plant_info(pid)
		if info.is_empty():
			return []
		var rel: Vector3 = info.position.normalized() * world.PLANET_RADIUS - center * world.PLANET_RADIUS
		out.append({
			"species": info.species_id,
			"offset": Vector2(rel.dot(frame.x), rel.dot(frame.z)),
			"scale": info.scale,
			"yaw": info.yaw,
		})
	return out


## variation_seed < 0 keeps relative transforms exact; otherwise applies bounded variation.
func paste(layout: Array, center: Vector3, variation_seed: int = -1) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	if layout.is_empty():
		return _fail(&"EMPTY_PATCH")
	if not _valid_dir(center):
		return _fail(&"INVALID_POSITION")
	if not _valid_layout(layout):
		return _fail(&"INVALID_LAYOUT")
	var rng := RandomNumberGenerator.new()
	if variation_seed >= 0:
		rng.seed = variation_seed
	var turn := rng.randf() * TAU if variation_seed >= 0 else 0.0
	var planned: Array = []
	for p in layout:
		var item: Dictionary = p.duplicate(true)
		if variation_seed >= 0:
			item.offset = item.offset.rotated(turn) + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * JITTER_M
			item.scale = clampf(item.scale * rng.randf_range(0.9, 1.1), MIN_SCALE, MAX_SCALE)
			item.yaw += rng.randf_range(-0.6, 0.6) - turn
			if item.species in ["canopy_tree", "fruit_tree"] and rng.randf() < 0.15:
				item.species = "fruit_tree" if item.species == "canopy_tree" else "canopy_tree"
		item.dir = _offset_dir(center, item.offset)
		var error := check(item.species, item.dir)
		if error != &"":
			return _fail(error)
		planned.append(item)
	var before := registry.snapshot()
	var ids: Array = []
	for item in planned:
		var pid := _add(item.species, item.dir, item.scale, item.yaw)
		if pid < 0:
			registry.restore(before)
			return _fail(&"PLACE_FAILED")
		ids.append(pid)
	var patch_id := _next_patch_id
	_next_patch_id += 1
	patches[patch_id] = ids
	selected_patch_id = patch_id
	return {"ok": true, "error_code": &"", "patch_id": patch_id, "plant_ids": ids.duplicate()}


func duplicate_patch(patch_id: int, center: Vector3, variation_seed: int) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	var layout := copy(patch_id)
	if layout.is_empty():
		return _fail(&"NOT_FOUND")
	return paste(layout, center, variation_seed)


## Selection is patch-level: selecting one patch selects all its living plant records.
func select_patch(patch_id: int) -> bool:
	if not _ready_to_edit() or _members(patch_id).is_empty():
		return false
	selected_patch_id = patch_id
	return true


func clear_selection() -> void:
	selected_patch_id = -1


func copy_selected() -> Array:
	if selected_patch_id < 0:
		return []
	return copy(selected_patch_id)


func paste_selected(center: Vector3, variation_seed: int = -1) -> Dictionary:
	if selected_patch_id < 0:
		return _fail(&"NOT_FOUND")
	var layout := copy_selected()
	if layout.is_empty():
		return _fail(&"NOT_FOUND")
	return paste(layout, center, variation_seed)


func duplicate_selected(center: Vector3, variation_seed: int) -> Dictionary:
	return paste_selected(center, variation_seed)


func move_selected(center: Vector3) -> Dictionary:
	if selected_patch_id < 0:
		return _fail(&"NOT_FOUND")
	return move_patch(selected_patch_id, center)


func rotate_selected(angle: float) -> Dictionary:
	if selected_patch_id < 0:
		return _fail(&"NOT_FOUND")
	return rotate_patch(selected_patch_id, angle)


func delete_selected() -> Dictionary:
	if selected_patch_id < 0:
		return _fail(&"NOT_FOUND")
	return delete_patch(selected_patch_id)


## Vector3.ZERO when the patch does not exist.
func get_center(patch_id: int) -> Vector3:
	var members := _members(patch_id)
	if members.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for pid in members:
		var info := registry.get_plant_info(pid)
		if info.is_empty():
			continue
		sum += info.position.normalized()
	return sum.normalized()


func move_patch(patch_id: int, center: Vector3) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	var layout := copy(patch_id)
	if layout.is_empty():
		return _fail(&"NOT_FOUND")
	if not _valid_dir(center):
		return _fail(&"INVALID_POSITION")
	var targets: Array = []
	for p in layout:
		targets.append({"dir": _offset_dir(center, p.offset), "yaw": p.yaw})
	return _apply(_members(patch_id), targets)


func rotate_patch(patch_id: int, angle: float) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	var layout := copy(patch_id)
	if layout.is_empty():
		return _fail(&"NOT_FOUND")
	if not is_finite(angle):
		return _fail(&"INVALID_VALUE")
	var center := get_center(patch_id)
	var targets: Array = []
	for p in layout:
		targets.append({"dir": _offset_dir(center, p.offset.rotated(-angle)), "yaw": p.yaw + angle})
	return _apply(_members(patch_id), targets)


func move_plant(plant_id: int, dir: Vector3) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	if not _alive(plant_id):
		return _fail(&"NOT_FOUND")
	if not _valid_dir(dir):
		return _fail(&"INVALID_POSITION")
	return _apply([plant_id], [{"dir": dir.normalized(), "yaw": registry.get_plant_info(plant_id).yaw}])


func rotate_plant(plant_id: int, angle: float) -> bool:
	if not _ready_to_edit() or not _alive(plant_id) or not is_finite(angle):
		return false
	var info := registry.get_plant_info(plant_id)
	return registry.set_transform(plant_id, info.position, info.scale, info.yaw + angle, info.chunk_id)


func scale_plant(plant_id: int, scl: float) -> bool:
	if not _ready_to_edit() or not _alive(plant_id) or not is_finite(scl):
		return false
	var info := registry.get_plant_info(plant_id)
	return registry.set_transform(plant_id, info.position, clampf(scl, MIN_SCALE, MAX_SCALE), info.yaw, info.chunk_id)


func delete_plant(plant_id: int) -> bool:
	if not _ready_to_edit() or not _alive(plant_id) or not registry.mark_removed(plant_id):
		return false
	for patch_id in patches.keys():
		patches[patch_id].erase(plant_id)
		if patches[patch_id].is_empty():
			patches.erase(patch_id)
			if selected_patch_id == patch_id:
				selected_patch_id = -1
	return true


func delete_patch(patch_id: int) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	var ids := _members(patch_id)
	if ids.is_empty():
		return _fail(&"NOT_FOUND")
	var before := registry.snapshot()
	for plant_id in ids:
		if not registry.mark_removed(plant_id):
			registry.restore(before)
			return _fail(&"EDIT_FAILED")
	patches.erase(patch_id)
	if selected_patch_id == patch_id:
		selected_patch_id = -1
	return {"ok": true, "error_code": &""}


func add_plant(patch_id: int, species_id: String, dir: Vector3) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	if _members(patch_id).is_empty():
		return _fail(&"NOT_FOUND")
	if _members(patch_id).size() >= MAX_PATCH_PLANTS:
		return _fail(&"PATCH_FULL")
	var error := check(species_id, dir)
	if error != &"":
		return _fail(error)
	var before := registry.snapshot()
	var pid := _add(species_id, dir.normalized(), 1.0, 0.0)
	if pid < 0:
		registry.restore(before)
		return _fail(&"PLACE_FAILED")
	patches[patch_id].append(pid)
	return {"ok": true, "error_code": &"", "plant_id": pid}


func change_type(plant_id: int, species_id: String) -> Dictionary:
	if not _ready_to_edit():
		return _fail(&"NOT_READY")
	if not _alive(plant_id):
		return _fail(&"NOT_FOUND")
	var error := check(species_id, registry.get_plant_info(plant_id).position.normalized())
	if error != &"":
		return _fail(error)
	var before := registry.snapshot()
	if not registry.set_species(plant_id, species_id, bool(species[species_id].get("harvestable", false))):
		registry.restore(before)
		return _fail(&"EDIT_FAILED")
	return {"ok": true, "error_code": &""}


func _ready_to_edit() -> bool:
	if registry == null or not is_instance_valid(world):
		return false
	for method_name in ["get_elevation", "get_land_region", "get_surface_normal", "get_surface_radius", "is_inside_cave_clearance", "is_lowland_suitable", "get_alignment_basis"]:
		if not world.has_method(method_name):
			return false
	return world.get("_elevation_noise") != null


func _valid_dir(dir: Vector3) -> bool:
	return dir.is_finite() and not dir.is_zero_approx()


func _valid_layout(layout: Array) -> bool:
	if layout.is_empty() or layout.size() > MAX_PATCH_PLANTS:
		return false
	for p in layout:
		if not p is Dictionary or not p.get("species") is String or String(p.get("species", "")).is_empty() or not p.get("offset") is Vector2:
			return false
		if not p.offset.is_finite() or p.offset.length() > MAX_OFFSET_M:
			return false
		for key in ["scale", "yaw"]:
			if not (p.get(key) is float or p.get(key) is int) or not is_finite(float(p[key])):
				return false
		if p.scale < MIN_SCALE or p.scale > MAX_SCALE:
			return false
	return true


func _members(patch_id: int) -> Array:
	return patches.get(patch_id, []).filter(_alive)


func _alive(plant_id: int) -> bool:
	if registry == null or not registry.has_plant(plant_id):
		return false
	var info := registry.get_plant_info(plant_id)
	return not info.is_empty() and not bool(info.get("is_removed", false))


func _offset_dir(center: Vector3, offset: Vector2) -> Vector3:
	var up := center.normalized()
	var frame: Basis = world.get_alignment_basis(up)
	return (up * world.PLANET_RADIUS + frame.x * offset.x + frame.z * offset.y).normalized()


## -1 unless exactly one new record was stored.
func _add(species_id: String, dir: Vector3, scl: float, yaw: float) -> int:
	var height: float = world.get_elevation(dir)
	var count := registry.count()
	var res := PlantPlacer.validate_and_place(registry, species, StringName(species_id),
		dir * (world.PLANET_RADIUS + height), height, world.get_surface_normal(dir),
		scl, yaw, world.is_inside_cave_clearance(dir), false, 1.0)
	return int(res.plant_id) if res.ok and registry.count() == count + 1 else -1


func _apply(ids: Array, targets: Array) -> Dictionary:
	if ids.is_empty() or ids.size() != targets.size():
		return _fail(&"NOT_FOUND")
	for i in ids.size():
		if not _alive(ids[i]) or not targets[i] is Dictionary or not _valid_dir(targets[i].get("dir", Vector3.ZERO)):
			return _fail(&"INVALID_POSITION")
		var yaw_value: Variant = targets[i].get("yaw", NAN)
		if not (yaw_value is float or yaw_value is int) or not is_finite(float(yaw_value)):
			return _fail(&"INVALID_VALUE")
		var error := check(registry.get_plant_info(ids[i]).species_id, targets[i].dir)
		if error != &"":
			return _fail(error)
	var before := registry.snapshot()
	for i in ids.size():
		var dir: Vector3 = targets[i].dir
		var info := registry.get_plant_info(ids[i])
		if not registry.set_transform(ids[i], dir * world.get_surface_radius(dir),
				info.scale, targets[i].yaw, FoliageStreamer.dir_to_chunk_id(dir)):
			registry.restore(before)
			return _fail(&"EDIT_FAILED")
	return {"ok": true, "error_code": &""}


func _fail(code: StringName) -> Dictionary:
	return {"ok": false, "error_code": code}
