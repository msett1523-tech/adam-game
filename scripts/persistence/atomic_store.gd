extends RefCounted
## Two alternating slots (.a/.b). A save only ever overwrites the slot that is NOT the newest valid one.

const MAGIC: String = "ADWS"
const VERSION: int = 1


static func save_data(base: String, data: Dictionary) -> Error:
	var a: Dictionary = _read(base + ".a")
	var b: Dictionary = _read(base + ".b")
	var gen_a: int = a.get("generation", 0)
	var gen_b: int = b.get("generation", 0)
	var target: String = base + (".b" if gen_a > gen_b else ".a")
	var generation: int = maxi(gen_a, gen_b) + 1
	var payload: PackedByteArray = var_to_bytes(data)
	var file: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_32(VERSION)
	file.store_64(generation)
	file.store_32(payload.size())
	file.store_buffer(_digest(generation, payload))
	file.store_buffer(payload)
	file.flush()
	file.close()
	return OK if _read(target).get("generation", 0) == generation else ERR_FILE_CORRUPT


## {ok, data, generation, recovered, any_file}
static func load_data(base: String) -> Dictionary:
	var a: Dictionary = _read(base + ".a")
	var b: Dictionary = _read(base + ".b")
	var any_file: bool = FileAccess.file_exists(base + ".a") or FileAccess.file_exists(base + ".b")
	var best: Dictionary = a if int(a.get("generation", 0)) >= int(b.get("generation", 0)) else b
	if best.is_empty():
		return {"ok": false, "any_file": any_file}
	var damaged: bool = (a.is_empty() and FileAccess.file_exists(base + ".a")) or (b.is_empty() and FileAccess.file_exists(base + ".b"))
	return {"ok": true, "data": best["data"], "generation": best["generation"], "recovered": damaged, "any_file": true}


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 52:
		return {}
	if file.get_buffer(4).get_string_from_ascii() != MAGIC or file.get_32() != VERSION:
		return {}
	var generation: int = file.get_64()
	var size: int = file.get_32()
	var digest: PackedByteArray = file.get_buffer(32)
	if size <= 0 or size != file.get_length() - 52:
		return {}
	var payload: PackedByteArray = file.get_buffer(size)
	if _digest(generation, payload) != digest:
		return {}
	var data: Variant = bytes_to_var(payload)  # never decodes Objects
	if not data is Dictionary:
		return {}
	return {"generation": generation, "data": data}


static func _digest(generation: int, payload: PackedByteArray) -> PackedByteArray:
	var head: PackedByteArray = PackedByteArray()
	head.resize(8)
	head.encode_u64(0, generation)
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(head)
	context.update(payload)
	return context.finish()
