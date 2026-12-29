extends Node3D
## Local playable-area camera. It never frames the whole planet.
## One-finger drag pans the local focus over the spherical surface; pinch/wheel zoom
## is clamped to a local altitude range. Adam focus remains available as a close view.

@export var planet: Node3D
@export var adam: Node3D
@onready var cam: Camera3D = $Camera3D

const MIN_ALTITUDE: float = 12.0
const MAX_ALTITUDE: float = 1200.0
const DEFAULT_ALTITUDE: float = 220.0
const LOCAL_PLAY_RADIUS_M: float = 1800.0
var _target_dir: Vector3 = Vector3(0.0, 0.35, 0.94).normalized()
var _altitude: float = DEFAULT_ALTITUDE
var _target_altitude: float = DEFAULT_ALTITUDE
var _touches: Dictionary = {}
var _last_pinch_dist: float = 0.0
var focus_adam: bool = false
var _world_math_override: Node = null
var _world_math_error_logged: bool = false

func _ready() -> void:
	if adam != null and adam.global_position.length_squared() > 1.0:
		_target_dir = adam.global_position.normalized()
	_update_orbit()

func toggle_adam_focus() -> bool:
	focus_adam = not focus_adam
	return focus_adam

func reset_orbit() -> void:
	focus_adam = false
	_target_altitude = DEFAULT_ALTITUDE
	if adam != null and adam.global_position.length_squared() > 1.0:
		_target_dir = adam.global_position.normalized()

func get_altitude() -> float:
	return _altitude

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
			if _touches.size() < 2:
				_last_pinch_dist = 0.0
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() == 1 and not focus_adam:
			_pan_local_focus(event.relative)
		elif _touches.size() >= 2:
			var keys := _touches.keys()
			var d: float = _touches[keys[0]].distance_to(_touches[keys[1]])
			if _last_pinch_dist > 1.0:
				_target_altitude = clampf(_target_altitude * _last_pinch_dist / maxf(d, 1.0), MIN_ALTITUDE, MAX_ALTITUDE)
			_last_pinch_dist = d
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_target_altitude = clampf(_target_altitude * 0.84, MIN_ALTITUDE, MAX_ALTITUDE)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_target_altitude = clampf(_target_altitude * 1.18, MIN_ALTITUDE, MAX_ALTITUDE)

func _pan_local_focus(rel: Vector2) -> void:
	var up := _target_dir.normalized()
	var ref := Vector3.UP if absf(up.y) < 0.92 else Vector3.RIGHT
	var right := up.cross(ref).normalized()
	var forward := right.cross(up).normalized()
	var scale_factor := clampf(_altitude / 220.0, 0.25, 4.0)
	var metres_per_pixel := 0.0018 * scale_factor
	var tangent := (-right * rel.x + forward * rel.y) * metres_per_pixel
	var candidate := (up + tangent / WorldMath.PLANET_RADIUS).normalized()
	if adam != null and adam.global_position.length_squared() > 1.0:
		var center := adam.global_position.normalized()
		var max_angle := LOCAL_PLAY_RADIUS_M / WorldMath.PLANET_RADIUS
		var angle := center.angle_to(candidate)
		if angle > max_angle:
			var tangent_from_center := (candidate - center * cos(angle)).normalized()
			candidate = (center * cos(max_angle) + tangent_from_center * sin(max_angle)).normalized()
	_target_dir = candidate

func _process(delta: float) -> void:
	_altitude = lerpf(_altitude, _target_altitude, clampf(delta * 7.0, 0.0, 1.0))
	if focus_adam and adam:
		var up: Vector3 = adam.get_surface_direction()
		var face: Vector3 = adam.get_face_position()
		var forward: Vector3 = -adam.global_basis.z
		if not up.is_finite() or up.length_squared() < 0.0001 or not face.is_finite() or not forward.is_finite():
			return
		var desired_pos := face + up * 1.1 + forward * 3.4
		if not desired_pos.is_finite():
			return
		var next_cam_pos := cam.global_position.lerp(desired_pos, clampf(delta * 5.0, 0.0, 1.0))
		if not next_cam_pos.is_finite():
			return
		cam.global_position = next_cam_pos
		cam.look_at(face, up)
	else:
		_update_orbit()

func _get_world_math() -> Node:
	var wm: Node = _world_math_override if _world_math_override != null else get_node_or_null("/root/WorldMath")
	if wm == null or not wm.has_method("is_calibrated") or not bool(wm.call("is_calibrated")) or not wm.has_method("get_surface_radius"):
		if not _world_math_error_logged:
			_world_math_error_logged = true
			push_error("GodCamera: WorldMath is missing or not calibrated; skipping ground-clamp query.")
		return null
	return wm

func _update_orbit() -> void:
	if not _target_dir.is_finite() or _target_dir.length_squared() < 0.0001:
		return
	var wm: Node = _get_world_math()
	if wm == null:
		return
	var direction := _target_dir.normalized()
	var raw_terrain_r: Variant = planet.get_surface_radius(direction) if (planet and planet.has_method("get_surface_radius")) else wm.call("get_surface_radius", direction)
	if not (raw_terrain_r is float or raw_terrain_r is int):
		return
	var terrain_r := float(raw_terrain_r)
	if not is_finite(terrain_r) or terrain_r <= 0.0:
		return
	var up: Vector3 = wm.call("get_surface_normal", direction) if wm.has_method("get_surface_normal") else direction
	if not up.is_finite() or up.length_squared() < 0.0001:
		return
	up = up.normalized()
	var ref := Vector3.UP if absf(direction.y) < 0.92 else Vector3.RIGHT
	var right := direction.cross(ref).normalized()
	var tangent_forward := right.cross(direction).normalized()
	if right.length_squared() < 0.0001 or tangent_forward.length_squared() < 0.0001:
		return
	var focus_point := direction * terrain_r
	# Camera stays above and behind the local focus. It never looks toward planet centre.
	var cam_pos := focus_point + up * _altitude - tangent_forward * (_altitude * 0.72)
	var look_target := focus_point + tangent_forward * (_altitude * 0.18)
	if not cam_pos.is_finite() or not look_target.is_finite():
		return
	cam.global_position = cam_pos
	cam.look_at(look_target, up)
