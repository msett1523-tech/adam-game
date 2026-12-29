## 100k-record packed-array, chunk-integrity and delta persistence regression.
extends SceneTree

func _init() -> void:
	var reg := PlantRegistry.new()
	var total := 100000
	var chunk_local: Dictionary = {}
	for i in range(total):
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(total)
		var ring := sqrt(maxf(0.0, 1.0 - y * y))
		var phi := TAU * 0.6180339887498948 * float(i)
		var dir := Vector3(cos(phi) * ring, y, sin(phi) * ring)
		var cid := FoliageStreamer.dir_to_chunk_id(dir)
		var local_idx := int(chunk_local.get(cid, 0))
		chunk_local[cid] = local_idx + 1
		var pid := PlantRegistry.pack_plant_id(cid, local_idx)
		if reg.add_record(pid, "canopy_tree", dir * 30000.0, 1.0, 0.0, cid, PlantRegistry.FLAG_MODIFIED if i < 5 else 0) < 0:
			push_error("FAIL: registry rejected generated record %d" % i)
			quit(1)
			return
	if reg.count() != total:
		push_error("FAIL: count mismatch")
		quit(1)
		return
	var save_path := "user://test_plants.bin"
	var sres := reg.save_deltas(save_path)
	if not bool(sres["ok"]) or int(sres["saved_count"]) != 5:
		push_error("FAIL: save_deltas failed")
		quit(1)
		return
	var reg2 := PlantRegistry.new()
	var lres := reg2.load_deltas(save_path)
	if not bool(lres["ok"]) or int(lres["loaded_count"]) != 5:
		push_error("FAIL: load_deltas round-trip failed")
		quit(1)
		return
	for cid in reg2._chunk_to_slots:
		for slot in reg2.get_chunk_slots(cid):
			if reg2.chunk_ids[slot] != cid or FoliageStreamer.dir_to_chunk_id(reg2.positions[slot].normalized()) != cid:
				push_error("FAIL: loaded chunk mapping mismatch")
				quit(1)
				return
	print("PASS: test_plant_registry (100,000 SoA + 42B current-chunk delta round-trip)")
	quit(0)
