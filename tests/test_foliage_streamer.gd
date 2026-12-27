extends SceneTree

func _init() -> void:
	var fs := FoliageStreamer.new()
	var test_dirs := [
		Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1),
		Vector3(1, 1, 0), Vector3(1, -1, 0), Vector3(0, 1, 1), Vector3(0, 1, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1),
		Vector3(1, 1, 1), Vector3(1, 1, -1), Vector3(1, -1, 1), Vector3(1, -1, -1),
		Vector3(-1, 1, 1), Vector3(-1, 1, -1), Vector3(-1, -1, 1), Vector3(-1, -1, -1),
	]
	for q in [&"LOW", &"MED", &"HIGH"]:
		fs.quality = q
		var cfg := fs.get_config()
		for d in test_dirs:
			var sel := fs.select_chunks_in_radius(d, float(cfg["load_radius"]))
			if sel.size() > int(cfg["hard_cap"]):
				push_error("FAIL: %s exceeded cap %d with %d" % [String(q), int(cfg["hard_cap"]), sel.size()])
				quit(1)
				return
			var seen := {}
			for cid in sel:
				if seen.has(cid):
					push_error("FAIL: duplicate chunk_id %d" % cid)
					quit(1)
					return
				seen[cid] = true
	print("PASS: test_foliage_streamer (6 faces + 6 edges + 8 corners x 3 presets)")
	quit(0)
