extends Node3D
## Owns the live editable plant-patch session and renders registry records in-game.
## Patch edits are reflected in dedicated MultiMeshes and saved under user://.

const REGISTRY_SAVE := "user://adam_plant_deltas.bin"
const PATCH_META_SAVE := "user://adam_plant_patches.json"

@export var camera_rig: Node3D
@export var natural_vegetation: Node3D

var registry: PlantRegistry
var patch_editor: PlantPatches
var _clipboard: Array = []
var _visuals: Dictionary = {}
var _meshes: Dictionary = {}
var _manifest: Dictionary = {}
var _status := "Plant editor ready"
var _save_timer := 0.0

func _ready() -> void:
	var manifest_data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/asset_manifest.json"))
	if not manifest_data is Dictionary or not manifest_data.get("plants") is Dictionary:
		push_error("PlantPatchRuntime: plant manifest is missing or invalid.")
		_status = "Plant manifest error"
		return
	_manifest = manifest_data.plants
	registry = PlantRegistry.new()
	patch_editor = PlantPatches.new(registry, _manifest, WorldMath)
	_build_meshes()
	_create_visual_nodes()
	_load_session()
	_refresh_visuals()
	print("PlantPatchRuntime ready. Loaded %d editable plant records." % registry.count())

func _build_meshes() -> void:
	var helper_script: Script = load("res://scripts/natural_vegetation.gd")
	var helper: Node = helper_script.new()
	_meshes["canopy_tree"] = helper.call("_make_forest_mesh")
	_meshes["fruit_tree"] = helper.call("_make_forest_mesh")
	_meshes["tropical_bush"] = helper.call("_make_bush_mesh")
	_meshes["toxic_berry_bush"] = helper.call("_make_bush_mesh")
	_meshes["grass_clump"] = helper.call("_make_grass_mesh")
	_meshes["wild_flower"] = _make_flower_mesh()
	helper.free()
	for species_id in _meshes.keys():
		var source: Variant = _meshes[species_id]
		if not source is Mesh or source.get_surface_count() <= 0:
			var fallback := SphereMesh.new()
			fallback.radius = 1.0 if species_id in ["canopy_tree", "fruit_tree"] else 0.55
			fallback.height = fallback.radius * 2.0
			fallback.radial_segments = 8
			fallback.rings = 5
			_meshes[species_id] = fallback
			push_warning("PlantPatchRuntime: using fallback mesh for %s." % species_id)

func _make_flower_mesh() -> Mesh:
	var root := ArrayMesh.new()
	var stem := CylinderMesh.new()
	stem.top_radius = 0.018
	stem.bottom_radius = 0.025
	stem.height = 0.38
	stem.radial_segments = 5
	var stem_arrays := stem.get_mesh_arrays()
	var stem_vertices: PackedVector3Array = stem_arrays[Mesh.ARRAY_VERTEX]
	for i in range(stem_vertices.size()):
		stem_vertices[i].y += 0.19
	stem_arrays[Mesh.ARRAY_VERTEX] = stem_vertices
	root.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, stem_arrays)
	var stem_mat := StandardMaterial3D.new()
	stem_mat.albedo_color = Color(0.20, 0.36, 0.12)
	root.surface_set_material(0, stem_mat)
	var petal_mat := StandardMaterial3D.new()
	petal_mat.albedo_color = Color(0.88, 0.70, 0.28)
	for i in range(5):
		var petal := SphereMesh.new()
		petal.radius = 0.095
		petal.height = 0.12
		petal.radial_segments = 6
		petal.rings = 4
		var arrays := petal.get_mesh_arrays()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var angle := TAU * float(i) / 5.0
		for j in range(vertices.size()):
			vertices[j] = Vector3(vertices[j].x * 0.8, vertices[j].y * 0.7, vertices[j].z * 0.8) + Vector3(cos(angle) * 0.12, 0.37, sin(angle) * 0.12)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var surface := root.get_surface_count()
		root.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		root.surface_set_material(surface, petal_mat)
	return root

func _create_visual_nodes() -> void:
	for species_id in _meshes:
		var instance := MultiMeshInstance3D.new()
		instance.name = "Editable_" + String(species_id)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(instance)
		_visuals[species_id] = instance

func _view_direction() -> Vector3:
	if camera_rig != null:
		var raw: Variant = camera_rig.get("_target_dir")
		if raw is Vector3 and raw.is_finite() and not raw.is_zero_approx():
			return raw.normalized()
	if WorldMath.MAIN_CENTER.length_squared() > 0.1:
		return WorldMath.MAIN_CENTER.normalized()
	return Vector3.UP

func create_patch() -> Dictionary:
	if patch_editor == null:
		return _set_status_error("Plant editor is not ready")
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Time.get_unix_time_from_system())
	var origin := _view_direction()
	var reference := Vector3.UP if absf(origin.y) < 0.9 else Vector3.RIGHT
	var tangent_a := origin.cross(reference).normalized()
	var tangent_b := origin.cross(tangent_a).normalized()
	var max_angle := float(WorldMath.get_land_region_angular_radius(0))
	var result: Dictionary = {"ok": false, "error_code": &"NO_VALID_SITE"}
	for attempt in 512:
		var azimuth := rng.randf_range(0.0, TAU)
		var angle := acos(lerpf(1.0, cos(max_angle), rng.randf()))
		var tangent := tangent_a * cos(azimuth) + tangent_b * sin(azimuth)
		var candidate := (origin * cos(angle) + tangent * sin(angle)).normalized()
		if WorldMath.get_land_region(candidate) != 0 or not WorldMath.is_lowland_suitable(candidate):
			continue
		result = patch_editor.create_patch(candidate, rng.randi())
		if result.ok:
			if camera_rig != null:
				camera_rig.set("_target_dir", candidate)
			break
	if result.ok:
		_status = "Created and selected patch %d (%d plants)" % [result.patch_id, result.plant_ids.size()]
		_refresh_visuals()
		_focus_patch_view()
		_save_session()
	else:
		_status = "Create failed: " + String(result.error_code)
	return result

func select_nearest_patch() -> bool:
	if patch_editor == null or patch_editor.patches.is_empty():
		_status = "No patch to select"
		return false
	var target := _view_direction()
	var best_id := -1
	var best_angle := INF
	for patch_id in patch_editor.patches:
		var center := patch_editor.get_center(int(patch_id))
		if center.length_squared() < 0.5:
			continue
		var angle := center.angle_to(target)
		if angle < best_angle:
			best_angle = angle
			best_id = int(patch_id)
	if best_id < 0 or not patch_editor.select_patch(best_id):
		_status = "No editable patch found"
		return false
	_status = "Selected patch %d" % best_id
	_refresh_visuals()
	return true

func copy_selected() -> bool:
	_clipboard = patch_editor.copy_selected()
	if _clipboard.is_empty():
		_status = "Select a patch before copying"
		return false
	_status = "Copied %d plants" % _clipboard.size()
	return true

func paste_selected() -> Dictionary:
	if _clipboard.is_empty():
		_status = "Clipboard is empty"
		return {"ok": false, "error_code": &"EMPTY_CLIPBOARD"}
	var result := patch_editor.paste(_clipboard, _view_direction())
	_finish_edit(result, "Pasted patch")
	return result

func duplicate_selected() -> Dictionary:
	if patch_editor.selected_patch_id < 0:
		_status = "Select a patch before duplicating"
		return {"ok": false, "error_code": &"NOT_FOUND"}
	var result := patch_editor.duplicate_selected(_view_direction(), int(Time.get_unix_time_from_system()))
	_finish_edit(result, "Duplicated patch")
	return result

func move_selected() -> Dictionary:
	var result := patch_editor.move_selected(_view_direction())
	_finish_edit(result, "Moved selected patch")
	return result

func rotate_selected() -> Dictionary:
	var result := patch_editor.rotate_selected(deg_to_rad(15.0))
	_finish_edit(result, "Rotated selected patch")
	return result

func delete_selected() -> Dictionary:
	var result := patch_editor.delete_selected()
	_finish_edit(result, "Deleted selected patch")
	return result

func _finish_edit(result: Dictionary, success_text: String) -> void:
	if result.get("ok", false):
		_status = success_text
		_refresh_visuals()
		_focus_patch_view()
		_save_session()
	else:
		_status = "Edit failed: " + String(result.get("error_code", &"UNKNOWN"))

func _focus_patch_view() -> void:
	if camera_rig != null:
		camera_rig.set("_target_dir", _view_direction())
		camera_rig.set("_target_altitude", 55.0)

func _set_status_error(message: String) -> Dictionary:
	_status = message
	return {"ok": false, "error_code": &"NOT_READY"}

func get_status() -> String:
	return _status

func get_selected_count() -> int:
	if patch_editor == null or patch_editor.selected_patch_id < 0:
		return 0
	return patch_editor.copy_selected().size()

func _refresh_visuals() -> void:
	if registry == null:
		return
	var by_species: Dictionary = {}
	for species_id in _meshes:
		by_species[species_id] = []
	var selected_ids: Dictionary = {}
	if patch_editor != null and patch_editor.selected_patch_id >= 0:
		for plant_id in patch_editor._members(patch_editor.selected_patch_id):
			selected_ids[plant_id] = true
	for slot in registry.count():
		var info: Dictionary = registry.get_plant_info_by_slot(slot) if registry.has_method("get_plant_info_by_slot") else {}
		if info.is_empty():
			var plant_id := int(registry.ids[slot])
			info = registry.get_plant_info(plant_id)
		if info.is_empty() or bool(info.get("is_removed", false)):
			continue
		var species_id := String(info.get("species_id", ""))
		if not by_species.has(species_id):
			continue
		by_species[species_id].append({"id": int(info.id), "position": info.position, "scale": float(info.scale), "yaw": float(info.yaw), "selected": selected_ids.has(int(info.id))})
	for species_id in by_species:
		var entries: Array = by_species[species_id]
		var source_mesh: Variant = _meshes.get(species_id)
		if not source_mesh is Mesh:
			push_warning("PlantPatchRuntime: skipped invalid mesh for %s." % species_id)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = source_mesh
		mm.instance_count = entries.size()
		for i in entries.size():
			var entry: Dictionary = entries[i]
			var pos: Vector3 = entry.position
			var surface_dir := pos.normalized()
			var up: Vector3 = WorldMath.get_surface_normal(surface_dir)
			var basis: Basis = WorldMath.get_alignment_basis(up, float(entry.yaw))
			basis = basis.scaled(Vector3.ONE * float(entry.scale))
			mm.set_instance_transform(i, Transform3D(basis, pos))
			var tint := Color(1.0, 0.82, 0.38) if bool(entry.selected) else Color.WHITE
			mm.set_instance_color(i, tint)
		var node: MultiMeshInstance3D = _visuals[species_id]
		node.multimesh = mm
		node.visibility_range_end = 1800.0
		node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

func _save_session() -> void:
	if registry == null or patch_editor == null:
		return
	var saved := registry.save_deltas(REGISTRY_SAVE)
	if not saved.get("ok", false):
		push_warning("PlantPatchRuntime: registry save failed: %s" % saved.get("error_code", "unknown"))
		return
	var metadata := {"version": 1, "selected_patch_id": patch_editor.selected_patch_id, "next_patch_id": patch_editor._next_patch_id, "patches": patch_editor.patches}
	var file := FileAccess.open(PATCH_META_SAVE + ".tmp", FileAccess.WRITE)
	if file == null:
		push_warning("PlantPatchRuntime: cannot open patch metadata for writing.")
		return
	file.store_string(JSON.stringify(metadata))
	file.flush()
	file.close()
	var absolute_tmp := ProjectSettings.globalize_path(PATCH_META_SAVE + ".tmp")
	var absolute_final := ProjectSettings.globalize_path(PATCH_META_SAVE)
	var dir := DirAccess.open("user://")
	if dir == null or DirAccess.rename_absolute(absolute_tmp, absolute_final) != OK:
		push_warning("PlantPatchRuntime: patch metadata atomic rename failed.")
		return

func _load_session() -> void:
	if not FileAccess.file_exists(REGISTRY_SAVE) or not FileAccess.file_exists(PATCH_META_SAVE):
		return
	var loaded := registry.load_deltas(REGISTRY_SAVE)
	if not loaded.get("ok", false):
		push_warning("PlantPatchRuntime: saved plant data rejected: %s" % loaded.get("error_code", "unknown"))
		registry.clear()
		return
	var file := FileAccess.open(PATCH_META_SAVE, FileAccess.READ)
	if file == null:
		registry.clear()
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or int(parsed.get("version", 0)) != 1 or not parsed.get("patches") is Dictionary:
		registry.clear()
		return
	var restored: Dictionary = {}
	for key in parsed.patches:
		var ids: Array = parsed.patches[key]
		var valid_ids: Array = []
		for value in ids:
			var plant_id := int(value)
			if registry.has_plant(plant_id) and not registry.get_plant_info(plant_id).is_removed:
				valid_ids.append(plant_id)
		if not valid_ids.is_empty():
			restored[int(key)] = valid_ids
	patch_editor.patches = restored
	patch_editor._next_patch_id = maxi(1, int(parsed.get("next_patch_id", 1)))
	var selected := int(parsed.get("selected_patch_id", -1))
	if restored.has(selected):
		patch_editor.select_patch(selected)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_save_session()
