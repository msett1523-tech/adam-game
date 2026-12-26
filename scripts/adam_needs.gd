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

func _process(delta: float) -> void:
	_elapsed += delta
	hunger = clampf(hunger - 0.075 * delta, 0.0, 100.0)
	thirst = clampf(thirst - 0.12 * delta, 0.0, 100.0)
	sleep = clampf(sleep - 0.045 * delta, 0.0, 100.0)
	curiosity = clampf(curiosity - 0.025 * delta, 0.0, 100.0)
	loneliness = clampf(loneliness - 0.012 * delta, 0.0, 100.0)
	if int(_elapsed) % 2 == 0:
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

func get_values() -> Dictionary:
	return {
		"Hunger": hunger, "Thirst": thirst, "Sleep": sleep,
		"Warmth": warmth, "Safety": safety,
		"Curiosity": curiosity, "Loneliness": loneliness
	}
