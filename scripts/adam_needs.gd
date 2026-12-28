extends Node
## Seven continuously changing survival and inner-life needs.

signal needs_changed(values: Dictionary)

var hunger: float = 82.0
var thirst: float = 86.0
var sleep: float = 90.0
var warmth: float = 78.0
var safety: float = 92.0
var curiosity: float = 68.0
var loneliness: float = 72.0

var _elapsed: float = 0.0
var _next_emit_seconds: float = 2.0

func _ready() -> void:
	var clock := get_node_or_null("/root/SimulationClock")
	if clock and not clock.is_connected("tick", _on_simulation_tick):
		clock.connect("tick", _on_simulation_tick)

func _on_simulation_tick(delta: float, _tick_index: int, world_seconds: float) -> void:
	_elapsed += delta
	hunger = clampf(hunger - 0.075 * delta, 0.0, 100.0)
	thirst = clampf(thirst - 0.12 * delta, 0.0, 100.0)
	sleep = clampf(sleep - 0.045 * delta, 0.0, 100.0)
	curiosity = clampf(curiosity - 0.025 * delta, 0.0, 100.0)
	loneliness = clampf(loneliness - 0.012 * delta, 0.0, 100.0)
	if world_seconds + 0.0001 >= _next_emit_seconds:
		_next_emit_seconds = floorf(world_seconds / 2.0 + 1.0) * 2.0
		needs_changed.emit(get_values())

func update_environment(temperature: float, in_safe_place: bool) -> void:
	var comfort := 100.0 - absf(temperature - 20.0) * 2.2
	warmth = move_toward(warmth, clampf(comfort, 0.0, 100.0), 0.8)
	safety = move_toward(safety, 96.0 if in_safe_place else 55.0, 0.35)

func restore_need(need_name: String, amount: float) -> void:
	match need_name:
		"hunger": hunger = clampf(hunger + amount, 0.0, 100.0)
		"thirst": thirst = clampf(thirst + amount, 0.0, 100.0)
		"sleep": sleep = clampf(sleep + amount, 0.0, 100.0)
		"warmth": warmth = clampf(warmth + amount, 0.0, 100.0)
		"safety": safety = clampf(safety + amount, 0.0, 100.0)
		"curiosity": curiosity = clampf(curiosity + amount, 0.0, 100.0)
		"loneliness": loneliness = clampf(loneliness + amount, 0.0, 100.0)
	needs_changed.emit(get_values())

func capture_state() -> Dictionary:
	return {
		"hunger": hunger,
		"thirst": thirst,
		"sleep": sleep,
		"warmth": warmth,
		"safety": safety,
		"curiosity": curiosity,
		"loneliness": loneliness,
		"elapsed": _elapsed,
		"next_emit_seconds": _next_emit_seconds
	}

static func validate_state(state: Dictionary) -> bool:
	for key in ["hunger", "thirst", "sleep", "warmth", "safety", "curiosity", "loneliness", "elapsed", "next_emit_seconds"]:
		var value := float(state.get(key, NAN))
		if not is_finite(value):
			return false
	if float(state.get("elapsed", -1.0)) < 0.0 or float(state.get("next_emit_seconds", -1.0)) < 0.0:
		return false
	return true

func restore_state(state: Dictionary) -> bool:
	if not validate_state(state):
		return false
	hunger = clampf(float(state.hunger), 0.0, 100.0)
	thirst = clampf(float(state.thirst), 0.0, 100.0)
	sleep = clampf(float(state.sleep), 0.0, 100.0)
	warmth = clampf(float(state.warmth), 0.0, 100.0)
	safety = clampf(float(state.safety), 0.0, 100.0)
	curiosity = clampf(float(state.curiosity), 0.0, 100.0)
	loneliness = clampf(float(state.loneliness), 0.0, 100.0)
	_elapsed = float(state.elapsed)
	_next_emit_seconds = float(state.next_emit_seconds)
	needs_changed.emit(get_values())
	return true

func get_values() -> Dictionary:
	return {
		"Hunger": hunger, "Thirst": thirst, "Sleep": sleep,
		"Warmth": warmth, "Safety": safety,
		"Curiosity": curiosity, "Loneliness": loneliness
	}
