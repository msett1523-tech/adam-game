class_name EcosystemManager
extends Node
## Sole mutating authority for all animals, spatial index, carcass lifecycle, and 86B/32B binary save/load.

signal animal_spawned(animal_id: int, species_id: StringName, pos: Vector3)
signal animal_removed(animal_id: int, reason: StringName)
signal animal_state_changed(animal_id: int, action: StringName, health: float, tame_status: StringName)
signal animal_selected(animal_id: int)

const MAGIC := "ADMA"
const SCHEMA_VERSION: int = 1
const MANIFEST_VERSION: int = 1
const HEADER_BYTES: int = 32
const ANIMAL_RECORD_BYTES: int = 86
const FRESHWATER_RECORD_BYTES: int = 32
const CARCASS_DECAY_SEC: float = 600.0

var global_cap: int = 400
var next_animal_id: int = 1
var animals: Dictionary = {} # id -> Dictionary
var chunk_to_animals: Dictionary = {} # canonical chunk_id -> PackedInt32Array
var world_time: float = 0.0
var _sim_accum: float = 0.0
var _bucket_idx: int = 0
var auto_save_paused: bool = false


func _process(delta: float) -> void:
	world_time += delta
	_sim_accum += delta
	if _sim_accum >= 0.25:
		_sim_accum -= 0.25
		_tick_bucket(_bucket_idx, 1.0) # 4 buckets -> ~1 Hz per animal
		_bucket_idx = (_bucket_idx + 1) % 4


func _tick_bucket(bucket: int, dt: float) -> void:
	var decayed: Array[int] = []
	var births: Array[int] = []
	for id in animals.keys():
		if (int(id) % 4) != bucket:
			continue
		var rec: Dictionary = animals[id]
		if float(rec["cooldown_timer"]) > 0.0:
			rec["cooldown_timer"] = maxf(0.0, float(rec["cooldown_timer"]) - dt)
		if not bool(rec["alive"]):
			if world_time - float(rec["death_time"]) >= CARCASS_DECAY_SEC:
				decayed.append(int(id))
			continue
		rec["hunger"] = clampf(float(rec["hunger"]) + 0.002 * dt, 0.0, 1.0)
		rec["thirst"] = clampf(float(rec["thirst"]) + 0.003 * dt, 0.0, 1.0)
		rec["age"] = float(rec["age"]) + dt
		if rec["growth_stage"] != &"adult" and float(rec["age"]) >= 300.0:
			rec["growth_stage"] = &"adult"
		if bool(rec["pregnant"]):
			rec["gestation_timer"] = maxf(0.0, float(rec["gestation_timer"]) - dt)
			if float(rec["gestation_timer"]) <= 0.0:
				births.append(int(id))
	for mother_id in births:
		_give_birth(mother_id)
	for id in decayed:
		remove_animal(id, &"decayed")


func _give_birth(mother_id: int) -> void:
	var mother: Dictionary = animals[mother_id]
	var sex: StringName = &"male" if next_animal_id % 2 == 0 else &"female"
	var child: int = spawn_animal(mother["species_id"], mother["position"], sex)
	if child < 0:
		return  # population cap: stays pregnant and retries
	animals[child]["growth_stage"] = &"juvenile"
	animals[child]["age"] = 0.0
	mother["pregnant"] = false


func species_spec(species_id: StringName) -> Dictionary:
	return AnimalSpecies.get_spec(species_id)


func move_animal(animal_id: int, pos: Vector3, heading: Vector3) -> void:
	var rec: Dictionary = animals[animal_id]
	var cid: int = FoliageStreamer.dir_to_chunk_id(pos.normalized())
	if cid != int(rec["chunk_id"]):
		_index_remove(int(rec["chunk_id"]), animal_id)
		_index_add(cid, animal_id)
		rec["chunk_id"] = cid
	rec["position"] = pos
	rec["heading"] = heading


func count_species_alive(species_id: StringName) -> int:
	var c := 0
	for rec in animals.values():
		if bool(rec["alive"]) and rec["species_id"] == species_id:
			c += 1
	return c


func count_alive() -> int:
	var c := 0
	for rec in animals.values():
		if bool(rec["alive"]):
			c += 1
	return c


func spawn_animal(species_id: StringName, pos: Vector3, sex: StringName = &"female") -> int:
	var spec := AnimalSpecies.get_spec(species_id)
	if spec.is_empty():
		return -1
	if count_alive() >= global_cap or count_species_alive(species_id) >= int(spec["cap"]):
		return -1
	var id := next_animal_id
	next_animal_id += 1
	var cid := FoliageStreamer.dir_to_chunk_id(pos.normalized())
	var rec := {
		"id": id,
		"species_id": species_id,
		"position": pos,
		"heading": Vector3.FORWARD,
		"chunk_id": cid,
		"health": 1.0,
		"energy": 1.0,
		"nutrition": 0.8,
		"hunger": 0.2,
		"thirst": 0.2,
		"age": 100.0,
		"trust": 0.0,
		"gestation_timer": 0.0,
		"cooldown_timer": 0.0,
		"size_factor": 1.0,
		"temperament": 0.5,
		"death_time": 0.0,
		"growth_stage": &"adult",
		"sex": sex,
		"tame_status": &"wild",
		"action": &"idle",
		"alive": true,
		"harvested": false,
		"pregnant": false,
	}
	animals[id] = rec
	_index_add(cid, id)
	animal_spawned.emit(id, species_id, pos)
	return id


func remove_animal(animal_id: int, reason: StringName = &"removed") -> bool:
	if not animals.has(animal_id):
		return false
	var rec: Dictionary = animals[animal_id]
	_index_remove(int(rec["chunk_id"]), animal_id)
	animals.erase(animal_id)
	animal_removed.emit(animal_id, reason)
	return true


func get_animal_info(animal_id: int) -> Dictionary:
	if not animals.has(animal_id):
		return {}
	return (animals[animal_id] as Dictionary).duplicate()


func get_nearby_animals(pos: Vector3, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := pos.normalized()
	var seen: Dictionary = {}
	var start := FoliageStreamer.dir_to_chunk_id(d)
	var check_chunks: Array[int] = [start]
	for n in FoliageStreamer.chunk_neighbors(start):
		check_chunks.append(n)
	for cid in check_chunks:
		var ids_arr: PackedInt32Array = chunk_to_animals.get(cid, PackedInt32Array())
		for aid in ids_arr:
			if seen.has(aid) or not animals.has(aid):
				continue
			seen[aid] = true
			var rec: Dictionary = animals[aid]
			var dist := pos.distance_to(rec["position"])
			if dist <= radius:
				var info := rec.duplicate()
				info["distance"] = dist
				info["harvestable"] = (not bool(rec["alive"])) and (not bool(rec["harvested"]))
				out.append(info)
	return out


func hunt_animal(animal_id: int, strike_power: float, actor_pos: Vector3) -> Dictionary:
	if not animals.has(animal_id):
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Animal not found.", "delta": {}}
	var rec: Dictionary = animals[animal_id]
	var res := AnimalHunting.apply_strike(rec, strike_power, actor_pos, world_time)
	if bool(res["ok"]):
		animal_state_changed.emit(animal_id, rec["action"], float(rec["health"]), rec["tame_status"])
	return res


func harvest_animal(animal_id: int, actor_pos: Vector3) -> Dictionary:
	if not animals.has(animal_id):
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Animal not found.", "items": {}, "nutrition": 0.0}
	var rec: Dictionary = animals[animal_id]
	var res := AnimalHunting.harvest_carcass(rec, actor_pos)
	if bool(res["ok"]):
		remove_animal(animal_id, &"harvested")
	return res


func feed_animal(animal_id: int, food_id: String, actor_pos: Vector3, inventory: Dictionary) -> Dictionary:
	if not animals.has(animal_id):
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Animal not found.", "delta": {}}
	var rec: Dictionary = animals[animal_id]
	if not bool(rec["alive"]):
		return {"ok": false, "error_code": &"DEAD", "reason": "Cannot feed dead animal.", "delta": {}}
	if actor_pos.distance_to(rec["position"]) > 6.0:
		return {"ok": false, "error_code": &"OUT_OF_RANGE", "reason": "Too far to feed.", "delta": {}}
	if not AnimalSpecies.is_food_compatible(rec["species_id"], food_id):
		return {"ok": false, "error_code": &"INCOMPATIBLE_FOOD", "reason": "Food incompatible with diet.", "delta": {}}
	if int(inventory.get(food_id, 0)) <= 0:
		return {"ok": false, "error_code": &"NO_FOOD", "reason": "No matching food in inventory.", "delta": {}}
	inventory[food_id] = int(inventory[food_id]) - 1
	rec["hunger"] = maxf(0.0, float(rec["hunger"]) - 0.35)
	rec["trust"] = clampf(float(rec["trust"]) + 0.12, 0.0, 1.0)
	rec["tame_status"] = AnimalReproduction.trust_to_status(float(rec["trust"]))
	animal_state_changed.emit(animal_id, &"eat", float(rec["health"]), rec["tame_status"])
	return {"ok": true, "error_code": &"", "reason": "", "delta": {"hunger": rec["hunger"], "trust": rec["trust"]}}


func tame_animal(animal_id: int, approach_quality: float, actor_pos: Vector3) -> Dictionary:
	if not animals.has(animal_id):
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Animal not found.", "delta": {}}
	var rec: Dictionary = animals[animal_id]
	var res := AnimalReproduction.attempt_tame(rec, approach_quality, actor_pos)
	if bool(res["ok"]):
		animal_state_changed.emit(animal_id, rec["action"], float(rec["health"]), rec["tame_status"])
	return res


func pair_animals(a_id: int, b_id: int) -> Dictionary:
	if not animals.has(a_id) or not animals.has(b_id):
		return {"ok": false, "error_code": &"NOT_FOUND", "reason": "Pair target missing."}
	var a: Dictionary = animals[a_id]
	var b: Dictionary = animals[b_id]
	var res := AnimalReproduction.validate_pair(a, b, count_species_alive(a["species_id"]), count_alive(), global_cap)
	if bool(res["ok"]):
		var mother := a if a["sex"] == &"female" else b
		mother["pregnant"] = true
		var spec := AnimalSpecies.get_spec(mother["species_id"])
		mother["gestation_timer"] = float(spec.get("gestation", 120.0))
	return res


func save_state(path: String, water_sources: Array[Dictionary] = []) -> Dictionary:
	if auto_save_paused:
		return {"ok": false, "error_code": &"AUTO_SAVE_PAUSED", "reason": "Save paused after corrupt/incompatible load."}
	var species_list: Array[String] = []
	var sp_idx_map: Dictionary = {}
	for rec in animals.values():
		var s := String(rec["species_id"])
		if not sp_idx_map.has(s):
			sp_idx_map[s] = species_list.size()
			species_list.append(s)

	var payload := StreamPeerBuffer.new()
	payload.big_endian = false
	payload.put_u16(species_list.size())
	for s in species_list:
		var utf := s.to_utf8_buffer()
		payload.put_u16(utf.size())
		if utf.size() > 0:
			payload.put_data(utf)
	for rec in animals.values():
		payload.put_u32(int(rec["id"]))
		payload.put_u16(int(sp_idx_map[String(rec["species_id"])]))
		var p: Vector3 = rec["position"]
		var h: Vector3 = rec["heading"]
		payload.put_float(p.x); payload.put_float(p.y); payload.put_float(p.z)
		payload.put_float(h.x); payload.put_float(h.y); payload.put_float(h.z)
		for k in ["health","energy","nutrition","hunger","thirst","age","trust","gestation_timer","cooldown_timer","size_factor","temperament","death_time"]:
			payload.put_float(float(rec[k]))
		payload.put_u8(1 if rec["growth_stage"] == &"adult" else 0)
		payload.put_u8(1 if rec["sex"] == &"male" else 0)
		payload.put_u8(0)
		payload.put_u8(0)
		var f := (1 if bool(rec["alive"]) else 0) | (2 if bool(rec["harvested"]) else 0) | (4 if bool(rec["pregnant"]) else 0)
		payload.put_u8(f)
		payload.put_u8(0); payload.put_u8(0); payload.put_u8(0) # reserved 3B
	for ws in water_sources:
		payload.put_u16(0)
		payload.put_u8(int(ws.get("kind", 0)))
		payload.put_u8(0)
		var wp: Vector3 = ws["pos"]
		payload.put_float(wp.x); payload.put_float(wp.y); payload.put_float(wp.z)
		payload.put_float(float(ws["radius"]))
		payload.put_float(float(ws["volume"]))
		payload.put_float(float(ws["max_volume"]))
		payload.put_float(float(ws["salinity"]))

	var bytes := payload.data_array
	var crc := PlantRegistry._crc32(bytes)
	var tmp := path + ".tmp"
	var fa := FileAccess.open(tmp, FileAccess.WRITE)
	if fa == null:
		return {"ok": false, "error_code": &"IO_ERROR", "reason": "Cannot write temp save."}
	fa.big_endian = false
	fa.store_buffer(MAGIC.to_ascii_buffer())
	fa.store_16(SCHEMA_VERSION)
	fa.store_16(MANIFEST_VERSION)
	fa.store_32(next_animal_id)
	fa.store_32(animals.size())
	fa.store_32(water_sources.size())
	fa.store_double(world_time)
	fa.store_32(crc)
	fa.store_buffer(bytes)
	fa.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) != OK:
		return {"ok": false, "error_code": &"IO_ERROR", "reason": "Cannot replace save."}
	return {"ok": true, "error_code": &"", "saved_animals": animals.size(), "saved_water": water_sources.size()}


func _index_add(cid: int, id: int) -> void:
	if not chunk_to_animals.has(cid):
		chunk_to_animals[cid] = PackedInt32Array()
	var arr: PackedInt32Array = chunk_to_animals[cid]
	arr.append(id)
	chunk_to_animals[cid] = arr


func _index_remove(cid: int, id: int) -> void:
	if not chunk_to_animals.has(cid):
		return
	var arr: PackedInt32Array = chunk_to_animals[cid]
	var idx := arr.find(id)
	if idx >= 0:
		arr.remove_at(idx)
		chunk_to_animals[cid] = arr
