## Headless checks for the minigame registry, the hub and the routes around it.
##
##     godot --headless --path . -s tests/test_hub.gd
##
## Exits 0 when everything passes, 1 otherwise.
## Nothing that names an autoload is referenced at compile time: the autoloads exist only from the first process frame.
extends SceneTree

const Minigames = preload("res://data/minigames.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const HUB_SCENE := "res://scenes/hub.tscn"
const ENERGY_SLICE_SCENE := "res://scenes/minigames/energy_slice.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
const LOBBY_SCENE := "res://addons/utfpr_kinect/ui/lobby.tscn"
const MISSING_SCENE := "res://tests/__no_such_scene__.tscn"

var _sm: Node
var _unavailable: Array = []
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
	_sm.connect(&"scene_unavailable", func(id: StringName, _path: String) -> void: _unavailable.append(id))
	print("")
	print("=== Game hub tests ===")
	print("")

	_test_registry()
	await _test_hub_tiles()
	await _test_hub_fits()
	await _test_credits_screen()
	await _test_hub_fits_with_dyslexia_font()
	await _test_settings_refit_when_font_changes()
	await _test_title_card_fits_with_dyslexia_font()
	await _test_best_score_on_tiles()
	await _test_tile_hold_opens_game()
	_test_return_targets()
	await _test_settings_and_games_button_routes()
	await _test_real_route_records_return_target()
	await _test_scene_change_stops_speech_and_picks_music()
	_test_scores_per_minigame()
	await _test_shell_helpers()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_registry() -> void:
	_begin("the registry lists games in hub order and drops missing scenes")
	_expect(Minigames.ALL.size() == 6, "six minigames are registered")
	_expect(Minigames.ALL[0]["id"] == &"energy_slice", "Energy Slice comes first")
	var fake: Array[Dictionary] = [
		Minigames.ALL[0],
		{"id": &"not_here", "scene": MISSING_SCENE, "icon": ""},
	]
	var kept: Array[Dictionary] = Minigames.filter_available(fake)
	_expect(kept.size() == 1 and kept[0]["id"] == &"energy_slice", "a missing scene is filtered out")
	_expect(str(kept[0]["title_key"]) == "ui.energy_slice.title"
		and str(kept[0]["tagline_key"]) == "ui.energy_slice.tagline", "title and tagline keys follow the id")
	var all_exist := true
	for entry: Dictionary in Minigames.available():
		all_exist = all_exist and ResourceLoader.exists(str(entry["scene"]))
		all_exist = all_exist and ResourceLoader.exists(str(entry["icon"]))
	_expect(all_exist, "every listed game has its scene and icon")
	_expect(Minigames.scene_path(&"energy_slice") == ENERGY_SLICE_SCENE, "scene_path finds Energy Slice")
	_expect(Minigames.scene_path(&"nope").is_empty() and not Minigames.is_registered(&"nope"), "an unknown id has no scene")
	var keyed := true
	for entry: Dictionary in Minigames.ALL:
		keyed = keyed and ResourceLoader.exists(str(entry["icon"]))
	_expect(keyed, "every registered icon exists")


func _test_hub_tiles() -> void:
	_begin("the hub builds one tile per available game, plus Play together, Settings and Credits")
	var hub := _open_hub()
	await process_frame
	var tiles: Dictionary = hub.call("get_tiles")
	var available := Minigames.available()
	var games := 0
	for id: StringName in tiles:
		if String(id).begins_with("hub_game_"):
			games += 1
	_expect(games == available.size(), "one game tile per available game (%d of %d)" % [games, available.size()])
	_expect(tiles.has(&"hub_together") and tiles.has(&"hub_settings") and tiles.has(&"hub_credits"),
		"Play together, Settings and Credits tiles exist")
	var lm := root.get_node(^"LocalizationManager")
	for entry: Dictionary in available:
		var tile: Node = tiles.get(StringName("hub_game_" + String(entry["id"])))
		var title := tile.get_node_or_null(^"Column/Title") as Label if tile != null else null
		var tagline := tile.get_node_or_null(^"Column/Tagline") as Label if tile != null else null
		var icon := tile.get_node_or_null(^"Column/Icon") as TextureRect if tile != null else null
		_expect(title != null and title.text == str(lm.call("text", entry["title_key"])),
			"%s shows its title" % entry["id"])
		_expect(tagline != null and not tagline.text.is_empty() and tagline.text != str(entry["tagline_key"]),
			"%s shows its tagline" % entry["id"])
		_expect(icon != null and icon.texture != null, "%s shows its icon" % entry["id"])
	var heading := hub.get_node_or_null(^"Content/Layout/Column/Header/Titles/Title") as Label
	_expect(heading != null and heading.text == str(lm.call("text", "ui.hub.title")), "the hub has its heading")
	lm.call("set_locale", "de")
	_expect(heading != null and heading.text == str(lm.call("text", "ui.hub.title")), "the heading follows a language switch")
	lm.call("set_locale", "en")
	hub.queue_free()
	await process_frame


func _test_hub_fits() -> void:
	_begin("every hub tile is on screen and below the top 15%")
	var hub := _open_hub()
	hub.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for screen in [Vector2(1920, 1080), Vector2(800, 600), Vector2(640, 480), Vector2(2560, 1080)]:
		hub.position = Vector2.ZERO
		hub.size = screen
		await process_frame
		await process_frame
		var bounds := Rect2(Vector2.ZERO, screen).grow(1.0)
		var tiles: Dictionary = hub.call("get_tiles")
		var inside := true
		var below := true
		for id: StringName in tiles:
			var rect := (tiles[id] as Control).get_global_rect()
			inside = inside and bounds.encloses(rect)
			below = below and rect.position.y >= screen.y * 0.15
		_expect(inside, "%dx%d: every tile is on screen" % [screen.x, screen.y])
		_expect(below, "%dx%d: no tile in the top 15%%" % [screen.x, screen.y])
	hub.queue_free()
	await process_frame


func _test_credits_screen() -> void:
	_begin("the credits name the students, UTFPR, Kenney and every sound author, and fit the window")
	var credits: Control = (load("res://scenes/credits.tscn") as PackedScene).instantiate()
	root.add_child(credits)
	for screen: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(800, 600)]:
		credits.set_anchors_preset(Control.PRESET_TOP_LEFT)
		credits.size = screen
		for i in 8:
			await process_frame
		var back: Control = credits.find_child("Back", true, false)
		var rect: Rect2 = back.get_global_rect()
		_expect(Rect2(Vector2.ZERO, screen).encloses(rect.grow(-1.0)), "%dx%d: the back tile is on screen" % [screen.x, screen.y])
	var logo := credits.find_child("Logo", true, false) as TextureRect
	_expect(logo != null and logo.texture != null, "the UTFPR logo is shown")
	var names: Array[String] = []
	for label: Node in credits.find_children("Student_*", "Label", true, false):
		names.append((label as Label).text)
	_expect(names == ["Lucas Ribeiro de Carvalho", "João K.", "Lucas Stadler"], "the three students are named, in order (%s)" % [names])
	var authors := credits.find_child("Authors", true, false)
	_expect(authors != null and authors.get_child_count() == credits.SOUND_AUTHORS.size(), "every sound author has a line")
	var tracks := credits.find_child("Tracks", true, false)
	_expect(tracks != null and tracks.get_child_count() == credits.MUSIC.size() * 3, "every track has its title, author and license")
	if tracks != null and tracks.get_child_count() == 15:
		_expect((tracks.get_child(0) as Label).text == "Eye of the Storm", "the first track is named")
		_expect((tracks.get_child(13) as Label).text.contains("wrathgames.com/blog"), "Happy Land carries the credit its author asks for")
		_expect((tracks.get_child(14) as Label).text == "CC BY 3.0", "and its license")
	credits.queue_free()
	await process_frame


func _test_settings_refit_when_font_changes() -> void:
	_begin("turning the dyslexia font on while settings is open keeps the page on screen")
	var settings: Node = (load("res://scenes/settings.tscn") as PackedScene).instantiate()
	root.add_child(settings)
	await process_frame
	var panel: Control = settings.get_node("Panel")
	var layout: Control = panel.get("_layout")
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2.ZERO
	panel.size = Vector2(1920, 1080)
	panel.call("_show_page", 2)
	for i in 8:
		await process_frame
	var plain_fit := float(panel.get("_layout_fit"))
	GameFonts.apply(true)
	for i in 8:
		await process_frame
	_expect(float(panel.get("_layout_fit")) < plain_fit, "the page scales down for the wider font")
	_expect(layout.position.y >= 0.0, "the top of the page is on screen")
	_expect(layout.get_global_rect().end.y <= panel.size.y + 1.0, "the bottom of the page is on screen")
	GameFonts.apply(false)
	for i in 8:
		await process_frame
	_expect(is_equal_approx(float(panel.get("_layout_fit")), plain_fit), "the page returns to its size with the plain font")
	settings.queue_free()
	await process_frame


func _test_title_card_fits_with_dyslexia_font() -> void:
	_begin("with the dyslexia font on, Traffic's longest instructions still fit the title card")
	GameFonts.apply(true)
	var lm := root.get_node(^"LocalizationManager")
	lm.call("set_locale", "pt-br")
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var difficulty := settings.difficulty
	settings.difficulty = 2
	var game: Control = (load("res://scenes/minigames/traffic.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	game.position = Vector2.ZERO
	game.size = Vector2(1920, 1080)
	for i in 8:
		await process_frame
	var card := game.find_child("Card", true, false) as Control
	_expect(card != null and card.get_combined_minimum_size().y <= game.size.y, "the card is no taller than the window")
	_expect(card != null and card.modulate.a == 1.0, "the card shows once it fits")
	game.queue_free()
	await process_frame
	settings.difficulty = difficulty
	lm.call("set_locale", "en")
	GameFonts.apply(false)


func _test_hub_fits_with_dyslexia_font() -> void:
	_begin("with the dyslexia font on, every hub tile is still on screen and below the top 15%")
	GameFonts.apply(true)
	var hub := _open_hub()
	hub.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for screen in [Vector2(1920, 1080), Vector2(800, 600)]:
		hub.position = Vector2.ZERO
		hub.size = screen
		# The hub shrinks itself over a few frames once the wrapped text has a height.
		for i in 8:
			await process_frame
		var bounds := Rect2(Vector2.ZERO, screen).grow(1.0)
		var tiles: Dictionary = hub.call("get_tiles")
		var inside := true
		var below := true
		for id: StringName in tiles:
			var rect := (tiles[id] as Control).get_global_rect()
			inside = inside and bounds.encloses(rect)
			below = below and rect.position.y >= screen.y * 0.15
		_expect(inside, "%dx%d: every tile is on screen" % [screen.x, screen.y])
		_expect(below, "%dx%d: no tile in the top 15%%" % [screen.x, screen.y])
	hub.queue_free()
	await process_frame
	GameFonts.apply(false)


func _test_best_score_on_tiles() -> void:
	_begin("a game tile shows the session's best score once a round is played")
	var hub := _open_hub()
	await process_frame
	var tile: Node = (hub.call("get_tiles") as Dictionary).get(&"hub_game_sort_it")
	var best := tile.get_node_or_null(^"Column/Best") as Label if tile != null else null
	_expect(best != null and not best.visible, "no best score before the first round")
	hub.queue_free()
	await process_frame
	root.get_node(^"GameManager").call("finish_round", 42, &"sort_it")
	hub = _open_hub()
	await process_frame
	tile = (hub.call("get_tiles") as Dictionary).get(&"hub_game_sort_it")
	best = tile.get_node_or_null(^"Column/Best") as Label if tile != null else null
	_expect(best != null and best.visible and best.text.contains("42"),
		"the best score shows after a round (%s)" % (best.text if best != null else ""))
	hub.queue_free()
	await process_frame


func _test_tile_hold_opens_game() -> void:
	_begin("a completed hold on a tile opens what it shows")
	var im := root.get_node(^"UTFKctInputManager")
	var hub := _open_hub()
	await process_frame
	var tiles: Dictionary = hub.call("get_tiles")
	var cases := [
		[&"hub_game_energy_slice", &"energy_slice"],
		[&"hub_together", &"lobby"],
		[&"hub_settings", &"settings"],
	]
	for pair: Array in cases:
		_sm.call("register_scene", pair[1], MISSING_SCENE)
		var tile: Node = tiles.get(pair[0])
		_unavailable.clear()
		if tile != null:
			tile.set("_armed", true)
			im.emit_signal(&"hand_dwell_completed", &"right", pair[0])
		_expect(_unavailable == [pair[1]], "holding %s opens %s (%s)" % [pair[0], pair[1], _unavailable])
	_sm.call("register_scene", &"energy_slice", ENERGY_SLICE_SCENE)
	_sm.call("register_scene", &"lobby", LOBBY_SCENE)
	_sm.call("register_scene", &"settings", SETTINGS_SCENE)
	hub.queue_free()
	await process_frame


func _test_return_targets() -> void:
	_begin("Settings and the lobby return to the hub or the last minigame")
	_sm.call("register_scene", &"energy_slice", MISSING_SCENE)
	_sm.call("register_scene", &"hub", MISSING_SCENE)
	_sm.call("set_return_target", &"energy_slice")
	_expect(_sm.call("get_return_target") == &"energy_slice", "a minigame can be the return target")
	_unavailable.clear()
	_sm.call("open_return_target")
	_expect(_unavailable == [&"energy_slice"], "the return route opens that minigame (%s)" % [_unavailable])
	_sm.call("set_return_target", &"not_a_game")
	_expect(_sm.call("get_return_target") == &"energy_slice", "an unknown id is not taken as a return target")
	_sm.call("set_return_target", &"hub")
	_unavailable.clear()
	_sm.call("open_return_target")
	_expect(_unavailable == [&"hub"], "the hub can be the return target (%s)" % [_unavailable])
	_unavailable.clear()
	_sm.call("open_minigame", &"not_a_game")
	_expect(_unavailable == [&"not_a_game"], "an unknown minigame is reported, not opened")
	_unavailable.clear()
	_sm.call("_on_lobby_closed", true)
	_expect(_unavailable == [&"hub"], "the lobby's Start goes to the return target")
	_unavailable.clear()
	_sm.call("_on_calibration_finished", false)
	_expect(_unavailable == [&"hub"], "finishing calibration opens the hub")
	_sm.call("register_scene", &"energy_slice", ENERGY_SLICE_SCENE)
	_sm.call("register_scene", &"hub", HUB_SCENE)


func _test_settings_and_games_button_routes() -> void:
	_begin("the settings screen and the Games button route through SceneManager")
	_sm.call("register_scene", &"energy_slice", MISSING_SCENE)
	_sm.call("set_return_target", &"energy_slice")
	var settings := (load(SETTINGS_SCENE) as PackedScene).instantiate()
	root.add_child(settings)
	await process_frame
	_unavailable.clear()
	settings.call("_on_panel_closed")
	_expect(_unavailable == [&"energy_slice"], "closing settings returns to the last minigame (%s)" % [_unavailable])
	settings.queue_free()
	_sm.call("register_scene", &"energy_slice", ENERGY_SLICE_SCENE)
	_sm.call("set_return_target", &"hub")

	var game := (load(ENERGY_SLICE_SCENE) as PackedScene).instantiate() as Control
	root.add_child(game)
	await process_frame
	_sm.call("register_scene", &"hub", MISSING_SCENE)
	for state in ["title", "pause", "game over"]:
		if state == "pause":
			game.call("_start_game")
			game.call("_toggle_pause")
		elif state == "game over":
			game.call("_toggle_pause")
			game.call("_finish_round", 7)
		var button := (game.get("_overlay") as Node).find_child("GamesButton", true, false) as Button
		_unavailable.clear()
		if button != null:
			button.pressed.emit()
		_expect(button != null and _unavailable == [&"hub"], "the %s overlay's Games button opens the hub" % state)
	_sm.call("register_scene", &"hub", HUB_SCENE)
	game.queue_free()
	await process_frame


func _test_real_route_records_return_target() -> void:
	_begin("opening a minigame or the hub for real records the return target")
	_sm.call("open_minigame", &"energy_slice")
	_expect(await _until_scene(ENERGY_SLICE_SCENE) != null, "open_minigame shows Energy Slice")
	_expect(_sm.call("get_return_target") == &"energy_slice", "Energy Slice is the return target")
	_sm.call("open_hub")
	_expect(await _until_scene(HUB_SCENE) != null, "open_hub shows the hub")
	_expect(_sm.call("get_return_target") == &"hub" and _sm.call("get_current_scene_id") == &"hub",
		"the hub is the return target and the current scene")
	unload_current_scene()
	await process_frame


func _test_scene_change_stops_speech_and_picks_music() -> void:
	_begin("a scene change stops narration and picks the music")
	var audio := root.get_node(^"AudioManager")
	audio.get("_narration_queue").append(&"calibrate_left")
	_sm.call("open_minigame", &"traffic")
	await scene_changed
	_expect(audio.call("queued_narration_count") == 0, "a line still queued does not reach the next screen")
	_expect(audio.call("music_id") == &"traffic", "a game plays its own track")
	_sm.call("open_settings")
	await scene_changed
	_expect(audio.call("music_id") == &"traffic", "settings keeps the game's track")
	_sm.call("open_credits")
	await scene_changed
	_expect(audio.call("music_id") == &"menu", "credits plays the menu track")
	_sm.call("open_hub")
	await scene_changed
	_expect(audio.call("music_id") == &"menu", "and the hub carries on with it")


func _test_scores_per_minigame() -> void:
	_begin("GameManager keeps scores per minigame")
	var gm := root.get_node(^"GameManager")
	var before: Dictionary = gm.call("get_scores", &"sort_it")
	gm.call("finish_round", 40, &"sort_it")
	gm.call("finish_round", 25, &"sort_it")
	var after: Dictionary = gm.call("get_scores", &"sort_it")
	_expect(int(after["rounds"]) == int(before["rounds"]) + 2 and int(after["last"]) == 25
		and int(after["best"]) >= 40, "rounds, last and best are tracked (%s)" % [after])
	var slice_before: Dictionary = gm.call("get_scores", &"energy_slice")
	gm.call("finish_round", 3, &"energy_slice")
	_expect(int((gm.call("get_scores", &"energy_slice") as Dictionary)["rounds"]) == int(slice_before["rounds"]) + 1,
		"each game's rounds count separately")
	var rows: Dictionary = gm.call("_overlay_rows")
	_expect(rows.has("sort_it") and rows.has("energy_slice"), "the debug overlay shows each game's scores")


## The shared claim step, seat count, reduced motion and model loader that every minigame builds on.
func _test_shell_helpers() -> void:
	_begin("the shell's shared helpers")
	var im := root.get_node(^"UTFKctInputManager")
	var game := (load(ENERGY_SLICE_SCENE) as PackedScene).instantiate() as Control
	root.add_child(game)
	await process_frame
	game.call("_close_overlay")
	im.set("_tracked", true)
	_expect(im.call("is_hand_pointing", &"right"), "the right hand points for the claim checks")
	game.call("_claim_game_target", &"right", &"t_a", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"t_a", "a pointing hand takes a free target")
	game.call("_claim_game_target", &"right", &"t_a", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"t_a", "and keeps it while over it")
	game.call("_claim_game_target", &"right", &"t_b", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"t_b", "moving to another target of the prefix takes that one")
	game.call("_claim_game_target", &"right", &"", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"", "leaving every target lets go")
	im.call("set_hand_owner", &"right", &"other_x")
	game.call("_claim_game_target", &"right", &"t_a", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"other_x", "a hold under another prefix is left alone")
	game.call("_claim_game_target", &"right", &"", "t_")
	_expect(im.call("get_hand_owner", &"right") == &"other_x", "and is not released by this prefix")
	im.call("set_hand_owner", &"right", &"")
	_expect(int(game.call("_seat_count")) == 1 or bool(im.call("is_together_active")), "one seat outside together play")
	var profile: Resource = root.get_node(^"UTFKctAccessibilityManager").call("get_profile")
	_expect(game.call("_reduced_motion") == profile.get("reduced_motion"), "reduced motion reads the profile")
	_expect(game.call("_is_round_live") == false, "no round is live on the title")
	var missing := StageViewport.load_model("res://tests/__no_such_model__.glb")
	_expect(missing != null and missing.get_child_count() == 0, "a missing model loads as an empty Node3D")
	missing.free()
	game.queue_free()
	await process_frame


func _open_hub() -> Control:
	var hub := (load(HUB_SCENE) as PackedScene).instantiate() as Control
	root.add_child(hub)
	return hub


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
