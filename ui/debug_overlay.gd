## The developer's window into the input layer. F1 toggles, F2 recalibrates.
##
## This is the one place that shows the whole chain at once: which source won
## arbitration, what that source says about itself, the raw metres coming in,
## the calibrated cursor those metres become, the span doing the converting and
## how far a dwell has got. When input feels wrong, the answer is on this panel.
##
## It installs itself as a child of the window root rather than of a scene, so it
## survives every scene change and is available during a minigame that is still
## being written.
class_name DebugOverlay
extends CanvasLayer

const OVERLAY_NAME: StringName = &"DebugOverlay"
const REFRESH_SECONDS: float = 0.1

const COLOUR_PANEL := Color(0.02, 0.03, 0.05, 0.86)
const COLOUR_TEXT := Color(0.86, 0.91, 0.96)
const COLOUR_KEY := Color(1.0, 0.824, 0.290)
const COLOUR_GOOD := Color(0.42, 0.87, 0.52)
const COLOUR_BAD := Color(0.95, 0.45, 0.42)

var _label: RichTextLabel
var _panel: PanelContainer
var _refresh_left: float = 0.0


## Adds the overlay to the window root if it is not already there.
static func install(tree: SceneTree) -> CanvasLayer:
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.get_node_or_null(NodePath(String(OVERLAY_NAME)))
	if existing != null:
		return existing as CanvasLayer
	var overlay := DebugOverlay.new()
	overlay.name = OVERLAY_NAME
	tree.root.add_child(overlay)
	return overlay


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_TOP_LEFT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = COLOUR_PANEL
	style.border_color = Color(0.25, 0.30, 0.36)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(18)
	_panel.add_theme_stylebox_override("panel", style)
	margin.add_child(_panel)

	_label = RichTextLabel.new()
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.custom_minimum_size = Vector2(640, 0)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("normal_font_size", 18)
	_label.add_theme_font_size_override("bold_font_size", 18)
	_label.add_theme_color_override("default_color", COLOUR_TEXT)
	_panel.add_child(_label)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if InputMap.has_action(&"debug_toggle_overlay") and event.is_action_pressed(&"debug_toggle_overlay"):
		visible = not visible
		_refresh_left = 0.0
		get_viewport().set_input_as_handled()
		return
	if InputMap.has_action(&"debug_recalibrate") and event.is_action_pressed(&"debug_recalibrate"):
		SceneManager.open_calibration()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_SECONDS
	_label.text = _compose()


func _compose() -> String:
	var profile := AccessibilityManager.get_profile()
	var raw := InputManager.get_hand_position()
	var offset := AccessibilityManager.get_calibration_offset()
	var cursor := InputManager.get_normalized_hand_position()
	var tracked := InputManager.is_player_tracked()

	var lines: PackedStringArray = []
	lines.append("[b]INPUT[/b]   [color=#%s]F1 hide   F2 recalibrate[/color]" % COLOUR_KEY.to_html(false))
	lines.append("")

	lines.append(_row("source", String(InputManager.get_active_source())))
	lines.append(_row(
		"player",
		"[color=#%s]%s[/color]" % [
			(COLOUR_GOOD if tracked else COLOUR_BAD).to_html(false),
			"tracked" if tracked else "not tracked",
		]
	))
	lines.append(_row("body id", str(InputManager.get_player_state().body_id)))
	lines.append(_row("joints", str(InputManager.get_player_state().joints.size())))
	lines.append("")

	lines.append("[b]POSITION[/b]")
	lines.append(_row("hand raw m", "x %+.3f  y %+.3f  z %+.3f" % [raw.x, raw.y, raw.z]))
	lines.append(_row("vs shoulders m", "x %+.3f  y %+.3f" % [offset.x, offset.y]))
	lines.append(_row("cursor 0..1", "x %.3f  y %.3f" % [cursor.x, cursor.y]))
	lines.append("")

	lines.append("[b]CALIBRATION[/b]")
	lines.append(_row(
		"horizontal",
		"%+.3f .. %+.3f   span %.3f m" % [
			profile.left_limit, profile.right_limit, profile.horizontal_span()
		]
	))
	lines.append(_row(
		"vertical",
		"%+.3f .. %+.3f   span %.3f m" % [
			profile.down_limit, profile.up_limit, profile.vertical_span()
		]
	))
	if AccessibilityManager.is_calibrating():
		lines.append(_row("capturing", "axis %d" % AccessibilityManager.get_calibrating_axis()))
	lines.append("")

	lines.append("[b]GESTURE[/b]")
	var owner_id := String(InputManager.get_cursor_owner())
	lines.append(_row("dwell owner", owner_id if not owner_id.is_empty() else "none"))
	lines.append(_row(
		"dwell",
		"%s  %.0f%%  of %.2fs" % [
			_bar(InputManager.get_dwell_progress()),
			InputManager.get_dwell_progress() * 100.0,
			profile.dwell_duration,
		]
	))
	lines.append(_row("swipe threshold", "%.3f normalized" % profile.swipe_threshold))
	lines.append(_row("smoothing", "%.2f" % profile.input_smoothing))
	lines.append(_row("dead zone", "%.3f" % profile.dead_zone))
	lines.append("")

	lines.append("[b]DEVICE[/b]")
	var info := InputManager.get_device_info()
	if info.is_empty():
		lines.append(_row("info", "nothing announced"))
	else:
		for key: Variant in info:
			lines.append(_row(str(key), _format(info[key])))
	lines.append("")

	lines.append("[b]ADAPTERS[/b]")
	for entry: Dictionary in InputManager.get_adapter_report():
		var marker := "*" if bool(entry["active"]) else " "
		var available := bool(entry["available"])
		lines.append("%s [color=#%s]%-16s[/color] p%-4d %s" % [
			marker,
			(COLOUR_GOOD if available else COLOUR_BAD).to_html(false),
			String(entry["source_id"]),
			int(entry["priority"]),
			"available" if available else "idle",
		])
		var diagnostics := entry["diagnostics"] as Dictionary
		for key: Variant in diagnostics:
			lines.append("      [color=#7c8a99]%s[/color] %s" % [str(key), _format(diagnostics[key])])

	lines.append("")
	lines.append("[b]SESSION[/b]")
	lines.append(_row("minigame", String(GameManager.get_current_minigame())))
	lines.append(_row("completed", "%d of %d" % [
		GameManager.get_completed().size(), GameManager.get_session_script().size()
	]))
	lines.append(_row("city energy", "%.0f%%" % (GameManager.get_city_energy() * 100.0)))
	lines.append(_row("stars", str(GameManager.get_stars())))
	lines.append(_row("fps", str(int(Engine.get_frames_per_second()))))

	return "\n".join(lines)


func _row(key: String, value: String) -> String:
	return "[color=#7c8a99]%-16s[/color] %s" % [key, value]


func _bar(value: float) -> String:
	var filled := int(round(clampf(value, 0.0, 1.0) * 16.0))
	return "[%s%s]" % ["#".repeat(filled), ".".repeat(16 - filled)]


func _format(value: Variant) -> String:
	match typeof(value):
		TYPE_FLOAT:
			return "%.3f" % float(value)
		TYPE_VECTOR2:
			var v := value as Vector2
			return "%.3f, %.3f" % [v.x, v.y]
		TYPE_ARRAY:
			return str(value)
		_:
			return str(value)
