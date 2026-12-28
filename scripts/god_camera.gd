extends Node3D
## Orbital view plus a close, smoothly tracked view of Adam.

@export var planet: Node3D
@export var adam: Node3D
@onready var cam: Camera3D = $Camera3D

const MIN_ALTITUDE: float = 2.5
const MAX_ALTITUDE: float = 22000.0
var _target_dir: Vector3 = Vector3(0.0, 0.35, 0.94).normalized()
var _altitude: float = 9500.0
var _target_altitude: float = 9500.0
var _touches: Dictionary = {}
var _last_pinch_dist: float = 0.0
var focus_adam: bool = false
var _world_math_override: Node = null
var _world_math_error_logged: bool = false

func _ready() -> void:
	_update_orbit()

func toggle_adam_focus() -> bool:
	focus_adam = not focus_adam
	return focus_adam

func reset_orbit() -> void:
	focus_adam = false
	_target_altitude = 9500.0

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
			_rotate_around_planet(event.relative)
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

func _rotate_around_planet(rel: Vector2) -> void:
	var scale_factor: float = clampf(_altitude / 12000.0, 0.004, 1.0)
	var sens: float = 0.0038 * scale_factor
	var up := _target_dir
	var ref := Vector3.UP if absf(up.y) < 0.92 else Vector3.RIGHT
	var right := up.cross(ref).normalized()
	var forward := right.cross(up).normalized()
	_target_dir = (_target_dir - right * rel.x * sens + forward * rel.y * sens).normalized()

func _process(delta: float) -> void:
	_altitude = lerpf(_altitude, _target_altitude, clampf(delta * 7.0, 0.0, 1.0))
	if focus_adam and adam:
		var up: Vector3 = adam.get_surface_direction()
		var face: Vector3 = adam.get_face_position()
		var forward := -adam.global_basis.z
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
	var raw_terrain_r: Variant = planet.get_surface_radius(_target_dir) if (planet and planet.has_method("get_surface_radius")) else wm.call("get_surface_radius", _target_dir)
	var raw_sea_r: Variant = wm.get("PLANET_RADIUS") if ("PLANET_RADIUS" in wm) else SphericalGravity.SEA_LEVEL
	if not (raw_terrain_r is float or raw_terrain_r is int) or not (raw_sea_r is float or raw_sea_r is int):
		if not _world_math_error_logged:
			_world_math_error_logged = true
			push_error("GodCamera: Non-numeric sea_r or terrain_r; skipping camera transform update.")
		return
	var terrain_r: float = float(raw_terrain_r)
	var sea_r: float = float(raw_sea_r)
	if not is_finite(sea_r) or sea_r <= 0.0 or not is_finite(terrain_r) or terrain_r <= 0.0:
		if not _world_math_error_logged:
			_world_math_error_logged = true
			push_error("GodCamera: Non-finite or <= 0.0 sea_r/terrain_r; skipping camera transform update.")
		return
	var ground_r: float = maxf(sea_r, terrain_r)
	if not is_finite(ground_r + _altitude):
		return
	var cam_pos := _target_dir * (ground_r + _altitude)
	if not cam_pos.is_finite():
		return
	var up := _target_dir
	var ref := Vector3.UP if absf(up.y) < 0.95 else Vector3.FORWARD
	if _altitude > 180.0:
		cam.global_position = cam_pos
		cam.look_at(Vector3.ZERO, ref)
	else:
		var right := up.cross(ref).normalized()
		var horizon_fwd := right.cross(up).normalized()
		var t: float = clampf(1.0 - (_altitude / 180.0), 0.0, 1.0)
		var blended_fwd := (-up).lerp(horizon_fwd, t * 0.78).normalized()
		if not blended_fwd.is_finite() or blended_fwd.length_squared() < 0.0001:
			return
		var look_target := cam_pos + blended_fwd * 100.0
		if not look_target.is_finite():
			return
		cam.global_position = cam_pos
		cam.look_at(look_target, up)
