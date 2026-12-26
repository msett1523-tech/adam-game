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

@onready var needs: Node = $Needs
@onready var brain: Node = $Brain

func _ready() -> void:
	target_direction = global_position.normalized()
	if target_direction.length_squared() < 0.01:
		target_direction = Vector3(0.0, 0.35, 0.94).normalized()
	_build_body()
	_place_on_surface()
	brain.configure(self, needs, planet)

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

func _place_on_surface() -> void:
	var up := SphericalGravity.get_up_vector(global_position)
	if planet and planet.has_method("get_surface_radius"):
		global_position = up * (planet.get_surface_radius(up) + 0.15)
	else:
		global_position = up * (SphericalGravity.PLANET_RADIUS + 0.15)
	_align_to_surface(up)

func _align_to_surface(up: Vector3) -> void:
	var forward := -global_basis.z
	forward = forward.slide(up).normalized()
	if forward.length_squared() < 0.001:
		forward = up.cross(Vector3.RIGHT).normalized()
	var desired := Basis.looking_at(forward, up)
	global_basis = global_basis.slerp(desired, clampf(get_process_delta_time() * turn_speed, 0.0, 1.0))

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

func _physics_process(delta: float) -> void:
	var up := SphericalGravity.get_up_vector(global_position)
	var surface_radius := SphericalGravity.PLANET_RADIUS
	if planet and planet.has_method("get_surface_radius"):
		surface_radius = planet.get_surface_radius(up)
	var tangent := target_direction.slide(up).normalized()
	if moving and tangent.length_squared() > 0.001:
		var speed := run_speed if running else walk_speed
		var step := tangent * speed * delta
		var next_pos := (global_position + step).normalized()
		global_position = next_pos * surface_radius
		_align_to_surface(next_pos)
	else:
		global_position = up * surface_radius
		_align_to_surface(up)
	velocity = Vector3.ZERO
	if _manual_timer > 0.0:
		_manual_timer -= delta
	if _rest_timer > 0.0:
		_rest_timer -= delta
		if _rest_timer <= 0.0:
			action_finished.emit("Resting")

func get_surface_direction() -> Vector3:
	return SphericalGravity.get_up_vector(global_position)

func get_surface_temperature() -> float:
	var sun_factor := 0.0
	var sun := get_tree().current_scene.get_node_or_null("SunLight")
	if sun is DirectionalLight3D:
		sun_factor = maxf(0.0, sun.global_basis.z.dot(get_surface_direction()))
	return 8.0 + sun_factor * 24.0

func get_face_position() -> Vector3:
	return global_position + global_basis.y * 1.55
