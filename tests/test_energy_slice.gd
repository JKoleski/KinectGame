extends SceneTree

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")
const Throws = preload("res://minigames/energy_slice/energy_slice_throws.gd")
const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")
const Visuals = preload("res://minigames/energy_slice/energy_slice_visuals.gd")
const ComboFire = preload("res://minigames/energy_slice/energy_slice_fire.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	var rules = Rules.new()
	_check(rules.lives == 3)
	_check(rules.cut(&"oil", 1.0).points == 10)
	_check(rules.cut(&"gas", 1.8).points == 20)
	_check(rules.cut(&"coal", 4.0).points == 10)
	_check(rules.score == 40)
	_check(rules.cut(&"solar", 5.0).mistake)
	_check(rules.lives == 2 and rules.combo == 0)
	for i in range(12):
		var outcome: Dictionary = rules.cut(&"oil", 10.0 + float(i) * 0.2)
		if i < 11:
			_check(not outcome.life_gained)
		else:
			_check(outcome.life_gained)
	_check(rules.lives == 3 and rules.recovery_progress == 0)
	rules.miss_fossil()
	_check(rules.lives == 2 and rules.combo == 0)
	_check(Rules.segment_hits_circle(Vector2.ZERO, Vector2(100, 0), Vector2(50, 20), 21.0))
	_check(not Rules.segment_hits_circle(Vector2.ZERO, Vector2(100, 0), Vector2(50, 40), 21.0))
	_check(not Rules.segment_hits_circle(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 21.0))
	_check_throws()
	_check_heat_curve()
	_check_model_fit()
	call_deferred("_check_scene")


func _check_scene() -> void:
	var packed := load("res://scenes/minigames/energy_slice.tscn") as PackedScene
	_check(packed != null)
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	_check(game.get_node_or_null("VBoxContainer") != null or game.get_child_count() > 0)
	game._start_game()
	_check(game._running and game.rules.lives == 3)
	_check(game._ready_in > 0.0)
	_check(Rules.is_fossil(game._next_kind))
	game.rules.lives = 2
	game.rules.recovery_progress = 5
	game._update_hud()
	_check(game._score_label.text != "" and game._life_label.text != "")
	game.rules.lives = 3
	game._update_hud()
	_check(game._hud.name == "ArcadeHud")
	_check(game._score_label.global_position.x < game.size.x * 0.25)
	_check(game._pause_button.global_position.x > game.size.x * 0.65)
	# Score and lives on the left, the pause corner target on the right.
	_check(game._hud.get_child_count() == 2)
	_check(game._pause_button.get_child_count() == 1)
	_check(game._pause_button.icon != null)
	_check(game._pause_button.text == game._t("pause"))
	_check(game._pause_button.size.x >= 160.0 and game._pause_button.size.y >= 160.0)
	_check(game._lives_row.get_child_count() == Rules.MAX_LIVES)
	var opening_interval: float = game._spawn_interval()
	game._elapsed = 95.0
	_check(game._spawn_interval() < opening_interval)
	game._elapsed = 0.0
	game._spawn_target()
	_check(game._targets.size() == 1)
	_check(Rules.is_fossil(game._targets[0].kind))
	_check(game._targets[0].has("lane"))
	var first_visual := game._targets[0].get("visual") as Node3D
	_check(first_visual != null)
	_check(not first_visual.find_children("*", "MeshInstance3D", true, false).is_empty())
	var original: Vector2 = game._targets[0].position
	game._advance_targets(0.1)
	_check(Vector2(game._targets[0].position).distance_to(original) > 5.0)
	game._split_target(game._targets[0])
	_check(game._fragments.size() == 2)
	for fragment in game._fragments:
		_check(fragment.visual is Node3D)
	game._start_game()
	_check(game._fragments.is_empty())
	# Spared renewables must leave the board without consuming a life or a spawn slot.
	game._targets.clear()
	game._targets.append({"kind": &"solar", "lane": 1,
		"position": Vector2(100, game._board_bottom() + 160.0),
		"velocity": Vector2(0, 100), "pace": 1.0, "radius": 42.0})
	var lives_before: int = game.rules.lives
	game._advance_targets(0.01)
	_check(game._targets.is_empty() and game.rules.lives == lives_before)
	# Opposite energy categories keep a free lane between them on compact screens.
	game._targets.append({"kind": &"water", "lane": 2,
		"position": Vector2(100, 200), "velocity": Vector2.ZERO,
		"pace": 1.0, "radius": 42.0})
	for attempt in range(80):
		game._elapsed = 25.0
		game._prepare_next_target()
		if Rules.is_fossil(game._next_kind):
			_check(game._next_lane < 0 or abs(game._next_lane - 2) >= 2)
	game._targets.clear()
	game._toggle_pause()
	_check(game._paused)
	game._toggle_pause()
	_check(not game._paused)
	game._toggle_pause()
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for locale in ["en", "de", "pt-br"]:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locales/%s.json" % locale))
		var words: Dictionary = table["ui"]["energy_slice"]
		for viewport_size in [Vector2(1920, 1080), Vector2(800, 600), Vector2(640, 480)]:
			game.size = viewport_size
			game._update_hud()
			await process_frame
			_check(game._score_label.global_position.x + game._score_label.get_combined_minimum_size().x
				< game._pause_button.global_position.x)
			game._show_overlay(words["title"], words["instructions"], words["start"], game._start_game)
			await process_frame
			_check(game._overlay_orb != null)
			_check(game._overlay.get_children().back() == game._overlay_orb)
			_check(is_equal_approx(game._overlay_orb.size.x * GlobalSettings.MARKER_ART_SHARE,
				GlobalSettings.MODULE_HAND_ART * UTFKctSettings.hand_scale()),
				"the overlay's hand is the module hand cursor's size")
			var panels: Array[Node] = game._overlay.find_children("*", "PanelContainer", true, false)
			var panel := panels.front() as Control if not panels.is_empty() else null
			_check(panel != null)
			var panel_rect := panel.get_global_rect()
			_check(panel_rect.position.x >= -1.0 and panel_rect.position.y >= -1.0)
			_check(panel_rect.end.x <= viewport_size.x + 1.0 and panel_rect.end.y <= viewport_size.y + 1.0)
			# Pause: the heading and three buttons in one row, no explanation.
			game._show_pause()
			await process_frame
			var row: Node = game._overlay.find_child("PauseActions", true, false)
			_check(row != null and row.get_child_count() == 3, "pause has three buttons in a row")
			if row != null and row.get_child_count() == 3:
				var first := row.get_child(0) as Control
				var last := row.get_child(2) as Control
				_check(is_equal_approx(first.global_position.y, last.global_position.y)
					and last.global_position.x > first.global_position.x, "the pause buttons sit side by side")
				_check(Rect2(Vector2.ZERO, viewport_size).grow(1.0).encloses(last.get_global_rect()),
					"%s %s: the pause buttons are on screen" % [locale, viewport_size])
			_check(game._overlay.find_children("*", "Label", true, false).size() == 1,
				"the pause card has only its heading as text")
	game.queue_free()
	await _check_dwell_rules(packed)
	await _check_readiness(packed)
	await _check_inferred_hand(packed)
	await _check_frozen_holder_keeps_the_hold(packed)
	_check_countdown_centring(packed)
	await _check_spawn_and_look(packed)
	await _check_difficulty_in_scene(packed)
	await _check_combo_fire(packed)
	_check_spawn_cue_gone()
	await _check_life_sticker(packed)
	await _check_combo_counter(packed)
	await _check_hand_size(packed)
	if _failures > 0:
		print("Energy slice rules and scene: FAIL (%d of %d checks)" % [_failures, _checks])
		quit(1)
		return
	print("Energy slice rules and scene: PASS (%d checks)" % _checks)
	quit(0)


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


## A Kinect body stays "tracked" with an inferred hand, but UTFKctInputManager
## freezes the cursor on it. A frozen cursor must not finish an overlay or
## pause hold, and it must not count as the player being ready.
func _check_inferred_hand(packed: PackedScene) -> void:
	var im := root.get_node(^"UTFKctInputManager")
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	await process_frame
	im.set("_active", null)
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT,
		UTFKctJointData.create(Vector3(0.2, 0.4, 1.8), UTFKctGenericJoint.Tracking.INFERRED))
	im.set("_state", state)
	im.set("_tracked", true)
	_check(im.is_player_tracked() and not im.is_hand_tracked(&"right"),
		"the test body is tracked with only an inferred hand")

	var buttons: Array[Button] = []
	game._collect_buttons(game._overlay, buttons)
	var on_start: Vector2 = buttons[0].get_global_rect().get_center()
	game._dwell_capture = false
	game._dwell_age = 10.0
	_point(game, on_start)
	for i in 60:
		_dwell_tick(game, 0.1)
	_check(not game._running, "an inferred hand does not complete the Start hold")
	_check(String(im.get_target_hand(game._target_id(buttons[0]))).is_empty()
		and im.get_hand_dwell_progress(&"right") == 0.0,
		"an inferred hand shows no charge on the overlay")

	game._close_overlay()
	game._start_game()
	for i in 20:
		im.set("_tracked", true)
		game._process(0.3)
	_check(game._phase == game.Phase.READY_CHECK and game._seen_for == 0.0,
		"an inferred hand does not pass the readiness check")

	# Drop straight into play to try the pause corner.
	game._phase = game.Phase.PLAY
	game._dwell_age = 10.0
	game._dwell_capture = false
	game._dwell_blocked.clear()
	_point(game, game._pause_button.get_global_rect().get_center())
	for i in 60:
		game._hand_speeds = {&"right": 0.0}
		_dwell_tick(game, 0.1)
	_check(not game._paused, "an inferred hand does not complete the pause hold")

	state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).tracking = UTFKctGenericJoint.Tracking.TRACKED
	for i in 60:
		game._hand_speeds = {&"right": 0.0}
		_dwell_tick(game, 0.1)
		if game._paused:
			break
	_check(game._paused, "the same hold completes once the hand is tracked again")

	im.set("_active", saved_active)
	im.set("_state", saved_state)
	game.queue_free()
	await process_frame


## Both hands rest on Start. The right hand charges; every fourth frame it
## drops to INFERRED for one frame. The hold pauses on those frames instead of
## restarting or passing to the left hand, and still completes.
func _check_frozen_holder_keeps_the_hold(packed: PackedScene) -> void:
	var im := root.get_node(^"UTFKctInputManager")
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	await process_frame
	game._show_overlay("t", "b", "s", game._start_game)
	await process_frame
	await process_frame
	im.set("_active", null)
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + Vector3(-0.1, 0.0, -0.3), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + Vector3(0.1, 0.0, -0.3), tracked))
	im.set("_state", state)
	im.set("_tracked", true)
	im.call("_reset_hands")
	im.call("_update_hands", 0.05)

	var buttons: Array[Button] = []
	game._collect_buttons(game._overlay, buttons)
	var on_start: Vector2 = buttons[0].get_global_rect().get_center()
	game._pointers = {&"left": on_start, &"right": on_start}
	game._dwell_capture = false
	game._dwell_age = 10.0
	game._dwell_blocked.clear()
	var right := state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	var holders: Array = []
	for i in 160:
		right.tracking = UTFKctGenericJoint.Tracking.INFERRED if i % 4 == 3 else tracked
		im.call("_update_hands", 0.05)
		game._pointers = {&"left": on_start, &"right": on_start}
		_dwell_tick(game, 0.05)
		if game._running:
			break
		var holder: StringName = im.get_target_hand(game._target_id(buttons[0]))
		if not holder in holders:
			holders.append(holder)
	_check(holders == [&"right"], "one INFERRED frame never hands the hold to the other hand (holders %s)" % str(holders))
	_check(game._running, "the flickering hand's hold still starts the round")

	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.call("_reset_hands")
	game.queue_free()
	await process_frame


## The countdown font has a wide right bearing; the digit is centred on its
## ink, not its advance width.
## Items start below the screen with their glow, carry an orb in the right colour, and the look settings reach the game.
func _check_spawn_and_look(packed: PackedScene) -> void:
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._start_game()
	for stagger: float in [0.0, 0.3]:
		for pace: float in [1.0, 1.6]:
			var launch: Dictionary = game.launch_for(stagger, pace)
			var radius: float = game._target_radius()
			var reach: float = radius * game.ORB_REACH
			_check(float(launch["y"]) - reach > game.size.y,
				"the orb's top edge starts below the screen (stagger %.1f, pace %.1f)" % [stagger, pace])
			var height := maxf(420.0, game.size.y)
			var gravity := height * 0.91 * pace * pace
			var old_y: float = game._board_bottom() + radius + stagger * game.size.y
			var old_vy := (1.12 + stagger * 0.20) * height * pace
			var old_peak := old_y - old_vy * old_vy / (2.0 * gravity)
			var vy := float(launch["vy"])
			var new_peak := float(launch["y"]) - vy * vy / (2.0 * gravity)
			_check(absf(new_peak - old_peak) < 0.5,
				"the throw still peaks at %.0f px (now %.0f)" % [old_peak, new_peak])
	game._create_target(&"oil", 0, 1.0, 0.0)
	game._create_target(&"wind", 2, 1.0, 0.0)
	var fossil: Dictionary = game._targets[game._targets.size() - 2]
	var clean: Dictionary = game._targets[game._targets.size() - 1]
	var orb: ColorRect = fossil["orb"]
	_check(is_instance_valid(orb) and orb.get_parent() == game._orb_layer, "a thrown item carries an orb")
	_check(orb.position.y > game.size.y, "the orb starts fully off screen")
	_check(float(fossil["radius"]) == game._target_radius(), "the hit radius is unchanged by the orb")
	var fossil_glow: Color = (orb.material as ShaderMaterial).get_shader_parameter(&"glow_color")
	var clean_glow: Color = (clean["orb"].material as ShaderMaterial).get_shader_parameter(&"glow_color")
	_check(fossil_glow.r > fossil_glow.b, "a fossil orb glows orange")
	_check(clean_glow.b > clean_glow.r, "a clean orb glows blue")
	game._free_target(fossil)
	_check(orb.is_queued_for_deletion(), "freeing a target frees its orb")

	# The look lives in the game settings; reduced motion in the module profile.
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var accessibility := root.get_node(^"UTFKctAccessibilityManager")
	var was := [settings.trail_style, settings.background_style, accessibility.call("get_profile")]
	var profile := UTFKctAccessibilityProfile.new()
	profile.reduced_motion = true
	settings.trail_style = 2
	settings.background_style = 1
	accessibility.call("set_profile", profile)
	_check(game.get_trail_style() == 2 and game.get_background_style() == 1, "the look settings reach the game")
	_check(game._look_reduced, "reduced motion from the profile reaches the game")
	settings.trail_style = was[0]
	settings.background_style = was[1]
	accessibility.call("set_profile", was[2])
	var trail: Node2D = load("res://minigames/energy_slice/hand_trail.gd").new()
	root.add_child(trail)
	trail.set_style(1, false)
	for i in 30:
		trail.feed(Vector2(40.0 + i * 30.0, 300.0), 1.0 / 60.0)
	_check(trail.sparkles_enabled(), "a moving hand sheds sparkles")
	var full: int = trail.sample_count()
	trail.set_style(1, true)
	_check(not trail.sparkles_enabled(), "reduced motion stops the sparkles")
	_check(trail.tail_seconds() < 0.2 and trail.sample_count() < full, "reduced motion shortens the tail")
	for i in 30:
		trail.feed(Vector2(940.0 + i * 30.0, 300.0), 1.0 / 60.0)
	_check(not trail.sparkles_enabled(), "and keeps them off while the hand moves")
	trail.clear()
	_check(not trail.visible and trail.sample_count() == 0, "clearing hides the trail")
	trail.queue_free()
	game.queue_free()


func _check_countdown_centring(packed: PackedScene) -> void:
	var game := packed.instantiate() as Control
	root.add_child(game)
	var label: Label = game._countdown_number
	label.text = "3"
	var font := label.get_theme_font(&"font")
	var font_size := label.get_theme_font_size(&"font_size")
	var shift: float = game.ink_shift(font, font_size, "3")
	game._centre_ink(label)
	var box: MarginContainer = game._countdown_box
	var moved := box.get_theme_constant(&"margin_left") - box.get_theme_constant(&"margin_right")
	_check(absf(float(moved) - shift * 2.0) <= 1.0,
		"the wrapper margin moves the ink onto the centre line")
	game.queue_free()


## Overlay buttons stay real Buttons, so a mouse click still works, but a hold
## follows the settings screen's rules: a button under the hand when the
## overlay opens waits for the hand to leave, and one hold presses once. The
## pause corner ignores a hand that is slicing past it.
func _check_dwell_rules(packed: PackedScene) -> void:
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	await process_frame
	var buttons: Array[Button] = []
	game._collect_buttons(game._overlay, buttons)
	var on_start: Vector2 = buttons[0].get_global_rect().get_center()
	# The hand is resting on Start as the overlay opens.
	_point(game, on_start)
	game._show_overlay("t", "b", "s", game._start_game)
	await process_frame
	await process_frame
	buttons.clear()
	game._collect_buttons(game._overlay, buttons)
	on_start = buttons[0].get_global_rect().get_center()
	_point(game, on_start)
	# The two frames above let the containers lay out, and the game's own
	# frames read the real (absent) hand. Restore the state _show_overlay
	# leaves, so the next tick is the overlay's first look at this hand.
	game._dwell_capture = true
	game._dwell_age = 0.0
	for i in 40:
		_dwell_tick(game, 0.1)
	_check(not game._running, "a button that was under the hand when it appeared ignores the hold")
	_point(game, Vector2(4, 4))
	_dwell_tick(game, 0.1)
	_point(game, on_start)
	for i in 40:
		_dwell_tick(game, 0.1)
		if game._running:
			break
	_check(game._running, "after leaving and coming back, a hold starts the round")

	var pause: Button = game._pause_button
	_point(game, Vector2(4, 4))
	_dwell_tick(game, 0.5)
	_point(game, pause.get_global_rect().get_center())
	for i in 40:
		game._hand_speeds = {&"right": 2000.0}
		_dwell_tick(game, 0.1)
	_check(not game._paused, "a hand sweeping fast across the pause corner does not pause")
	for i in 40:
		game._hand_speeds = {&"right": 0.0}
		_dwell_tick(game, 0.1)
		if game._paused:
			break
	_check(game._paused, "a hand held still on the pause corner pauses")
	game.queue_free()
	await process_frame


## Play starts only after the player has been seen for a moment, then counts
## down; losing the player during the count goes back to looking for them.
func _check_readiness(packed: PackedScene) -> void:
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._start_game()
	_check(game._phase == game.Phase.READY_CHECK)
	game._advance_readiness(0.5, false)
	_check(game._phase == game.Phase.READY_CHECK and game._seen_for == 0.0)
	game._advance_readiness(0.6, true)
	game._advance_readiness(0.6, true)
	_check(game._phase == game.Phase.COUNTDOWN)
	game._advance_readiness(1.0, true)
	_check(game._phase == game.Phase.COUNTDOWN)
	game._advance_readiness(0.1, false)
	_check(game._phase == game.Phase.READY_CHECK, "losing the player during the count goes back a step")
	game._advance_readiness(1.2, true)
	game._advance_readiness(1.0, true)
	game._phase = game.Phase.COUNTDOWN
	game._ready_in = 0.5
	game._update_prep()
	_check(game._countdown.visible and game._countdown_number.text == "1", "the count ends on 1")
	game._advance_readiness(1.0, true)
	game._update_prep()
	_check(game._phase == game.Phase.PLAY and not game._countdown.visible, "and play starts with nothing after the 1")
	game.queue_free()
	await process_frame


## Puts the right hand, the mouse's hand, at a screen point for the overlay.
func _point(game: Control, point: Vector2) -> void:
	game._pointers = {&"right": point}


## One frame of the overlay's holds: the scene claims buttons, then the
## module's holds charge, as UTFKctInputManager does on its own next frame.
func _dwell_tick(game: Control, delta: float) -> void:
	# A headless run has no tracker. UTFKctInputManager recomputes this flag on its
	# own next frame, so setting it only lasts for this call.
	var im := root.get_node(^"UTFKctInputManager")
	im.set("_tracked", true)
	game._update_dwell(delta)
	var holds: Node = im.get("_holds")
	for hand: StringName in im.get_pointer_ids():
		holds.call("feed", hand, im.is_hand_pointing(hand), delta)


## The throw module on its own: Normal keeps the original parabola, Easy
## hovers then falls on ramping gravity, Hard's angled and high throws.
func _check_throws() -> void:
	var g := 900.0
	var step := 1.0 / 60.0
	# Normal: the same launch maths and the same integration step as before.
	var launch := Throws.launch(1080.0, 974.0, 50.0, 1.0 / 0.7, 0.0, 1.0)
	var old_g := 1080.0 * 0.91
	var old_vy := 1.12 * 1080.0
	var old_peak := 974.0 + 50.0 - old_vy * old_vy / (2.0 * old_g)
	var vy := float(launch["vy"])
	_check(is_equal_approx(Throws.gravity(1080.0, 1.0), old_g), "Normal gravity is unchanged")
	_check(absf(float(launch["y"]) - vy * vy / (2.0 * old_g) - old_peak) < 0.5, "Normal still peaks where it did")
	_check(float(launch["y"]) > 1080.0 + 50.0 / 0.7, "Normal still starts below the screen")
	var normal := Throws.new_state(Throws.NORMAL, Throws.Throw.STRAIGHT)
	normal["position"] = Vector2(100, 1200)
	normal["velocity"] = Vector2(20, -1000)
	Throws.advance(normal, step, g)
	var expected := Vector2(20, -1000 + g * step)
	_check(Vector2(normal.velocity).is_equal_approx(expected)
		and Vector2(normal.position).is_equal_approx(Vector2(100, 1200) + expected * step),
		"a Normal step is the old semi-implicit step")

	# Easy: gravity depends only on speed, weakens inside the window, and never reaches zero.
	var easy := Throws.new_state(Throws.EASY, Throws.Throw.STRAIGHT)
	easy["position"] = Vector2(500, 1200)
	easy["velocity"] = Vector2(0, Throws.easy_vy_for_peak(1200.0, 500.0, g))
	var window := Throws.easy_window(g)
	var highest := INF
	var lowest_share := 1.0
	var window_seconds := 0.0
	var window_top := INF
	var window_bottom := -INF
	var always_accelerating := true
	var full_outside := true
	var frames := 0
	while float(Vector2(easy.velocity).y) < window * 1.5 and frames < 1200:
		var speed_before := float(Vector2(easy.velocity).y)
		Throws.advance(easy, step, g)
		frames += 1
		var speed_after := float(Vector2(easy.velocity).y)
		var share := float(easy.time_scale)
		always_accelerating = always_accelerating and speed_after > speed_before
		lowest_share = minf(lowest_share, share)
		var at_y := float(Vector2(easy.position).y)
		highest = minf(highest, at_y)
		if absf(speed_before) < window:
			window_seconds += step
			window_top = minf(window_top, at_y)
			window_bottom = maxf(window_bottom, at_y)
		else:
			full_outside = full_outside and is_equal_approx(share, 1.0)
	_check(absf(highest - 500.0) < 15.0, "an Easy throw peaks where it was aimed (%.1f)" % highest)
	_check(full_outside, "full gravity outside the window, going up and coming down")
	_check(lowest_share >= Config.EASY_SLOW_MIN_GRAVITY and lowest_share < Config.EASY_SLOW_MIN_GRAVITY + 0.05,
		"gravity eases down to the configured minimum (%.3f)" % lowest_share)
	_check(always_accelerating, "the speed changes on every frame, so the item never stops at its peak")
	var expected_seconds := 2.0 * Config.EASY_SLOW_WINDOW_SECONDS * log(1.0 / Config.EASY_SLOW_MIN_GRAVITY) / (1.0 - Config.EASY_SLOW_MIN_GRAVITY)
	_check(absf(window_seconds - expected_seconds) < 0.1, "the item spends about %.2f s in the window (%.2f)" % [expected_seconds, window_seconds])
	_check(window_bottom - window_top > 40.0, "and visibly moves while in it (%.0f px)" % (window_bottom - window_top))
	_check(absf(Throws.easy_gravity_share(-window * 0.5, g) - Throws.easy_gravity_share(window * 0.5, g)) < 0.001,
		"the window is the same going up and coming down")
	var calm_rng := RandomNumberGenerator.new()
	calm_rng.seed = 11
	var heights := {}
	var others: Array = []
	for i in 400:
		var height := Throws.pick_float_peak(300.0, 80.0, others, 280.0, 700.0, -INF, 0.0, 24.0, calm_rng)
		heights[snappedi(height, 30)] = true
	_check(heights.size() >= 10, "rolled peaks spread over the band (%d heights)" % heights.size())
	var step_rng := RandomNumberGenerator.new()
	step_rng.seed = 12
	var last := 400.0
	var far_enough := true
	for i in 200:
		var next := Throws.pick_float_peak(300.0, 80.0, others, 280.0, 700.0, last, 100.0, 24.0, step_rng)
		far_enough = far_enough and absf(next - last) >= 100.0
		last = next
	_check(far_enough, "each throw peaks away from the one before")
	var blocked := [{"x": 300.0, "y": 490.0, "reach": 80.0}]
	var clear := true
	for i in 200:
		var height := Throws.pick_float_peak(320.0, 80.0, blocked, 280.0, 700.0, -INF, 0.0, 24.0, step_rng)
		clear = clear and Throws.spot_clear(320.0, height, 80.0, blocked, 24.0)
	_check(clear, "a peak never lands on a floating neighbour")
	var wall: Array = []
	for y in range(280, 720, 40):
		wall.append({"x": 320.0, "y": float(y), "reach": 80.0})
	_check(is_nan(Throws.pick_float_peak(320.0, 80.0, wall, 280.0, 700.0, -INF, 0.0, 24.0, step_rng)),
		"with no clear height the throw is held back")

	# Hard: the mix, angled throws from an edge toward the far side, high throws above the top.
	_check(Throws.pick_throw(0.0) == Throws.Throw.ANGLED and Throws.pick_throw(0.4) == Throws.Throw.HIGH
		and Throws.pick_throw(0.99) == Throws.Throw.STRAIGHT, "Hard mixes angled, high and straight throws")
	var width := 1920.0
	for from_left: bool in [true, false]:
		for roll: float in [0.0, 0.5, 1.0]:
			var share := Throws.edge_share(from_left, roll)
			var gap := share if from_left else 1.0 - share
			_check(gap > 0.0 and gap <= 0.08, "an angled throw starts near its edge (%.3f)" % share)
		for cross: float in [Throws.HARD_CROSS_MIN, Throws.HARD_CROSS_MAX]:
			var vx := Throws.angled_vx(width, from_left, cross, -1500.0, g)
			_check((vx > 0.0) == from_left, "an angled throw heads for the far side")
			var travelled := absf(vx) * Throws.flight_seconds(-1500.0, g)
			_check(travelled >= width * 0.5 - 1.0 and travelled <= width + 1.0,
				"an angled throw crosses 50 to 100% of the width (%.0f px)" % travelled)
	for over: float in [Throws.HARD_HIGH_OVER_MIN, Throws.HARD_HIGH_OVER_MAX]:
		var high_vy := Throws.high_vy(1200.0, 1080.0, over, g)
		var high_peak := 1200.0 - high_vy * high_vy / (2.0 * g)
		_check(high_peak < 0.0 and absf(high_peak + over * 1080.0) < 0.5,
			"a high throw peaks above the top (%.0f px)" % high_peak)


func _check_heat_curve() -> void:
	_check(ComboFire.heat_for(1, 0.0) == 0.0, "no heat below combo 2")
	_check(ComboFire.heat_for(2, 0.0) > 0.0 and ComboFire.heat_for(2, 0.0) < 0.3, "heat starts small at combo 2")
	_check(ComboFire.heat_for(5, 0.0) > ComboFire.heat_for(3, 0.0), "heat rises with the combo")
	_check(ComboFire.heat_for(8, 0.0) == 1.0 and ComboFire.heat_for(20, 0.0) == 1.0, "full heat from combo 8")
	_check(ComboFire.heat_for(8, Rules.COMBO_WINDOW + 0.01) == 0.0, "no heat once the combo window lapses")


## Every model is centred on its bounds and fitted to a longest side of 1,
## with every node transform counted, so it spins about its middle.
func _check_model_fit() -> void:
	for kind: StringName in Rules.FOSSILS + Rules.RENEWABLES:
		var actor := Visuals.create_target(kind, Visuals.STYLE_KENNEY)
		var model := actor.get_child(0) as Node3D
		var bounds := Visuals.bounds_in(model)
		_check(bounds.get_center().length() < 0.01,
			"the %s model is centred (%s)" % [kind, bounds.get_center()])
		var span := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
		_check(absf(span - 1.0) < 0.01, "the %s model's longest side is 1 (%.3f)" % [kind, span])
		_check(Visuals.bounds_in(actor).get_center().length() < 0.01, "the tilted %s stays centred" % kind)
		_check(not actor.find_children("Outline", "MeshInstance3D", true, false).is_empty(),
			"the %s model has an outline" % kind)
		actor.free()
	var piece := Visuals.create_fragment(&"coal", 1, Visuals.STYLE_KENNEY)
	_check(not piece.find_children("Outline", "MeshInstance3D", true, false).is_empty(), "a cut piece has an outline")
	piece.free()
	var fallback := Visuals.create_target(&"wind", Visuals.STYLE_STYLIZED)
	_check(not fallback.find_children("*", "MeshInstance3D", true, false).is_empty(),
		"style 1 shows a model whether or not set B is imported")
	fallback.free()


## Difficulty is read when a round starts; Hard's angled throws spawn on an
## edge lane, and anything leaving past a side edge is a miss for fossils only.
func _check_difficulty_in_scene(packed: PackedScene) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var was_difficulty := settings.difficulty
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	settings.difficulty = GameSettings.DIFFICULTY_EASY
	game._start_game()
	_check(game._difficulty == Throws.EASY, "the round reads Easy from the settings")
	var worst_gap := INF
	var peaks := {}
	var floated := 0
	for frame in 2400:
		game._spawn_in -= 1.0 / 60.0
		if game._spawn_in <= 0.0:
			game._spawn_in = game._spawn_interval() if game._spawn_target() else 0.25
		game._advance_targets(1.0 / 60.0)
		for i in game._targets.size():
			var one: Dictionary = game._targets[i]
			if absf(float(Vector2(one.velocity).y)) < Throws.easy_window(game._gravity(float(one.pace))):
				floated += 1
				peaks[snappedi(float(one.peak_y), 20)] = true
				for k in range(i + 1, game._targets.size()):
					var other: Dictionary = game._targets[k]
					if absf(float(Vector2(other.velocity).y)) < Throws.easy_window(game._gravity(float(other.pace))):
						var reach: float = (float(one.radius) + float(other.radius)) * game.ORB_REACH
						worst_gap = minf(worst_gap, Vector2(one.position).distance_to(other.position) - reach)
		game._targets = game._targets.filter(func(one: Dictionary) -> bool:
			var live: bool = Vector2(one.position).y < game.size.y + 200.0
			if not live:
				game._free_target(one)
			return live)
	_check(floated > 0 and worst_gap >= 0.0, "no two Easy items overlap while floating (closest gap %.0f px)" % worst_gap)
	_check(peaks.size() >= 5, "Easy items float at different heights (%d heights)" % peaks.size())
	for one: Dictionary in game._targets:
		game._free_target(one)
	game._targets.clear()
	game._create_target(&"oil", 1, 1.0, 0.0)
	_check(int(game._targets.back()["difficulty"]) == Throws.EASY, "an Easy round throws Easy throws")

	settings.difficulty = GameSettings.DIFFICULTY_HARD
	game._start_game()
	_check(game._difficulty == Throws.HARD, "the round reads Hard from the settings")
	game._create_target(&"oil", 0, 1.0, 0.0,
		{"throw": Throws.Throw.ANGLED, "from_left": true, "x_share": 0.05, "cross": 0.8})
	var angled: Dictionary = game._targets.back()
	_check(Vector2(angled.position).x <= game.size.x * 0.08 and Vector2(angled.velocity).x > 0.0,
		"an angled throw starts at the left edge and heads right")
	game._create_target(&"gas", 2, 1.0, 0.0, {"throw": Throws.Throw.HIGH, "over": 0.25})
	var high: Dictionary = game._targets.back()
	var high_vy := float(Vector2(high.velocity).y)
	var high_peak: float = Vector2(high.position).y - high_vy * high_vy / (2.0 * game._gravity(1.0))
	_check(high_peak < 0.0, "a high throw peaks above the top of the screen")
	for attempt in 120:
		game._elapsed = 25.0
		game._prepare_next_target()
		if int(game._next_plan.get("throw", -1)) == Throws.Throw.ANGLED:
			var share := float(game._next_plan["x_share"])
			_check(game._next_lane == (0 if share < 0.5 else game.LANES - 1), "an angled throw takes its edge lane")
			_check(share <= 0.08 or share >= 0.92, "an angled throw spawns near an edge")
			_check(game._lane_safe(game._next_lane, game._next_kind), "an angled throw keeps lane safety")
	game._start_game()

	var lives_before: int = game.rules.lives
	game._targets.append({"kind": &"coal", "lane": 0, "position": Vector2(-200, 300),
		"velocity": Vector2(-100, 0), "pace": 1.0, "radius": 42.0})
	game._advance_targets(0.01)
	_check(game._targets.is_empty() and game.rules.lives == lives_before - 1,
		"a fossil leaving past the left edge costs a life")
	_check(game._feedback.active_kinds().has(game.Stickers.Kind.BAD), "and shows the miss sticker")
	var miss_sticker: Dictionary = game._feedback._stickers.back()
	_check(miss_sticker.text == "-1" and miss_sticker.emote == game.LIFE_EMOTE, "a miss shows -1 with a heart")
	_check(game.rules.score == 0, "and costs no points")
	game._targets.append({"kind": &"solar", "lane": 4, "position": Vector2(game.size.x + 200.0, 300),
		"velocity": Vector2(100, 0), "pace": 1.0, "radius": 42.0})
	game._advance_targets(0.01)
	_check(game._targets.is_empty() and game.rules.lives == lives_before - 1,
		"a clean item leaving past the right edge is simply removed")
	game._targets.append({"kind": &"oil", "lane": 2, "position": Vector2(300, -400),
		"velocity": Vector2(0, -50), "pace": 1.0, "radius": 42.0})
	game._advance_targets(0.01)
	_check(game._targets.size() == 1, "going above the top is not a miss")
	settings.difficulty = was_difficulty
	game.queue_free()
	await process_frame


## Items only appear by rising in from off screen; _check_spawn_and_look covers where they start.
func _check_spawn_cue_gone() -> void:
	var source := FileAccess.get_file_as_string("res://minigames/energy_slice/energy_slice.gd")
	_check(not source.contains("cue_x") and not source.contains("_board_top"), "nothing draws a cue before a throw")


## A throw of [param kind], placed on a short sweep and cut by it.
func _cut(game: Control, kind: StringName) -> void:
	game._create_target(kind, 1, 1.0, 0.0)
	game._targets.back()["position"] = Vector2(400.0, 400.0)
	game._slice_between(Vector2(340.0, 400.0), Vector2(460.0, 400.0))


func _check_life_sticker(packed: PackedScene) -> void:
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._start_game()
	game.rules.score = 70
	var lives_before: int = game.rules.lives
	_cut(game, &"solar")
	var sticker: Dictionary = game._feedback._stickers.back()
	_check(sticker.text == "-1" and sticker.emote == game.LIFE_EMOTE and sticker.kind == game.Stickers.Kind.BAD,
		"cutting a renewable shows a red -1 with a heart")
	_check(is_equal_approx(sticker.scale, game.NUMBER_SCALE) and is_equal_approx(sticker.hold, game.NUMBER_HOLD),
		"at the small number's size and time")
	_check(game.rules.lives == lives_before - 1 and game.rules.score == 70, "it costs a life and no points")
	game.queue_free()
	await process_frame


func _check_combo_counter(packed: PackedScene) -> void:
	var words := {"en": "x%d combo", "de": "x%d Serie", "pt-br": "x%d combo"}
	var locales := root.get_node(^"LocalizationManager")
	var was_locale: String = locales.call("get_locale")
	for locale: String in words:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locales/%s.json" % locale))
		_check(table["ui"]["energy_slice"].get("combo") == words[locale], "%s has the combo string" % locale)
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._start_game()
	var feedback: Control = game._feedback
	_cut(game, &"oil")
	_check(game.rules.combo == 1 and feedback.counter().is_empty(), "a first cut shows no counter")
	_cut(game, &"oil")
	var first: Dictionary = feedback.counter()
	_check(not first.is_empty() and first.text == game._t("combo") % 2 and first.kind == feedback.Kind.BONUS,
		"the second cut in a row shows the counter")
	_check(game.get("TEXT_KEYS").has("combo"), "its key is registered")
	_check(absf(first.tilt) <= feedback.TILT, "with a slight tilt")
	var greens: Array = feedback._stickers.filter(func(one: Dictionary) -> bool:
		return one.kind == feedback.Kind.GOOD)
	_check(not greens.is_empty(), "the +N at the cut stays")
	feedback._process(0.5)
	_cut(game, &"oil")
	var counters: Array = feedback._stickers.filter(func(one: Dictionary) -> bool: return one.counter)
	_check(counters.size() == 1 and counters[0].text == game._t("combo") % 3 and float(counters[0].age) == 0.0,
		"a new combo replaces the one showing")
	feedback._process(float(counters[0].hold) + feedback.POP_SECONDS - 0.05)
	_check(not feedback.counter().is_empty(), "it holds about %.1f s" % Config.COMBO_COUNTER_HOLD)
	feedback._process(feedback.LEAVE_SECONDS + 0.1)
	_check(feedback.counter().is_empty(), "then fades away")

	_cut(game, &"oil")
	game.rules.combo = 5
	game._show_combo()
	game._targets.append({"kind": &"coal", "lane": 0, "position": Vector2(-200, 300),
		"velocity": Vector2(-100, 0), "pace": 1.0, "radius": 42.0})
	game._advance_targets(0.01)
	_check(feedback.counter().is_empty(), "a missed fossil takes the counter down with the combo")

	var accessibility := root.get_node(^"UTFKctAccessibilityManager")
	var was_profile = accessibility.call("get_profile")
	var calm := UTFKctAccessibilityProfile.new()
	calm.reduced_motion = true
	accessibility.call("set_profile", calm)
	game.rules.combo = 5
	game._show_combo()
	_check(float(feedback.counter().tilt) == 0.0, "reduced motion leaves the tilt out")
	accessibility.call("set_profile", was_profile)

	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	game.rules.score = 124500
	for dyslexic: bool in [false, true]:
		GameFonts.apply(dyslexic)
		for locale: String in words:
			locales.call("set_locale", locale)
			for viewport_size: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(800, 600), Vector2(640, 480)]:
				game.size = viewport_size
				game._update_hud()
				await process_frame
				await process_frame
				game.rules.combo = 128
				game._show_combo()
				var reach: Rect2 = feedback.counter_reach()
				var where := "%s %s dyslexic %s" % [locale, viewport_size, dyslexic]
				_check(reach.end.x <= game._pause_button.position.x, "%s: the counter stays clear of pause" % where)
				_check(not reach.intersects(game._hud_row.get_rect()), "%s: and of the score" % where)
				_check(Rect2(Vector2.ZERO, viewport_size).encloses(reach), "%s: and on screen" % where)
	GameFonts.apply(false)
	locales.call("set_locale", was_locale)
	game.queue_free()
	await process_frame


func _check_hand_size(packed: PackedScene) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var was_size: int = settings.slice_hand_size
	settings.slice_hand_size = Config.HAND_SIZE_MIN
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._start_game()
	game._close_overlay()
	var scale: float = game._trail_width() / Config.TRAIL_WIDTH
	game._hands = {&"right": Vector2(300.0, 300.0)}
	game._update_trails(1.0 / 60.0)
	var trail: Node2D = game._hand_trails[&"right"]
	_check(is_equal_approx(trail._head.size.x, GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MIN) * scale),
		"the smallest sphere is as tall as the smallest hand cursor")
	_check(is_equal_approx(trail._bloom.size.x, trail._head.size.x * Config.HAND_GLOW_SCALE), "with its glow around it")

	# A target just past the smallest sphere's hit radius.
	var sweep_y := 400.0
	var beyond: float = game._target_radius() + Config.HIT_SLACK + 10.0
	game._create_target(&"oil", 1, 1.0, 0.0)
	var target: Dictionary = game._targets.back()
	target["position"] = Vector2(400.0, sweep_y + beyond)
	var count: int = game._targets.size()
	game._slice_between(Vector2(340.0, sweep_y), Vector2(460.0, sweep_y))
	_check(game._targets.size() == count, "the smallest sphere misses an item out of reach")

	settings.slice_hand_size = Config.HAND_SIZE_MAX
	root.get_node(^"SaveManager").settings_changed.emit(settings)
	_check(game._hand_size == Config.HAND_SIZE_MAX, "a settings change reaches the game")
	game._update_trails(1.0 / 60.0)
	_check(is_equal_approx(trail._head.size.x, GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MAX) * scale), "and grows the sphere")
	_check(trail.sphere_fill == 1.0, "and its solid core fills it")
	_check(is_equal_approx(trail._bloom.size.x, trail._head.size.x * Config.HAND_GLOW_SCALE), "and its glow")
	var extra := (GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MAX) - GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MIN)) * 0.5 * scale
	_check(is_equal_approx(game._hand_reach(), extra), "half the extra diameter goes to the hit radius")
	var far: float = game._target_radius() + Config.HIT_SLACK + extra + 10.0
	game._create_target(&"oil", 2, 1.0, 0.0)
	game._targets.back()["position"] = Vector2(1000.0, sweep_y + far)
	count = game._targets.size()
	game._slice_between(Vector2(940.0, sweep_y), Vector2(1060.0, sweep_y))
	_check(game._targets.size() == count, "the biggest sphere still misses past its reach")
	game._slice_between(Vector2(340.0, sweep_y), Vector2(460.0, sweep_y))
	_check(game._targets.size() == count - 1, "and cuts the item the smallest one missed")

	settings.slice_hand_size = Config.HAND_SIZE_MIN
	game._start_game()
	_check(game._hand_size == Config.HAND_SIZE_MIN, "a round start reads the size")
	settings.slice_hand_size = Config.HAND_SIZE_MAX * 4
	game._start_game()
	_check(game._hand_size == Config.HAND_SIZE_MAX, "too large a value is clamped")
	settings.slice_hand_size = 1
	game._start_game()
	_check(game._hand_size == Config.HAND_SIZE_MIN, "too small a value is clamped")
	_check(game._hand_reach() == 0.0, "and the smallest sphere adds no reach")
	settings.slice_hand_size = was_size
	game.queue_free()
	await process_frame


## Combo fire exists with extra graphics on, or always when
## GlobalSettings.COMBO_FIRE_ALWAYS is set; its heat follows the combo and
## drops away once the combo window lapses.
func _check_combo_fire(packed: PackedScene) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var was_extra := settings.extra_graphics
	settings.extra_graphics = false
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	game._apply_look()
	game._start_game()
	game._phase = game.Phase.PLAY
	game.rules.combo = 6
	game.rules.last_cut_time = game._elapsed
	game._create_target(&"oil", 1, 1.0, 0.0)
	game._split_target(game._targets.pop_back())
	await process_frame
	var always: bool = load("res://data/global_settings.gd").COMBO_FIRE_ALWAYS
	if always:
		_check(game._fire != null, "with extra graphics off, COMBO_FIRE_ALWAYS still builds the fire")
	else:
		_check(game._fire == null and game.find_child("ComboFire", true, false) == null
			and game.find_child("FireGlow", true, false) == null, "with extra graphics off, no fire nodes exist")
		_check(game._heat == 0.0, "and no heat is tracked")
		var overlays := 0
		for part in game._fragments:
			for mesh: MeshInstance3D in (part.visual as Node3D).find_children("*", "MeshInstance3D", true, false):
				if mesh.material_overlay != null:
					overlays += 1
		_check(overlays == 0, "and cut pieces carry no fire")

	settings.extra_graphics = true
	game._apply_look()
	_check(game._fire != null and game._fire.glow.get_parent() == game, "extra graphics build the fire")
	_check(game._fire.glow.get_index() < game._orb_layer.get_index(), "the fire glow sits under the props")
	game.rules.combo = 4
	game.rules.last_cut_time = game._elapsed
	for i in 10:
		game._update_fire(0.1)
	var warm: float = game._heat
	_check(warm > 0.3, "heat rises with the combo (%.2f)" % warm)
	game.rules.combo = 8
	for i in 10:
		game._update_fire(0.1)
	_check(game._heat > warm, "a longer combo burns hotter (%.2f)" % game._heat)
	game._create_target(&"coal", 1, 1.0, 0.0)
	game._split_target(game._targets.pop_back())
	var burning: Dictionary = game._fragments.back()
	_check(burning.has("fire"), "a fossil cut mid-combo catches fire")
	game._elapsed += Rules.COMBO_WINDOW + 0.1
	for i in 40:
		game._update_fire(0.1)
	_check(game._heat < 0.01, "heat drops once the combo window lapses (%.3f)" % game._heat)
	game.rules.last_cut_time = game._elapsed
	for i in 10:
		game._update_fire(0.1)
	game.rules.miss_fossil()
	for i in 40:
		game._update_fire(0.1)
	_check(game._heat < 0.01, "heat drops when a miss resets the combo")

	var fire: Node = game._fire
	for i in 600:
		fire.tick(1.0 / 60.0, 1.0, {&"left": Vector2(100, 100), &"right": Vector2(300, 100)}, 26.0, game.size)
		fire.flare(Vector2(200, 200), 1.0, 26.0)
		fire.burst(Vector2(200, 200), 12)
		fire.smoulder(Vector2(200, 200), 1.0, 1.0 / 60.0)
	_check(fire.live_particles() > 0 and fire.live_particles() <= fire.CAPACITY, "full heat stays within the particle limit")
	fire.set_calm(true)
	fire.tick(1.0 / 60.0, 1.0, {&"right": Vector2(300, 100)}, 26.0, game.size)
	fire.flare(Vector2(200, 200), 1.0, 26.0)
	_check(fire.live_particles() == 0, "calm mode shows no particles")
	fire.set_calm(false)
	settings.extra_graphics = false
	game._apply_look()
	if always:
		_check(game._fire == fire, "turning extra graphics off keeps the fire")
	else:
		_check(game._fire == null and fire.is_queued_for_deletion(), "turning extra graphics off frees the fire")
	settings.extra_graphics = was_extra
	game._apply_look()
	game.queue_free()
	await process_frame
