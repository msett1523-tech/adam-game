extends SceneTree
## Phase A Terrain Single-Source-of-Truth & Adam Grounding Validation Suite (Godot 4.3).
## Uses real SceneTree physics frames and NEVER mutates the live /root/WorldMath Autoload.

var _failures: int = 0

class UncalibratedStub extends Node:
	func is_calibrated() -> bool:
		return false
	func get_surface_radius(_dir: Vector3) -> float:
		return 30000.0

func _init() -> void:
	call_deferred("_run_all")

func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		print("PASS: %s" % label)
	else:
		_failures += 1
		push_error("FAIL: %s %s" % [label, detail])

func _geo_dist(a: Vector3, b: Vector3, radius: float) -> float:
	return a.normalized().angle_to(b.normalized()) * radius

func _dir_offset(center: Vector3, tangent: Vector3, dist_m: float, radius: float) -> Vector3:
	var ang: float = dist_m / radius
	return (center * cos(ang) + tangent * sin(ang)).normalized()

func _run_all() -> void:
	var wm: Node = root.get_node_or_null("WorldMath")
	_check(wm != null, "WorldMath Autoload present")
	if wm == null:
		quit(1)
		return

	# 1. Calibration readiness & SphericalGravity link
	_check(wm.has_method("is_calibrated") and bool(wm.call("is_calibrated")), "WorldMath calibrated")
	var R: float = float(wm.get("PLANET_RADIUS"))
	_check(absf(R - 30000.0) < 0.001, "WorldMath.PLANET_RADIUS == 30000.0")
	var area: float = float(wm.call("get_main_continent_area_estimate_km2"))
	_check(area >= 595.0 and area <= 605.0, "Main continent calibrated area in [595, 605] km2", "(got %.2f)" % area)

	var sg: Node = root.get_node_or_null("SphericalGravity")
	_check(sg != null and sg.has_method("has_world_math") and bool(sg.call("has_world_math")), "SphericalGravity links to WorldMath")
	if sg != null:
		_check(absf(float(sg.get("PLANET_RADIUS")) - R) < 0.001, "SphericalGravity.PLANET_RADIUS matches WorldMath")
		_check(absf(float(sg.get("SEA_LEVEL")) - R) < 0.001, "SphericalGravity.SEA_LEVEL matches WorldMath")

	# 2. Main continent
	var main_d: Vector3 = (wm.get("MAIN_CENTER") as Vector3).normalized()
	var main_e: float = float(wm.call("get_elevation", main_d))
	var main_r: float = float(wm.call("get_surface_radius", main_d))
	var main_n: Vector3 = wm.call("get_surface_normal", main_d)
	_check(int(wm.call("get_land_region", main_d)) == 0 and main_e > 0.0, "Main continent region 0 & elev > 0")
	_check(absf(main_r - (R + main_e)) < 0.0001, "Main continent surface_radius == R + elev")
	_check(main_n.is_normalized() and main_n.dot(main_d) > 0.0, "Main continent surface_normal valid")

	# 3. All 6 outer islands
	var island_dirs: Array[Vector3] = [
		Vector3(0.679788, 0.250380, 0.689346).normalized(),
		Vector3(-0.742816, -0.101056, 0.661825).normalized(),
		Vector3(0.221575, -0.619779, -0.752847).normalized(),
		Vector3(-0.551517, 0.519519, -0.652632).normalized(),
		Vector3(0.883703, -0.320613, -0.340993).normalized(),
		Vector3(-0.181957, 0.849893, -0.494544).normalized(),
	]
	for i in range(island_dirs.size()):
		var idir: Vector3 = island_dirs[i]
		var reg: int = int(wm.call("get_land_region", idir))
		var elev: float = float(wm.call("get_elevation", idir))
		_check(reg == i + 1 and elev > 0.0, "Island %d region=%d elev=%.2f" % [i + 1, reg, elev])

	# 4. Ocean antipode
	var ocean_d: Vector3 = Vector3(0.0, -0.35, -0.94).normalized()
	var dry_base_elevation: float = float(wm.call("get_elevation", ocean_d))
	var dry_base_radius: float = float(wm.call("get_surface_radius", ocean_d))
	_check(int(wm.call("get_land_region", ocean_d)) == -1 and absf(dry_base_elevation) < 0.0001 and absf(dry_base_radius - R) < 0.0001, "Ocean region has a dry solid base at reference radius")
	_check(not bool(wm.call("is_lowland_suitable", ocean_d)), "Ocean unsuitable for lowland")

	# 5. Exact geodesic cave clearance (0.0 m, 17.5 m, 18.5 m)
	var cave_c: Vector3 = (wm.get("CAVE_SURFACE_DIR") as Vector3).normalized()
	var ref_v: Vector3 = Vector3.UP if absf(cave_c.y) < 0.9 else Vector3.RIGHT
	var tangent_v: Vector3 = cave_c.cross(ref_v).normalized()
	var d_in: Vector3 = _dir_offset(cave_c, tangent_v, 17.5, R)
	var d_out: Vector3 = _dir_offset(cave_c, tangent_v, 18.5, R)
	_check(bool(wm.call("is_inside_cave_clearance", cave_c)) and not bool(wm.call("is_lowland_suitable", cave_c)), "Cave center inside clearance & unsuitable")
	_check(absf(_geo_dist(cave_c, d_in, R) - 17.5) <= 0.01 and bool(wm.call("is_inside_cave_clearance", d_in)), "Cave 17.5m inside clearance")
	_check(absf(_geo_dist(cave_c, d_out, R) - 18.5) <= 0.01 and not bool(wm.call("is_inside_cave_clearance", d_out)), "Cave 18.5m outside clearance")

	# 6. Cube-sphere seams & PlanetTerrain parity
	var planet_script: Script = load("res://scripts/planet_terrain.gd")
	var planet_node: Node3D = planet_script.new()
	root.add_child(planet_node)
	await process_frame
	var collision_chunks := 0
	for child in planet_node.get_children():
		if child is MeshInstance3D and child.get_child_count() > 0:
			for collision_child in child.get_children():
				if collision_child is StaticBody3D:
					collision_chunks += 1
	_check(collision_chunks > 0, "Terrain chunks have static collision bodies", "(got %d)" % collision_chunks)
	var seams: Array[Vector3] = [
		Vector3(1.0, 1.0, 0.0).normalized(),
		Vector3(0.0, 1.0, 1.0).normalized(),
		Vector3(1.0, 1.0, 1.0).normalized(),
	]
	for sdir in seams:
		var we: float = float(wm.call("get_elevation", sdir))
		var wr: float = float(wm.call("get_surface_radius", sdir))
		var wn: Vector3 = wm.call("get_surface_normal", sdir)
		var pe: float = float(planet_node.call("get_elevation", sdir))
		var pr: float = float(planet_node.call("get_surface_radius", sdir))
		var pn: Vector3 = planet_node.call("get_surface_normal", sdir)
		var basis: Basis = wm.call("get_alignment_basis", sdir, 0.5)
		_check(not is_nan(we) and absf(pe - we) < 0.0001 and absf(pr - wr) < 0.0001 and pn.is_equal_approx(wn) and basis.is_conformal(), "Seam parity & orthonormal basis")

	# 7. Real SceneTree physics-frame Adam spawn & sloped movement grounding
	var adam_scene: PackedScene = load("res://scenes/adam.tscn")
	var adam_node: CharacterBody3D = adam_scene.instantiate()
	adam_node.set("planet", planet_node)
	var slope_dir: Vector3 = _find_sloped_dir(wm, main_d, R)
	adam_node.position = slope_dir * (R + 500.0)
	root.add_child(adam_node)
	await physics_frame
	var spawn_dir: Vector3 = adam_node.call("get_surface_direction")
	var spawn_err: float = absf(adam_node.global_position.length() - float(wm.call("get_surface_radius", spawn_dir)))
	_check(spawn_err <= 0.2, "Adam spawn grounding <= 0.2m", "(err=%.4f)" % spawn_err)

	var start_dir: Vector3 = spawn_dir
	var start_elev: float = float(wm.call("get_elevation", start_dir))
	var slope_nrm: Vector3 = wm.call("get_surface_normal", start_dir)
	var uphill_tan: Vector3 = (slope_nrm - start_dir * slope_nrm.dot(start_dir)).normalized()
	if uphill_tan.length_squared() < 0.0001:
		_check(false, "Deterministic sloped direction has non-zero gradient")
	else:
		adam_node.call("set_intent", "Walking", (start_dir + uphill_tan * 0.35).normalized(), true)
	var max_move_err: float = 0.0
	for _f in range(90):
		await physics_frame
		var dest_dir: Vector3 = adam_node.call("get_surface_direction")
		var exp_r: float = float(wm.call("get_surface_radius", dest_dir))
		max_move_err = maxf(max_move_err, absf(adam_node.global_position.length() - exp_r))
	var end_dir: Vector3 = adam_node.call("get_surface_direction")
	var end_elev: float = float(wm.call("get_elevation", end_dir))
	var delta_elev: float = absf(end_elev - start_elev)
	var moved_distance: float = _geo_dist(start_dir, end_dir, R)
	_check(moved_distance > 5.0, "Adam moved > 5m along real physics frames", "(distance=%.4fm)" % moved_distance)
	_check(delta_elev > 0.25, "Adam traversed measurable elevation gradient > 0.25m", "(delta=%.4fm from %.3fm to %.3fm)" % [delta_elev, start_elev, end_elev])
	_check(max_move_err <= 0.05, "Adam destination-radius grounding <= 0.05m every frame", "(max_err=%.4f)" % max_move_err)

	# Defer MeshInstance3D teardown until the frame boundary. Godot 4.3's
	# headless Dummy RenderingServer has a known mesh-destruction issue (upstream #86806).
	adam_node.queue_free()
	planet_node.queue_free()
	await process_frame

	# 8. Isolated uncalibrated guard test (does NOT mutate /root/WorldMath)
	var guard_adam: CharacterBody3D = adam_scene.instantiate()
	var stub := UncalibratedStub.new()
	guard_adam.set("_world_math_override", stub)
	var fixed_pos: Vector3 = main_d * (R + 123.0)
	guard_adam.position = fixed_pos
	root.add_child(guard_adam)
	await physics_frame
	_check(guard_adam.global_position.is_equal_approx(fixed_pos) and not bool(guard_adam.get("moving")), "Uncalibrated guard halts Adam without flat-radius fallback")
	guard_adam.queue_free()
	stub.free()
	await process_frame

	# 9. Isolated non-finite (INF) radius guard test on Adam
	var inf_adam: CharacterBody3D = adam_scene.instantiate()
	var inf_stub := Node.new()
	var inf_script := GDScript.new()
	inf_script.source_code = "extends Node\nfunc is_calibrated() -> bool: return true\nfunc get_surface_radius(_d: Vector3) -> float: return INF\n"
	inf_script.reload()
	inf_stub.set_script(inf_script)
	inf_adam.set("_world_math_override", inf_stub)
	inf_adam.position = fixed_pos
	root.add_child(inf_adam)
	await physics_frame
	_check(inf_adam.global_position.is_finite() and inf_adam.global_position.is_equal_approx(fixed_pos) and not bool(inf_adam.get("moving")), "INF radius guard rejects non-finite radius safely")
	inf_adam.queue_free()
	inf_stub.free()
	await process_frame

	if _failures > 0:
		push_error("Phase A validation FAILED (%d failures)." % _failures)
		quit(1)
	else:
		print("ALL PHASE A CHECKS PASSED.")
		quit(0)

func _find_sloped_dir(wm: Node, center: Vector3, radius: float) -> Vector3:
	var ref_v: Vector3 = Vector3.UP if absf(center.y) < 0.9 else Vector3.RIGHT
	var tan_v: Vector3 = center.cross(ref_v).normalized()
	var best_dir: Vector3 = center
	var best_dot: float = 1.0
	for k in range(1, 25):
		var cand: Vector3 = _dir_offset(center, tan_v, float(k) * 120.0, radius)
		if int(wm.call("get_land_region", cand)) != 0 or bool(wm.call("is_inside_cave_clearance", cand)):
			continue
		var nrm: Vector3 = wm.call("get_surface_normal", cand)
		var d: float = nrm.dot(cand)
		if d < best_dot:
			best_dot = d
			best_dir = cand
	return best_dir
