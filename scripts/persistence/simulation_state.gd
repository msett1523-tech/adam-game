extends Node
## Owns the simulation clock, freeze/resume and whole-world checkpoints.
## Do NOT parent simulation nodes under this one: they would inherit PROCESS_MODE_ALWAYS.

signal loaded(recovered: bool)
signal save_failed(error: Error)

const Store := preload("res://scripts/persistence/atomic_store.gd")
const AUTOSAVE_SEC: float = 30.0
const DAY_SEC: float = 1200.0

var save_path: String = "user://adam_world"
var sim_clock: float = 0.0
var frozen: bool = false
var save_blocked: bool = false
var participants: Dictionary = {}  # id -> Object
var world: Object = null
var ecosystem: Object = null
var adapter: Object = null
var behavior: Object = null
var _since_save: float = 0.0
var _since_behavior: float = 0.0


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Objects with capture_state()/restore_state(Dictionary) are asked; others have script variables copied.
func register(id: String, object: Object) -> void:
	participants[id] = object


func _process(delta: float) -> void:
	if not frozen:
		step(minf(delta, 0.25))  # a long stall never fast-forwards the world


func step(delta: float) -> void:
	if frozen:
		return
	sim_clock += delta
	if world != null:
		world.set("world_time", sim_clock)
		var t: float = fmod(sim_clock, DAY_SEC) / DAY_SEC
		world.set("day_phase", "dawn" if t < 0.1 else ("day" if t < 0.6 else ("dusk" if t < 0.7 else "night")))
	_since_behavior += delta
	if _since_behavior >= 1.0:
		_since_behavior -= 1.0
		if behavior != null and ecosystem != null:
			var events: Array = behavior.call("step", ecosystem, 1.0)
			for event: Dictionary in events:
				if adapter != null:
					adapter.call("push_event", event)
	_since_save += delta
	if _since_save >= AUTOSAVE_SEC:
		save_now()


func freeze() -> void:
	if frozen:
		return
	frozen = true
	if is_inside_tree():
		get_tree().paused = true
	save_now()


func resume() -> void:
	frozen = false
	if is_inside_tree():
		get_tree().paused = false


func save_now() -> Error:
	_since_save = 0.0
	if save_blocked:
		return ERR_LOCKED
	var sections: Dictionary = {}
	for id: String in participants:
		sections[id] = _capture(participants[id])
	var error: Error = Store.save_data(save_path, {"sim_clock": sim_clock, "since_behavior": _since_behavior, "sections": sections})
	if error != OK:
		save_failed.emit(error)
	return error


## Call once after every participant is registered. false = start a new world (or saves are unreadable).
func load_now() -> bool:
	var result: Dictionary = Store.load_data(save_path)
	if not result["ok"]:
		save_blocked = result["any_file"]  # never overwrite files we cannot read
		return false
	var data: Dictionary = result["data"]
	var sections: Dictionary = data.get("sections", {})
	for id: String in participants:
		if not sections.has(id):
			save_blocked = true
			push_error("Save lacks section: " + id)
			return false
	for id: String in participants:
		_restore(participants[id], sections[id])
	sim_clock = data["sim_clock"]
	_since_behavior = data["since_behavior"]
	save_blocked = false
	loaded.emit(result["recovered"])
	return true


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST:
			freeze()
		NOTIFICATION_APPLICATION_RESUMED:
			resume()


func _capture(object: Object) -> Dictionary:
	if object.has_method("capture_state"):
		return object.call("capture_state")
	var out: Dictionary = {}
	for property: Dictionary in object.get_property_list():
		if not int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		var value: Variant = object.get(property["name"])
		if typeof(value) in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL]:
			continue
		if value is Array or value is Dictionary:
			value = value.duplicate(true)
		out[property["name"]] = value
	return out


func _restore(object: Object, state: Dictionary) -> void:
	if object.has_method("restore_state"):
		object.call("restore_state", state)
		return
	for key: String in state:
		var current: Variant = object.get(key)
		if current is Array:
			current.assign(state[key])
		elif current is Dictionary:
			current.clear()
			current.merge(state[key].duplicate(true))
		else:
			object.set(key, state[key])
