extends Node
## Single authoritative fixed-step clock for all world simulation systems.

signal tick(step_seconds: float, tick_index: int, world_seconds: float)

const STEP_SECONDS: float = 0.25
const MAX_STEPS_PER_FRAME: int = 16
const MAX_ACCEPTED_FRAME_DELTA: float = 1.0

var tick_index: int = 0
var accumulator: float = 0.0
var world_seconds: float = 0.0
var running: bool = true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	if not running or not is_finite(delta) or delta <= 0.0:
		return
	# A long frame can be an app suspension without a delivered pause notification.
	# Never turn that wall-clock gap into offline world progression.
	if delta > MAX_ACCEPTED_FRAME_DELTA:
		return
	accumulator += delta
	var steps := 0
	while accumulator + 0.000001 >= STEP_SECONDS and steps < MAX_STEPS_PER_FRAME:
		accumulator -= STEP_SECONDS
		if accumulator < 0.0:
			accumulator = 0.0
		tick_index += 1
		world_seconds = float(tick_index) * STEP_SECONDS
		tick.emit(STEP_SECONDS, tick_index, world_seconds)
		steps += 1

func pause() -> void:
	running = false

func resume() -> void:
	accumulator = clampf(accumulator, 0.0, STEP_SECONDS - 0.000001)
	running = true

func reset() -> void:
	tick_index = 0
	accumulator = 0.0
	world_seconds = 0.0
	running = true

func capture_state() -> Dictionary:
	return {
		"tick_index": tick_index,
		"accumulator": accumulator,
		"world_seconds": world_seconds,
		"running": running
	}

static func validate_state(state: Dictionary) -> bool:
	var restored_tick := int(state.get("tick_index", -1))
	var restored_accumulator := float(state.get("accumulator", NAN))
	var restored_seconds := float(state.get("world_seconds", NAN))
	if restored_tick < 0 or not is_finite(restored_accumulator) or not is_finite(restored_seconds):
		return false
	if restored_accumulator < 0.0 or restored_accumulator >= STEP_SECONDS:
		return false
	if restored_seconds < 0.0 or absf(restored_seconds - float(restored_tick) * STEP_SECONDS) > 0.0001:
		return false
	return true

func restore_state(state: Dictionary) -> bool:
	if not validate_state(state):
		return false
	tick_index = int(state.get("tick_index", 0))
	accumulator = float(state.get("accumulator", 0.0))
	world_seconds = float(state.get("world_seconds", 0.0))
	running = false
	return true
