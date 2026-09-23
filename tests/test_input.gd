## Headless checks for the input layer.
##
##     godot --headless --path . --script tests/test_input.gd
##
## Exits 0 when everything passes, 1 otherwise, so it drops into a build without
## anything else reading the output.
##
## The work happens on the first process frame rather than in _initialize, so the
## autoloads have finished building their children and the scene tree is idle.
extends SceneTree

const PROFILE_PATH: String = "user://profile.cfg"
const BACKUP_PATH: String = "user://profile.cfg.testbackup"

## Autoload singletons are registered after a --script main loop is compiled,
## so they cannot be reached by name from this file. The harness resolves them
## from the tree instead and wraps each call in a typed accessor, which keeps the
## tests below readable and keeps their return types real.
var _access: Node
var _save: Node
var _game: Node

var _passed: int = 0
var _failed: int = 0
var _current: String = ""
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_access = root.get_node(^"AccessibilityManager")
	_save = root.get_node(^"SaveManager")
	_game = root.get_node(^"GameManager")

	print("")
	print("=== City Power input tests ===")
	print("")

	_backup_profile()

	_test_normalization_spans()
	_test_normalization_is_device_independent()
	_test_each_hand_uses_calibrated_reach()
	_test_dwell_completes_after_profile_duration()
	_test_dwell_survives_small_drift()
	_test_dwell_decays_gradually_on_drift_out()
	_test_swipe_fires_once_and_respects_cooldown()
	_test_swipe_scales_with_calibrated_range()
	_test_bridge_survives_malformed_input()
	_test_bridge_arbitration_and_shared_socket()
	_test_bridge_drops_out_of_order_packets()
	_test_fallback_adapter_produces_real_joints()
	_test_save_manager_recovers_from_corrupt_file()
	_test_save_manager_recovers_from_wrong_types()
	_test_calibration_capture_and_minimum_span()
	_test_star_rule()

	_restore_profile()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


# --- Normalization -----------------------------------------------------------


## The headline accessibility claim: what the player demonstrated becomes the
## whole screen, whether that was 10 cm or 80 cm of reach.
func _test_normalization_spans() -> void:
	_begin("a 10 cm range and an 80 cm range both fill 0..1")

	for half_span: float in [0.05, 0.40]:
		var profile := AccessibilityProfile.new()
		profile.left_limit = -half_span
		profile.right_limit = half_span
		profile.down_limit = -half_span
		profile.up_limit = half_span
		_set_profile(profile)

		var label := "%.0f cm span" % (half_span * 200.0)

		var at_left := _normalize(_body(Vector3(-half_span, 0.0, 0.0)))
		_expect_near(at_left.x, 0.0, "%s: far left is 0.0" % label)

		var at_right := _normalize(_body(Vector3(half_span, 0.0, 0.0)))
		_expect_near(at_right.x, 1.0, "%s: far right is 1.0" % label)

		var at_centre := _normalize(_body(Vector3.ZERO))
		_expect_near(at_centre.x, 0.5, "%s: centre is 0.5" % label)
		_expect_near(at_centre.y, 0.5, "%s: centre is 0.5 vertically" % label)

		var at_top := _normalize(_body(Vector3(0.0, half_span, 0.0)))
		_expect_near(at_top.y, 1.0, "%s: fully raised is 1.0" % label)

		var beyond := _normalize(_body(Vector3(half_span * 3.0, 0.0, 0.0)))
		_expect_near(beyond.x, 1.0, "%s: past the limit clamps, it does not wrap" % label)


## Two sensors standing in different places must produce the same cursor, because
## everything is measured from the player's own shoulders.
func _test_normalization_is_device_independent() -> void:
	_begin("the same pose reads the same from anywhere in the room")

	var profile := AccessibilityProfile.new()
	profile.left_limit = -0.30
	profile.right_limit = 0.30
	_set_profile(profile)

	var near_sensor := _normalize(
		_body_at(Vector3(0.15, 0.05, 0.0), Vector3(0.0, 0.40, 1.20))
	)
	var far_sensor := _normalize(
		_body_at(Vector3(0.15, 0.05, 0.0), Vector3(-0.90, 0.55, 3.40))
	)
	_expect_near(near_sensor.x, far_sensor.x, "horizontal reading is the same")
	_expect_near(near_sensor.y, far_sensor.y, "vertical reading is the same")


func _test_each_hand_uses_calibrated_reach() -> void:
	_begin("both tracked hands use the same calibrated play area")
	var profile := AccessibilityProfile.new()
	profile.left_limit = -0.40
	profile.right_limit = 0.40
	profile.down_limit = -0.30
	profile.up_limit = 0.30
	_set_profile(profile)
	var state := _body(Vector3(0.25, -0.20, 0.0))
	var shoulder := state.shoulder_center()
	state.set_joint(GenericJoint.Id.HAND_LEFT,
		JointData.create(shoulder + Vector3(-0.25, 0.20, 0.0), GenericJoint.Tracking.TRACKED))
	var left: Vector2 = _access.normalize_joint(state, GenericJoint.Id.HAND_LEFT)
	var right: Vector2 = _access.normalize_joint(state, GenericJoint.Id.HAND_RIGHT)
	_expect_near(left.x, 0.1875, "left hand reaches the left zone")
	_expect_near(left.y, 0.833333, "left hand reaches the upper zone")
	_expect_near(right.x, 0.8125, "right hand reaches the right zone")
	_expect_near(right.y, 0.166667, "right hand reaches the lower zone")
	var missing: Vector2 = _access.normalize_joint(_body(Vector3.ZERO), GenericJoint.Id.HAND_LEFT)
	_expect(missing.x < 0.0, "an untracked second hand is omitted")


# --- Dwell -------------------------------------------------------------------


func _test_dwell_completes_after_profile_duration() -> void:
	_begin("dwell completes after the profile duration")

	var detector: Node = _make_dwell(0.5)
	var completed := [false]
	detector.dwell_completed.connect(func() -> void: completed[0] = true)

	var held := Vector2(0.5, 0.5)
	detector.feed(true, held, 0.05)
	_expect(not completed[0], "not complete on the first frame")

	var elapsed := 0.0
	for i in 10:
		detector.feed(true, held, 0.05)
		elapsed += 0.05

	_expect(completed[0], "complete after %.2fs of holding" % elapsed)
	_expect_near(float(detector.progress), 1.0, "progress reaches 1.0")
	detector.queue_free()


func _test_dwell_survives_small_drift() -> void:
	_begin("dwell survives a tremor inside the tolerance")

	var detector: Node = _make_dwell(0.5)
	detector.cancel_tolerance = 0.12
	var completed := [false]
	var cancelled := [false]
	detector.dwell_completed.connect(func() -> void: completed[0] = true)
	detector.dwell_cancelled.connect(func() -> void: cancelled[0] = true)

	detector.feed(true, Vector2(0.5, 0.5), 0.05)
	# A shake well inside the tolerance, alternating direction like a tremor.
	for i in 12:
		var wobble := 0.05 if i % 2 == 0 else -0.05
		detector.feed(true, Vector2(0.5 + wobble, 0.5 - wobble), 0.05)

	_expect(not cancelled[0], "never cancels")
	_expect(completed[0], "still completes")
	detector.queue_free()


func _test_dwell_decays_gradually_on_drift_out() -> void:
	_begin("dwell drains rather than snapping to zero")

	var detector: Node = _make_dwell(1.0)
	detector.cancel_tolerance = 0.10

	detector.feed(true, Vector2(0.5, 0.5), 0.05)
	for i in 10:
		detector.feed(true, Vector2(0.5, 0.5), 0.05)
	var held_progress: float = detector.progress
	_expect(held_progress > 0.4, "built up to %.2f" % held_progress)

	# One frame well outside the tolerance must cost some progress, not all.
	detector.feed(true, Vector2(0.9, 0.5), 0.05)
	_expect(
		float(detector.progress) < held_progress and float(detector.progress) > held_progress * 0.5,
		"one frame out took %.3f, not everything" % (held_progress - float(detector.progress))
	)

	# Staying out long enough does eventually cancel.
	var cancelled := [false]
	detector.dwell_cancelled.connect(func() -> void: cancelled[0] = true)
	for i in 40:
		detector.feed(false, Vector2(0.9, 0.5), 0.05)
	_expect(cancelled[0], "cancels once the drain empties it")
	detector.queue_free()


# --- Swipe -------------------------------------------------------------------


func _test_swipe_fires_once_and_respects_cooldown() -> void:
	_begin("swipe fires once per gesture and respects its cooldown")

	var profile := AccessibilityProfile.new()
	profile.swipe_threshold = 0.18
	profile.swipe_max_duration = 1.2
	_set_profile(profile)

	var detector: Node = _new_gesture("res://input/gestures/swipe_detector.gd")
	detector.cooldown = 0.6

	var fired: Array[int] = []
	detector.swiped.connect(func(direction: int) -> void: fired.append(direction))

	# One rightward gesture, crossing the threshold on the way.
	for x: float in [0.50, 0.55, 0.60, 0.65, 0.70, 0.75, 0.80]:
		detector.feed(Vector2(x, 0.5), 0.05)
	_expect(fired.size() == 1, "one gesture produced %d event(s)" % fired.size())
	_expect(fired.size() == 1 and fired[0] == 1, "direction is right")

	# Holding at the end of the gesture must not produce a second event.
	for i in 5:
		detector.feed(Vector2(0.80, 0.5), 0.05)
	_expect(fired.size() == 1, "holding still after the swipe stays at 1 event")

	# Nor may a second gesture inside the cooldown.
	for x: float in [0.75, 0.70, 0.65, 0.60, 0.55]:
		detector.feed(Vector2(x, 0.5), 0.05)
	_expect(fired.size() == 1, "a gesture inside the cooldown is ignored")

	# Let the cooldown run out, then swipe the other way.
	for i in 16:
		detector.feed(Vector2(0.55, 0.5), 0.05)
	for x: float in [0.50, 0.45, 0.40, 0.35, 0.30]:
		detector.feed(Vector2(x, 0.5), 0.05)
	_expect(fired.size() == 2, "a gesture after the cooldown fires, total %d" % fired.size())
	_expect(fired.size() == 2 and fired[1] == -1, "direction is left")

	detector.queue_free()


## A player with 10 cm of reach has to clear the same normalized threshold as one
## with 80 cm, which is only true because the threshold is in normalized units.
func _test_swipe_scales_with_calibrated_range() -> void:
	_begin("a small physical swipe counts for a player with a small range")

	for half_span: float in [0.05, 0.40]:
		var profile := AccessibilityProfile.new()
		profile.left_limit = -half_span
		profile.right_limit = half_span
		profile.swipe_threshold = 0.18
		_set_profile(profile)

		var detector: Node = _new_gesture("res://input/gestures/swipe_detector.gd")
		detector.cooldown = 0.6
		var fired := [0]
		detector.swiped.connect(func(_d: int) -> void: fired[0] += 1)

		# Half the player's own demonstrated reach, whatever that is in metres.
		for step in 7:
			var metres := lerpf(0.0, half_span, float(step) / 6.0)
			var normalized := _normalize(_body(Vector3(metres, 0.0, 0.0)))
			detector.feed(normalized, 0.05)

		_expect(fired[0] == 1, "%.0f cm reach: half a sweep is one swipe" % (half_span * 200.0))
		detector.queue_free()


# --- Bridge protocol ---------------------------------------------------------


func _test_bridge_survives_malformed_input() -> void:
	_begin("the bridge client shrugs off malformed datagrams")

	var junk: Array[String] = [
		"",
		"   ",
		"not json at all",
		"{",
		"[1, 2, 3]",
		"null",
		"{\"t\":}",
		"{\"no_type\": true}",
		"{\"t\":\"body\",\"j\":\"not a dictionary\"}",
		"{\"t\":\"hello\",\"proto\":\"one\",\"dev\":\"kinect_v2\"}",
		"{\"t\":\"body\",\"ts\":\"soon\",\"tracked\":\"maybe\",\"j\":{\"hand_right\":[1]}}",
		"{\"t\":\"hello\",\"proto\":1,\"dev\":\"kinect_v2\",\"future_field\":{\"nested\":[1,2]}}",
		"{\"t\":\"something_from_protocol_2\",\"payload\":42}",
	]
	for text: String in junk:
		KinectBridgeAdapter.debug_ingest(text.to_utf8_buffer())

	# Reaching this line at all is the assertion: none of the above threw.
	_expect(true, "%d malformed or unknown datagrams, no crash" % junk.size())

	var adapter := KinectV2Adapter.new()
	adapter.initialize()
	var state := adapter.get_player_state()
	_expect(state != null, "still returns a state object")
	_expect(not state.player_tracked, "and does not claim a player")
	adapter.shutdown()


## The whole point of the shared receiver: two device adapters registered at once
## over one socket, with exactly one of them live.
func _test_bridge_arbitration_and_shared_socket() -> void:
	_begin("one socket, two device adapters, one winner")

	var v1 := KinectV1Adapter.new()
	var v2 := KinectV2Adapter.new()
	var v1_ready := v1.initialize()
	var v2_ready := v2.initialize()
	_expect(v1_ready and v2_ready, "both adapters initialized over the same socket")
	_expect(
		int(v1.get_diagnostics()["adapters_sharing_socket"]) >= 2,
		"the receiver reports %d users" % int(v1.get_diagnostics()["adapters_sharing_socket"])
	)

	KinectBridgeAdapter.debug_ingest(_hello("kinect_v2").to_utf8_buffer())
	_expect(v2.is_available() and not v1.is_available(), "only the announced generation is available")
	_expect(
		int(v2.get_device_info().get("depth", [0, 0])[0]) == 512,
		"the announcement payload reached the adapter"
	)
	_expect(
		is_equal_approx(float(v2.get_device_info()["smoothing_default"]), 0.20),
		"and carries the compensation this generation declares"
	)

	KinectBridgeAdapter.debug_ingest(_body_at_time(1, 0.33).to_utf8_buffer())
	var state := v2.get_player_state()
	_expect(state.player_tracked, "a full body reads as tracked")
	_expect(state.joints.size() == 11, "all eleven joints arrived, got %d" % state.joints.size())
	_expect(state.source_id == &"kinect_v2", "the state names its source")

	# The other generation announcing itself takes over.
	KinectBridgeAdapter.debug_ingest(_hello("kinect_v1").to_utf8_buffer())
	_expect(v1.is_available() and not v2.is_available(), "a different source takes over cleanly")

	# A clean shutdown drops straight back rather than waiting out the timeout.
	KinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v1\"}".to_utf8_buffer())
	_expect(not v1.is_available() and not v2.is_available(), "goodbye releases both at once")

	v1.shutdown()
	v2.shutdown()


func _test_bridge_drops_out_of_order_packets() -> void:
	_begin("out of order datagrams are dropped by timestamp")

	var adapter := KinectV2Adapter.new()
	adapter.initialize()
	KinectBridgeAdapter.debug_ingest(_hello("kinect_v2").to_utf8_buffer())

	KinectBridgeAdapter.debug_ingest(_body_at_time(5000, 0.30).to_utf8_buffer())
	var fresh := adapter.get_player_state()
	var hand := fresh.get_joint(GenericJoint.Id.HAND_RIGHT)
	_expect(hand != null and is_equal_approx(hand.position.x, 0.30), "the newest packet is used")

	KinectBridgeAdapter.debug_ingest(_body_at_time(4900, 0.90).to_utf8_buffer())
	var after := adapter.get_player_state()
	var hand_after := after.get_joint(GenericJoint.Id.HAND_RIGHT)
	_expect(
		hand_after != null and is_equal_approx(hand_after.position.x, 0.30),
		"a late arrival does not rewind the hand"
	)

	KinectBridgeAdapter.debug_ingest(_body_at_time(5100, 0.45).to_utf8_buffer())
	var newer := adapter.get_player_state()
	var hand_newer := newer.get_joint(GenericJoint.Id.HAND_RIGHT)
	_expect(
		hand_newer != null and is_equal_approx(hand_newer.position.x, 0.45),
		"a newer packet still gets through"
	)

	KinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	adapter.shutdown()


# --- Fallback ----------------------------------------------------------------


func _test_fallback_adapter_produces_real_joints() -> void:
	_begin("the no-sensor fallback synthesises a whole body")

	var adapter := MouseKeyboardAdapter.new()
	adapter.initialize()
	_expect(adapter.is_available(), "always available")
	_expect(adapter.get_priority() == 0, "lowest priority, so any sensor wins")

	adapter.set_normalized_for_test(Vector2(0.75, 0.25))
	var state := adapter.get_player_state()
	_expect(state.player_tracked, "reports a tracked player")
	_expect(state.joints.size() == 11, "all eleven joints, got %d" % state.joints.size())
	_expect(
		state.shoulder_center().distance_to(Vector3.ZERO) > 0.0,
		"the body sits somewhere real in metres"
	)

	# The synthetic body goes through normalization untouched, which is what
	# makes the mouse path identical to the sensor path.
	_set_profile(AccessibilityProfile.new())
	var cursor := _normalize(state)
	_expect_near(cursor.x, 0.75, "pointer x survives the round trip through metres")
	_expect_near(cursor.y, 0.25, "pointer y survives the round trip through metres")

	# A keyboard swipe is a real displacement, not a signal shortcut.
	adapter.set_normalized_for_test(Vector2(0.5, 0.5))
	adapter.trigger_swipe_for_test(-1)
	adapter.poll(0.08)
	var swiping := adapter.get_player_state()
	var moved := _normalize(swiping)
	_expect(
		moved.x < 0.5 - _swipe_threshold(),
		"the keyboard moves the hand %.3f past the threshold" % absf(moved.x - 0.5)
	)
	adapter.shutdown()


# --- Saving ------------------------------------------------------------------


func _test_save_manager_recovers_from_corrupt_file() -> void:
	_begin("a corrupt save still yields a usable profile")

	var file := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
	_expect(file != null, "wrote a deliberately broken save file")
	if file != null:
		# Not valid config syntax in any direction: a half-open section header,
		# a double equals, stray brackets and a key with no value.
		file.store_line("[profile")
		file.store_line("left_limit = = ??")
		file.store_line("garbage ]]]")
		file.store_line("dwell_duration")
		file.close()

	var profile := _load_profile()
	_expect(profile != null, "load_profile returned something")
	if profile == null:
		return
	_expect(profile.horizontal_span() >= 0.06, "horizontal span %.3f m is usable" % profile.horizontal_span())
	_expect(profile.vertical_span() >= 0.06, "vertical span %.3f m is usable" % profile.vertical_span())
	_expect(profile.dwell_duration > 0.0, "dwell duration %.2fs is positive" % profile.dwell_duration)
	_expect(GenericJoint.is_hand(profile.preferred_hand), "preferred hand is a hand")
	_expect(not _has_profile(), "and the corrupt file does not count as a saved profile")


func _test_save_manager_recovers_from_wrong_types() -> void:
	_begin("a save that parses but holds nonsense is repaired")

	var config := ConfigFile.new()
	config.set_value("profile", "left_limit", "very far left")
	config.set_value("profile", "right_limit", -0.9)
	config.set_value("profile", "down_limit", 0.4)
	config.set_value("profile", "up_limit", 0.4)
	config.set_value("profile", "dwell_duration", 0.0)
	config.set_value("profile", "preferred_hand", 999)
	config.set_value("profile", "seated_mode", "yes please")
	config.save(PROFILE_PATH)

	var profile := _load_profile()
	_expect(profile != null, "still loaded")
	if profile == null:
		return
	_expect(profile.left_limit < profile.right_limit, "limits are the right way round")
	_expect(profile.horizontal_span() >= 0.06, "horizontal span %.3f m is usable" % profile.horizontal_span())
	_expect(profile.vertical_span() >= 0.06, "a zero vertical span was widened to %.3f m" % profile.vertical_span())
	_expect(profile.dwell_duration >= 0.3, "a zero dwell was raised to %.2fs" % profile.dwell_duration)
	_expect(GenericJoint.is_hand(profile.preferred_hand), "an impossible hand was corrected")
	_expect(profile.seated_mode == true, "a string in a bool field fell back to the default")


# --- Calibration -------------------------------------------------------------


func _test_calibration_capture_and_minimum_span() -> void:
	_begin("calibration keeps a real range and widens a tiny one")

	# A player with an ordinary reach: what they showed is what they get.
	var generous := _capture_span(-0.22, 0.31)
	_expect_near(generous.x, -0.22, "the demonstrated left edge is kept")
	_expect_near(generous.y, 0.31, "the demonstrated right edge is kept")

	# A player who barely moved. Taking that literally would give them a cursor
	# that crosses the screen on a twitch, so the range is widened instead.
	var tiny := _capture_span(-0.012, 0.009)
	var span := tiny.y - tiny.x
	_expect(span >= 0.06, "a 2 cm sweep was widened to %.0f cm" % (span * 100.0))
	_expect_near((tiny.x + tiny.y) * 0.5, -0.0015, "and stayed centred on what they showed")

	# Edges captured the wrong way round are still usable.
	var reversed := _capture_span(0.28, -0.24)
	_expect(reversed.x < reversed.y, "reversed edges are put back in order")
	_expect_near(reversed.y - reversed.x, 0.52, "with the full span intact")


## Runs one horizontal calibration, feeding the manager a body at each edge the
## same way the calibration screen does, and returns Vector2(left, right).
func _capture_span(left_metres: float, right_metres: float) -> Vector2:
	_set_profile(AccessibilityProfile.new())
	_access.begin_calibration(0)

	_normalize(_body(Vector3(left_metres, 0.0, 0.0)))
	_access.record_calibration_extreme(0, -1)

	_normalize(_body(Vector3(right_metres, 0.0, 0.0)))
	_access.record_calibration_extreme(0, 1)

	_access.finish_calibration()
	var profile: AccessibilityProfile = _access.get_profile()
	return Vector2(profile.left_limit, profile.right_limit)


# --- Progression -------------------------------------------------------------


func _test_star_rule() -> void:
	_begin("stars count how far the player got, nothing else")

	_expect(_stars() == 1, "nothing done is still one star")

	var script_steps := _session_script()
	for i in 3:
		_report_done(script_steps[i]["id"] as StringName)
	_expect(_stars() == 2, "three activities is two stars")

	for i in range(3, 6):
		_report_done(script_steps[i]["id"] as StringName)
	_expect(_stars() == 3, "six activities is three stars")

	# Reporting the same activity twice must not inflate anything.
	_report_done(script_steps[0]["id"] as StringName)
	_expect(_completed_ids().size() == 6, "a duplicate report changes nothing")

	var summary := _summary()
	_expect(summary.has("sites") and summary.has("concepts") and summary.has("stars"), "summary has its three parts")
	_expect((summary["concepts"] as Array).size() == 6, "one concept per completed activity")


# --- Typed accessors for the autoloads ---------------------------------------


func _set_profile(profile: AccessibilityProfile) -> void:
	_access.set_profile(profile)


func _normalize(state: PlayerInputState) -> Vector2:
	return _access.normalize_hand(state)


func _swipe_threshold() -> float:
	return _access.get_swipe_threshold()


func _load_profile() -> AccessibilityProfile:
	return _save.load_profile()


func _has_profile() -> bool:
	return _save.has_profile()


func _report_done(id: StringName) -> void:
	_game.notify_minigame_completed(id)


func _stars() -> int:
	return _game.get_stars()


func _completed_ids() -> Array:
	return _game.get_completed()


func _session_script() -> Array:
	return _game.get_session_script()


func _summary() -> Dictionary:
	return _game.get_summary()


# --- Helpers -----------------------------------------------------------------


## A plausible upper body with the acting hand at [param hand_offset] metres
## from the shoulder centre.
func _body(hand_offset: Vector3) -> PlayerInputState:
	return _body_at(hand_offset, Vector3(0.0, 0.45, 2.10))


func _body_at(hand_offset: Vector3, shoulder_centre: Vector3) -> PlayerInputState:
	var state := PlayerInputState.new()
	state.player_tracked = true
	state.source_id = &"test"
	var tracked := GenericJoint.Tracking.TRACKED
	state.set_joint(GenericJoint.Id.SHOULDER_LEFT,
		JointData.create(shoulder_centre + Vector3(-0.19, 0.0, 0.0), tracked))
	state.set_joint(GenericJoint.Id.SHOULDER_RIGHT,
		JointData.create(shoulder_centre + Vector3(0.19, 0.0, 0.0), tracked))
	state.set_joint(GenericJoint.Id.TORSO,
		JointData.create(shoulder_centre + Vector3(0.0, -0.27, 0.0), tracked))
	state.set_joint(GenericJoint.Id.HEAD,
		JointData.create(shoulder_centre + Vector3(0.0, 0.16, 0.0), tracked))
	state.set_joint(GenericJoint.Id.HAND_RIGHT,
		JointData.create(shoulder_centre + hand_offset, tracked))
	return state


## Gesture scripts reach AccessibilityManager by name, and that name only exists
## once the autoloads are registered, which happens after this file is compiled.
## Loading them here instead of naming them at the top keeps that ordering right.
func _new_gesture(path: String) -> Node:
	var script := load(path) as GDScript
	var node := script.new() as Node
	root.add_child(node)
	return node


func _make_dwell(duration: float) -> Node:
	var profile := AccessibilityProfile.new()
	profile.dwell_duration = duration
	_set_profile(profile)
	return _new_gesture("res://input/gestures/dwell_detector.gd")


func _hello(device: String) -> String:
	return JSON.stringify({
		"t": "hello",
		"proto": 1,
		"dev": device,
		"sdk": "2.0",
		"rate": 30,
		"fov": [70.6, 60.0],
		"depth": [512, 424],
		"min_dist": 0.5,
		"max_dist": 4.5,
		"seated": true,
		"a_field_this_build_has_never_heard_of": true,
	})


func _body_at_time(timestamp: int, hand_x: float) -> String:
	return JSON.stringify({
		"t": "body",
		"ts": timestamp,
		"tracked": true,
		"bid": 1,
		"j": {
			"head": [0.02, 0.61, 2.10, 2],
			"torso": [0.01, 0.18, 2.12, 2],
			"hip_center": [0.00, 0.00, 2.13, 2],
			"shoulder_left": [-0.18, 0.45, 2.11, 2],
			"shoulder_right": [0.20, 0.45, 2.11, 2],
			"elbow_left": [-0.24, 0.18, 2.05, 1],
			"elbow_right": [0.26, 0.18, 2.05, 2],
			"wrist_left": [-0.28, 0.02, 1.98, 1],
			"wrist_right": [0.31, 0.03, 1.97, 2],
			"hand_left": [-0.30, -0.02, 1.95, 1],
			"hand_right": [hand_x, -0.01, 1.94, 2],
		},
	})


func _backup_profile() -> void:
	if not FileAccess.file_exists(PROFILE_PATH):
		return
	var data := FileAccess.get_file_as_bytes(PROFILE_PATH)
	var backup := FileAccess.open(BACKUP_PATH, FileAccess.WRITE)
	if backup != null:
		backup.store_buffer(data)
		backup.close()


func _restore_profile() -> void:
	if FileAccess.file_exists(BACKUP_PATH):
		var data := FileAccess.get_file_as_bytes(BACKUP_PATH)
		var restored := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
		if restored != null:
			restored.store_buffer(data)
			restored.close()
		DirAccess.remove_absolute(BACKUP_PATH)
	elif FileAccess.file_exists(PROFILE_PATH):
		DirAccess.remove_absolute(PROFILE_PATH)


func _begin(title: String) -> void:
	_current = title
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)


func _expect_near(value: float, target: float, description: String) -> void:
	_expect(absf(value - target) < 0.001, "%s (got %.4f)" % [description, value])
