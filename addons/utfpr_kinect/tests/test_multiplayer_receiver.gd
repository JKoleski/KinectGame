## Headless checks for the multi-body receive path and its wiring into
## UTFKctInputManager's roster.
##
##     godot --headless --path . -s res://addons/utfpr_kinect/tests/test_multiplayer_receiver.gd
##
## Feeds synthetic "mbody" datagrams (addons/utfpr_kinect/docs/MULTIPLAYER.md) through ingest(),
## with no bridge process and no socket traffic. Exits 0 when everything
## passes, 1 otherwise. Runs on the first process frame so the autoloads exist.
extends SceneTree

const T := UTFKctGenericJoint.Tracking.TRACKED
const I := UTFKctGenericJoint.Tracking.INFERRED

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false
## Roster facts captured at the end of the last multiplayer session.
var _roster_seen: Dictionary = {}


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("")
	print("=== Multi-body receiver tests ===")
	print("")
	_test_frame_assembly()
	_test_incomplete_frames_are_dropped()
	_test_stale_timestamps_and_age()
	_test_per_body_history_is_isolated()
	_test_empty_frame_clears()
	_test_malformed_mbody_is_ignored()
	_test_single_body_path_is_untouched()
	_test_max_bodies_from_hello()
	_test_adapter_api()
	_test_roster_end_to_end()
	_test_input_manager_single_player_is_identical()
	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


# --- packets -----------------------------------------------------------------


func _hello(dev: String, bodies: int = -1) -> PackedByteArray:
	var msg := {"t": "hello", "proto": 1, "dev": dev, "rate": 30}
	if bodies >= 0:
		msg["bodies"] = bodies
	return JSON.stringify(msg).to_utf8_buffer()


## A standing body centred on x at 2.1 m. hand_state 2 tracked, 1 inferred.
func _joints(x: float, hand_x: float, hand_state: int = 2) -> Dictionary:
	return {
		"head": [x, 0.61, 2.10, 2],
		"torso": [x, 0.18, 2.12, 2],
		"hip_center": [x, 0.00, 2.13, 2],
		"shoulder_left": [x - 0.18, 0.45, 2.11, 2],
		"shoulder_right": [x + 0.18, 0.45, 2.11, 2],
		"hand_left": [x - 0.30, -0.02, 1.95, 2],
		"hand_right": [hand_x, 0.05, 1.94, hand_state],
	}


func _mbody(ts: int, bid: int, i: int, n: int, joints: Dictionary) -> PackedByteArray:
	return JSON.stringify({"t": "mbody", "ts": ts, "bid": bid, "i": i, "n": n, "j": joints}).to_utf8_buffer()


func _empty(ts: int) -> PackedByteArray:
	return JSON.stringify({"t": "mbody", "ts": ts, "n": 0}).to_utf8_buffer()


func _body(ts: int, bid: int, joints: Dictionary) -> PackedByteArray:
	return JSON.stringify({"t": "body", "ts": ts, "tracked": true, "bid": bid, "j": joints}).to_utf8_buffer()


## One whole multi frame: [[bid, x, hand_x], ...] in index order.
func _frame(receiver: UTFKctKinectBridgeAdapter.SharedReceiver, ts: int, bodies: Array) -> void:
	for i in bodies.size():
		var b: Array = bodies[i]
		receiver.ingest(_mbody(ts, int(b[0]), i, bodies.size(), _joints(float(b[1]), float(b[2]))))


func _fresh() -> UTFKctKinectBridgeAdapter.SharedReceiver:
	var receiver := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	receiver.ingest(_hello("kinect_v2", 6))
	return receiver


func _ids(states: Array) -> Array:
	var out: Array = []
	for s: UTFKctPlayerInputState in states:
		out.append(s.body_id)
	return out


func _hand_x(states: Array, bid: int) -> float:
	for s: UTFKctPlayerInputState in states:
		if s.body_id == bid:
			var j := s.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
			return j.position.x if j != null else NAN
	return NAN


## The newest received hand x for one body, before any interpolation.
func _raw_x(r: UTFKctKinectBridgeAdapter.SharedReceiver, bid: int) -> float:
	var track := r.mb_tracks.get(bid, null) as UTFKctKinectBridgeAdapter.BodyTrack
	if track == null or not track.joints.has(UTFKctGenericJoint.Id.HAND_RIGHT):
		return NAN
	return (track.joints[UTFKctGenericJoint.Id.HAND_RIGHT] as UTFKctJointData).position.x


# --- tests -------------------------------------------------------------------


func _test_frame_assembly() -> void:
	_begin("mbody packets assemble into one frame per ts")
	var r := _fresh()
	r.ingest(_mbody(1000, 3, 0, 2, _joints(-0.6, -0.4)))
	_expect(r.mb_frames == 0 and r.collect_states(&"kinect_v2").is_empty(), "half a frame is not published")
	r.ingest(_mbody(1000, 7, 1, 2, _joints(0.6, 0.8)))
	var states := r.collect_states(&"kinect_v2")
	_expect(r.mb_frames == 1 and _ids(states) == [3, 7], "complete frame gives both bodies in index order")
	_expect(states[0].player_tracked and states[0].source_id == &"kinect_v2", "states are tracked and name their source")
	_expect(is_equal_approx(_hand_x(states, 7), 0.8), "each state carries its own joints")
	# Packets of one frame may arrive in any order.
	r.ingest(_mbody(1033, 7, 1, 2, _joints(0.6, 0.7)))
	r.ingest(_mbody(1033, 3, 0, 2, _joints(-0.6, -0.3)))
	_expect(r.mb_frames == 2 and r.mb_last_ts == 1033, "out-of-order indices still complete the frame")
	var again := r.collect_states(&"kinect_v2")
	_expect(again[0] != states[0], "every call builds fresh state objects")


func _test_incomplete_frames_are_dropped() -> void:
	_begin("an incomplete frame is dropped when a newer ts arrives")
	var r := _fresh()
	_frame(r, 1000, [[3, -0.6, -0.4], [7, 0.6, 0.8]])
	r.ingest(_mbody(1033, 3, 0, 2, _joints(-0.6, 0.1)))
	_frame(r, 1066, [[3, -0.6, -0.2], [7, 0.6, 0.9]])
	_expect(r.mb_dropped == 1 and r.mb_last_ts == 1066, "frame 1033 dropped, 1066 published")
	_expect(is_equal_approx(_raw_x(r, 3), -0.2), "the dropped frame's body never shows")
	r.ingest(_mbody(1033, 7, 1, 2, _joints(0.6, 0.0)))
	_expect(r.mb_stale == 1 and is_equal_approx(_raw_x(r, 7), 0.9), "a straggler from the dropped frame is stale")
	# A straggler older than the frame being assembled does not disturb it.
	r.ingest(_mbody(1100, 3, 0, 2, _joints(-0.6, -0.1)))
	r.ingest(_mbody(1090, 7, 1, 2, _joints(0.6, 0.0)))
	r.ingest(_mbody(1100, 7, 1, 2, _joints(0.6, 0.5)))
	_expect(r.mb_last_ts == 1100 and r.mb_stale == 2 and r.mb_dropped == 1, "an older packet mid-assembly is ignored")
	# A frame that changes its own n is not trusted.
	r.ingest(_mbody(1133, 3, 0, 2, _joints(-0.6, -0.1)))
	r.ingest(_mbody(1133, 7, 1, 3, _joints(0.6, 0.5)))
	_expect(r.mb_last_ts == 1100 and r.mb_dropped == 2, "inconsistent n drops the frame")


func _test_stale_timestamps_and_age() -> void:
	_begin("stale timestamps and stale frames")
	var r := _fresh()
	_frame(r, 2000, [[3, -0.6, -0.4], [7, 0.6, 0.8]])
	_frame(r, 1900, [[3, -0.6, 0.3], [7, 0.6, 0.3]])
	_frame(r, 2000, [[3, -0.6, 0.3], [7, 0.6, 0.3]])
	_expect(r.mb_stale == 4 and r.mb_last_ts == 2000, "older or repeated ts is dropped")
	_expect(is_equal_approx(_hand_x(r.collect_states(&"kinect_v2"), 3), -0.4), "and cannot rewind a body")
	r.ingest(_body(2000, 3, _joints(-0.6, -0.4)))
	r.mb_frame_ms -= UTFKctKinectBridgeAdapter.MULTI_MAX_AGE_MS + 1
	var fallback := r.collect_states(&"kinect_v2")
	_expect(not r.has_fresh_multi() and _ids(fallback) == [3], "an old multi frame falls back to the locked body")
	var never := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	never.ingest(_hello("kinect_v2", 6))
	never.ingest(_body(10, 1, _joints(0.0, 0.2)))
	_expect(_ids(never.collect_states(&"kinect_v2")) == [1], "a bridge without --multi still gives one state")


func _test_per_body_history_is_isolated() -> void:
	_begin("interpolation and inferred blending stay inside one body")
	var r := _fresh()
	_frame(r, 3000, [[3, -0.6, 0.2], [5, 0.6, 0.8]])
	# Next frame: the bridge lists the bodies the other way round, body 3's
	# hand turns INFERRED and body 5's hand moves.
	r.ingest(_mbody(3033, 5, 0, 2, _joints(0.6, 0.6)))
	r.ingest(_mbody(3033, 3, 1, 2, _joints(-0.6, 1.2, I)))
	var t3 := r.mb_tracks[3] as UTFKctKinectBridgeAdapter.BodyTrack
	var t5 := r.mb_tracks[5] as UTFKctKinectBridgeAdapter.BodyTrack
	var inferred := (t3.joints[UTFKctGenericJoint.Id.HAND_RIGHT] as UTFKctJointData)
	_expect(absf(inferred.position.x - 0.4) < 0.001, "inferred hand blends with its own last sample, 0.2 -> 0.4 (got %.3f)" % inferred.position.x)
	_expect(inferred.tracking == I, "and stays marked inferred")
	var mid := UTFKctPlayerInputState.new()
	t5.fill_state(mid, t5.body_ms + 16)
	var x := mid.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x
	_expect(x < 0.8 and x > 0.6, "body 5 interpolates between its own samples (%.3f)" % x)
	var start := UTFKctPlayerInputState.new()
	t5.fill_state(start, t5.body_ms)
	_expect(absf(start.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x - 0.8) < 0.001, "body 5 starts from its own previous hand, not body 3's")
	# Body 3 leaves for a frame, then its id returns: its history is gone.
	_frame(r, 3066, [[5, 0.6, 0.6]])
	_expect(not r.mb_tracks.has(3), "a body missing from a frame loses its history")
	r.ingest(_mbody(3100, 5, 0, 2, _joints(0.6, 0.6)))
	r.ingest(_mbody(3100, 3, 1, 2, _joints(-0.6, 1.2, I)))
	var back := (r.mb_tracks[3] as UTFKctKinectBridgeAdapter.BodyTrack).joints[UTFKctGenericJoint.Id.HAND_RIGHT] as UTFKctJointData
	_expect(is_equal_approx(back.position.x, 1.2), "a returning id starts clean, no blend with old data")
	# Gaps longer than the interpolation window do not interpolate.
	_frame(r, 3300, [[5, 0.6, 0.1], [3, -0.6, 1.2]])
	var gap := UTFKctPlayerInputState.new()
	var t5b := r.mb_tracks[5] as UTFKctKinectBridgeAdapter.BodyTrack
	t5b.fill_state(gap, t5b.body_ms)
	_expect(is_equal_approx(gap.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.x, 0.1), "a long gap snaps to the newest sample")


func _test_empty_frame_clears() -> void:
	_begin("n = 0 means nobody is there")
	var r := _fresh()
	_frame(r, 4000, [[3, -0.6, 0.2], [5, 0.6, 0.8]])
	r.ingest(_empty(4033))
	_expect(r.mb_tracks.is_empty() and r.mb_order.is_empty(), "every body and its history is cleared")
	_expect(r.has_fresh_multi() and r.collect_states(&"kinect_v2").is_empty(), "a fresh empty frame yields no states")
	r.ingest(_mbody(4066, 3, 0, 2, _joints(-0.6, 0.2)))
	r.ingest(_empty(4100))
	_expect(r.mb_dropped == 1 and r.mb_last_ts == 4100, "an empty marker also ends an incomplete frame")


func _test_malformed_mbody_is_ignored() -> void:
	_begin("hostile or broken mbody packets cost a counter, nothing else")
	var r := _fresh()
	_frame(r, 5000, [[3, -0.6, 0.2]])
	var bad: Array = [
		{"t": "mbody", "ts": 5033, "bid": 3, "i": 0, "n": 99, "j": {}},
		{"t": "mbody", "ts": 5033, "bid": 3, "i": 4, "n": 2, "j": {}},
		{"t": "mbody", "bid": 3, "i": 0, "n": 1, "j": {}},
		{"t": "mbody", "ts": "soon", "bid": 3, "i": 0, "n": 1},
		{"t": "mbody", "ts": 5066, "bid": 3, "i": 0, "n": 1, "j": "nope"},
		{"t": "mbody", "ts": 5100, "bid": 3, "i": 0, "n": 1, "j": {"head": [0, "x", 1, 2], "hand_right": [1, 2]}},
	]
	for msg: Dictionary in bad:
		r.ingest(JSON.stringify(msg).to_utf8_buffer())
	_expect(r.malformed_seen >= 4, "bad n, i and ts are counted as malformed")
	_expect(r.mb_last_ts == 5100 and r.collect_states(&"kinect_v2").is_empty(), "bodies with unusable joints read as untracked")
	var no_source := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	no_source.ingest(_mbody(10, 1, 0, 1, _joints(0.0, 0.0)))
	_expect(no_source.mb_frames == 0, "mbody before any hello is ignored")


func _test_single_body_path_is_untouched() -> void:
	_begin("the single-body path ignores mbody traffic")
	var plain := _fresh()
	var mixed := _fresh()
	for f in 6:
		# 150 ms apart so nothing interpolates against the wall clock.
		var ts := 6000 + f * 150
		var joints := _joints(0.0, 0.1 * f, I if f == 3 else T)
		plain.ingest(_body(ts, 1, joints))
		mixed.ingest(_body(ts, 1, joints))
		mixed.ingest(_mbody(ts, 1, 0, 2, joints))
		mixed.ingest(_mbody(ts, 2, 1, 2, _joints(0.8, 0.9)))
	var now := plain.body_ms + 10
	mixed.body_ms = plain.body_ms
	var a := UTFKctPlayerInputState.new()
	var b := UTFKctPlayerInputState.new()
	plain.fill_state(a, now)
	mixed.fill_state(b, now)
	_expect(plain.last_ts == mixed.last_ts and plain.body_id == mixed.body_id and plain.tracked == mixed.tracked, "same ts, body id and tracking")
	_expect(_state_text(a) == _state_text(b), "same rendered joints")
	_expect(mixed.mb_frames == 6, "while the multi stream was assembled alongside")
	mixed.ingest(_mbody(9000, 1, 0, 1, _joints(0.0, 0.5)))
	_expect(mixed.last_ts == plain.last_ts, "a newer mbody does not move the single-body clock")


func _test_max_bodies_from_hello() -> void:
	_begin("hello announces how many bodies the device tracks")
	var r := UTFKctKinectBridgeAdapter.SharedReceiver.new()
	r.ingest(_hello("kinect_v2", 6))
	_expect(r.max_bodies() == 6, "v2 announces 6")
	r.ingest(_hello("kinect_v1", 2))
	_expect(r.max_bodies() == 2, "v1 announces 2")
	r.ingest(_hello("sim", 3))
	_expect(r.max_bodies() == 3, "sim --players 3 announces 3")
	r.ingest(_hello("kinect_v2"))
	_expect(r.max_bodies() == 1, "an older bridge without the field means one")
	r.ingest(_hello("kinect_v2", 500))
	_expect(r.max_bodies() == UTFKctKinectBridgeAdapter.MULTI_MAX_BODIES, "a silly count is clamped")


func _test_adapter_api() -> void:
	_begin("adapters expose every body and the device body count")
	UTFKctKinectBridgeAdapter.notify_bridge_stopped()
	var v2 := UTFKctKinectV2Adapter.new()
	v2.initialize()
	_expect(v2.get_all_player_states().is_empty() and v2.get_max_bodies() == 1, "nothing before the bridge speaks")
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v2", 6))
	var r := UTFKctKinectBridgeAdapter._receiver()
	_frame(r, 100, [[1, -0.6, -0.4], [2, 0.6, 0.8]])
	var all := v2.get_all_player_states()
	_expect(_ids(all) == [1, 2] and all[0].source_id == &"kinect_v2", "v2 adapter returns both bodies")
	_expect(v2.get_max_bodies() == 6, "and the announced count")
	_expect(String(v2.get_diagnostics().get("multi_body", "")).begins_with("2 bodies"), "diagnostics report the multi stream")
	var v1 := UTFKctKinectV1Adapter.new()
	v1.initialize()
	_expect(v1.get_all_player_states().is_empty(), "the other generation sees nothing")
	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	_expect(v2.get_all_player_states().is_empty() and r.mb_tracks.is_empty(), "bye clears the multi stream")
	v1.shutdown()
	v2.shutdown()
	var mouse := UTFKctMouseKeyboardAdapter.new()
	mouse.initialize()
	var desk := mouse.get_all_player_states()
	_expect(desk.size() == 1 and desk[0].body_id == 1 and desk[0].player_tracked, "the mouse adapter returns its one body")
	_expect(mouse.get_max_bodies() == 1, "and tracks one")


func _test_roster_end_to_end() -> void:
	_begin("roster fed from mbody: crossing keeps seats, a new id rebinds")
	UTFKctKinectBridgeAdapter.notify_bridge_stopped()
	var v2 := UTFKctKinectV2Adapter.new()
	v2.initialize()
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v2", 6))
	var r := UTFKctKinectBridgeAdapter._receiver()
	var roster := UTFKctPlayerRoster.new(v2.get_max_bodies())
	roster.require_join_gesture = false
	var changed: Array = []
	roster.slot_changed.connect(func(slot: UTFKctPlayerSlot, old: int) -> void: changed.append([slot.index, old, slot.body_id]))
	# Frames 150 ms apart: every packet here arrives in the same wall-clock
	# millisecond, so 33 ms frames would render at interpolation alpha 0.
	var ts := 1000
	# Two players walk past each other: 1 from the left, 2 from the right.
	for f in 21:
		var x := -0.8 + 0.08 * f
		_frame(r, ts, [[1, x, x + 0.2], [2, -x, -x + 0.2]])
		roster.update(v2.get_all_player_states(), ts)
		ts += 150
	var s0 := roster.get_slot(0)
	var s1 := roster.get_slot(1)
	_expect(s0.body_id == 1 and s1.body_id == 2, "ids kept their seats through the cross")
	_expect(s0.root_position.x > 0.7 and s1.root_position.x < -0.7, "and the seats followed the players across")
	# Player 2 is fully occluded, then comes back with a new id.
	for f in 5:
		_frame(r, ts, [[1, 0.8, 1.0]])
		roster.update(v2.get_all_player_states(), ts)
		ts += 150
	_expect(s1.is_lost(), "the hidden player's seat is held")
	for f in 3:
		_frame(r, ts, [[1, 0.8, 1.0], [9, -0.78, -0.6]])
		roster.update(v2.get_all_player_states(), ts)
		ts += 150
	_expect(s1.is_active() and s1.body_id == 9, "the new id takes the held seat")
	_expect(changed.size() == 1 and changed[0] == [1, 2, 9], "one slot_changed 2 -> 9")
	# Everyone leaves.
	r.ingest(_empty(ts))
	roster.update(v2.get_all_player_states(), ts)
	_expect(roster.active_count() == 0 and s0.is_lost() and s1.is_lost(), "an empty frame marks both lost")
	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	v2.shutdown()


## The guarantee this slice rests on: turning multiplayer on changes nothing
## about the single-player state, cursors or primary hand.
func _test_input_manager_single_player_is_identical() -> void:
	_begin("UTFKctInputManager single-player output is identical with multiplayer on and off")
	var im := root.get_node(^"UTFKctInputManager")
	var was_enabled: bool = im.is_multiplayer_enabled()
	var roster: UTFKctPlayerRoster = im.get_roster()
	var gesture := roster.require_join_gesture
	roster.require_join_gesture = false
	var off := _drive_session(im, false)
	var on := _drive_session(im, true)
	_expect(off.size() == 24 and off[5].begins_with("kinect_v2"), "the session ran on the v2 adapter")
	var same := off == on
	if not same:
		for i in off.size():
			if off[i] != on[i]:
				print("      first difference at frame %d:\n        off %s\n        on  %s" % [i, off[i], on[i]])
				break
	_expect(same, "every frame matches: state, joints, both cursors, primary hand")
	_expect(int(_roster_seen.get("max", 0)) == 6, "the roster was sized from hello")
	_expect(_roster_seen.get("ids", []) == [1, 2], "and seated both bodies (%s)" % str(_roster_seen.get("ids", [])))
	_expect(bool(_roster_seen.get("reset_on_source_change", false)), "a source change frees the seats")
	var mouse_roster := _drive_mouse(im)
	_expect(mouse_roster == [1], "on the desk the mouse body joins the roster (%s)" % str(mouse_roster))
	im.set_multiplayer_enabled(false)
	_expect(roster.occupied_count() == 0, "turning multiplayer off frees every seat")
	roster.require_join_gesture = gesture
	im.set_multiplayer_enabled(was_enabled)


func _drive_session(im: Node, mp_on: bool) -> Array:
	UTFKctKinectBridgeAdapter.notify_bridge_stopped()
	im.call("_process", 0.033)
	im.set_multiplayer_enabled(mp_on)
	UTFKctKinectBridgeAdapter.debug_ingest(_hello("kinect_v2", 6))
	var r := UTFKctKinectBridgeAdapter._receiver()
	var log: Array = []
	for f in 24:
		# 150 ms apart so no sample interpolates against the wall clock.
		var ts := 10000 + f * 150
		var hand := -0.1 + 0.02 * f
		var locked := _joints(0.0, hand, I if f % 5 == 4 else T)
		UTFKctKinectBridgeAdapter.debug_ingest(_body(ts, 1, locked))
		r.ingest(_mbody(ts, 1, 0, 2, locked))
		r.ingest(_mbody(ts, 2, 1, 2, _joints(0.9, 1.1 - 0.03 * f)))
		im.call("_process", 0.033)
		var s: UTFKctPlayerInputState = im.get_player_state()
		log.append("%s %s %s L%s R%s %s%s" % [
			String(im.get_active_source()), str(im.is_player_tracked()), _state_text(s),
			str(im.get_hand_cursor(&"left")), str(im.get_hand_cursor(&"right")),
			str(im.is_hand_pointing(&"left")), str(im.is_hand_pointing(&"right"))])
	var roster: UTFKctPlayerRoster = im.get_roster()
	if mp_on:
		var ids: Array = []
		for slot in roster.get_active_slots():
			ids.append(slot.body_id)
		_roster_seen = {"max": roster.get_max_players(), "ids": ids}
	UTFKctKinectBridgeAdapter.debug_ingest("{\"t\":\"bye\",\"dev\":\"kinect_v2\"}".to_utf8_buffer())
	im.call("_process", 0.033)
	if mp_on:
		_roster_seen["reset_on_source_change"] = roster.get_slot_for_body(2) == null
	return log


## Multiplayer on the mouse: the one synthetic body joins, capped at one seat.
func _drive_mouse(im: Node) -> Array:
	im.set_multiplayer_enabled(true)
	for f in 3:
		im.call("_process", 0.033)
	var ids: Array = []
	var roster: UTFKctPlayerRoster = im.get_roster()
	for slot in roster.get_active_slots():
		ids.append(slot.body_id)
	if roster.get_max_players() != 1:
		ids.append("max %d" % roster.get_max_players())
	return ids


func _state_text(s: UTFKctPlayerInputState) -> String:
	var ids := s.joints.keys()
	ids.sort()
	var parts: PackedStringArray = ["b%d t%s" % [s.body_id, str(s.player_tracked)]]
	for id: Variant in ids:
		var j := s.get_joint(int(id))
		parts.append("%d:%d(%.6f,%.6f,%.6f)" % [int(id), j.tracking, j.position.x, j.position.y, j.position.z])
	return " ".join(parts)


# --- harness -----------------------------------------------------------------


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
