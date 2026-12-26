extends CanvasLayer
## Read-only observation HUD. It never sends commands to Adam.

@export var planet: Node3D
@export var god_camera: Node3D
@export var sky_controller: Node
@export var sun_light: DirectionalLight3D
@export var adam: Node3D

var _stats_label: Label
var _thought_label: Label
var _info_label: Label
var _need_bars: Dictionary = {}
var _observation_panel: PanelContainer
var _observation_toggle: Button

func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(root)

	_stats_label = Label.new()
	_stats_label.position = Vector2(18, 12)
	_stats_label.add_theme_font_size_override("font_size", 19)
	_stats_label.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	root.add_child(_stats_label)

	_thought_label = Label.new()
	_thought_label.position = Vector2(18, 42)
	_thought_label.size = Vector2(600, 52)
	_thought_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_thought_label.add_theme_font_size_override("font_size", 17)
	_thought_label.add_theme_color_override("font_color", Color(1.0, 0.91, 0.72))
	root.add_child(_thought_label)

	_info_label = Label.new()
	_info_label.position = Vector2(18, 76)
	_info_label.size = Vector2(680, 42)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.add_theme_font_size_override("font_size", 14)
	_info_label.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0))
	root.add_child(_info_label)

	var needs_panel := VBoxContainer.new()
	needs_panel.position = Vector2(18, 124)
	needs_panel.custom_minimum_size = Vector2(230, 0)
	needs_panel.add_theme_constant_override("separation", 2)
	root.add_child(needs_panel)
	for need_name in ["Hunger", "Thirst", "Sleep", "Warmth", "Safety", "Curiosity", "Loneliness"]:
		var line := HBoxContainer.new()
		var label := Label.new()
		label.text = need_name
		label.custom_minimum_size.x = 82
		label.add_theme_font_size_override("font_size", 13)
		line.add_child(label)
		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = 100
		bar.value = 75
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(125, 13)
		line.add_child(bar)
		needs_panel.add_child(line)
		_need_bars[need_name] = bar

	_observation_panel = PanelContainer.new()
	_observation_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_observation_panel.offset_left = 18
	_observation_panel.offset_top = -158
	_observation_panel.offset_right = -18
	_observation_panel.offset_bottom = -58
	root.add_child(_observation_panel)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 5)
	_observation_panel.add_child(grid)
	_add_btn(grid, "ORBIT", _view_orbit)
	_add_btn(grid, "LAND", _view_land)
	_add_btn(grid, "ADAM", _view_adam)
	_add_btn(grid, "STATUS", _show_status)
	_add_btn(grid, "SUN / TIME", _show_sun_time)
	_add_btn(grid, "WEATHER", _show_weather)
	_add_btn(grid, "LOW", func(): _set_quality(0))
	_add_btn(grid, "MID", func(): _set_quality(1))
	_add_btn(grid, "HIGH", func(): _set_quality(2))

	_observation_toggle = Button.new()
	_observation_toggle.text = "HIDE OBSERVATION"
	_observation_toggle.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_observation_toggle.offset_left = -105
	_observation_toggle.offset_top = -52
	_observation_toggle.offset_right = 105
	_observation_toggle.offset_bottom = -8
	_observation_toggle.pressed.connect(_toggle_observation_panel)
	root.add_child(_observation_toggle)

func _add_btn(parent: Node, label: String, cb: Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(96, 38)
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(cb)
	parent.add_child(button)
	return button

func _toggle_observation_panel() -> void:
	_observation_panel.visible = not _observation_panel.visible
	_observation_toggle.text = "HIDE OBSERVATION" if _observation_panel.visible else "OBSERVATION"

func _view_orbit() -> void:
	if god_camera and god_camera.has_method("set_orbit_view"):
		god_camera.set_orbit_view()
	_info_label.text = "ORBIT VIEW — observing the planet."

func _view_land() -> void:
	if god_camera and god_camera.has_method("set_land_view"):
		god_camera.set_land_view()
	_info_label.text = "LAND VIEW — observing the terrain near Adam."

func _view_adam() -> void:
	if god_camera and god_camera.has_method("set_adam_view"):
		god_camera.set_adam_view()
	_info_label.text = "ADAM VIEW — camera follows Adam; his behavior is unchanged."

func _show_status() -> void:
	if not adam:
		_info_label.text = "ADAM STATUS — unavailable."
		return
	var brain: Node = adam.get_node_or_null("Brain")
	var needs: Node = adam.get_node_or_null("Needs")
	var action := String(brain.current_action) if brain else "Unknown"
	var values: Dictionary = needs.get_values() if needs and needs.has_method("get_values") else {}
	_info_label.text = "READ-ONLY STATUS | %s | Hunger %.0f | Thirst %.0f | Sleep %.0f" % [
		action,
		float(values.get("Hunger", 0.0)),
		float(values.get("Thirst", 0.0)),
		float(values.get("Sleep", 0.0))
	]

func _show_sun_time() -> void:
	var cycle_state := "active"
	if sky_controller and "paused" in sky_controller:
		cycle_state = "paused" if sky_controller.paused else "active"
	_info_label.text = "SUN / TIME — day-night cycle is %s. Observation only; no time controls." % cycle_state

func _show_weather() -> void:
	_info_label.text = "WEATHER VIEW — weather simulation is not implemented yet."

func _set_quality(q: int) -> void:
	if planet and planet.has_method("apply_quality"):
		planet.apply_quality(q)
	if sun_light:
		sun_light.shadow_enabled = q != 0
		sun_light.directional_shadow_max_distance = 1600.0 if q == 1 else 2800.0
	_info_label.text = "GRAPHICS QUALITY — %s" % ["LOW", "MEDIUM", "HIGH"][q]

func _process(_delta: float) -> void:
	if not adam:
		return
	var brain: Node = adam.get_node_or_null("Brain")
	var needs: Node = adam.get_node_or_null("Needs")
	var action := String(brain.current_action) if brain else "Resting"
	var thought := String(brain.current_thought) if brain else "I listen to the wind."
	_stats_label.text = "ADAM  |  %s  |  FPS %d" % [action, Engine.get_frames_per_second()]
	_thought_label.text = "“%s”" % thought
	if needs and needs.has_method("get_values"):
		var values: Dictionary = needs.get_values()
		for key in _need_bars:
			_need_bars[key].value = float(values.get(key, 0.0))
