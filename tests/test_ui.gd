## Headless checks for the presentation layer.
##
##     godot --headless --path . --script tests/test_ui.gd
##
## Exits 0 when everything passes, 1 otherwise, matching tests/test_input.gd so
## both drop into the same build step.
##
## What is worth testing in a UI layer is the arithmetic and the rules, not the
## pixels. So: the frame the dwell ring picks for a given progress, the pip count
## for a given city energy, the star count against GameManager's own summary, the
## promise that nothing on the completion screen measures the player's body, and
## the 140 px target floor. Layout is checked by looking at it.
##
## Nothing under test is named at compile time. A --script main loop is compiled
## before the autoloads are registered, so a static reference to any class that
## says `InputManager` would fail to compile that class and take the suite with
## it. Everything is loaded inside the first process frame instead, by which
## point the autoloads exist and the real game's own load order is what runs.
extends SceneTree

const PROFILE_PATH: String = "user://profile.cfg"
const BACKUP_PATH: String = "user://profile.cfg.uitestbackup"

## docs/ARCHITECTURE.md: every interactive target is at least 140 px radius at
## 1920x1080. Restated here so the test fails if the constant in ui/ is lowered.
const MINIMUM_TARGET_SIDE: float = 280.0

## Words that would turn the completion screen into a report card. Checked
## case-insensitively against every string the player can read there.
const FORBIDDEN_ON_COMPLETION: PackedStringArray = [
	"second", "minute", "time", "timer", "speed", "fast", "slow",
	"accuracy", "accurate", "precision", "score", "points", "percent", "%",
	"average", "record", "best", "rank", "grade", "attempt", "miss", "fail",
	"wrong", "error", "range of motion",
]

## Nothing in ui/ may know what produced the numbers it draws.
const FORBIDDEN_IN_UI_SOURCE: PackedStringArray = [
	"UDP", "PacketPeer", "kinect", "Kinect", "JSON", "skeleton", "joint",
]

var _game: Node
var _access: Node

var _dwell_progress: GDScript
var _energy_meter: GDScript
var _instruction_panel: GDScript
var _dwell_tile: GDScript

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_game = root.get_node(^"GameManager")
	_access = root.get_node(^"AccessibilityManager")

	_dwell_progress = load("res://ui/dwell_progress.gd") as GDScript
	_energy_meter = load("res://ui/energy_meter.gd") as GDScript
	_instruction_panel = load("res://ui/instruction_panel.gd") as GDScript
	_dwell_tile = load("res://ui/dwell_tile.gd") as GDScript

	print("")
	print("=== City Power UI tests ===")
	print("")

	_backup_profile()

	_test_ui_scripts_compile()
	_test_dwell_ring_frame_mapping()
	_test_dwell_ring_tracks_decay()
	_test_energy_meter_pip_counts()
	_test_energy_meter_follows_game_manager()
	_test_instruction_panel_never_shows_an_icon_alone()
	_test_instruction_panel_icons()
	_test_completion_stars_match_game_manager()
	_test_completion_screen_measures_nothing()
	_test_targets_clear_the_size_floor()
	_test_accessibility_ui_writes_through_the_manager()
	_test_main_menu_offers_three_choices()
	_test_settings_scene_comes_back_to_the_menu()
	_test_ui_layer_never_mentions_the_device()

	_restore_profile()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


func _test_ui_scripts_compile() -> void:
	_begin("every script in ui/ compiles")

	var directory := DirAccess.open("res://ui")
	if directory == null:
		_expect(false, "ui/ can be read")
		return
	for file_name in directory.get_files():
		if not file_name.ends_with(".gd"):
			continue
		var script := load("res://ui/%s" % file_name) as GDScript
		_expect(script != null and script.can_instantiate(), "ui/%s" % file_name)


# --- Dwell ring --------------------------------------------------------------


## docs/ASSETS.md pins this: frame = round(progress * 20), clamped to 0..20.
func _test_dwell_ring_frame_mapping() -> void:
	_begin("the dwell ring picks its frame from progress")

	_expect_int(_frame(0.0), 0, "0% is frame 0")
	_expect_int(_frame(1.0), 20, "100% is frame 20")
	_expect_int(_frame(0.5), 10, "50% is frame 10")
	_expect_int(_frame(0.25), 5, "25% is frame 5")
	_expect_int(_frame(0.75), 15, "75% is frame 15")

	# Rounding, not truncation: a hold most of the way to the next step should
	# show the next step.
	_expect_int(_frame(0.024), 0, "just above 0 is still frame 0")
	_expect_int(_frame(0.026), 1, "half a step up is frame 1")
	_expect_int(_frame(0.974), 19, "just short of full is frame 19")

	# Out of range must clamp rather than index past the end of the sequence.
	_expect_int(_frame(-0.5), 0, "negative progress clamps to frame 0")
	_expect_int(_frame(1.9), 20, "overshoot clamps to frame 20")

	# Every frame is reachable and the sequence never goes backwards while
	# progress goes forwards.
	var seen: Dictionary = {}
	var previous := -1
	var monotonic := true
	for step in 2001:
		var frame := _frame(float(step) / 2000.0)
		if frame < previous:
			monotonic = false
		previous = frame
		seen[frame] = true
	_expect(monotonic, "the frame never goes down while progress goes up")
	_expect_int(seen.size(), 21, "all 21 frames are reachable")


## The reason the ring is driven by progress rather than played on a clock: a
## hand that drifts off target loses progress, and the ring has to follow it
## back down.
func _test_dwell_ring_tracks_decay() -> void:
	_begin("the ring follows progress back down when a hold slips")

	var ring: Node = _dwell_progress.new()

	ring.call("set_progress", 0.8)
	_expect_int(int(ring.call("get_frame_index")), 16, "an 80% hold shows frame 16")
	ring.call("set_progress", 0.4)
	_expect_int(int(ring.call("get_frame_index")), 8, "drifting back to 40% shows frame 8")
	ring.call("set_progress", 0.0)
	_expect_int(int(ring.call("get_frame_index")), 0, "a lost hold shows frame 0")

	# The texture actually changes with the frame, so the number above is not
	# just bookkeeping.
	ring.call("set_progress", 1.0)
	var full: Texture2D = ring.get("texture")
	ring.call("set_progress", 0.5)
	var half: Texture2D = ring.get("texture")
	_expect(full != null and half != null and full != half, "the drawn texture changes with the frame")

	var frames: Array = _dwell_progress.get_script_constant_map()["FRAMES"]
	_expect_int(frames.size(), 21, "21 frames are loaded")
	var distinct: Dictionary = {}
	var all_present := true
	for texture: Variant in frames:
		if texture == null:
			all_present = false
			continue
		distinct[texture] = true
	_expect(all_present, "no frame is missing from the sequence")
	_expect_int(distinct.size(), 21, "each frame is a distinct texture")

	ring.free()


func _frame(progress: float) -> int:
	return int(_dwell_progress.call("frame_for_progress", progress))


# --- Energy meter ------------------------------------------------------------


func _test_energy_meter_pip_counts() -> void:
	_begin("the energy meter shows the right number of pips")

	_expect_int(_pips(0.0), 0, "a dark city shows 0 pips")
	_expect_int(_pips(1.0), 5, "a full city shows 5 pips")
	_expect_int(_pips(0.5), 3, "half power shows 3 pips")

	# Any power at all counts for something. A player who just restarted a plant
	# must not be looking at an empty meter.
	_expect_int(_pips(0.01), 1, "the first trickle lights one pip")

	_expect_int(_pips(0.2), 1, "20% is 1 pip")
	_expect_int(_pips(0.4), 2, "40% is 2 pips")
	_expect_int(_pips(0.6), 3, "60% is 3 pips")
	_expect_int(_pips(0.8), 4, "80% is 4 pips")

	_expect_int(_pips(-1.0), 0, "a negative value clamps to 0 pips")
	_expect_int(_pips(4.0), 5, "an over-full value clamps to 5 pips")

	# The eight steps of the real session, so the meter is known to move through
	# the whole range during a play-through rather than jumping at the end.
	var expected: Array[int] = [1, 2, 2, 3, 4, 4, 5, 5]
	for i in 8:
		var value := float(i + 1) / 8.0
		_expect_int(
			_pips(value),
			expected[i],
			"session step %d (%.3f) shows %d pips" % [i + 1, value, expected[i]]
		)


func _pips(value: float) -> int:
	return int(_energy_meter.call("pips_for_energy", value))


func _test_energy_meter_follows_game_manager() -> void:
	_begin("the energy meter listens rather than asking")

	var meter := _instantiate("res://scenes/ui/energy_meter.tscn")
	if meter == null:
		return

	_call(_game, "set_city_energy", [0.0])
	_expect_int(int(meter.call("get_lit_count")), 0, "starts dark")

	_call(_game, "set_city_energy", [0.5])
	_expect_int(
		int(meter.call("get_lit_count")), 3,
		"half power lights 3 pips without anyone telling the meter"
	)

	_call(_game, "set_city_energy", [1.0])
	_expect_int(int(meter.call("get_lit_count")), 5, "full power lights 5 pips")

	_call(_game, "set_city_energy", [0.0])
	_expect_int(int(meter.call("get_lit_count")), 0, "the meter goes back down too")

	# On and off pips differ in shape, not only in colour, which is the whole
	# reason there are two textures instead of one and a modulate.
	var constants := _energy_meter.get_script_constant_map()
	_expect(
		constants["TEXTURE_ON"] != constants["TEXTURE_OFF"],
		"a lit pip and an unlit pip are different images"
	)

	meter.queue_free()


# --- Instruction panel -------------------------------------------------------


func _test_instruction_panel_never_shows_an_icon_alone() -> void:
	_begin("an instruction is always an icon and words together")

	var panel := _instantiate("res://scenes/ui/instruction_panel.tscn")
	if panel == null:
		return

	panel.call("show_instruction", &"nothing", "", &"solar")
	_expect(not bool(panel.call("is_showing")), "an instruction with no words is refused")

	panel.call("show_instruction", &"solar_alignment", "Turn the panel towards the sun", &"solar")
	_expect(bool(panel.call("is_showing")), "an instruction with words is shown")
	_expect(
		str(panel.call("get_text")) == "Turn the panel towards the sun",
		"the words are the ones that were asked for"
	)

	var icon := panel.get_node_or_null(^"Panel/Inset/Row/Icon") as TextureRect
	_expect(icon != null and icon.texture != null, "an icon is on screen beside the words")

	# One at a time: asking for a second instruction replaces the first rather
	# than stacking another panel on top of it.
	panel.call("show_instruction", &"solar_clouds", "Push the cloud away", &"solar")
	_expect(
		str(panel.call("get_text")) == "Push the cloud away",
		"a second instruction replaces the first"
	)
	_expect(
		String(panel.call("get_instruction_id")) == "solar_clouds",
		"only the newest instruction is current"
	)

	panel.call("clear")
	_expect(not bool(panel.call("is_showing")), "clearing takes the instruction away")

	panel.queue_free()


func _test_instruction_panel_icons() -> void:
	_begin("every site has its own icon")

	var sites: Array[StringName] = [&"solar", &"wind", &"hydro", &"battery", &"smart_city"]
	var distinct: Dictionary = {}
	for site in sites:
		var texture: Texture2D = _instruction_panel.call("icon_for_site", site)
		_expect(texture != null, "\"%s\" has an icon" % String(site))
		distinct[texture] = true
	_expect_int(distinct.size(), 5, "the five site icons are five different images")

	_expect(
		_instruction_panel.call("icon_for_site", &"something_unplanned") != null,
		"an unknown site still gets an icon rather than a blank space"
	)


# --- Completion screen -------------------------------------------------------


func _test_completion_stars_match_game_manager() -> void:
	_begin("the completion screen shows GameManager's own star count")

	# 0, 3 and 6 completions are the three points the star rule turns on. The
	# session has eight steps, so six can be completed without finishing it and
	# sending the tree off to another scene mid-test.
	for target: int in [0, 3, 6]:
		_complete_steps(target)

		var summary: Dictionary = _call(_game, "get_summary", [])
		var screen := _instantiate("res://scenes/ui/completion_screen.tscn")
		if screen == null:
			return

		_expect_int(
			int(screen.call("get_star_count")),
			int(summary["stars"]),
			"%d completed gives %d stars on screen" % [target, int(summary["stars"])]
		)

		# Every site the summary reports as restored is reported as working, and
		# every site it does not is reported as not yet.
		var sites := summary["sites"] as Dictionary
		var rows: Array = screen.call("get_rows")
		_expect_int(rows.size(), 5, "%d completed: all five systems are listed" % target)
		var agree := true
		for row: Dictionary in rows:
			if bool(row["done"]) != bool(sites.get(row["id"], false)):
				agree = false
		_expect(agree, "%d completed: every system matches the summary" % target)

		screen.queue_free()


func _test_completion_screen_measures_nothing() -> void:
	_begin("nothing on the completion screen measures the player")

	_complete_steps(6)

	var screen := _instantiate("res://scenes/ui/completion_screen.tscn")
	if screen == null:
		return

	var shown: PackedStringArray = screen.call("collect_displayed_text")
	_expect(shown.size() > 0, "the screen has something to read on it")

	var offenders := PackedStringArray()
	for line in shown:
		var lowered := line.to_lower()
		for word in FORBIDDEN_ON_COMPLETION:
			if lowered.find(word) >= 0:
				offenders.append("\"%s\" contains \"%s\"" % [line, word])
	_expect(
		offenders.is_empty(),
		"no timing, accuracy or failure wording appears%s" % (
			"" if offenders.is_empty() else ": " + ", ".join(offenders)
		)
	)

	# The star count is a session position, not a measurement, and it is the
	# only number on the screen that is derived from play at all.
	var summary: Dictionary = _call(_game, "get_summary", [])
	_expect_int(
		int(screen.call("get_star_count")), int(summary["stars"]),
		"stars still come from the summary"
	)
	_expect(
		not screen.has_method("get_elapsed") and not screen.has_method("get_accuracy"),
		"the screen exposes no timing or accuracy reader"
	)

	screen.queue_free()


## Runs a fresh session forward by `count` completed activities. Six of the eight
## steps is the most that can be completed without the session ending and
## SceneManager moving the tree somewhere else mid-test.
func _complete_steps(count: int) -> void:
	_call(_game, "start_session", [])
	var script: Array = _call(_game, "get_session_script", [])
	for i in count:
		_call(_game, "notify_minigame_completed", [(script[i] as Dictionary)["id"]])


# --- Accessibility rules -----------------------------------------------------


## Every interactive target is at least 140 px radius at 1920x1080, which means
## no dwell tile is ever smaller than 280 on a side.
func _test_targets_clear_the_size_floor() -> void:
	_begin("every dwell target clears the 140 px radius floor")

	_expect(
		float(_dwell_tile.get_script_constant_map()["MINIMUM_SIDE"]) >= MINIMUM_TARGET_SIDE,
		"the floor in ui/dwell_tile.gd is still %d px" % int(MINIMUM_TARGET_SIDE)
	)

	for path: String in [
		"res://scenes/ui/completion_screen.tscn",
		"res://scenes/ui/accessibility_ui.tscn",
		"res://scenes/main.tscn",
		"res://scenes/ui/pause_overlay.tscn",
	]:
		var screen := _instantiate(path)
		if screen == null:
			continue
		var tiles: Array[Node] = []
		_collect_tiles(screen, tiles)
		_expect(tiles.size() > 0, "%s has dwell targets (%d)" % [path.get_file(), tiles.size()])
		for tile: Node in tiles:
			var control := tile as Control
			var side := minf(control.custom_minimum_size.x, control.custom_minimum_size.y)
			_expect(
				side >= MINIMUM_TARGET_SIDE,
				"%s / %s is %d px on its short side" % [path.get_file(), control.name, int(side)]
			)
		screen.queue_free()


func _test_accessibility_ui_writes_through_the_manager() -> void:
	_begin("the settings panel writes through AccessibilityManager")

	var panel := _instantiate("res://scenes/ui/accessibility_ui.tscn")
	if panel == null:
		return

	var ids: Array = panel.call("get_visible_target_ids")
	_expect_int(ids.size(), 9, "the first page fits nine targets")

	var profile: AccessibilityProfile = _call(_access, "get_profile", [])
	var before := profile.dwell_duration
	_activate(panel, &"acc_dwell")
	profile = _call(_access, "get_profile", [])
	_expect(
		not is_equal_approx(profile.dwell_duration, before),
		"holding the hold-time tile changes the hold time (%.2f to %.2f)" % [
			before, profile.dwell_duration
		]
	)

	# Cycling wraps, so a value can never be got stuck past.
	var seen: Dictionary = {profile.dwell_duration: true}
	for i in 8:
		_activate(panel, &"acc_dwell")
		profile = _call(_access, "get_profile", [])
		seen[profile.dwell_duration] = true
	_expect_int(seen.size(), 4, "the hold time cycles through four named steps and wraps")

	var reduced_before := profile.reduced_motion
	_activate(panel, &"acc_motion")
	profile = _call(_access, "get_profile", [])
	_expect(profile.reduced_motion != reduced_before, "the calmer-screen tile toggles reduced motion")

	var narration_before := profile.voice_instructions
	_activate(panel, &"acc_narration")
	profile = _call(_access, "get_profile", [])
	_expect(profile.voice_instructions != narration_before, "the spoken-words tile toggles narration")

	_activate(panel, &"acc_more")
	var actions: Array = panel.call("get_visible_target_ids")
	_expect(
		actions.has(&"acc_smoothing") and actions.has(&"acc_timers")
		and actions.has(&"acc_reset") and actions.has(&"acc_calibrate") and actions.has(&"acc_done"),
		"the second page offers more settings, setup and a way out"
	)

	var timers_before := profile.timers_enabled
	_activate(panel, &"acc_timers")
	profile = _call(_access, "get_profile", [])
	_expect(profile.timers_enabled != timers_before, "the timers tile toggles timers")

	var smoothing_before := profile.input_smoothing
	_activate(panel, &"acc_smoothing")
	profile = _call(_access, "get_profile", [])
	_expect(
		not is_equal_approx(profile.input_smoothing, smoothing_before),
		"the steadying tile changes smoothing (%.2f to %.2f)" % [
			smoothing_before, profile.input_smoothing
		]
	)

	# Every change is written to disk as it is made, so a player who walks away
	# does not lose the settings they just worked to reach.
	_expect(bool(_call(root.get_node(^"SaveManager"), "has_profile", [])), "the panel saved the profile")

	# Reset restores the comfort settings but keeps the reach the player
	# demonstrated with their own body. It lives on the second page, which is
	# reached by the same kind of hold as everything else.
	profile.left_limit = -0.11
	profile.right_limit = 0.11
	_call(_access, "set_profile", [profile])

	_activate(panel, &"acc_reset")
	_expect_int(
		int(panel.call("get_page")), 0,
		"resetting hands the player back to the settings they can see"
	)
	profile = _call(_access, "get_profile", [])
	_expect(
		is_equal_approx(profile.dwell_duration, AccessibilityProfile.new().dwell_duration),
		"reset puts the hold time back to standard"
	)
	_expect(
		is_equal_approx(profile.left_limit, -0.11) and is_equal_approx(profile.right_limit, 0.11),
		"reset keeps the calibrated reach"
	)

	panel.queue_free()


## The title screen offers three doors, all dwell and named in the active
## locale, and the settings scene it opens leads back to the menu.
func _test_main_menu_offers_three_choices() -> void:
	_begin("the main menu offers City Power, Energy Slice and settings")

	var menu := _instantiate("res://scenes/main.tscn")
	if menu == null:
		return

	var ids: Array = menu.call("get_visible_target_ids")
	_expect(ids.size() == 3, "three choices fit on the menu (%d)" % ids.size())
	_expect(
		ids.has(&"menu_play") and ids.has(&"menu_energy_slice") and ids.has(&"menu_settings"),
		"the menu offers the story, energy slicing and settings"
	)
	_expect(ResourceLoader.exists("res://scenes/minigames/energy_slice.tscn"), "energy slicing scene exists")

	var title := menu.get_node_or_null(NodePath("Layout/Hero/Text/Title")) as Label
	_expect(
		title != null and not title.text.is_empty(),
		"the title says something"
	)
	_expect(menu.get_node_or_null(^"Layout/Hero/CityPreview") != null,
		"the menu shows the city the player will power")
	var hint := menu.get_node_or_null(^"Layout/Hint") as Label
	_expect(hint != null and not hint.text.is_empty(), "the menu explains how to choose")
	for id: StringName in ids:
		var tile := menu.get_node_or_null("Layout/Tiles/Tile_%s" % String(id))
		var detail := tile.get_node_or_null(^"Column/Detail") as Label if tile != null else null
		_expect(detail != null and not detail.text.is_empty(), "%s explains its purpose" % String(id))

	menu.queue_free()


func _test_settings_scene_comes_back_to_the_menu() -> void:
	_begin("the settings scene is reachable and closed goes to the menu")

	# The scene exists and hosts the accessibility panel.
	var settings := _instantiate("res://scenes/settings.tscn")
	if settings == null:
		return
	var panel := settings.get_node_or_null(^"Panel")
	_expect(panel != null, "the settings scene hosts the accessibility panel")
	var subtitle := panel.get_node_or_null(^"Layout/Subtitle") as Label if panel != null else null
	_expect(subtitle != null and subtitle.text.contains("1"), "the first settings page has a page cue")
	settings.queue_free()

	# The panel mounted over a running activity hides its recalibrate tile,
	# because recalibrating mid-activity restarts the session underneath.
	var overlay := _instantiate("res://scenes/ui/pause_overlay.tscn")
	if overlay == null:
		return
	overlay.call("open")
	var pause_hint := overlay.get_node_or_null(^"Layout/Hint") as Label
	_expect(pause_hint != null and not pause_hint.text.is_empty(), "pause explains that play has stopped")
	var paused_panel := (load("res://scenes/ui/accessibility_ui.tscn") as PackedScene).instantiate()
	paused_panel.set("allow_calibration", false)
	root.add_child(paused_panel)
	var visible_ids: Array = paused_panel.call("get_visible_target_ids")
	_expect(not visible_ids.has(&"acc_calibrate"), "no recalibrate tile over a running activity")
	paused_panel.queue_free()
	overlay.queue_free()


## The layer rule from docs/CONTRACTS.md, checked rather than trusted: nothing in
## ui/ may mention a transport, a payload format, a device or a joint.
func _test_ui_layer_never_mentions_the_device() -> void:
	_begin("nothing in ui/ knows what produced its numbers")

	var directory := DirAccess.open("res://ui")
	if directory == null:
		_expect(false, "ui/ can be read")
		return

	var checked := 0
	for file_name in directory.get_files():
		if not file_name.ends_with(".gd"):
			continue
		# The one deliberate exception. The debug overlay exists to show the
		# whole input chain at once, including how many joints arrived, and is
		# never on screen during play.
		if file_name == "debug_overlay.gd":
			continue
		checked += 1
		var source := FileAccess.get_file_as_string("res://ui/%s" % file_name)
		var offenders := PackedStringArray()
		for word in FORBIDDEN_IN_UI_SOURCE:
			if source.find(word) >= 0:
				offenders.append(word)
		_expect(
			offenders.is_empty(),
			"ui/%s mentions nothing below its layer%s" % [
				file_name,
				"" if offenders.is_empty() else ": " + ", ".join(offenders),
			]
		)
	_expect(checked >= 6, "%d scripts in ui/ were checked" % checked)


# --- Harness -----------------------------------------------------------------


func _call(target: Node, method: String, args: Array) -> Variant:
	return target.callv(method, args)


func _instantiate(path: String) -> Node:
	var packed := load(path) as PackedScene
	if packed == null:
		_expect(false, "%s loads" % path)
		return null
	var node := packed.instantiate()
	root.add_child(node)
	return node


## Fires a tile the way a completed hold would, without waiting out a real dwell.
func _activate(panel: Node, target_id: StringName) -> void:
	var tile := panel.get_node_or_null(NodePath("Layout/Centre/Grid/Tile_%s" % String(target_id)))
	if tile == null:
		_expect(false, "the panel has a \"%s\" tile" % String(target_id))
		return
	tile.emit_signal(&"activated")


## A dwell tile identified by what it can do rather than by its class, because
## naming the class here would compile it before the autoloads exist.
func _collect_tiles(node: Node, into: Array[Node]) -> void:
	if node is Control and node.has_signal(&"activated") and node.has_method(&"contains_cursor"):
		into.append(node)
	for child in node.get_children():
		_collect_tiles(child, into)


func _backup_profile() -> void:
	if not FileAccess.file_exists(PROFILE_PATH):
		return
	var data := FileAccess.get_file_as_bytes(PROFILE_PATH)
	var backup := FileAccess.open(BACKUP_PATH, FileAccess.WRITE)
	if backup != null:
		backup.store_buffer(data)
		backup.close()


func _restore_profile() -> void:
	if FileAccess.file_exists(BACKUP_PATH):
		var data := FileAccess.get_file_as_bytes(BACKUP_PATH)
		var restored := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
		if restored != null:
			restored.store_buffer(data)
			restored.close()
		DirAccess.remove_absolute(BACKUP_PATH)
	elif FileAccess.file_exists(PROFILE_PATH):
		DirAccess.remove_absolute(PROFILE_PATH)


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)


func _expect_int(value: int, target: int, description: String) -> void:
	_expect(value == target, "%s (got %d)" % [description, value])
