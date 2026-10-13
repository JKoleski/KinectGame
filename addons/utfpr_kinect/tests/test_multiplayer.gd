## Headless checks for the standalone multiplayer roster.
##
##     godot --headless --path . -s res://addons/utfpr_kinect/tests/test_multiplayer.gd
##
## Exits 0 when everything passes, 1 otherwise. Feeds synthetic bodies with an
## explicit clock, so nothing here touches the bridge or the autoloads.
extends SceneTree

const FRAME_MS: int = 33

var _passed: int = 0
var _failed: int = 0
var _log: Array = []


func _initialize() -> void:
	print("")
	print("=== Multiplayer roster tests ===")
	print("")
	_test_join_needs_held_raised_hand()
	_test_join_without_gesture()
	_test_inferred_hand_and_bad_bodies_do_not_join()
	_test_crossing_keeps_slots()
	_test_crossing_with_dropout_and_new_id()
	_test_new_id_does_not_steal_active_slot()
	_test_two_lost_players_reacquire_nearest()
	_test_grace_period_then_leave_and_rejoin()
	_test_far_new_id_is_not_reacquired()
	_test_max_players()
	_test_shrink_and_hard_cap()
	_test_profile_fallback_and_normalize()
	_test_per_slot_filters()
	_test_reset()
	_test_stand_still_join()
	_test_stand_still_movement_and_play_area()
	_test_join_modes()
	_test_join_gate()
	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- fixtures ----------------------------------------------------------------

func _body(id: int, x: float, z: float = 2.2, raised: bool = false,
		hand_tracking: int = UTFKctGenericJoint.Tracking.TRACKED) -> UTFKctPlayerInputState:
	var s := UTFKctPlayerInputState.new()
	s.player_tracked = true
	s.body_id = id
	var T := UTFKctGenericJoint.Tracking.TRACKED
	s.set_joint(UTFKctGenericJoint.Id.HEAD, UTFKctJointData.create(Vector3(x, 0.60, z), T))
	s.set_joint(UTFKctGenericJoint.Id.TORSO, UTFKctJointData.create(Vector3(x, 0.20, z), T))
	s.set_joint(UTFKctGenericJoint.Id.HIP_CENTER, UTFKctJointData.create(Vector3(x, 0.0, z), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(Vector3(x - 0.18, 0.45, z), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(Vector3(x + 0.18, 0.45, z), T))
	s.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(Vector3(x - 0.25, 0.10, z - 0.2), T))
	var hand_y := 0.80 if raised else 0.10
	s.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(Vector3(x + 0.25, hand_y, z - 0.2), hand_tracking))
	return s


func _watch(roster: UTFKctPlayerRoster) -> void:
	_log.clear()
	roster.player_joined.connect(func(s: UTFKctPlayerSlot) -> void: _log.append(["joined", s.index, s.body_id]))
	roster.player_left.connect(func(s: UTFKctPlayerSlot) -> void: _log.append(["left", s.index]))
	roster.slot_changed.connect(func(s: UTFKctPlayerSlot, old: int) -> void: _log.append(["changed", s.index, old, s.body_id]))
	roster.player_lost.connect(func(s: UTFKctPlayerSlot) -> void: _log.append(["lost", s.index]))
	roster.player_restored.connect(func(s: UTFKctPlayerSlot) -> void: _log.append(["restored", s.index]))


func _count(kind: String) -> int:
	var n := 0
	for e: Array in _log:
		if e[0] == kind:
			n += 1
	return n


## Holds [param s]'s right hand out in front of the torso, above the hip: the
## offered hand stand_still asks for. Returns [param s] for chaining.
func _offer(s: UTFKctPlayerInputState, tracking: int = UTFKctGenericJoint.Tracking.TRACKED) -> UTFKctPlayerInputState:
	var hip := s.get_joint(UTFKctGenericJoint.Id.HIP_CENTER).position
	var torso := s.get_joint(UTFKctGenericJoint.Id.TORSO).position
	s.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(Vector3(hip.x + 0.15, hip.y + 0.30, torso.z - 0.30), tracking))
	return s


## Joins bodies instantly by turning the gesture off for one frame.
func _seat(roster: UTFKctPlayerRoster, bodies: Array, now: int) -> void:
	var gesture := roster.require_join_gesture
	roster.require_join_gesture = false
	roster.update(bodies, now)
	roster.require_join_gesture = gesture


# --- tests -------------------------------------------------------------------

func _test_join_needs_held_raised_hand() -> void:
	_begin("join needs a raised hand held for join_hold_ms")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	var t := 0
	for i in 20:
		r.update([_body(5, 0.0)], t)
		t += FRAME_MS
	_expect(r.occupied_count() == 0, "a body with hands down never joins")
	r.update([_body(5, 0.0, 2.2, true)], t)
	_expect(r.occupied_count() == 0, "raising a hand does not join on the first frame")
	var start := t
	var saw_progress := false
	while t - start < r.join_hold_ms - FRAME_MS:
		t += FRAME_MS
		r.update([_body(5, 0.0, 2.2, true)], t)
		var p: float = r.get_join_progress().get(5, 0.0)
		if p > 0.3 and p < 1.0:
			saw_progress = true
	_expect(saw_progress, "join progress is reported while the hand is held")
	_expect(r.occupied_count() == 0, "still not joined just before the hold completes")
	t = start + r.join_hold_ms
	r.update([_body(5, 0.0, 2.2, true)], t)
	var slot := r.get_slot(0)
	_expect(slot.is_active() and slot.body_id == 5, "joins slot 0 once the hold completes")
	_expect(_count("joined") == 1, "player_joined fired exactly once")
	_expect(slot.label == "P1" and slot.color == UTFKctPlayerSlot.COLORS[0], "slot 0 is labelled P1 with the first colour")
	_expect(slot.joined_ms == t, "joined_ms records the join time")
	_expect(not r.get_join_progress().has(5), "a joined body no longer shows progress")

	# Lowering the hand mid-hold restarts the timer.
	var r2 := UTFKctPlayerRoster.new(2)
	r2.update([_body(6, 0.0, 2.2, true)], 0)
	r2.update([_body(6, 0.0, 2.2, true)], 400)
	r2.update([_body(6, 0.0, 2.2, false)], 433)
	r2.update([_body(6, 0.0, 2.2, true)], 466)
	r2.update([_body(6, 0.0, 2.2, true)], 800)
	_expect(r2.occupied_count() == 0, "lowering the hand resets the hold")
	r2.update([_body(6, 0.0, 2.2, true)], 1066)
	_expect(r2.occupied_count() == 1, "a fresh full hold joins")


func _test_join_without_gesture() -> void:
	_begin("join without a gesture seats by body id order")
	var r := UTFKctPlayerRoster.new(4)
	r.require_join_gesture = false
	_watch(r)
	r.update([_body(9, 0.8), _body(3, -0.8)], 0)
	_expect(r.get_slot(0).body_id == 3 and r.get_slot(1).body_id == 9, "lower body id takes the lower slot")
	_expect(_count("joined") == 2, "two player_joined signals")
	_expect(r.get_slot_for_body(9) == r.get_slot(1), "get_slot_for_body finds the slot")


func _test_inferred_hand_and_bad_bodies_do_not_join() -> void:
	_begin("inferred hands, untracked, id 0 and duplicate ids are ignored")
	var r := UTFKctPlayerRoster.new(4)
	var t := 0
	for i in 30:
		r.update([_body(4, 0.0, 2.2, true, UTFKctGenericJoint.Tracking.INFERRED)], t)
		t += FRAME_MS
	_expect(r.occupied_count() == 0, "an inferred raised hand never joins")
	r.require_join_gesture = false
	var untracked := _body(7, 1.0)
	untracked.player_tracked = false
	var no_id := _body(0, -1.0)
	var headless := UTFKctPlayerInputState.new()
	headless.player_tracked = true
	headless.body_id = 11
	r.update([untracked, no_id, headless, _body(8, 0.0), _body(8, 0.5)], t)
	_expect(r.occupied_count() == 1, "only one valid body is seated")
	_expect(r.get_slot(0).body_id == 8 and is_equal_approx(r.get_slot(0).root_position.x, 0.0),
		"the first copy of a duplicated id wins")


func _test_crossing_keeps_slots() -> void:
	_begin("bodies crossing keep their slots")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, -0.6), _body(2, 0.6)], 0)
	var stable := true
	for i in 41:
		var f := float(i) / 40.0
		var t := (i + 1) * FRAME_MS
		# Both walk through the same spot at the same depth.
		r.update([_body(1, lerpf(-0.6, 0.6, f)), _body(2, lerpf(0.6, -0.6, f))], t)
		if r.get_slot(0).body_id != 1 or r.get_slot(1).body_id != 2:
			stable = false
	_expect(stable, "slot 0 follows id 1 and slot 1 follows id 2 on every frame")
	_expect(r.get_slot(0).root_position.x > 0.5, "slot 0 ends on the far side")
	_expect(_count("changed") == 0 and _count("left") == 0, "no rebind or leave during the cross")


func _test_crossing_with_dropout_and_new_id() -> void:
	_begin("occluded mid-cross, back under a new id near where it vanished")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, -0.6), _body(2, 0.6, 2.8)], 0)
	_log.clear()
	var t := FRAME_MS
	r.update([_body(1, -0.2), _body(2, 0.2, 2.8)], t)
	# Player 1 walks behind player 2 and the sensor drops them.
	for i in 5:
		t += FRAME_MS
		r.update([_body(2, 0.1 - 0.05 * i, 2.8)], t)
	_expect(r.get_slot(0).is_lost(), "slot 0 is held as lost")
	t += FRAME_MS
	r.update([_body(7, -0.05), _body(2, -0.2, 2.8)], t)
	var s0 := r.get_slot(0)
	_expect(s0.is_active() and s0.body_id == 7, "slot 0 re-acquires the new id 7")
	_expect(r.get_slot(1).body_id == 2, "slot 1 keeps id 2")
	_expect(_log.has(["changed", 0, 1, 7]), "slot_changed reports 1 -> 7")
	_expect(_count("lost") == 1 and _count("restored") == 1, "one lost and one restored")
	_expect(_count("left") == 0 and _count("joined") == 0, "nobody left or joined")
	_expect(s0.rebind_count == 1, "rebind_count counts the id change")


func _test_new_id_does_not_steal_active_slot() -> void:
	_begin("a stranger next to an active player does not take their slot")
	var r := UTFKctPlayerRoster.new(3)
	_watch(r)
	_seat(r, [_body(1, 0.0)], 0)
	r.update([_body(1, 0.0), _body(5, 0.1)], FRAME_MS)
	_expect(r.get_slot(0).body_id == 1, "slot 0 still follows id 1")
	_expect(r.occupied_count() == 1, "the stranger has not joined without a gesture")
	_expect(_count("changed") == 0, "no rebind")


func _test_two_lost_players_reacquire_nearest() -> void:
	_begin("two players lost together are matched by nearest position")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, -0.5), _body(2, 0.5)], 0)
	r.update([], 100)
	r.update([], 200)
	# New ids arrive, listed in the order that would swap them if matched by id.
	r.update([_body(3, 0.45), _body(4, -0.45)], 300)
	_expect(r.get_slot(0).body_id == 4, "slot 0 (was at -0.5) takes the body at -0.45")
	_expect(r.get_slot(1).body_id == 3, "slot 1 (was at +0.5) takes the body at +0.45")
	_expect(_count("changed") == 2 and _count("left") == 0, "two rebinds, no leaves")


func _test_grace_period_then_leave_and_rejoin() -> void:
	_begin("dropout grace, leave after grace, rejoin")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, 0.0)], 0)
	r.update([], 100)
	r.update([], 100 + r.leave_grace_ms - 1)
	_expect(r.get_slot(0).is_lost() and _count("left") == 0, "held through almost the whole grace period")
	r.update([_body(1, 0.0)], 100 + r.leave_grace_ms)
	_expect(r.get_slot(0).is_active() and _count("restored") == 1, "same id inside grace restores the slot")
	var joined_at := r.get_slot(0).joined_ms
	_expect(joined_at == 0, "a restore keeps the original join time")

	var gone := 5000
	r.update([], gone)
	r.update([], gone + r.leave_grace_ms)
	_expect(not r.get_slot(0).is_occupied(), "slot freed once grace runs out")
	_expect(_count("left") == 1, "player_left fired once")
	_expect(r.get_slot(0).left_ms == gone + r.leave_grace_ms, "left_ms is recorded")
	r.update([], gone + r.leave_grace_ms + 500)
	_expect(_count("left") == 1, "no repeat player_left")

	# Coming back after leaving needs the join gesture again.
	var t := gone + 3000
	r.update([_body(1, 0.0)], t)
	_expect(r.occupied_count() == 0, "a returning player with hands down is not seated")
	r.update([_body(1, 0.0, 2.2, true)], t + 33)
	r.update([_body(1, 0.0, 2.2, true)], t + 33 + r.join_hold_ms)
	_expect(r.get_slot(0).is_active() and r.get_slot(0).joined_ms == t + 33 + r.join_hold_ms,
		"rejoins slot 0 with a new join time")


func _test_far_new_id_is_not_reacquired() -> void:
	_begin("a new id far from a lost slot is a newcomer, not the lost player")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, -0.8)], 0)
	r.update([_body(9, 0.8)], 100)
	_expect(r.get_slot(0).is_lost() and r.get_slot(0).body_id == 1, "slot 0 stays lost on id 1")
	_expect(r.get_slot_for_body(9) == null, "id 9 is not seated")
	r.update([_body(9, 0.8)], 100 + r.leave_grace_ms)
	_expect(not r.get_slot(0).is_occupied() and _count("left") == 1, "slot 0 leaves after grace")


func _test_max_players() -> void:
	_begin("max players caps seats, a waiting player takes the freed seat")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	var raised := func(ids: Array) -> Array:
		var out := []
		for id: int in ids:
			out.append(_body(id, float(id) - 2.0, 2.2, true))
		return out
	r.update(raised.call([1, 2, 3]), 0)
	r.update(raised.call([1, 2, 3]), r.join_hold_ms)
	_expect(r.occupied_count() == 2 and r.is_full(), "only two of three are seated")
	_expect(r.get_slot_for_body(3) == null, "id 3 waits")
	_expect(is_equal_approx(float(r.get_join_progress().get(3, 0.0)), 1.0), "the waiting player shows a full ring")
	# Player 1 leaves. Player 3 keeps the hand up and takes slot 0.
	var t := r.join_hold_ms + 100
	r.update(raised.call([2, 3]), t)
	r.update(raised.call([2, 3]), t + r.leave_grace_ms)
	_expect(r.get_slot(0).body_id == 3, "id 3 takes the freed slot 0")
	_expect(r.get_slot(1).body_id == 2, "id 2 kept slot 1")
	_expect(_count("joined") == 3 and _count("left") == 1, "3 joins, 1 leave in total")


func _test_shrink_and_hard_cap() -> void:
	_begin("resizing the roster")
	_expect(UTFKctPlayerRoster.new(10).get_max_players() == UTFKctPlayerRoster.HARD_MAX_PLAYERS, "capped at the Kinect v2 body count")
	_expect(UTFKctPlayerRoster.new(0).get_max_players() == 1, "at least one seat")
	var r := UTFKctPlayerRoster.new(3)
	_watch(r)
	_seat(r, [_body(1, -0.8), _body(2, 0.0), _body(3, 0.8)], 0)
	r.set_max_players(1, 50)
	_expect(r.get_max_players() == 1 and r.get_slot(0).body_id == 1, "shrinking keeps slot 0")
	_expect(_count("left") == 2, "evicted players get player_left")
	r.set_max_players(2)
	_expect(r.get_max_players() == 2 and not r.get_slot(1).is_occupied(), "growing adds an empty slot")


func _test_profile_fallback_and_normalize() -> void:
	_begin("per-slot profile with shared fallback")
	var r := UTFKctPlayerRoster.new(2)
	var shared := UTFKctAccessibilityProfile.new()
	_seat(r, [_body(1, 0.0), _body(2, 1.0)], 0)
	var s0 := r.get_slot(0)
	var s1 := r.get_slot(1)
	_expect(s0.resolve_profile(shared) == shared, "no own profile falls back to shared")
	var own := UTFKctAccessibilityProfile.new()
	own.left_limit = -0.10
	own.right_limit = 0.10
	s1.profile = own
	_expect(s1.resolve_profile(shared) == own, "own profile wins")
	# Right hand is +0.25 m right of the shoulder centre, 0.35 m below it.
	var a := s0.normalize_joint(UTFKctGenericJoint.Id.HAND_RIGHT, shared)
	var b := s1.normalize_joint(UTFKctGenericJoint.Id.HAND_RIGHT, shared)
	_expect(absf(a.x - inverse_lerp(-0.35, 0.35, 0.25)) < 0.001, "slot 0 uses the shared reach (got %.3f)" % a.x)
	_expect(is_equal_approx(b.x, 1.0), "slot 1 uses its own shorter reach and clamps")
	_expect(s0.normalize_joint(UTFKctGenericJoint.Id.ELBOW_LEFT, shared) == Vector2(-1, -1), "a missing joint gives (-1, -1)")
	r.update([_body(2, 1.0)], 100)
	_expect(r.get_slot(0).normalize_joint(UTFKctGenericJoint.Id.HAND_RIGHT, shared) == Vector2(-1, -1), "a lost slot gives (-1, -1)")
	_expect(r.get_slot(5) == null, "an out-of-range slot does not exist")


func _test_per_slot_filters() -> void:
	_begin("filters are per slot and reset on rebind")
	var r := UTFKctPlayerRoster.new(2)
	_seat(r, [_body(1, -0.5), _body(2, 0.5)], 0)
	var s0 := r.get_slot(0)
	var s1 := r.get_slot(1)
	var id := UTFKctGenericJoint.Id.HAND_RIGHT
	s0.filter_point(id, Vector2(0.2, 0.5), 1.0 / 30.0, 0.5)
	s1.filter_point(id, Vector2(0.8, 0.5), 1.0 / 30.0, 0.5)
	var p0 := s0.filter_point(id, Vector2(0.21, 0.5), 1.0 / 30.0, 0.5)
	_expect(p0.x < 0.3, "slot 0 is not pulled toward slot 1's hand (got %.3f)" % p0.x)
	# Slot 0 loses its body and comes back under a new id.
	r.update([_body(2, 0.5)], 100)
	r.update([_body(8, -0.5), _body(2, 0.5)], 200)
	var fresh := s0.filter_point(id, Vector2(0.24, 0.5), 1.0 / 30.0, 0.9)
	_expect(fresh.is_equal_approx(Vector2(0.24, 0.5)), "a rebind starts the filter fresh")
	var kept := s1.filter_point(id, Vector2(0.81, 0.5), 1.0 / 30.0, 0.9)
	_expect(not kept.is_equal_approx(Vector2(0.81, 0.5)), "the other slot's filter kept its history")


func _test_reset() -> void:
	_begin("reset frees every slot")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_seat(r, [_body(1, -0.5), _body(2, 0.5)], 0)
	r.reset(10)
	_expect(r.occupied_count() == 0 and _count("left") == 2, "both left")


## A seated player: hips low, hands resting in the lap, never above the head.
func _seated(id: int, x: float, z: float = 2.0, jitter: Vector3 = Vector3.ZERO) -> UTFKctPlayerInputState:
	var s := UTFKctPlayerInputState.new()
	s.player_tracked = true
	s.body_id = id
	var T := UTFKctGenericJoint.Tracking.TRACKED
	var o := Vector3(x, 0.0, z) + jitter
	s.set_joint(UTFKctGenericJoint.Id.HEAD, UTFKctJointData.create(o + Vector3(0.0, 0.15, 0.0), T))
	s.set_joint(UTFKctGenericJoint.Id.TORSO, UTFKctJointData.create(o + Vector3(0.0, -0.20, 0.0), T))
	s.set_joint(UTFKctGenericJoint.Id.HIP_CENTER, UTFKctJointData.create(o + Vector3(0.0, -0.45, 0.05), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(o + Vector3(-0.18, 0.0, 0.0), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(o + Vector3(0.18, 0.0, 0.0), T))
	s.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(o + Vector3(-0.12, -0.40, -0.25), T))
	s.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(o + Vector3(0.12, -0.40, -0.25), T))
	return s


func _test_stand_still_join() -> void:
	_begin("stand_still: a seated player joins by staying put")
	var r := UTFKctPlayerRoster.new(2)
	_expect(r.join_mode == UTFKctPlayerRoster.JOIN_RAISE_HAND, "the roster defaults to the raise-hand route")
	_expect(r.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL), "stand_still is accepted")
	_watch(r)
	var t := 0
	var saw_progress := false
	while t < r.still_hold_ms - FRAME_MS:
		# Up to 3 cm of sensor wobble each frame must not restart the timer.
		var wobble := Vector3(0.03 if (t / FRAME_MS) % 2 == 0 else -0.03, 0.0, 0.02)
		r.update([_offer(_seated(4, 0.2, 2.0, wobble))], t)
		var p: float = r.get_join_progress().get(4, -1.0)
		if p > 0.4 and p < 1.0:
			saw_progress = true
		t += FRAME_MS
	_expect(saw_progress, "join progress climbs while the player sits still")
	_expect(r.occupied_count() == 0, "not joined before still_hold_ms")
	r.update([_offer(_seated(4, 0.2))], r.still_hold_ms)
	_expect(r.get_slot(0).body_id == 4 and r.get_slot(0).is_active(), "joins slot 0 after still_hold_ms holding a hand out, no overhead reach")
	_expect(_count("joined") == 1, "player_joined fired once")
	_expect(not r.get_join_progress().has(4), "a joined body shows no progress")

	# Someone resting on a sofa in the play area: still, hands in the lap.
	var sofa := UTFKctPlayerRoster.new(2)
	sofa.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	for t2 in range(0, 6000, FRAME_MS):
		sofa.update([_seated(1, 0.0)], t2)
	_expect(sofa.occupied_count() == 0 and sofa.get_join_progress().is_empty(), "a still body with resting hands never joins")
	var guess := UTFKctPlayerRoster.new(2)
	guess.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	for t2 in range(0, 6000, FRAME_MS):
		guess.update([_offer(_seated(1, 0.0), UTFKctGenericJoint.Tracking.INFERRED)], t2)
	_expect(guess.occupied_count() == 0, "an inferred hand held out does not count")

	# Full roster: stillness earns nothing while no seat is free, and a seat
	# that frees up must be earned from zero, never handed to a waiting body.
	var full := UTFKctPlayerRoster.new(1)
	full.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	full.update([_offer(_seated(1, -0.5))], 0)
	full.update([_offer(_seated(1, -0.5))], 2000)
	_expect(full.get_slot(0).body_id == 1, "first player seated")
	for t2 in range(2100, 6000, 100):
		full.update([_offer(_seated(1, -0.5)), _offer(_seated(2, 0.5))], t2)
	_expect(full.get_slot(0).body_id == 1 and not full.get_join_progress().has(2), "a still body shows no progress while the roster is full")
	full.update([_offer(_seated(2, 0.5))], 6000)
	var freed := 6000 + full.leave_grace_ms
	full.update([_offer(_seated(2, 0.5))], freed)
	_expect(not full.get_slot(0).is_occupied(), "the seat frees after the grace period and nobody takes it that frame")
	full.update([_offer(_seated(2, 0.5))], freed + full.still_hold_ms - 100)
	_expect(not full.get_slot(0).is_occupied(), "the waiting body still has to hold still_hold_ms")
	full.update([_offer(_seated(2, 0.5))], freed + full.still_hold_ms)
	_expect(full.get_slot(0).body_id == 2, "and then takes the seat")

	# A raised hand is deliberate: it may wait for a seat with a full ring.
	var queue := UTFKctPlayerRoster.new(1)
	_seat(queue, [_body(1, -0.5)], 0)
	queue.update([_body(1, -0.5), _body(2, 0.5, 2.2, true)], 100)
	queue.update([_body(1, -0.5), _body(2, 0.5, 2.2, true)], 100 + queue.join_hold_ms)
	_expect(float(queue.get_join_progress().get(2, 0.0)) == 1.0, "a raised hand waits with a full ring while the roster is full")


func _test_stand_still_movement_and_play_area() -> void:
	_begin("stand_still: moving restarts the timer; outside the play area never joins")
	var r := UTFKctPlayerRoster.new(2)
	r.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	r.update([_offer(_body(3, 0.0))], 0)
	r.update([_offer(_body(3, 0.0))], 1500)
	# A step of 30 cm, more than still_radius_m.
	r.update([_offer(_body(3, 0.30))], 1600)
	r.update([_offer(_body(3, 0.30))], 2100)
	_expect(r.occupied_count() == 0, "a step restarts the timer")
	var p: float = r.get_join_progress().get(3, 0.0)
	_expect(p > 0.2 and p < 0.3, "progress counts from the step (%.2f)" % p)
	r.update([_offer(_body(3, 0.30))], 1600 + r.still_hold_ms)
	_expect(r.get_slot(0).body_id == 3, "joins still_hold_ms after settling again")

	var outside := UTFKctPlayerRoster.new(4)
	outside.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	for t in range(0, 6000, 100):
		outside.update([_offer(_body(5, 0.0, 4.2)), _offer(_body(6, 1.6, 2.0)), _offer(_body(7, 0.0, 0.7))], t)
	_expect(outside.occupied_count() == 0, "too far, too wide or too close never joins")
	_expect(outside.get_join_progress().is_empty(), "and shows no join ring")
	_expect(outside.is_in_play_area(Vector3(0.9, 0.0, 1.2)) and not outside.is_in_play_area(Vector3(0.0, 0.0, 3.6)), "play area bounds")


func _test_join_modes() -> void:
	_begin("join modes: raise_hand ignores stillness, either takes whichever finishes first")
	var raise := UTFKctPlayerRoster.new(2)
	for t in range(0, 4000, FRAME_MS):
		raise.update([_offer(_seated(1, 0.0))], t)
	_expect(raise.occupied_count() == 0, "raise_hand: sitting still never joins")

	var either := UTFKctPlayerRoster.new(3)
	_expect(either.set_join_mode(UTFKctPlayerRoster.JOIN_EITHER), "either is accepted")
	either.update([_body(1, -0.6, 2.2, true), _offer(_seated(2, 0.6))], 0)
	either.update([_body(1, -0.6, 2.2, true), _offer(_seated(2, 0.6))], either.join_hold_ms)
	_expect(either.get_slot_for_body(1) != null and either.get_slot_for_body(2) == null, "a raised hand joins first")
	either.update([_body(1, -0.6), _offer(_seated(2, 0.6))], either.still_hold_ms)
	_expect(either.get_slot_for_body(2) != null, "the seated player joins by staying put")

	var r := UTFKctPlayerRoster.new(2)
	r.set_join_mode(UTFKctPlayerRoster.JOIN_STAND_STILL)
	r.update([_offer(_seated(1, 0.0))], 0)
	r.update([_offer(_seated(1, 0.0))], 1500)
	_expect(not r.set_join_mode(&"wave"), "an unknown mode is refused")
	_expect(r.join_mode == UTFKctPlayerRoster.JOIN_STAND_STILL, "and leaves the mode alone")
	_expect(r.set_join_mode(UTFKctPlayerRoster.JOIN_EITHER) and r.get_join_progress().is_empty(), "switching mode clears progress")
	r.update([_offer(_seated(1, 0.0))], 1600)
	r.update([_offer(_seated(1, 0.0))], 2100)
	_expect(r.occupied_count() == 0, "and restarts the hold under the new mode")
	_expect(UTFKctPlayerRoster.next_join_mode(UTFKctPlayerRoster.JOIN_EITHER) == UTFKctPlayerRoster.JOIN_RAISE_HAND, "mode cycle wraps")
	_expect(UTFKctPlayerRoster.next_join_mode(UTFKctPlayerRoster.JOIN_RAISE_HAND) == UTFKctPlayerRoster.JOIN_STAND_STILL, "raise_hand -> stand_still")



func _test_join_gate() -> void:
	_begin("the join gate blocks new players, not returning ones")
	var r := UTFKctPlayerRoster.new(2)
	_watch(r)
	_expect(r.accepting_joins, "a bare roster accepts joins")
	_seat(r, [_body(1, -0.5)], 0)
	r.set_accepting_joins(false)
	var t := 100
	for i in 30:
		r.update([_body(1, -0.5), _body(2, 0.5, 2.2, true)], t)
		t += FRAME_MS
	_expect(r.get_slot_for_body(2) == null, "a held raised hand does not join with the gate closed")
	_expect(r.get_join_progress().is_empty(), "and shows no join progress")
	r.update([_body(2, 0.5, 2.2, true)], t)
	_expect(r.get_slot(0).is_lost(), "the seated player drops out")
	r.update([_body(1, -0.5), _body(2, 0.5, 2.2, true)], t + 200)
	_expect(r.get_slot(0).is_active() and r.get_slot(0).body_id == 1, "a lost seat still restores with the gate closed")

	var r2 := UTFKctPlayerRoster.new(2)
	r2.update([_body(3, 0.0, 2.2, true)], 0)
	r2.update([_body(3, 0.0, 2.2, true)], 400)
	_expect(r2.get_join_progress().get(3, 0.0) > 0.0, "a hold is under way with the gate open")
	r2.set_accepting_joins(false)
	_expect(r2.get_join_progress().is_empty(), "closing the gate clears join progress")
	r2.set_accepting_joins(true)
	r2.update([_body(3, 0.0, 2.2, true)], 433)
	r2.update([_body(3, 0.0, 2.2, true)], 433 + r2.join_hold_ms - 100)
	_expect(r2.occupied_count() == 0, "reopening restarts the hold from zero")

	var r3 := UTFKctPlayerRoster.new(2)
	r3.require_join_gesture = false
	r3.set_accepting_joins(false)
	r3.update([_body(4, 0.0)], 0)
	_expect(r3.occupied_count() == 1, "with no join gesture the gate does not apply")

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
