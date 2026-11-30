## Headless checks for Salvar e Descartar: its screens, routes, score and clean exit.
##
##     godot --headless --path . -s tests/test_salvar_e_descartar.gd
##
## Exits 0 when everything passes, 1 otherwise.
## Nothing that names an autoload is referenced at compile time: the autoloads exist only from the first process frame.
extends SceneTree

const GAME_ID := &"salvar_e_descartar"
const GAME_SCENE := "res://scenes/minigames/salvar_e_descartar.tscn"
const HUB_SCENE := "res://scenes/hub.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const ITEMS_PER_PHASE := 6


class ErrorLog extends Logger:
	var script_errors: Array[String] = []
	var engine_errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, _code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtrace: Array[ScriptBacktrace]) -> void:
		var entry := "%s:%d %s" % [file, line, rationale]
		if error_type == Logger.ERROR_TYPE_SCRIPT:
			script_errors.append(entry)
		elif error_type == Logger.ERROR_TYPE_ERROR or error_type == Logger.ERROR_TYPE_SHADER:
			engine_errors.append(entry)


var _sm: Node
var _im: Node
var _gm: Node
var _lm: Node
var _audio: Node
var _errors := ErrorLog.new()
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
	OS.add_logger(_errors)
	_sm = root.get_node(^"SceneManager")
	_im = root.get_node(^"UTFKctInputManager")
	_gm = root.get_node(^"GameManager")
	_lm = root.get_node(^"LocalizationManager")
	_audio = root.get_node(^"AudioManager")
	_lm.call("set_locale", "en")
	print("")
	print("=== Salvar e Descartar tests ===")
	print("")

	await _test_start_screen()
	await _test_play_starts_a_round()
	await _test_pause_by_escape_and_button()
	await _test_routes_from_start_screen()
	await _test_routes_from_pause_screen()
	await _test_phase_intro_back_clears_the_round()
	await _test_result_screen_buttons()
	await _test_finished_round_scores()
	await _test_round_left_is_not_counted()
	await _test_real_hand_grabs_and_places()
	await _test_hand_hold_presses_buttons()
	await _test_mouse_click_presses_buttons()
	await _test_leaving_and_reopening()
	await _test_every_button_fits()
	await _test_words_follow_the_locale()
	await _test_highlights_match_each_locale()
	await _test_theme_font_applies()
	await _test_hand_markers_follow_the_cursor_size()
	_test_orb_uniforms_exist()
	_test_text_keys_exist()

	_begin("no script ran into an error")
	_expect(_errors.script_errors.is_empty(), "no script errors (%s)" % [_errors.script_errors])
	_expect(_errors.engine_errors.is_empty(), "no engine errors (%s)" % [_errors.engine_errors])

	unload_current_scene()
	OS.remove_logger(_errors)
	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


## The game draws its own hand markers. They must grow with the module cursor's hand size setting.
func _test_hand_markers_follow_the_cursor_size() -> void:
	_begin("the game's hand markers follow the cursor size setting")
	var setting := UTFKctSettings.PREFIX + UTFKctSettings.UI_HAND_SCALE
	var before: Variant = ProjectSettings.get_setting(setting)
	ProjectSettings.set_setting(setting, 0.76)
	var game := await _open_game()
	var orb := game.get("_overlay_orb") as Control
	var normal := orb.size.x if orb != null else 0.0
	var cursor := game.get("_game_cursor") as Control
	var cursor_normal := cursor.size.x if cursor != null else 0.0
	ProjectSettings.set_setting(setting, 1.52)
	game = await _open_game()
	orb = game.get("_overlay_orb") as Control
	cursor = game.get("_game_cursor") as Control
	_expect(orb != null and normal > 0.0 and is_equal_approx(orb.size.x, normal * 2.0),
		"double the hand size doubles the menu's hand marker (%s to %s)" % [normal, orb.size.x if orb != null else 0.0])
	_expect(cursor != null and cursor_normal > 0.0 and is_equal_approx(cursor.size.x, cursor_normal * 2.0),
		"and the grab cursor")
	_expect(cursor != null and is_equal_approx(cursor.size.x * GlobalSettings.MARKER_ART_SHARE, GlobalSettings.MODULE_HAND_ART * 1.52),
		"its hand is the module hand cursor's size, not half of it")
	ProjectSettings.set_setting(setting, before)


func _test_start_screen() -> void:
	_begin("the hub's route opens the start screen: Play, Settings, Games")
	var game := await _open_game()
	_expect(game != null, "open_minigame shows the game")
	_expect(_sm.call("get_current_scene_id") == GAME_ID, "SceneManager reports the game as current")
	_expect(_overlay_name(game) == "GameMenu", "the menu shows first (%s)" % _overlay_name(game))
	_expect(_button_names(game) == ["PlayButton", "SettingsButton", "GamesButton"],
		"it has exactly Play, Settings and Games (%s)" % [_button_names(game)])
	var games := _button(game, "GamesButton")
	_expect(games.text == str(_lm.call("text", "ui.minigame.games")).to_upper(), "Games uses the shared words")


func _test_play_starts_a_round() -> void:
	_begin("Play shows the phase intro, and Continue starts a round")
	var game := await _open_game()
	_press(game, "PlayButton")
	await process_frame
	_expect(_overlay_name(game) == "PhaseIntro", "Play shows the first phase intro")
	_expect(int(game.get("_current_phase")) == 1, "at phase 1")
	_expect(_button_names(game) == ["ContinueButton", "SettingsButton", "BackButton"],
		"the intro has Continue, Settings and Back (%s)" % [_button_names(game)])
	_press(game, "ContinueButton")
	await process_frame
	await process_frame
	_expect(bool(game.get("_playing")), "the round is running")
	_expect(game.get("_overlay") == null, "no overlay covers it")
	var items: Array = game.get("_energy_items")
	_expect(items.size() == ITEMS_PER_PHASE, "six items spawn (%d)" % items.size())
	var drawn := true
	for item: Dictionary in items:
		var orb := item["orb"] as ColorRect
		drawn = drawn and orb.visible and orb.size.x > 0.0 and (orb.material as ShaderMaterial).shader != null
	_expect(drawn, "every item has a visible orb with its shader")
	_expect((game.get("_pause_button") as Button).visible, "the pause control shows")
	_expect((game.get("_discard_zone") as Control).visible and (game.get("_use_zone") as Control).visible,
		"both zones show")


func _test_pause_by_escape_and_button() -> void:
	_begin("Escape and the pause control both pause; Resume and Escape both resume")
	var game := await _open_round()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	game.call("_input", escape)
	_expect(bool(game.get("_paused")) and _overlay_name(game) == "PauseOverlay", "Escape pauses, not quits to the menu")
	_expect(bool(game.get("_playing")), "the round is still live")
	_expect(_button_names(game) == ["ResumeButton", "SettingsButton", "GamesButton"],
		"the pause screen has Resume, Settings and Games (%s)" % [_button_names(game)])
	_press(game, "ResumeButton")
	_expect(not bool(game.get("_paused")) and game.get("_overlay") == null, "Resume returns to the round")
	(game.get("_pause_button") as Button).pressed.emit()
	_expect(bool(game.get("_paused")), "the pause control pauses")
	game.call("_input", escape)
	_expect(not bool(game.get("_paused")), "Escape resumes")


func _test_routes_from_start_screen() -> void:
	_begin("the start screen routes to Settings and the hub")
	var game := await _open_game()
	_press(game, "SettingsButton")
	_expect(_sm.call("get_current_scene_id") == &"settings", "Settings goes to the settings scene")
	_expect(await _until_scene(SETTINGS_SCENE) != null, "and it opens")
	_expect(_sm.call("get_return_target") == GAME_ID, "Settings will return to this game")
	_sm.call("open_return_target")
	game = await _until_scene(GAME_SCENE)
	_expect(game != null and _overlay_name(game) == "GameMenu", "closing Settings reopens the game's menu")
	_press(game, "GamesButton")
	_expect(_sm.call("get_current_scene_id") == &"hub", "Games goes to the hub")
	_expect(await _until_scene(HUB_SCENE) != null, "and the hub opens")


func _test_routes_from_pause_screen() -> void:
	_begin("the pause screen routes to Settings and the hub")
	var game := await _open_round()
	game.call("_toggle_pause")
	_press(game, "SettingsButton")
	_expect(_sm.call("get_current_scene_id") == &"settings", "Settings goes to the settings scene")
	await _until_scene(SETTINGS_SCENE)
	game = await _open_round()
	game.call("_toggle_pause")
	_press(game, "GamesButton")
	_expect(_sm.call("get_current_scene_id") == &"hub", "Games goes to the hub")
	_expect(await _until_scene(HUB_SCENE) != null, "and the hub opens")


func _test_phase_intro_back_clears_the_round() -> void:
	_begin("Back on the intro returns to the menu, and Play then starts over")
	var game := await _open_round()
	_finish_phase(game, ITEMS_PER_PHASE)
	_press(game, "ContinueButton")
	_expect(int(game.get("_current_phase")) == 2 and _overlay_name(game) == "PhaseIntro", "Continue goes to phase 2's intro")
	_press(game, "BackButton")
	_expect(_overlay_name(game) == "GameMenu", "Back shows the menu")
	_expect(not bool(root.get_node(^"UTFKctInputManager").call("is_game_in_progress")), "the menu lets head touches through")
	_press(game, "PlayButton")
	_expect(int(game.get("_current_phase")) == 1, "Play starts at phase 1")
	_expect(int(game.get("_total_correct")) == 0, "and the totals start over")


func _test_result_screen_buttons() -> void:
	_begin("the result screen has Restart and Games, plus Continue between phases")
	var game := await _open_round()
	_finish_phase(game, 4)
	_expect(_overlay_name(game) == "ResultOverlay", "placing every item shows the result")
	_expect(_button_names(game) == ["ContinueButton", "RestartButton", "GamesButton"],
		"between phases: Continue, Restart, Games (%s)" % [_button_names(game)])
	await process_frame
	game.call("_on_resized")
	await process_frame
	_expect(_overlay_name(game) == "ResultOverlay", "a resize keeps the result screen under its own name")
	_expect(int(game.get("_total_correct")) == 4, "and does not add the phase twice")
	_press(game, "RestartButton")
	await process_frame
	_expect(_overlay_name(game) == "PhaseIntro" and int(game.get("_current_phase")) == 1, "Restart begins at phase 1")
	_expect(int(game.get("_total_correct")) == 0, "with fresh totals")
	_press(game, "ContinueButton")
	_finish_phase(game, 6)
	_press(game, "GamesButton")
	_expect(_sm.call("get_current_scene_id") == &"hub", "Games on the result screen goes to the hub")
	_expect(await _until_scene(HUB_SCENE) != null, "and the hub opens")


func _test_finished_round_scores() -> void:
	_begin("a finished round records the correct placements under the game's id")
	var before: Dictionary = _gm.call("get_scores", GAME_ID)
	var game := await _open_round()
	var im := root.get_node(^"UTFKctInputManager")
	_expect(bool(im.call("is_game_in_progress")), "a running round holds off head touches")
	_finish_phase(game, 5)
	_expect(_rounds() == int(before["rounds"]), "phase 1 alone records nothing")
	_expect(bool(im.call("is_game_in_progress")), "so does the screen between phases")
	_press(game, "ContinueButton")
	_press(game, "ContinueButton")
	_finish_phase(game, 6)
	_expect(_rounds() == int(before["rounds"]), "phase 2 alone records nothing")
	_press(game, "ContinueButton")
	_press(game, "ContinueButton")
	_finish_phase(game, 3)
	var after: Dictionary = _gm.call("get_scores", GAME_ID)
	_expect(int(after["rounds"]) == int(before["rounds"]) + 1, "phase 3 records one round")
	_expect(not bool(im.call("is_game_in_progress")), "the last result lets head touches through")
	_expect(int(after["last"]) == 14, "the score is the correct placements over three phases (%d)" % int(after["last"]))
	_expect(_button_names(game) == ["RestartButton", "GamesButton"],
		"the last result has Restart and Games (%s)" % [_button_names(game)])
	await process_frame
	game.call("_on_resized")
	_expect(_rounds() == int(before["rounds"]) + 1, "a resize does not record it again")
	var hub := await _open_hub()
	var tile: Node = (hub.call("get_tiles") as Dictionary).get(&"hub_game_salvar_e_descartar")
	var best := tile.get_node_or_null(^"Column/Best") as Label if tile != null else null
	_expect(best != null and best.visible and best.text.contains(str(after["best"])),
		"the hub's tile shows the best score (%s)" % (best.text if best != null else "no label"))


func _test_round_left_is_not_counted() -> void:
	_begin("a round left through Settings or Games is not counted")
	var before := _rounds()
	var game := await _open_round()
	_finish_phase(game, 6)
	_press(game, "GamesButton")
	await _until_scene(HUB_SCENE)
	_expect(_rounds() == before, "leaving after phase 1 records nothing")
	game = await _open_round()
	game.call("_toggle_pause")
	_press(game, "SettingsButton")
	await _until_scene(SETTINGS_SCENE)
	_expect(_rounds() == before, "leaving through pause and Settings records nothing")


## Drives the real pipeline: mouse adapter, input manager, then the game's own frame.
func _test_real_hand_grabs_and_places() -> void:
	_begin("a hand held on an item picks it up, and carrying it to a zone places it")
	var game := await _open_round()
	var adapter: Object = _im.get("_mouse_adapter")
	_expect(adapter != null, "the mouse adapter is available")
	if adapter == null:
		return
	# Clear of every item, so the hold starts on the move below.
	await _move_hand(game, adapter, Vector2(game.size.x * 0.5, 1.0))
	var item: Dictionary = (game.get("_energy_items") as Array)[0]
	var rect: Rect2 = item["screen_rect"]
	await _move_hand(game, adapter, rect.get_center())
	var grabbed := false
	for frame in 400:
		await process_frame
		if not (game.get("_grabbed_item") as Dictionary).is_empty():
			grabbed = true
			break
		await create_timer(0.01).timeout
	_expect(grabbed, "holding over an item grabs it")
	if not grabbed:
		return
	var good: bool = (game.get("_grabbed_item") as Dictionary)["good"]
	var target := game.get("_use_zone" if good else "_discard_zone") as Control
	await _move_hand(game, adapter, target.get_global_rect().get_center())
	_expect((game.get("_energy_items") as Array).size() == ITEMS_PER_PHASE - 1, "the zone takes the item")
	_expect(int(game.get("_correct_count")) == 1 and int(game.get("_error_count")) == 0, "and counts it correct")
	_expect((game.get("_grabbed_item") as Dictionary).is_empty(), "the hand is free again")


func _test_hand_hold_presses_buttons() -> void:
	_begin("a hand hold presses a button")
	var game := await _open_round()
	game.call("_toggle_pause")
	var overlay := game.get("_overlay") as Control
	var buttons: Array[Button] = []
	game.call("_collect_buttons", overlay, buttons)
	var games := _button(game, "GamesButton")
	game.set("_hand", games.get_global_rect().get_center())
	game.set("_hand_available", true)
	for i in 30:
		game.call("_update_button_dwell", buttons, 0.1)
	_expect(_sm.call("get_current_scene_id") != &"hub", "the mouse in control never presses by holding")
	# An empty test sensor, so a Kinect hand is in control instead of the headless mouse.
	_im.call("set_test_bodies", [])
	game.set("_hand", Vector2(1.0, 1.0))
	game.call("_update_button_dwell", buttons, 0.5)
	await process_frame
	_im.call("set_test_bodies", [])
	game.set("_hand", games.get_global_rect().get_center())
	game.set("_hand_available", true)
	for i in 80:
		if _sm.call("get_current_scene_id") == &"hub":
			break
		game.call("_update_button_dwell", buttons, 0.1)
	_im.call("set_test_bodies", null)
	_expect(_sm.call("get_current_scene_id") == &"hub", "holding Games on the pause screen opens the hub")
	await _until_scene(HUB_SCENE)


func _test_mouse_click_presses_buttons() -> void:
	_begin("a mouse click presses a button")
	var game := await _open_game()
	await process_frame
	var play := _button(game, "PlayButton")
	_click(play.get_global_rect().get_center())
	await process_frame
	await process_frame
	_expect(_overlay_name(game) == "PhaseIntro", "clicking Play opens the intro (%s)" % _overlay_name(game))
	_press(game, "ContinueButton")
	await process_frame
	var pause := game.get("_pause_button") as Button
	_click(pause.get_global_rect().get_center())
	await process_frame
	await process_frame
	_expect(_overlay_name(game) == "PauseOverlay", "clicking the pause control pauses (%s)" % _overlay_name(game))
	var resume := _button(game, "ResumeButton")
	await process_frame
	_click(resume.get_global_rect().get_center())
	await process_frame
	await process_frame
	_expect(not bool(game.get("_paused")), "clicking Resume resumes")


func _test_leaving_and_reopening() -> void:
	_begin("leaving leaves nothing behind, and reopening works")
	var first := await _open_round()
	first.call("_toggle_pause")
	_press(first, "ResumeButton")
	_audio.call("play_instruction", &"salvar_descartar_phase_1_hint")
	_sm.call("open_hub")
	_expect(await _until_scene(HUB_SCENE) != null, "the hub opens")
	_expect(not is_instance_valid(first), "the game is gone")
	_expect(_im.call("get_hand_owner", &"right") == &"" and _im.call("get_hand_owner", &"left") == &"",
		"no hand holds a target")
	_expect(int(_audio.call("queued_narration_count")) == 0, "no narration is queued")
	_expect(not bool(_sm.get("_readable_canvas")), "the readable canvas is off again")
	_expect(root.find_children("*", "Camera3D", true, false).is_empty(), "no stage is left in the tree")
	var second := await _open_round()
	_expect(second != null and bool(second.get("_playing")), "reopening plays a new round")
	_expect(bool(_sm.get("_readable_canvas")), "the game asks for the readable canvas")


func _test_every_button_fits() -> void:
	_begin("every screen's buttons stay on screen at each window size")
	var game := await _open_game()
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	game.position = Vector2.ZERO
	for screen: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(1024, 576), Vector2(800, 600)]:
		game.size = screen
		for locale: String in ["en", "pt-br", "de"]:
			_lm.call("set_locale", locale)
			await _expect_buttons_fit(game, screen, "%s %s menu" % [locale, screen])
			_press(game, "PlayButton")
			await _expect_buttons_fit(game, screen, "%s %s intro" % [locale, screen])
			_press(game, "ContinueButton")
			game.call("_toggle_pause")
			await _expect_buttons_fit(game, screen, "%s %s pause" % [locale, screen])
			_press(game, "ResumeButton")
			_finish_phase(game, 6)
			await _expect_buttons_fit(game, screen, "%s %s result" % [locale, screen])
			game.set("_current_phase", 3)
			game.call("_show_result")
			await _expect_buttons_fit(game, screen, "%s %s last result" % [locale, screen])
			game.call("_show_menu")
	_lm.call("set_locale", "en")


func _expect_buttons_fit(game: Control, screen: Vector2, what: String) -> void:
	for i in 4:
		await process_frame
	var bounds := Rect2(Vector2.ZERO, screen).grow(1.0)
	var off: Array[String] = []
	for button: Button in (game.get("_overlay") as Node).find_children("*", "Button", true, false):
		if not bounds.encloses(button.get_global_rect()):
			off.append("%s %s" % [button.name, button.get_global_rect()])
	_expect(off.is_empty(), "%s: on screen %s" % [what, off])


func _test_words_follow_the_locale() -> void:
	_begin("no screen shows a key, and every screen follows a language switch")
	var game := await _open_game()
	_expect(_shows_no_key(game), "the menu shows words")
	_press(game, "PlayButton")
	_expect(_shows_no_key(game), "the intro shows words")
	_press(game, "ContinueButton")
	_expect(_shows_no_key(game), "the round shows words")
	var label := game.get("_use_zone_label") as Label
	_lm.call("set_locale", "de")
	await process_frame
	_expect(label.text == str(_lm.call("text", "ui.salvar_e_descartar.good_energy")).to_upper(), "the zone title switches language")
	game.call("_toggle_pause")
	_expect(_shows_no_key(game), "the pause screen shows words")
	_lm.call("set_locale", "pt-br")
	await process_frame
	_expect(_overlay_name(game) == "PauseOverlay" and bool(game.get("_paused")), "a language switch keeps the pause screen")
	_expect(_button(game, "GamesButton").text == "JOGOS", "with the new words (%s)" % _button(game, "GamesButton").text)
	_press(game, "ResumeButton")
	_finish_phase(game, 6)
	_expect(_shows_no_key(game), "the result shows words")
	_lm.call("set_locale", "en")
	await process_frame
	_expect(_overlay_name(game) == "ResultOverlay", "a language switch keeps the result screen")


func _test_highlights_match_each_locale() -> void:
	_begin("the highlighted phrases match accented capitals and whole words")
	var game := await _open_game()
	_lm.call("set_locale", "pt-br")
	var pt: String = game.call("_highlight_phase_text", "Leve a água às usinas hidrelétricas.", 3)
	_expect(pt.contains("[color=#ffd447]ÁGUA[/color]"), "ÁGUA is highlighted (%s)" % pt)
	_expect(pt.contains("[color=#ffd447]USINAS HIDRELÉTRICAS[/color]"), "and the plants (%s)" % pt)
	var solar: String = game.call("_highlight_phase_text", "Os painéis solares", 2)
	_expect(solar == "OS [color=#ffd447]PAINÉIS SOLARES[/color]", "SOL does not split SOLARES (%s)" % solar)
	_lm.call("set_locale", "de")
	var de: String = game.call("_highlight_phase_text", "Der Wind und die Windräder", 1)
	_expect(de == "DER [color=#ffd447]WIND[/color] UND DIE [color=#ffd447]WINDRÄDER[/color]",
		"WIND stays out of WINDRÄDER (%s)" % de)
	_lm.call("set_locale", "en")


func _test_theme_font_applies() -> void:
	_begin("every text follows the dyslexia font setting")
	var game := await _open_round()
	game.call("_toggle_pause")
	game.call("_toggle_pause")
	var hint := game.get("_hint_label") as RichTextLabel
	var zone := game.get("_use_zone_label") as Label
	var hint_font := hint.get_theme_font(&"normal_font")
	var zone_font := zone.get_theme_font(&"font")
	var fonts: Object = load("res://ui/game_fonts.gd")
	fonts.call("apply", true)
	await process_frame
	_expect(hint.get_theme_font(&"normal_font") != hint_font, "the hint changes font")
	_expect(zone.get_theme_font(&"font") != zone_font, "the zone title changes font")
	fonts.call("apply", false)
	await process_frame
	var source := FileAccess.get_file_as_string("res://minigames/salvar_e_descartar/salvar_e_descartar.gd")
	_expect(not source.contains("add_theme_font_override"), "the game pins no font of its own")


func _test_orb_uniforms_exist() -> void:
	_begin("the uniforms the game sets exist in the orb shader")
	var shader: Shader = load("res://minigames/common/shaders/energy_orb.gdshader")
	var source := FileAccess.get_file_as_string("res://minigames/salvar_e_descartar/salvar_e_descartar.gd")
	var used := RegEx.create_from_string("set_shader_parameter\\(&\"([a-z_]+)\"").search_all(source)
	_expect(used.size() >= 4, "the game sets its uniforms (%d)" % used.size())
	for found in used:
		_expect(RegEx.create_from_string("uniform [^;]*\\b%s\\b" % found.get_string(1)).search(shader.code) != null,
			"%s exists" % found.get_string(1))


func _test_text_keys_exist() -> void:
	_begin("every key the game names has words in every locale")
	var keys: Dictionary = (load("res://minigames/salvar_e_descartar/salvar_e_descartar.gd") as GDScript).get_script_constant_map()["TEXT_KEYS"]
	_expect(keys.values().has("ui.salvar_e_descartar.title") and keys.values().has("ui.salvar_e_descartar.tagline"),
		"the hub's title and tagline keys are named")
	for code: String in ["en", "pt-br", "de"]:
		var missing: Array[String] = []
		for key: String in keys.values():
			if str(_lm.call("text_in", code, key)) == key:
				missing.append(key)
		_expect(missing.is_empty(), "%s has all of them (%s)" % [code, missing])


func _open_game() -> Control:
	_sm.call("open_minigame", GAME_ID)
	return await _until_scene(GAME_SCENE) as Control


func _open_hub() -> Control:
	_sm.call("open_hub")
	return await _until_scene(HUB_SCENE) as Control


## A game with a round already running at phase 1.
func _open_round() -> Control:
	var game := await _open_game()
	_press(game, "PlayButton")
	_press(game, "ContinueButton")
	await process_frame
	return game


## Places every remaining item through the game's own placement, [param correct] of them correctly.
func _finish_phase(game: Control, correct: int) -> void:
	var placed := 0
	while not (game.get("_energy_items") as Array).is_empty():
		var item: Dictionary = (game.get("_energy_items") as Array)[0]
		game.set("_grabbed_item", item)
		var right := placed < correct
		var to_use: bool = bool(item["good"]) == right
		game.call("_place_carried_item", right, to_use)
		placed += 1


func _move_hand(game: Control, adapter: Object, point: Vector2) -> void:
	var target := Vector2(point.x / game.size.x, 1.0 - point.y / game.size.y)
	for i in 300:
		adapter.call("set_normalized_for_test", target)
		await process_frame
		var hand: Vector2 = game.get("_hand")
		if hand.distance_to(point) < 12.0:
			return
		await create_timer(0.005).timeout


func _click(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.position = point
		click.global_position = point
		root.push_input(click, true)


func _overlay_name(game: Control) -> String:
	var overlay := game.get("_overlay") as Node
	return String(overlay.name) if overlay != null else ""


func _button_names(game: Control) -> Array[String]:
	var names: Array[String] = []
	for button: Node in (game.get("_overlay") as Node).find_children("*", "Button", true, false):
		names.append(String(button.name))
	return names


func _button(game: Control, button_name: String) -> Button:
	return (game.get("_overlay") as Node).find_child(button_name, true, false) as Button


func _press(game: Control, button_name: String) -> void:
	var button := _button(game, button_name)
	if button == null:
		_expect(false, "%s exists on %s" % [button_name, _overlay_name(game)])
		return
	button.pressed.emit()


func _shows_no_key(game: Control) -> bool:
	for node: Node in game.find_children("*", "Control", true, false):
		var words := ""
		if node is Label or node is Button or node is RichTextLabel:
			words = str(node.get("text")).to_lower()
		if words.begins_with("ui.") or words.contains("ui.salvar") or words.contains("ui.minigame"):
			print("    shows a key: %s" % words)
			return false
	return true


func _rounds() -> int:
	return int((_gm.call("get_scores", GAME_ID) as Dictionary)["rounds"])


## The current scene once it is [param path] and SceneManager has had a frame, or null after two seconds of frames.
func _until_scene(path: String) -> Node:
	for i in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return current_scene
	return null


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
