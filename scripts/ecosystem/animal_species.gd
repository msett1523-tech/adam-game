class_name AnimalSpecies
extends RefCounted
## Authoritative species table for the 12 Quaternius glTF models.

const DATA: Dictionary = {
	&"alpaca":      {"rig": "ungulate", "diet": "herbivore", "speed": 4.2, "tameable": true,  "cap": 40, "meat": 2, "hide": 2, "gestation": 120.0, "default_category": "prey"},
	&"bull":        {"rig": "ungulate", "diet": "herbivore", "speed": 4.5, "tameable": true,  "cap": 20, "meat": 4, "hide": 3, "gestation": 150.0, "default_category": "prey"},
	&"cow":         {"rig": "ungulate", "diet": "herbivore", "speed": 4.0, "tameable": true,  "cap": 40, "meat": 4, "hide": 3, "gestation": 150.0, "default_category": "prey"},
	&"deer":        {"rig": "ungulate", "diet": "herbivore", "speed": 6.5, "tameable": true,  "cap": 60, "meat": 3, "hide": 2, "gestation": 110.0, "default_category": "prey"},
	&"donkey":      {"rig": "ungulate", "diet": "herbivore", "speed": 4.8, "tameable": true,  "cap": 30, "meat": 2, "hide": 2, "gestation": 140.0, "default_category": "prey"},
	&"horse":       {"rig": "ungulate", "diet": "herbivore", "speed": 7.5, "tameable": true,  "cap": 35, "meat": 3, "hide": 3, "gestation": 150.0, "default_category": "prey"},
	&"horse_white": {"rig": "ungulate", "diet": "herbivore", "speed": 7.6, "tameable": true,  "cap": 15, "meat": 3, "hide": 3, "gestation": 150.0, "default_category": "prey"},
	&"stag":        {"rig": "ungulate", "diet": "herbivore", "speed": 6.8, "tameable": true,  "cap": 30, "meat": 3, "hide": 2, "gestation": 120.0, "default_category": "prey"},
	&"fox":         {"rig": "canid",    "diet": "omnivore",  "speed": 6.2, "tameable": true,  "cap": 30, "meat": 1, "hide": 1, "gestation": 90.0,  "default_category": "unknown"},
	&"husky":       {"rig": "canid",    "diet": "carnivore", "speed": 6.4, "tameable": true,  "cap": 16, "meat": 1, "hide": 1, "gestation": 90.0,  "default_category": "unknown"},
	&"shiba_inu":   {"rig": "canid",    "diet": "carnivore", "speed": 5.8, "tameable": true,  "cap": 16, "meat": 1, "hide": 1, "gestation": 90.0,  "default_category": "unknown"},
	&"wolf":        {"rig": "canid",    "diet": "carnivore", "speed": 7.0, "tameable": false, "cap": 24, "meat": 2, "hide": 2, "gestation": 100.0, "default_category": "predator"},
}

const FOOD_COMPATIBILITY: Dictionary = {
	"herbivore": ["grass", "berry", "fruit", "crop"],
	"omnivore":  ["berry", "fruit", "meat", "crop"],
	"carnivore": ["meat"],
}


static func get_spec(species_id: StringName) -> Dictionary:
	return DATA.get(species_id, {})


static func is_food_compatible(species_id: StringName, food_id: String) -> bool:
	var spec := get_spec(species_id)
	if spec.is_empty():
		return false
	var allowed: Array = FOOD_COMPATIBILITY.get(String(spec["diet"]), [])
	return allowed.has(food_id)
