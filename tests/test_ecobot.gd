## Headless checks for the EcoBot minigame and its routes through SceneManager.
##
##     godot --headless --path . -s tests/test_ecobot.gd
##
## Exits 0 when everything passes, 1 otherwise.
## Nothing that names an autoload is referenced at compile time: the autoloads exist only from the first process frame.
extends SceneTree

const SCENE := "res://scenes/minigames/ecobot.tscn"
const HUB_SCENE := "res://scenes/hub.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const SFX_DIRECTORY := "res://assets/audio/sfx/"

var _sm: Node
var _im: Node
var _lm: Node
var _am: Node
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
	_sm = root.get_node(^"SceneManager")
	_im = root.get_node(^"UTFKctInputManager")
	_lm = root.get_node(^"LocalizationManager")
	_am = root.get_node(^"AudioManager")
	print("")
	print("=== EcoBot minigame tests ===")
	print("")

	_test_catalog_and_assets()
	_test_session_progression_and_hints()
	_test_registry_words_and_sounds()
	await _test_menu_screen()
	await _test_play_starts_a_round()
	await _test_pause_by_escape_and_tile()
	await _test_hint_after_two_mistakes()
	await _test_carry_to_bin()
	await _test_phase_screen()
	await _test_finished_game_records_score()
	await _test_routes()
	await _test_mouse_click()
	await _test_hand_hold()
	await _test_leaving_releases_everything()
	await _test_narration_key()
	await _test_reopen()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_catalog_and_assets() -> void:
	_begin("the catalog and the art match the original game")
	var catalog: GDScript = load("res://minigames/ecobot/ecobot_catalog.gd")
	var assets: GDScript = load("res://minigames/ecobot/ecobot_assets.gd")
	_expect(catalog != null and assets != null, "catalog and assets load")
	if catalog == null or assets == null:
		return
	_expect(int(catalog.call("get_phase_count")) == 3, "three phases")
	var counts := [[2, 5], [3, 8], [4, 12]]
	for i in 3:
		var phase: Dictionary = catalog.call("get_phase_config", i)
		_expect((phase["bins"] as Array).size() == counts[i][0] and int(phase["target_count"]) == counts[i][1],
			"phase %d has %d bins and target %d" % [i + 1, counts[i][0], counts[i][1]])
		_expect(str(phase["title"]) == _lm.call("text", "ui.ecobot.phase_%d_title" % (i + 1)), "phase %d title comes from the locale" % (i + 1))
	for bin_type in [0, 1, 2, 3]:
		var info: Dictionary = catalog.call("get_bin_info", bin_type)
		_expect(ResourceLoader.exists(str(info.get("icon_path", ""))), "bin %d icon exists" % bin_type)
		_expect(str(info["name"]) == _lm.call("text", str(info["name_key"])), "bin %d name comes from the locale" % bin_type)
		_expect(str(info["tag"]) == _lm.call("text", str(info["tag_key"])), "bin %d tag comes from the locale" % bin_type)
		_expect(str(info["color_label"]) == _lm.call("text", str(info["color_label_key"])), "bin %d colour label comes from the locale" % bin_type)
	var items: Array = catalog.get_script_constant_map()["ITEMS"]
	_expect(items.size() == 12, "twelve items")
	var icons_ok := true
	for item: Dictionary in items:
		icons_ok = icons_ok and ResourceLoader.exists(str(item["icon_path"]))
	_expect(icons_ok, "every item icon exists")
	_expect(assets.call("menu_background") != null, "menu background loads")
	for i in 3:
		_expect(assets.call("phase_background", i) != null, "phase %d background loads" % (i + 1))
	for mood in [&"neutral", &"happy", &"hint"]:
		_expect(assets.call("ecobot_texture", mood) != null, "%s face loads" % String(mood))


func _test_session_progression_and_hints() -> void:
	_begin("the session escalates hints and completes a phase")
	var session: RefCounted = (load("res://minigames/ecobot/ecobot_session.gd") as GDScript).new()
	session.call("start_new_game")
	_expect(int(session.get("current_phase_index")) == 0 and int(session.get("target_count")) == 5, "starts at phase 0, target 5")
	var first: Dictionary = session.get("current_item")
	_expect(not first.is_empty(), "first item is picked")
	var wrong_bin: int = 1 if int(first["bin_type"]) == 0 else 0
	var one: Dictionary = session.call("register_attempt", wrong_bin)
	_expect(not bool(one["correct"]) and int(one["mistake_count"]) == 1, "a wrong bin counts one mistake")
	_expect(str(one["feedback_message"]) == _lm.call("text", "ui.ecobot.feedback_mistake_1"), "the first mistake gives the gentle line")
	_expect(not str(one["spoken_hint"]).is_empty() and StringName(one["hint_audio"]) == &"ecobot_feedback_mistake_1",
		"the first mistake plays voice-only feedback")
	var two: Dictionary = session.call("register_attempt", wrong_bin)
	_expect(int(two["mistake_count"]) == 2, "the second wrong bin counts two")
	_expect(not str(two["spoken_hint"]).is_empty() and not String(two["hint_audio"]).is_empty(), "the second mistake gives a spoken hint")
	for i in 5:
		var item: Dictionary = session.get("current_item")
		var result: Dictionary = session.call("register_attempt", int(item["bin_type"]))
		_expect(bool(result["correct"]) and bool(result["phase_completed"]) == (i == 4), "item %d counts toward the phase" % (i + 1))
		if i < 4:
			session.call("advance_to_next_item")


func _test_registry_words_and_sounds() -> void:
	_begin("the hub entry has words, no ambient music, and no click/hit/error SFX")
	var minigames: GDScript = load("res://data/minigames.gd")
	_expect(minigames.call("scene_path", &"ecobot") == SCENE, "the registry points at the scene")
	_expect((minigames.call("find", &"ecobot") as Dictionary).get("music") == &"", "ecobot disables ambient music")
	_expect(bool(_lm.call("has", "ui.ecobot.title")) and bool(_lm.call("has", "ui.ecobot.tagline")), "title and tagline exist")
	var source := FileAccess.get_file_as_string("res://minigames/ecobot/ecobot.gd")
	var calls := RegEx.create_from_string("play_sfx\\(&\"([a-z0-9_]+)\"").search_all(source)
	_expect(calls.is_empty(), "ecobot plays no click/hit/error SFX")
	for gone in ["show_calibration", "show_accessibility", "UTFKctDebugOverlay", "load_profile", "get_tree().quit", "play_music"]:
		_expect(not source.contains(gone), "%s is gone" % gone)


func _test_menu_screen() -> void:
	_begin("the start screen offers Play, Settings and Games")
	var shell := await _open_game()
	_expect(shell != null, "open_minigame shows the scene with no script error")
	if shell == null:
		return
	var menu: Control = shell.get("_menu")
	_expect(menu != null and menu.visible, "the menu is the start screen")
	_expect(shell.get("_gameplay") == null, "no round runs yet")
	for id in ["menu_play", "menu_settings", "menu_games"]:
		_expect(_tile(shell, id) != null, "%s exists" % id)
	for id in ["menu_calibrate", "menu_quit"]:
		_expect(_tile(shell, id) == null, "%s is gone" % id)
	_expect(_label(_tile(shell, "menu_games")) == str(_lm.call("text", "ui.minigame.games")).to_upper(), "Games reads the shared key")
	var title := menu.find_child("TitleLabel", true, false) as Label
	_expect(title != null and title.text == _lm.call("text", "ui.ecobot.menu_title"), "the heading reads menu_title")
	_expect(title != null and (title.get_theme_color(&"font_color") as Color).get_luminance() > 0.8, "the heading is light on the dark art")
	_expect(shell.find_child("Calibration*", true, false) == null and shell.find_child("Accessibility*", true, false) == null, "no embedded overlays")
	_expect(_sm.call("get_return_target") == &"ecobot", "the game is the return target")


func _test_play_starts_a_round() -> void:
	_begin("Play starts a round")
	var shell := await _open_game()
	_tile(shell, "menu_play").emit_signal(&"activated")
	var gameplay: Control = shell.get("_gameplay")
	_expect(gameplay != null and gameplay.visible, "the gameplay screen opens")
	_expect(bool(root.get_node(^"UTFKctInputManager").call("is_game_in_progress")), "a running game holds off head touches")
	_expect(shell.get("_menu") == null, "the menu is gone")
	var top_bar := gameplay.find_child("TopBar", true, false) as HBoxContainer
	_expect(top_bar != null and top_bar.get_child_count() == 2, "the top bar holds the header bar and the pause tile")
	await process_frame
	var header_bar := gameplay.find_child("HeaderBar", true, false) as Control
	var pause_tile := _tile(gameplay, "gameplay_pause")
	_expect(header_bar != null and pause_tile != null and is_equal_approx(header_bar.size.y, 124.0) and pause_tile.size == Vector2(228, 124),
		"HeaderBar (124 px) aligns with the compact Pause tile (228x124)")
	_expect(gameplay.find_child("SpeechBubble", true, false) == null and gameplay.find_child("PickupCenter", true, false) != null,
		"SpeechBubble text clutter is gone and PickupCenter is present")
	var bins := gameplay.find_child("BinsContainer", true, false) as HBoxContainer
	_expect(bins != null and bins.get_child_count() == 2, "phase 1 has two bins")
	var first_bin := bins.get_child(0) as Control if bins != null and bins.get_child_count() > 0 else null
	var bins_area := gameplay.find_child("BinsArea", true, false) as Control
	_expect(first_bin != null and first_bin.size == Vector2(296, 384), "bins use the compact 296x384 size")
	_expect(bins_area != null and bins_area.get_global_rect().end.y >= 1040.0, "bins sit anchored near the bottom edge")
	var session: RefCounted = gameplay.get("_session")
	_expect(session != null and not (session.get("current_item") as Dictionary).is_empty(), "an item is on the scanner")


func _test_pause_by_escape_and_tile() -> void:
	_begin("Escape and the on-screen pause open Resume, Settings and Games")
	var gameplay := await _playing()
	var modal := gameplay.find_child("PauseModal", true, false) as Control
	_tile(gameplay, "gameplay_pause").emit_signal(&"activated")
	_expect(modal.visible, "the pause tile opens the pause screen")
	for id in ["pause_resume", "pause_settings", "pause_games"]:
		var tile := _tile(modal, id)
		_expect(tile != null and tile.get("enabled"), "%s is live" % id)
	_expect(not _tile(gameplay, "gameplay_pause").get("enabled"), "the pause tile sleeps behind the screen")
	_tile(modal, "pause_resume").emit_signal(&"activated")
	_expect(not modal.visible, "Resume closes it")
	_expect(_tile(gameplay, "gameplay_pause").get("enabled"), "play continues")
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	gameplay.call("_unhandled_input", escape)
	_expect(modal.visible, "Escape opens it")
	gameplay.call("_unhandled_input", escape)
	_expect(not modal.visible, "Escape closes it")


func _test_hint_after_two_mistakes() -> void:
	_begin("two wrong bins light up the right one")
	var gameplay := await _playing()
	var session: RefCounted = gameplay.get("_session")
	var right_bin: int = int((session.get("current_item") as Dictionary)["bin_type"])
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var wrong: Control = bins[1 if right_bin == 0 else 0]
	var right: Control = bins[right_bin]
	_drop(gameplay, wrong)
	_expect(not bool(right.get("_hint_active")), "one mistake shows no highlight")
	_drop(gameplay, wrong)
	_expect(bool(right.get("_hint_active")), "two mistakes show the highlight")


func _test_carry_to_bin() -> void:
	_begin("the item is picked up at the scanner and carried to a bin")
	var gameplay := await _playing()
	var session: RefCounted = gameplay.get("_session")
	var right_bin: int = int((session.get("current_item") as Dictionary)["bin_type"])
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var wrong: Control = bins[1 if right_bin == 0 else 0]
	var right: Control = bins[right_bin]
	var scanner := gameplay.find_child("Scanner", true, false) as Control
	var card := gameplay.find_child("DraggedItem", true, false) as Control
	_expect(card != null and not card.visible, "the carried card starts hidden")

	wrong.emit_signal(&"activated")
	_expect(int(session.get("mistakes_on_current_item")) == 0 and int(session.get("recycled_count")) == 0,
		"a bin ignores an empty hand")

	var pickup_rect: Rect2 = scanner.call("get_pickup_global_rect")
	_expect(pickup_rect.size.x >= 280.0 and pickup_rect.size.y >= 280.0, "the pickup area is at least 280 px each way")
	var pickup: Vector2 = pickup_rect.get_center()
	gameplay.call("step_pickup_at_point", pickup, 0.016, &"right", false)
	_expect(not bool(gameplay.call("is_carrying_item")), "an untracked/resting hand picks nothing up")
	gameplay.call("step_pickup_at_point", pickup, 0.016)
	_expect(bool(gameplay.call("is_carrying_item")), "touching the scanner picks the item up immediately")
	_expect(bool(scanner.call("is_item_carried")) and card.visible, "the scanner dims the item and the card shows")
	gameplay.call("_process_active_carry", 1.5)
	_expect(bool(gameplay.call("is_carrying_item")), "leaving the screen keeps carrying the item")

	_tile(gameplay, "gameplay_pause").emit_signal(&"activated")
	_expect(not bool(gameplay.call("is_carrying_item")) and not card.visible and not bool(scanner.call("is_item_carried")),
		"pausing puts the item back in the scanner")
	_tile(gameplay.find_child("PauseModal", true, false), "pause_resume").emit_signal(&"activated")

	var drop_hold := float(gameplay.call("get_drop_hold_duration"))
	gameplay.call("step_pickup_at_point", pickup, 0.30)
	var wrong_at: Vector2 = wrong.get_global_rect().get_center()
	gameplay.call("step_carry_at_point", wrong_at, 0.12)
	_expect(bool(gameplay.call("is_carrying_item")) and int(session.get("mistakes_on_current_item")) == 0,
		"passing over a bin drops nothing")
	gameplay.call("step_carry_at_point", wrong_at, drop_hold)
	_expect(not bool(gameplay.call("is_carrying_item")) and int(session.get("mistakes_on_current_item")) == 1,
		"holding over the wrong bin counts one mistake")
	gameplay.call("cancel_active_carry")
	_expect(not bool(scanner.call("is_item_carried")), "the item is back in the scanner")

	gameplay.call("step_pickup_at_point", pickup, 0.30)
	gameplay.call("step_carry_at_point", right.get_global_rect().get_center(), drop_hold + 0.05)
	_expect(int(session.get("recycled_count")) == 1, "holding over the right bin sorts the item")


func _test_phase_screen() -> void:
	_begin("a finished phase offers Next phase and Games, and is not scored")
	var before := int((root.get_node(^"GameManager").call("get_scores", &"ecobot") as Dictionary)["rounds"])
	var gameplay := await _playing()
	await _finish_phase(gameplay)
	var modal := gameplay.find_child("PhaseModal", true, false) as Control
	_expect(modal.visible, "the phase screen opens")
	_expect(_tile(modal, "phase_games") != null and _label(_tile(modal, "phase_games")) == _lm.call("text", "ui.minigame.games"), "it offers Games")
	_expect(int((root.get_node(^"GameManager").call("get_scores", &"ecobot") as Dictionary)["rounds"]) == before, "a phase is not a finished game")
	_tile(modal, "phase_next").emit_signal(&"activated")
	var session: RefCounted = gameplay.get("_session")
	_expect(int(session.get("current_phase_index")) == 1, "Next phase advances")
	_expect((gameplay.find_child("BinsContainer", true, false) as Node).get_child_count() == 3, "phase 2 has three bins")


func _test_finished_game_records_score() -> void:
	_begin("a finished game records a score, and Play again starts over")
	var manager := root.get_node(^"GameManager")
	var before := int((manager.call("get_scores", &"ecobot") as Dictionary)["rounds"])
	var gameplay := await _at_victory()
	var scores: Dictionary = manager.call("get_scores", &"ecobot")
	_expect(int(scores["rounds"]) == before + 1, "one round is recorded")
	_expect(int(scores["last"]) == 12 and int(scores["best"]) >= 12, "the score is the items recycled in the last phase (%s)" % [scores])
	var im := root.get_node(^"UTFKctInputManager")
	_expect(not bool(im.call("is_game_in_progress")), "the victory screen lets head touches through")
	var modal := gameplay.find_child("PhaseModal", true, false) as Control
	var play_again := _tile(modal, "phase_next")
	_expect(modal.visible and _label(play_again) == _lm.call("text", "ui.ecobot.play_again"), "the victory screen offers Play again")
	_expect(_label(_tile(modal, "phase_games")) == _lm.call("text", "ui.minigame.games"), "the victory screen offers Games")
	play_again.emit_signal(&"activated")
	var session: RefCounted = gameplay.get("_session")
	_expect(int(session.get("current_phase_index")) == 0 and not modal.visible, "Play again goes back to phase 1")
	_expect(bool(im.call("is_game_in_progress")), "Play again holds them off again")
	_expect(int((manager.call("get_scores", &"ecobot") as Dictionary)["rounds"]) == before + 1, "starting over records nothing")


func _test_routes() -> void:
	_begin("every Settings and Games button routes through SceneManager")
	var manager := root.get_node(^"GameManager")
	var cases := [
		["menu_settings", _open_game_for_route, SETTINGS_SCENE, &"settings"],
		["menu_games", _open_game_for_route, HUB_SCENE, &"hub"],
		["pause_settings", _paused_for_route, SETTINGS_SCENE, &"settings"],
		["pause_games", _paused_for_route, HUB_SCENE, &"hub"],
		["phase_games", _phase_end_for_route, HUB_SCENE, &"hub"],
		["phase_games", _victory_for_route, HUB_SCENE, &"hub"],
	]
	for entry: Array in cases:
		var holder: Node = await (entry[1] as Callable).call()
		var rounds := int((manager.call("get_scores", &"ecobot") as Dictionary)["rounds"])
		var tile := _tile(holder, entry[0])
		_expect(tile != null, "%s exists" % entry[0])
		if tile == null:
			continue
		tile.emit_signal(&"activated")
		_expect(_sm.call("get_current_scene_id") == entry[3], "%s reports %s" % [entry[0], entry[3]])
		_expect(await _until_scene(entry[2]) != null, "%s shows %s" % [entry[0], entry[2]])
		_expect(int((manager.call("get_scores", &"ecobot") as Dictionary)["rounds"]) == rounds, "leaving through %s counts no round" % entry[0])


func _test_mouse_click() -> void:
	_begin("a mouse click works every button, and a covered tile does not answer")
	var shell := await _open_game()
	var gameplay: Control = null
	_click(shell, _tile(shell, "menu_play"))
	gameplay = shell.get("_gameplay")
	_expect(gameplay != null, "a click on Play starts the round")
	await process_frame
	var session: RefCounted = gameplay.get("_session")
	var item: Dictionary = session.get("current_item")
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var right: Control = bins[int(item["bin_type"])]
	_click(shell, right)
	_expect(int(session.get("recycled_count")) == 0, "a click on a bin with an empty hand does nothing")
	_click(shell, gameplay.find_child("ScannerColumn", true, false) as Control)
	_expect(bool(gameplay.call("is_carrying_item")), "a click on the scanner picks the item up")
	_click(shell, right)
	_expect(int(session.get("recycled_count")) == 1, "a click on a bin sorts the carried item")
	var pause_tile := _tile(gameplay, "gameplay_pause")
	_click(shell, pause_tile)
	var modal := gameplay.find_child("PauseModal", true, false) as Control
	_expect(modal.visible, "a click on Pause opens the pause screen")
	await process_frame
	_click(shell, _tile(modal, "pause_resume"))
	_expect(not modal.visible, "a click on Resume closes it")
	_click(shell, pause_tile)
	await process_frame
	var games := _tile(modal, "pause_games")
	_click(shell, games)
	_expect(_sm.call("get_current_scene_id") == &"hub", "a click on Games opens the hub")
	_expect(await _until_scene(HUB_SCENE) != null, "the hub shows")

	shell = await _open_game()
	_click(shell, _tile(shell, "menu_settings"))
	_expect(_sm.call("get_current_scene_id") == &"settings", "a click on Settings opens settings")
	_expect(await _until_scene(SETTINGS_SCENE) != null, "settings shows")

	shell = await _open_game()
	var miss := InputEventMouseButton.new()
	miss.button_index = MOUSE_BUTTON_LEFT
	miss.pressed = true
	miss.position = Vector2(1, 1)
	shell.call("_input", miss)
	_expect(shell.get("_menu") != null and _sm.call("get_current_scene_id") == &"ecobot", "a click on nothing does nothing")


func _test_hand_hold() -> void:
	_begin("a completed hand hold works the same buttons")
	var shell := await _open_game()
	_hold(_tile(shell, "menu_play"))
	var gameplay: Control = shell.get("_gameplay")
	_expect(gameplay != null, "holding Play starts the round")
	_hold(_tile(gameplay, "gameplay_pause"))
	var modal := gameplay.find_child("PauseModal", true, false) as Control
	_expect(modal.visible, "holding Pause opens the pause screen")
	_hold(_tile(modal, "pause_games"))
	_expect(_sm.call("get_current_scene_id") == &"hub", "holding Games opens the hub")
	_expect(await _until_scene(HUB_SCENE) != null, "the hub shows")


func _test_leaving_releases_everything() -> void:
	_begin("leaving leaves no held target, cursor or narration behind")
	var gameplay := await _playing()
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var bin_id: StringName = (bins.values()[0] as Control).get("target_id")
	_im.call("set_hand_owner", &"right", bin_id)
	_expect(_im.call("get_hand_owner", &"right") == bin_id, "the hand holds a bin")
	_am.call("play_instruction", &"ecobot_hint_paper")
	_sm.call("open_hub")
	_expect(await _until_scene(HUB_SCENE) != null, "the hub shows")
	_expect(_im.call("get_hand_owner", &"right") == &"", "the hold is released")
	_expect(root.find_child("SharedCursor", true, false) == null, "the game's cursor is gone")
	_expect(not bool(_am.call("is_speaking")) and int(_am.call("queued_narration_count")) == 0, "no narration is left")


func _test_narration_key() -> void:
	_begin("M flips the narration setting through SaveManager")
	var shell := await _open_game()
	var save := root.get_node(^"SaveManager")
	var before: bool = (save.call("get_settings") as Object).get("voice_instructions")
	var key := InputEventKey.new()
	key.keycode = KEY_M
	key.pressed = true
	shell.call("_unhandled_input", key)
	_expect((save.call("get_settings") as Object).get("voice_instructions") != before, "M flips voice instructions")
	_expect(bool(_am.call("is_narration_enabled")) != before, "the audio manager follows")
	shell.call("_unhandled_input", key)
	_expect((save.call("get_settings") as Object).get("voice_instructions") == before, "M flips it back")


func _test_reopen() -> void:
	_begin("leaving and reopening works")
	for i in 2:
		var gameplay := await _playing()
		_expect(gameplay != null and (gameplay.find_child("BinsContainer", true, false) as Node).get_child_count() == 2, "pass %d plays" % (i + 1))
		_sm.call("open_hub")
		_expect(await _until_scene(HUB_SCENE) != null, "pass %d reaches the hub" % (i + 1))
	var shell := await _open_game()
	_expect(shell != null and shell.get("_menu") != null, "the menu is back")
	_sm.call("open_settings")
	_expect(await _until_scene(SETTINGS_SCENE) != null, "settings opens from the game")
	_sm.call("open_return_target")
	shell = await _until_scene(SCENE)
	_expect(shell != null and shell.get("_menu") != null, "closing settings comes back to the start screen")


func _open_game() -> Node:
	_sm.call("open_minigame", &"ecobot")
	return await _until_scene(SCENE)


func _playing() -> Control:
	var shell := await _open_game()
	_tile(shell, "menu_play").emit_signal(&"activated")
	await process_frame
	return shell.get("_gameplay")


func _at_victory() -> Control:
	var gameplay := await _playing()
	var modal := gameplay.find_child("PhaseModal", true, false) as Control
	for phase in 3:
		await _finish_phase(gameplay)
		if phase < 2:
			_tile(modal, "phase_next").emit_signal(&"activated")
	return gameplay


func _finish_phase(gameplay: Control) -> void:
	# Bins made this frame have no place on screen until the next one.
	await process_frame
	var session: RefCounted = gameplay.get("_session")
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var target := int(session.get("target_count"))
	for i in target:
		var item: Dictionary = session.get("current_item")
		_drop(gameplay, bins[int(item["bin_type"])] as Control)
		if i < target - 1:
			gameplay.call("_on_next_item_timeout")


func _open_game_for_route() -> Node:
	return await _open_game()


func _paused_for_route() -> Node:
	var gameplay := await _playing()
	_tile(gameplay, "gameplay_pause").emit_signal(&"activated")
	return gameplay


func _phase_end_for_route() -> Node:
	var gameplay := await _playing()
	await _finish_phase(gameplay)
	return gameplay


func _victory_for_route() -> Node:
	return await _at_victory()


func _drop(gameplay: Control, bin: Control) -> void:
	var scanner := gameplay.find_child("Scanner", true, false)
	gameplay.call("step_pickup_at_point", (scanner.call("get_pickup_global_rect") as Rect2).get_center(), 0.3)
	gameplay.call("step_carry_at_point", bin.get_global_rect().get_center(), float(gameplay.call("get_drop_hold_duration")) + 0.05)
	gameplay.call("cancel_active_carry")


func _tile(holder: Node, id: String) -> Control:
	return holder.find_child("Tile_%s" % id, true, false) as Control


func _label(tile: Node) -> String:
	var label := tile.get_node_or_null(^"Label") as Label if tile != null else null
	return label.text if label != null else ""


func _click(shell: Node, tile: Control) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = tile.get_global_rect().get_center()
	shell.call("_input", click)


func _hold(tile: Control) -> void:
	tile.set("_armed", true)
	_im.emit_signal(&"hand_dwell_completed", &"right", tile.get("target_id"))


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
