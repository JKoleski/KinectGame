## Headless checks for the input layer.
##
##     godot --headless --path . --script tests/test_input.gd
##
## Exits 0 when everything passes, 1 otherwise.
## The work runs on the first process frame, not in _initialize, so the autoloads have built their children.
extends SceneTree

## This game pins utfpr_kinect/storage/profile_path to the pre-module path,
## so old saves are found where they always were.
const PROFILE_PATH: String = "user://profile.cfg"
const SETTINGS_PATH: String = "user://settings.cfg"
const BACKUP_SUFFIX: String = ".testbackup"

## Autoloads are registered after a --script main loop compiles, so the harness resolves them from the tree.
var _access: Node
var _save: Node

var _passed: int = 0
var _failed: int = 0
var _current: String = ""
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_access = root.get_node(^"UTFKctAccessibilityManager")
	_save = root.get_node(^"SaveManager")

	print("")
	print("=== City Power input tests ===")
	print("")

	_backup_profile()
	_expect_setting_pinned()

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
	_test_bridge_unknown_device_drives_nothing()
	_test_bridge_drops_out_of_order_packets()
	_test_bridge_interpolation_and_tracking_confidence()
	_test_bridge_silhouette_lifecycle()
	_test_bridge_silhouette_v1()
	_test_fallback_adapter_produces_real_joints()
	_test_save_manager_recovers_from_corrupt_file()
	_test_save_manager_recovers_from_wrong_types()
	_test_save_manager_keeps_look_settings()
	_test_save_manager_keeps_play_settings()
	_test_old_combined_profile_migrates()
	_test_moved_profile_path_reads_the_legacy_file()
	_test_chosen_smoothing_survives_a_restart()
	_test_every_game_setting_round_trips()
	_test_slice_hand_size_is_clamped_on_read()
	_test_volume_is_kept_and_clamped_on_read()
	_test_chosen_posture_survives_a_device_announcement()
	_test_a_scene_run_without_boot_keeps_the_saved_profile()
	_test_skipping_calibration_keeps_the_player_settings()
	_test_calibration_capture_and_minimum_span()
	_test_calibration_reads_the_named_hand()
	_test_cursor_hand_tracking()
	_test_flicker_on_one_hand_leaves_the_other_alone()
	_test_resting_hand_is_ignored()
	_test_losing_the_player_cancels_a_hold()
	_test_a_new_body_does_not_inherit_a_hold()

	_restore_profile()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


## The headline accessibility claim: what the player demonstrated becomes the
## whole screen, whether that was 10 cm or 80 cm of reach.
func _test_normalization_spans() -> void:
	_begin("a 10 cm range and an 80 cm range both fill 0..1")

	for half_span: float in [0.05, 0.40]:
		var profile := UTFKctAccessibilityProfile.new()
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

	var profile := UTFKctAccessibilityProfile.new()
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
	var profile := UTFKctAccessibilityProfile.new()
	profile.left_limit = -0.40
	profile.right_limit = 0.40
	profile.down_limit = -0.30
	profile.up_limit = 0.30
	_set_profile(profile)
	var state := _body(Vector3(0.25, -0.20, 0.0))
	var shoulder := state.shoulder_center()
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT,
		UTFKctJointData.create(shoulder + Vector3(-0.25, 0.20, 0.0), UTFKctGenericJoint.Tracking.TRACKED))
	var left: Vector2 = _access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_LEFT)
	var right: Vector2 = _access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_RIGHT)
	_expect_near(left.x, 0.1875, "left hand reaches the left zone")
	_expect_near(left.y, 0.833333, "left hand reaches the upper zone")
	_expect_near(right.x, 0.8125, "right hand reaches the right zone")
	_expect_near(right.y, 0.166667, "right hand reaches the lower zone")
	var missing: Vector2 = _access.normalize_joint(_body(Vector3.ZERO), UTFKctGenericJoint.Id.HAND_LEFT)
	_expect(missing.x < 0.0, "an untracked second hand is omitted")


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


func _test_swipe_fires_once_and_respects_cooldown() -> void:
	_begin("swipe fires once per gesture and respects its cooldown")

	var profile := UTFKctAccessibilityProfile.new()
	profile.swipe_threshold = 0.18
	profile.swipe_max_duration = 1.2
	_set_profile(profile)

	var detector: Node = _new_gesture("res://addons/utfpr_kinect/core/gestures/swipe_detector.gd")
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
		var profile := UTFKctAccessibilityProfile.new()
		profile.left_limit = -half_span
		profile.right_limit = half_span
		profile.swipe_threshold = 0.18
		_set_profile(profile)

		var detector: Node = _new_gesture("res://addons/utfpr_kinect/core/gestures/swipe_detector.gd")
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
		UTFKctKinectBridgeAdapter.debug_ingest(text.to_utf8_buffer())

	# Reaching this line at all is the assertion: none of the above threw.
	_expect(true, "%d malformed or unknown datagrams, no crash" % junk.size())

	var adapter := UTFKctKinectV2Adapter.new()
	adapter.initialize()
	var state := adapter.get_player_state()
	_expect(state != null, "still returns a state object")
	_expect(not state.player_tracked, "and does not claim a player")
	adapter.shutdown()


## The whole point of the shared receiver: two device adapters registered at once
## over one socket, with exactly one of them live.
func _test_bridge_arbitration_and_shared_socket() -> void:
	_begin("one socket, two device adapters, one winner")

	var v1 := UTFKctKinectV1Adapter.new()
	var v2 := UTFKctKinectV2Adapter.new()
	var v1_ready := v1.initialize()
	var v2_ready := v2.initialize()
	_expect(v1_ready and v2_ready, "both adapters initialized over the same socket")
	_expect(
		int(v1.get_diagnostics()["adapters_sharing_socket"]) >= 2,
		"the receiver reports %d users" % int(v1.get_diagnostics()["adapters_sharing_socket"])
	)

	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v2").to_utf8_buffer())
	_expect(v2.is_available() and not v1.is_available(), "only the announced generation is available")
	_expect(
		int(v2.get_device_info().get("depth", [0, 0])[0]) == 512,
		"the announcement payload reached the adapter"
	)
	_expect(
		is_equal_approx(float(v2.get_device_info()["smoothing_default"]), 0.20),
		"and carries the compensation this generation declares"
	)

	UTFKctKinectBridgeAdapter.debug_ingest(_body_at_time(1, 0.33).to_utf8_buffer())
	var state := v2.get_player_state()
	_expect(state.player_tracked, "a full body reads as tracked")
	_expect(state.joints.size() == 11, "all eleven joints arrived, got %d" % state.joints.size())
	_expect(state.source_id == &"kinect_v2", "the state names its source")

	# The other generation announcing itself takes over.
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v1").to_utf8_buffer())
	_expect(v1.is_available() and not v2.is_available(), "a different source takes over cleanly")

	# A clean shutdown drops straight back rather than waiting out the timeout.
	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v1\"}".to_utf8_buffer())
	_expect(not v1.is_available() and not v2.is_available(), "goodbye releases both at once")

	v1.shutdown()
	v2.shutdown()


## SimBridge --dev sim is documented to match no adapter: it exists to test
## the protocol's tolerance of an unknown device. The game must hear it and
## stay on the mouse, without an error.
func _test_bridge_unknown_device_drives_nothing() -> void:
	_begin("a bridge announcing an unknown device drives nothing")
	var v1 := UTFKctKinectV1Adapter.new()
	var v2 := UTFKctKinectV2Adapter.new()
	v1.initialize()
	v2.initialize()
	var before := int(UTFKctKinectBridgeAdapter.get_receiver_stats()["packets"])
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("sim").to_utf8_buffer())
	UTFKctKinectBridgeAdapter.debug_ingest(_body_at_time(1, 0.33).to_utf8_buffer())
	_expect(int(UTFKctKinectBridgeAdapter.get_receiver_stats()["packets"]) == before + 2,
		"both datagrams were read")
	_expect(not v1.is_available() and not v2.is_available(), "neither Kinect adapter claims it")
	_expect(not v2.get_player_state().player_tracked, "its body reaches no player state")
	var im := root.get_node(^"UTFKctInputManager")
	im.call("_select_adapter")
	_expect(im.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE, "input stays on the mouse")
	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"sim\"}".to_utf8_buffer())
	v1.shutdown()
	v2.shutdown()


func _test_bridge_drops_out_of_order_packets() -> void:
	_begin("out of order datagrams are dropped by timestamp")

	var adapter := UTFKctKinectV2Adapter.new()
	adapter.initialize()
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v2").to_utf8_buffer())

	UTFKctKinectBridgeAdapter.debug_ingest(_body_at_time(5000, 0.30).to_utf8_buffer())
	var fresh := adapter.get_player_state()
	var hand := fresh.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	_expect(hand != null and is_equal_approx(hand.position.x, 0.30), "the newest packet is used")

	UTFKctKinectBridgeAdapter.debug_ingest(_body_at_time(4900, 0.90).to_utf8_buffer())
	var after := adapter.get_player_state()
	var hand_after := after.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	_expect(
		hand_after != null and is_equal_approx(hand_after.position.x, 0.30),
		"a late arrival does not rewind the hand"
	)

	UTFKctKinectBridgeAdapter.debug_ingest(_body_at_time(5100, 0.45).to_utf8_buffer())
	var newer := UTFKctPlayerInputState.new()
	UTFKctKinectBridgeAdapter._receiver().fill_state(newer, UTFKctKinectBridgeAdapter._receiver().body_ms + 33)
	var hand_newer := newer.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	_expect(
		hand_newer != null and is_equal_approx(hand_newer.position.x, 0.45),
		"a newer packet still gets through"
	)

	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	adapter.shutdown()


func _test_bridge_interpolation_and_tracking_confidence() -> void:
	_begin("bridge interpolates only reliable consecutive body samples")
	var receiver := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	receiver.ingest(_hello("kinect_v2").to_utf8_buffer())
	receiver.ingest(_body_at_time(1000, 0.2).to_utf8_buffer())
	receiver.ingest(_body_at_time(1033, 0.6).to_utf8_buffer())
	var start := UTFKctPlayerInputState.new()
	var middle := UTFKctPlayerInputState.new()
	var end := UTFKctPlayerInputState.new()
	receiver.fill_state(start, receiver.body_ms)
	receiver.fill_state(middle, receiver.body_ms + 8)
	receiver.fill_state(end, receiver.body_ms + 100)
	_expect_near(start.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, 0.2, "starts at previous sample")
	_expect(absf(middle.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x - 0.4) < 0.005, "eases a new sample in over one 16 ms display frame")
	_expect_near(end.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, 0.6, "holds newest sample without extrapolating")
	var early := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	early.ingest(_hello("kinect_v2").to_utf8_buffer())
	early.ingest(_body_at_time(1000, 0.2).to_utf8_buffer())
	early.ingest(_body_at_time(1033, 0.6).to_utf8_buffer())
	early.body_ms -= 16
	var before_early := UTFKctPlayerInputState.new()
	early.fill_state(before_early)
	early.ingest(_body_at_time(1050, 1.0).to_utf8_buffer())
	var after_early := UTFKctPlayerInputState.new()
	early.fill_state(after_early, early.body_ms)
	_expect(absf(before_early.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x - after_early.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x) < 0.02, "early packet does not jump the rendered hand (%.3f -> %.3f)" % [before_early.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, after_early.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x])
	var inferred: Dictionary = JSON.parse_string(_body_at_time(1066, 1.6))
	inferred["j"]["hand_right"][3] = 1
	inferred["j"]["wrist_right"][3] = 0
	receiver.ingest(JSON.stringify(inferred).to_utf8_buffer())
	var confidence := UTFKctPlayerInputState.new()
	receiver.fill_state(confidence, receiver.body_ms + 33)
	_expect_near(confidence.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, 0.8, "inferred hand movement is downweighted")
	_expect(confidence.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).tracking == 1, "inferred status remains visible to consumers")
	_expect(confidence.get_joint(UTFKctGenericJoint.Id.WRIST_RIGHT) == null, "not tracked joints are omitted")
	receiver.ingest(_body_at_time(1200, 0.9).to_utf8_buffer())
	var gap := UTFKctPlayerInputState.new()
	receiver.fill_state(gap, receiver.body_ms)
	_expect_near(gap.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, 0.9, "long sensor gaps do not interpolate")
	receiver.ingest(_body_at_time(10, 4.0).to_utf8_buffer())
	_expect(receiver.last_ts == 1200, "large backward packets cannot reset the clock")
	receiver.ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	receiver.ingest(_hello("kinect_v2").to_utf8_buffer())
	receiver.ingest(_body_at_time(10, 0.4).to_utf8_buffer())
	_expect(receiver.last_ts == 10, "explicit source restart resets ordering")


func _test_bridge_silhouette_lifecycle() -> void:
	_begin("v2 depth silhouette follows the tracked body and expires safely")
	# Use a private receiver so this packet test does not need a second UDP port.
	var receiver := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	receiver.ingest(_hello("kinect_v2").to_utf8_buffer())
	receiver.ingest(_body_at_time(1000, 0.3).to_utf8_buffer())
	var bits := PackedByteArray()
	bits.resize(424)
	bits[0] = 0b00000101
	bits[423] = 0b10000000
	receiver.ingest(_silhouette(1000, 1, bits).to_utf8_buffer())
	var mask := receiver.get_silhouette()
	_expect(mask.get("width", 0) == 64 and mask.get("height", 0) == 53, "mask dimensions accepted")
	_expect(mask.get("body_id", 0) == 1 and mask.get("sensor_timestamp_ms", 0) == 1000, "mask belongs to current body and frame")
	_expect(abs(Time.get_ticks_msec() - int(mask.get("timestamp_ms", 0))) < 200, "mask exposes a local clock for display freshness")
	var received: PackedByteArray = mask.get("bits", PackedByteArray())
	_expect(received.size() == 424 and received[0] == 5 and received[423] == 128, "bit order survives base64 transport")
	_expect(receiver.silhouette_packets == 1 and receiver.silhouette_accepted == 1
		and receiver.silhouette_pixels == 3, "debug counters show one visible camera mask")

	# A late packet, wrong body, or malformed mask must not replace the valid one.
	receiver.ingest(_silhouette(999, 1, bits).to_utf8_buffer())
	receiver.ingest(_silhouette(1001, 2, bits).to_utf8_buffer())
	receiver.ingest(_silhouette(2000, 1, bits).to_utf8_buffer())
	var malformed: Dictionary = JSON.parse_string(_silhouette(1002, 1, bits))
	malformed["bits"] = "!".repeat(568)
	receiver.ingest(JSON.stringify(malformed).to_utf8_buffer())
	malformed = JSON.parse_string(_silhouette(1002, 1, bits))
	malformed["w"] = 63
	receiver.ingest(JSON.stringify(malformed).to_utf8_buffer())
	_expect(receiver.get_silhouette().get("sensor_timestamp_ms", 0) == 1000, "bad packets leave the last good mask intact")
	_expect(receiver.silhouette_packets == 6 and receiver.silhouette_accepted == 1
		and not receiver.silhouette_last_reject.is_empty(), "debug counters identify rejected masks")
	receiver.ingest(_body_at_time(1200, 0.3).to_utf8_buffer())
	_expect(receiver.get_silhouette().is_empty(), "a mask behind the current body is cleared")
	receiver.ingest(_silhouette(1000, 1, bits).to_utf8_buffer())
	_expect(receiver.get_silhouette().is_empty(), "late masks cannot revive a stale silhouette")
	var smaller := PackedByteArray()
	smaller.resize(108)
	smaller[0] = 1
	receiver.ingest(_silhouette_size(1000, 1, 32, 27, smaller).to_utf8_buffer())
	_expect(receiver.get_silhouette().is_empty(), "an older downsampled mask is also dropped")

	var lost: Dictionary = JSON.parse_string(_body_at_time(1210, 0.3))
	lost["tracked"] = false
	receiver.ingest(JSON.stringify(lost).to_utf8_buffer())
	_expect(receiver.get_silhouette().is_empty(), "tracking loss clears the mask")
	receiver.ingest(_body_at_time(1220, 0.3).to_utf8_buffer())
	receiver.ingest(_silhouette(1220, 1, bits).to_utf8_buffer())
	_expect(not receiver.get_silhouette().is_empty(), "mask returns on reacquisition")
	receiver.ingest(_body_at_time(1250, 0.3).to_utf8_buffer())
	receiver.ingest(_silhouette_size(1250, 1, 32, 27, smaller).to_utf8_buffer())
	var reduced := receiver.get_silhouette()
	_expect(reduced.get("width", 0) == 32 and reduced.get("height", 0) == 27 and (reduced.get("bits", PackedByteArray()) as PackedByteArray).size() == 108, "downsampled dimensions and bytes accepted")
	receiver.silhouette_received_ms = Time.get_ticks_msec() - 201
	_expect(receiver.get_silhouette().is_empty(), "old masks expire if the camera pauses")
	receiver.ingest(_hello("kinect_v1").to_utf8_buffer())
	_expect(receiver.get_silhouette().is_empty(), "source change clears the mask")


func _test_bridge_silhouette_v1() -> void:
	_begin("v1 depth player-index masks are accepted like v2 masks")
	var receiver := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	receiver.ingest(_hello("kinect_v1").to_utf8_buffer())
	receiver.ingest(_body_at_time(1000, 0.3).to_utf8_buffer())
	var bits := PackedByteArray()
	bits.resize(424)
	bits[0] = 1
	receiver.ingest(_silhouette(1000, 1, bits).to_utf8_buffer())
	var mask := receiver.get_silhouette()
	_expect(mask.get("width", 0) == 64 and mask.get("body_id", 0) == 1, "v1 mask reaches the receiver")
	_expect(receiver.silhouette_accepted == 1 and receiver.silhouette_last_reject.is_empty(), "v1 mask is not rejected")


func _test_fallback_adapter_produces_real_joints() -> void:
	_begin("the no-sensor fallback synthesises a whole body")

	var adapter := UTFKctMouseKeyboardAdapter.new()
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

	# The synthetic body goes through normalization untouched, so the mouse path matches the sensor path.
	_set_profile(UTFKctAccessibilityProfile.new())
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
	_expect(not profile.smoothing_chosen, "smoothing is not marked as the player's choice")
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
	_expect(profile.get("preferred_hand") == null, "the retired preferred_hand key is ignored")
	_expect(profile.seated_mode == true, "a string in a bool field fell back to the default")


func _test_save_manager_keeps_look_settings() -> void:
	_begin("the trail style and background are game settings, and old saves get defaults")

	var fresh := GameSettings.new()
	_expect(fresh.trail_style == 0, "new settings start with the blue trail")
	_expect(fresh.background_style == 0, "new settings start on the dark background")
	_expect(UTFKctAccessibilityProfile.new().get("trail_style") == null, "the module profile has no trail style")
	_expect(UTFKctAccessibilityProfile.new().get("timers_enabled") == null, "the module profile has no timers switch")

	var chosen := GameSettings.new()
	chosen.trail_style = 3
	chosen.background_style = 2
	_save.save_settings(chosen)
	var loaded: GameSettings = _save.reload_settings()
	_expect(loaded.trail_style == 3, "the purple trail survives a save and load")
	_expect(loaded.background_style == 2, "the light background survives a save and load")

	# A save from before these settings existed has neither key.
	var old := ConfigFile.new()
	old.set_value("game", "voice_instructions", false)
	old.save(SETTINGS_PATH)
	loaded = _save.reload_settings()
	_expect(loaded.trail_style == 0, "an old save gets the default trail")
	_expect(loaded.background_style == 0, "an old save gets the default background")

	var broken := ConfigFile.new()
	broken.set_value("game", "trail_style", 9)
	broken.set_value("game", "background_style", "light")
	broken.save(SETTINGS_PATH)
	loaded = _save.reload_settings()
	_expect(loaded.trail_style == 0, "an out of range trail falls back to the default")
	_expect(loaded.background_style == 0, "a string background falls back to the default")


func _test_save_manager_keeps_play_settings() -> void:
	_begin("difficulty, model style and extra graphics are saved, and old or bad saves get defaults")

	var fresh := GameSettings.new()
	_expect(fresh.difficulty == GameSettings.DIFFICULTY_NORMAL, "new settings start on normal difficulty")
	_expect(fresh.model_style == 0, "new settings start with the classic models")
	_expect(not fresh.extra_graphics, "new settings start without extra graphics")
	_expect(GameSettings.DIFFICULTIES.size() == 3 and GameSettings.MODEL_STYLES.size() == 2,
		"there are three difficulties and two model styles")

	var chosen := GameSettings.new()
	chosen.difficulty = GameSettings.DIFFICULTY_HARD
	chosen.model_style = 1
	chosen.extra_graphics = true
	_save.save_settings(chosen)
	var written := ConfigFile.new()
	_expect(written.load(SETTINGS_PATH) == OK, "settings.cfg was written")
	_expect(written.get_value("game", "difficulty", -1) == GameSettings.DIFFICULTY_HARD
		and written.get_value("game", "model_style", -1) == 1
		and written.get_value("game", "extra_graphics", false) == true,
		"the three values sit in [game] under their own keys")
	var loaded: GameSettings = _save.reload_settings()
	_expect(loaded.difficulty == GameSettings.DIFFICULTY_HARD, "hard difficulty survives a save and load")
	_expect(loaded.model_style == 1, "the stylized models survive a save and load")
	_expect(loaded.extra_graphics, "extra graphics on survives a save and load")
	_expect(not GameSettings.new().dyslexic_font, "new settings start without the dyslexia font")
	loaded.dyslexic_font = true
	_save.save_settings(loaded)
	_expect(ConfigFile.new().load(SETTINGS_PATH) == OK and _save.reload_settings().dyslexic_font,
		"the dyslexia font survives a save and load")
	_save.get_settings().dyslexic_font = false
	_save.save_settings()

	var easy := GameSettings.new()
	easy.difficulty = GameSettings.DIFFICULTY_EASY
	_save.save_settings(easy)
	_expect(_save.reload_settings().difficulty == GameSettings.DIFFICULTY_EASY, "easy difficulty survives a save and load")

	# A save from before these settings existed has none of the keys.
	var old := ConfigFile.new()
	old.set_value("game", "trail_style", 2)
	old.save(SETTINGS_PATH)
	loaded = _save.reload_settings()
	_expect(loaded.difficulty == GameSettings.DIFFICULTY_NORMAL, "an old save gets normal difficulty")
	_expect(loaded.model_style == 0, "an old save gets the classic models")
	_expect(not loaded.extra_graphics, "an old save gets no extra graphics")
	_expect(loaded.trail_style == 2, "and keeps the values it had")

	var broken := ConfigFile.new()
	broken.set_value("game", "difficulty", 3)
	broken.set_value("game", "model_style", -1)
	broken.set_value("game", "extra_graphics", "yes")
	broken.save(SETTINGS_PATH)
	loaded = _save.reload_settings()
	_expect(loaded.difficulty == GameSettings.DIFFICULTY_NORMAL, "an out of range difficulty falls back to normal")
	_expect(loaded.model_style == 0, "a negative model style falls back to classic")
	_expect(not loaded.extra_graphics, "a string in extra graphics falls back to off")

	broken.set_value("game", "difficulty", "hard")
	broken.set_value("game", "model_style", 2)
	broken.set_value("game", "extra_graphics", 1)
	broken.save(SETTINGS_PATH)
	loaded = _save.reload_settings()
	_expect(loaded.difficulty == GameSettings.DIFFICULTY_NORMAL, "a string difficulty falls back to normal")
	_expect(loaded.model_style == 0, "a model style past the last set falls back to classic")
	_expect(not loaded.extra_graphics, "a number in extra graphics falls back to off")


## A profile.cfg from before the module split holds the module profile and
## the game settings together, plus keys no build reads any more. Every value
## lands on the right side, and saving drops only the retired keys.
func _test_old_combined_profile_migrates() -> void:
	_begin("an old combined profile.cfg keeps every value after the split")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	var old := ConfigFile.new()
	old.set_value("profile", "preferred_hand", 10)
	old.set_value("profile", "auto_hand", true)
	old.set_value("profile", "left_limit", -0.336)
	old.set_value("profile", "right_limit", 0.336)
	old.set_value("profile", "down_limit", -0.289)
	old.set_value("profile", "up_limit", 0.239)
	old.set_value("profile", "movement_sensitivity", 1.3)
	old.set_value("profile", "dwell_duration", 2.0)
	old.set_value("profile", "input_smoothing", 0.5)
	old.set_value("profile", "smoothing_chosen", true)
	old.set_value("profile", "swipe_threshold", 0.44)
	old.set_value("profile", "swipe_max_duration", 1.5)
	old.set_value("profile", "dead_zone", 0.05)
	old.set_value("profile", "seated_mode", false)
	old.set_value("profile", "reduced_motion", true)
	old.set_value("profile", "voice_instructions", false)
	old.set_value("profile", "timers_enabled", true)
	old.set_value("profile", "trail_style", 2)
	old.set_value("profile", "background_style", 1)
	old.set_value("profile", "locale", "de")
	old.set_value("meta", "saved_at", 1.0)
	old.save(PROFILE_PATH)

	_expect(_has_profile(), "the old file counts as a saved profile")
	var profile := _access.load_profile() as UTFKctAccessibilityProfile
	_expect(not _access.last_load_used_defaults(), "the module read real values")
	_expect_near(profile.left_limit, -0.336, "left limit kept")
	_expect_near(profile.right_limit, 0.336, "right limit kept")
	_expect_near(profile.down_limit, -0.289, "down limit kept")
	_expect_near(profile.up_limit, 0.239, "up limit kept")
	_expect_near(profile.movement_sensitivity, 1.3, "sensitivity kept")
	_expect_near(profile.dwell_duration, 2.0, "dwell kept")
	_expect_near(profile.input_smoothing, 0.5, "smoothing kept")
	_expect(profile.smoothing_chosen, "smoothing stays the player's choice")
	_expect_near(profile.swipe_threshold, 0.44, "swipe threshold kept")
	_expect_near(profile.swipe_max_duration, 1.5, "swipe duration kept")
	_expect_near(profile.dead_zone, 0.05, "dead zone kept")
	_expect(not profile.seated_mode, "standing kept")
	_expect(profile.reduced_motion, "reduced motion kept")

	var settings: GameSettings = _save.reload_settings()
	_expect(settings.trail_style == 2, "trail style moves to the game settings")
	_expect(settings.background_style == 1, "background moves to the game settings")
	_expect(not settings.voice_instructions, "voice off moves to the game settings")
	_expect(settings.locale == "de", "the chosen language moves to the game settings")

	# Saving the profile drops the retired keys and keeps everything else.
	_access.save_profile()
	var after := ConfigFile.new()
	after.load(PROFILE_PATH)
	_expect(not after.has_section_key("profile", "timers_enabled"), "the timers switch is gone")
	_expect(not after.has_section_key("profile", "preferred_hand"), "the old hand key is gone")
	_expect(after.get_value("profile", "trail_style", -1) == 2, "a key the module does not own is left alone")
	_save.save_settings()
	var moved := ConfigFile.new()
	_expect(moved.load(SETTINGS_PATH) == OK, "the first settings save writes settings.cfg")
	_expect(moved.get_value("game", "locale", "") == "de" and moved.get_value("game", "trail_style", -1) == 2,
		"settings.cfg holds the migrated values")
	_expect(_save.reload_settings().background_style == 1, "and they read back from settings.cfg")
	_set_profile(UTFKctAccessibilityProfile.new())


## Pointing utfpr_kinect/storage/profile_path somewhere new must not send an
## existing player back to calibration. While the new path has no file, the
## module and SaveManager read the legacy user://profile.cfg; the next save
## writes the new path and leaves the legacy file as it was.
func _test_moved_profile_path_reads_the_legacy_file() -> void:
	_begin("a moved profile path falls back to the legacy profile.cfg")
	const MOVED_FOLDER := "user://moved_profile_test"
	const MOVED_PATH := MOVED_FOLDER + "/profile.cfg"
	var setting := UTFKctSettings.PREFIX + UTFKctSettings.PROFILE_PATH
	var saved_setting: Variant = ProjectSettings.get_setting(setting)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	var old := ConfigFile.new()
	old.set_value("profile", "left_limit", -0.21)
	old.set_value("profile", "right_limit", 0.27)
	old.set_value("profile", "dwell_duration", 1.9)
	old.set_value("profile", "trail_style", 3)
	old.save(PROFILE_PATH)
	var legacy_bytes := FileAccess.get_file_as_bytes(PROFILE_PATH)
	ProjectSettings.set_setting(setting, MOVED_PATH)

	_expect(not FileAccess.file_exists(MOVED_PATH), "the configured file does not exist yet")
	_expect(_access.has_saved_profile(), "the legacy file still counts as a saved profile")
	var profile := _access.load_profile() as UTFKctAccessibilityProfile
	_expect(not _access.last_load_used_defaults(), "the module read the legacy values")
	_expect_near(profile.left_limit, -0.21, "left limit read from the legacy file")
	_expect_near(profile.dwell_duration, 1.9, "dwell read from the legacy file")
	_expect(_save.reload_settings().trail_style == 3, "SaveManager reads the same legacy file")

	_access.save_profile()
	var moved := ConfigFile.new()
	_expect(moved.load(MOVED_PATH) == OK, "the next save writes the configured path")
	_expect_near(float(moved.get_value("profile", "left_limit", 0.0)), -0.21, "with the player's values")
	_expect(FileAccess.get_file_as_bytes(PROFILE_PATH) == legacy_bytes, "and leaves the legacy file untouched")

	ProjectSettings.set_setting(setting, saved_setting)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(MOVED_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(MOVED_FOLDER))
	_save.reload_settings()
	_set_profile(UTFKctAccessibilityProfile.new())


## The player's own smoothing choice is saved, so the next Kinect connect does not put the device default over it.
func _test_chosen_smoothing_survives_a_restart() -> void:
	_begin("a chosen smoothing survives a restart and a device default")
	var previous_session: Node = load("res://addons/utfpr_kinect/core/accessibility_manager.gd").new()
	previous_session.set_player_smoothing(0.6)
	_access.save_profile(previous_session.get_profile())
	previous_session.free()
	# What boot.gd does on the next start.
	_access.load_profile()
	_access.apply_device_defaults({"smoothing_default": 0.2})
	_expect_near(_access.get_profile().input_smoothing, 0.6, "the device default leaves the choice alone")
	_set_profile(UTFKctAccessibilityProfile.new())
	_access.apply_device_defaults({"smoothing_default": 0.2})
	_expect_near(_access.get_profile().input_smoothing, 0.2, "an unchosen smoothing takes the device default")
	_set_profile(UTFKctAccessibilityProfile.new())


## Walks GameSettings' own property list, so a new setting SaveManager forgets to write or read fails here.
func _test_every_game_setting_round_trips() -> void:
	_begin("every GameSettings value survives a save and a fresh read")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	# Without settings.cfg SaveManager reads the legacy keys an earlier test left in the profile.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE_PATH))
	var defaults: GameSettings = _save.reload_settings()
	var chosen := {}
	for property: Dictionary in defaults.get_script().get_script_property_list():
		if not (int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var property_name: String = property["name"]
		var value: Variant = defaults.get(property_name)
		match typeof(value):
			TYPE_BOOL:
				chosen[property_name] = not value
			TYPE_INT:
				chosen[property_name] = 50 if property_name in ["volume", "voice_volume"] else int(value) + 1
			TYPE_STRING:
				chosen[property_name] = "de"
			_:
				_expect(false, "%s has a type this test can change" % property_name)
	_expect(chosen.size() >= 11, "the walk found the settings (%d)" % chosen.size())
	for property_name: String in chosen:
		defaults.set(property_name, chosen[property_name])
	_save.save_settings(defaults)
	var loaded: GameSettings = _save.reload_settings()
	for property_name: String in chosen:
		_expect(loaded.get(property_name) == chosen[property_name],
			"%s came back as %s" % [property_name, loaded.get(property_name)])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	_save.reload_settings()


func _test_volume_is_kept_and_clamped_on_read() -> void:
	_begin("the saved volume comes back and is clamped on read")
	for entry: Array in [[35, 35, "a saved value"], [400, 100, "too big"], [-5, 0, "too small"], ["loud", 100, "not a number"]]:
		var config := ConfigFile.new()
		config.set_value("game", "volume", entry[0])
		config.save(SETTINGS_PATH)
		_expect(_save.reload_settings().volume == entry[1], "%s reads as %d" % [entry[2], entry[1]])
	var fresh := ConfigFile.new()
	fresh.save(SETTINGS_PATH)
	_expect(_save.reload_settings().music_volume == 40, "music starts at 40 percent")
	fresh.set_value("game", "music_volume", 500)
	fresh.save(SETTINGS_PATH)
	_expect(_save.reload_settings().music_volume == 100, "too much music reads as 100")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	_save.reload_settings()


func _test_slice_hand_size_is_clamped_on_read() -> void:
	_begin("the saved hand size is clamped on read")
	var config_script: GDScript = load("res://minigames/energy_slice/energy_slice_config.gd")
	var low: int = config_script.get_script_constant_map()["HAND_SIZE_MIN"]
	var high: int = config_script.get_script_constant_map()["HAND_SIZE_MAX"]
	for entry: Array in [[high + 400, high, "too big"], [low - 30, low, "too small"], ["huge", low, "not a number"], [low + 15, low + 15, "in range"]]:
		var config := ConfigFile.new()
		config.set_value("game", "slice_hand_size", entry[0])
		config.save(SETTINGS_PATH)
		_expect(_save.reload_settings().slice_hand_size == entry[1], "%s reads as %d" % [entry[2], entry[1]])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PATH))
	_save.reload_settings()


## A bridge announces seated each time it connects, which used to put the player's standing choice back to seated and save it.
func _test_chosen_posture_survives_a_device_announcement() -> void:
	_begin("a chosen posture survives a restart and a device announcement")
	_set_profile(UTFKctAccessibilityProfile.new())
	_access.set_player_seated(false)
	_access.save_profile()
	_access.load_profile()
	_access.apply_device_defaults({"seated": true})
	_expect(not _access.is_seated_mode(), "the device leaves the choice alone")
	_access.save_profile()
	_access.load_profile()
	_expect(not _access.is_seated_mode(), "and a later save keeps it")

	_set_profile(UTFKctAccessibilityProfile.new())
	_access.get_profile().seated_mode = false
	_access.apply_device_defaults({"seated": true})
	_expect(_access.is_seated_mode(), "an unchosen posture takes the device's")

	var old := ConfigFile.new()
	old.set_value("profile", "left_limit", -0.3)
	old.set_value("profile", "seated_mode", false)
	old.save(PROFILE_PATH)
	_access.load_profile()
	_access.apply_device_defaults({"seated": true})
	_expect(not _access.is_seated_mode(), "standing in a save older than the mark counts as chosen")
	_set_profile(UTFKctAccessibilityProfile.new())


## The autoload reads the file itself, so a scene started without boot.gd cannot save defaults over it.
func _test_a_scene_run_without_boot_keeps_the_saved_profile() -> void:
	_begin("the manager holds the saved profile before any boot scene runs")
	var saved := UTFKctAccessibilityProfile.new()
	saved.dwell_duration = 2.6
	_access.save_profile(saved)
	var fresh_start: Node = load("res://addons/utfpr_kinect/core/accessibility_manager.gd").new()
	root.add_child(fresh_start)
	_expect_near(fresh_start.get_dwell_duration(), 2.6, "the saved hold time is live at startup")
	_expect(not fresh_start.last_load_used_defaults(), "and it came from the file")
	fresh_start.free()
	_set_profile(UTFKctAccessibilityProfile.new())


## Skip means "not now": it used to replace the whole profile with defaults and save them.
func _test_skipping_calibration_keeps_the_player_settings() -> void:
	_begin("skipping a recalibration keeps every setting and the calibrated reach")
	var chosen := UTFKctAccessibilityProfile.new()
	chosen.left_limit = -0.2
	chosen.right_limit = 0.2
	chosen.dwell_duration = 2.6
	chosen.reduced_motion = true
	_set_profile(chosen)
	_access.save_profile()
	var screen: Node = (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
	root.add_child(screen)
	screen.call("_skip_calibration")
	var reread := UTFKctProfileStore.read(UTFKctSettings.profile_path())
	_expect_near(reread.dwell_duration, 2.6, "the hold time on disk is kept")
	_expect(reread.reduced_motion, "the calm screen on disk is kept")
	_expect_near(reread.left_limit, -0.2, "the calibrated reach on disk is kept")
	screen.free()
	_set_profile(UTFKctAccessibilityProfile.new())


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


## Runs one horizontal calibration the way the calibration screen does and returns Vector2(left, right).
## Each side edge reads its own named hand, so the right hand is never recorded as the left reach.
func _test_calibration_reads_the_named_hand() -> void:
	_begin("Calibration reads the LEFT hand for left, the RIGHT hand for right")
	_set_profile(UTFKctAccessibilityProfile.new())
	_access.begin_calibration(0)
	# The right hand is further left than the left hand (arms crossed). The
	# left edge must still come from the left hand.
	_normalize(_two_hands(Vector3(-0.21, 0.0, -0.3), Vector3(-0.30, 0.0, -0.3)))
	var sample: Dictionary = _access.calibration_sample(0, -1)
	_expect(sample.hand == &"left", "the left edge sample is the left hand")
	_expect(_access.record_calibration_extreme(0, -1), "the left edge records")
	# The left hand wanders far left as INFERRED while the right hand reaches
	# right: the inferred sample must not change anything.
	var state := _two_hands(Vector3(-0.9, 0.0, -0.3), Vector3(0.27, 0.0, -0.3))
	state.get_joint(UTFKctGenericJoint.Id.HAND_LEFT).tracking = UTFKctGenericJoint.Tracking.INFERRED
	_normalize(state)
	_expect(_access.record_calibration_extreme(0, 1), "the right edge records")
	_access.finish_calibration()
	var profile: UTFKctAccessibilityProfile = _access.get_profile()
	_expect_near(profile.left_limit, -0.21, "left edge is the left hand's reach")
	_expect_near(profile.right_limit, 0.27, "right edge is the right hand's reach")

	_access.begin_calibration(1)
	_normalize(_two_hands(Vector3(-0.2, 0.30, -0.3), Vector3(0.2, 0.22, -0.3)))
	_expect(_access.record_calibration_extreme(1, 1), "the top edge records")
	_normalize(_two_hands(Vector3(-0.2, -0.18, -0.3), Vector3(0.2, -0.33, -0.3)))
	_expect(_access.record_calibration_extreme(1, -1), "the bottom edge records")
	_access.finish_calibration()
	profile = _access.get_profile()
	_expect_near(profile.up_limit, 0.30, "the top edge is the higher of both hands")
	_expect_near(profile.down_limit, -0.33, "the bottom edge is the lower of both hands")

	# One arm is enough. A left hand lost for a moment blocks the left edge
	# rather than swapping in the right hand, but a left hand that has not been
	# seen for CALIBRATION_ABSENT_MS lets the right hand stand in.
	_access.begin_calibration(0)
	_normalize(_body(Vector3(-0.18, 0.0, -0.3)))
	var seen: Dictionary = _access.get("_hand_seen_ms")
	seen[&"left"] = Time.get_ticks_msec() - 1000
	_expect(not _access.record_calibration_extreme(0, -1),
		"a left hand lost for 1 s does not hand the left edge to the right hand")
	seen[&"left"] = Time.get_ticks_msec() - _access.CALIBRATION_ABSENT_MS - 500
	_expect(_access.record_calibration_extreme(0, -1), "a player with one arm can still set the left edge")
	_expect_near(float(_access.get_captured_extremes()["0:-1"]), -0.18, "from the hand they have")
	_access.cancel_calibration()
	_set_profile(UTFKctAccessibilityProfile.new())


## Each hand reports its own tracking. A body counts as tracked with only an
## inferred hand, but that hand cannot drive a hold.
func _test_cursor_hand_tracking() -> void:
	_begin("Each hand reports its own tracking")
	var im := root.get_node(^"UTFKctInputManager")
	var saved := _hold_input_manager(im)
	_set_profile(UTFKctAccessibilityProfile.new())
	var state := _body(Vector3(0.2, 0.0, -0.3))
	_drive(im, state, 1, 0.05)
	_expect(im.is_hand_tracked(&"right"), "a tracked right hand is tracked")
	_expect(not im.is_hand_tracked(&"left"), "a missing left hand is not")
	_expect(im.is_any_hand_tracked(), "one hand is enough to count as found")
	_expect(im.get("_primary") == &"right", "the primary hand, which feeds the swipe detector, is the right")
	state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).tracking = UTFKctGenericJoint.Tracking.INFERRED
	_expect(im.is_player_tracked(), "the body still counts as tracked")
	_expect(not im.is_hand_pointing(&"right"), "an inferred hand cannot hold")
	_expect(not im.is_any_hand_tracked(), "no hand is found")
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT,
		UTFKctJointData.create(state.shoulder_center() + Vector3(-0.2, 0.0, -0.3), UTFKctGenericJoint.Tracking.TRACKED))
	_drive(im, state, 1, 0.05)
	_expect(im.is_hand_pointing(&"left"), "the left hand points on its own")
	_expect(im.get("_primary") == &"right", "the primary does not jump on one frame")
	_drive(im, state, 10, 0.05)
	_expect(im.get("_primary") == &"left",
		"the primary moves to the left hand after the right is lost for 0.4 s")
	im.set("_tracked", false)
	_expect(not im.is_any_hand_tracked(), "no player means no hand")
	_restore_input_manager(im, saved)


## INFERRED frames on one hand freeze only that hand's cursor, and neither cursor changes identity.
func _test_flicker_on_one_hand_leaves_the_other_alone() -> void:
	_begin("An INFERRED/TRACKED flicker on one hand leaves the other alone")
	var im := root.get_node(^"UTFKctInputManager")
	var saved := _hold_input_manager(im)
	_set_profile(UTFKctAccessibilityProfile.new())
	var state := _two_hands(Vector3(-0.2, 0.05, -0.3), Vector3(0.2, 0.0, -0.3))
	_drive(im, state, 10, 0.033)
	var left_start: Vector2 = im.get_hand_cursor(&"left")
	var right_start: Vector2 = im.get_hand_cursor(&"right")
	_expect(left_start.x < 0.5 and right_start.x > 0.5, "left cursor on the left, right on the right")
	var changes: Array = []
	var right_joint := state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	var right_home := right_joint.position
	var frozen_ok := true
	var left_steady := true
	for i in 40:
		var inferred := i % 2 == 0
		if inferred:
			right_joint.tracking = UTFKctGenericJoint.Tracking.INFERRED
			# A Kinect guess can throw a lost hand across the body.
			right_joint.position = right_home + Vector3(-0.6, 0.1, 0.0)
		else:
			right_joint.tracking = UTFKctGenericJoint.Tracking.TRACKED
			right_joint.position = right_home
		var before: Vector2 = im.get_hand_cursor(&"right")
		_drive(im, state, 1, 0.033)
		if inferred and im.get_hand_cursor(&"right") != before:
			frozen_ok = false
		if im.get_hand_cursor(&"left").distance_to(left_start) > 0.0001:
			left_steady = false
		if im.get("_primary") != &"right":
			changes.append(im.get("_primary"))
	_expect(frozen_ok, "inferred frames freeze the right cursor")
	_expect(left_steady, "the left cursor never moves")
	_expect(im.get_hand_cursor(&"right").x > 0.5, "the right cursor stays on the right")
	_expect(changes.is_empty() and im.get("_primary") == &"right",
		"the primary hand never switches")
	_expect(im.is_hand_visible(&"right"), "the flickering hand stays visible")
	_restore_input_manager(im, saved)


## A hand hanging at the player's side is resting: it has no pull on targets
## and cannot charge a hold, while the raised hand works normally.
func _test_resting_hand_is_ignored() -> void:
	_begin("A resting hand cannot point or charge a hold")
	var im := root.get_node(^"UTFKctInputManager")
	var saved := _hold_input_manager(im)
	_set_profile(UTFKctAccessibilityProfile.new())
	# Default reach: down -0.30, up 0.25, so -0.45 is below the bottom edge.
	var state := _two_hands(Vector3(-0.2, -0.45, -0.1), Vector3(0.2, 0.0, -0.3))
	_drive(im, state, 5, 0.033)
	_expect(im.is_hand_resting(&"left"), "a hand at the side is resting")
	_expect(im.is_hand_tracked(&"left"), "while still tracked")
	_expect(not im.is_hand_pointing(&"left"), "it does not point")
	_expect(not im.is_hand_present(&"left"), "it is over no target")
	_expect(im.is_hand_visible(&"left"), "its cursor is still drawn (dimmed)")
	_expect(im.is_hand_pointing(&"right"), "the raised hand points")
	im.set_hand_owner(&"left", &"rest_tile")
	for i in 30:
		im.call("_feed_gestures", 0.05)
	_expect(im.get_hand_dwell_progress(&"left") == 0.0, "a resting hand never charges")
	im.set_hand_owner(&"left", &"")
	# Hysteresis: between the enter and exit lines the hand stays resting.
	var left := state.get_joint(UTFKctGenericJoint.Id.HAND_LEFT)
	var shoulders := state.shoulder_center()
	var profile: UTFKctAccessibilityProfile = _access.get_profile()
	var span := profile.up_limit - profile.down_limit
	var between: float = profile.down_limit + span * (im.REST_ENTER_Y + im.REST_EXIT_Y) * 0.5
	left.position = shoulders + Vector3(-0.2, between, -0.3)
	_drive(im, state, 5, 0.033)
	_expect(im.is_hand_resting(&"left"), "between the lines the hand stays resting")
	left.position = shoulders + Vector3(-0.2, 0.0, -0.3)
	_drive(im, state, 5, 0.033)
	_expect(not im.is_hand_resting(&"left"), "raised past the exit line it points again")
	_expect(im.is_hand_pointing(&"left"), "and can hold")
	_restore_input_manager(im, saved)


## A hold in progress when the player walks away must tell its target, or the
## tile's charge bar freezes part-full.
func _test_losing_the_player_cancels_a_hold() -> void:
	_begin("Losing the player cancels a hold out loud")
	var im := root.get_node(^"UTFKctInputManager")
	var saved := _hold_input_manager(im)
	var state := _body(Vector3(0.2, 0.0, -0.3))
	_drive(im, state, 1, 0.05)
	im.set_hand_owner(&"right", &"test_tile")
	var dwell = im.get("_holds").get_pointer(&"right").dwell
	dwell.feed(true, Vector2(0.5, 0.5), 0.2)
	_expect(dwell.is_active(), "the hold is running")
	var hand_cancelled: Array = []
	var on_hand_cancel := func(hand: StringName, id: StringName) -> void:
		hand_cancelled.append([hand, id])
	im.hand_dwell_cancelled.connect(on_hand_cancel)
	state.player_tracked = false
	im.call("_update_tracking")
	im.hand_dwell_cancelled.disconnect(on_hand_cancel)
	_expect(hand_cancelled == [[&"right", &"test_tile"]], "the owner hears hand_dwell_cancelled once, naming the hand")
	_expect(not dwell.is_active(), "the hold is cleared")
	_restore_input_manager(im, saved)


## The sensor hands tracking to a different person without a gap. The first
## player's half-charged hold must be cancelled out loud and their claims
## dropped, so the newcomer cannot finish a hold they never started.
func _test_a_new_body_does_not_inherit_a_hold() -> void:
	_begin("A new body does not inherit the previous player's hold")
	var im := root.get_node(^"UTFKctInputManager")
	var saved := _hold_input_manager(im)
	_set_profile(UTFKctAccessibilityProfile.new())
	var first := _two_hands(Vector3(-0.2, 0.0, -0.3), Vector3(0.2, 0.0, -0.3))
	first.body_id = 1
	_drive(im, first, 2, 0.05)
	im.set_hand_owner(&"right", &"test_body_tile")
	for i in 10:
		im.call("_feed_gestures", 0.05)
	_expect(im.get_hand_dwell_progress(&"right") > 0.0, "the first player's hold is charging")
	var cancelled: Array = []
	var on_cancel := func(hand: StringName, id: StringName) -> void: cancelled.append([hand, id])
	im.hand_dwell_cancelled.connect(on_cancel)
	var second := _two_hands(Vector3(-0.2, 0.0, -0.3), Vector3(0.2, 0.0, -0.3))
	second.body_id = 2
	_drive(im, second, 1, 0.05)
	im.hand_dwell_cancelled.disconnect(on_cancel)
	_expect(cancelled == [[&"right", &"test_body_tile"]], "the target hears its hold cancelled")
	_expect(im.get_hand_owner(&"right") == &"", "the claim is dropped")
	_expect(im.get_hand_dwell_progress(&"right") == 0.0, "no charge carries over")
	var completed: Array = []
	var on_complete := func(hand: StringName, id: StringName) -> void: completed.append(id)
	im.hand_dwell_completed.connect(on_complete)
	for i in 20:
		im.call("_feed_gestures", 0.05)
	im.hand_dwell_completed.disconnect(on_complete)
	_expect(completed.is_empty(), "the newcomer completes nothing without claiming")
	_restore_input_manager(im, saved)


func _hold_input_manager(im: Node) -> Dictionary:
	var saved := {"active": im.get("_active"), "state": im.get("_state"), "tracked": im.get("_tracked")}
	im.set("_active", null)
	return saved


func _restore_input_manager(im: Node, saved: Dictionary) -> void:
	for hand: StringName in im.get_hand_ids():
		im.set_hand_owner(hand, &"")
	im.set("_active", saved.active)
	im.set("_state", saved.state)
	im.set("_tracked", saved.tracked)
	im.call("_reset_hands")


## Runs UTFKctInputManager's per-frame hand pipeline on a hand-made state.
func _drive(im: Node, state: UTFKctPlayerInputState, frames: int, delta: float) -> void:
	im.set("_state", state)
	for i in frames:
		im.call("_update_tracking")
		im.call("_update_hands", delta)
		im.call("_update_primary", delta)


func _capture_span(left_metres: float, right_metres: float) -> Vector2:
	_set_profile(UTFKctAccessibilityProfile.new())
	_access.begin_calibration(0)

	# The left edge is read from the left hand and the right edge from the
	# right hand, the way the calibration screen asks for them.
	_normalize(_two_hands(Vector3(left_metres, 0.0, 0.0), Vector3(0.1, 0.0, 0.0)))
	_access.record_calibration_extreme(0, -1)

	_normalize(_two_hands(Vector3(-0.1, 0.0, 0.0), Vector3(right_metres, 0.0, 0.0)))
	_access.record_calibration_extreme(0, 1)

	_access.finish_calibration()
	var profile: UTFKctAccessibilityProfile = _access.get_profile()
	return Vector2(profile.left_limit, profile.right_limit)


func _set_profile(profile: UTFKctAccessibilityProfile) -> void:
	_access.set_profile(profile)


## Records both hands for calibration, as UTFKctInputManager does every frame, and
## returns the right hand's 0..1 point, or the left's when the right is absent.
func _normalize(state: UTFKctPlayerInputState) -> Vector2:
	_access.observe_hands(state)
	var point: Vector2 = _access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_RIGHT)
	if point.x >= 0.0:
		return point
	return _access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_LEFT)


func _swipe_threshold() -> float:
	return _access.get_swipe_threshold()


## Reads the file without making it the active profile.
func _load_profile() -> UTFKctAccessibilityProfile:
	return UTFKctProfileStore.read(UTFKctSettings.profile_path())


func _has_profile() -> bool:
	return _access.has_saved_profile()


func _expect_setting_pinned() -> void:
	_begin("this game keeps the profile where older builds saved it")
	_expect(UTFKctSettings.profile_path() == PROFILE_PATH, "profile_path is %s" % UTFKctSettings.profile_path())


## A plausible upper body with the acting hand at [param hand_offset] metres
## from the shoulder centre.
func _body(hand_offset: Vector3) -> UTFKctPlayerInputState:
	return _body_at(hand_offset, Vector3(0.0, 0.45, 2.10))


func _body_at(hand_offset: Vector3, shoulder_centre: Vector3) -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.source_id = &"test"
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT,
		UTFKctJointData.create(shoulder_centre + Vector3(-0.19, 0.0, 0.0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT,
		UTFKctJointData.create(shoulder_centre + Vector3(0.19, 0.0, 0.0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.TORSO,
		UTFKctJointData.create(shoulder_centre + Vector3(0.0, -0.27, 0.0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HEAD,
		UTFKctJointData.create(shoulder_centre + Vector3(0.0, 0.16, 0.0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT,
		UTFKctJointData.create(shoulder_centre + hand_offset, tracked))
	return state


## A body with both hands raised, each at its own offset from the shoulders.
func _two_hands(left_offset: Vector3, right_offset: Vector3) -> UTFKctPlayerInputState:
	var state := _body(right_offset)
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT,
		UTFKctJointData.create(state.shoulder_center() + left_offset, UTFKctGenericJoint.Tracking.TRACKED))
	return state


## Loaded here, not at the top, because gesture scripts name an autoload that exists only after this file compiles.
func _new_gesture(path: String) -> Node:
	var script := load(path) as GDScript
	var node := script.new() as Node
	root.add_child(node)
	return node


func _make_dwell(duration: float) -> Node:
	var profile := UTFKctAccessibilityProfile.new()
	profile.dwell_duration = duration
	_set_profile(profile)
	return _new_gesture("res://addons/utfpr_kinect/core/gestures/dwell_detector.gd")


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


func _silhouette(timestamp: int, bid: int, bits: PackedByteArray) -> String:
	return _silhouette_size(timestamp, bid, 64, 53, bits)


func _silhouette_size(timestamp: int, bid: int, width: int, height: int, bits: PackedByteArray) -> String:
	return JSON.stringify({
		"t": "silhouette",
		"ts": timestamp,
		"bid": bid,
		"w": width,
		"h": height,
		"bits": Marshalls.raw_to_base64(bits),
	})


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
	_save.reload_settings()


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
