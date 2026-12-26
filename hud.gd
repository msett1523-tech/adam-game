extends CanvasLayer
## Minimal mobile touch HUD for Stage 1 testing: Quality presets, Sun toggle, Orbit reset, FPS/Altitude.

@export var planet: Node3D
@export var god_camera: Node3D
@export var sky_controller: Node
@export var sun_light: DirectionalLight3D

var _stats_label: Label
var _sun_btn: Button

func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top-left info bar
	_stats_label = Label.new()
	_stats_label.position = Vector2(20, 16)
	_stats_label.add_theme_font_size_override("font_size", 22)
	_stats_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	root.add_child(_stats_label)

	# Bottom-center controls bar
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -84
	bar.offset_bottom = -20
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 14)
	root.add_child(bar)

	_add_btn(bar, "LOW", func(): _set_quality(0))
	_add_btn(bar, "MEDIUM", func(): _set_quality(1))
	_add_btn(bar, "HIGH", func(): _set_quality(2))

	_sun_btn = _add_btn(bar, "PAUSE SUN", _toggle_sun)
	_add_btn(bar, "ORBIT RESET", func():
		if god_camera and god_camera.has_method("reset_orbit"):
			god_camera.reset_orbit()
	)

func _add_btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(128, 52)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _set_quality(q: int) -> void:
	if planet and planet.has_method("apply_quality"):
		planet.apply_quality(q)
	if sun_light:
		sun_light.shadow_enabled = (q != 0)
		sun_light.directional_shadow_max_distance = 1600.0 if q == 1 else 2800.0

func _toggle_sun() -> void:
	if sky_controller and sky_controller.has_method("toggle_pause"):
		var p: bool = sky_controller.toggle_pause()
		_sun_btn.text = "PLAY SUN" if p else "PAUSE SUN"

func _process(_delta: float) -> void:
	var fps: int = Engine.get_frames_per_second()
	var alt: float = god_camera.get_altitude() if god_camera and god_camera.has_method("get_altitude") else 0.0
	var alt_text: String = "%.1f km" % (alt / 1000.0) if alt >= 1000.0 else "%d m" % int(alt)
	_stats_label.text = "ADAM Stage 1  |  FPS: %d  |  Alt: %s" % [fps, alt_text]
