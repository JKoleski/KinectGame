## Regression for lobby seats reaching the actual shared Energy Slice round.
## godot --headless --path . --script tests/test_energy_slice_multiplayer.gd
## With a real renderer, -- --capture=output.png saves both player shadows.
extends SceneTree

const GAME := "res://scenes/minigames/energy_slice.tscn"
const FRAME := 1.0 / 30.0

var _im: Node
var _clock := 10000
var _bodies: Array[UTFKctPlayerInputState] = []
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_im = root.get_node(^"UTFKctInputManager")
	var saved_active = _im.get("_active")
	_im.set("_active", null)
	_im.set_process(false)
	_im.set_test_kinect_available(true)
	_im.set_cursor_mode(&"follow")
	_im.set_max_players(2)
	_im.open_lobby_session()
	_bodies = [_body(101, -0.5), _body(202, 0.5)]
	_step(30)
	_check(_im.get_roster().occupied_count() == 2, "two players join the real lobby session")
	_im.close_lobby_session(true)
	_check(_im.get_pointer_ids() == [&"p1", &"p2"], "both seats survive lobby Start")

	var game := (load(GAME) as PackedScene).instantiate() as Control
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game._start_game()
	await process_frame
	game._process(1.1)
	game._process(3.1)
	_check(game._phase == game.Phase.PLAY, "the shared round reaches play")
	_check(game._hands.has(&"p1") and game._hands.has(&"p2"), "both seated players can slice during play")
	_check(game._player_cursors != null, "player-labelled hand cursors remain visible during play")
	_check(_trail_visible(game, &"p1") and _trail_visible(game, &"p2"), "both players have visible gameplay trails")
	await _check_masks(game)

	# Put an oil target on P2's real cursor movement, with P1 held still.
	var before := _screen_pointer(game, &"p2")
	_bodies[1].get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x += 0.16
	_step(12)
	var after := _screen_pointer(game, &"p2")
	_check(before.distance_to(after) > 18.0, "P2's simulated hand makes a slicing movement")
	game._create_target(&"oil", 0, 1.0, 0.0)
	game._targets.back()["position"] = before.lerp(after, 0.5)
	game._read_hands(FRAME)
	game._handle_cut()
	_check(game.rules.score == 10 and game._targets.is_empty(), "P2 slices oil and contributes to the shared score")

	# The lead can leave briefly while the other participant keeps playing.
	_bodies.remove_at(0)
	_step(1)
	_check(not _im.is_player_tracked() and _im.is_hand_tracked(&"p2"), "only P2 remains tracked during the lead's grace period")
	var elapsed: float = game._elapsed
	game._process(0.05)
	_check(game._elapsed > elapsed, "the shared round continues while P2 is present")
	_check(_trail_visible(game, &"p2"), "P2's trail remains visible while P1 is lost")
	game._phase = game.Phase.READY_CHECK
	game._seen_for = 0.0
	game._process(1.1)
	game._process(3.1)
	_check(game._phase == game.Phase.PLAY, "P2 can pass readiness without the lead")

	# An inferred hand cannot cut, and its first tracked frame has no old sweep.
	var right := _bodies[0].get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	right.tracking = UTFKctGenericJoint.Tracking.INFERRED
	_step(1)
	game._read_hands(FRAME)
	_check(not game._hands.has(&"p2") and not game._anchors.has(&"p2"), "P2's inferred hand loses its cut anchor")
	right.tracking = UTFKctGenericJoint.Tracking.TRACKED
	right.position.x -= 0.08
	_step(1)
	game._read_hands(FRAME)
	_check(not game._anchors.has(&"p2"), "P2's reacquired hand starts without a cut sweep")
	game._reset_anchors()

	# Follow mode can change hands. That cursor jump must not slice anything.
	right.position.y = 0.05
	_bodies[0].get_joint(UTFKctGenericJoint.Id.HAND_LEFT).position.y = 0.75
	_step(35)
	_check(_im.get_pointer_hand(&"p2") == &"left", "P2's cursor follows the newly raised left hand")
	game._read_hands(FRAME)
	_check(not game._anchors.has(&"p2"), "changing the followed hand resets P2's cut anchor")
	game._reset_anchors()
	_bodies[0].body_id = 303
	_step(1)
	game._read_hands(FRAME)
	_check(not game._anchors.has(&"p2"), "a roster body-id reassignment resets the cut anchor")

	# Both-hands mode adds two independent slicing hands per seat.
	_bodies = [_body(101, -0.5), _body(303, 0.5)]
	_step(1)
	_im.set_cursor_mode(&"both_hands")
	game._read_hands(FRAME)
	game._update_trails(FRAME)
	_check(game._hands.size() == 4, "both-hands mode gives two slicing hands to each player")
	_check(_trail_visible(game, &"p1_left") and _trail_visible(game, &"p2_right"), "both-hands trails reach both seats")
	game._game_over()
	_check(game._player_cursors != null, "the same player indicators remain on the results screen")
	game._start_game()
	game._read_hands(FRAME)
	_check(game._hands.size() == 4 and _im.get_roster().occupied_count() == 2, "Retry keeps both players in the round")

	_bodies.clear()
	_step(1)
	game._phase = game.Phase.PLAY
	elapsed = game._elapsed
	game._process(0.1)
	_check(is_equal_approx(game._elapsed, elapsed), "the round holds when every player is lost")
	game.queue_free()
	_im.set_test_bodies(null)
	_im.set_test_clock(-1)
	_im.set_test_kinect_available(false)
	_im.set_multiplayer_enabled(false)
	_im.set("_active", saved_active)
	_im.set_process(true)
	for voice: Node in root.get_node(^"AudioManager").get_children():
		if voice is AudioStreamPlayer:
			voice.stop()
	await process_frame
	print("Energy Slice multiplayer: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)


func _body(id: int, x: float) -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.body_id = id
	state.source_id = &"kinect_v2"
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	for entry in [
		[UTFKctGenericJoint.Id.HEAD, Vector3(x, 0.60, 2.2)],
		[UTFKctGenericJoint.Id.TORSO, Vector3(x, 0.20, 2.2)],
		[UTFKctGenericJoint.Id.HIP_CENTER, Vector3(x, 0.0, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_LEFT, Vector3(x - 0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_RIGHT, Vector3(x + 0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.HAND_LEFT, Vector3(x - 0.20, 0.65, 2.0)],
		[UTFKctGenericJoint.Id.HAND_RIGHT, Vector3(x + (0.03 if id == 101 else 0.20), 0.80, 2.0)],
	]:
		state.set_joint(entry[0], UTFKctJointData.create(entry[1], tracked))
	return state


func _step(frames: int) -> void:
	for i in frames:
		_clock += 33
		_im.set_test_clock(_clock)
		_im.set_test_bodies(_bodies)
		_im.step_roster_for_test(FRAME)


func _screen_pointer(game: Control, pointer: StringName) -> Vector2:
	var point: Vector2 = _im.get_hand_cursor(pointer)
	return Vector2(point.x * game.size.x, (1.0 - point.y) * game.size.y)


func _trail_visible(game: Control, pointer: StringName) -> bool:
	var trail: Node2D = game._hand_trails.get(pointer)
	return trail != null and trail.visible


func _check_masks(game: Control) -> void:
	_check(game.has_method("_apply_silhouettes"), "the playfield accepts both body shadows")
	if not game.has_method("_apply_silhouettes"):
		return
	var masks: Dictionary = {}
	for id in [101, 202]:
		var bits := PackedByteArray()
		bits.resize(424)
		var center := 16 if id == 101 else 48
		for y in 53:
			for x in 64:
				var head := Vector2(x - center, y - 15).length_squared() <= 16.0
				var torso := absi(x - center) <= 4 and y >= 20 and y <= 35
				var arms := absi(absi(x - center) - 6) <= 1 and y >= 21 and y <= 34
				var legs := absi(absi(x - center) - 3) <= 1 and y >= 35 and y <= 46
				if head or torso or arms or legs:
					var pixel := y * 64 + x
					bits[pixel >> 3] |= 1 << (pixel & 7)
		masks[id] = {"width": 64, "height": 53, "bits": bits,
			"body_id": id, "timestamp_ms": Time.get_ticks_msec()}
	game._apply_silhouettes(masks)
	_check(game._silhouette_layers.size() == 2 and game._silhouette_visible, "both body masks reach the playfield")
	for id in masks:
		var texture: ImageTexture = game._silhouette_layers[id]["texture"]
		_check(texture.get_image().get_pixel(16 if id == 101 else 48, 26).a > 0.2, "body %d retains its own visible shadow pixels" % id)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			game._redraw_stage()
			await process_frame
			await RenderingServer.frame_post_draw
			var output := arg.trim_prefix("--capture=")
			var error := root.get_texture().get_image().save_png(output)
			_check(error == OK, "the real renderer saves the multiplayer scene")
	masks[101]["timestamp_ms"] = Time.get_ticks_msec() - 400
	game._apply_silhouettes(masks)
	_check(game._silhouette_layers.size() == 1 and game._silhouette_layers.has(202), "a stale P1 mask does not remove P2's shadow")
	game._apply_silhouettes({})
	_check(not game._silhouette_visible and game._silhouette_layers.is_empty(), "lost bodies leave no old shadows")


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		print("FAIL: " + message)
