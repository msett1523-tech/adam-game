extends CanvasLayer
## In-world field notes and live condition meters.

@export var planet: Node3D
@export var god_camera: Node3D
@export var sky_controller: Node
@export var sun_light: DirectionalLight3D
@export var adam: Node3D
@export var animal_system: Node
@export var plant_editor: Node

var _stats_label: Label
var _thought_label: Label
var _inventory_label: Label
var _need_bars: Dictionary = {}
var _sun_btn: Button
var _focus_btn: Button
var _plant_status: Label
var _chat_panel: PanelContainer
var _chat_log: RichTextLabel
var _chat_input: LineEdit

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
	_inventory_label = Label.new()
	_inventory_label.position = Vector2(18, 76)
	_inventory_label.add_theme_font_size_override("font_size", 13)
	_inventory_label.add_theme_color_override("font_color", Color(0.82, 0.92, 0.78))
	root.add_child(_inventory_label)
	var needs_panel := VBoxContainer.new()
	needs_panel.position = Vector2(18, 105)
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
	var controls := HBoxContainer.new()
	controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	controls.offset_top = -72
	controls.offset_bottom = -12
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 8)
	root.add_child(controls)
	_add_btn(controls, "LOW", func(): _set_quality(0))
	_add_btn(controls, "MID", func(): _set_quality(1))
	_add_btn(controls, "HIGH", func(): _set_quality(2))
	_add_btn(controls, "WALK", func(): adam.manual_walk())
	_add_btn(controls, "RUN", func(): adam.manual_run())
	_add_btn(controls, "REST", func(): adam.manual_rest())
	_sun_btn = _add_btn(controls, "PAUSE SUN", _toggle_sun)
	_focus_btn = _add_btn(controls, "FOCUS ADAM", _toggle_focus)
	_add_btn(controls, "ORBIT", func(): god_camera.reset_orbit())
	_add_btn(controls, "CHAT ADAM", _toggle_chat)
	_build_chat_panel(root)

	var animal_controls := HBoxContainer.new()
	animal_controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	animal_controls.offset_top = -126
	animal_controls.offset_bottom = -78
	animal_controls.alignment = BoxContainer.ALIGNMENT_CENTER
	animal_controls.add_theme_constant_override("separation", 8)
	root.add_child(animal_controls)
	_add_action_btn(animal_controls, "HUNT", "hunt_nearest")
	_add_action_btn(animal_controls, "TAME / FEED", "tame_nearest")
	_add_action_btn(animal_controls, "BREED", "breed_nearest_pair")
	_add_action_btn(animal_controls, "HARVEST", "harvest_nearest_carcass")

	var plant_controls := HBoxContainer.new()
	plant_controls.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	plant_controls.offset_top = -180
	plant_controls.offset_bottom = -132
	plant_controls.alignment = BoxContainer.ALIGNMENT_CENTER
	plant_controls.add_theme_constant_override("separation", 6)
	root.add_child(plant_controls)
	_add_plant_btn(plant_controls, "NEW CLUSTER", "create_patch")
	_add_plant_btn(plant_controls, "SELECT", "select_nearest_patch")
	_add_plant_btn(plant_controls, "COPY", "copy_selected")
	_add_plant_btn(plant_controls, "PASTE", "paste_selected")
	_add_plant_btn(plant_controls, "DUPLICATE", "duplicate_selected")
	_add_plant_btn(plant_controls, "MOVE", "move_selected")
	_add_plant_btn(plant_controls, "ROTATE 15°", "rotate_selected")
	_add_plant_btn(plant_controls, "DELETE", "delete_selected")
	_plant_status = Label.new()
	_plant_status.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_plant_status.offset_top = -211
	_plant_status.offset_bottom = -184
	_plant_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_plant_status.add_theme_font_size_override("font_size", 14)
	_plant_status.add_theme_color_override("font_color", Color(0.95, 0.88, 0.62))
	root.add_child(_plant_status)


func _build_chat_panel(root: Control) -> void:
	_chat_panel = PanelContainer.new()
	_chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_chat_panel.position = Vector2(-370, -390)
	_chat_panel.custom_minimum_size = Vector2(350, 270)
	_chat_panel.visible = false
	_chat_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_chat_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_chat_panel.add_child(column)
	var heading := Label.new()
	heading.text = "CHAT WITH ADAM"
	heading.add_theme_font_size_override("font_size", 16)
	column.add_child(heading)
	_chat_log = RichTextLabel.new()
	_chat_log.bbcode_enabled = true
	_chat_log.fit_content = false
	_chat_log.scroll_active = true
	_chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_log.custom_minimum_size = Vector2(320, 175)
	_chat_log.append_text("[color=khaki]ADAM:[/color] ငါ နားထောင်နေတယ်။")
	column.add_child(_chat_log)
	var entry_row := HBoxContainer.new()
	column.add_child(entry_row)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "ADAM ကို စာရေးပါ..."
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.text_submitted.connect(_send_chat_message)
	entry_row.add_child(_chat_input)
	var send_button := Button.new()
	send_button.text = "SEND"
	send_button.pressed.connect(func(): _send_chat_message(_chat_input.text))
	entry_row.add_child(send_button)

func _toggle_chat() -> void:
	if _chat_panel:
		_chat_panel.visible = not _chat_panel.visible
		if _chat_panel.visible and _chat_input:
			_chat_input.grab_focus()

func _send_chat_message(message: String) -> void:
	var clean := message.strip_edges()
	if clean.is_empty() or not adam:
		return
	var brain: Node = adam.get_node_or_null("Brain")
	if brain == null or not brain.has_method("receive_owner_message"):
		_chat_log.append_text("\n[color=orange]SYSTEM:[/color] ADAM chat is unavailable.")
		return
	_chat_log.append_text("\n[color=lightblue]YOU:[/color] " + clean.c_escape())
	var reply := String(brain.call("receive_owner_message", clean))
	_chat_log.append_text("\n[color=khaki]ADAM:[/color] " + reply.c_escape())
	_chat_log.scroll_to_line(_chat_log.get_line_count())
	_chat_input.clear()

func _add_btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(105, 48)
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _add_action_btn(parent: Node, text: String, method_name: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(92, 42)
	button.add_theme_font_size_override("font_size", 12)
	button.pressed.connect(func(): _run_animal_action(method_name))
	parent.add_child(button)
	return button


func _add_plant_btn(parent: Node, text: String, method_name: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(105, 44)
	button.add_theme_font_size_override("font_size", 11)
	button.pressed.connect(func(): _run_plant_action(method_name))
	parent.add_child(button)
	return button

func _run_plant_action(method_name: String) -> void:
	if plant_editor == null or not plant_editor.has_method(method_name):
		if _plant_status:
			_plant_status.text = "Plant editor is unavailable"
		return
	var result: Variant = plant_editor.call(method_name)
	if _plant_status:
		_plant_status.text = String(plant_editor.call("get_status"))

func _run_animal_action(method_name: String) -> void:
	if animal_system == null or not animal_system.has_method(method_name):
		return
	var message := String(animal_system.call(method_name))
	var brain: Node = adam.get_node_or_null("Brain") if adam else null
	if brain:
		brain.current_thought = message
	if _thought_label:
		_thought_label.text = "“%s”" % message

func _set_quality(q: int) -> void:
	if planet and planet.has_method("apply_quality"):
		planet.apply_quality(q)
	if sun_light:
		sun_light.shadow_enabled = q != 0
		sun_light.directional_shadow_max_distance = 1600.0 if q == 1 else 2800.0

func _toggle_sun() -> void:
	if sky_controller and sky_controller.has_method("toggle_pause"):
		var paused: bool = sky_controller.toggle_pause()
		_sun_btn.text = "PLAY SUN" if paused else "PAUSE SUN"

func _toggle_focus() -> void:
	var focused: bool = god_camera.toggle_adam_focus()
	_focus_btn.text = "WIDE VIEW" if focused else "FOCUS ADAM"

func _process(_delta: float) -> void:
	if _plant_status and plant_editor and plant_editor.has_method("get_status"):
		_plant_status.text = String(plant_editor.call("get_status"))
	if not adam:
		return
	var brain: Node = adam.get_node_or_null("Brain")
	var needs: Node = adam.get_node_or_null("Needs")
	var action := String(brain.current_action) if brain else "Resting"
	var thought := String(brain.current_thought) if brain else "I listen to the wind."
	_stats_label.text = "ADAM  |  %s  |  FPS %d" % [action, Engine.get_frames_per_second()]
	_thought_label.text = "“%s”" % thought
	var inventory: Node = adam.get_node_or_null("Inventory")
	if inventory:
		var population: Dictionary = animal_system.get_population_summary() if animal_system and animal_system.has_method("get_population_summary") else {}
		_inventory_label.text = "Berries %d  |  Meat %d  |  Hide %d  |  Bones %d  |  Animals %d (Wild %d / Tame %d)" % [
			inventory.get_item_count("berries"),
			inventory.get_item_count("meat"),
			inventory.get_item_count("hide"),
			inventory.get_item_count("bones"),
			int(population.get("total", 0)),
			int(population.get("wild", 0)),
			int(population.get("domesticated", 0))
		]
	if needs:
		var values: Dictionary = needs.get_values()
		for key in _need_bars:
			_need_bars[key].value = float(values.get(key, 0.0))
