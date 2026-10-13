extends SceneTree

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")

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
	# Two HUD groups: score and lives on the left, the pause corner target on
	# the right. The pause target carries an icon and its name, plus the bar
	# that shows the hold filling.
	_check(game._hud.get_child_count() == 2)
	_check(game._pause_button.get_child_count() == 1)
	_check(game._pause_button.icon != null)
	_check(game._pause_button.text == game._t("pause"))
	_check(game._pause_button.size.x >= 160.0 and game._pause_button.size.y >= 160.0)
	_check(game._lives_row.get_child_count() == Rules.MAX_LIVES)
	# A packed camera mask becomes a single reusable, translucent texture.
	var mask := PackedByteArray()
	mask.resize(424)
	var center_index := 26 * 64 + 32
	mask[center_index >> 3] = 1 << (center_index & 7)
	game._apply_silhouette({"width": 64, "height": 53, "bits": mask,
		"body_id": 7, "timestamp_ms": Time.get_ticks_msec()})
	_check(game._silhouette_visible and game._silhouette_texture != null)
	_check(game._silhouette_texture.get_size() == Vector2(64, 53))
	var mask_image: Image = game._silhouette_texture.get_image()
	var core_pixel := mask_image.get_pixel(32, 26)
	_check(core_pixel.a > 0.2)
	var backdrop := Color("101827")
	var displayed_pixel := backdrop.lerp(core_pixel, core_pixel.a)
	_check(displayed_pixel.get_luminance() - backdrop.get_luminance() > 0.12,
		"The camera silhouette must be visible over the dark playfield")
	_check(mask_image.get_pixel(0, 0).a == 0.0)
	for dimensions in [Vector2i(48, 40), Vector2i(32, 27)]:
		var smaller := PackedByteArray()
		smaller.resize((dimensions.x * dimensions.y + 7) / 8)
		var midpoint: int = (dimensions.y / 2) * dimensions.x + dimensions.x / 2
		smaller[midpoint >> 3] = 1 << (midpoint & 7)
		game._apply_silhouette({"width": dimensions.x, "height": dimensions.y,
			"bits": smaller, "body_id": 7, "timestamp_ms": Time.get_ticks_msec() + dimensions.x})
		_check(game._silhouette_visible)
		_check(game._silhouette_texture.get_size() == Vector2(dimensions),
			"Changing mask dimensions recreates the texture")
	game._apply_silhouette({})
	_check(not game._silhouette_visible)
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
			var panels: Array[Node] = game._overlay.find_children("*", "PanelContainer", true, false)
			var panel := panels.front() as Control if not panels.is_empty() else null
			_check(panel != null)
			var panel_rect := panel.get_global_rect()
			_check(panel_rect.position.x >= -1.0 and panel_rect.position.y >= -1.0)
			_check(panel_rect.end.x <= viewport_size.x + 1.0 and panel_rect.end.y <= viewport_size.y + 1.0)
	game.queue_free()
	await _check_dwell_rules(packed)
	await _check_readiness(packed)
	await _check_inferred_hand(packed)
	await _check_frozen_holder_keeps_the_hold(packed)
	_check_countdown_centring(packed)
	await _check_spawn_and_look(packed)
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
	_check(game._dwell_button == null and game._dwell_time == 0.0,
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
	for i in 80:
		right.tracking = UTFKctGenericJoint.Tracking.INFERRED if i % 4 == 3 else tracked
		im.call("_update_hands", 0.05)
		game._pointers = {&"left": on_start, &"right": on_start}
		_dwell_tick(game, 0.05)
		if game._running:
			break
		if not game._dwell_hand in holders:
			holders.append(game._dwell_hand)
	_check(holders == [&"right"], "one INFERRED frame never hands the hold to the other hand (holders %s)" % str(holders))
	_check(game._running, "the flickering hand's hold still starts the round")

	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.call("_reset_hands")
	game.queue_free()
	await process_frame


## The countdown font has a wide right bearing; the digit is centred on its
## ink, not its advance width.
## Items start below the screen with their glow, still peak where they used
## to, carry an orb in the right colour, and the look settings reach the game.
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
	_check(absf(shift) > 5.0, "the countdown font's ink is off its advance centre (shift %.1f)" % shift)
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
	for i in 4:
		game._advance_readiness(1.0, true)
	_check(game._phase == game.Phase.PLAY and game._go_time > 0.0)
	game.queue_free()
	await process_frame


## Puts the right hand, the mouse's hand, at a screen point for the overlay.
func _point(game: Control, point: Vector2) -> void:
	game._pointers = {&"right": point}


func _dwell_tick(game: Control, delta: float) -> void:
	# A headless run has no tracker. UTFKctInputManager recomputes this flag on its
	# own next frame, so setting it only lasts for this call.
	root.get_node(^"UTFKctInputManager").set("_tracked", true)
	game._update_dwell(delta)
