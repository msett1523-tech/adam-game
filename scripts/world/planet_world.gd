class_name PlanetWorld
extends Node
## Unified world facade consumed by HUD and AdamWorldAdapter (no direct internal mutation).

signal world_status_changed(status: Dictionary)
signal chunk_loaded(chunk_id: int, instance_count: int)
signal chunk_unloaded(chunk_id: int)
signal plant_placed(plant_id: int, species_id: StringName, pos: Vector3)
signal plant_removed(plant_id: int, species_id: StringName)
signal water_source_changed(source_id: StringName, remaining_l: float)
signal quality_changed(level: StringName)

var registry := PlantRegistry.new()
var streamer := FoliageStreamer.new()
var water := WaterSources.new()
var manifest: Dictionary = {}
var world_time: float = 0.0
var day_phase: String = "day"
var weather: Dictionary = {"sky": "clear", "wind": 0.2, "temperature": 0.65, "temp_trend": 0.0}

var _cave_entry: Dictionary = {
	"id": &"adam_cave",
	"entry_pos": Vector3(0.015, 0.362, 0.932).normalized() * 30012.0,
	"interior_pos": Vector3(0.015, 0.362, 0.932).normalized() * 30008.0,
	"up": Vector3(0.015, 0.362, 0.932).normalized(),
	"radius": 28.0,
}
var _camera_handler: Callable = Callable()


func _ready() -> void:
	_load_manifest("res://data/asset_manifest.json")


func _load_manifest(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		manifest = parsed


func set_camera_handler(cb: Callable) -> void:
	_camera_handler = cb


func set_camera_preset(preset_id: StringName) -> bool:
	if not _camera_handler.is_valid():
		return false
	return bool(_camera_handler.call(preset_id))


func set_quality_level(level: StringName) -> void:
	if FoliageStreamer.QUALITY_CONFIG.has(level):
		streamer.quality = level
		quality_changed.emit(level)
		world_status_changed.emit(get_world_status())


func get_world_status() -> Dictionary:
	return {
		"time": world_time,
		"day_phase": day_phase,
		"weather": weather.duplicate(),
		"quality": streamer.quality,
		"plant_count": registry.count(),
		"active_chunks": streamer.active_chunks.size(),
	}


func get_cave_entry() -> Dictionary:
	return _cave_entry.duplicate()


func is_sheltered(pos: Vector3) -> bool:
	return pos.distance_to(_cave_entry["interior_pos"]) <= float(_cave_entry["radius"])


func get_chunk_status(chunk_id: int) -> Dictionary:
	return {
		"chunk_id": chunk_id,
		"label": PlantRegistry.chunk_to_label(chunk_id),
		"active": streamer.active_chunks.has(chunk_id),
		"plant_count": registry.get_chunk_slots(chunk_id).size(),
	}


func get_plant_info(plant_id: int) -> Dictionary:
	return registry.get_plant_info(plant_id)


func remove_plant(plant_id: int) -> bool:
	var info := registry.get_plant_info(plant_id)
	if info.is_empty():
		return false
	if registry.mark_removed(plant_id):
		plant_removed.emit(plant_id, StringName(info["species_id"]))
		return true
	return false


func harvest_plant(plant_id: int, actor_pos: Vector3, interact_range: float = 4.0) -> Dictionary:
	var info := registry.get_plant_info(plant_id)
	if info.is_empty():
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Plant missing.", "items": {}, "nutrition": 0.0, "valence": 0.0}
	if bool(info["is_removed"]):
		return {"ok": false, "error_code": &"REMOVED", "reason": "Plant removed.", "items": {}, "nutrition": 0.0, "valence": 0.0}
	if not bool(info["is_harvestable"]):
		return {"ok": false, "error_code": &"ALREADY_HARVESTED", "reason": "Not harvestable.", "items": {}, "nutrition": 0.0, "valence": 0.0}
	if actor_pos.distance_to(info["position"]) > interact_range:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Too far from plant.", "items": {}, "nutrition": 0.0, "valence": 0.0}
	var spec: Dictionary = manifest.get("plants", {}).get(String(info["species_id"]), {})
	var food_id := String(spec.get("food_id", "berry"))
	registry.mark_modified(plant_id, float(info["health"]), false)
	return {
		"ok": true,
		"error_code": &"",
		"reason": "",
		"items": {food_id: 1},
		"nutrition": float(spec.get("nutrition", 0.2)),
		"valence": float(spec.get("valence", 0.5)),
	}


func drink_freshwater(source_id: StringName, amount_l: float, actor_pos: Vector3) -> Dictionary:
	var res := water.consume(source_id, amount_l, actor_pos)
	if bool(res["ok"]):
		water_source_changed.emit(source_id, float(res["remaining_l"]))
	return res


func get_nearby_features(pos: Vector3, radius: float, max_count: int = 32) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d_cave := pos.distance_to(_cave_entry["entry_pos"])
	if d_cave <= radius:
		out.append({"id": String(_cave_entry["id"]), "kind": "cave", "category": "shelter", "position": _cave_entry["entry_pos"], "distance": d_cave, "harvestable": false})
	for s in water.sources:
		var d := pos.distance_to(s["pos"])
		if d <= radius and float(s["volume"]) > 0.0:
			out.append({"id": String(s["id"]), "kind": "water", "category": "water", "position": s["pos"], "distance": d, "harvestable": false})
	return out.slice(0, max_count)
