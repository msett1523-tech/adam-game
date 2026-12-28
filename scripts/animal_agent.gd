extends Node3D
class_name AnimalAgent
## Living spherical-world animal with energy, hunting, taming, breeding and serializable state.

signal died(animal_id: String)
signal offspring_ready(species_id: String, direction: Vector3, parent_id: String)

enum LifeState { WILD, DOMESTICATED, DEAD }

const ADULT_AGE_SECONDS: float = 300.0
const GESTATION_SECONDS: float = 180.0

const SPECIES_DATA := {
	"deer": {
		"health": 80.0, "speed": 3.2, "flee_speed": 6.0, "meat": 28,
		"hide": 1, "bones": 4, "size": 1.15, "hunger_rate": 0.025,
		"color": Color(0.48, 0.31, 0.18), "habitats": [2, 3, 4]
	},
	"boar": {
		"health": 115.0, "speed": 2.4, "flee_speed": 4.4, "meat": 38,
		"hide": 2, "bones": 5, "size": 1.10, "hunger_rate": 0.035,
		"color": Color(0.29, 0.22, 0.16), "habitats": [2, 3]
	},
	"rabbit": {
		"health": 34.0, "speed": 4.2, "flee_speed": 7.0, "meat": 6,
		"hide": 1, "bones": 1, "size": 0.48, "hunger_rate": 0.045,
		"color": Color(0.62, 0.53, 0.43), "habitats": [1, 2, 3]
	}
}

@export var owner_adam: Node3D

var animal_id: String = ""
var species_id: String = "deer"
var sex: String = "female"
var life_state: LifeState = LifeState.WILD
var age_seconds: float = ADULT_AGE_SECONDS
var health: float = 80.0
var energy: float = 100.0
var hunger: float = 85.0
var domestication_progress: float = 0.0
var owner_id: String = ""
var pregnant: bool = false
var gestation_remaining: float = 0.0
var harvested: bool = false

var _rng := RandomNumberGenerator.new()
var _world_math: Node
var _target_direction: Vector3 = Vector3.FORWARD
var _decision_timer: float = 0.0
var _visual_root: Node3D
var _collar: MeshInstance3D
var _body_material: StandardMaterial3D
var _last_damage_source: Vector3 = Vector3.ZERO

func configure(id: String, species: String, animal_sex: String, seed_value: int, initial_age: float = ADULT_AGE_SECONDS) -> void:
	animal_id = id.strip_edges()
	species_id = species.to_lower() if SPECIES_DATA.has(species.to_lower()) else "deer"
	sex = "male" if animal_sex.to_lower() == "male" else "female"
	age_seconds = maxf(0.0, initial_age)
	var data: Dictionary = SPECIES_DATA[species_id]
	health = float(data.health)
	energy = 100.0
	hunger = 85.0
	_rng.seed = seed_value if seed_value != 0 else 1
	_target_direction = Vector3.ZERO

func _ready() -> void:
	if not SPECIES_DATA.has(species_id):
		species_id = "deer"
	if _target_direction.length_squared() < 0.5:
		_target_direction = global_position.normalized()
	if _target_direction.length_squared() < 0.5:
		_target_direction = Vector3(0.0, 0.35, 0.94).normalized()
	_build_visual()
	_update_visual_state()

func _process(delta: float) -> void:
	if life_state == LifeState.DEAD:
		return
	age_seconds += delta
	_update_growth_scale()
	var data: Dictionary = SPECIES_DATA[species_id]
	hunger = clampf(hunger - float(data.hunger_rate) * delta, 0.0, 100.0)
	if hunger < 20.0:
		energy = maxf(0.0, energy - 0.09 * delta)
	else:
		energy = minf(100.0, energy + 0.012 * delta)
	if energy <= 0.0:
		health = maxf(0.0, health - 0.08 * delta)
		if health <= 0.0:
			_die()
			return
	if pregnant:
		gestation_remaining = maxf(0.0, gestation_remaining - delta)
		if gestation_remaining <= 0.0:
			pregnant = false
			offspring_ready.emit(species_id, global_position.normalized(), animal_id)
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = _rng.randf_range(2.5, 5.0)
		_choose_behavior()
	_move_on_surface(delta)

func _build_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "AnimalVisual"
	add_child(_visual_root)
	var data: Dictionary = SPECIES_DATA[species_id]
	_body_material = StandardMaterial3D.new()
	_body_material.albedo_color = data.color
	_body_material.roughness = 0.9
	var dark_material := StandardMaterial3D.new()
	dark_material.albedo_color = Color(0.12, 0.085, 0.055)
	dark_material.roughness = 0.86
	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(0.025, 0.02, 0.015)
	eye_material.roughness = 0.25

	_add_sphere("Body", Vector3(0.0, 0.82, 0.0), Vector3(0.43, 0.42, 0.72), _body_material)
	_add_sphere("Chest", Vector3(0.0, 0.91, -0.40), Vector3(0.38, 0.43, 0.42), _body_material)
	_add_sphere("Head", Vector3(0.0, 1.18, -0.70), Vector3(0.25, 0.27, 0.30), _body_material)
	_add_sphere("LeftEye", Vector3(-0.17, 1.25, -0.91), Vector3(0.045, 0.05, 0.035), eye_material)
	_add_sphere("RightEye", Vector3(0.17, 1.25, -0.91), Vector3(0.045, 0.05, 0.035), eye_material)
	for x in [-0.24, 0.24]:
		for z in [-0.43, 0.43]:
			_add_capsule("Leg_%s_%s" % [str(x), str(z)], Vector3(x, 0.38, z), 0.075, 0.58, dark_material)
	if species_id == "deer":
		_add_capsule("AntlerLeft", Vector3(-0.13, 1.48, -0.72), 0.025, 0.42, dark_material)
		_add_capsule("AntlerRight", Vector3(0.13, 1.48, -0.72), 0.025, 0.42, dark_material)
	elif species_id == "rabbit":
		_add_capsule("EarLeft", Vector3(-0.11, 1.52, -0.68), 0.055, 0.42, _body_material)
		_add_capsule("EarRight", Vector3(0.11, 1.52, -0.68), 0.055, 0.42, _body_material)
	elif species_id == "boar":
		var tusk_material := StandardMaterial3D.new()
		tusk_material.albedo_color = Color.WHITE
		tusk_material.roughness = 0.55
		_add_sphere("TuskLeft", Vector3(-0.18, 1.05, -0.96), Vector3(0.045, 0.09, 0.045), tusk_material)
		_add_sphere("TuskRight", Vector3(0.18, 1.05, -0.96), Vector3(0.045, 0.09, 0.045), tusk_material)
	_update_growth_scale()

func get_growth_factor() -> float:
	return clampf(0.35 + 0.65 * age_seconds / ADULT_AGE_SECONDS, 0.35, 1.0)

func _update_growth_scale() -> void:
	if _visual_root:
		_visual_root.scale = Vector3.ONE * float(SPECIES_DATA[species_id].size) * get_growth_factor()

func _add_sphere(label: String, position: Vector3, scale_value: Vector3, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := SphereMesh.new()
	mesh.radius = 1.0
	mesh.height = 2.0
	mesh.radial_segments = 8
	mesh.rings = 5
	node.mesh = mesh
	node.material_override = material
	node.position = position
	node.scale = scale_value
	_visual_root.add_child(node)

func _add_capsule(label: String, position: Vector3, radius: float, height: float, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 6
	mesh.rings = 4
	node.mesh = mesh
	node.material_override = material
	node.position = position
	_visual_root.add_child(node)

func _get_world_math() -> Node:
	if _world_math == null or not is_instance_valid(_world_math):
		_world_math = get_node_or_null("/root/WorldMath")
	return _world_math

func _choose_behavior() -> void:
	var current_direction := global_position.normalized()
	var world_math := _get_world_math()
	if hunger < 65.0 and world_math and world_math.is_vegetation_suitable(current_direction):
		hunger = minf(100.0, hunger + 20.0)
		energy = minf(100.0, energy + 12.0)
		return
	if owner_adam == null or not is_instance_valid(owner_adam):
		_choose_wander_direction()
		return
	var distance := global_position.distance_to(owner_adam.global_position)
	var up := global_position.normalized()
	if life_state == LifeState.DOMESTICATED and distance > 14.0:
		var toward := (owner_adam.global_position - global_position).slide(up).normalized()
		if toward.length_squared() > 0.001:
			_target_direction = (up + toward * 0.42).normalized()
	elif life_state == LifeState.WILD and distance < 45.0:
		var away := (global_position - owner_adam.global_position).slide(up).normalized()
		if away.length_squared() > 0.001:
			_target_direction = (up + away * 0.65).normalized()
	else:
		_choose_wander_direction()

func _choose_wander_direction() -> void:
	var up := global_position.normalized()
	var reference := Vector3.UP if absf(up.y) < 0.9 else Vector3.RIGHT
	var tangent_a := up.cross(reference).normalized()
	var tangent_b := up.cross(tangent_a).normalized()
	var angle := _rng.randf_range(0.0, TAU)
	var tangent := tangent_a * cos(angle) + tangent_b * sin(angle)
	_target_direction = (up + tangent * _rng.randf_range(0.12, 0.38)).normalized()

func _move_on_surface(delta: float) -> void:
	var world_math := _get_world_math()
	if world_math == null:
		return
	var up := global_position.normalized()
	var tangent := _target_direction.slide(up).normalized()
	if tangent.length_squared() < 0.0001:
		return
	var data: Dictionary = SPECIES_DATA[species_id]
	var speed := float(data.speed)
	if life_state == LifeState.WILD and owner_adam and global_position.distance_to(owner_adam.global_position) < 45.0:
		speed = float(data.flee_speed)
	if life_state == LifeState.DOMESTICATED and owner_adam and global_position.distance_to(owner_adam.global_position) > 14.0:
		speed *= 1.15
	var next_direction := (global_position + tangent * speed * delta).normalized()
	if world_math.get_land_region(next_direction) < 0 or world_math.is_inside_cave_clearance(next_direction):
		_choose_wander_direction()
		return
	if not data.habitats.has(int(world_math.get_vegetation_biome(next_direction))):
		_choose_wander_direction()
		return
	var radius: float = float(world_math.call("get_surface_radius", next_direction))
	if not is_finite(radius) or radius <= 0.0:
		return
	global_position = next_direction * (radius - 0.08)
	global_basis = world_math.get_alignment_basis(next_direction, _rng.randf_range(-0.08, 0.08))
	energy = maxf(0.0, energy - speed * 0.0012 * delta)

func take_damage(amount: float, source_position: Vector3 = Vector3.ZERO) -> bool:
	if life_state == LifeState.DEAD or not is_finite(amount) or amount <= 0.0:
		return false
	health = maxf(0.0, health - amount)
	_last_damage_source = source_position
	if health <= 0.0:
		_die()
	else:
		var up := global_position.normalized()
		var away := (global_position - source_position).slide(up).normalized()
		if away.length_squared() > 0.001:
			_target_direction = (up + away * 0.75).normalized()
		_decision_timer = 0.0
	return true

func feed(food_value: float = 22.0, new_owner_id: String = "adam") -> bool:
	if life_state == LifeState.DEAD or not is_finite(food_value) or food_value <= 0.0:
		return false
	hunger = minf(100.0, hunger + food_value)
	energy = minf(100.0, energy + food_value * 0.55)
	if life_state == LifeState.WILD:
		domestication_progress = minf(100.0, domestication_progress + 35.0)
		if domestication_progress >= 100.0:
			life_state = LifeState.DOMESTICATED
			owner_id = new_owner_id
			_update_visual_state()
	return true

func start_pregnancy(male: Node) -> bool:
	if life_state != LifeState.DOMESTICATED or sex != "female" or pregnant or not is_adult():
		return false
	if not is_instance_valid(male) or not male is Node3D:
		return false
	if male == self or String(male.get("species_id")) != species_id:
		return false
	if String(male.get("sex")) != "male" or int(male.get("life_state")) != LifeState.DOMESTICATED:
		return false
	if not bool(male.call("is_adult")):
		return false
	pregnant = true
	gestation_remaining = GESTATION_SECONDS
	return true

func is_adult() -> bool:
	return age_seconds >= ADULT_AGE_SECONDS

func is_alive() -> bool:
	return life_state != LifeState.DEAD

func is_harvestable() -> bool:
	return life_state == LifeState.DEAD and not harvested

func _die() -> void:
	if life_state == LifeState.DEAD:
		return
	life_state = LifeState.DEAD
	pregnant = false
	_update_visual_state()
	died.emit(animal_id)

func harvest() -> Dictionary:
	if not is_harvestable():
		return {}
	var data: Dictionary = SPECIES_DATA[species_id]
	var meat_scale := clampf(0.25 + energy / 135.0, 0.25, 1.0)
	var meat := maxi(1, roundi(float(data.meat) * meat_scale))
	harvested = true
	if _visual_root:
		_visual_root.visible = false
	return {
		"meat": meat,
		"hide": int(data.hide),
		"bones": int(data.bones),
		"food_energy": float(meat) * 2.5
	}

func capture_state() -> Dictionary:
	return {
		"animal_id": animal_id,
		"species_id": species_id,
		"sex": sex,
		"life_state": int(life_state),
		"age_seconds": age_seconds,
		"health": health,
		"energy": energy,
		"hunger": hunger,
		"domestication_progress": domestication_progress,
		"owner_id": owner_id,
		"pregnant": pregnant,
		"gestation_remaining": gestation_remaining,
		"harvested": harvested,
		"position": global_position,
		"target_direction": _target_direction,
		"rng_state": _rng.state,
		"decision_timer": _decision_timer,
		"last_damage_source": _last_damage_source
	}

static func validate_state(state: Dictionary) -> bool:
	var restored_species := String(state.get("species_id", ""))
	var restored_position: Variant = state.get("position", null)
	if String(state.get("animal_id", "")).is_empty():
		return false
	if not SPECIES_DATA.has(restored_species) or not restored_position is Vector3 or not restored_position.is_finite():
		return false
	var restored_sex := String(state.get("sex", "female"))
	if restored_sex != "male" and restored_sex != "female":
		return false
	var restored_life_state := int(state.get("life_state", 0))
	if restored_life_state < LifeState.WILD or restored_life_state > LifeState.DEAD:
		return false
	for numeric_key in ["age_seconds", "health", "energy", "hunger", "domestication_progress", "gestation_remaining", "decision_timer"]:
		if not is_finite(float(state.get(numeric_key, 0.0))):
			return false
	var direction_value: Variant = state.get("target_direction", restored_position.normalized())
	if not direction_value is Vector3 or not direction_value.is_finite():
		return false
	return true

func restore_state(state: Dictionary) -> bool:
	if not validate_state(state):
		return false
	var restored_species := String(state.get("species_id", ""))
	var restored_position: Vector3 = state.get("position")
	animal_id = String(state.get("animal_id", ""))
	species_id = restored_species
	sex = "male" if String(state.get("sex", "female")) == "male" else "female"
	life_state = clampi(int(state.get("life_state", 0)), 0, LifeState.DEAD)
	age_seconds = maxf(0.0, float(state.get("age_seconds", 0.0)))
	health = clampf(float(state.get("health", 0.0)), 0.0, float(SPECIES_DATA[species_id].health))
	energy = clampf(float(state.get("energy", 0.0)), 0.0, 100.0)
	hunger = clampf(float(state.get("hunger", 0.0)), 0.0, 100.0)
	domestication_progress = clampf(float(state.get("domestication_progress", 0.0)), 0.0, 100.0)
	owner_id = String(state.get("owner_id", ""))
	pregnant = bool(state.get("pregnant", false))
	gestation_remaining = maxf(0.0, float(state.get("gestation_remaining", 0.0)))
	harvested = bool(state.get("harvested", false))
	if is_inside_tree():
		global_position = restored_position
	else:
		position = restored_position
	var fallback_direction := restored_position.normalized()
	var direction_value: Variant = state.get("target_direction", fallback_direction)
	_target_direction = direction_value.normalized() if direction_value is Vector3 and direction_value.is_finite() else fallback_direction
	_rng.state = int(state.get("rng_state", 1))
	_decision_timer = maxf(0.0, float(state.get("decision_timer", 0.0)))
	var damage_source: Variant = state.get("last_damage_source", Vector3.ZERO)
	_last_damage_source = damage_source if damage_source is Vector3 and damage_source.is_finite() else Vector3.ZERO
	return true

func _update_visual_state() -> void:
	if _visual_root == null:
		return
	if life_state == LifeState.DEAD:
		_visual_root.rotation.z = PI * 0.5
		_visual_root.visible = not harvested
		if _body_material:
			_body_material.albedo_color = SPECIES_DATA[species_id].color.darkened(0.28)
		if _collar:
			_collar.visible = false
		return
	_visual_root.visible = true
	if life_state == LifeState.DOMESTICATED and _collar == null:
		_collar = MeshInstance3D.new()
		_collar.name = "DomesticationCollar"
		var collar_mesh := CylinderMesh.new()
		collar_mesh.top_radius = 0.19
		collar_mesh.bottom_radius = 0.19
		collar_mesh.height = 0.07
		collar_mesh.radial_segments = 10
		_collar.mesh = collar_mesh
		var collar_material := StandardMaterial3D.new()
		collar_material.albedo_color = Color(0.72, 0.53, 0.18)
		collar_material.metallic = 0.25
		collar_material.roughness = 0.55
		_collar.material_override = collar_material
		_collar.position = Vector3(0.0, 1.02, -0.56)
		_visual_root.add_child(_collar)
	if _collar:
		_collar.visible = life_state == LifeState.DOMESTICATED
