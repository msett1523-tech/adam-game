extends SceneTree

func _init() -> void:
	var mapper := AnimalAnimationMap.new()
	var ung := PackedStringArray(["Attack_Headbutt", "Attack_Kick", "Death", "Eating", "Gallop", "Gallop_Jump", "Idle", "Idle_2", "Idle_Headlow", "Idle_HitReact1", "Idle_HitReact2", "Jump_toIdle", "Walk"])
	var can := PackedStringArray(["Attack", "Death", "Eating", "Gallop", "Gallop_Jump", "Idle", "Idle_2", "Idle_2_HeadLow", "Idle_HitReact1", "Idle_HitReact2", "Jump_ToIdle", "Walk"])
	var aliases: Array[StringName] = [&"idle", &"walk", &"run", &"eat", &"attack", &"death", &"hit_react", &"jump", &"sleep"]
	for sp in AnimalSpecies.DATA.keys():
		var clips := can if String(AnimalSpecies.get_spec(sp)["rig"]) == "canid" else ung
		for al in aliases:
			var resolved := mapper.resolve(sp, al, clips)
			if resolved.is_empty():
				push_error("FAIL: %s missing alias %s" % [String(sp), String(al)])
				quit(1)
				return
	print("PASS: test_animation_mapping (12 species x 9 aliases)")
	quit(0)
