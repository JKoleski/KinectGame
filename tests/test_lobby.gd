## Headless checks for the Play together lobby.
##
##     godot --headless --path . -s tests/test_lobby.gd
##
## Exits 0 when everything passes, 1 otherwise. Drives the real lobby scene with synthetic bodies.
## Nothing that names an autoload is referenced at compile time: the autoloads exist only from the first process frame.
extends SceneTree

const LOBBY_SCENE := "res://addons/utfpr_kinect/ui/lobby.tscn"
const ENERGY_SLICE_SCENE := "res://scenes/minigames/energy_slice.tscn"
const HUB_SCENE := "res://scenes/hub.tscn"
const MISSING_SCENE := "res://tests/__no_such_scene__.tscn"
const CALIBRATION_SCENE := "res://addons/utfpr_kinect/ui/calibration.tscn"
## The route test skips calibration, which saves a profile. It saves here
## instead of the player's profile.
const ROUTE_SCRATCH := "user://lobby_route_test"
## The language switches below save the choice in the game settings.
const SETTINGS_PATH := "user://settings.cfg"
const FRAME_MS: int = 33
## Long enough for a held raised hand to join (UTFKctPlayerRoster.join_hold_ms 600).
const JOIN_MS: int = 800
## Longer than UTFKctPlayerRoster.leave_grace_ms (1500).
const LEAVE_MS: int = 1700
const LOCALES: PackedStringArray = ["en", "de", "pt-br"]

var _im: Node
var _sm: Node
var _texts: Dictionary
var _clock: int = 10000
var _bodies: Dictionary = {}
var _unavailable: Array = []
var _closed: Array = []
var _config_before: String = ""
var _settings_before: Variant = null
var _config_existed: bool = false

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
	_im = root.get_node(^"UTFKctInputManager")
	_sm = root.get_node(^"SceneManager")
	_texts = load("res://data/narration_texts.gd").call("all_keys")
	_sm.connect(&"scene_unavailable", func(id: StringName, _path: String) -> void: _unavailable.append(id))

	print("")
	print("=== Play together lobby tests ===")
	print("")

	_backup_config()
	var multiplayer_before: bool = _im.call("is_multiplayer_enabled")

	_test_scripts_and_routes()
	_test_words_and_voice()
	await _test_sequential_seating()
	await _test_start_keeps_seats_and_back_frees_them(multiplayer_before)
	await _test_waiting_and_mouse()
	await _test_layout_keeps_the_top_clear()
	await _test_energy_slice_title()
	await _test_language_switch_while_open()
	await _test_scene_manager_routes_module_screens()

	_im.call("set_test_bodies", null)
	_im.call("set_test_clock", -1)
	_im.call("set_multiplayer_enabled", multiplayer_before)
	_restore_config()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_scripts_and_routes() -> void:
	_begin("the lobby compiles and SceneManager routes to it")
	var script := load("res://addons/utfpr_kinect/ui/lobby.gd") as GDScript
	_expect(script != null and script.can_instantiate(), "addons/utfpr_kinect/ui/lobby.gd compiles")
	_expect(ResourceLoader.exists(LOBBY_SCENE), "addons/utfpr_kinect/ui/lobby.tscn exists")
	_expect(str(_sm.get("LOBBY_SCENE")) == LOBBY_SCENE, "SceneManager.LOBBY_SCENE points at it")
	_expect(_sm.has_method(&"open_lobby"), "SceneManager.open_lobby exists")


## Every seat has its own prompt and greeting, in every shipped language, and
## each narration id speaks the same key the screen shows.
func _test_words_and_voice() -> void:
	_begin("prompts are localized and spoken with the words on screen")
	var constants: Dictionary = load("res://addons/utfpr_kinect/ui/lobby.gd").get_script_constant_map()
	var raise_keys: Array = constants["RAISE_KEYS"]
	var joined_keys: Array = constants["JOINED_KEYS"]
	var raise_ids: Array = constants["RAISE_AUDIO"]
	var joined_ids: Array = constants["JOINED_AUDIO"]
	var seats: int = 6
	_expect(raise_keys.size() == seats and joined_keys.size() == seats
		and raise_ids.size() == seats and joined_ids.size() == seats, "one prompt and one greeting per seat")
	var same := true
	for i in range(mini(raise_ids.size(), raise_keys.size())):
		same = same and str(_texts.get(raise_ids[i], "")) == str(raise_keys[i])
		same = same and str(_texts.get(joined_ids[i], "")) == str(joined_keys[i])
	same = same and str(_texts.get(constants["INTRO_AUDIO"], "")) == "ui.lobby.instruction"
	same = same and str(_texts.get(constants["READY_AUDIO"], "")) == "ui.lobby.ready"
	same = same and str(_texts.get(constants["FULL_AUDIO"], "")) == "ui.lobby.full"
	_expect(same, "every lobby narration id maps to the key its line shows")

	for code in LOCALES:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://addons/utfpr_kinect/locales/%s.json" % code))
		var lobby: Dictionary = table["ui"]["lobby"]
		var numbered := true
		for i in range(seats):
			var number := str(i + 1)
			numbered = numbered and str(lobby["raise_hand"]["p%d" % (i + 1)]).contains(number)
			numbered = numbered and str(lobby["joined"]["p%d" % (i + 1)]).contains(number)
		_expect(numbered, "%s: every prompt and greeting names its player number" % code)
		_expect(str(lobby["player_name"]).contains("%d"), "%s: the seat name takes the number" % code)
		var short := true
		for key: String in ["ready", "full", "instruction", "waiting_sensor"]:
			short = short and str(lobby[key]).length() <= 70
		_expect(short, "%s: spoken lines stay short (70 characters or fewer)" % code)


## Player 1, then Player 2, and so on. Two players raising together both get
## seats. A player who leaves frees the seat after the grace time and the
## prompt goes back to it.
func _test_sequential_seating() -> void:
	_begin("seats fill one at a time and the prompt follows the lowest free seat")
	_reset_input(3)
	var lobby := _open_lobby()
	_step(1)
	lobby.call("refresh")

	_expect(_im.call("is_lobby_open"), "opening the lobby opens a lobby session")
	_expect(_im.call("is_multiplayer_enabled"), "the session turns multiplayer on")
	_expect(_im.call("is_accepting_joins"), "the session opens the join gate")
	_expect_int(lobby.call("get_seat_cards").size(), 3, "one seat card per seat")
	_expect_int(lobby.call("get_prompt_slot"), 0, "the lobby asks for Player 1 first")
	_expect(not lobby.call("is_start_enabled"), "Start waits for a seated player")
	_expect(lobby.call("get_prompt_key") == "ui.lobby.raise_hand.p1", "the prompt reads Player 1")
	_expect_spoken(lobby, [&"lobby_intro", &"lobby_raise_p1"], "the lobby greets, then asks Player 1")
	var card := lobby.call("get_seat_cards")[0] as Control
	_expect(_card_text(card, "Badge/Text") == "P1", "seat 1 wears a P1 badge")
	_expect(_card_text(card, "Name") == _word("ui.lobby.player_name") % 1, "seat 1 is named")
	_expect(_card_text(card, "StateRow/State") == _word("ui.lobby.seat_free"), "a free seat says so")

	# Player 1 raises a hand and holds it.
	_bodies[1] = _body(1, -0.8, true)
	_step_for(JOIN_MS)
	lobby.call("refresh")
	_expect(_seat_taken(0), "Player 1 is seated")
	_expect_int(lobby.call("get_prompt_slot"), 1, "the prompt moves on to Player 2")
	_expect(lobby.call("is_start_enabled"), "Start opens once one player is seated")
	_expect_spoken(lobby, [&"lobby_joined_p1", &"lobby_ready", &"lobby_raise_p2"],
		"Player 1 is greeted, told about Start once, then Player 2 is asked")
	_expect(_card_text(card, "StateRow/State") == _word("ui.lobby.seat_joined"), "seat 1 shows joined")
	var pointers: Array = _im.call("get_pointer_ids")
	_expect(not pointers.has(&"left") and not pointers.is_empty(), "the seated player gets a pointer (%s)" % [pointers])

	# Player 1 lowers the hand. Two more raise at the same moment.
	_bodies[1] = _body(1, -0.8, false)
	_bodies[2] = _body(2, 0.0, true)
	_bodies[3] = _body(3, 0.8, true)
	_step_for(JOIN_MS)
	lobby.call("refresh")
	_expect(_seat_taken(1) and _seat_taken(2), "two players raising together both get seats")
	_expect_int(lobby.call("get_prompt_slot"), -1, "every seat taken leaves no prompt")
	_expect(lobby.call("get_prompt_key") == "ui.lobby.full", "a full lobby says everyone is here")
	_expect_spoken(lobby, [&"lobby_joined_p2", &"lobby_joined_p3", &"lobby_full"],
		"both are greeted in seat order, then the full line")

	# Player 1 walks away: reserved during the grace time, then freed.
	_bodies.erase(1)
	_step_for(300)
	lobby.call("refresh")
	_expect(_card_text(card, "StateRow/State") == _word("ui.lobby.seat_lost"), "a briefly missing player's seat asks them back")
	_expect_int(lobby.call("get_prompt_slot"), -1, "a lost seat stays reserved")
	_step_for(LEAVE_MS)
	lobby.call("refresh")
	_expect(not _seat_taken(0), "after the grace time the seat is free")
	_expect_int(lobby.call("get_prompt_slot"), 0, "the prompt goes back to Player 1")
	_expect_spoken(lobby, [&"lobby_raise_p1"], "a newer prompt replaces the old one")
	_expect(lobby.call("is_start_enabled"), "Start stays open while anyone is seated")

	# A spectator standing still never takes a seat.
	_bodies[4] = _body(4, 1.6, false)
	_step_for(JOIN_MS)
	lobby.call("refresh")
	_expect(not _seat_taken(0), "a body without a raised hand stays a spectator")
	_bodies.erase(4)

	lobby.queue_free()
	await process_frame
	_expect(not _im.call("is_lobby_open"), "leaving the scene closes the session")
	_expect_int(_occupied(), 2, "leaving the scene keeps the seats, like Start")
	_im.call("close_lobby_session", false)


func _test_start_keeps_seats_and_back_frees_them(multiplayer_before: bool) -> void:
	_begin("Start keeps the seats; Back frees them and restores multiplayer")
	_sm.call("register_scene", &"energy_slice", MISSING_SCENE)
	# The lobby was opened from Energy Slice, so Start and Back return there.
	_sm.call("set_return_target", &"energy_slice")
	_reset_input(2)
	_im.call("set_multiplayer_enabled", multiplayer_before)

	var lobby := _open_lobby()
	_step(1)
	lobby.call("refresh")
	var start := _tile(lobby, &"lobby_start")
	var back := _tile(lobby, &"lobby_back")
	_expect(start != null and back != null, "the lobby has Start and Back tiles")
	if start == null or back == null:
		return
	_expect(start.get("kind") == 2 and back.get("kind") == 1, "Start is the primary tile, Back a nav tile")
	start.emit_signal(&"activated")
	_expect(_im.call("is_lobby_open"), "Start does nothing with nobody seated")

	_bodies[1] = _body(1, -0.5, true)
	_step_for(JOIN_MS)
	lobby.call("refresh")
	_unavailable.clear()
	_closed.clear()
	start.emit_signal(&"activated")
	_expect(not _im.call("is_lobby_open"), "Start closes the session")
	_expect(_closed == [true], "Start emits closed(true) once (%s)" % [_closed])
	_expect(_unavailable.has(&"energy_slice"), "Start goes to Energy Slice")
	_expect_int(_occupied(), 1, "Start keeps the seats")
	_expect(_im.call("is_multiplayer_enabled"), "Start leaves multiplayer on")
	_expect(not _im.call("is_accepting_joins"), "Start closes the join gate")
	_expect(_im.call("is_together_active"), "the seated player plays together")
	lobby.queue_free()
	await process_frame

	# Reopening keeps the seats and greets nobody twice.
	lobby = _open_lobby()
	_step(1)
	lobby.call("refresh")
	_expect(_seat_taken(0), "reopening the lobby keeps the seats")
	_expect_spoken(lobby, [&"lobby_intro", &"lobby_raise_p2"], "a kept seat is not greeted again")

	_unavailable.clear()
	_closed.clear()
	lobby.call("_on_back")
	_expect(_closed == [false], "Back emits closed(false) once (%s)" % [_closed])
	_expect(not _im.call("is_lobby_open"), "Back closes the session")
	_expect(_unavailable.has(&"energy_slice"), "Back goes to Energy Slice")
	_expect_int(_occupied(), 0, "Back frees every seat")
	_expect(_im.call("is_multiplayer_enabled") == multiplayer_before, "Back puts multiplayer back the way it was")
	var pointers: Array = _im.call("get_pointer_ids")
	_expect(pointers == [&"left", &"right"], "with no seats the menus use both hands again (%s)" % [pointers])
	_expect(_config_text() == _config_before, "the lobby never writes user://bridge.cfg")
	lobby.queue_free()
	await process_frame
	_sm.call("register_scene", &"energy_slice", ENERGY_SLICE_SCENE)


func _test_waiting_and_mouse() -> void:
	_begin("the lobby waits for a starting sensor and explains the mouse")
	_reset_input(2)
	var lobby := _open_lobby()
	_step(1)
	lobby.call("refresh")
	var hint := lobby.get_node(^"Layout/Body/Main/Prompt/Row/Texts/Hint") as Label
	var badge := lobby.get_node(^"Layout/Body/Main/Prompt/Row/Badge") as Control

	var saved_active: Variant = _im.get("_active")
	_im.set("_active", null)
	lobby.call("refresh")
	_expect(lobby.call("is_waiting_for_sensor"), "no live source reads as waiting")
	_expect(lobby.call("get_prompt_key") == "ui.lobby.waiting_sensor", "the prompt says the camera is getting ready")
	_expect(not badge.visible, "no player badge while waiting")
	_expect(lobby.call("get_last_spoken").is_empty(), "nothing is asked of a player who cannot join yet")
	_im.set("_active", saved_active)
	lobby.call("refresh")
	_expect(not lobby.call("is_waiting_for_sensor"), "a live source ends the wait")
	_expect_spoken(lobby, [&"lobby_raise_p1"], "the prompt is spoken once the sensor is back")
	_expect(badge.visible and _card_text(badge, "Text") == "P1", "the prompt wears the seat's badge")

	var mouse: bool = _im.call("get_active_source") == &"mouse_keyboard"
	_expect(not mouse or hint.text.contains(_word("ui.lobby.mouse_hint")),
		"with the mouse the hint says how to raise a hand")
	lobby.call("_on_back")
	lobby.queue_free()
	await process_frame


## A raised mouse hand sits in the top 7% of the window, so no tile may sit in
## the top 15%. Tiles keep the 280 px floor and every card stays on screen.
func _test_layout_keeps_the_top_clear() -> void:
	_begin("no tile in the top 15% and every card on screen")
	for count in [6, 2, 1]:
		_reset_input(count)
		var lobby := _open_lobby()
		_step(1)
		lobby.call("refresh")
		for screen in [Vector2(1920, 1080), Vector2(1920, 1440), Vector2(2560, 1080)]:
			lobby.set_anchors_preset(Control.PRESET_TOP_LEFT)
			lobby.position = Vector2.ZERO
			lobby.size = screen
			await process_frame
			await process_frame
			var label := "%d seats at %dx%d" % [count, screen.x, screen.y]
			var bounds := Rect2(Vector2.ZERO, screen).grow(1.0)
			for id: StringName in [&"lobby_start", &"lobby_back"]:
				var tile := _tile(lobby, id)
				var rect := tile.get_global_rect()
				_expect(rect.position.y >= screen.y * 0.15, "%s: %s starts below the top 15%%" % [label, id])
				_expect(rect.size.x >= 280.0 and rect.size.y >= 280.0, "%s: %s keeps the 280 px floor" % [label, id])
				_expect(bounds.encloses(rect), "%s: %s is on screen" % [label, id])
			var inside := true
			for card: Control in lobby.call("get_seat_cards"):
				inside = inside and bounds.encloses(card.get_global_rect())
			_expect(inside, "%s: every seat card is on screen" % label)
		lobby.call("_on_back")
		lobby.queue_free()
		await process_frame


func _test_energy_slice_title() -> void:
	_begin("Energy Slice's title offers Play together; single player is unchanged")
	_reset_input(2)
	_im.call("set_multiplayer_enabled", false)
	var pointers: Array = _im.call("get_pointer_ids")
	_expect(pointers == [&"left", &"right"], "single player menus use both hands")

	var game := (load(ENERGY_SLICE_SCENE) as PackedScene).instantiate() as Control
	root.add_child(game)
	await process_frame
	await process_frame
	var together := game.find_child("TogetherButton", true, false) as Button
	_expect(together != null, "the title overlay has a Play together button")
	_expect(together != null and together.text == _word("ui.energy_slice.together"), "it is labelled")
	var buttons: Array[Button] = []
	game.call("_collect_buttons", game.get("_overlay"), buttons)
	_expect(buttons.size() == 4 and buttons[0].text == _word("ui.energy_slice.start"), "Start stays the first button")
	var games := game.find_child("GamesButton", true, false) as Button
	_expect(games != null and games.text == _word("ui.minigame.games"), "the title overlay has a Games button")
	_expect(game.get("_player_cursors") == null, "no player cursors without seated players")
	var order: Array = game.call("_hand_order")
	_expect(order.size() == 2 and order.has(&"left") and order.has(&"right"), "dwell order is both hands")

	_sm.call("register_scene", &"lobby", MISSING_SCENE)
	_unavailable.clear()
	if together != null:
		together.pressed.emit()
	_expect(_unavailable.has(&"lobby"), "Play together opens the lobby")
	_sm.call("register_scene", &"lobby", LOBBY_SCENE)

	game.call("_show_overlay", "t", "b", "s", Callable(game, "_start_game"))
	_expect((game.get("_overlay") as Node).find_child("TogetherButton", true, false) == null,
		"other overlays keep Start and Settings only")

	# The title card still fits small windows with the extra button.
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for code in LOCALES:
		root.get_node(^"LocalizationManager").call("set_locale", code)
		for screen in [Vector2(1920, 1080), Vector2(800, 600), Vector2(640, 480)]:
			game.size = screen
			game.call("_show_title")
			await process_frame
			await process_frame
			var card: Control = null
			for panel: Node in (game.get("_overlay") as Node).find_children("*", "PanelContainer", true, false):
				card = panel as Control
				break
			var fits := card != null and Rect2(Vector2.ZERO, screen).grow(1.0).encloses(card.get_global_rect())
			_expect(fits, "%s %dx%d: the title card fits" % [code, screen.x, screen.y])
	root.get_node(^"LocalizationManager").call("set_locale", "en")

	# Seated players keep their own cursors from the menu into shared play.
	_im.call("set_multiplayer_enabled", true)
	_im.call("set_accepting_joins", true)
	_bodies[1] = _body(1, -0.5, true)
	_step_for(JOIN_MS)
	_im.call("set_accepting_joins", false)
	game.call("_show_title")
	await process_frame
	_expect(game.get("_player_cursors") != null, "seated players' cursors show over the title")
	var seat_pointers: Array = _im.call("get_pointer_ids")
	order = game.call("_hand_order")
	_expect(order == seat_pointers, "dwell runs on the seated pointers (%s)" % [order])
	_im.call("set_accepting_joins", true)
	_bodies[2] = _body(2, 0.5, true)
	_step_for(JOIN_MS)
	_im.call("set_accepting_joins", false)
	var both: Array = _im.call("get_pointer_ids")
	_expect(game.call("_dwell_hands") == both, "over a menu every seated player can press (%s)" % [both])
	game.call("_close_overlay")
	await process_frame
	_expect(game.get("_player_cursors") != null, "the player cursors stay when the menu closes")
	var lead_pointers: Array = game.call("_dwell_hands")
	_expect(lead_pointers.size() == 1 and int(_im.call("get_pointer_slot", lead_pointers[0])) == 0,
		"during play only the lead can press pause (%s)" % [lead_pointers])
	# A mouse override takes the left/right pointers while the seats stay taken, so the lead slot names no pointer.
	var handoff: Object = _im.get("_handoff")
	var saved_control: StringName = handoff.get("state")
	_im.call("set_test_kinect_available", true)
	handoff.set("state", &"mouse")
	_im.call("_sync_pointers", true)
	var mouse_hands: Array = game.call("_dwell_hands")
	_expect(not bool(_im.call("is_together_active")) and mouse_hands.has(&"right"),
		"under a mouse override the mouse can still press pause (%s)" % [mouse_hands])
	_im.call("set_test_kinect_available", false)
	handoff.set("state", saved_control)
	_im.call("_sync_pointers", true)
	_im.call("set_multiplayer_enabled", false)
	await process_frame
	var alone: Array = game.call("_dwell_hands")
	_expect(alone.size() == 2 and alone.has(&"left") and alone.has(&"right"), "alone, both hands can press pause")

	_im.call("set_multiplayer_enabled", false)
	game.queue_free()
	await process_frame


## The lobby and calibration re-read their words on UTFKctHost's
## locale_changed, in the same call as the switch, before any frame runs.
func _test_language_switch_while_open() -> void:
	_begin("the lobby and calibration follow a language switch while open")
	var localization := root.get_node(^"LocalizationManager")
	localization.call("set_locale", "en")
	_reset_input(2)
	var lobby := _open_lobby()
	_step(1)
	lobby.call("refresh")
	var title := lobby.get("_title") as Label
	var english := title.text if title != null else ""
	var back := _tile(lobby, &"lobby_back")
	var back_title := back.get_node_or_null(^"Column/Title") as Label if back != null else null
	localization.call("set_locale", "de")
	_expect(title != null and title.text == _word("ui.lobby.title") and title.text != english,
		"the lobby title switches at once (%s)" % [title.text if title != null else "<none>"])
	_expect(back_title != null and back_title.text == _word("ui.lobby.back"),
		"and so do the tiles (%s)" % [back_title.text if back_title != null else "<none>"])
	_im.call("close_lobby_session", false)
	lobby.queue_free()
	await process_frame

	localization.call("set_locale", "en")
	var calibration := (load(CALIBRATION_SCENE) as PackedScene).instantiate()
	root.add_child(calibration)
	await process_frame
	var start_keys: Dictionary = calibration.get_script().get_script_constant_map()["START_KEYS"]
	var prompt := calibration.get("_prompt") as Label
	var skip := calibration.get("_skip") as Label
	var english_prompt := prompt.text if prompt != null else ""
	localization.call("set_locale", "de")
	_expect(prompt != null and prompt.text == _word(str(start_keys[&"right"])) and prompt.text != english_prompt,
		"the calibration prompt switches at once (%s)" % [prompt.text if prompt != null else "<none>"])
	_expect(skip != null and skip.text == _word("calibration.skip"),
		"and so does the skip line (%s)" % [skip.text if skip != null else "<none>"])
	root.get_node(^"UTFKctAccessibilityManager").call("cancel_calibration")
	calibration.queue_free()
	await process_frame
	localization.call("set_locale", "en")


## The real path: SceneManager._go changes scene, waits for scene_changed and
## connects the new screen, and the screen's own signal brings the player to
## the hub after calibration and back to the last minigame after the lobby.
func _test_scene_manager_routes_module_screens() -> void:
	_begin("SceneManager connects module screens it opens and follows their signals")
	var access := root.get_node(^"UTFKctAccessibilityManager")
	var saved_profile := (access.call("get_profile") as Resource).duplicate()
	var setting := "utfpr_kinect/storage/profile_path"
	var saved_path: Variant = ProjectSettings.get_setting(setting)
	ProjectSettings.set_setting(setting, ROUTE_SCRATCH + "/profile.cfg")
	_reset_input(2)

	_sm.call("open_calibration")
	var calibration := await _until_scene(CALIBRATION_SCENE)
	_expect(calibration != null, "open_calibration shows calibration")
	if calibration != null:
		_expect(calibration.get_signal_connection_list(&"finished").size() == 1,
			"SceneManager connected finished once")
		calibration.call("_skip_calibration")
		_expect(await _until_scene(HUB_SCENE) != null, "finishing calibration opens the hub")
		_expect(_sm.call("get_current_scene_id") == &"hub", "SceneManager records hub")

	_sm.call("open_minigame", &"energy_slice")
	_expect(await _until_scene(ENERGY_SLICE_SCENE) != null, "the hub route opens Energy Slice")
	_expect(_sm.call("get_return_target") == &"energy_slice", "Energy Slice becomes the return target")
	_sm.call("open_lobby")
	var lobby := await _until_scene(LOBBY_SCENE)
	_expect(lobby != null, "open_lobby shows the lobby")
	if lobby != null:
		_expect(lobby.get_signal_connection_list(&"closed").size() == 1, "SceneManager connected closed once")
		lobby.call("_on_back")
		_expect(await _until_scene(ENERGY_SLICE_SCENE) != null, "Back from the lobby returns to Energy Slice")

	unload_current_scene()
	await process_frame
	ProjectSettings.set_setting(setting, saved_path)
	access.call("set_profile", saved_profile)
	for file_name in DirAccess.get_files_at(ROUTE_SCRATCH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/%s" % [ROUTE_SCRATCH, file_name]))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ROUTE_SCRATCH))


## The current scene once it is [param path] and SceneManager has had a frame
## to connect it, or null after two seconds of frames.
func _until_scene(path: String) -> Node:
	for i in 120:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and current_scene.is_node_ready():
			await process_frame
			return current_scene
	return null


## Wired the way SceneManager wires the real scene, plus a record of every
## closed(start) the lobby emits.
func _open_lobby() -> Control:
	var lobby := (load(LOBBY_SCENE) as PackedScene).instantiate() as Control
	root.add_child(lobby)
	_sm.call("connect_screen", lobby)
	lobby.connect(&"closed", func(start: bool) -> void: _closed.append(start))
	return lobby


func _reset_input(seats: int) -> void:
	_bodies.clear()
	_im.call("set_test_clock", _clock)
	_im.call("set_test_bodies", [])
	_im.call("set_max_players", seats)
	_im.get("_roster").call("reset", _clock)


## One synthetic body, as addons/utfpr_kinect/tests/test_multiplayer.gd builds them.
func _body(id: int, x: float, raised: bool) -> UTFKctPlayerInputState:
	var s := UTFKctPlayerInputState.new()
	s.player_tracked = true
	s.body_id = id
	var z := 2.2
	var t := UTFKctGenericJoint.Tracking.TRACKED
	s.set_joint(UTFKctGenericJoint.Id.HEAD, UTFKctJointData.create(Vector3(x, 0.60, z), t))
	s.set_joint(UTFKctGenericJoint.Id.TORSO, UTFKctJointData.create(Vector3(x, 0.20, z), t))
	s.set_joint(UTFKctGenericJoint.Id.HIP_CENTER, UTFKctJointData.create(Vector3(x, 0.0, z), t))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(Vector3(x - 0.18, 0.45, z), t))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(Vector3(x + 0.18, 0.45, z), t))
	s.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(Vector3(x - 0.25, 0.10, z - 0.2), t))
	var hand_y := 0.80 if raised else 0.10
	s.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(Vector3(x + 0.25, hand_y, z - 0.2), t))
	return s


func _step(frames: int) -> void:
	for i in range(frames):
		_clock += FRAME_MS
		_im.call("set_test_clock", _clock)
		_im.call("set_test_bodies", _bodies.values())
		_im.call("step_roster_for_test", FRAME_MS / 1000.0)


func _step_for(ms: int) -> void:
	_step(ceili(float(ms) / FRAME_MS))


func _seat_taken(index: int) -> bool:
	var slot: Variant = _im.get("_roster").call("get_slot", index)
	return slot != null and slot.call("is_occupied")


func _occupied() -> int:
	return int(_im.get("_roster").call("occupied_count"))


func _tile(lobby: Node, id: StringName) -> Control:
	return lobby.find_child("Tile_%s" % String(id), true, false) as Control


func _card_text(card: Node, path: String) -> String:
	var label := card.get_node_or_null(NodePath("Column/" + path)) as Label
	if label == null:
		label = card.get_node_or_null(NodePath(path)) as Label
	return label.text if label != null else ""


func _word(key: String) -> String:
	return str(root.get_node(^"LocalizationManager").call("text", key))


func _config_path() -> String:
	return str(_im.call("_multiplayer_config_path"))


func _config_text() -> String:
	return FileAccess.get_file_as_string(_config_path()) if FileAccess.file_exists(_config_path()) else ""


func _backup_config() -> void:
	_config_existed = FileAccess.file_exists(_config_path())
	_config_before = _config_text()
	_settings_before = FileAccess.get_file_as_bytes(SETTINGS_PATH) if FileAccess.file_exists(SETTINGS_PATH) else null


func _restore_config() -> void:
	if _config_existed:
		var file := FileAccess.open(_config_path(), FileAccess.WRITE)
		if file != null:
			file.store_string(_config_before)
			file.close()
	elif FileAccess.file_exists(_config_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_config_path()))
	if _settings_before != null:
		var settings := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
		if settings != null:
			settings.store_buffer(_settings_before)
			settings.close()
	elif FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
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


func _expect_spoken(lobby: Node, ids: Array, description: String) -> void:
	var spoken: Array = lobby.call("get_last_spoken")
	_expect(spoken == ids, "%s (%s)" % [description, spoken])
