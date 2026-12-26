extends Node3D
## Observation camera: camera-only controls, never changes Adam's simulation.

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

func _ready() -> void:
	_update_orbit()

func set_orbit_view() -> void:
	focus_adam = false
	_target_altitude = 9500.0

func set_land_view() -> void:
	focus_adam = false
	if adam:
		_target_dir = adam.get_surface_direction().normalized()
	_target_altitude = 260.0

func set_adam_view() -> void:
	focus_adam = true

func reset_orbit() -> void:
	set_orbit_view()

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
		var desired_pos := face + up * 1.1 + forward * 3.4
		cam.global_position = cam.global_position.lerp(desired_pos, clampf(delta * 5.0, 0.0, 1.0))
		cam.look_at(face, up)
	else:
		_update_orbit()

func _update_orbit() -> void:
	var ground_r: float = SphericalGravity.PLANET_RADIUS
	if planet and planet.has_method("get_surface_radius"):
		ground_r = maxf(SphericalGravity.SEA_LEVEL, planet.get_surface_radius(_target_dir))
	var cam_pos := _target_dir * (ground_r + _altitude)
	cam.global_position = cam_pos
	var up := _target_dir
	var ref := Vector3.UP if absf(up.y) < 0.95 else Vector3.FORWARD
	if _altitude > 180.0:
		cam.look_at(Vector3.ZERO, ref)
	else:
		var right := up.cross(ref).normalized()
		var horizon_fwd := right.cross(up).normalized()
		var t: float = clampf(1.0 - (_altitude / 180.0), 0.0, 1.0)
		var blended_fwd := (-up).lerp(horizon_fwd, t * 0.78).normalized()
		cam.look_at(cam_pos + blended_fwd * 100.0, up)
