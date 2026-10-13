## The developer's window into the input layer. F1 toggles, F2 recalibrates.
## While it is open, F3..F10 drive the Kinect bridge supervisor, F11 toggles
## multiplayer and Shift+F11 cycles the join mode (see [constant BRIDGE_KEYS]).
## F12 stays free because Windows reserves it for debuggers. The right-hand
## panel has the same buttons. Both multiplayer keys save their one setting to
## user://bridge.cfg with the other bridge settings.
##
## This is the one place that shows the whole chain at once: which source won
## arbitration, what that source says about itself, the raw metres coming in,
## the calibrated cursor those metres become, the span doing the converting and
## how far a dwell has got. When input feels wrong, the answer is on this panel.
##
## It installs itself as a child of the window root rather than of a scene, so it
## survives every scene change and is available during a minigame that is still
## being written.
##
## The overlay never changes scenes. F2 emits [signal recalibrate_requested] and
## the host opens its calibration screen. A host adds its own rows (scores,
## session state) with [method add_section].
class_name UTFKctDebugOverlay
extends CanvasLayer

## F2 was pressed. The host connects this to its calibration screen.
signal recalibrate_requested()

const BridgeSupervisorScript = preload("res://addons/utfpr_kinect/core/bridge_supervisor.gd")

const OVERLAY_NAME: StringName = &"DebugOverlay"
const REFRESH_SECONDS: float = 0.1

const COLOUR_PANEL := Color(0.02, 0.03, 0.05, 0.86)
const COLOUR_TEXT := Color(0.86, 0.91, 0.96)
const COLOUR_KEY := Color(1.0, 0.824, 0.290)
const COLOUR_GOOD := Color(0.42, 0.87, 0.52)
const COLOUR_BAD := Color(0.95, 0.45, 0.42)

## Hotkey, needs Shift, supervisor command, button caption. Only live while
## the overlay is visible, so they never collide with gameplay keys. A key
## fires only with exactly its modifiers: Ctrl, Alt and Meta never match, and
## Shift must match the second field.
const BRIDGE_KEYS: Array = [
	[KEY_F3, false, &"start", "F3 start"],
	[KEY_F4, false, &"stop", "F4 stop"],
	[KEY_F5, false, &"restart", "F5 restart"],
	[KEY_F6, false, &"toggle_auto_restart", "F6 auto-restart"],
	[KEY_F7, false, &"cycle_variant", "F7 variant"],
	[KEY_F8, false, &"cycle_mask_size", "F8 mask size"],
	[KEY_F9, false, &"toggle_verbose", "F9 verbose"],
	[KEY_F10, false, &"toggle_autostart", "F10 launch at startup"],
	[KEY_F11, false, &"toggle_multiplayer", "F11 multiplayer"],
	[KEY_F11, true, &"cycle_join_mode", "Shift+F11 join mode"],
]
const BRIDGE_LOG_LINES: int = 10

var _label: RichTextLabel
var _panel: PanelContainer
var _bridge_label: RichTextLabel
var _refresh_left: float = 0.0

## Host sections, in the order they were added: {"title": String, "rows": Callable}.
static var _sections: Array[Dictionary] = []


## Adds a titled block below ADAPTERS. [param rows] returns a Dictionary of
## label -> value, read on every refresh. Adding a title again replaces it.
static func add_section(title: String, rows: Callable) -> void:
	remove_section(title)
	if title.is_empty() or not rows.is_valid():
		return
	_sections.append({"title": title, "rows": rows})


static func remove_section(title: String) -> void:
	for i in range(_sections.size() - 1, -1, -1):
		if str(_sections[i]["title"]) == title:
			_sections.remove_at(i)


static func get_section_titles() -> PackedStringArray:
	var titles := PackedStringArray()
	for section: Dictionary in _sections:
		titles.append(str(section["title"]))
	return titles


## Adds the overlay to the window root if it is not already there.
static func install(tree: SceneTree) -> CanvasLayer:
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.get_node_or_null(NodePath(String(OVERLAY_NAME)))
	if existing != null:
		return existing as CanvasLayer
	var overlay := UTFKctDebugOverlay.new()
	overlay.name = OVERLAY_NAME
	# Boot calls install from _ready while the root is still attaching the
	# scene. Add the overlay after that setup completes so F1 is available.
	tree.root.add_child.call_deferred(overlay)
	return overlay


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()


func _build() -> void:
	var margin := MarginContainer.new()
	# A developer tool keeps the engine's plain look. The complete default
	# theme stops lookups here, so the game theme's beveled buttons and
	# display font do not leak into these small controls.
	margin.theme = ThemeDB.get_default_theme()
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
	_build_bridge_panel(style)


func _build_bridge_panel(style: StyleBoxFlat) -> void:
	var margin := MarginContainer.new()
	margin.theme = ThemeDB.get_default_theme()
	margin.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	margin.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	margin.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	_bridge_label = RichTextLabel.new()
	_bridge_label.bbcode_enabled = true
	_bridge_label.fit_content = true
	_bridge_label.scroll_active = false
	_bridge_label.custom_minimum_size = Vector2(620, 0)
	_bridge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bridge_label.add_theme_font_size_override("normal_font_size", 16)
	_bridge_label.add_theme_font_size_override("bold_font_size", 16)
	_bridge_label.add_theme_color_override("default_color", COLOUR_TEXT)
	column.add_child(_bridge_label)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	column.add_child(grid)
	for entry: Array in BRIDGE_KEYS:
		var button := Button.new()
		button.text = String(entry[3])
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 14)
		button.pressed.connect(run_bridge_command.bind(entry[2]))
		grid.add_child(button)


func _supervisor() -> BridgeSupervisorScript:
	return UTFKctInputManager.get_bridge_supervisor()


## The [constant BRIDGE_KEYS] command a key press maps to, or an empty name.
static func command_for_key(event: InputEventKey) -> StringName:
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return &""
	for entry: Array in BRIDGE_KEYS:
		if event.keycode == int(entry[0]) and event.shift_pressed == bool(entry[1]):
			return entry[2]
	return &""


## Runs one debug command against the bridge supervisor. Returns false when
## there is no supervisor or the command is unknown.
func run_bridge_command(command: StringName) -> bool:
	# Multiplayer commands belong to UTFKctInputManager and work without a supervisor.
	match command:
		&"toggle_multiplayer":
			UTFKctInputManager.set_multiplayer_enabled(not UTFKctInputManager.is_multiplayer_enabled(), true)
			_refresh_left = 0.0
			return true
		&"cycle_join_mode":
			UTFKctInputManager.cycle_join_mode(true)
			_refresh_left = 0.0
			return true
	var supervisor := _supervisor()
	if supervisor == null:
		return false
	match command:
		&"start":
			supervisor.start()
		&"stop":
			supervisor.stop()
		&"restart":
			supervisor.restart()
		&"toggle_auto_restart":
			supervisor.set_auto_restart(not supervisor.auto_restart)
		&"cycle_variant":
			supervisor.cycle_variant()
		&"cycle_mask_size":
			supervisor.cycle_mask_size()
		&"toggle_verbose":
			supervisor.set_verbose(not supervisor.verbose)
		&"toggle_autostart":
			supervisor.set_autostart(not supervisor.autostart)
		_:
			return false
	_refresh_left = 0.0
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if InputMap.has_action(&"debug_toggle_overlay") and event.is_action_pressed(&"debug_toggle_overlay"):
		visible = not visible
		_refresh_left = 0.0
		get_viewport().set_input_as_handled()
		return
	if InputMap.has_action(&"debug_recalibrate") and event.is_action_pressed(&"debug_recalibrate"):
		recalibrate_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if visible and event is InputEventKey:
		var command := command_for_key(event as InputEventKey)
		if not command.is_empty():
			run_bridge_command(command)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_SECONDS
	_label.text = _compose()
	_bridge_label.text = compose_bridge()


## Text for the bridge panel. Public so tests can read it without rendering.
func compose_bridge() -> String:
	var supervisor := _supervisor()
	var lines: PackedStringArray = []
	lines.append("[b]BRIDGE[/b]   [color=#%s]F3..F11 or buttons[/color]" % COLOUR_KEY.to_html(false))
	lines.append("")
	if supervisor == null:
		lines.append(_row("status", "no supervisor"))
		return "\n".join(lines)
	var status: Dictionary = supervisor.get_status()
	var state := String(status["state"])
	var good := state == "running" or state == "external"
	var neutral := state == "starting" or state == "probing" or state == "stopping"
	var colour := COLOUR_GOOD if good else (COLOUR_KEY if neutral else COLOUR_BAD)
	var state_text := "[color=#%s]%s[/color]" % [colour.to_html(false), state]
	if float(status["restart_in_s"]) >= 0.0:
		state_text += "  restart in %.1f s" % float(status["restart_in_s"])
	elif state == "crashed" or state == "stalled":
		state_text += "  auto-restart off"
	lines.append(_row("status", state_text))
	if not String(status["disabled_reason"]).is_empty():
		lines.append(_row("why", String(status["disabled_reason"])))
	var chosen := String(status["variant"])
	var launched := String(status["launched_variant"])
	if not launched.is_empty() and launched != chosen:
		chosen += "  (last launch %s)" % launched
	lines.append(_row("variant", chosen))
	lines.append(_row("pid", str(status["pid"]) if int(status["pid"]) > 0 else "none"))
	var uptime := float(status["uptime_s"])
	lines.append(_row("uptime", ("%.1f s" % uptime) if uptime >= 0.0 else "-"))
	lines.append(_row("restarts", "%d  (failures in a row %d)" % [int(status["restart_count"]), int(status["failures"])]))
	var since := int(status["ms_since_packet"])
	lines.append(_row("packets/s", "%.1f   last %s" % [
		float(status["packets_per_s"]), ("%d ms ago" % since) if since >= 0 else "never"]))
	var error := String(status["last_error"])
	lines.append(_row("last error", error.replace("[", "[lb]") if not error.is_empty() else "none"))
	lines.append(_row("settings", "auto-restart %s   startup %s   mask %s   verbose %s" % [
		_on_off(bool(status["auto_restart"])), _on_off(bool(status["autostart"])),
		String(status["mask_size"]), _on_off(bool(status["verbose"]))]))
	var multi := _on_off(bool(status.get("multi", false)))
	if bool(status.get("multi_refused", false)):
		multi += " (bridge refused it, running single-body)"
	lines.append(_row("multi", "--multi %s   sim players %d" % [multi, int(status.get("sim_players", 0))]))
	if not String(status["exe"]).is_empty():
		lines.append(_row("exe", String(status["exe"]).get_file()))
	lines.append("")
	var captured := bool(status["log_captured"]) or int(status["pid"]) <= 0
	lines.append("[b]LOG[/b]%s" % ("" if captured else "   [color=#7c8a99]bridge output not captured[/color]"))
	for line: String in supervisor.get_log_lines(BRIDGE_LOG_LINES):
		lines.append("[color=#7c8a99]%s[/color]" % line.left(96).replace("[", "[lb]"))
	return "\n".join(lines)


## Roster section of the input panel. Public so tests can read it.
func compose_multiplayer() -> String:
	var lines: PackedStringArray = []
	var enabled := UTFKctInputManager.is_multiplayer_enabled()
	lines.append("[b]MULTIPLAYER[/b]   [color=#%s]F11 turn %s   Shift+F11 join mode[/color]" % [
		COLOUR_KEY.to_html(false), "off" if enabled else "on"])
	lines.append(_row("roster", "[color=#%s]%s[/color]   join %s" % [
		(COLOUR_GOOD if enabled else COLOUR_BAD).to_html(false),
		"on" if enabled else "off", String(UTFKctInputManager.get_join_mode())]))
	if not enabled:
		return "\n".join(lines)
	var pointers: PackedStringArray = []
	for id: StringName in UTFKctInputManager.get_pointer_ids():
		pointers.append(String(id))
	lines.append(_row("cursors", "%s   joins %s   lobby %s   pointers %s" % [
		String(UTFKctInputManager.get_cursor_mode()), _on_off(UTFKctInputManager.is_accepting_joins()),
		_on_off(UTFKctInputManager.is_lobby_open()), ", ".join(pointers)]))
	var roster: UTFKctPlayerRoster = UTFKctInputManager.get_roster()
	lines.append(_row("seats", "%d of %d in use   device tracks %d, asked for %d" % [
		roster.occupied_count(), roster.get_max_players(),
		UTFKctInputManager.get_device_max_bodies(), UTFKctInputManager.get_max_players()]))
	for slot: UTFKctPlayerSlot in roster.get_slots():
		var status := "empty"
		if slot.is_active():
			status = "active"
		elif slot.is_lost():
			status = "lost"
		var body := "body %d" % slot.body_id if slot.is_occupied() else "-"
		lines.append("  [color=#%s]##[/color] %-3s %-7s %-8s rebinds %d" % [
			slot.color.to_html(false), slot.label, status, body, slot.rebind_count])
	var progress := roster.get_join_progress()
	for id: Variant in progress:
		var value := float(progress[id])
		lines.append(_row("joining body %d" % int(id), "%s %3.0f%%" % [_bar(value), value * 100.0]))
	return "\n".join(lines)


func _on_off(value: bool) -> String:
	return "on" if value else "off"


func _compose() -> String:
	var profile := UTFKctAccessibilityManager.get_profile()
	var tracked := UTFKctInputManager.is_player_tracked()
	var adapter_reports := UTFKctInputManager.get_adapter_report()

	var lines: PackedStringArray = []
	lines.append("[b]INPUT[/b]   [color=#%s]F1 hide   F2 recalibrate[/color]" % COLOUR_KEY.to_html(false))
	lines.append("")

	lines.append(_row("source", String(UTFKctInputManager.get_active_source())))
	lines.append(_row("control", "%s (roster: %s)" % [
		String(UTFKctInputManager.get_control_state()), String(UTFKctInputManager.get_roster_source())]))
	lines.append(_row(
		"player",
		"[color=#%s]%s[/color]" % [
			(COLOUR_GOOD if tracked else COLOUR_BAD).to_html(false),
			"tracked" if tracked else "not tracked",
		]
	))
	lines.append(_row("body id", str(UTFKctInputManager.get_player_state().body_id)))
	lines.append(_row("joints", str(UTFKctInputManager.get_player_state().joints.size())))
	for entry: Dictionary in adapter_reports:
		if not bool(entry["active"]):
			continue
		var diagnostics := entry["diagnostics"] as Dictionary
		if diagnostics.has("depth_mask"):
			lines.append(_row("depth mask", str(diagnostics["depth_mask"])))
			if diagnostics.has("mask_reject"):
				lines.append(_row("mask reject", str(diagnostics["mask_reject"])))
	lines.append("")

	lines.append(compose_multiplayer())
	lines.append("")

	lines.append("[b]POSITION[/b]")
	var state := UTFKctInputManager.get_player_state()
	for hand: StringName in UTFKctInputManager.get_hand_ids():
		var joint := state.get_joint(
			UTFKctGenericJoint.Id.HAND_LEFT if hand == &"left" else UTFKctGenericJoint.Id.HAND_RIGHT)
		var raw := joint.position if joint != null and joint.is_usable() else Vector3.ZERO
		var offset := UTFKctAccessibilityManager.get_hand_offset(hand)
		var cursor := UTFKctInputManager.get_hand_cursor(hand)
		lines.append(_row("%s raw m" % hand, "x %+.3f  y %+.3f  z %+.3f" % [raw.x, raw.y, raw.z]))
		lines.append(_row("%s vs shoulders" % hand, "x %+.3f  y %+.3f" % [offset.x, offset.y]))
		lines.append(_row("%s cursor" % hand, "x %.3f  y %.3f" % [cursor.x, cursor.y]))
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
	if UTFKctAccessibilityManager.is_calibrating():
		lines.append(_row("capturing", "axis %d" % UTFKctAccessibilityManager.get_calibrating_axis()))
	lines.append("")

	lines.append("[b]GESTURE[/b]")
	for hand: StringName in UTFKctInputManager.get_hand_ids():
		var owner_id := String(UTFKctInputManager.get_hand_owner(hand))
		var progress := UTFKctInputManager.get_hand_dwell_progress(hand)
		lines.append(_row(
			"%s dwell" % hand,
			"%s  %.0f%%  of %.2fs  on %s" % [
				_bar(progress), progress * 100.0, profile.dwell_duration,
				owner_id if not owner_id.is_empty() else "none",
			]
		))
	lines.append(_row("swipe threshold", "%.3f normalized" % profile.swipe_threshold))
	lines.append(_row("smoothing", "%.2f" % profile.input_smoothing))
	lines.append(_row("dead zone", "%.3f" % profile.dead_zone))
	lines.append("")

	lines.append("[b]DEVICE[/b]")
	var info := UTFKctInputManager.get_device_info()
	if info.is_empty():
		lines.append(_row("info", "nothing announced"))
	else:
		for key: Variant in info:
			lines.append(_row(str(key), _format(info[key])))
	lines.append("")

	lines.append("[b]ADAPTERS[/b]")
	for entry: Dictionary in adapter_reports:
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

	for section: Dictionary in _sections:
		var rows := section["rows"] as Callable
		if not rows.is_valid():
			continue
		lines.append("")
		lines.append("[b]%s[/b]" % str(section["title"]))
		var values: Variant = rows.call()
		if values is Dictionary:
			for key: Variant in values:
				lines.append(_row(str(key), _format(values[key])))
	# Frame rate closes the last block, or gets its own when the host added none.
	if _sections.is_empty():
		lines.append("")
		lines.append("[b]FRAME[/b]")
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
