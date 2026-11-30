extends SceneTree

const Rules = preload("res://minigames/sort_it/sort_it_rules.gd")
const Config = preload("res://minigames/sort_it/sort_it_config.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const FRAME := 1.0 / 30.0

var _checks := 0
var _failures := 0
var _im: Node
var _clock := 10000
var _bodies: Array[UTFKctPlayerInputState] = []


func _initialize() -> void:
	_check_catalogue()
	_check_bins_per_difficulty()
	_check_scoring_and_stars()
	_check_hard_items()
	_check_easy_belt()
	_check_normal_belt()
	_check_hard_belt()
	_check_speed_up()
	_check_wrong_bin()
	_check_shared_play()
	_check_hold_and_grab()
	_check_bin_hit_tests()
	_check_names_do_not_give_the_bin_away()
	call_deferred("_check_scene")


## A name like "Plastic bag" would answer the question for the player. "Newspaper" is just what it is called.
func _check_names_do_not_give_the_bin_away() -> void:
	for code: String in ["en", "pt-br", "de"]:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locales/%s.json" % code))["ui"]["sort_it"]
		for item: String in table["items"]:
			var item_name: String = str(table["items"][item]).to_lower()
			if item_name == "newspaper":
				continue
			for bin_name: String in table["bins"].values():
				for word: String in bin_name.to_lower().split(" "):
					_check(word.length() < 3 or not item_name.contains(word),
						"%s: \"%s\" does not say \"%s\"" % [code, item_name, word])


func _finish() -> void:
	if _failures > 0:
		print("Sort it rules and scene: FAIL (%d of %d checks)" % [_failures, _checks])
		quit(1)
		return
	print("Sort it rules and scene: PASS (%d checks)" % _checks)
	quit(0)


## Runs the scene on test bodies with the real input step: UTFKctInputManager
## feeds the module holds and emits hand_dwell_completed, and the scene's own
## _on_round_process applies the presence gate. Only the cursor point is set by
## hand, through _pointers, because the game's _process is off.
func _check_scene() -> void:
	_im = root.get_node(^"UTFKctInputManager")
	var saved_active = _im.get("_active")
	var settings = root.get_node(^"SaveManager").get_settings()
	var saved_difficulty: int = settings.difficulty
	settings.difficulty = Rules.EASY
	_im.set("_active", null)
	_im.set_process(false)
	_im.set_test_kinect_available(true)
	_im.set_test_hand_states_supported(false)
	_bodies = [_body(101)]
	_step(10)
	_check(_im.is_player_tracked() and _im.is_hand_pointing(&"right"), "the test body points with its right hand")

	var packed := load("res://scenes/minigames/sort_it.tscn") as PackedScene
	_check(packed != null, "the scene loads")
	if packed == null:
		_restore(saved_active, settings, saved_difficulty)
		_finish()
		return
	var game := packed.instantiate() as Control
	root.add_child(game)
	game.set_process(false)
	await process_frame
	_check(game.size.x > 0.0 and game._overlay != null and not game._running, "the title card shows first")
	_check(game._hud_row.get_child_count() == 2, "score and progress panels in the HUD")

	game._start_game()
	_check(game._running and game._phase == game.Phase.READY_CHECK, "a round starts with the readiness check")
	_check(game.rules.difficulty == Rules.EASY and game._bin_nodes.size() == 2 and game._bin_rects.size() == 2,
		"one bin model and one drop zone per bin")
	game._phase = game.Phase.PLAY
	_tick(game, Vector2(-500.0, -500.0), 20)
	_check(game.rules.active.size() == 1 and game._visuals.size() == 1, "the first item arrives")

	# Hold path: the module's dwell picks the item up, then drops it in the right bin.
	var uid: int = game.rules.active.keys()[0]
	game._update_visuals(1.0)
	var spot: Vector2 = game._visuals[uid].pos
	_tick(game, spot, 10)
	_check(_im.get_hand_owner(&"right") == game.item_target(uid) and _im.get_hand_dwell_progress(&"right") > 0.0,
		"the hand charges a module hold on the item")
	_tick_until(game, spot, func() -> bool: return game.rules.held_by(&"right") == uid)
	_check(game.rules.held_by(&"right") == uid, "holding on an item picks it up")

	var right_hand := _bodies[0].get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	right_hand.tracking = UTFKctGenericJoint.Tracking.INFERRED
	_tick(game, spot, 1)
	_check(game.rules.held_by(&"right") == uid, "one INFERRED frame keeps the carried item")
	right_hand.tracking = UTFKctGenericJoint.Tracking.TRACKED
	_tick(game, spot, 1)

	var right_bin: int = game.rules.bins.find(game.rules.active[uid].bin)
	var over_right: Vector2 = game._bin_rects[right_bin].get_center()
	_tick_until(game, over_right, func() -> bool: return game.rules.sorted > 0)
	_check(game.rules.sorted == 1 and game.rules.score == 8, "a hold drop into the right bin scores 0.8x on Easy")
	_check(not game._visuals.has(uid) and game._leaving.size() == 1, "the sorted item sinks into the bin")

	# A seat that leaves mid-carry frees its item.
	uid = _next_item(game)
	_check(game.rules.claim(uid, &"p3"), "a seat pointer takes the next item")
	_tick(game, Vector2(-500.0, -500.0), 1)
	_check(game.rules.holder_of(uid) == &"", "a seat that leaves mid-carry lets go of its item")
	_check(game.rules.claim(uid, &"right"), "the freed item can be taken again")
	game.rules.release(uid, &"right")

	# A wrong bin bounces the item back and lights the right one.
	game._update_visuals(1.0)
	spot = game._visuals[uid].pos
	_tick_until(game, spot, func() -> bool: return game.rules.held_by(&"right") == uid)
	right_bin = game.rules.bins.find(game.rules.active[uid].bin)
	var wrong_bin: int = (right_bin + 1) % game.rules.bins.size()
	_tick_until(game, game._bin_rects[wrong_bin].get_center(), func() -> bool: return not game._hints.is_empty())
	_check(game.rules.active.has(uid) and game.rules.holder_of(uid) == &"", "a wrong bin bounces the item back")
	_check(game._hints.size() == 1 and int(game._hints[0].bin) == right_bin, "the right bin lights up")
	_check(game._feedback.active_kinds().has(game.Stickers.Kind.INFO), "a sticker names the right bin")
	for kind: int in game.Stickers.KIND_EMOTES:
		var emote: String = game.Stickers.KIND_EMOTES[kind]
		_check(emote.is_empty() or game.Stickers.emote_picture(emote) != null, "the sticker's emote %s exists" % emote)
	_check(game.rules.score == 0, "a wrong bin costs twice the item's points, and the score stops at zero")

	# Grab path, gated on hand states.
	game._update_visuals(1.0)
	spot = game._visuals[uid].pos
	game._pointers = {&"right": spot}
	_check(not _im.supports_hand_states(), "test bodies without hand states stand in for Kinect v1")
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_CLOSED)
	_check(game.rules.held_by(&"right") == 0, "a closed hand grabs nothing without hand states")
	_im.set_test_hand_states_supported(true)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_OPEN)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_CLOSED)
	_check(game.rules.held_by(&"right") == 0 and game._grab_pending.has(&"right"), "a closed hand does not grab at once")
	_check(uid in game._items_being_held(), "an item being grabbed stops on the belt")
	_tick(game, spot, int(floor(Config.GRAB_SECONDS / FRAME)) - 2)
	_check(game.rules.held_by(&"right") == 0, "the grab waits out its time")
	_tick(game, spot, 4)
	_check(game.rules.held_by(&"right") == uid, "with hand states, a hand kept closed on the item grabs it")
	_check(_im.get_hand_owner(&"right") == &"" or String(_im.get_hand_owner(&"right")).begins_with(game.BIN_TARGET), "a grab skips the hold on the item")
	game._return_to_belt(uid, &"right")
	game._update_visuals(1.0)
	spot = game._visuals[uid].pos
	game._pointers = {&"right": spot}
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_OPEN)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_CLOSED)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_OPEN)
	_tick(game, spot, 8)
	_check(game.rules.held_by(&"right") == 0 and not game._grab_pending.has(&"right"), "opening the hand in time calls the grab off")
	game._release_holds_with_prefix(game.HOLD_PREFIX)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_CLOSED)
	_tick(game, spot, 8)
	_check(game.rules.held_by(&"right") == uid, "closing again grabs it")
	_im.set_test_hand_states_supported(false)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_UNKNOWN)
	_check(game.rules.holder_of(uid) == &"", "UNKNOWN releases a grab even without hand states")
	_im.set_test_hand_states_supported(true)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_OPEN)
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_CLOSED)
	_tick(game, spot, 8)
	var sorted_before: int = game.rules.sorted
	game._pointers = {&"right": game._bin_rects[right_bin].get_center()}
	game._on_hand_state_changed(&"right", UTFKctPlayerInputState.HAND_STATE_OPEN)
	_check(game.rules.sorted == sorted_before + 1, "opening the hand over the right bin drops the item")
	_im.set_test_hand_states_supported(false)

	# A round that has ended: a carried item over its bin scores nothing during the end delay.
	uid = _next_item(game)
	game._update_visuals(1.0)
	spot = game._visuals[uid].pos
	_tick_until(game, spot, func() -> bool: return game.rules.held_by(&"right") == uid)
	right_bin = game.rules.bins.find(game.rules.active[uid].bin)
	game.rules.end_reason = Rules.END_QUEUE
	var score_at_end: int = game.rules.score
	_tick_until(game, game._bin_rects[right_bin].get_center(), func() -> bool: return game._round_over)
	_check(game.rules.score == score_at_end and game.rules.active.has(uid), "no score after the round ends")
	_check(game._round_over and not game._running and game._overlay != null, "the round ends with the round-over card")
	_check(game._overlay.find_child("Correction", true, false) == null, "a full belt has no single item to correct")
	_check(game._overlay.find_child("Stars", true, false) != null, "the card shows the stars as stars")

	game.rules.end_reason = Rules.END_WRONG
	game.rules.ending_item = &"old_pot"
	game.rules.ending_bin = &"metal"
	game._show_game_over()
	var correction: Node = game._overlay.find_child("Correction", true, false)
	_check(correction != null and not correction.find_children("*", "SubViewportContainer", true, false).is_empty(),
		"a wrong bin shows the item and the bin it belongs in")
	var card_words := ""
	for label: Node in game._overlay.find_children("*", "Label", true, false):
		card_words += (label as Label).text + "\n"
	_check(card_words.contains(game._t(String(Rules.item_key(&"old_pot")))) and card_words.contains(game._t(String(Rules.bin_key(&"metal")))),
		"the correction names both")
	_check(not card_words.contains("%"), "the reason has no unfilled placeholder")
	var panel := game._overlay.find_children("*", "PanelContainer", true, false)[0] as Control
	for side: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(800, 480)]:
		game.size = side
		game._show_game_over()
		for frame in 8:
			await process_frame
		panel = game._overlay.find_children("*", "PanelContainer", true, false)[0] as Control
		_check(panel.size.y <= side.y and panel.size.x <= side.x, "the card fits a %dx%d window (%s)" % [side.x, side.y, panel.size])

	game.queue_free()
	await process_frame
	_restore(saved_active, settings, saved_difficulty)
	_finish()


func _restore(saved_active: Variant, settings: Variant, difficulty: int) -> void:
	settings.difficulty = difficulty
	_im.set_test_bodies(null)
	_im.set_test_clock(-1)
	_im.set_test_kinect_available(false)
	_im.set_test_hand_states_supported(true)
	_im.set("_active", saved_active)
	_im.set_process(true)
	for voice: Node in root.get_node(^"AudioManager").get_children():
		if voice is AudioStreamPlayer:
			voice.stop()


## One frame: the module's input step, then the scene's round frame with the right hand at [param point].
func _tick(game: Control, point: Vector2, frames: int) -> void:
	for i in frames:
		_step(1)
		game._pointers = {&"right": point}
		game._on_round_process(FRAME)
		game._update_visuals(FRAME)


func _tick_until(game: Control, point: Vector2, done: Callable, frames: int = 150) -> void:
	for i in frames:
		if done.call():
			return
		_tick(game, point, 1)


## Waits with the hand away until an item is free on the belt, and returns it.
func _next_item(game: Control) -> int:
	_tick_until(game, Vector2(-500.0, -500.0), func() -> bool: return _free_item(game) != 0, 300)
	return _free_item(game)


func _free_item(game: Control) -> int:
	for uid: int in game.rules.active:
		if game.rules.holder_of(uid) == &"":
			return uid
	return 0


func _step(frames: int) -> void:
	for i in frames:
		_clock += 33
		_im.set_test_clock(_clock)
		_im.set_test_bodies(_bodies)
		_im.step_roster_for_test(FRAME)


func _body(id: int) -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.body_id = id
	state.source_id = &"kinect_v1"
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	for entry in [
		[UTFKctGenericJoint.Id.HEAD, Vector3(0.0, 0.60, 2.2)],
		[UTFKctGenericJoint.Id.TORSO, Vector3(0.0, 0.20, 2.2)],
		[UTFKctGenericJoint.Id.HIP_CENTER, Vector3(0.0, 0.0, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_LEFT, Vector3(-0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_RIGHT, Vector3(0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.HAND_LEFT, Vector3(-0.20, 0.0, 2.1)],
		[UTFKctGenericJoint.Id.HAND_RIGHT, Vector3(0.20, 0.80, 2.0)],
	]:
		state.set_joint(entry[0], UTFKctJointData.create(entry[1], tracked))
	return state

func _check_catalogue() -> void:
	var ids := {}
	var materials: Array[StringName] = [Rules.PAPER, Rules.PLASTIC, Rules.GLASS, Rules.METAL, Rules.ORGANIC]
	for entry in Rules.ITEMS:
		var id: StringName = entry.id
		_check(not ids.has(id), "item %s is listed once" % id)
		ids[id] = true
		_check(entry.material in materials, "item %s has a known material" % id)
		_check(int(entry.tier) >= Rules.EASY and int(entry.tier) <= Rules.HARD, "item %s has a tier" % id)
		_check(String(Rules.item_key(id)) == "ui.sort_it.items." + String(id))
		_check(FileAccess.file_exists(Rules.item_model_path(id)), "model for %s exists" % id)
	_check(Rules.item(&"newspaper").material == Rules.PAPER)
	_check(Rules.item(&"pet_bottle").material == Rules.PLASTIC)
	_check(Rules.item(&"glass_jar").material == Rules.GLASS)
	_check(Rules.item(&"drink_can").material == Rules.METAL)
	_check(Rules.item(&"banana").material == Rules.ORGANIC)
	_check(Rules.item_model_path(&"banana").begins_with(Rules.KIT_MODEL_DIR), "a kit item loads from the Food Kit")
	_check(Rules.item_model_path(&"newspaper").begins_with(Rules.MODEL_DIR), "our own item loads from the Sort it set")
	var posed := StageViewport.posed_model(Rules.item_model_path(&"banana"), Rules.item_tilt(&"banana"), Rules.item_turn(&"banana"))
	var model := posed.get_child(0) as Node3D
	_check(not is_equal_approx(model.basis.get_scale().x, 1.0), "a kit model is scaled to fit the stage")
	posed.free()
	_check(Rules.item(&"nothing").is_empty())
	for bin in Rules.BIN_COLOURS:
		_check(FileAccess.file_exists(Rules.bin_model_path(bin)), "model for bin %s exists" % bin)


func _check_bins_per_difficulty() -> void:
	var easy_bins := Rules.bins_for(Rules.EASY)
	_check(easy_bins.size() == 2 and easy_bins[0] == Rules.RECYCLABLE and easy_bins[1] == Rules.ORGANIC)
	_check(Rules.bins_for(Rules.NORMAL).size() == 4 and not (Rules.ORGANIC in Rules.bins_for(Rules.NORMAL)))
	_check(Rules.bins_for(Rules.HARD).size() == 5 and Rules.ORGANIC in Rules.bins_for(Rules.HARD))
	_check(Rules.bin_for(Rules.GLASS, Rules.bins_for(Rules.EASY)) == Rules.RECYCLABLE)
	_check(Rules.bin_for(Rules.ORGANIC, Rules.bins_for(Rules.EASY)) == Rules.ORGANIC)
	_check(Rules.bin_for(Rules.ORGANIC, Rules.bins_for(Rules.NORMAL)) == &"")
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var bin_set := Rules.bins_for(level)
		var covered := {}
		for entry in Rules.ITEMS:
			var bin := Rules.bin_for(entry.material, bin_set)
			if int(entry.tier) > level or bin == &"":
				continue
			_check(bin in bin_set, "%s maps to a bin on difficulty %d" % [entry.id, level])
			covered[bin] = true
		for bin in bin_set:
			_check(covered.has(bin), "bin %s gets items on difficulty %d" % [bin, level])
	for entry in Rules.ITEMS:
		var hard_bin := Rules.bin_for(entry.material, Rules.bins_for(Rules.HARD))
		_check(hard_bin != &"", "every item has a Hard bin (%s)" % entry.id)
		if int(entry.tier) == Rules.EASY:
			_check(Rules.bin_for(entry.material, Rules.bins_for(Rules.EASY)) != &"", "Easy items fit Easy bins (%s)" % entry.id)


func _check_scoring_and_stars() -> void:
	_check(Rules.points_for(1, true) == 10)
	_check(Rules.points_for(2, true) == 15)
	_check(Rules.points_for(5, true) == 30)
	_check(Rules.points_for(9, true) == 30, "the streak bonus caps")
	_check(Rules.points_for(1, false) == 5)
	_check(Rules.points_for(1, true, 0.8) == 8)
	_check(Rules.points_for(1, true, 1.5) == 15)
	_check(is_equal_approx(Rules.tuning(Rules.EASY).score_multiplier, 0.8), "Easy pays 0.8x")
	_check(is_equal_approx(Rules.tuning(Rules.NORMAL).score_multiplier, 1.0), "Normal pays 1x")
	_check(is_equal_approx(Rules.tuning(Rules.HARD).score_multiplier, 1.5), "Hard pays 1.5x")
	_check(is_equal_approx(Config.GRAB_SECONDS, 0.2), "a grab takes 0.2 s")
	_check(Rules.stars_for(0, 10) == 1, "playing always earns a star")
	_check(Rules.stars_for(6, 10) == 2)
	_check(Rules.stars_for(8, 10) == 2)
	_check(Rules.stars_for(9, 10) == 3)
	_check(Rules.stars_for(0, 0) == 1)
	var lucky = Rules.new(Rules.NORMAL, 1, 1)
	_spawn_item(lucky)
	var uid: int = lucky.active.keys()[0]
	lucky.drop(uid, lucky.active[uid].bin, &"p1")
	_check(lucky.first_try == 1 and lucky.stars() == 1, "one right item is not three stars")


func _check_hard_items() -> void:
	var known := {}
	for entry in Rules.ITEMS:
		known[entry.id] = true
	_check(Config.HARD_ITEMS.size() == 15)
	for id in Config.HARD_ITEMS:
		_check(known.has(id), "hard item %s is in the catalogue" % id)
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var plain = Rules.new(level, 1, 1, true)
		for bin in plain.bins:
			_check(not plain._pool(bin).is_empty(), "bin %s still gets items without the hard ones (difficulty %d)" % [bin, level])
			for id in plain._pool(bin):
				_check(not id in Config.HARD_ITEMS, "%s is left out" % id)
	var seen_hard := false
	for bin in Rules.new(Rules.HARD, 1, 1)._pool(Rules.PAPER):
		seen_hard = seen_hard or bin in Config.HARD_ITEMS
	_check(seen_hard, "the hard items stay in by default")
	var dealt = Rules.new(Rules.HARD, 1, 3, true)
	for i in 200:
		var entry := dealt._spawn()
		_check(not entry.id in Config.HARD_ITEMS, "no hard item is dealt with the option on")
		dealt.active.erase(entry.uid)
	_check(Rules.item(&"milk_carton").material == Rules.PAPER, "cartons go with paper in Brazil")
	_check(Rules.item(&"foam_box").material == Rules.PLASTIC, "foam goes with plastic where it is collected")
	_check(Rules.item(&"foil_ball").material == Rules.METAL, "foil goes with metal")
	_check(Rules.item(&"crown_cap").material == Rules.METAL, "bottle caps of metal go with metal")
	_check(Rules.item(&"egg_carton").material == Rules.PAPER, "egg boxes go with paper")


## Spawns one item now, whatever the clock says, and returns its uid.
func _spawn_item(rules) -> int:
	rules._next_spawn_at = 0.0
	for event in rules.advance(0.001):
		if event.type == &"spawn":
			return int(event.uid)
	return 0


func _check_easy_belt() -> void:
	var rules = Rules.new(Rules.EASY, 1, 7)
	_check(rules.advance(0.1).is_empty(), "nothing spawns before the first beat")
	var events: Array[Dictionary] = rules.advance(0.5)
	_check(events.size() == 1 and events[0].type == &"spawn")
	var uid: int = events[0].uid
	_check(rules.active[uid].bin in rules.bins)
	_check(rules.drop(uid, rules.active[uid].bin, &"p1").points == 8, "Easy pays 0.8x")

	var queue = Rules.new(Rules.EASY, 1, 8)
	var first := _spawn_item(queue)
	for i in 30:
		queue.advance(0.5)
	_check(queue.active.has(first) and queue.missed == 0, "Easy items wait and are never missed")
	_check(is_zero_approx(queue.active[first].x), "the oldest item waits at the front")
	var keys: Array = queue.active.keys()
	keys.sort()
	for i in range(1, keys.size()):
		_check(queue.active[keys[i]].x >= queue.active[keys[i - 1]].x + 1.0 - 0.001, "items line up one slot apart")
	var limit: int = int(Rules.tuning(Rules.EASY).queue_limit)
	while queue.active.size() < limit and not queue.is_over():
		queue.advance(0.5)
	_check(queue.active.size() == limit and not queue.is_over(), "a growing queue does not end the run at once")
	_check(queue.queue_danger() >= 0.0)
	var grace: float = Rules.tuning(Rules.EASY).queue_grace
	queue.advance(grace * 0.5)
	_check(queue.queue_danger() > 0.0 and not queue.is_over(), "the belt warns while it is too full")
	var oldest: int = queue.active.keys()[0]
	queue.drop(oldest, queue.active[oldest].bin, &"p1")
	var second: int = queue.active.keys()[0]
	queue.drop(second, queue.active[second].bin, &"p1")
	queue.advance(0.001)
	_check(is_zero_approx(queue.queue_over), "clearing the belt stops the countdown")
	while queue.active.size() < limit and not queue.is_over():
		queue.advance(0.25)
	queue.advance(grace)
	queue.advance(0.5)
	_check(queue.is_over() and queue.end_reason == Rules.END_QUEUE, "a belt that stays too full ends the run")
	_check(queue.advance(1.0).is_empty())
	var count: int = queue.active.size()
	_check(count <= Config.BELT_CAPACITY, "the belt holds at most its capacity")

	var full = Rules.new(Rules.EASY, 1, 9)
	for i in 1200:
		full.advance(0.1)
		full.queue_over = 0.0
	_check(full.active.size() == Config.BELT_CAPACITY, "new items wait for room on a full belt")

	var dealt = Rules.new(Rules.EASY, 1, 3)
	var seen_bins := {}
	var last := &""
	var repeats := 0
	for i in 40:
		var next := _spawn_item(dealt)
		var entry: Dictionary = dealt.active[next]
		seen_bins[entry.bin] = true
		if entry.id == last:
			repeats += 1
		last = entry.id
		_check(dealt.drop(next, entry.bin, &"p1").result == &"correct")
	_check(seen_bins.size() == 2, "both Easy bins come up")
	_check(repeats == 0, "no item comes twice in a row")
	_check(dealt.sorted == 40 and dealt.first_try == 40 and dealt.stars() == 3)
	_check(dealt.best_streak == 40 and dealt.sorted_by[&"p1"] == 40)


func _check_normal_belt() -> void:
	var rules = Rules.new(Rules.NORMAL, 1, 1)
	var uid := _spawn_item(rules)
	var other := _spawn_item(rules)
	_check(rules.front_item() == 0, "no item is at the front while they ride in")
	var away: Array[Dictionary] = []
	while rules.front_item() == 0:
		rules.advance(0.1)
	_check(rules.front_item() == uid and rules.missed == 0, "the oldest item reaches the front first")
	_check(rules.active.has(other))
	rules.score = 100
	var wait: float = Rules.tuning(Rules.NORMAL).front_wait
	var frozen: Array = [uid]
	for i in 200:
		rules.advance(0.1, frozen)
	_check(rules.active.has(uid), "an item a hand holds on does not leave")
	_check(rules.front_wait_share() < 1.0)
	for i in int(ceil(wait / 0.1)) + 1:
		for event in rules.advance(0.1):
			if event.type == &"missed":
				away.append(event)
	_check(not rules.active.has(uid) and rules.missed >= 1, "the front item leaves after its wait")
	_check(away.size() >= 1 and int(away[0].uid) == uid and int(away[0].penalty) == 20, "a missed item costs twice its points")
	_check(rules.score == 100 - 20 * away.size())
	_check(not rules.is_over(), "Normal goes on after a miss")

	var carried = Rules.new(Rules.NORMAL, 1, 2)
	var taken := _spawn_item(carried)
	var behind := _spawn_item(carried)
	_check(carried.claim(taken, &"p1"))
	var left := false
	for i in 200:
		for event in carried.advance(0.1):
			left = left or event.uid == taken
	_check(not left and carried.active.has(taken), "a held item never leaves the belt")
	_check(not carried.active.has(behind) or carried.front_item() != taken, "the line moves up past a held item")

	var floor_rules = Rules.new(Rules.NORMAL, 1, 3)
	var lost := _spawn_item(floor_rules)
	floor_rules.active[lost].x = 0.0
	floor_rules.active[lost].wait = 999.0
	floor_rules.advance(0.1)
	_check(floor_rules.score == Config.SCORE_FLOOR, "a penalty stops at the score floor")

	var timed = Rules.new(Rules.NORMAL, 1, 2)
	timed.advance(timed.time_limit)
	_check(timed.is_over() and timed.end_reason == Rules.END_TIME, "Normal ends at its time limit")
	_check(timed.advance(1.0).is_empty())
	var late = Rules.new(Rules.NORMAL, 1, 4)
	var late_uid := _spawn_item(late)
	late.elapsed = late.time_limit
	var refused: Dictionary = late.drop(late_uid, late.active[late_uid].bin, &"p1")
	_check(refused.result == &"none" and late.score == 0 and late.sorted == 0, "no drop scores after time-up")


func _check_hard_belt() -> void:
	var rules = Rules.new(Rules.HARD, 1, 1)
	var uid := _spawn_item(rules)
	_check(rules.drop(uid, rules.active[uid].bin, &"p1").points == 15, "Hard pays 1.5x")
	uid = _spawn_item(rules)
	rules.active[uid].x = 0.0
	rules.active[uid].wait = 999.0
	var events: Array[Dictionary] = rules.advance(0.1)
	_check(events.size() == 1 and events[0].type == &"missed", "the item leaves the belt")
	_check(rules.is_over() and rules.end_reason == Rules.END_MISSED, "a missed item ends a Hard round")
	_check(rules.ending_item != &"" and rules.ending_bin != &"", "the rules remember which item got away")
	_check(rules.score == 0, "and costs its points")

	var wrong_rules = Rules.new(Rules.HARD, 1, 2)
	var item := _spawn_item(wrong_rules)
	var right: StringName = wrong_rules.active[item].bin
	var wrong: StringName = Rules.PAPER if right != Rules.PAPER else Rules.GLASS
	var outcome: Dictionary = wrong_rules.drop(item, wrong, &"p1")
	_check(outcome.result == &"lost" and outcome.correct_bin == right, "a wrong bin loses a Hard round")
	_check(wrong_rules.is_over() and wrong_rules.end_reason == Rules.END_WRONG)
	_check(wrong_rules.ending_item != &"" and wrong_rules.ending_bin == right, "the rules remember what ended the round")
	_check(wrong_rules.drop(item, right, &"p1").result == &"none", "nothing scores after that")


func _check_speed_up() -> void:
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var rules = Rules.new(level, 1, 1)
		var tuned := Rules.tuning(level)
		var start: float = rules.current_interval()
		_check(is_equal_approx(start, tuned.interval_start))
		rules.elapsed = tuned.ramp_seconds * 0.5
		var middle: float = rules.current_interval()
		_check(middle < start, "items come faster as the round goes on (difficulty %d)" % level)
		rules.elapsed = tuned.ramp_seconds
		_check(is_equal_approx(rules.current_interval(), tuned.interval_min))
		rules.elapsed = tuned.ramp_seconds * 10.0
		_check(is_equal_approx(rules.current_interval(), tuned.interval_min), "the speed-up stops at the fastest interval")
		var trio = Rules.new(level, 3, 1)
		_check(trio.current_interval() < start, "extra seats bring items faster")


func _check_wrong_bin() -> void:
	var rules = Rules.new(Rules.NORMAL, 1, 5)
	var uid := _spawn_item(rules)
	var right: StringName = rules.active[uid].bin
	rules.drop(uid, right, &"p1")
	_check(rules.streaks[&"p1"] == 1 and rules.score == 10)
	rules.score = 100
	uid = _spawn_item(rules)
	right = rules.active[uid].bin
	var wrong: StringName = Rules.PAPER if right != Rules.PAPER else Rules.GLASS
	rules.claim(uid, &"p1")
	rules.active[uid].wait = 4.9
	var bounce: Dictionary = rules.drop(uid, wrong, &"p1")
	_check(bounce.result == &"wrong" and bounce.correct_bin == right and bounce.points == 0)
	_check(bounce.hint_seconds == Config.HINT_SECONDS)
	_check(bounce.penalty == 20 and rules.score == 80, "a wrong bin costs twice the item's points")
	_check(rules.streaks[&"p1"] == 0, "a wrong bin resets the streak")
	_check(rules.active.has(uid) and rules.holder_of(uid) == &"", "the item bounces back to the belt")
	_check(rules.active[uid].wait <= float(Rules.tuning(Rules.NORMAL).front_wait) * Config.BOUNCE_WAIT_SHARE)
	var retry: Dictionary = rules.drop(uid, right, &"p1")
	_check(retry.result == &"correct" and retry.points == Config.POINTS_RETRY and not retry.first_try)
	_check(rules.first_try == 1 and rules.sorted == 2)
	_check(Config.HINT_PULSE_HZ < 3.0)

	uid = _spawn_item(rules)
	right = rules.active[uid].bin
	wrong = Rules.PAPER if right != Rules.PAPER else Rules.GLASS
	for i in int(Rules.tuning(Rules.NORMAL).guide_after) - 1:
		_check(rules.drop(uid, wrong, &"p1").result == &"wrong")
	var guide: Dictionary = rules.drop(uid, wrong, &"p1")
	_check(guide.result == &"guided" and guide.correct_bin == right and guide.points == 0)
	_check(not rules.active.has(uid) and rules.guided == 1)
	_check(rules.drop(uid, right, &"p1").result == &"none")

	var easy = Rules.new(Rules.EASY, 1, 5)
	easy.score = 100
	var easy_uid := _spawn_item(easy)
	_check(easy.drop(easy_uid, Rules.ORGANIC if easy.active[easy_uid].bin != Rules.ORGANIC else Rules.RECYCLABLE, &"p1").penalty == 16,
		"Easy's penalty uses its 0.8x points")


func _check_shared_play() -> void:
	var trio = Rules.new(Rules.NORMAL, 3)
	_check(Rules.new(Rules.HARD, 9).players == Config.MAX_PLAYERS)
	var first := _spawn_item(trio)
	var second := _spawn_item(trio)
	_check(trio.claim(first, &"p1"))
	_check(not trio.claim(first, &"p2"), "another seat cannot take a held item")
	_check(not trio.claim(second, &"p1"), "one item per seat")
	_check(trio.claim(second, &"p2"))
	_check(trio.held_by(&"p2") == second)
	trio.release(second, &"p1")
	_check(trio.holder_of(second) == &"p2", "only the holder can release")
	trio.drop_pointer(&"p2")
	_check(trio.held_by(&"p2") == 0)
	_check(trio.active[second].x <= 0.001, "a released item rejoins the line by age")
	var right: StringName = trio.active[first].bin
	var wrong: StringName = Rules.PAPER if right != Rules.PAPER else Rules.GLASS
	trio.drop(second, trio.active[second].bin, &"p2")
	trio.drop(first, wrong, &"p1")
	_check(trio.streaks[&"p2"] == 1 and trio.streaks[&"p1"] == 0, "streaks are per seat")
	trio.drop(first, right, &"p1")
	_check(trio.sorted_by[&"p1"] == 1 and trio.sorted_by[&"p2"] == 1)


func _check_hold_and_grab() -> void:
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_OPEN, UTFKctPlayerInputState.HAND_STATE_CLOSED, false) == &"grab")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_CLOSED, UTFKctPlayerInputState.HAND_STATE_CLOSED, false) == &"")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_UNKNOWN, UTFKctPlayerInputState.HAND_STATE_CLOSED, false) == &"grab")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_OPEN, UTFKctPlayerInputState.HAND_STATE_CLOSED, true) == &"")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_CLOSED, UTFKctPlayerInputState.HAND_STATE_OPEN, true) == &"release")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_CLOSED, UTFKctPlayerInputState.HAND_STATE_UNKNOWN, true) == &"", "a lost hand state drops nothing")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_CLOSED, UTFKctPlayerInputState.HAND_STATE_LASSO, true) == &"")
	_check(Rules.hand_action(UTFKctPlayerInputState.HAND_STATE_CLOSED, UTFKctPlayerInputState.HAND_STATE_OPEN, false) == &"")

	var centres: Array[Vector2] = [Vector2(100, 100), Vector2(300, 100)]
	_check(Rules.item_at(Vector2(110, 105), centres, 50.0) == 0)
	_check(Rules.item_at(Vector2(260, 100), centres, 50.0) == 1)
	_check(Rules.item_at(Vector2(200, 100), centres, 50.0) == -1)
	var none: Array[Vector2] = []
	_check(Rules.item_at(Vector2(200, 100), none, 50.0) == -1)


func _check_bin_hit_tests() -> void:
	for view in [Vector2(1920, 1080), Vector2(1440, 1080), Vector2(1024, 768)]:
		for count in [2, 4, 5, 6]:
			var rects := Rules.bin_rects(count, view)
			_check(rects.size() == count)
			_check(rects[0].position.x >= view.x * Rules.BIN_SIDE_MARGIN_SHARE - 0.5, "bins keep a side margin")
			_check(rects[count - 1].end.x <= view.x * (1.0 - Rules.BIN_SIDE_MARGIN_SHARE) + 0.5)
			_check(rects[0].size.x <= view.y * Rules.BIN_MAX_WIDTH_SHARE + 0.01)
			_check(is_equal_approx(rects[0].end.y, view.y * (1.0 - Rules.BIN_BOTTOM_MARGIN_SHARE)), "bins sit above the bottom margin")
			_check(Rules.bin_at(Vector2(rects[0].get_center().x, view.y - 2.0), rects, view.y * Rules.BIN_REACH_UP_SHARE) == 0,
				"a hand under the bin row still drops into the bin above it")
			var centre_row := (rects[0].position.x + rects[count - 1].end.x) / 2.0
			_check(absf(centre_row - view.x / 2.0) < 1.0, "the bin row is centred")
			for i in count:
				if i > 0:
					_check(rects[i].position.x > rects[i - 1].end.x, "bins do not overlap")
				var reach: float = view.y * Rules.BIN_REACH_UP_SHARE
				_check(Rules.bin_at(rects[i].get_center(), rects, reach) == i)
				_check(Rules.bin_at(Vector2(rects[i].get_center().x, rects[i].position.y - reach * 0.5), rects, reach) == i,
					"the zone reaches above the bin")
				_check(Rules.bin_at(Vector2(rects[i].get_center().x, rects[i].position.y - reach * 1.5), rects, reach) == -1)
	var two := Rules.bin_rects(2, Vector2(1920, 1080))
	var reach_two := 1080.0 * Rules.BIN_REACH_UP_SHARE
	var middle := Vector2((two[0].end.x + two[1].position.x) / 2.0 - 1.0, two[0].get_center().y)
	_check(Rules.bin_at(middle, two, reach_two) == 0, "the gap splits between neighbours")
	_check(Rules.bin_at(Vector2(5, two[0].get_center().y), two, reach_two) == -1)
	_check(Rules.bin_rects(0, Vector2(1920, 1080)).is_empty())
	var easy_gap := float(Rules.tuning(Rules.EASY).bin_gap_share)
	_check(Rules.new(Rules.EASY, 1, 1).bin_gap_share == easy_gap and Rules.new(Rules.NORMAL, 1, 1).bin_gap_share == Rules.BIN_GAP_SHARE,
		"only Easy sets its own bin gap")
	for view in [Vector2(1920, 1080), Vector2(1440, 1080), Vector2(1024, 768)]:
		var apart := Rules.bin_rects(2, view, easy_gap)
		_check(is_equal_approx(apart[1].position.x - apart[0].end.x, view.x * easy_gap), "Easy bins stand a fifth of the view apart")
		_check(apart[0].position.x >= view.x * Rules.BIN_SIDE_MARGIN_SHARE - 0.5 and apart[1].end.x <= view.x * (1.0 - Rules.BIN_SIDE_MARGIN_SHARE) + 0.5,
			"spread bins keep the side margin")
		_check(Rules.bin_at(Vector2(view.x / 2.0 - 1.0, apart[0].get_center().y), apart, view.y * Rules.BIN_REACH_UP_SHARE) == 0,
			"the wide gap still splits between the two bins")


## Counts instead of asserting. A bare assert() in a headless SceneTree can
## stop in the debugger and hang the run instead of failing it.
func _check(condition: bool, description: String = "") -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	var where := ""
	var stack := get_stack()
	if stack.size() > 1:
		where = " (line %d)" % int(stack[1]["line"])
	print("    FAIL  %s%s" % [description if not description.is_empty() else "check", where])
