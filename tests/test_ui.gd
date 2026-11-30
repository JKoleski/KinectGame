## Headless checks for the presentation layer.
##
##     godot --headless --path . --script tests/test_ui.gd
##
## Exits 0 when everything passes, 1 otherwise. It tests the arithmetic and rules, not the pixels.
##
## Nothing under test is named at compile time: a --script main loop compiles before the autoloads
## are registered, so everything loads inside the first process frame instead.
extends SceneTree

const PROFILE_PATH: String = "user://profile.cfg"
const SETTINGS_PATH: String = "user://settings.cfg"
const BACKUP_SUFFIX: String = ".uitestbackup"

## docs/ARCHITECTURE.md: every interactive target is at least 140 px radius at
## 1920x1080. Restated here so the test fails if the constant in ui/ is lowered.
const MINIMUM_TARGET_SIDE: float = 280.0

## UI script folders: the game shell and the module's ready-made UI.
const UI_FOLDERS: PackedStringArray = ["ui", "addons/utfpr_kinect/ui"]

## Nothing in ui/ may know what produced the numbers it draws.
const FORBIDDEN_IN_UI_SOURCE: PackedStringArray = [
	"UDP", "PacketPeer", "kinect", "Kinect", "JSON", "skeleton", "joint",
]

var _access: Node

var _dwell_progress: GDScript
var _dwell_tile: GDScript

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_access = root.get_node(^"UTFKctAccessibilityManager")

	_dwell_progress = load("res://addons/utfpr_kinect/ui/dwell_progress.gd") as GDScript
	_dwell_tile = load("res://addons/utfpr_kinect/ui/dwell_tile.gd") as GDScript

	print("")
	print("=== Energy Slice UI tests ===")
	print("")

	_backup_profile()

	_test_ui_scripts_compile()
	_test_dwell_ring_frame_mapping()
	_test_dwell_ring_tracks_decay()
	_test_targets_clear_the_size_floor()
	_test_accessibility_ui_writes_through_the_manager()
	_test_hand_size_picker()
	_test_there_is_no_hand_setting()
	_test_fresh_tiles_wait_for_the_hand_to_arrive()
	_test_one_hold_fires_once()
	_test_overlap_strip_has_one_owner()
	_test_two_hands_on_one_tile_fire_once()
	_test_frozen_hand_cannot_lock_out_the_other()
	_test_tile_charge_clears_when_the_player_leaves()
	_test_boot_scene_routes_into_the_game()
	_test_settings_scene_comes_back_to_the_game()
	_test_ui_layer_never_mentions_the_device()

	_restore_profile()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


func _test_ui_scripts_compile() -> void:
	_begin("every script in ui/ compiles")

	for folder in UI_FOLDERS:
		var directory := DirAccess.open("res://" + folder)
		if directory == null:
			_expect(false, "%s/ can be read" % folder)
			return
		for file_name in directory.get_files():
			if not file_name.ends_with(".gd"):
				continue
			var script := load("res://%s/%s" % [folder, file_name]) as GDScript
			_expect(script != null and script.can_instantiate(), "%s/%s" % [folder, file_name])


## docs/ASSETS.md pins this: frame = round(progress * 20), clamped to 0..20.
func _test_dwell_ring_frame_mapping() -> void:
	_begin("the dwell ring picks its frame from progress")

	_expect_int(_frame(0.0), 0, "0% is frame 0")
	_expect_int(_frame(1.0), 20, "100% is frame 20")
	_expect_int(_frame(0.5), 10, "50% is frame 10")
	_expect_int(_frame(0.25), 5, "25% is frame 5")
	_expect_int(_frame(0.75), 15, "75% is frame 15")

	# Rounding, not truncation: a hold most of the way to the next step shows it.
	_expect_int(_frame(0.024), 0, "just above 0 is still frame 0")
	_expect_int(_frame(0.026), 1, "half a step up is frame 1")
	_expect_int(_frame(0.974), 19, "just short of full is frame 19")

	# Out of range must clamp rather than index past the end of the sequence.
	_expect_int(_frame(-0.5), 0, "negative progress clamps to frame 0")
	_expect_int(_frame(1.9), 20, "overshoot clamps to frame 20")

	# Every frame is reachable and the sequence never goes backwards.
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


## The ring follows progress, not a clock, because a hand that drifts off target loses progress.
func _test_dwell_ring_tracks_decay() -> void:
	_begin("the ring follows progress back down when a hold slips")

	var ring: Node = _dwell_progress.new()

	ring.call("set_progress", 0.8)
	_expect_int(int(ring.call("get_frame_index")), 16, "an 80% hold shows frame 16")
	ring.call("set_progress", 0.4)
	_expect_int(int(ring.call("get_frame_index")), 8, "drifting back to 40% shows frame 8")
	ring.call("set_progress", 0.0)
	_expect_int(int(ring.call("get_frame_index")), 0, "a lost hold shows frame 0")

	# The texture changes with the frame, not just the number above.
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


## Every interactive target is at least 140 px radius at 1920x1080, which means
## no dwell tile is ever smaller than 280 on a side.
func _test_targets_clear_the_size_floor() -> void:
	_begin("every dwell target clears the 140 px radius floor")

	_expect(
		float(_dwell_tile.get_script_constant_map()["MINIMUM_SIDE"]) >= MINIMUM_TARGET_SIDE,
		"the floor in addons/utfpr_kinect/ui/dwell_tile.gd is still %d px" % int(MINIMUM_TARGET_SIDE)
	)

	for path: String in [
		"res://addons/utfpr_kinect/ui/accessibility_ui.tscn",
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
	_begin("the settings panel writes through UTFKctAccessibilityManager")

	# The settings scene, so this game's own tiles (language, voice, look) are
	# on the panel the way the player meets them.
	var host := _instantiate("res://scenes/settings.tscn")
	if host == null:
		return
	var panel := host.get_node(^"Panel")

	var ids: Array = panel.call("get_visible_target_ids")
	_expect_int(ids.size(), 10, "the first page holds ten targets, the hand use, group cursor and no-touch tiles included")
	_expect(ids.has(&"acc_no_touch"), "the game wires the no-touch areas editor")
	_activate(panel, &"acc_hand_use")
	_expect_int((panel.call("get_visible_target_ids") as Array).size(), 4, "the hand use picker offers both, right and left, and back")
	_activate(panel, &"acc_hand_use_choice_1")
	_expect_int(int(root.get_node(^"UTFKctAccessibilityManager").call("get_hand_use")), int(UTFKctAccessibilityProfile.HandUse.RIGHT),
		"choosing right only sets the profile")
	_activate(panel, &"acc_hand_use")
	_activate(panel, &"acc_hand_use_choice_0")
	_expect_int(int(root.get_node(^"UTFKctAccessibilityManager").call("get_hand_use")), int(UTFKctAccessibilityProfile.HandUse.BOTH), "and both hands again")
	_expect(
		ids.has(&"acc_calibrate") and ids.has(&"acc_more") and ids.has(&"acc_done"),
		"the first page keeps calibration, the way to more settings, and the way out apart"
	)

	# A setting with several values opens a picker of named choices.
	_activate(panel, &"acc_dwell")
	_expect_int(int(panel.call("get_view")), 1, "holding the hold-time tile opens its picker")
	var choices: Array = panel.call("get_visible_target_ids")
	_expect(choices.has(&"acc_dwell_choice_0") and choices.has(&"acc_dwell_choice_3")
		and choices.has(&"acc_picker_back"), "the picker shows four choices and a way back")
	var current := panel.find_child("Tile_acc_dwell_choice_1", true, false)
	_expect(current != null and bool(current.get("selected")), "the current hold time is marked")

	var profile: UTFKctAccessibilityProfile = _call(_access, "get_profile", [])
	_activate(panel, &"acc_dwell_choice_3")
	profile = _call(_access, "get_profile", [])
	_expect(is_equal_approx(profile.dwell_duration, 2.6), "choosing the slowest hold time applies it (%.2f)" % profile.dwell_duration)
	_expect_int(int(panel.call("get_view")), 0, "choosing a value goes back to the page")

	_activate(panel, &"acc_dwell")
	_activate(panel, &"acc_picker_back")
	profile = _call(_access, "get_profile", [])
	_expect(is_equal_approx(profile.dwell_duration, 2.6) and int(panel.call("get_view")) == 0,
		"backing out of a picker changes nothing")

	# A two-value setting flips with one hold.
	var seated_before := profile.seated_mode
	_activate(panel, &"acc_seated")
	profile = _call(_access, "get_profile", [])
	_expect(profile.seated_mode != seated_before, "the position tile flips seated mode")

	_activate(panel, &"acc_smoothing")
	var smoothing_before := profile.input_smoothing
	_activate(panel, &"acc_smoothing_choice_2")
	profile = _call(_access, "get_profile", [])
	_expect(
		not is_equal_approx(profile.input_smoothing, smoothing_before) and is_equal_approx(profile.input_smoothing, 0.5),
		"the steadying picker changes smoothing (%.2f to %.2f)" % [
			smoothing_before, profile.input_smoothing
		]
	)

	_activate(panel, &"acc_more")
	var actions: Array = panel.call("get_visible_target_ids")
	_expect(
		actions.has(&"acc_lang") and not actions.has(&"acc_timers") and actions.has(&"acc_motion")
		and actions.has(&"acc_sound") and actions.has(&"acc_reset") and actions.has(&"acc_difficulty")
		and actions.has(&"acc_back") and actions.has(&"acc_done"),
		"the second page offers difficulty, sound, screen and language, a way back and a way out"
	)
	_expect(actions == [&"acc_lang", &"acc_difficulty", &"acc_sound", &"acc_slice_hand", &"acc_dyslexic_font",
		&"acc_motion", &"acc_reset", &"acc_back", &"acc_look", &"acc_done"], "the second page keeps its order with the game's tiles added (%s)" % [actions])
	var look_link := panel.find_child("Tile_acc_look", true, false)
	var nav_kind: int = (load("res://addons/utfpr_kinect/ui/dwell_tile.gd") as GDScript).get_script_constant_map()["Kind"]["NAV"]
	_expect(look_link != null and int(look_link.get("kind")) == nav_kind
		and look_link.get_node_or_null(^"Column/Caption") != null,
		"the tile that opens the look page is drawn as a way to the next page")
	var dots := panel.get_node_or_null(^"Layout/Header/PageCue/Dots")
	_expect(dots != null and int(dots.get("count")) == 3 and int(dots.get("current")) == 1,
		"the page dots show the second of three pages")

	var reduced_before := profile.reduced_motion
	_activate(panel, &"acc_motion")
	profile = _call(_access, "get_profile", [])
	_expect(profile.reduced_motion != reduced_before, "the calmer-screen tile toggles reduced motion")

	var save := root.get_node(^"SaveManager")
	var audio := root.get_node(^"AudioManager")
	var settings: GameSettings = _call(save, "get_settings", [])
	_activate(panel, &"acc_difficulty")
	var difficulty_choices: Array = panel.call("get_visible_target_ids")
	_expect(difficulty_choices.has(&"acc_difficulty_choice_2") and not difficulty_choices.has(&"acc_difficulty_choice_3"),
		"the difficulty picker lists easy, normal and hard (%s)" % [difficulty_choices])
	var normal := panel.find_child("Tile_acc_difficulty_choice_1", true, false)
	_expect(normal != null and bool(normal.get("selected")), "normal is the current difficulty")
	_activate(panel, &"acc_difficulty_choice_2")
	_expect_int(settings.difficulty, GameSettings.DIFFICULTY_HARD, "picking hard sets the difficulty")
	_activate(panel, &"acc_sound")
	var narration_before := settings.voice_instructions
	_activate(panel, &"acc_sound_choice_4")
	_expect(settings.voice_instructions != narration_before, "the sound picker toggles narration")
	_expect(bool(audio.call("is_narration_enabled")) == settings.voice_instructions,
		"and the audio layer follows it")
	_activate(panel, &"acc_sound_choice_4")
	settings.volume = 100
	_activate(panel, &"acc_sound_choice_1")
	_expect_int(settings.volume, 100, "volume stops at 100")
	_activate(panel, &"acc_sound_choice_0")
	_expect_int(settings.volume, 90, "the minus button lowers the volume by 10")
	_expect(panel.find_child("Tile_acc_sound_choice_0", true, false) != null, "and the picker stays open")
	_expect_int(int((panel.get("_grid") as Control).get("columns")), 4, "the sound picker has four columns")
	settings.music_volume = 40
	_activate(panel, &"acc_sound_choice_3")
	_expect_int(settings.music_volume, 50, "the music plus button raises the music by 10")
	_activate(panel, &"acc_sound_choice_2")
	_expect_int(settings.music_volume, 40, "and the minus button lowers it")
	settings.voice_speed = 0
	_activate(panel, &"acc_sound_choice_6")
	_expect_int(settings.voice_speed, 5, "the faster button speeds the voice up by 5")
	for i in 10:
		_activate(panel, &"acc_sound_choice_6")
	_expect_int(settings.voice_speed, 30, "the voice speed stops at +30")
	for i in 20:
		_activate(panel, &"acc_sound_choice_5")
	_expect_int(settings.voice_speed, -30, "and at -30")
	var speed_caption := panel.find_child("VoiceSpeed", true, false) as Label
	_expect(speed_caption != null and speed_caption.text.ends_with("-30%"), "the sound picker shows the voice speed")
	settings.voice_speed = 0
	_expect_int(int(audio.call("process_rate", 0.9)), -1, "normal speed keeps the Windows voice at its old rate")
	_expect(int(audio.call("process_rate", 0.9 * 0.7)) < -1 and int(audio.call("process_rate", 0.9 * 1.3)) > -1,
		"and the slowest and fastest settings move it")
	_expect_int(settings.volume, 90, "without touching the main volume")
	var music_bar := panel.find_child("MusicBar", true, false) as Control
	_expect(music_bar != null, "the sound picker has a music slider")
	if music_bar != null:
		music_bar.size = Vector2(320.0, 72.0)
		music_bar.call("set_from_x", 0.0)
		_expect_int(settings.music_volume, 0, "the music slider's left end is silent")
		_expect(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Music")), "and mutes only the music")
		_expect(not AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Game")), "not the game")
		music_bar.call("set_from_x", 320.0)
		_expect_int(settings.music_volume, 100, "its right end is full")
		settings.music_volume = 40
	var voice_bar := panel.find_child("VoiceBar", true, false) as Control
	_expect(voice_bar != null, "the sound picker has a voice slider")
	if voice_bar != null:
		voice_bar.size = Vector2(320.0, 72.0)
		voice_bar.call("set_from_x", 160.0)
		_expect_int(settings.voice_volume, 50, "the voice slider's middle is half")
		_expect_int(settings.music_volume, 40, "without touching the music")
		var narration := root.get_node(^"AudioManager/Narration") as AudioStreamPlayer
		var voice_bus := AudioServer.get_bus_index(&"Voice")
		_expect(narration.bus == &"Voice" and is_equal_approx(AudioServer.get_bus_volume_db(voice_bus), linear_to_db(0.25)),
			"and recorded narration follows it")
		voice_bar.call("set_from_x", 320.0)
		_expect_int(settings.voice_volume, 100, "its right end is full")
	var bar := panel.find_child("VolumeBar", true, false) as Control
	_expect(bar != null, "the sound picker has a slider")
	if bar != null:
		bar.size = Vector2(320.0, 84.0)
		bar.call("set_from_x", 0.0)
		_expect_int(settings.volume, 0, "the slider's left end is silence")
		_expect(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Game")), "and mutes the game")
		_expect(not AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Voice")), "but not the voice")
		_expect(AudioServer.get_bus_send(AudioServer.get_bus_index(&"Voice")) == &"Master", "which skips the main volume")
		bar.call("set_from_x", 160.0)
		_expect_int(settings.volume, 50, "the slider's middle is half")
		bar.call("set_from_x", 320.0)
		_expect_int(settings.volume, 100, "its right end is full")
		_expect(not AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Game")), "and unmutes the game")
	_activate(panel, &"acc_picker_back")

	# The third page holds the settings that only reach some of the games.
	_activate(panel, &"acc_look")
	var look: Array = panel.call("get_visible_target_ids")
	_expect_int(int(panel.call("get_page")), 2, "the options by game tile opens the third page")
	_expect(
		look.has(&"acc_trail") and look.has(&"acc_background") and look.has(&"acc_back") and look.has(&"acc_done"),
		"the options page offers the trail, the background, a way back and a way out"
	)
	_expect(look == [&"acc_trail", &"acc_models", &"acc_extra_graphics", &"acc_background", &"acc_sort_hard_items",
		&"acc_traffic_one_signal", &"acc_back", &"acc_done"],
		"the options page groups each game's settings (%s)" % [look])
	var trail_detail := panel.find_child("Tile_acc_trail", true, false).get_node_or_null(^"Column/Detail") as Label
	_expect(trail_detail != null and trail_detail.visible and not trail_detail.text.is_empty(),
		"a setting that reaches one game says which")
	var hard_items_before: bool = settings.sort_it_remove_hard_items
	_activate(panel, &"acc_sort_hard_items")
	_expect(settings.sort_it_remove_hard_items != hard_items_before, "the remove hard items tile toggles the setting")
	_activate(panel, &"acc_sort_hard_items")
	var one_signal_before: bool = settings.traffic_one_signal
	_activate(panel, &"acc_traffic_one_signal")
	_expect(settings.traffic_one_signal != one_signal_before, "the one big signal tile toggles the setting")
	_activate(panel, &"acc_traffic_one_signal")
	_activate(panel, &"acc_trail")
	_expect(panel.call("get_visible_target_ids").has(&"acc_trail_choice_3"), "the trail picker lists four colours")
	_activate(panel, &"acc_trail_choice_3")
	_expect_int(settings.trail_style, 3, "picking purple sets the trail style")
	_activate(panel, &"acc_background")
	_activate(panel, &"acc_background_choice_2")
	_expect_int(settings.background_style, 2, "picking light green sets the background")
	_activate(panel, &"acc_models")
	var model_choices: Array = panel.call("get_visible_target_ids")
	_expect(model_choices.has(&"acc_models_choice_1") and not model_choices.has(&"acc_models_choice_2"),
		"the model picker lists the classic and stylized sets (%s)" % [model_choices])
	var sample := panel.find_child("Tile_acc_models_choice_1", true, false)
	_expect(sample != null and sample.find_child("Visual", true, false) is SubViewportContainer,
		"each model choice shows a 3D sample")
	_activate(panel, &"acc_models_choice_1")
	_expect_int(settings.model_style, 1, "picking stylized sets the model style")
	_activate(panel, &"acc_extra_graphics")
	_expect(settings.extra_graphics, "the extra graphics tile turns them on")
	_activate(panel, &"acc_back")
	_expect_int(int(panel.call("get_page")), 1, "back from the options page returns to the second page")

	var project_theme := ThemeDB.get_project_theme()
	var display_before := project_theme.get_font(&"font", &"ScreenTitleLabel")
	var fallback_before := ThemeDB.fallback_font
	var title_size_before := project_theme.get_font_size(&"font_size", &"ScreenTitleLabel")
	var font_tile := panel.find_child("Tile_acc_dyslexic_font", true, false)
	var font_title := font_tile.get_node_or_null(^"Column/Title") as Label if font_tile != null else null
	_expect(font_title != null and font_title.get_theme_font(&"font") == GameFonts.DYSLEXIC,
		"the font tile's title is in OpenDyslexic before the font is on")
	_activate(panel, &"acc_dyslexic_font")
	_expect(settings.dyslexic_font and GameFonts.is_active(), "the font tile turns the dyslexia font on")
	_expect(ThemeDB.fallback_font == GameFonts.DYSLEXIC, "the fallback font the minigames draw with is swapped")
	_expect(project_theme.get_font(&"font", &"ScreenTitleLabel") == GameFonts.DYSLEXIC
		and project_theme.default_font == GameFonts.DYSLEXIC, "the theme's display and body fonts are swapped")
	_expect(project_theme.get_font_size(&"font_size", &"ScreenTitleLabel") < title_size_before,
		"swapped text is set smaller so it stays inside its tile")
	var title_label := panel.get_node_or_null(^"Layout/Header/Titles/Title") as Label
	_expect(title_label != null and title_label.get_theme_font(&"font") == GameFonts.DYSLEXIC,
		"a label already on screen picks the new font up")
	_activate(panel, &"acc_dyslexic_font")
	_expect(not settings.dyslexic_font and not GameFonts.is_active(), "a second hold turns it off")
	_expect(project_theme.get_font(&"font", &"ScreenTitleLabel") == display_before
		and ThemeDB.fallback_font == fallback_before
		and project_theme.get_font_size(&"font_size", &"ScreenTitleLabel") == title_size_before,
		"turning it off puts every font and size back")
	_activate(panel, &"acc_dyslexic_font")
	profile = _call(_access, "get_profile", [])

	# Every change is written to disk as it is made, so a player who walks away
	# does not lose the settings they just worked to reach.
	_expect(bool(_call(_access, "has_saved_profile", [])), "the panel saved the profile")
	_expect(FileAccess.file_exists(SETTINGS_PATH), "and the game settings")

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
		is_equal_approx(profile.dwell_duration, UTFKctAccessibilityProfile.new().dwell_duration),
		"reset puts the hold time back to standard"
	)
	_expect(
		is_equal_approx(profile.left_limit, -0.11) and is_equal_approx(profile.right_limit, 0.11),
		"reset keeps the calibrated reach"
	)
	_expect(settings.difficulty == GameSettings.DIFFICULTY_NORMAL and settings.model_style == 0
		and not settings.extra_graphics, "reset puts difficulty, models and extra graphics back to their defaults")
	_expect(settings.dyslexic_font and GameFonts.is_active(),
		"reset keeps the dyslexia font, like the language, so the player can still read the screen")
	settings.dyslexic_font = false
	_call(save, "save_settings", [])

	host.queue_free()

	# The module panel alone: two pages, no game tiles, and no game setting
	# anywhere on it.
	var bare := _instantiate("res://addons/utfpr_kinect/ui/accessibility_ui.tscn")
	if bare == null:
		return
	_expect_int(int(bare.call("get_page_count")), 2, "the module panel alone has two pages")
	bare.call("_show_page", 1)
	var bare_actions: Array = bare.call("get_visible_target_ids")
	_expect(bare_actions == [&"acc_motion", &"acc_reset", &"acc_back", &"acc_done"],
		"its second page holds only module tiles (%s)" % [bare_actions])
	var cue := bare.get_node_or_null(^"Layout/Header/PageCue/Page") as Label
	_expect(cue != null and cue.text.contains("2"), "its page cue counts two pages (%s)" % (cue.text if cue else ""))
	bare.queue_free()


## Every press applies and saves at once, stops at the limits, and leaves the picker open for the next press.
func _test_hand_size_picker() -> void:
	_begin("the hand size picker steps, clamps, saves and stays open")
	var host := _instantiate("res://scenes/settings.tscn")
	if host == null:
		return
	var panel := host.get_node(^"Panel")
	var settings: GameSettings = _call(root.get_node(^"SaveManager"), "get_settings", [])
	_activate(panel, &"acc_more")
	var actions: Array = panel.call("get_visible_target_ids")
	_expect(actions.has(&"acc_slice_hand"), "the whole-game page has the hand size tile")
	var hand_tile := panel.find_child("Tile_acc_slice_hand", true, false)
	var hand_detail := hand_tile.get_node_or_null(^"Column/Detail") as Label if hand_tile != null else null
	_expect(hand_detail == null or not hand_detail.visible or hand_detail.text.is_empty(),
		"and it no longer says it reaches one game")

	settings.slice_hand_size = 140
	_activate(panel, &"acc_slice_hand")
	var picker_view: int = panel.call("get_view")
	var value := panel.find_child("Value", true, false) as Label
	_expect(value != null and value.text == "%d px" % roundi(GlobalSettings.hand_pixels_for(140)), "the picker shows the current size (%s)" % (value.text if value else ""))
	_activate(panel, &"acc_slice_hand_choice_3")
	_expect_int(settings.slice_hand_size, 150, "+20 from 140 clamps at 150")
	_activate(panel, &"acc_slice_hand_choice_3")
	_expect_int(settings.slice_hand_size, 150, "+20 at the top stays at 150")
	_expect_int(int(panel.call("get_view")), picker_view, "the picker stays open")
	_expect(value.text == "%d px" % roundi(GlobalSettings.hand_pixels_for(150)), "the shown size follows the press (%s)" % value.text)
	_expect_int(int(_saved_hand_size()), 150, "the press is on disk already")
	var hand_scale := float(ProjectSettings.get_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_HAND_SCALE))
	_expect(is_equal_approx(hand_scale, GlobalSettings.HAND_SIZE * 3.0),
		"the top size makes the module hand cursor three times its default (%s)" % hand_scale)
	_expect(is_equal_approx(GlobalSettings.hand_marker_side() * GlobalSettings.MARKER_ART_SHARE,
		GlobalSettings.MODULE_HAND_ART * hand_scale), "and the games' own hand markers draw the same hand")
	_expect(is_equal_approx(GlobalSettings.hand_pixels_for(150), GlobalSettings.MODULE_HAND_ART * hand_scale * GlobalSettings.HAND_ART_FILL),
		"the shown size is that hand's height")
	_activate(panel, &"acc_slice_hand_choice_2")
	_expect_int(settings.slice_hand_size, 150, "+5 at the top stays at 150")
	_activate(panel, &"acc_slice_hand_choice_1")
	_expect_int(settings.slice_hand_size, 145, "-5 steps down")

	settings.slice_hand_size = 60
	_activate(panel, &"acc_slice_hand_choice_0")
	_expect_int(settings.slice_hand_size, 50, "-20 from 60 clamps at 50")
	_activate(panel, &"acc_slice_hand_choice_0")
	_expect_int(settings.slice_hand_size, 50, "-20 at the bottom stays at 50")
	_expect_int(int(panel.call("get_view")), picker_view, "the picker is still open")
	_expect_int(int(_saved_hand_size()), 50, "the bottom value is on disk")
	_activate(panel, &"acc_slice_hand_choice_2")
	_expect_int(settings.slice_hand_size, 55, "+5 steps up")

	_activate(panel, &"acc_picker_back")
	var tile_value := panel.find_child("Tile_acc_slice_hand", true, false).find_child("Value", true, false) as Label
	_expect(tile_value.text == "%d px" % roundi(GlobalSettings.hand_pixels_for(55)), "back on the page the tile shows the new size (%s)" % tile_value.text)

	_activate(panel, &"acc_reset")
	_expect_int(settings.slice_hand_size, GameSettings.new().slice_hand_size, "reset puts the hand size back")
	_expect(is_equal_approx(float(ProjectSettings.get_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_HAND_SCALE)),
		GlobalSettings.HAND_SIZE), "and the cursor back to its default size")
	host.queue_free()


func _saved_hand_size() -> int:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	return int(config.get_value("game", "slice_hand_size", -1))


## Both hands always drive their own cursor. An old save that names a preferred hand still loads and changes nothing.
func _test_there_is_no_hand_setting() -> void:
	_begin("there is no hand setting, and old saves with one still load")

	var panel := _instantiate("res://addons/utfpr_kinect/ui/accessibility_ui.tscn")
	if panel == null:
		return
	var ids: Array = panel.call("get_visible_target_ids")
	_expect(not ids.has(&"acc_hand"), "the settings page has no hand tile")
	panel.queue_free()

	# The next save drops the retired keys.
	var old := ConfigFile.new()
	old.set_value("profile", "left_limit", -0.3)
	old.set_value("profile", "preferred_hand", UTFKctGenericJoint.Id.HAND_LEFT)
	old.set_value("profile", "auto_hand", false)
	old.save("user://profile.cfg")
	var loaded: UTFKctAccessibilityProfile = _call(_access, "load_profile", [])
	_expect(loaded != null and is_equal_approx(loaded.left_limit, -0.3),
		"an old save with hand fields still loads")
	_call(_access, "save_profile", [loaded])
	var resaved := ConfigFile.new()
	resaved.load("user://profile.cfg")
	_expect(not resaved.has_section_key("profile", "preferred_hand")
			and not resaved.has_section_key("profile", "auto_hand"),
		"saving again drops the retired hand keys")
	var im := root.get_node(^"UTFKctInputManager")
	_expect(im.get_hand_ids() == [&"left", &"right"], "both hands are always available")
	_call(_access, "save_profile", [UTFKctAccessibilityProfile.new()])
	_call(_access, "set_profile", [UTFKctAccessibilityProfile.new()])


## Two hands on one tile: the tile claims one of them and the other only lights
## the focus ring. Holding both hands there for several dwell durations fires
## the tile exactly once, and if the charging hand leaves, the other takes over.
func _test_two_hands_on_one_tile_fire_once() -> void:
	_begin("two hands on one tile fire it once")

	var im := root.get_node(^"UTFKctInputManager")
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var saved_tracked: bool = im.get("_tracked")
	im.set("_active", null)
	im.set("_state", _two_hand_body())
	im.set("_tracked", true)
	im.call("_update_hands", 0.033)
	_expect(im.is_hand_pointing(&"left") and im.is_hand_pointing(&"right"), "both hands point")

	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"test_both_tile")
	root.add_child(tile)
	var fired := [0]
	tile.connect(&"activated", func() -> void: fired[0] += 1)
	var completions: Array = []
	var on_complete := func(hand: StringName, id: StringName) -> void:
		if id == &"test_both_tile":
			completions.append(hand)
	im.hand_dwell_completed.connect(on_complete)

	var both := {&"left": true, &"right": true}
	tile.call("_step_hands", {&"left": false, &"right": false}, delay)
	tile.call("_step_hands", both, 0.01)
	var holder: StringName = im.get_target_hand(&"test_both_tile")
	var other: StringName = &"left" if holder == &"right" else &"right"
	_expect(not String(holder).is_empty(), "one hand holds the tile")
	_expect(im.get_hand_owner(other) == &"", "the other hand holds nothing")
	_expect(not im.set_hand_owner(other, &"test_both_tile"), "a second hand cannot claim a held tile")
	var duration: float = _access.get_dwell_duration()
	var t := 0.0
	while t < duration * 3.0:
		tile.call("_step_hands", both, 0.05)
		im.call("_feed_gestures", 0.05)
		t += 0.05
	im.hand_dwell_completed.disconnect(on_complete)
	_expect_int(fired[0], 1, "held with both hands for three dwell times, the tile fires once")
	_expect_int(completions.size(), 1, "only one hand completed a hold")

	# Re-arm, then the charging hand leaves: the other hand takes the tile.
	tile.call("_step_hands", {&"left": false, &"right": false}, 0.05)
	tile.call("_step_hands", both, 0.05)
	holder = im.get_target_hand(&"test_both_tile")
	other = &"left" if holder == &"right" else &"right"
	var inside := {holder: false, other: true}
	tile.call("_step_hands", inside, 0.05)
	_expect(im.get_target_hand(&"test_both_tile") == other, "when the charging hand leaves, the other takes over")
	_expect(im.get_hand_owner(holder) == &"", "the hand that left holds nothing")

	tile.queue_free()
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")
	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.set("_tracked", saved_tracked)
	im.call("_reset_hands")


## The right hand is INFERRED two frames out of three and the left is TRACKED and still.
## Through the real per-frame path, the left hand must claim and fire the tile; the frozen hand must not starve it.
func _test_frozen_hand_cannot_lock_out_the_other() -> void:
	_begin("a flickering hand cannot lock a still hand out of a tile")

	var im := root.get_node(^"UTFKctInputManager")
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var saved_tracked: bool = im.get("_tracked")
	var state := _two_hand_body()
	im.set("_active", null)
	im.set("_state", state)
	im.set("_tracked", true)
	im.call("_reset_hands")
	im.call("_update_hands", 0.02)

	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"test_frozen_tile")
	root.add_child(tile)
	tile.position = Vector2.ZERO
	tile.size = root.get_visible_rect().size
	# Armed: no hand over it for ARM_DELAY.
	tile.call("_step_hands", {&"left": false, &"right": false}, delay)
	var fired := [0]
	tile.connect(&"activated", func() -> void: fired[0] += 1)
	var completions: Array = []
	var on_complete := func(hand: StringName, id: StringName) -> void:
		if id == &"test_frozen_tile":
			completions.append(hand)
	im.hand_dwell_completed.connect(on_complete)

	var right := state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	var first_holder: StringName = &""
	var duration: float = _access.get_dwell_duration()
	var t := 0.0
	var frame := 0
	while t < duration * 2.0 and fired[0] == 0:
		frame += 1
		if frame % 3 == 0:
			right.tracking = UTFKctGenericJoint.Tracking.TRACKED
		else:
			right.tracking = UTFKctGenericJoint.Tracking.INFERRED
		im.call("_update_hands", 0.02)
		im.call("_update_primary", 0.02)
		tile.call("_process", 0.02)
		im.call("_feed_gestures", 0.02)
		if String(first_holder).is_empty():
			first_holder = im.get_target_hand(&"test_frozen_tile")
		t += 0.02
	im.hand_dwell_completed.disconnect(on_complete)
	_expect(im.get("_primary") == &"right", "the flickering hand is still the primary")
	_expect(first_holder == &"left", "the TRACKED hand claims the tile (got %s)" % first_holder)
	_expect_int(fired[0], 1, "the tile fires")
	_expect(completions == [&"left"], "the hold that fired it was the left hand's")

	tile.queue_free()
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")
	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.set("_tracked", saved_tracked)
	im.call("_reset_hands")


func _release_hands(im: Node) -> void:
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")


func _two_hand_body() -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + Vector3(-0.1, 0.0, -0.3), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + Vector3(0.1, 0.0, -0.3), tracked))
	return state


## A screen that appears under a resting hand must not fire the tile beneath
## it. A tile arms only once the cursor has been outside it and ARM_DELAY has
## passed.
func _test_fresh_tiles_wait_for_the_hand_to_arrive() -> void:
	_begin("a new tile ignores a hand that was already resting on it")

	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"test_fresh_tile")
	root.add_child(tile)
	var fired := [0]
	tile.connect(&"activated", func() -> void: fired[0] += 1)

	tile.call("_step", true, delay * 3.0)
	_expect(not bool(tile.call("is_armed")), "inside from birth, the tile stays disarmed however long the hand rests")
	tile.call("_on_dwell_completed", &"test_fresh_tile")
	_expect_int(fired[0], 0, "a completed hold on a disarmed tile does nothing")
	tile.call("_step", false, 0.01)
	tile.call("_step", true, 0.01)
	_expect(bool(tile.call("is_armed")), "after the hand leaves and comes back, the tile is armed")
	tile.queue_free()

	var young: Control = _dwell_tile.new()
	young.set("target_id", &"test_young_tile")
	root.add_child(young)
	young.call("_step", false, delay * 0.4)
	young.call("_step", true, delay * 0.2)
	_expect(not bool(young.call("is_armed")), "a hand sweeping in before ARM_DELAY does not arm the tile")
	young.call("_step", false, delay)
	young.call("_step", true, 0.01)
	_expect(bool(young.call("is_armed")), "the same sweep after ARM_DELAY does")
	young.queue_free()


## One hold, one activation. A hand that stays on a tile after it fires does
## not fire it again until it leaves.
func _test_one_hold_fires_once() -> void:
	_begin("one hold activates a tile once")

	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"test_once_tile")
	root.add_child(tile)
	var fired := [0]
	tile.connect(&"activated", func() -> void: fired[0] += 1)
	tile.call("_step", false, delay)
	tile.call("_step", true, 0.01)
	tile.call("_on_dwell_completed", &"test_once_tile")
	_expect_int(fired[0], 1, "the first completed hold fires")
	tile.call("_step", true, 1.0)
	tile.call("_on_dwell_completed", &"test_once_tile")
	_expect_int(fired[0], 1, "holding on does not fire again")
	tile.call("_step", false, 0.01)
	tile.call("_step", true, 0.01)
	tile.call("_on_dwell_completed", &"test_once_tile")
	_expect_int(fired[0], 2, "leaving and coming back fires again")
	tile.call("_on_dwell_completed", &"some_other_target")
	_expect_int(fired[0], 2, "another target's hold does not fire this tile")
	tile.queue_free()


## Neighbouring tiles overlap inside their edge forgiveness. A hand in that
## strip is "inside" both, and the tile that already owns the cursor keeps it,
## so the two never trade the claim frame by frame and restart the hold.
func _test_overlap_strip_has_one_owner() -> void:
	_begin("a hand in the overlap strip between two tiles has one owner")

	var im := root.get_node(^"UTFKctInputManager")
	# Earlier tests leave tiles queued for deletion that may still own a hand.
	_release_hands(im)
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var first: Control = _dwell_tile.new()
	first.set("target_id", &"test_strip_a")
	root.add_child(first)
	var second: Control = _dwell_tile.new()
	second.set("target_id", &"test_strip_b")
	root.add_child(second)
	first.call("_step", false, delay)
	second.call("_step", false, delay)
	first.call("_step", true, 0.01)
	_expect(im.get_hand_owner(&"right") == &"test_strip_a", "the first tile the hand reaches claims it")
	var changes := [0]
	var last := [im.get_hand_owner(&"right")]
	for i in 30:
		second.call("_step", true, 0.016)
		first.call("_step", true, 0.016)
		if im.get_hand_owner(&"right") != last[0]:
			changes[0] += 1
			last[0] = im.get_hand_owner(&"right")
	_expect_int(changes[0], 0, "30 frames in the strip never hand the claim across")
	_expect(im.get_hand_owner(&"right") == &"test_strip_a", "the tile that had the hand keeps it")
	first.call("_step", false, 0.016)
	second.call("_step", true, 0.016)
	_expect(im.get_hand_owner(&"right") == &"test_strip_b", "once the hand leaves the first tile, the neighbour takes over")
	second.call("_step", false, 0.016)
	_expect(im.get_hand_owner(&"right") == &"", "leaving both tiles releases the hand")
	first.queue_free()
	second.queue_free()


## A hold in progress when the player walks out of view clears the tile's
## charge bar instead of leaving it frozen part-full.
func _test_tile_charge_clears_when_the_player_leaves() -> void:
	_begin("a tile's charge clears when the player is lost")

	var im := root.get_node(^"UTFKctInputManager")
	# Earlier tests leave tiles queued for deletion that may still own a hand.
	_release_hands(im)
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var saved_tracked: bool = im.get("_tracked")
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT,
		UTFKctJointData.create(Vector3(0.2, 0.4, 1.8), UTFKctGenericJoint.Tracking.TRACKED))
	im.set("_active", null)
	im.set("_state", state)
	im.set("_tracked", true)

	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"test_charge_tile")
	root.add_child(tile)
	tile.call("_step", false, delay)
	tile.call("_step", true, 0.01)
	# The first feed starts the hold, the second one charges it.
	var dwell = im.get("_holds").get_pointer(&"right").dwell
	dwell.feed(true, Vector2(0.5, 0.5), 0.1)
	dwell.feed(true, Vector2(0.5, 0.5), 0.3)
	_expect(float(tile.get("_charge")) > 0.0, "the tile shows the hold charging")
	state.player_tracked = false
	im.call("_update_tracking")
	_expect(is_zero_approx(float(tile.get("_charge"))), "losing the player clears the charge")

	tile.queue_free()
	_release_hands(im)
	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.set("_tracked", saved_tracked)


## The boot scene has no choices of its own. It picks calibration on a first
## run and the hub after that, and the scenes exist.
func _test_boot_scene_routes_into_the_game() -> void:
	_begin("the boot scene routes into calibration or the hub")

	var source := FileAccess.get_file_as_string("res://ui/boot.gd")
	_expect(source.contains("open_hub") and source.contains("open_calibration"),
		"boot.gd opens the hub or calibration")
	_expect(ResourceLoader.exists("res://scenes/hub.tscn"), "the hub scene exists")
	_expect(ResourceLoader.exists("res://scenes/minigames/energy_slice.tscn"), "the Energy Slice scene exists")
	_expect(ResourceLoader.exists("res://addons/utfpr_kinect/ui/calibration.tscn"), "the calibration scene exists")
	_expect(
		str(ProjectSettings.get_setting("application/run/main_scene")) == "res://scenes/main.tscn",
		"the project boots through scenes/main.tscn"
	)
	var calibration := FileAccess.get_file_as_string("res://addons/utfpr_kinect/ui/calibration_ui.gd")
	_expect(calibration.contains("finished.emit(") and not calibration.contains("SceneManager"),
		"calibration reports finishing or skipping and leaves the scene change to the host")
	var scenes := root.get_node_or_null(^"SceneManager")
	var screen := (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
	# Untyped on purpose: naming the module's class here would compile it before
	# the autoloads it reads exist.
	if scenes != null and screen.has_signal(&"finished"):
		scenes.call("connect_screen", screen)
		scenes.call("connect_screen", screen)
		_expect(screen.get_signal_connection_list(&"finished").size() == 1,
			"SceneManager routes calibration's finished signal once, to the hub")
	else:
		_expect(false, "the calibration scene has a finished signal and SceneManager is loaded")
	screen.free()


func _test_settings_scene_comes_back_to_the_game() -> void:
	_begin("the settings scene is reachable and closed goes back where the player came from")

	var settings := _instantiate("res://scenes/settings.tscn")
	if settings == null:
		return
	var panel := settings.get_node_or_null(^"Panel")
	_expect(panel != null, "the settings scene hosts the accessibility panel")
	var page_cue := panel.get_node_or_null(^"Layout/Header/PageCue/Page") as Label if panel != null else null
	_expect(page_cue != null and page_cue.text.contains("1"), "the first settings page has a page cue")
	settings.queue_free()

	var host := FileAccess.get_file_as_string("res://ui/settings_host.gd")
	_expect(host.contains("SceneManager.open_return_target()"), "closing settings returns to the hub or the last minigame")
	_expect(host.contains("calibration_requested.connect(SceneManager.open_calibration)"),
		"the calibrate tile reaches calibration through the settings host")

	# A host can hide the recalibrate tile when recalibrating would be unsafe.
	var locked_panel := (load("res://addons/utfpr_kinect/ui/accessibility_ui.tscn") as PackedScene).instantiate()
	locked_panel.set("allow_calibration", false)
	root.add_child(locked_panel)
	var visible_ids: Array = locked_panel.call("get_visible_target_ids")
	_expect(not visible_ids.has(&"acc_calibrate"), "allow_calibration = false hides the recalibrate tile")
	locked_panel.queue_free()


## The layer rule from docs/CONTRACTS.md, checked rather than trusted: nothing in
## ui/ may mention a transport, a payload format, a device or a joint.
func _test_ui_layer_never_mentions_the_device() -> void:
	_begin("nothing in ui/ knows what produced its numbers")

	var checked := 0
	for folder in UI_FOLDERS:
		var directory := DirAccess.open("res://" + folder)
		if directory == null:
			_expect(false, "%s/ can be read" % folder)
			return

		for file_name in directory.get_files():
			if not file_name.ends_with(".gd"):
				continue
			# Deliberate exception: the debug overlay shows the whole input chain and is never on screen during play.
			if file_name == "debug_overlay.gd":
				continue
			checked += 1
			# The module's own folder name is not a device reference.
			var source := FileAccess.get_file_as_string("res://%s/%s" % [folder, file_name]) 					.replace("addons/utfpr_kinect/", "")
			var offenders := PackedStringArray()
			for word in FORBIDDEN_IN_UI_SOURCE:
				if source.find(word) >= 0:
					offenders.append(word)
			_expect(
				offenders.is_empty(),
				"%s/%s mentions nothing below its layer%s" % [
					folder, file_name,
					"" if offenders.is_empty() else ": " + ", ".join(offenders),
				]
			)
	_expect(checked >= 5, "%d scripts in ui/ were checked" % checked)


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
	var tile := panel.find_child("Tile_%s" % String(target_id), true, false)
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


## The module profile and the game settings both get written by the panel.
func _backup_profile() -> void:
	for path in [PROFILE_PATH, SETTINGS_PATH]:
		if not FileAccess.file_exists(path):
			continue
		var data := FileAccess.get_file_as_bytes(path)
		var backup := FileAccess.open(path + BACKUP_SUFFIX, FileAccess.WRITE)
		if backup != null:
			backup.store_buffer(data)
			backup.close()


func _restore_profile() -> void:
	for path in [PROFILE_PATH, SETTINGS_PATH]:
		var backup_path: String = path + BACKUP_SUFFIX
		if FileAccess.file_exists(backup_path):
			var data := FileAccess.get_file_as_bytes(backup_path)
			var restored := FileAccess.open(path, FileAccess.WRITE)
			if restored != null:
				restored.store_buffer(data)
				restored.close()
			DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	root.get_node(^"SaveManager").call("reload_settings")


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
