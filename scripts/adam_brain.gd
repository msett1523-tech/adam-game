extends Node
## Utility-based autonomous intent selection, evaluated once per second.

signal intent_changed(action: String, thought: String)

var adam: Node3D
var needs: Node
var planet: Node3D
var forage_spawner: Node
var current_action: String = "Observing"
var current_thought: String = "A quiet place beneath an unfamiliar sky."
var _tick: float = 0.0
var _cue_scores: Dictionary = {}
var _last_cue: String = ""

func configure(owner_adam: Node3D, owner_needs: Node, owner_planet: Node3D) -> void:
	adam = owner_adam
	needs = owner_needs
	planet = owner_planet
	var tree := get_tree()
	var scene: Node = tree.current_scene if tree != null else null
	forage_spawner = scene.get_node_or_null("ForageSpawner") if scene != null else null

func push_subconscious_cue(cue: String) -> void:
	## Cues are interpreted as quiet impulses; raw cue text is never shown as a thought.
	var key := cue.strip_edges().to_lower()
	if key.is_empty():
		return
	_last_cue = key
	_cue_scores[key] = 12.0
	if key.contains("food") or key.contains("fruit"):
		current_thought = "There may be something nourishing nearby."
	elif key.contains("water") or key.contains("drink"):
		current_thought = "My throat feels dry; I should seek water."
	elif key.contains("rest") or key.contains("sleep"):
		current_thought = "My limbs feel heavy. A little rest may help."
	elif key.contains("shelter") or key.contains("safe"):
		current_thought = "I should find a calmer place to pause."
	else:
		current_thought = "Something stirs at the edge of my attention."


func receive_owner_message(message: String) -> String:
	## Lightweight local dialogue bridge. This is not an external generative AI model.
	var text := message.strip_edges().to_lower()
	if text.is_empty():
		return "ဘာပြောချင်တာလဲ။ ငါ နားထောင်နေတယ်။"
	push_subconscious_cue(text)
	if text.contains("နေကောင်း") or text.contains("ဘယ်လိုနေလဲ") or text.contains("how are you"):
		return "ငါ အခု ဒီနေရာမှာ ရှိနေတယ်။ ငါ့အခြေအနေကိုလည်း စောင့်ကြည့်နေတယ်။ " + current_thought
	if text.contains("ဘာလုပ်") or text.contains("ဘာလုပ်နေလဲ") or text.contains("what are you doing"):
		return "အခု ငါ့လုပ်ဆောင်ချက်က " + current_action + " ပါ။ " + current_thought
	if text.contains("စား") or text.contains("အစာ") or text.contains("food") or text.contains("hungry"):
		return "အစာနဲ့ပတ်သက်ပြီး ငါ့အတွေးကို ပြောင်းလိုက်ပြီ။ " + current_thought
	if text.contains("ရေ") or text.contains("သောက်") or text.contains("water") or text.contains("thirst"):
		return "ရေလိုအပ်မှုကို သတိထားမိတယ်။ " + current_thought
	if text.contains("အိပ်") or text.contains("နား") or text.contains("sleep") or text.contains("rest"):
		return "နားဖို့လိုမလို ငါ့အခြေအနေကို စဉ်းစားနေတယ်။ " + current_thought
	if text.contains("ကြောက်") or text.contains("လုံခြုံ") or text.contains("safe"):
		return "လုံခြုံမှုကို အရေးထားမယ်။ " + current_thought
	return "မင်းပြောတာကို ငါ လက်ခံရရှိတယ်။ ငါ့လက်ရှိအတွေးက — " + current_thought

func _ready() -> void:
	var clock := get_node_or_null("/root/SimulationClock")
	if clock and not clock.is_connected("tick", _on_simulation_tick):
		clock.connect("tick", _on_simulation_tick)

func _on_simulation_tick(delta: float, _tick_index: int, _world_seconds: float) -> void:
	_tick += delta
	while _tick >= 1.0:
		_tick -= 1.0
		_evaluate_needs()
		_choose_intent()

func capture_state() -> Dictionary:
	return {
		"current_action": current_action,
		"current_thought": current_thought,
		"tick_accumulator": _tick,
		"cue_scores": _cue_scores.duplicate(true),
		"last_cue": _last_cue
	}

static func validate_state(state: Dictionary) -> bool:
	var action := String(state.get("current_action", ""))
	var thought := String(state.get("current_thought", ""))
	var tick_accumulator := float(state.get("tick_accumulator", NAN))
	var cues: Variant = state.get("cue_scores", null)
	if action.is_empty() or thought.is_empty() or not is_finite(tick_accumulator):
		return false
	if tick_accumulator < 0.0 or tick_accumulator >= 1.0 or not cues is Dictionary:
		return false
	for key in cues:
		if String(key).is_empty() or not is_finite(float(cues[key])):
			return false
	return true

func restore_state(state: Dictionary) -> bool:
	if not validate_state(state):
		return false
	current_action = String(state.current_action)
	current_thought = String(state.current_thought)
	_tick = float(state.tick_accumulator)
	_cue_scores = state.cue_scores.duplicate(true)
	_last_cue = String(state.get("last_cue", ""))
	intent_changed.emit(current_action, current_thought)
	return true

func _evaluate_needs() -> void:
	if not adam or not needs:
		return
	var temp: float = adam.get_surface_temperature()
	var comfortable := temp >= 12.0 and temp <= 30.0
	needs.update_environment(temp, comfortable)

func _choose_intent() -> void:
	if not adam or not needs:
		return
	if adam.has_method("is_manual_control_active") and adam.is_manual_control_active():
		return
	var scores := {
		"Eat": (100.0 - needs.hunger) * 1.35,
		"Drink": (100.0 - needs.thirst) * 1.55,
		"Sleep": (100.0 - needs.sleep) * 1.15,
		"Seek warmth": (100.0 - needs.warmth) * 1.0,
		"Find safety": (100.0 - needs.safety) * 1.3,
		"Explore": (100.0 - needs.curiosity) * 0.72,
		"Observe": (100.0 - needs.loneliness) * 0.42
	}
	for key in _cue_scores.keys():
		scores["Explore"] = float(scores["Explore"]) + float(_cue_scores[key])
		_cue_scores[key] = maxf(0.0, float(_cue_scores[key]) - 1.0)
	var chosen := "Explore"
	var best := -1.0
	for key in scores:
		if float(scores[key]) > best:
			best = float(scores[key])
			chosen = key
	var thought := "I wonder what lies beyond the next rise."
	match chosen:
		"Eat":
			thought = "I need food. Those plants may bear something useful."
			_seek_forage("Eat")
		"Drink":
			thought = "My mouth is dry. I should look for something to drink."
			_seek_forage("Drink")
		"Sleep":
			thought = "I can go no farther until I rest."
			adam.begin_rest(5.0)
			needs.restore_need("sleep", 14.0)
		"Seek warmth":
			thought = "The air is uncomfortable. I should find a warmer place."
			_explore_step()
		"Find safety":
			thought = "I feel exposed here. I should move to calmer ground."
			_explore_step()
		"Observe":
			thought = "I am alone beneath this wide and silent sky."
			adam.begin_rest(2.0)
			needs.restore_need("loneliness", 2.0)
		_:
			thought = "I wonder what lies beyond the next rise."
			_explore_step()
	current_action = chosen
	current_thought = thought
	intent_changed.emit(current_action, current_thought)

func _seek_forage(action_name: String) -> void:
	if forage_spawner and forage_spawner.has_method("find_nearest_resource"):
		var target: Node3D = forage_spawner.find_nearest_resource(adam.global_position)
		if target:
			adam.set_intent(action_name, target.global_position)
			if adam.global_position.distance_to(target.global_position) < 4.0:
				var reward: Dictionary = target.harvest()
				needs.restore_need("hunger", float(reward.get("hunger", 0.0)))
				needs.restore_need("thirst", float(reward.get("thirst", 0.0)))
				var inventory: Node = adam.get_node_or_null("Inventory")
				if inventory and inventory.has_method("add_item"):
					inventory.add_item("berries", 1)
			return
	_explore_step()

func _explore_step() -> void:
	var up: Vector3 = adam.get_surface_direction()
	var axis := up.cross(Vector3.UP)
	if axis.length_squared() < 0.01:
		axis = up.cross(Vector3.RIGHT)
	var direction := Basis(axis.normalized(), 0.32) * up
	adam.set_intent("Exploring", direction, false)
	needs.restore_need("curiosity", 0.4)
