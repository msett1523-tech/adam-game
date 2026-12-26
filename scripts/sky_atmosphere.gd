extends Node
## Day/night cycle and stylized sky/atmosphere controller.

@export var sun_light: DirectionalLight3D
@export var world_env: WorldEnvironment

var day_speed: float = 0.018  # radians per second (slow cinematic)
var paused: bool = false
var _angle: float = 0.72
var _env: Environment

func _ready() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.06, 0.14, 0.30)
	sky_mat.sky_horizon_color = Color(0.45, 0.64, 0.80)
	sky_mat.ground_bottom_color = Color(0.02, 0.04, 0.09)
	sky_mat.ground_horizon_color = Color(0.28, 0.38, 0.50)
	sky_mat.sun_angle_max = 28.0
	sky.sky_material = sky_mat
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.45
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if world_env:
		world_env.environment = _env
	_apply_sun_state()

func _process(delta: float) -> void:
	if not paused:
		_angle = fmod(_angle + delta * day_speed, TAU)
		_apply_sun_state()

func toggle_pause() -> bool:
	paused = not paused
	return paused

func _apply_sun_state() -> void:
	if not sun_light:
		return
	var dir := Vector3(cos(_angle), sin(_angle) * 0.65, sin(_angle)).normalized()
	sun_light.look_at_from_position(dir * 12000.0, Vector3.ZERO, Vector3.UP)
