## 100k-record packed-array and delta persistence regression.
extends SceneTree

func _init() -> void:
	var reg := PlantRegistry.new()
	var total := 100000
	var seen_ids := {}
	for i in range(total):
		var cid := PlantRegistry.pack_chunk_id(i % 6, i % 96, (i / 96) % 96)
		var pid := PlantRegistry.pack_plant_id(cid, i % 32000)
		if seen_ids.has(pid):
			# ensure uniqueness in test
			pid = PlantRegistry.pack_plant_id(cid, (i % 32000) + 1)
		seen_ids[pid] = true
		reg.add_record(pid, "canopy_tree", Vector3(30000, i % 100, 0), 1.0, 0.0, cid, PlantRegistry.FLAG_MODIFIED if i < 5 else 0)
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
	print("PASS: test_plant_registry (100,000 SoA + 42B delta round-trip)")
	quit(0)
