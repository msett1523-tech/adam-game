extends CanvasLayer
class_name AdamUI
## Standalone, adapter-driven UI for Adam.
## This script intentionally does not access AdamMind or legacy AdamNeeds directly.
## Attach through AdamWorldAdapter.attach_ui(self) once that adapter hook is implemented.

const NEED_KEYS: Array[String] = [
	"hunger", "thirst", "sleep", "warmth", "safety", "curiosity", "loneliness"
]
const MOOD_TONES := {
	"content": Color(0.72, 0.92, 0.78),
	"curious": Color(0.72, 0.86, 1.0),
	"afraid": Color(1.0, 0.62, 0.55),
	"hungry": Color(1.0, 0.78, 0.48),
	"weary": Color(0.78, 0.76, 0.92),
	"lonely": Color(0.78, 0.82, 0.9)
}

var _adapter: Node
var _root: Control
var _thought_panel: PanelContainer
var _thought_label: Label
var _rule_toast: Label
var _debug_panel: PanelContainer
var _debug_text: RichTextLabel
var _needs_panel: VBoxContainer
var _need_bars: Dictionary = {}
var _refresh_elapsed := 0.0
var _thought_tween: Tween
var _toast_tween: Tween


func _ready() -> void:
	_build_ui()


func bind_adapter(adapter: Node) -> void:
	if _adapter == adapter:
		return
	_disconnect_adapter()
	_adapter = adapter
	if not is_instance_valid(_adapter):
		return

	if _adapter.has_signal("thought_relayed"):
		_adapter.connect("thought_relayed", Callable(self, "_on_thought_relayed"))
	if _adapter.has_signal("rule_relayed"):
		_adapter.connect("rule_relayed", Callable(self, "_on_rule_relayed"))

	_refresh_from_adapter()


func _disconnect_adapter() -> void:
	if not is_instance_valid(_adapter):
		_adapter = null
		return
	var thought_cb := Callable(self, "_on_thought_relayed")
	var rule_cb := Callable(self, "_on_rule_relayed")
	if _adapter.has_signal("thought_relayed") and _adapter.is_connected("thought_relayed", thought_cb):
		_adapter.disconnect("thought_relayed", thought_cb)
	if _adapter.has_signal("rule_relayed") and _adapter.is_connected("rule_relayed", rule_cb):
		_adapter.disconnect("rule_relayed", rule_cb)
	_adapter = null


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_root)

	_build_thought_bubble()
	_build_rule_toast()
	_build_needs_view()
	_build_debug_panel()
	_build_debug_toggle()


func _build_thought_bubble() -> void:
	_thought_panel = PanelContainer.new()
	_thought_panel.anchor_left = 0.5
	_thought_panel.anchor_right = 0.5
	_thought_panel.anchor_top = 1.0
	_thought_panel.anchor_bottom = 1.0
	_thought_panel.offset_left = -230.0
	_thought_panel.offset_right = 230.0
	_thought_panel.offset_top = -112.0
	_thought_panel.offset_bottom = -58.0
	_thought_panel.modulate.a = 0.0
	_thought_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_thought_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_thought_panel.add_child(margin)

	_thought_label = Label.new()
	_thought_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_thought_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thought_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_thought_label.add_theme_font_size_override("font_size", 16)
	_thought_label.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0))
	margin.add_child(_thought_label)


func _build_rule_toast() -> void:
	_rule_toast = Label.new()
	_rule_toast.anchor_left = 0.5
	_rule_toast.anchor_right = 0.5
	_rule_toast.offset_left = -180.0
	_rule_toast.offset_right = 180.0
	_rule_toast.offset_top = 18.0
	_rule_toast.offset_bottom = 58.0
	_rule_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rule_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rule_toast.add_theme_font_size_override("font_size", 14)
	_rule_toast.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0))
	_rule_toast.modulate.a = 0.0
	_rule_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_rule_toast)


func _build_needs_view() -> void:
	_needs_panel = VBoxContainer.new()
	_needs_panel.position = Vector2(16.0, 78.0)
	_needs_panel.custom_minimum_size = Vector2(190.0, 0.0)
	_needs_panel.add_theme_constant_override("separation", 4)
	_needs_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_needs_panel)

	for key in NEED_KEYS:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		_needs_panel.add_child(line)

		var name_label := Label.new()
		name_label.text = key.capitalize()
		name_label.custom_minimum_size.x = 72.0
		name_label.add_theme_font_size_override("font_size", 12)
		line.add_child(name_label)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = 0.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(82.0, 12.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(bar)
		_need_bars[key] = bar


func _build_debug_panel() -> void:
	_debug_panel = PanelContainer.new()
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.anchor_top = 0.0
	_debug_panel.anchor_bottom = 0.0
	_debug_panel.offset_left = -330.0
	_debug_panel.offset_right = -12.0
	_debug_panel.offset_top = 64.0
	_debug_panel.offset_bottom = 470.0
	_debug_panel.visible = false
	_debug_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_debug_panel)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_debug_panel.add_child(scroll)

	_debug_text = RichTextLabel.new()
	_debug_text.bbcode_enabled = true
	_debug_text.fit_content = true
	_debug_text.scroll_active = false
	_debug_text.custom_minimum_size = Vector2(290.0, 0.0)
	_debug_text.add_theme_font_size_override("normal_font_size", 12)
	scroll.add_child(_debug_text)


func _build_debug_toggle() -> void:
	var toggle := Button.new()
	toggle.text = "DEBUG"
	toggle.anchor_left = 1.0
	toggle.anchor_right = 1.0
	toggle.anchor_top = 1.0
	toggle.anchor_bottom = 1.0
	toggle.offset_left = -104.0
	toggle.offset_right = -14.0
	toggle.offset_top = -58.0
	toggle.offset_bottom = -12.0
	toggle.custom_minimum_size = Vector2(90.0, 44.0)
	toggle.pressed.connect(_toggle_debug)
	_root.add_child(toggle)


func _toggle_debug() -> void:
	_debug_panel.visible = not _debug_panel.visible
	if _debug_panel.visible:
		_refresh_from_adapter()


func _process(delta: float) -> void:
	_refresh_elapsed += delta
	if _refresh_elapsed >= 1.0:
		_refresh_elapsed = 0.0
		_refresh_from_adapter()


func _refresh_from_adapter() -> void:
	if not is_instance_valid(_adapter):
		return

	if _adapter.has_method("read_needs_readonly"):
		var needs_data: Variant = _adapter.call("read_needs_readonly")
		if needs_data is Dictionary:
			_update_needs(needs_data)

	if _debug_panel.visible and _adapter.has_method("get_debug_snapshot"):
		var snapshot: Variant = _adapter.call("get_debug_snapshot")
		if snapshot is Dictionary:
			_update_debug(snapshot)


func _update_needs(values: Dictionary) -> void:
	for key in NEED_KEYS:
		var raw_value: Variant = values.get(key, 0.0)
		var urgency := clampf(float(raw_value), 0.0, 1.0)
		var bar: ProgressBar = _need_bars[key]
		bar.value = urgency
		bar.tooltip_text = "%s urgency: %.0f%%" % [key.capitalize(), urgency * 100.0]


func _on_thought_relayed(thought_text: String, mood: String, _intent: String, _confidence: float) -> void:
	var clean_text := thought_text.strip_edges()
	if clean_text.is_empty():
		return
	_thought_label.text = clean_text
	_thought_label.add_theme_color_override(
		"font_color",
		MOOD_TONES.get(mood, Color(0.96, 0.97, 1.0))
	)
	if _thought_tween and _thought_tween.is_running():
		_thought_tween.kill()
	_thought_panel.modulate.a = 1.0
	_thought_tween = create_tween()
	_thought_tween.tween_interval(3.4)
	_thought_tween.tween_property(_thought_panel, "modulate:a", 0.0, 0.6)


func _on_rule_relayed(rule_summary: String, confidence: float, shot_count: int) -> void:
	var clean_summary := rule_summary.strip_edges()
	if clean_summary.is_empty():
		return
	_rule_toast.text = "Rule learned · %s · %d evidence · %d%%" % [
		clean_summary,
		shot_count,
		roundi(clampf(confidence, 0.0, 1.0) * 100.0)
	]
	if _toast_tween and _toast_tween.is_running():
		_toast_tween.kill()
	_rule_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.8)
	_toast_tween.tween_property(_rule_toast, "modulate:a", 0.0, 0.5)


func _update_debug(snapshot: Dictionary) -> void:
	var lines: Array[String] = []
	lines.append("[b]ADAM MIND · DEBUG[/b]")
	lines.append("Clock: %s" % _fmt_number(snapshot.get("clock", 0.0), 1))
	lines.append("Intent: %s" % str(snapshot.get("intent", "—")))
	lines.append("Mood: %s" % str(snapshot.get("mood", "—")))
	lines.append("Trust in voice: %s" % _fmt_percent(snapshot.get("trust_in_voice", 0.0)))
	lines.append("Danger: %s" % _fmt_percent(snapshot.get("danger", 0.0)))
	lines.append("Threat: %s" % str(snapshot.get("threat", "")))
	lines.append("Storm: %s" % _fmt_percent(snapshot.get("storm", 0.0)))
	lines.append("")
	lines.append("[b]TOP INTENTS[/b]")
	var top_scores: Variant = snapshot.get("top_scores", [])
	if top_scores is Array:
		for entry in top_scores:
			if entry is Dictionary:
				lines.append("• %s — %s" % [
					str(entry.get("intent", "?")),
					_fmt_number(entry.get("score", 0.0), 2)
				])
	lines.append("")
	lines.append("[b]NEEDS · URGENCY[/b]")
	var needs_data: Variant = snapshot.get("needs", {})
	if needs_data is Dictionary:
		for key in NEED_KEYS:
			lines.append("%s: %s" % [key.capitalize(), _fmt_percent(needs_data.get(key, 0.0))])
	lines.append("")
	lines.append("[b]RULES[/b] (%s)" % str(snapshot.get("rule_count", 0)))
	var rules: Variant = snapshot.get("rules", [])
	if rules is Array:
		for rule in rules:
			if rule is Dictionary:
				lines.append("• %s | %s" % [
					str(rule.get("id", "?")),
					str(rule.get("outcome", ""))
				])
				lines.append("  confidence %s · evidence %s · contradictions %s" % [
					_fmt_percent(rule.get("confidence", 0.0)),
					str(rule.get("evidence_count", 0)),
					str(rule.get("contradictions", 0))
				])
	lines.append("")
	lines.append("Pending: %s · Places: %s" % [
		str(snapshot.get("pending_count", 0)),
		str(snapshot.get("place_count", 0))
	])
	lines.append("")
	lines.append("[b]RECENT EVENTS[/b]")
	var events: Variant = snapshot.get("recent_events", [])
	if events is Array:
		for event in events:
			if event is Dictionary:
				lines.append("• %s @ %s" % [
					str(event.get("type", "?")),
					_fmt_number(event.get("time", 0.0), 1)
				])
				if event.has("subject"):
					lines.append("  %s" % str(event.get("subject", "")))
	_debug_text.text = "\n".join(lines)


func _fmt_number(value: Variant, decimals: int = 1) -> String:
	return ("%." + str(decimals) + "f") % float(value)


func _fmt_percent(value: Variant) -> String:
	return "%.0f%%" % (clampf(float(value), 0.0, 1.0) * 100.0)


## Future UI controls should route voice requests through the adapter only.
func submit_sky_voice(text: String, tone: String = "calm") -> void:
	if is_instance_valid(_adapter) and _adapter.has_method("send_sky_voice"):
		_adapter.call("send_sky_voice", text, tone)


## Future UI controls should route subconscious cues through the adapter only.
func submit_subconscious_cue(cue: String, intensity: float) -> void:
	if is_instance_valid(_adapter) and _adapter.has_method("send_subconscious_cue"):
		_adapter.call("send_subconscious_cue", cue, clampf(intensity, 0.0, 1.0))
