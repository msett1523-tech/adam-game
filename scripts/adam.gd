extends CharacterBody3D
## Procedural spherical-surface explorer. All geometry is generated at runtime.

signal action_finished(action_name: String)

@export var planet: Node3D
@export var walk_speed: float = 5.0
@export var run_speed: float = 9.0
@export var turn_speed: float = 7.0

var current_action: String = "Resting"
var target_direction: Vector3
var moving: bool = false
var running: bool = false
var _rest_timer: float = 0.0
var _manual_timer: float = 0.0
var _body_root: Node3D
var _world_math_override: Node = null
var _world_math_error_logged: bool = false

@onready var needs: Node = $Needs
@onready var brain: Node = $Brain

func _ready() -> void:
	target_direction = global_position.normalized()
	if target_direction.length_squared() < 0.01:
		target_direction = Vector3(0.0, 0.35, 0.94).normalized()
	_build_body()
	_place_on_surface()
	brain.configure(self, needs, planet)
	var clock := get_node_or_null("/root/SimulationClock")
	if clock and not clock.is_connected("tick", _on_simulation_tick):
		clock.connect("tick", _on_simulation_tick)

func _build_body() -> void:
	_body_root = Node3D.new()
	_body_root.name = "ProceduralBody"
	add_child(_body_root)
	var skin := _material(Color(0.72, 0.48, 0.32), 0.82)
	var cloth := _material(Color(0.19, 0.31, 0.42), 0.9)
	var dark := _material(Color(0.12, 0.075, 0.055), 0.9)
	var eye := _material(Color(0.035, 0.025, 0.02), 0.3)
	_add_capsule("Torso", Vector3(0, 1.05, 0), 0.29, 0.82, cloth)
	_add_capsule("Head", Vector3(0, 1.78, 0), 0.19, 0.38, skin)
	_add_capsule("LeftLeg", Vector3(-0.13, 0.38, 0), 0.105, 0.65, dark)
	_add_capsule("RightLeg", Vector3(0.13, 0.38, 0), 0.105, 0.65, dark)
	_add_capsule("LeftArm", Vector3(-0.36, 1.08, 0), 0.085, 0.62, skin)
	_add_capsule("RightArm", Vector3(0.36, 1.08, 0), 0.085, 0.62, skin)
	_add_sphere("LeftEye", Vector3(-0.072, 1.82, -0.165), Vector3(0.027, 0.027, 0.018), eye)
	_add_sphere("RightEye", Vector3(0.072, 1.82, -0.165), Vector3(0.027, 0.027, 0.018), eye)

func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m

func _add_capsule(label: String, pos: Vector3, radius: float, height: float, mat: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	_body_root.add_child(node)

func _add_sphere(label: String, pos: Vector3, scale_value: Vector3, mat: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	node.scale = scale_value
	_body_root.add_child(node)

func _get_world_math() -> Node:
	var wm: Node = _world_math_override if _world_math_override != null else get_node_or_null("/root/WorldMath")
	if wm == null or not wm.has_method("is_calibrated") or not bool(wm.call("is_calibrated")) or not wm.has_method("get_surface_radius"):
		if not _world_math_error_logged:
			_world_math_error_logged = true
			push_error("Adam: WorldMath is missing or not calibrated; refusing surface grounding.")
		return null
	return wm

func _is_valid_radius(r: float) -> bool:
	return is_finite(r) and r > 0.0

func _query_surface_radius(wm: Node, dir: Vector3) -> float:
	var raw_r: Variant = planet.get_surface_radius(dir) if (planet and planet.has_method("get_surface_radius")) else wm.call("get_surface_radius", dir)
	if not (raw_r is float or raw_r is int):
		return NAN
	var r: float = float(raw_r)
	if not _is_valid_radius(r):
		if not _world_math_error_logged:
			_world_math_error_logged = true
			push_error("Adam: Invalid surface radius returned from WorldMath (non-finite or <= 0.0).")
		return NAN
	return r

func _place_on_surface() -> void:
	var wm: Node = _get_world_math()
	if wm == null:
		moving = false
		velocity = Vector3.ZERO
		return
	var up := SphericalGravity.get_up_vector(global_position)
	var surface_radius: float = _query_surface_radius(wm, up)
	if not _is_valid_radius(surface_radius):
		moving = false
		velocity = Vector3.ZERO
		return
	var target_pos: Vector3 = up * (surface_radius + 0.15)
	if not target_pos.is_finite():
		moving = false
		velocity = Vector3.ZERO
		return
	global_position = target_pos
	_align_to_surface(up)

func _align_to_surface(up: Vector3, delta_override: float = -1.0) -> void:
	var forward := -global_basis.z
	forward = forward.slide(up).normalized()
	if forward.length_squared() < 0.001:
		forward = up.cross(Vector3.RIGHT).normalized()
	var desired := Basis.looking_at(forward, up)
	var align_delta := delta_override if delta_override >= 0.0 else get_process_delta_time()
	global_basis = global_basis.slerp(desired, clampf(align_delta * turn_speed, 0.0, 1.0))

func set_intent(action_name: String, destination: Vector3 = Vector3.ZERO, should_run: bool = false) -> void:
	current_action = action_name
	running = should_run
	moving = destination.length_squared() > 0.01
	if moving:
		target_direction = destination.normalized()

func begin_rest(duration: float = 3.0) -> void:
	_rest_timer = duration
	_manual_timer = duration
	moving = false
	current_action = "Resting"

func manual_walk() -> void:
	_manual_move(false)

func manual_run() -> void:
	_manual_move(true)

func manual_rest() -> void:
	begin_rest(6.0)

func _manual_move(run_fast: bool) -> void:
	var up := get_surface_direction()
	var forward := (-global_basis.z).slide(up).normalized()
	if forward.length_squared() < 0.01:
		forward = up.cross(Vector3.RIGHT).normalized()
	target_direction = (up + forward * 0.35).normalized()
	moving = true
	running = run_fast
	_manual_timer = 5.0
	current_action = "Running" if run_fast else "Walking"

func is_manual_control_active() -> bool:
	return _manual_timer > 0.0

func _on_simulation_tick(delta: float, _tick_index: int, _world_seconds: float) -> void:
	var wm: Node = _get_world_math()
	if wm == null:
		moving = false
		velocity = Vector3.ZERO
		return
	var up := SphericalGravity.get_up_vector(global_position)
	var tangent := target_direction.slide(up).normalized()
	if moving and tangent.length_squared() > 0.001:
		var speed := run_speed if running else walk_speed
		var step := tangent * speed * delta
		var next_dir := (global_position + step).normalized()
		if wm.has_method("get_land_region") and int(wm.call("get_land_region", next_dir)) < 0:
			moving = false
			velocity = Vector3.ZERO
			current_action = "IslandEdge"
			return
		var next_surface_radius: float = _query_surface_radius(wm, next_dir)
		if not _is_valid_radius(next_surface_radius):
			moving = false
			velocity = Vector3.ZERO
			return
		var next_pos: Vector3 = next_dir * next_surface_radius
		if not next_pos.is_finite():
			moving = false
			velocity = Vector3.ZERO
			return
		global_position = next_pos
		_align_to_surface(next_dir, delta)
	else:
		var current_surface_radius: float = _query_surface_radius(wm, up)
		if not _is_valid_radius(current_surface_radius):
			moving = false
			velocity = Vector3.ZERO
			return
		var hold_pos: Vector3 = up * current_surface_radius
		if not hold_pos.is_finite():
			moving = false
			velocity = Vector3.ZERO
			return
		global_position = hold_pos
		_align_to_surface(up, delta)
	velocity = Vector3.ZERO
	if _manual_timer > 0.0:
		_manual_timer -= delta
	if _rest_timer > 0.0:
		_rest_timer -= delta
		if _rest_timer <= 0.0:
			action_finished.emit("Resting")

func capture_state() -> Dictionary:
	return {
		"position": global_position,
		"basis": global_basis,
		"velocity": velocity,
		"target_direction": target_direction,
		"moving": moving,
		"running": running,
		"current_action": current_action,
		"rest_timer": _rest_timer,
		"manual_timer": _manual_timer,
		"needs": needs.call("capture_state"),
		"brain": brain.call("capture_state"),
		"inventory": $Inventory.call("capture_state")
	}

static func validate_state(state: Dictionary) -> bool:
	var position_value: Variant = state.get("position", null)
	var basis_value: Variant = state.get("basis", null)
	var velocity_value: Variant = state.get("velocity", null)
	var direction_value: Variant = state.get("target_direction", null)
	if not position_value is Vector3 or not position_value.is_finite():
		return false
	if not basis_value is Basis or not basis_value.is_finite():
		return false
	if not velocity_value is Vector3 or not velocity_value.is_finite():
		return false
	if not direction_value is Vector3 or not direction_value.is_finite() or direction_value.length_squared() < 0.0001:
		return false
	if String(state.get("current_action", "")).is_empty():
		return false
	for timer_key in ["rest_timer", "manual_timer"]:
		var timer_value := float(state.get(timer_key, NAN))
		if not is_finite(timer_value) or timer_value < 0.0:
			return false
	for component_key in ["needs", "brain", "inventory"]:
		if not state.get(component_key, null) is Dictionary:
			return false
	return true

func restore_state(state: Dictionary) -> bool:
	if not validate_state(state):
		return false
	global_position = state.position
	global_basis = state.basis
	velocity = state.velocity
	target_direction = state.target_direction.normalized()
	moving = bool(state.get("moving", false))
	running = bool(state.get("running", false))
	current_action = String(state.current_action)
	_rest_timer = float(state.rest_timer)
	_manual_timer = float(state.manual_timer)
	if not needs.call("restore_state", state.needs):
		return false
	if not brain.call("restore_state", state.brain):
		return false
	var inventory: Node = get_node_or_null("Inventory")
	if inventory == null or not inventory.call("restore_state", state.inventory):
		return false
	return true

func get_surface_direction() -> Vector3:
	return SphericalGravity.get_up_vector(global_position)

func get_surface_temperature() -> float:
	var sun_factor := 0.0
	var tree := get_tree()
	var scene: Node = tree.current_scene if tree != null else null
	var sun: Node = scene.get_node_or_null("SunLight") if scene != null else null
	if sun is DirectionalLight3D:
		sun_factor = maxf(0.0, sun.global_basis.z.dot(get_surface_direction()))
	return 8.0 + sun_factor * 24.0

func get_face_position() -> Vector3:
	return global_position + global_basis.y * 1.55
