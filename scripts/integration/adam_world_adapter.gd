class_name AdamWorldAdapter
extends Node
## Bridge: world/ecosystem <-> AdamMind <-> UI. Parses without those systems present.

signal thought_relayed(thought_text: String, mood: String, intent: String, confidence: float)
signal rule_relayed(rule_summary: String, confidence: float, shot_count: int)

const MIND_PATH: String = "res://scripts/adam/adam_mind.gd"
const SPECIES_PATH: String = "res://scripts/ecosystem/animal_species.gd"
const FEEDABLE: Array = ["grass", "berry", "fruit", "crop", "meat"]

## Optional: assign adam_ui.gd here and it is created and attached on ready.
@export var ui_script: Script

var world: Node = null  # PlanetWorld
var ecosystem: Node = null  # EcosystemManager
var mind: Node = null  # AdamMind
var item_inventory: Dictionary = {}
var _pending_events: Array = []
var _clock: float = 0.0
var _species: Script = null


func _ready() -> void:
	_ensure_mind()
	if ui_script != null:
		var ui: Node = ui_script.new() as Node
		if ui != null:
			attach_ui.call_deferred(ui)


func _process(delta: float) -> void:
	_clock += delta


## Call any subset; null keeps the current one.
func bind(p_world: Node, p_ecosystem: Node, p_mind: Node = null) -> void:
	if p_world != null:
		world = p_world
	if p_ecosystem != null:
		ecosystem = p_ecosystem
	if p_mind != null:
		_set_mind(p_mind)


func attach_ui(ui: Node) -> void:
	if ui == null:
		return
	_ensure_mind()
	if ui.get_parent() == null:
		add_child(ui)
	elif ui.get_parent() != self:
		ui.reparent(self)
	if ui.has_method("bind_adapter"):
		ui.call("bind_adapter", self)
	else:
		push_warning("AdamWorldAdapter: UI has no bind_adapter(adapter).")


func read_needs_readonly() -> Dictionary:
	if mind == null:
		return {}
	var needs: Dictionary = mind.get("needs")
	return needs.duplicate()


func get_debug_snapshot() -> Dictionary:
	if mind == null or not mind.has_method("get_debug_snapshot"):
		return {}
	var snapshot: Dictionary = mind.call("get_debug_snapshot")
	return snapshot


func send_sky_voice(text: String, tone: String = "calm") -> void:
	if mind != null:
		mind.call("receive_sky_voice", text, tone)


func send_subconscious_cue(cue: String, intensity: float) -> void:
	if mind != null:
		mind.call("push_subconscious_cue", cue, clampf(intensity, 0.0, 1.0))


## For body/world code: report something that happened (see INTERFACE_CONTRACT.md).
func push_event(event: Dictionary) -> void:
	_pending_events.append(event.duplicate(true))


func capture_state() -> Dictionary:
	_ensure_mind()
	var saved: Dictionary = mind.call("save_state") if mind != null else {}
	return {"clock": _clock, "inventory": item_inventory.duplicate(true), "events": _pending_events.duplicate(true), "mind": saved}


func restore_state(state: Dictionary) -> void:
	_ensure_mind()
	item_inventory = state["inventory"].duplicate(true)
	_pending_events = state["events"].duplicate(true)
	_clock = state["clock"]
	if mind != null and not state["mind"].is_empty():
		mind.call("load_state", state["mind"])


## Body calls this once per second.
func tick_mind(adam_pos: Vector3, adam_up: Vector3) -> Dictionary:
	if mind == null:
		return {}
	var command: Dictionary = mind.call("tick", build_world_context(adam_pos, adam_up))
	return command


func count_feedable_food() -> int:
	var total: int = 0
	for k: String in FEEDABLE:
		total += int(item_inventory.get(k, 0))
	return total


func pick_compatible_food(species_id: StringName) -> String:
	if _species == null and ResourceLoader.exists(SPECIES_PATH):
		_species = load(SPECIES_PATH) as Script
	if _species == null:
		return ""
	for k: String in FEEDABLE:
		if int(item_inventory.get(k, 0)) > 0 and bool(_species.call("is_food_compatible", species_id, k)):
			return k
	return ""


func build_world_context(adam_pos: Vector3, adam_up: Vector3, perception_radius: float = 120.0) -> Dictionary:
	var status: Dictionary = {}
	var entities: Array = []
	var sheltered: bool = false
	if world != null:
		status = world.call("get_world_status")
		entities.append_array(world.call("get_nearby_features", adam_pos, perception_radius))
		sheltered = bool(world.call("is_sheltered", adam_pos))
	if ecosystem != null:
		var nearby: Array = ecosystem.call("get_nearby_animals", adam_pos, perception_radius)
		for animal: Dictionary in nearby:
			if bool(animal["alive"]):
				entities.append(_animal_entity(animal))
	var events: Array = _pending_events.duplicate(true)
	_pending_events.clear()
	return {
		"time": _clock,  # adapter clock: always moves forward
		"day_phase": str(status.get("day_phase", "day")),
		"position": adam_pos,
		"up": adam_up,
		"sheltered": sheltered,
		"inventory": {"food": count_feedable_food()},
		"weather": status.get("weather", {"sky": "clear", "wind": 0.2, "temperature": 0.65, "temp_trend": 0.0}),
		"entities": entities,
		"events": events,
	}


func execute_action(command: Dictionary, adam_pos: Vector3) -> Dictionary:
	var intent: String = str(command.get("intent", "explore"))
	if not intent in ["feed_animal", "tame_attempt", "hunt_strike"]:
		return {"ok": true, "error_code": &"", "intent": intent}
	if ecosystem == null:
		return {"ok": false, "error_code": &"NO_ECOSYSTEM"}
	var id: int = int(str(command.get("target_id", "")))
	var info: Dictionary = ecosystem.call("get_animal_info", id)
	if info.is_empty():
		return {"ok": false, "error_code": &"NOT_FOUND"}
	var species: String = str(info["species_id"])
	var result: Dictionary = {}
	if intent == "hunt_strike":
		result = ecosystem.call("hunt_animal", id, 0.6, adam_pos)
		if bool(result["ok"]) and bool(result["delta"].get("killed", false)):
			var harvest: Dictionary = ecosystem.call("harvest_animal", id, adam_pos)
			if bool(harvest["ok"]):
				# Stored, not eaten: no "ate" event here.
				for k: String in harvest["items"]:
					item_inventory[k] = int(item_inventory.get(k, 0)) + int(harvest["items"][k])
		return result
	var food: String = pick_compatible_food(StringName(species))
	if food.is_empty():
		return {"ok": false, "error_code": &"NO_FOOD"}
	if intent == "feed_animal":
		result = ecosystem.call("feed_animal", id, food, adam_pos, item_inventory)
		if bool(result["ok"]):
			push_event({"type": "fed", "subject": species, "intensity": 0.4})
	else:
		result = ecosystem.call("tame_animal", id, 0.25, adam_pos)
		if bool(result["ok"]) and result["delta"].get("tame_status", &"") == &"tamed":
			push_event({"type": "tamed", "subject": species, "intensity": 0.85})
	return result


func _animal_entity(animal: Dictionary) -> Dictionary:
	var species: StringName = StringName(str(animal["species_id"]))
	var tamed: bool = str(animal.get("tame_status", "wild")) == "tamed"
	var spec: Dictionary = {}
	if _species == null and ResourceLoader.exists(SPECIES_PATH):
		_species = load(SPECIES_PATH) as Script
	if _species != null:
		spec = _species.call("get_spec", species)
	var category: String = "companion" if tamed else str(spec.get("default_category", "unknown"))
	var entry: Dictionary = {"id": str(animal["id"]), "kind": str(species), "category": category, "position": animal["position"], "distance": float(animal["distance"]), "tamed": tamed}
	if category == "unknown" and bool(spec.get("tameable", false)):
		entry["tameable"] = true
	if tamed:
		entry["weak"] = float(animal["health"]) < 0.4
		entry["fed"] = float(animal["hunger"]) < 0.35 or pick_compatible_food(species).is_empty()
		entry["adult"] = str(animal["growth_stage"]) == "adult"
		entry["sex"] = str(animal["sex"])
	return entry


func _ensure_mind() -> void:
	if mind == null and ResourceLoader.exists(MIND_PATH):
		var script: Script = load(MIND_PATH) as Script
		if script != null and script.can_instantiate():
			_set_mind(script.new() as Node)


func _set_mind(new_mind: Node) -> void:
	if mind != null and mind.get_parent() == self:
		mind.queue_free()
	mind = new_mind
	if mind.get_parent() == null:
		add_child(mind)
	_clock = maxf(_clock, float(mind.get("clock")))
	mind.connect("thought_updated", _on_thought)
	mind.connect("rule_learned", _on_rule)


func _on_thought(text: String, mood: String, intent: String, confidence: float) -> void:
	thought_relayed.emit(text, mood, intent, confidence)


func _on_rule(summary: String, confidence: float, shots: int) -> void:
	rule_relayed.emit(summary, confidence, shots)
