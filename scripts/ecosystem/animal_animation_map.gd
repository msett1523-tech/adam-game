class_name AnimalAnimationMap
extends RefCounted
## Verified animation alias map across all 12 Quaternius glTF files (exact case-sensitive clip names).

const UNGULATE_MAP: Dictionary = {
	&"idle":      ["Idle", "Idle_2"],
	&"walk":      ["Walk"],
	&"run":       ["Gallop"],
	&"eat":       ["Eating"],
	&"attack":    ["Attack_Headbutt", "Attack_Kick"],
	&"death":     ["Death"],
	&"hit_react": ["Idle_HitReact1", "Idle_HitReact2"],
	&"jump":      ["Gallop_Jump", "Jump_toIdle"],
	&"sleep":     ["Idle_Headlow", "Idle_2"], # Fallback: no dedicated Sleep clip
}

const CANID_MAP: Dictionary = {
	&"idle":      ["Idle", "Idle_2"],
	&"walk":      ["Walk"],
	&"run":       ["Gallop"],
	&"eat":       ["Eating"],
	&"attack":    ["Attack"],
	&"death":     ["Death"],
	&"hit_react": ["Idle_HitReact1", "Idle_HitReact2"],
	&"jump":      ["Gallop_Jump", "Jump_ToIdle"], # Capital T in canid family!
	&"sleep":     ["Idle_2_HeadLow", "Idle_2"], # Fallback: no dedicated Sleep clip
}

var _warned: Dictionary = {}


func resolve(species_id: StringName, alias: StringName, available_clips: PackedStringArray) -> String:
	var spec := AnimalSpecies.get_spec(species_id)
	var table: Dictionary = CANID_MAP if String(spec.get("rig", "ungulate")) == "canid" else UNGULATE_MAP
	var candidates: Array = table.get(alias, ["Idle"])
	if alias == &"sleep":
		var key := "%s:sleep" % String(species_id)
		if not _warned.has(key):
			_warned[key] = true
			push_warning("AnimalAnimationMap: %s has no dedicated Sleep clip; using fallback." % String(species_id))
	for c in candidates:
		if available_clips.has(String(c)):
			return String(c)
	return available_clips[0] if available_clips.size() > 0 else ""
