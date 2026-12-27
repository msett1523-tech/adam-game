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
	if _species_to_idx.has(species_id):
		return int(_species_to_idx[species_id])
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
	_id_to_slot.clear()
	_chunk_to_slots.clear()
	_chunk_player_counter.clear()


func reserve(capacity: int) -> void:
	ids.resize(capacity)
	species_idx.resize(capacity)
	positions.resize(capacity)
	scales.resize(capacity)
	yaws.resize(capacity)
	healths.resize(capacity)
	ages.resize(capacity)
	growth_stages.resize(capacity)
	chunk_ids.resize(capacity)
	flags.resize(capacity)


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
	var sidx := register_species(species_id)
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
	if not _id_to_slot.has(plant_id):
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
		payload.put_u8(int(flags[slot]))
		payload.put_u16(0) # reserved

	var payload_bytes := payload.data_array
	var crc := _crc32(payload_bytes)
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
	var _manifest_ver := fa.get_16()
	var seed_val := fa.get_64()
	var rec_count := fa.get_32()
	var stored_crc := fa.get_32()

	if magic_str != MAGIC:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Invalid magic header."}
	if schema_ver != SCHEMA_VERSION:
		fa.close()
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_INCOMPATIBLE", "reason": "Unsupported schema version: %d" % schema_ver}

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
	var loaded_species: Array[String] = []
	for _i in range(sp_count):
		if sp.get_available_bytes() < 2:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Truncated species entry."}
		var nlen := sp.get_u16()
		if sp.get_available_bytes() < nlen:
			auto_save_paused = true
			return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Truncated species name."}
		var got := sp.get_data(nlen)
		loaded_species.append((got[1] as PackedByteArray).get_string_from_utf8())

	var expected_rem := rec_count * PLANT_RECORD_BYTES
	if sp.get_available_bytes() != expected_rem:
		auto_save_paused = true
		return {"ok": false, "error_code": &"SAVE_CORRUPT", "reason": "Exact record length mismatch."}

	world_seed = seed_val
	for _i in range(rec_count):
		var pid := sp.get_64()
		var sidx := sp.get_u16()
		var pos := Vector3(sp.get_float(), sp.get_float(), sp.get_float())
		var scl := sp.get_float()
		var yaw := sp.get_float()
		var hp := sp.get_float()
		var age_s := sp.get_float()
		var growth := sp.get_u8()
		var f := sp.get_u8()
		var _res := sp.get_u16()
		var sname := loaded_species[sidx] if sidx < loaded_species.size() else "grass_clump"
		var cid := (pid >> 16) & 0xFFFFFF
		if _id_to_slot.has(pid):
			var slot := int(_id_to_slot[pid])
			positions[slot] = pos
			scales[slot] = scl
			yaws[slot] = yaw
			healths[slot] = hp
			ages[slot] = age_s
			growth_stages[slot] = growth
			flags[slot] = f
		else:
			add_record(pid, sname, pos, scl, yaw, cid, f, growth, hp, age_s)
		var local_idx := pid & 0xFFFF
		if local_idx >= 32768:
			var next_c := local_idx - 32768 + 1
			if next_c > int(_chunk_player_counter.get(cid, 0)):
				_chunk_player_counter[cid] = next_c

	return {"ok": true, "error_code": &"", "loaded_count": rec_count}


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
