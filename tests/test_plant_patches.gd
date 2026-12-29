## Atomic rollback, invalid-input, cross-chunk persistence and cleanup regression coverage.
extends SceneTree

var failed := 0

class FailingRegistry extends PlantRegistry:
	var mode := ""
	var after := 0

	func _trip(kind: String) -> bool:
		if mode != kind:
			return false
		after -= 1
		return after < 0

	func set_transform(plant_id: int, pos: Vector3, scl: float, yaw: float, cid: int) -> bool:
		return false if _trip("move") else super(plant_id, pos, scl, yaw, cid)

	func set_species(plant_id: int, species_id: String, harvestable: bool) -> bool:
		return false if _trip("type") else super(plant_id, species_id, harvestable)

	func mark_removed(plant_id: int) -> bool:
		return false if _trip("remove") else super(plant_id)

	func next_player_plant_id(cid: int) -> int:
		return -1 if _trip("id") else super(cid)

	func add_record(plant_id: int, species_id: String, pos: Vector3, scl: float, yaw: float, cid: int, p_flags: int = 0, growth: int = 2, hp: float = 1.0, age_s: float = 0.0) -> int:
		return -1 if _trip("record") else super(plant_id, species_id, pos, scl, yaw, cid, p_flags, growth, hp, age_s)


func state(p) -> Array:
	return [p.registry.snapshot(), p.patches.duplicate(true), p.selected_patch_id]


func chunks_ok(reg: PlantRegistry) -> bool:
	var seen := 0
	for cid in reg._chunk_to_slots:
		for slot in reg.get_chunk_slots(cid):
			seen += 1
			if reg.chunk_ids[slot] != cid or FoliageStreamer.dir_to_chunk_id(reg.positions[slot].normalized()) != cid:
				return false
	return seen == reg.count()


func robustness(Patches, world: Node, species: Dictionary, sites: Array) -> void:
	var p = Patches.new(FailingRegistry.new(), species, world)
	var a: Dictionary = p.create_patch(sites[0], 1)
	var pid: int = a.plant_ids[0]
	expect(a.ok and p.selected_patch_id == a.patch_id, "new patch is selected as one group")
	expect(p.copy_selected().size() == 10, "copy selected copies every living member")
	var selected_paste: Dictionary = p.paste_selected(sites[1])
	expect(selected_paste.ok and p.selected_patch_id == selected_paste.patch_id, "paste selected cluster")
	expect(p.move_selected(sites[2]).ok and p.rotate_selected(0.2).ok, "move and rotate selected cluster")
	p.select_patch(a.patch_id)
	var selected_before: int = p.selected_patch_id
	expect(not p.select_patch(999) and p.selected_patch_id == selected_before, "invalid selection preserves current selection")

	# Failure injected after some plants were already written.
	for case in [["move", "move"], ["move", "rotate"], ["id", "paste"], ["record", "paste"], ["id", "add"], ["type", "type"], ["remove", "delete"]]:
		var before := state(p)
		p.registry.mode = case[0]
		p.registry.after = 4 if case[1] in ["move", "rotate", "paste", "delete"] else 0
		var result: Dictionary
		match case[1]:
			"move": result = p.move_patch(a.patch_id, sites[1])
			"rotate": result = p.rotate_patch(a.patch_id, 1.0)
			"paste": result = p.paste(p.copy(a.patch_id), sites[1])
			"add": result = p.add_plant(a.patch_id, "fruit_tree", sites[0])
			"type": result = p.change_type(pid, "wild_flower")
			"delete": result = p.delete_patch(a.patch_id)
		p.registry.mode = ""
		var wanted := &"PLACE_FAILED" if case[1] in ["paste", "add"] else &"EDIT_FAILED"
		expect(not result.ok and result.error_code == wanted, "injection reached: %s %s (got %s)" % [case[0], case[1], result.get("error_code")])
		expect(state(p) == before, "rollback: %s %s" % case)
		p.registry.restore(before[0])
		p.patches = before[1].duplicate(true)

	# Successful whole-patch deletion removes every member and clears selection.
	var doomed: Dictionary = p.create_patch(sites[2], 33)
	expect(doomed.ok and p.select_patch(doomed.patch_id), "select patch for group deletion")
	var deleted: Dictionary = p.delete_selected()
	expect(deleted.ok and p.selected_patch_id == -1 and p.copy(doomed.patch_id).is_empty(), "delete selected patch as a group")
	var all_removed := true
	for removed_id in doomed.plant_ids:
		all_removed = all_removed and bool(p.registry.get_plant_info(removed_id).is_removed)
	expect(all_removed, "group deletion tombstones every member")

	# Malformed input changes nothing and never crashes.
	var before := state(p)
	var bad: Array[Vector3] = [Vector3.ZERO, Vector3(NAN, 0, 1), Vector3(INF, 0, 0)]
	for v in bad:
		expect(not p.create_patch(v, 1).ok and not p.paste(p.copy(a.patch_id), v).ok, "bad centre")
		expect(not p.move_patch(a.patch_id, v).ok and not p.move_plant(pid, v).ok, "bad move")
		expect(not p.add_plant(a.patch_id, "fruit_tree", v).ok, "bad add")
	for x in [NAN, INF]:
		expect(not p.rotate_patch(a.patch_id, x).ok and not p.rotate_plant(pid, x) and not p.scale_plant(pid, x), "bad number")
	var good: Array = p.copy(a.patch_id)
	var good_item: Dictionary = good[0]
	var layouts: Array = [[5], [{}]]
	for change in [["offset", Vector2(NAN, 0)], ["offset", "x"], ["scale", -1.0], ["scale", NAN], ["yaw", INF], ["species", 3]]:
		var item := good_item.duplicate()
		item[change[0]] = change[1]
		layouts.append([good_item, item])
	for layout in layouts:
		expect(p.paste(layout, sites[1]).error_code == &"INVALID_LAYOUT", "bad layout %s" % str(layout))
	expect(not p.change_type(pid, "nope").ok and not p.move_patch(99, sites[1]).ok, "unknown species or patch")
	expect(p.copy(99).is_empty() and p.get_center(99) == Vector3.ZERO, "unknown patch is empty")
	expect(not p.registry.set_transform(pid, sites[0] * 30050.0, 1.0, 0.0, -1), "wrong chunk id refused")
	expect(state(p) == before, "bad input left state unchanged")
	expect(Patches.new(PlantRegistry.new(), species, null).create_patch(sites[0], 1).error_code == &"NOT_READY", "null world")

	# A plant removed elsewhere drops out of group operations.
	p.registry.mark_removed(a.plant_ids[1])
	expect(p.copy(a.patch_id).size() == 9 and p.move_patch(a.patch_id, sites[1]).ok, "externally removed member")
	expect(chunks_ok(p.registry), "chunk mapping after move")

	# Move far enough to change chunk, change type, save, and load over the old records.
	var reg := PlantRegistry.new()
	var s = Patches.new(reg, species, world)
	s.create_patch(sites[0], 1)
	var old := reg.snapshot()
	var moved: int = s.patches[1][0]
	expect(s.change_type(moved, "wild_flower").ok and s.move_patch(1, sites[2]).ok, "edit before save")
	expect(reg.save_deltas("user://test_patches.bin").ok, "save")
	var expected := reg.get_plant_info(moved)
	reg.restore(old)
	var fresh := PlantRegistry.new()
	for target in [reg, fresh]:
		expect(target.load_deltas("user://test_patches.bin").ok, "load")
		var got: Dictionary = target.get_plant_info(moved)
		expect(got.species_id == "wild_flower" and got.position == expected.position and got.chunk_id == expected.chunk_id, "type, position, chunk survive load")
		expect(chunks_ok(target), "chunk mapping after load")

	# Capacity hints must not manufacture records; species indices must stay byte-safe.
	var capacity_test := PlantRegistry.new()
	capacity_test.reserve(100000)
	expect(capacity_test.count() == 0, "reserve does not create fake records")
	for i in 256:
		expect(capacity_test.register_species("species_%d" % i) == i, "species index %d" % i)
	expect(capacity_test.register_species("species_overflow") == -1, "species byte limit enforced")

	print("RESULT: PASS" if failed == 0 else "RESULT: FAIL (%d failed)" % failed)
	quit(0 if failed == 0 else 1)


class SteepWorld extends "res://scripts/world_math.gd":
	func get_surface_normal(dir: Vector3) -> Vector3:
		var up := dir.normalized()
		return up.rotated(up.cross(Vector3.UP).normalized(), deg_to_rad(60.0))


func expect(cond: bool, label: String) -> void:
	if not cond:
		failed += 1
		print("  FAIL " + label)


func offsets_match(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i].offset.distance_to(b[i].offset) > 0.1 or a[i].species != b[i].species or absf(a[i].scale - b[i].scale) > 0.001 or absf(angle_difference(a[i].yaw, b[i].yaw)) > 0.01:
			return false
	return true


func _init() -> void:
	var world: Node = load("res://scripts/world_math.gd").new()
	world._ready()
	var species: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/asset_manifest.json")).plants
	var Patches = load("res://scripts/world/plant_patches.gd")
	var p = Patches.new(PlantRegistry.new(), species, world)

	# Find two open lowland sites far from the cave.
	var sites: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 20000:
		var d: Vector3 = (world.MAIN_CENTER.normalized() + Vector3(rng.randf_range(-0.1, 0.1), rng.randf_range(-0.1, 0.1), rng.randf_range(-0.1, 0.1))).normalized()
		if p.create_patch(d, 1).ok:
			sites.append(d)
			if sites.size() == 3:
				break
	expect(sites.size() == 3, "found valid sites")
	p = Patches.new(PlantRegistry.new(), species, world)

	# Registry baseline integrity tests.
	var reserve_probe := PlantRegistry.new()
	reserve_probe.reserve(100000)
	expect(reserve_probe.count() == 0, "reserve keeps logical count at zero")
	for i in 256:
		expect(reserve_probe.register_species("species_%d" % i) == i, "species byte index %d" % i)
	expect(reserve_probe.register_species("species_overflow") == -1, "species index overflow rejected")

	var a: Dictionary = p.create_patch(sites[0], 1)
	expect(a.ok and a.plant_ids.size() == 10, "patch has 10 plants")
	var unique := {}
	for pid in a.plant_ids:
		unique[pid] = true
	expect(unique.size() == 10, "plant ids are unique")
	expect(p.select_patch(a.patch_id) and p.duplicate_selected(sites[2], 17).ok, "duplicate selected patch as a group")
	expect(p.selected_patch_id != a.patch_id and p.copy_selected().size() == 10, "duplicated patch becomes selected")
	p.select_patch(a.patch_id)
	var other = Patches.new(PlantRegistry.new(), species, world)
	other.create_patch(sites[0], 1)
	expect(other.copy(1) == p.copy(1), "same seed gives same patch")

	var exact: Dictionary = p.paste(p.copy(a.patch_id), sites[1])
	expect(exact.ok and offsets_match(p.copy(a.patch_id), p.copy(exact.patch_id)), "paste keeps relative transforms")
	var original: Array = p.copy(a.patch_id)
	var varied: Dictionary = p.duplicate_patch(a.patch_id, sites[2], 9)
	expect(varied.ok and not offsets_match(p.copy(a.patch_id), p.copy(varied.patch_id)), "duplicate varies")
	expect(p.copy(a.patch_id) == original, "variation leaves the original alone")

	var before: Array = p.copy(a.patch_id)
	expect(p.rotate_patch(a.patch_id, PI).ok, "rotate")
	var after: Array = p.copy(a.patch_id)
	expect(after[0].offset.distance_to(-before[0].offset) < 0.1, "rotate by PI mirrors offsets")
	expect(p.move_patch(a.patch_id, sites[1]).ok and p.get_center(a.patch_id).angle_to(sites[1]) * 30000.0 < 0.2, "move")

	var pid: int = a.plant_ids[0]
	var neighbour: Vector3 = p.registry.get_plant_info(a.plant_ids[1]).position
	expect(p.scale_plant(pid, 9.0) and is_equal_approx(p.registry.get_plant_info(pid).scale, 1.5), "scale is clamped")
	expect(p.rotate_plant(pid, 0.5), "rotate one plant")
	expect(p.change_type(pid, "wild_flower").ok and p.registry.get_plant_info(pid).species_id == "wild_flower", "change type")
	expect(p.move_plant(pid, sites[2]).ok, "move one plant")
	expect(p.registry.get_plant_info(a.plant_ids[1]).position == neighbour, "single edits leave others alone")
	expect(p.delete_plant(pid) and p.patches[a.patch_id].size() == 9, "delete")
	expect(not p.scale_plant(pid, 1.0), "deleted plant cannot be edited")
	expect(p.add_plant(a.patch_id, "fruit_tree", sites[1]).ok and p.patches[a.patch_id].size() == 10, "add")

	var center_before: Vector3 = p.get_center(a.patch_id)
	expect(p.move_patch(a.patch_id, world.CAVE_SURFACE_DIR.normalized()).error_code == &"CAVE_EXCLUSION", "cave rejected")
	expect(p.get_center(a.patch_id) == center_before, "rejected move changes nothing")
	var count: int = p.registry.count()
	expect(p.paste(p.copy(a.patch_id), -world.MAIN_CENTER.normalized()).error_code == &"OUT_OF_BOUNDS", "off-land rejected")
	expect(p.registry.count() == count, "rejected paste adds nothing")
	var steep := SteepWorld.new()
	steep._ready()
	expect(Patches.new(PlantRegistry.new(), species, steep).check("canopy_tree", sites[0]) == &"SLOPE_TOO_STEEP", "slope rejected")

	robustness(Patches, world, species, sites)
	steep.free()
	world.free()

	print("RESULT: PASS" if failed == 0 else "RESULT: FAIL (%d failed)" % failed)
	quit(0 if failed == 0 else 1)
