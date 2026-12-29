class_name PlantRegistry
extends RefCounted
## SoA PackedArray store for up to 100,000 plants with 42-byte binary delta save/load.

const MAGIC := "ADMP"
const SCHEMA_VERSION: int = 1
const MANIFEST_VERSION: int = 1
const HEADER_BYTES: int = 24
const PLANT_RECORD_BYTES: int = 42
const MAX_LOCAL_PROC: int = 32767

const FLAG_HARVESTABLE: int = 0x01
const FLAG_PLAYER_PLACED: int = 0x02
const FLAG_MODIFIED: int = 0x04
const FLAG_REMOVED: int = 0x08

var world_seed: int = 1337
var species_names: Array[String] = []
var _species_to_idx: Dictionary = {}

# Structure of Arrays (43 B raw payload per plant)
var ids: PackedInt64Array = PackedInt64Array()
var species_idx: PackedByteArray = PackedByteArray()
var positions: PackedVector3Array = PackedVector3Array()
var scales: PackedFloat32Array = PackedFloat32Array()
var yaws: PackedFloat32Array = PackedFloat32Array()
var healths: PackedFloat32Array = PackedFloat32Array()
var ages: PackedFloat32Array = PackedFloat32Array()
var growth_stages: PackedByteArray = PackedByteArray()
var chunk_ids: PackedInt32Array = PackedInt32Array()
var flags: PackedByteArray = PackedByteArray()

var _id_to_slot: Dictionary = {}
var _chunk_to_slots: Dictionary = {}
var _chunk_player_counter: Dictionary = {}
var auto_save_paused: bool = false
var _capacity_hint: int = 0 # PackedArray has no reserve(); never resize live records.


static func pack_chunk_id(face: int, cx: int, cy: int) -> int:
	return ((face & 0x7) << 16) | ((cy & 0xFF) << 8) | (cx & 0xFF)


static func unpack_chunk_id(cid: int) -> Vector3i:
	return Vector3i((cid >> 16) & 0x7, cid & 0xFF, (cid >> 8) & 0xFF)


static func pack_plant_id(cid: int, local_idx: int) -> int:
	return (cid << 16) | (local_idx & 0xFFFF)


static func chunk_to_label(cid: int) -> String:
	var v := unpack_chunk_id(cid)
	return "F%d_%02d_%02d" % [v.x, v.z, v.y]


func register_species(species_id: String) -> int:
	if species_id.is_empty():
		return -1
	if _species_to_idx.has(species_id):
		return int(_species_to_idx[species_id])
	if species_names.size() >= 256:
		return -1 # species_idx is a PackedByteArray: valid indices are 0..255.
	var idx := species_names.size()
	species_names.append(species_id)
	_species_to_idx[species_id] = idx
	return idx


func count() -> int:
	return ids.size()


func clear() -> void:
	ids.clear()
	species_idx.clear()
	positions.clear()
	scales.clear()
	yaws.clear()
	healths.clear()
	ages.clear()
	growth_stages.clear()
	chunk_ids.clear()
	flags.clear()
	species_names.clear()
	_species_to_idx.clear()
	_id_to_slot.clear()
	_chunk_to_slots.clear()
	_chunk_player_counter.clear()
	world_seed = 1337
	auto_save_paused = false
	_capacity_hint = 0


func reserve(capacity: int) -> void:
	# Godot PackedArrays do not expose a capacity-only reserve operation.
	# Remember the hint without resizing arrays (resize would create fake plant slots).
	_capacity_hint = maxi(_capacity_hint, maxi(capacity, 0))


func has_plant(plant_id: int) -> bool:
	return _id_to_slot.has(plant_id)


func add_record(
	plant_id: int,
	species_id: String,
	pos: Vector3,
	scl: float,
	yaw: float,
	cid: int,
	p_flags: int = 0,
	growth: int = 2,
	hp: float = 1.0,
	age_s: float = 0.0
) -> int:
	if _id_to_slot.has(plant_id):
		return -1
	if species_id.is_empty() or not pos.is_finite() or pos.length_squared() < 0.000001:
		return -1
	if not is_finite(scl) or scl <= 0.0 or not is_finite(yaw):
		return -1
	if not is_finite(hp) or hp < 0.0 or hp > 1.0 or not is_finite(age_s) or age_s < 0.0:
		return -1
	if cid < 0 or cid > 0x7FFFF or FoliageStreamer.dir_to_chunk_id(pos.normalized()) != cid:
		return -1
	var sidx := register_species(species_id)
	if sidx < 0 or sidx > 255:
		return -1
	var slot := ids.size()
	ids.append(plant_id)
	species_idx.append(sidx)
	positions.append(pos)
	scales.append(scl)
	yaws.append(yaw)
	healths.append(hp)
	ages.append(age_s)
	growth_stages.append(clampi(growth, 0, 255))
	chunk_ids.append(cid)
	flags.append(p_flags & 0xFF)
	_id_to_slot[plant_id] = slot
	if not _chunk_to_slots.has(cid):
		_chunk_to_slots[cid] = PackedInt32Array()
	var arr: PackedInt32Array = _chunk_to_slots[cid]
	arr.append(slot)
	_chunk_to_slots[cid] = arr
	return slot


func next_player_plant_id(cid: int) -> int:
	if cid < 0 or cid > 0x7FFFF:
		return -1
	var c := int(_chunk_player_counter.get(cid, 0))
	if c >= 32768:
		return -1
	_chunk_player_counter[cid] = c + 1
	return pack_plant_id(cid, 32768 + c)


func mark_removed(plant_id: int) -> bool:
	if not _id_to_slot.has(plant_id):
		return false
	var slot := int(_id_to_slot[plant_id])
	flags[slot] = flags[slot] | FLAG_REMOVED | FLAG_MODIFIED
	return true


func mark_modified(plant_id: int, new_health: float, new_harvestable: bool) -> bool:
	if not _id_to_slot.has(plant_id) or not is_finite(new_health):
		return false
	var slot := int(_id_to_slot[plant_id])
	healths[slot] = clampf(new_health, 0.0, 1.0)
	var f := flags[slot] | FLAG_MODIFIED
	if new_harvestable:
		f |= FLAG_HARVESTABLE
	else:
		f &= ~FLAG_HARVESTABLE
	flags[slot] = f
	return true


func get_chunk_slots(cid: int) -> PackedInt32Array:
	return _chunk_to_slots.get(cid, PackedInt32Array())


func get_plant_info(plant_id: int) -> Dictionary:
	if not _id_to_slot.has(plant_id):
		return {}
	var s := int(_id_to_slot[plant_id])
	if s < 0 or s >= ids.size() or int(species_idx[s]) >= species_names.size():
		return {}
	var f := int(flags[s])
	return {
		"id": int(ids[s]),
		"species_id": species_names[int(species_idx[s])],
		"position": positions[s],
		"up": positions[s].normalized(),
		"scale": float(scales[s]),
		"yaw": float(yaws[s]),
		"health": float(healths[s]),
		"age": float(ages[s]),
		"growth_stage": int(growth_stages[s]),
		"chunk_id": int(chunk_ids[s]),
		"is_harvestable": (f & FLAG_HARVESTABLE) != 0,
		"is_player_placed": (f & FLAG_PLAYER_PLACED) != 0,
		"is_modified": (f & FLAG_MODIFIED) != 0,
		"is_removed": (f & FLAG_REMOVED) != 0,
	}



func snapshot() -> Dictionary:
	return {
		"world_seed": world_seed,
		"species_names": species_names.duplicate(),
		"species_to_idx": _species_to_idx.duplicate(true),
		"ids": ids.duplicate(),
		"species_idx": species_idx.duplicate(),
		"positions": positions.duplicate(),
		"scales": scales.duplicate(),
		"yaws": yaws.duplicate(),
		"healths": healths.duplicate(),
		"ages": ages.duplicate(),
		"growth_stages": growth_stages.duplicate(),
		"chunk_ids": chunk_ids.duplicate(),
		"flags": flags.duplicate(),
		"chunk_player_counter": _chunk_player_counter.duplicate(true),
		"auto_save_paused": auto_save_paused,
		"capacity_hint": _capacity_hint,
	}


func restore(state: Dictionary) -> bool:
	var new_ids: Variant = state.get("ids", null)
	var new_species_idx: Variant = state.get("species_idx", null)
	var new_positions: Variant = state.get("positions", null)
	var new_scales: Variant = state.get("scales", null)
	var new_yaws: Variant = state.get("yaws", null)
	var new_healths: Variant = state.get("healths", null)
	var new_ages: Variant = state.get("ages", null)
	var new_growth: Variant = state.get("growth_stages", null)
	var new_chunks: Variant = state.get("chunk_ids", null)
	var new_flags: Variant = state.get("flags", null)
	if not new_ids is PackedInt64Array or not new_species_idx is PackedByteArray or not new_positions is PackedVector3Array:
		return false
	if not new_scales is PackedFloat32Array or not new_yaws is PackedFloat32Array or not new_healths is PackedFloat32Array or not new_ages is PackedFloat32Array:
		return false
	if not new_growth is PackedByteArray or not new_chunks is PackedInt32Array or not new_flags is PackedByteArray:
		return false
	var n: int = new_ids.size()
	for arr in [new_species_idx, new_positions, new_scales, new_yaws, new_healths, new_ages, new_growth, new_chunks, new_flags]:
		if arr.size() != n:
			return false
	var incoming_names: Variant = state.get("species_names", null)
	if not incoming_names is Array or incoming_names.size() > 256:
		return false
	var new_names: Array[String] = []
	var new_species_map: Dictionary = {}
	for i in incoming_names.size():
		if not incoming_names[i] is String or incoming_names[i].is_empty() or new_species_map.has(incoming_names[i]):
			return false
		new_names.append(incoming_names[i])
		new_species_map[incoming_names[i]] = i
	var new_id_map: Dictionary = {}
	var new_chunk_map: Dictionary = {}
	for slot in n:
		var pid := int(new_ids[slot])
		var cid := int(new_chunks[slot])
		var sidx := int(new_species_idx[slot])
		var pos: Vector3 = new_positions[slot]
		if new_id_map.has(pid) or sidx >= new_names.size():
			return false
		if not pos.is_finite() or pos.length_squared() < 0.000001 or FoliageStreamer.dir_to_chunk_id(pos.normalized()) != cid:
			return false
		if not is_finite(new_scales[slot]) or new_scales[slot] <= 0.0 or not is_finite(new_yaws[slot]):
			return false
		if not is_finite(new_healths[slot]) or new_healths[slot] < 0.0 or new_healths[slot] > 1.0 or not is_finite(new_ages[slot]) or new_ages[slot] < 0.0:
			return false
		new_id_map[pid] = slot
		if not new_chunk_map.has(cid):
			new_chunk_map[cid] = PackedInt32Array()
		var chunk_slots: PackedInt32Array = new_chunk_map[cid]
		chunk_slots.append(slot)
		new_chunk_map[cid] = chunk_slots
	species_names = new_names
	_species_to_idx = new_species_map
	ids = new_ids.duplicate()
	species_idx = new_species_idx.duplicate()
	positions = new_positions.duplicate()
	scales = new_scales.duplicate()
	yaws = new_yaws.duplicate()
	healths = new_healths.duplicate()
	ages = new_ages.duplicate()
	growth_stages = new_growth.duplicate()
	chunk_ids = new_chunks.duplicate()
	flags = new_flags.duplicate()
	_id_to_slot = new_id_map
	_chunk_to_slots = new_chunk_map
	_chunk_player_counter = (state.get("chunk_player_counter", {}) as Dictionary).duplicate(true)
	world_seed = int(state.get("world_seed", 1337))
	auto_save_paused = bool(state.get("auto_save_paused", false))
	_capacity_hint = int(state.get("capacity_hint", n))
	return true


func _move_chunk(slot: int, new_cid: int) -> bool:
	if slot < 0 or slot >= ids.size() or new_cid < 0:
		return false
	var old_cid := int(chunk_ids[slot])
	if old_cid == new_cid:
		if not _chunk_to_slots.has(old_cid):
			return false
		var same_slots: PackedInt32Array = _chunk_to_slots[old_cid]
		return same_slots.has(slot)
	if not _chunk_to_slots.has(old_cid):
		return false
	var old_slots: PackedInt32Array = _chunk_to_slots[old_cid]
	var old_index := old_slots.find(slot)
	if old_index < 0:
		return false
	old_slots.remove_at(old_index)
	if old_slots.is_empty():
		_chunk_to_slots.erase(old_cid)
	else:
		_chunk_to_slots[old_cid] = old_slots
	if not _chunk_to_slots.has(new_cid):
		_chunk_to_slots[new_cid] = PackedInt32Array()
	var new_slots: PackedInt32Array = _chunk_to_slots[new_cid]
	new_slots.append(slot)
	_chunk_to_slots[new_cid] = new_slots
	chunk_ids[slot] = new_cid
	return true


func set_transform(plant_id: int, pos: Vector3, scl: float, yaw: float, cid: int) -> bool:
	if not _id_to_slot.has(plant_id) or not pos.is_finite() or pos.length_squared() < 0.000001:
		return false
	if not is_finite(scl) or scl <= 0.0 or not is_finite(yaw) or cid < 0:
		return false
	if FoliageStreamer.dir_to_chunk_id(pos.normalized()) != cid:
		return false
	var slot := int(_id_to_slot[plant_id])
	if (int(flags[slot]) & FLAG_REMOVED) != 0:
		return false
	if not _move_chunk(slot, cid):
		return false
	positions[slot] = pos
	scales[slot] = scl
	yaws[slot] = yaw
	flags[slot] = flags[slot] | FLAG_MODIFIED
	return true


func set_species(plant_id: int, species_id: String, harvestable: bool) -> bool:
	if not _id_to_slot.has(plant_id) or species_id.is_empty():
		return false
	var slot := int(_id_to_slot[plant_id])
	if (int(flags[slot]) & FLAG_REMOVED) != 0:
		return false
	var sidx := register_species(species_id)
	if sidx < 0 or sidx > 255:
		return false
	species_idx[slot] = sidx
	var f := int(flags[slot]) | FLAG_MODIFIED
	if harvestable:
		f |= FLAG_HARVESTABLE
	else:
		f &= ~FLAG_HARVESTABLE
	flags[slot] = f
	return true


func save_deltas(path: String) -> Dictionary:
	if auto_save_paused:
		return {"ok": false, "error_code": &"AUTO_SAVE_PAUSED", "reason": "Incompatible or corrupt save detected earlier."}
	var delta_slots: PackedInt32Array = PackedInt32Array()
	var dirty_mask := FLAG_MODIFIED | FLAG_PLAYER_PLACED | FLAG_REMOVED
	for i in range(ids.size()):
		if (int(flags[i]) & dirty_mask) != 0:
			delta_slots.append(i)

	var payload := StreamPeerBuffer.new()
	payload.big_endian = false
	payload.put_u16(species_names.size())
	for name_str in species_names:
		var utf := name_str.to_utf8_buffer()
		payload.put_u16(utf.size())
		if utf.size() > 0:
			payload.put_data(utf)
	for slot in delta_slots:
		payload.put_64(int(ids[slot]))
		payload.put_u16(int(species_idx[slot]))
		var p := positions[slot]
		payload.put_float(p.x)
		payload.put_float(p.y)
		payload.put_float(p.z)
		payload.put_float(float(scales[slot]))
		payload.put_float(float(yaws[slot]))
		payload.put_float(float(healths[slot]))
		payload.put_float(float(ages[slot]))
		payload.put_u8(int(growth_stages[slot]))
		# Preserve the current chunk separately from the stable plant ID's origin chunk.
		# Bit 7 marks the extended v1 record; bits 4..6 hold the upper 3 chunk bits.
		var current_cid := int(chunk_ids[slot])
		var encoded_flags := (int(flags[slot]) & 0x0F) | (((current_cid >> 16) & 0x07) << 4) | 0x80
		payload.put_u8(encoded_flags)
		payload.put_u16(current_cid & 0xFFFF)

	var payload_bytes := payload.data_array
	var crc := _crc32(payload_bytes)
	var absolute_path := ProjectSettings.globalize_path(path)
	var parent_dir := absolute_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent_dir):
		var mkdir_err := DirAccess.make_dir_recursive_absolute(parent_dir)
		if mkdir_err != OK:
			return {"ok": false, "error_code": &"IO_ERROR", "reason": "Cannot create save directory."}
	var tmp_path := path + ".tmp"
	var fa := FileAccess.open(tmp_path, FileAccess.WRITE)
	if fa == null:
		return {"ok": false, "error_code": &"IO_ERROR", "reason": "Cannot open temp save file."}
	fa.big_endian = false
	fa.store_buffer(MAGIC.to_ascii_buffer())
	fa.store_16(SCHEMA_VERSION)
	fa.store_16(MANIFEST_VERSION)
	fa.store_64(world_seed)
	fa.store_32(delta_slots.size())
	fa.store_32(crc)
	fa.store_buffer(payload_bytes)
	fa.close()

	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp_path), ProjectSettings.globalize_path(path))
	if err != OK:
		return {"ok": false, "error_code": &"RENAME_FAILED", "reason": "Atomic rename failed: %d" % err}
	return {"ok": true, "error_code": &"", "saved_count": delta_slots.size(), "bytes": HEADER_BYTES + payload_bytes.size()}


func load_deltas(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": true, "error_code": &"", "loaded_count": 0}
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		return {"ok": false, "error_code": &"IO_ERROR", "reason": "Cannot open save file."}
	fa.big_endian = false
	var file_len := fa.get_length()
	if file_len < HEADER_BYTES:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "File shorter than header."}
	var magic_str := fa.get_buffer(4).get_string_from_ascii()
	var schema_ver := fa.get_16()
	var manifest_ver := fa.get_16()
	var seed_val := fa.get_64()
	var rec_count := fa.get_32()
	var stored_crc := fa.get_32()
	if magic_str != MAGIC:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid magic header."}
	if schema_ver != SCHEMA_VERSION or manifest_ver != MANIFEST_VERSION:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_INCOMPATIBLE", "reason": "Unsupported schema or manifest version."}
	if rec_count > 1000000:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Record count exceeds safety limit."}
	var payload_bytes := fa.get_buffer(file_len - HEADER_BYTES)
	fa.close()
	if _crc32(payload_bytes) != stored_crc:
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Payload CRC32 mismatch."}
	var sp := StreamPeerBuffer.new()
	sp.big_endian = false
	sp.data_array = payload_bytes
	if sp.get_available_bytes() < 2:
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Missing species table."}
	var sp_count := sp.get_u16()
	if sp_count > 256:
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Species table exceeds byte index limit."}
	var loaded_species: Array[String] = []
	var species_seen: Dictionary = {}
	for _i in range(sp_count):
		if sp.get_available_bytes() < 2:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Truncated species entry."}
		var nlen := sp.get_u16()
		if nlen <= 0 or nlen > 1024 or sp.get_available_bytes() < nlen:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid or truncated species name."}
		var got := sp.get_data(nlen)
		if got[0] != OK:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Cannot read species name."}
		var sname := (got[1] as PackedByteArray).get_string_from_utf8()
		if sname.is_empty() or species_seen.has(sname):
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Empty or duplicate species name."}
		species_seen[sname] = true
		loaded_species.append(sname)
	if sp.get_available_bytes() != rec_count * PLANT_RECORD_BYTES:
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Exact record length mismatch."}
	var records: Array[Dictionary] = []
	var record_ids: Dictionary = {}
	for _i in range(rec_count):
		var pid := sp.get_64()
		var sidx := sp.get_u16()
		var pos := Vector3(sp.get_float(), sp.get_float(), sp.get_float())
		var scl := sp.get_float()
		var yaw := sp.get_float()
		var hp := sp.get_float()
		var age_s := sp.get_float()
		var growth := sp.get_u8()
		var encoded_flags := sp.get_u8()
		var reserved := sp.get_u16()
		var cid := -1
		var f := encoded_flags
		var has_current_chunk := (encoded_flags & 0x80) != 0
		if has_current_chunk:
			cid = (reserved & 0xFFFF) | (((encoded_flags >> 4) & 0x07) << 16)
			f = encoded_flags & 0x0F
		if pid < 0 or record_ids.has(pid) or sidx >= loaded_species.size():
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid ID, duplicate ID, or species index."}
		if not pos.is_finite() or pos.length_squared() < 0.000001 or not is_finite(scl) or scl <= 0.0:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid transform in record."}
		if not is_finite(yaw) or not is_finite(hp) or hp < 0.0 or hp > 1.0 or not is_finite(age_s) or age_s < 0.0:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid lifecycle values in record."}
		if not has_current_chunk:
			cid = FoliageStreamer.dir_to_chunk_id(pos.normalized())
		if cid < 0 or cid > 0x7FFFF or FoliageStreamer.dir_to_chunk_id(pos.normalized()) != cid:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Stored chunk does not match plant position."}
		record_ids[pid] = true
		records.append({
			"id": pid, "species": loaded_species[sidx], "position": pos,
			"scale": scl, "yaw": yaw, "health": hp, "age": age_s,
			"growth": growth, "flags": f, "chunk_id": cid,
		})
	var before := snapshot()
	for rec in records:
		var pid: int = rec.id
		var cid: int = rec.chunk_id
		var sidx := register_species(String(rec.species))
		if sidx < 0 or sidx > 255:
			restore(before)
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_INCOMPATIBLE", "reason": "Current species table cannot represent save."}
		if _id_to_slot.has(pid):
			var slot := int(_id_to_slot[pid])
			if not _move_chunk(slot, cid):
				restore(before)
				auto_save_paused = true
				return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Existing chunk index is inconsistent."}
			species_idx[slot] = sidx
			positions[slot] = rec.position
			scales[slot] = rec.scale
			yaws[slot] = rec.yaw
			healths[slot] = rec.health
			ages[slot] = rec.age
			growth_stages[slot] = rec.growth
			flags[slot] = rec.flags
		else:
			if add_record(pid, String(rec.species), rec.position, rec.scale, rec.yaw, cid, rec.flags, rec.growth, rec.health, rec.age) < 0:
				restore(before)
				auto_save_paused = true
				return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Record could not be committed."}
		var local_idx: int = pid & 0xFFFF
		if local_idx >= 32768:
			var next_c := local_idx - 32768 + 1
			if next_c > int(_chunk_player_counter.get(cid, 0)):
				_chunk_player_counter[cid] = next_c
	world_seed = seed_val
	auto_save_paused = false
	return {"ok": true, "error_code": &"", "loaded_count": records.size()}


static func _crc32(data: PackedByteArray) -> int:
	var crc: int = 0xFFFFFFFF
	for b in data:
		crc ^= int(b)
		for _j in range(8):
			if (crc & 1) != 0:
				crc = ((crc >> 1) & 0x7FFFFFFF) ^ 0xEDB88320
			else:
				crc = (crc >> 1) & 0x7FFFFFFF
	return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF
