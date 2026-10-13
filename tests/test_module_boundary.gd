## Headless checks that addons/utfpr_kinect stands on its own.
##
##     godot --headless --path . -s tests/test_module_boundary.gd
##
## Exits 0 when everything passes, 1 otherwise. Two halves:
##
## 1. A source scan. No .gd, .tscn or .tres under the addon, comments
##    included, may name one of this game's autoloads or data scripts, or point
##    at a res:// path outside the addon.
## 2. The module screens with the default host hooks. Calibration, the lobby,
##    the cursor and the settings panel are built with every hook this game set
##    taken away, so they show the module's own words, and each one emits its
##    "done" signal instead of changing scenes.
##
## The file names no game autoload, so it also runs unchanged in a bare host
## project that has only the two module autoloads. Storage paths, including the
## running bridge supervisor's config path, are pointed at a scratch folder for
## the run, so the real profile and bridge config are never touched.
##
## Like tests/test_ui.gd, nothing that reads a module autoload is named at
## compile time: the autoloads only exist from the first process frame on.
extends SceneTree

const ADDON := "res://addons/utfpr_kinect"
const SCANNED_EXTENSIONS: PackedStringArray = ["gd", "tscn", "tres"]
const FORBIDDEN_NAMES: PackedStringArray = [
	"LocalizationManager", "AudioManager", "SceneManager", "SaveManager", "GameManager",
	"NarrationTexts", "EnergySliceRules",
]
## Folders under the addon that hold no Godot sources (the bridge is C# and
## native binaries).
const SKIPPED_FOLDERS: PackedStringArray = ["bridge"]

const SCRATCH := "user://module_boundary_test"
const CALIBRATION_SCENE := ADDON + "/ui/calibration.tscn"
const LOBBY_SCENE := ADDON + "/ui/lobby.tscn"
const CURSOR_SCENE := ADDON + "/ui/cursor.tscn"
const SETTINGS_SCENE := ADDON + "/ui/accessibility_ui.tscn"
const OVERLAY_SCRIPT := ADDON + "/ui/debug_overlay.gd"

var _access: Node
var _im: Node
var _english: Dictionary = {}
var _saved_hooks: Dictionary = {}
var _saved_locale: String = ""
var _saved_settings: Dictionary = {}
var _saved_profile: Resource = null
var _multiplayer_before: bool = false
var _supervisor: Node = null
var _saved_supervisor_config: String = ""

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	_run.call_deferred()
	return false


func _run() -> void:
	_access = root.get_node_or_null(^"UTFKctAccessibilityManager")
	_im = root.get_node_or_null(^"UTFKctInputManager")

	print("")
	print("=== Module boundary tests ===")
	print("")

	_test_sources_stay_inside_the_addon()
	_test_plugin_and_settings()
	if _access == null or _im == null:
		_expect(false, "the module autoloads are registered")
	else:
		_isolate()
		_test_default_hooks_speak_the_module_tables()
		await _test_calibration_reports_and_saves()
		await _test_lobby_reports_close()
		await _test_cursor_builds()
		await _test_settings_panel_reports()
		await _test_theme_setting()
		await _test_debug_overlay_sections()
		_restore()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- Source scan -------------------------------------------------------------


func _test_sources_stay_inside_the_addon() -> void:
	_begin("no addon source names a game autoload or a path outside the addon")
	var files := _files_under(ADDON)
	_expect(files.size() >= 40, "the scan found the addon sources (%d files)" % files.size())
	# A path with at least one folder, so "res://" itself and prose such as
	# "a res:// path" do not count.
	var outside := RegEx.create_from_string("res://(?!addons/utfpr_kinect/)[A-Za-z0-9_.-]+/[^\"'\\s)]*")
	var offenders: PackedStringArray = []
	for path in files:
		var source := FileAccess.get_file_as_string(path)
		for word in FORBIDDEN_NAMES:
			if source.contains(word):
				offenders.append("%s names %s" % [path.trim_prefix(ADDON + "/"), word])
		for found in outside.search_all(source):
			offenders.append("%s points at %s" % [path.trim_prefix(ADDON + "/"), found.get_string()])
	_expect(offenders.is_empty(), "every addon source stays inside the addon (%s)" % [offenders])


func _files_under(folder: String) -> PackedStringArray:
	var found: PackedStringArray = []
	for file_name in DirAccess.get_files_at(folder):
		if SCANNED_EXTENSIONS.has(file_name.get_extension()):
			found.append("%s/%s" % [folder, file_name])
	for child in DirAccess.get_directories_at(folder):
		if folder == ADDON and SKIPPED_FOLDERS.has(child):
			continue
		found.append_array(_files_under("%s/%s" % [folder, child]))
	return found


# --- Plugin and settings -----------------------------------------------------


func _test_plugin_and_settings() -> void:
	_begin("the plugin and its project settings")
	var plugin := ConfigFile.new()
	_expect(plugin.load(ADDON + "/plugin.cfg") == OK, "plugin.cfg loads")
	var script_path := "%s/%s" % [ADDON, str(plugin.get_value("plugin", "script", ""))]
	_expect(ResourceLoader.exists(script_path), "plugin.cfg names an existing script (%s)" % script_path)
	var plugin_script := load(script_path) as GDScript
	_expect(plugin_script != null and plugin_script.can_instantiate(), "the plugin script compiles")

	for entry: Dictionary in UTFKctSettings.TABLE:
		var value: Variant = UTFKctSettings.get_value(str(entry["name"]))
		_expect(typeof(value) == typeof(entry["default"]),
			"utfpr_kinect/%s reads as the default's type" % entry["name"])
	_expect(UTFKctSettings.default_of(UTFKctSettings.PROFILE_PATH) == "user://utfpr_kinect/profile.cfg",
		"the profile defaults to user://utfpr_kinect/profile.cfg")
	var module_theme := load(UTFKctSettings.DEFAULT_THEME) as Theme
	_expect(module_theme != null, "the module theme loads")
	if module_theme != null:
		var missing: PackedStringArray = []
		for variation: String in ["TileSetting", "TileNav", "TilePrimary", "TileChoice", "ChipOn", "ChipOff",
				"ChipOnLabel", "ChipOffLabel", "TileTitleLabel", "TileValueLabel", "CaptionLabel", "NavLabel",
				"PrimaryLabel", "AccentLabel", "ScreenTitleLabel", "BodyLabel", "HeadingLabel", "PageLabel",
				"Card", "DwellBar"]:
			if not module_theme.get_type_list().has(variation):
				missing.append(variation)
		for colour: String in ["text", "text_dark", "text_soft", "accent", "ok", "background"]:
			if not module_theme.has_color(colour, "GameColors"):
				missing.append("GameColors/" + colour)
		_expect(missing.is_empty(), "the module theme has every variation and colour the screens read (%s)" % [missing])


# --- Module screens with default hooks ---------------------------------------


## Default hooks, English module tables, and storage in a scratch folder.
func _isolate() -> void:
	_saved_hooks = UTFKctHost.get_hooks()
	_saved_locale = UTFKctHost.get_locale()
	UTFKctHost.reset()
	UTFKctHost.set_locale("en")
	_english = UTFKctHost.module_tables().get("en", {})
	var scratch_files := {UTFKctSettings.PROFILE_PATH: "profile.cfg", UTFKctSettings.BRIDGE_CONFIG_PATH: "bridge.cfg"}
	for setting: String in scratch_files:
		var name := UTFKctSettings.PREFIX + setting
		_saved_settings[name] = ProjectSettings.get_setting(name) if ProjectSettings.has_setting(name) else null
		ProjectSettings.set_setting(name, "%s/%s" % [SCRATCH, scratch_files[setting]])
	_saved_profile = (_access.call("get_profile") as Resource).duplicate()
	_multiplayer_before = _im.call("is_multiplayer_enabled")
	# The supervisor read its config path when it was created, before the
	# setting above changed, so point the running one at the scratch file too.
	_supervisor = _im.call("get_bridge_supervisor")
	if is_instance_valid(_supervisor):
		_saved_supervisor_config = str(_supervisor.get("config_path"))
		_supervisor.set("config_path", "%s/%s" % [SCRATCH, scratch_files[UTFKctSettings.BRIDGE_CONFIG_PATH]])


func _restore() -> void:
	_access.call("set_profile", _saved_profile)
	_im.call("set_multiplayer_enabled", _multiplayer_before)
	if is_instance_valid(_supervisor):
		_supervisor.set("config_path", _saved_supervisor_config)
	for name: String in _saved_settings:
		ProjectSettings.set_setting(name, _saved_settings[name])
	for file_name in DirAccess.get_files_at(SCRATCH):
		DirAccess.remove_absolute("%s/%s" % [SCRATCH, file_name])
	DirAccess.remove_absolute(SCRATCH)
	UTFKctHost.set_hooks(_saved_hooks)
	UTFKctHost.set_locale(_saved_locale)


func _test_default_hooks_speak_the_module_tables() -> void:
	_begin("with no host hooks, module text comes from the module tables")
	_expect(not _english.is_empty(), "the module ships English words")
	_expect(UTFKctHost.text("calibration.ready") == str(_english.get("calibration.ready", "")),
		"text() reads the module table")
	_expect(UTFKctHost.has_text("ui.lobby.title") and not UTFKctHost.has_text("ui.energy_slice.title"),
		"has_text() knows module keys and nothing of the game's")
	UTFKctHost.play_instruction(&"calibration_left")
	UTFKctHost.stop_instruction()
	UTFKctHost.play_sfx(&"tile_select")
	_expect(true, "the narration and sound hooks are silent no-ops")


func _test_calibration_reports_and_saves() -> void:
	_begin("calibration shows module words and emits finished instead of changing scenes")
	var screen := _instantiate(CALIBRATION_SCENE)
	if screen == null:
		return
	await process_frame
	var prompt := screen.get("_prompt") as Label
	_expect(prompt != null and _is_module_words(prompt.text), "the prompt is module text (%s)" % _text_of(prompt))
	var results: Array = []
	screen.connect(&"finished", func(skipped: bool) -> void: results.append(skipped))
	var scene_before := current_scene
	screen.call("_skip_calibration")
	_expect(results == [true], "skipping emits finished(true) once (%s)" % [results])
	_expect(current_scene == scene_before, "and the scene stays where it is")
	_expect(FileAccess.file_exists("%s/profile.cfg" % SCRATCH),
		"the profile is saved where utfpr_kinect/storage/profile_path points")
	screen.queue_free()
	await process_frame


func _test_lobby_reports_close() -> void:
	_begin("the lobby shows module words and emits closed instead of changing scenes")
	var lobby := _instantiate(LOBBY_SCENE)
	if lobby == null:
		return
	await process_frame
	var title := lobby.get("_title") as Label
	_expect(title != null and title.text == str(_english.get("ui.lobby.title", "?")),
		"the title is the module's (%s)" % _text_of(title))
	var prompt := lobby.get("_prompt_label") as Label
	_expect(prompt != null and _is_module_words(prompt.text), "the prompt is module text (%s)" % _text_of(prompt))
	var results: Array = []
	lobby.connect(&"closed", func(start: bool) -> void: results.append(start))
	lobby.call("_on_back")
	_expect(results == [false], "Back emits closed(false) once (%s)" % [results])
	_expect(not bool(_im.call("is_lobby_open")), "and closes the lobby session")
	lobby.queue_free()
	await process_frame


func _test_cursor_builds() -> void:
	_begin("the cursor builds with the module's words")
	var cursor := _instantiate(CURSOR_SCENE)
	if cursor == null:
		return
	await process_frame
	var hint := cursor.get("_hint_label") as Label
	_expect(hint == null or hint.text == str(_english.get(str(cursor.get("hint_key")), "?")),
		"the hint, when shown, is the module's (%s)" % _text_of(hint))
	cursor.queue_free()
	await process_frame


func _test_settings_panel_reports() -> void:
	_begin("the settings panel shows module words and reports through signals")
	var panel := _instantiate(SETTINGS_SCENE)
	if panel == null:
		return
	await process_frame
	var configured := UTFKctSettings.ui_theme()
	_expect(panel.get("theme") != null and panel.get("theme") == configured,
		"the panel applies the theme utfpr_kinect/ui/theme names (%s)" % _theme_path(panel))
	_expect_int(int(panel.call("get_page_count")), 2, "the module alone has two pages")
	var title := panel.get("_title") as Label
	_expect(title != null and title.text == str(_english.get("ui.accessibility.title", "?")),
		"the title is the module's (%s)" % _text_of(title))
	var events: Array = []
	panel.connect(&"calibration_requested", func() -> void: events.append("calibrate"))
	panel.connect(&"defaults_restored", func() -> void: events.append("reset"))
	panel.connect(&"closed", func() -> void: events.append("closed"))
	panel.call("_on_tile_activated", &"acc_calibrate")
	panel.call("_on_tile_activated", &"acc_reset")
	panel.call("_on_tile_activated", &"acc_done")
	_expect(events == ["calibrate", "reset", "closed"], "calibrate, reset and done each emit their signal (%s)" % [events])

	# A host page and tile, the way a game adds its own settings.
	var flips: Array = []
	var page := int(panel.call("add_page", &"ui.accessibility.subtitle_actions", 2))
	panel.call("add_tile", 1, {"id": &"host_toggle", "role": &"toggle", "icon": "gi_target.png",
		"value": func() -> bool: return flips.size() % 2 == 1,
		"toggle": func() -> void: flips.append(true)}, 0)
	panel.call("add_tile", 1, {"id": &"host_page", "role": &"action", "icon": "gi_gear.png", "opens_page": page})
	panel.call("_show_page", 1)
	var ids: Array = panel.call("get_visible_target_ids")
	_expect(ids == [&"host_toggle", &"acc_motion", &"acc_reset", &"host_page", &"acc_back", &"acc_done"],
		"host tiles land where asked (%s)" % [ids])
	panel.call("_on_tile_activated", &"host_toggle")
	_expect(flips.size() == 1, "a host toggle calls its own toggle")
	panel.call("_on_tile_activated", &"host_page")
	_expect_int(int(panel.call("get_page")), page, "a host action opens its page")
	panel.call("_on_tile_activated", &"acc_back")
	_expect_int(int(panel.call("get_page")), 1, "back returns to the page that opened it")
	panel.queue_free()
	await process_frame


func _test_debug_overlay_sections() -> void:
	_begin("the debug overlay takes host sections and reports F2")
	var overlay_script := load(OVERLAY_SCRIPT) as GDScript
	var titles_before: PackedStringArray = overlay_script.call("get_section_titles")
	overlay_script.call("add_section", "BOUNDARY", func() -> Dictionary: return {"answer": 42})
	var titles: PackedStringArray = overlay_script.call("get_section_titles")
	_expect(titles.has("BOUNDARY"), "add_section registers a titled block")
	var overlay := overlay_script.new() as CanvasLayer
	root.add_child(overlay)
	await process_frame
	var composed := str(overlay.call("_compose"))
	_expect(composed.contains("BOUNDARY") and composed.contains("42"), "the block and its rows are on the panel")
	var requests: Array = []
	overlay.connect(&"recalibrate_requested", func() -> void: requests.append(true))
	# The plugin adds debug_recalibrate when it is enabled. A bare host that
	# registered the autoloads by hand, without the plugin, may lack it.
	var plugins: PackedStringArray = ProjectSettings.get_setting("editor_plugins/enabled", PackedStringArray())
	var plugin_enabled := plugins.has(ADDON + "/plugin.cfg")
	if InputMap.has_action(&"debug_recalibrate"):
		var press := InputEventAction.new()
		press.action = &"debug_recalibrate"
		press.pressed = true
		overlay.call("_unhandled_input", press)
		_expect(requests.size() == 1, "F2 emits recalibrate_requested and nothing else")
	elif plugin_enabled:
		_expect(false, "the plugin is enabled, so its debug_recalibrate action exists")
	else:
		print("    skip  F2: the plugin is not enabled here and the project has no debug_recalibrate action")
	overlay_script.call("remove_section", "BOUNDARY")
	_expect(overlay_script.call("get_section_titles") == titles_before, "remove_section takes it out again")
	overlay.queue_free()
	await process_frame


## Unset, the screens use the module theme; a path, that exact theme; "", no
## root theme at all, so they inherit the project's.
func _test_theme_setting() -> void:
	_begin("utfpr_kinect/ui/theme decides the screens' root theme")
	_expect(UTFKctSettings.default_of(UTFKctSettings.UI_THEME) == UTFKctSettings.DEFAULT_THEME,
		"the default the plugin registers is the module theme")
	var name := UTFKctSettings.PREFIX + UTFKctSettings.UI_THEME
	var saved: Variant = ProjectSettings.get_setting(name) if ProjectSettings.has_setting(name) else null
	DirAccess.make_dir_recursive_absolute(SCRATCH)
	var custom_path := SCRATCH + "/custom_theme.tres"
	ResourceSaver.save(Theme.new(), custom_path)
	var custom := load(custom_path) as Theme
	var module_theme := load(UTFKctSettings.DEFAULT_THEME) as Theme
	var cases: Array = [
		[custom_path, custom, "a configured theme"],
		["", null, "no root theme when the setting is empty"],
		[null, module_theme, "the module theme when the setting is unset"],
	]
	for case: Array in cases:
		ProjectSettings.set_setting(name, case[0])
		for path: String in [SETTINGS_SCENE, LOBBY_SCENE, CALIBRATION_SCENE]:
			var screen := _instantiate(path)
			if screen == null:
				continue
			await process_frame
			_expect(screen.get("theme") == case[1], "%s: %s (%s)" % [path.get_file(), case[2], _theme_path(screen)])
			if path == LOBBY_SCENE:
				screen.call("_on_back")
			elif path == CALIBRATION_SCENE:
				_access.call("cancel_calibration")
			screen.queue_free()
			await process_frame
	ProjectSettings.set_setting(name, saved)


# --- Helpers -----------------------------------------------------------------


func _theme_path(node: Node) -> String:
	var theme := node.get("theme") as Theme
	return "<none>" if theme == null else (theme.resource_path if not theme.resource_path.is_empty() else "<unsaved>")


## Text that came out of a module table, not a raw key or an empty label.
func _is_module_words(text: String) -> bool:
	if text.is_empty():
		return false
	if _english.has(text):
		return false
	for key: String in _english:
		var words := str(_english[key])
		if text == words:
			return true
		# A formatted line ("Player %d, ...") matches on its fixed opening.
		var opening := words.get_slice("%", 0)
		if words.contains("%") and opening.length() >= 4 and text.begins_with(opening):
			return true
	return false


func _text_of(label: Label) -> String:
	return label.text if label != null else "<no label>"


func _instantiate(path: String) -> Node:
	var packed := load(path) as PackedScene
	if packed == null:
		_expect(false, "%s loads" % path)
		return null
	var node := packed.instantiate()
	root.add_child(node)
	return node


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
