## Headless checks for per-player cursors: pointer ids, the lead feed, the join
## gate, follow mode, shared menu tiles and the lobby session bookkeeping.
##
##     godot --headless --path . -s res://addons/utfpr_kinect/tests/test_player_cursors.gd
##
## Exits 0 when everything passes, 1 otherwise. Drives UTFKctInputManager through its
## test hooks (set_test_bodies, set_test_clock, step_roster_for_test) with
## synthetic bodies, so no sensor or bridge is needed.
##
## Nothing that names an autoload is referenced at
## compile time; everything is loaded in the first process frame.
##
## user://bridge.cfg is never written: the supervisor's config path points at a
## scratch file for the run. bridge.cfg and profile.cfg are still backed up and
## put back byte-identical in case anything slips through.
extends SceneTree

const BRIDGE_PATH := "user://bridge.cfg"
const PROFILE_PATH := "user://profile.cfg"
const SETTINGS_PATH := "user://settings.cfg"
const SCRATCH_CONFIG := "user://bridge.cursortest.cfg"
const FRAME_S: float = 1.0 / 30.0
const FRAME_MS: int = 33

var _im: Node
var _access: Node
var _dwell_tile: GDScript

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false
var _clock: int = 100000

var _saved_bridge: Variant = null
var _saved_profile: Variant = null
var _saved_settings: Variant = null
var _saved: Dictionary = {}


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_im = root.get_node(^"UTFKctInputManager")
	_access = root.get_node(^"UTFKctAccessibilityManager")
	_dwell_tile = load("res://addons/utfpr_kinect/ui/dwell_tile.gd") as GDScript

	print("")
	print("=== Player cursor tests ===")
	print("")

	_backup_files()
	_hold_state()

	_test_pointer_ids_in_single_player()
	_test_multiplayer_off_leaves_roster_untouched()
	_test_gate_spectators_and_lead_feed()
	_test_seat_pointer_is_filtered_once()
	_test_follow_mode_does_not_switch_on_a_flicker()
	_test_both_hands_mode()
	_test_two_players_share_one_tile()
	_test_settings_tile_only_with_multiplayer()
	_test_lobby_session_and_saved_settings()
	_test_silhouette_must_match_the_lead()
	_test_completion_that_drops_pointers()
	_test_hidden_hands_lose_their_claims()
	_test_back_restores_the_latest_choice()

	_restore_state()
	_restore_files()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


# --- fixtures ----------------------------------------------------------------


## A standing body at [param x] metres. Each hand sits at an offset from the
## shoulder centre; null leaves that hand out.
func _body(id: int, x: float, right: Variant = Vector3(0.1, 0.0, -0.3),
		left: Variant = Vector3(-0.1, -0.45, -0.1)) -> UTFKctPlayerInputState:
	var s := UTFKctPlayerInputState.new()
	s.player_tracked = true
	s.body_id = id
	s.source_id = &"test"
	var T := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(x, 0.45, 2.2)
	s.set_joint(UTFKctGenericJoint.Id.HEAD, UTFKctJointData.create(centre + Vector3(0, 0.15, 0), T))
	s.set_joint(UTFKctGenericJoint.Id.TORSO, UTFKctJointData.create(centre + Vector3(0, -0.25, 0), T))
	s.set_joint(UTFKctGenericJoint.Id.HIP_CENTER, UTFKctJointData.create(centre + Vector3(0, -0.45, 0), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.18, 0, 0), T))
	s.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.18, 0, 0), T))
	if right != null:
		s.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + (right as Vector3), T))
	if left != null:
		s.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + (left as Vector3), T))
	return s


## Moves one hand to an offset from the body's shoulder centre.
func _place(s: UTFKctPlayerInputState, joint: int, offset: Vector3,
		tracking: int = UTFKctGenericJoint.Tracking.TRACKED) -> void:
	s.set_joint(joint, UTFKctJointData.create(s.shoulder_center() + offset, tracking))


const RAISED := Vector3(0.1, 0.30, -0.2)
const POINTING := Vector3(0.1, 0.0, -0.3)
const RESTING := Vector3(0.1, -0.45, -0.1)


func _step(bodies: Array, frames: int = 1) -> void:
	for i in frames:
		_clock += FRAME_MS
		_im.call("set_test_clock", _clock)
		_im.call("set_test_bodies", bodies)
		_im.call("step_roster_for_test", FRAME_S)


## Seats [param bodies] in order through the real gate: open it, raise the
## right hand for longer than the join hold, put the hand back, close the gate.
func _seat(bodies: Array) -> void:
	_im.call("set_accepting_joins", true)
	for body: UTFKctPlayerInputState in bodies:
		_place(body, UTFKctGenericJoint.Id.HAND_RIGHT, RAISED)
		_step(bodies, 25)
		_place(body, UTFKctGenericJoint.Id.HAND_RIGHT, POINTING)
	_im.call("set_accepting_joins", false)
	_step(bodies, 2)


func _roster() -> UTFKctPlayerRoster:
	return _im.call("get_roster") as UTFKctPlayerRoster


## Clean slate between tests: multiplayer off, no seats, follow mode.
func _reset() -> void:
	_im.call("set_multiplayer_enabled", false)
	_im.call("set_cursor_mode", &"follow")
	_im.call("set_accepting_joins", false)
	_roster().reset(_clock)
	_im.call("set_test_bodies", [])
	_im.call("step_roster_for_test", FRAME_S)


func _hold_state() -> void:
	var supervisor: Node = _im.call("get_bridge_supervisor")
	_saved = {
		"multiplayer": _im.call("is_multiplayer_enabled"),
		"cursor_mode": _im.call("get_cursor_mode"),
		"accepting": _im.call("is_accepting_joins"),
		"config_path": supervisor.get("config_path") if supervisor != null else null,
		"profile": _access.call("get_profile"),
		"gesture": _roster().require_join_gesture,
	}
	if supervisor != null:
		supervisor.set("config_path", SCRATCH_CONFIG)
	_access.call("set_profile", UTFKctAccessibilityProfile.new())
	_roster().require_join_gesture = true


func _restore_state() -> void:
	_reset()
	_im.call("set_test_bodies", null)
	_im.call("set_test_clock", -1)
	_im.call("set_cursor_mode", _saved["cursor_mode"])
	_im.call("set_multiplayer_enabled", _saved["multiplayer"])
	_im.call("set_accepting_joins", _saved["accepting"])
	_roster().require_join_gesture = _saved["gesture"]
	var supervisor: Node = _im.call("get_bridge_supervisor")
	if supervisor != null and _saved["config_path"] != null:
		supervisor.set("config_path", _saved["config_path"])
	_access.call("set_profile", _saved["profile"])
	if FileAccess.file_exists(SCRATCH_CONFIG):
		DirAccess.remove_absolute(SCRATCH_CONFIG)


# --- tests -------------------------------------------------------------------


## Risk 1: menus see exactly left and right with multiplayer off, and with it
## on while no seat is taken.
func _test_pointer_ids_in_single_player() -> void:
	_begin("pointers are [left, right] without a seated player")
	_reset()
	var pair: Array[StringName] = [&"left", &"right"]
	_expect(_im.call("get_pointer_ids") == pair, "multiplayer off: [left, right]")
	_expect(not _im.call("is_together_active"), "together is off")
	_expect(int(_im.call("get_lead_slot")) == -1, "no lead")
	_im.call("set_multiplayer_enabled", true)
	_step([_body(1, 0.0)], 3)
	_expect(_im.call("get_pointer_ids") == pair, "multiplayer on, no seat: still [left, right]")
	_expect(not _im.call("is_accepting_joins"), "the gate starts closed outside the lobby")
	_expect(_roster().occupied_count() == 0, "a body with the gate closed is not seated")
	_expect(_im.call("get_hand_ids") == pair, "get_hand_ids never changes")
	_expect(_im.call("get_pointer_slot", &"left") == -1 and _im.call("get_pointer_label", &"right") == "",
		"left and right have no seat and no label")
	_expect(_im.call("get_pointer_color", &"left") == Color.WHITE, "and stay white")
	_reset()


## Risk 2: with multiplayer off, test bodies drive the single pipeline only.
func _test_multiplayer_off_leaves_roster_untouched() -> void:
	_begin("multiplayer off: bodies never reach the roster")
	_reset()
	_im.call("set_accepting_joins", true)
	var a := _body(5, 0.0, RAISED)
	var b := _body(6, 0.9, RAISED)
	_step([a, b], 30)
	_expect(_roster().occupied_count() == 0, "nobody is seated")
	_expect(_roster().get_join_progress().is_empty(), "no join is even in progress")
	_expect(_roster().get_slot(0).last_seen_ms == -1, "the roster was never updated")
	_expect(not _im.call("is_together_active"), "together stays off")
	var state: UTFKctPlayerInputState = _im.call("get_player_state")
	_expect(state.body_id == 5, "the single pipeline reads the first body as before")
	_expect(_im.call("is_hand_tracked", &"right"), "and its right hand is tracked")
	_reset()


## Joins only through the open gate; a spectator gets no pointer; the lowest
## seat feeds the single pipeline, untracked while lost, handed to P2 on leave.
func _test_gate_spectators_and_lead_feed() -> void:
	_begin("gate, spectators and the lead seat")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	var p1 := _body(11, -0.6)
	var p2 := _body(12, 0.6)
	var watcher := _body(13, 1.6)
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, RAISED)
	_step([p1, p2, watcher], 30)
	_expect(_roster().occupied_count() == 0, "a raised hand with the gate closed does not join")
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, POINTING)
	_seat([p1, p2])
	var seated: Array[StringName] = [&"p1", &"p2"]
	_expect(_im.call("get_pointer_ids") == seated, "two seats give [p1, p2] (%s)" % [_im.call("get_pointer_ids")])
	_expect(_im.call("is_together_active"), "together is on")
	_expect(_roster().get_slot_for_body(13) == null, "the spectator has no seat")
	_place(watcher, UTFKctGenericJoint.Id.HAND_RIGHT, RAISED)
	_step([p1, p2, watcher], 40)
	_expect(_roster().get_slot_for_body(13) == null, "nor after raising a hand with the gate closed")
	_expect(_im.call("get_pointer_ids") == seated, "so a spectator never gets a pointer")
	_expect(int(_im.call("get_lead_slot")) == 0, "P1 is the lead")
	var state: UTFKctPlayerInputState = _im.call("get_player_state")
	_expect(state.body_id == 11, "the lead feeds the single pipeline")
	_expect(_im.call("get_pointer_color", &"p2") == UTFKctPlayerSlot.COLORS[1] and _im.call("get_pointer_label", &"p2") == "P2",
		"P2 has the second colour and its label")
	_expect(_im.call("is_hand_pointing", &"p1") and _im.call("is_hand_pointing", &"p2"), "both seats point")
	# P1 walks out: lost (single pipeline untracked), then gone (P2 leads).
	_step([p2, watcher], 1)
	_expect(_roster().get_slot(0).is_lost(), "P1's seat is held while lost")
	_expect(not _im.call("is_player_tracked"), "the single pipeline is untracked while the lead is lost")
	_expect(not _im.call("is_hand_tracked", &"p1"), "P1's pointer stops tracking")
	_step([p2, watcher], 60)
	_expect(not _roster().get_slot(0).is_occupied(), "P1's seat is freed after the grace period")
	var p2_only: Array[StringName] = [&"p2"]
	_expect(_im.call("get_pointer_ids") == p2_only, "only P2's pointer remains")
	_expect(int(_im.call("get_lead_slot")) == 1, "P2 becomes the lead")
	state = _im.call("get_player_state")
	_expect(state.body_id == 12 and _im.call("is_player_tracked"), "and feeds the single pipeline")
	_reset()
	var pair: Array[StringName] = [&"left", &"right"]
	_expect(_im.call("get_pointer_ids") == pair, "with every seat empty, pointers fall back to left and right")


## Risk 3: a seat pointer is the seat's own normalize-then-filter result, and
## the seat's raw joints are never moved by the single pipeline's joint filter.
func _test_seat_pointer_is_filtered_once() -> void:
	_begin("a seat pointer is filtered once, from raw joints")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	_im.call("set_accepting_joins", true)
	var p1 := _body(21, 0.0, RAISED)
	var reference: UTFKctPlayerSlot = null
	var expected := Vector2(-1, -1)
	var profile: UTFKctAccessibilityProfile = _access.call("get_profile")
	var strength: float = _access.call("get_smoothing")
	var J := UTFKctGenericJoint.Id.HAND_RIGHT
	for f in 60:
		if f == 30:
			_place(p1, J, POINTING)
			_im.call("set_accepting_joins", false)
		elif f > 30:
			# A slow sweep keeps the filter busy.
			_place(p1, J, POINTING + Vector3(0.004 * (f - 30), 0.002 * (f - 30), 0.0))
		_step([p1])
		var slot := _roster().get_slot(0)
		if slot.is_active():
			if reference == null:
				reference = UTFKctPlayerSlot.new(0)
				reference._bind_new(p1.body_id, p1, Vector3.ZERO, _clock)
			reference.state = p1
			expected = reference.filter_point(J, reference.normalize_joint(J, profile), FRAME_S, strength)
	_expect(reference != null, "P1 was seated")
	var got: Vector2 = _im.call("get_hand_cursor", &"p1")
	_expect(got.is_equal_approx(expected), "P1's cursor equals one normalize-then-filter pass (%s vs %s)" % [got, expected])
	var raw: Vector3 = p1.get_joint(J).position
	_expect(raw.is_equal_approx(p1.shoulder_center() + POINTING + Vector3(0.004 * 29, 0.002 * 29, 0.0)),
		"the seat's raw hand joint was not moved by the joint filter")
	var lead_state: UTFKctPlayerInputState = _im.call("get_player_state")
	_expect(lead_state != p1, "the single pipeline reads a copy of the lead's body")
	_reset()


## Follow mode: one flicker frame never moves the cursor; a hand that cannot
## point for 0.4 s while the other can does, and the hold is cancelled.
func _test_follow_mode_does_not_switch_on_a_flicker() -> void:
	_begin("follow mode switches hands only after the handoff time")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	var p1 := _body(31, 0.0, POINTING, Vector3(-0.1, 0.0, -0.3))
	_seat([p1])
	_expect(_im.call("get_pointer_hand", &"p1") == &"right", "the cursor starts on the right hand")
	_im.call("set_hand_owner", &"p1", &"follow_tile")
	_step([p1], 5)
	_expect(float(_im.call("get_hand_dwell_progress", &"p1")) > 0.0, "a hold is charging")
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, POINTING, UTFKctGenericJoint.Tracking.INFERRED)
	_step([p1], 1)
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, POINTING)
	_step([p1], 1)
	_expect(_im.call("get_pointer_hand", &"p1") == &"right", "one INFERRED frame does not switch")
	_expect(_im.call("get_hand_owner", &"p1") == &"follow_tile", "and keeps the claim")
	var cancelled: Array = []
	var on_cancel := func(hand: StringName, id: StringName) -> void: cancelled.append([hand, id])
	_im.connect("hand_dwell_cancelled", on_cancel)
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, RESTING)
	_step([p1], 6)
	_expect(_im.call("get_pointer_hand", &"p1") == &"right", "0.2 s down is not enough")
	_step([p1], 12)
	_im.disconnect("hand_dwell_cancelled", on_cancel)
	_expect(_im.call("get_pointer_hand", &"p1") == &"left", "after 0.4 s the cursor follows the raised left hand")
	_expect(_im.call("get_hand_owner", &"p1") == &"", "the claim is released on the switch")
	_expect(cancelled.has([&"p1", &"follow_tile"]), "and the hold is cancelled out loud")
	_expect((_im.call("get_hand_cursor", &"p1") as Vector2).x < 0.5, "the cursor now sits on the left hand")
	_reset()


func _test_both_hands_mode() -> void:
	_begin("both-hands mode gives each seat two pointers")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	var p1 := _body(41, -0.5, POINTING, Vector3(-0.1, 0.0, -0.3))
	var p2 := _body(42, 0.5, POINTING, Vector3(-0.1, 0.0, -0.3))
	_seat([p1, p2])
	var events: Array = []
	var on_change := func(ids: Array[StringName]) -> void: events.append(ids)
	_im.connect("pointers_changed", on_change)
	_expect(_im.call("set_cursor_mode", &"both_hands"), "both_hands is accepted")
	_expect(not _im.call("set_cursor_mode", &"three_hands"), "an unknown mode is refused")
	_im.disconnect("pointers_changed", on_change)
	var four: Array[StringName] = [&"p1_left", &"p1_right", &"p2_left", &"p2_right"]
	_expect(_im.call("get_pointer_ids") == four, "pointers are %s" % [_im.call("get_pointer_ids")])
	_expect(events.size() == 1 and events[0] == four, "pointers_changed fired once with the new list")
	_step([p1, p2], 3)
	_expect(_im.call("get_pointer_hand", &"p2_left") == &"left", "p2_left reads the left hand")
	_expect(_im.call("is_hand_pointing", &"p1_left") and _im.call("is_hand_pointing", &"p2_right"),
		"each hand points on its own")
	var l: Vector2 = _im.call("get_hand_cursor", &"p1_left")
	var r: Vector2 = _im.call("get_hand_cursor", &"p1_right")
	_expect(l.x < r.x, "P1's left cursor is left of the right one")
	_im.call("set_cursor_mode", &"follow")
	var two: Array[StringName] = [&"p1", &"p2"]
	_expect(_im.call("get_pointer_ids") == two, "back to follow: one pointer each")
	_reset()


## Shared menus: P1 and P2 over one tile. The first claim charges, the other
## only highlights; when P1 leaves, P2 takes over and fires the tile once.
func _test_two_players_share_one_tile() -> void:
	_begin("two players over one tile: first owns, the other takes over")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	var p1 := _body(51, -0.6)
	var p2 := _body(52, 0.6, RESTING)
	_seat([p1, p2])
	_place(p2, UTFKctGenericJoint.Id.HAND_RIGHT, RESTING)
	_step([p1, p2], 15)
	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"shared_tile")
	root.add_child(tile)
	tile.position = Vector2.ZERO
	tile.size = root.get_visible_rect().size
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	tile.call("_step_hands", {&"p1": false, &"p2": false}, delay)
	var fired := [0]
	tile.connect(&"activated", func() -> void: fired[0] += 1)
	var completed: Array = []
	var on_complete := func(hand: StringName, id: StringName) -> void:
		if id == &"shared_tile":
			completed.append(hand)
	_im.connect("hand_dwell_completed", on_complete)

	for i in 4:
		_step([p1, p2])
		tile.call("_process", FRAME_S)
	_expect(_im.call("get_target_hand", &"shared_tile") == &"p1", "P1 claims the tile")
	_place(p2, UTFKctGenericJoint.Id.HAND_RIGHT, POINTING)
	for i in 4:
		_step([p1, p2])
		tile.call("_process", FRAME_S)
	_expect(_im.call("get_target_hand", &"shared_tile") == &"p1", "P2 arriving does not take it")
	_expect(bool(tile.call("has_hand", &"p2")) and bool(tile.call("is_focused")), "P2 only lights the focus ring")
	_expect(float(_im.call("get_hand_dwell_progress", &"p1")) > 0.0, "P1's hold charges")
	_expect(is_zero_approx(float(_im.call("get_hand_dwell_progress", &"p2"))), "P2's does not")
	_place(p1, UTFKctGenericJoint.Id.HAND_RIGHT, RESTING)
	var duration: float = _access.call("get_dwell_duration")
	var t := 0.0
	while t < duration * 3.0 and fired[0] == 0:
		_step([p1, p2])
		tile.call("_process", FRAME_S)
		t += FRAME_S
	_im.disconnect("hand_dwell_completed", on_complete)
	_expect(fired[0] == 1, "the tile fires once")
	_expect(completed == [&"p2"], "the hold that fired it was P2's (%s)" % [completed])
	tile.queue_free()
	_reset()


## Risk 4: page 1 is unchanged with multiplayer off; the cursor tile appears
## with it on and flips the cursor mode.
func _test_settings_tile_only_with_multiplayer() -> void:
	_begin("settings page 1 shows the cursor tile only with multiplayer on")
	_reset()
	var packed := load("res://addons/utfpr_kinect/ui/accessibility_ui.tscn") as PackedScene
	var panel := packed.instantiate()
	root.add_child(panel)
	var page_one: Array[StringName] = [&"acc_dwell", &"acc_swipe", &"acc_seated", &"acc_smoothing",
		&"acc_calibrate", &"acc_more", &"acc_done"]
	_expect(panel.call("get_visible_target_ids") == page_one, "multiplayer off: page 1 is unchanged")
	_im.call("set_multiplayer_enabled", true)
	var ids: Array[StringName] = panel.call("get_visible_target_ids")
	_expect(ids.has(&"acc_cursors") and ids.size() == 8, "multiplayer on: the cursor tile appears (%s)" % [ids])
	panel.call("_on_tile_activated", &"acc_cursors")
	_expect(_im.call("get_cursor_mode") == &"both_hands", "holding it switches to both hands")
	var config := ConfigFile.new()
	config.load(SCRATCH_CONFIG)
	_expect(str(config.get_value("multiplayer", "cursor_mode", "")) == "both_hands", "and saves cursor_mode")
	_expect(not config.has_section_key("multiplayer", "enabled"), "without writing enabled")
	panel.call("_on_tile_activated", &"acc_cursors")
	_expect(_im.call("get_cursor_mode") == &"follow", "holding it again goes back to follow")
	_im.call("set_multiplayer_enabled", false)
	_expect(panel.call("get_visible_target_ids") == page_one, "multiplayer off again hides it")
	panel.queue_free()
	_reset()


## Risk 5: the lobby turns multiplayer on for the run only; Back restores it
## and frees seats, Start keeps both; nothing writes enabled. --cursor-mode is
## never saved.
func _test_lobby_session_and_saved_settings() -> void:
	_begin("lobby sessions never save enabled; --cursor-mode is this run only")
	_reset()
	if FileAccess.file_exists(SCRATCH_CONFIG):
		DirAccess.remove_absolute(SCRATCH_CONFIG)
	var gate_events: Array = []
	var on_gate := func(accepting: bool) -> void: gate_events.append(accepting)
	_im.connect("accepting_joins_changed", on_gate)

	_im.call("open_lobby_session")
	_expect(_im.call("is_lobby_open") and _im.call("is_multiplayer_enabled") and _im.call("is_accepting_joins"),
		"opening: lobby open, multiplayer on, gate open")
	var p1 := _body(61, 0.0, RAISED)
	_step([p1], 30)
	_expect(_roster().occupied_count() == 1, "a raised hand joins while the lobby is open")
	_im.call("close_lobby_session", false)
	_expect(not _im.call("is_lobby_open") and not _im.call("is_multiplayer_enabled"), "Back restores multiplayer off")
	_expect(_roster().occupied_count() == 0 and not _im.call("is_accepting_joins"), "and frees every seat behind a closed gate")
	var pair: Array[StringName] = [&"left", &"right"]
	_expect(_im.call("get_pointer_ids") == pair, "pointers fall back to left and right")

	_im.call("open_lobby_session")
	_step([p1], 30)
	_im.call("close_lobby_session", true)
	_expect(_im.call("is_multiplayer_enabled") and _roster().occupied_count() == 1, "Start keeps multiplayer on and the seat")
	_expect(not _im.call("is_accepting_joins"), "with the gate closed")
	_im.call("open_lobby_session")
	_expect(_roster().occupied_count() == 1, "reopening the lobby keeps the seat")
	_im.call("close_lobby_session", false)
	_expect(not _im.call("is_multiplayer_enabled"), "Back after a Start restores the value from before the first lobby")
	_im.disconnect("accepting_joins_changed", on_gate)
	_expect(gate_events == [true, false, true, false, true, false], "accepting_joins_changed tracks the gate (%s)" % [gate_events])

	var config := ConfigFile.new()
	var loaded := config.load(SCRATCH_CONFIG)
	_expect(loaded != OK or not config.has_section_key("multiplayer", "enabled"), "the lobby never wrote enabled")

	_im.call("_apply_multiplayer_cmdline", PackedStringArray(["--cursor-mode=both_hands"]))
	_expect(_im.call("get_cursor_mode") == &"both_hands", "--cursor-mode applies")
	config = ConfigFile.new()
	loaded = config.load(SCRATCH_CONFIG)
	_expect(loaded != OK or not config.has_section_key("multiplayer", "cursor_mode"), "and is not saved")
	_im.call("_apply_multiplayer_cmdline", PackedStringArray(["--cursor-mode=sideways"]))
	_expect(_im.call("get_cursor_mode") == &"both_hands", "an unknown --cursor-mode is ignored")
	_im.set("_cursor_mode", &"follow")
	_reset()


## Risk 8: the silhouette belongs to the bridge's locked body. When the single
## state follows a different body, no mask is better than the wrong one.
func _test_silhouette_must_match_the_lead() -> void:
	_begin("the silhouette is withheld when it belongs to another body")
	var fake := GDScript.new()
	fake.source_code = "extends UTFKctKinectBridgeAdapter\n" \
		+ "func get_source_id() -> StringName:\n\treturn &\"kinect_v2\"\n" \
		+ "func get_player_silhouette() -> Dictionary:\n\treturn {\"body_id\": 7, \"width\": 1}\n"
	fake.reload()
	var adapter: Variant = fake.new()
	var saved_active: Variant = _im.get("_active")
	var saved_state: Variant = _im.get("_state")
	var saved_tracked: Variant = _im.get("_tracked")
	var handoff: Object = _im.get("_handoff")
	var saved_control: StringName = handoff.get("state")
	_im.set("_active", adapter)
	# Kinect hands have control; a mouse override never shows a silhouette.
	handoff.set("state", &"kinect")
	_im.set("_tracked", true)
	_im.set("_state", _body(7, 0.0))
	_expect(not (_im.call("get_player_silhouette") as Dictionary).is_empty(), "the mask of the body being read is returned")
	_im.set("_state", _body(8, 0.0))
	_expect((_im.call("get_player_silhouette") as Dictionary).is_empty(), "another body's mask is withheld")
	_im.set("_active", saved_active)
	_im.set("_state", saved_state)
	_im.set("_tracked", saved_tracked)
	handoff.set("state", saved_control)


## Review finding: a seat pointer's completion can close the lobby, which
## drops every seat pointer while the dwell loop is still walking them. The
## loop must skip the dropped ones instead of reading a missing key.
func _test_completion_that_drops_pointers() -> void:
	_begin("a completion that closes the lobby does not break the dwell loop")
	_reset()
	_im.call("open_lobby_session")
	var p1 := _body(71, -0.6)
	var p2 := _body(72, 0.6)
	_seat([p1, p2])
	_im.call("set_accepting_joins", false)
	var ids: Array[StringName] = [&"p1", &"p2"]
	_expect(_im.call("get_pointer_ids") == ids, "two seat pointers before the hold (%s)" % [_im.call("get_pointer_ids")])
	var tile: Control = _dwell_tile.new()
	tile.set("target_id", &"closing_tile")
	root.add_child(tile)
	tile.position = Vector2.ZERO
	tile.size = root.get_visible_rect().size
	var delay := float(_dwell_tile.get_script_constant_map()["ARM_DELAY"])
	tile.call("_step_hands", {&"p1": false, &"p2": false}, delay)
	var fired := [0]
	tile.connect(&"activated", func() -> void:
		fired[0] += 1
		_im.call("close_lobby_session", false))
	var errors := ErrorCatcher.new()
	OS.add_logger(errors)
	var duration: float = _access.call("get_dwell_duration")
	var t := 0.0
	while t < duration * 3.0 and fired[0] == 0:
		_step([p1, p2])
		tile.call("_process", FRAME_S)
		t += FRAME_S
	_step([p1, p2], 2)
	OS.remove_logger(errors)
	_expect(fired[0] == 1, "P1's hold fired the tile")
	_expect(errors.count() == 0, "no script error while the pointers changed (%s)" % [errors.first()])
	var pair: Array[StringName] = [&"left", &"right"]
	_expect(_im.call("get_pointer_ids") == pair and not _im.call("is_lobby_open"), "the lobby closed back to left and right")
	tile.queue_free()
	_reset()


## Review finding: when seat pointers take over, left and right go hidden.
## A claim they held must go, or an invisible hold could finish a tile.
func _test_hidden_hands_lose_their_claims() -> void:
	_begin("left and right drop their claims when seat pointers take over")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	var body := _body(81, 0.0)
	_step([body], 5)
	_im.call("set_hand_owner", &"right", &"hidden_tile")
	_step([body], 5)
	_expect(_im.call("get_hand_owner", &"right") == &"hidden_tile", "the right hand holds a claim alone")
	_expect(float(_im.call("get_hand_dwell_progress", &"right")) > 0.0, "and charges it")
	_seat([body])
	var p1: Array[StringName] = [&"p1"]
	_expect(_im.call("get_pointer_ids") == p1, "the body now has a seat pointer")
	_expect(_im.call("get_hand_owner", &"right") == &"", "the hidden right hand lost its claim")
	_im.call("set_hand_owner", &"right", &"hidden_tile")
	_step([body], 10)
	_expect(is_zero_approx(float(_im.call("get_hand_dwell_progress", &"right"))), "and hidden hands never charge")
	_im.call("set_hand_owner", &"right", &"")
	_reset()


## Review finding: a multiplayer change made outside the lobby is the value
## the next Back goes back to, not the one from before an older lobby.
func _test_back_restores_the_latest_choice() -> void:
	_begin("Back restores the multiplayer value chosen after the last lobby")
	_reset()
	_im.call("set_multiplayer_enabled", true)
	_im.call("open_lobby_session")
	_im.call("close_lobby_session", true)
	_im.call("set_multiplayer_enabled", false)
	_im.call("open_lobby_session")
	_im.call("close_lobby_session", false)
	_expect(not _im.call("is_multiplayer_enabled"), "turned off after Start, Back keeps it off")
	_reset()


## Collects script errors raised while it is installed, so a test can fail
## on an error that a headless run would only print.
class ErrorCatcher extends Logger:
	var _errors: PackedStringArray = []
	var _lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_lock.lock()
		_errors.append("%s:%d %s %s %s" % [file, line, function, code, rationale])
		_lock.unlock()

	func count() -> int:
		_lock.lock()
		var n := _errors.size()
		_lock.unlock()
		return n

	func first() -> String:
		_lock.lock()
		var text := _errors[0] if not _errors.is_empty() else ""
		_lock.unlock()
		return text


# --- files -------------------------------------------------------------------


func _backup_files() -> void:
	_saved_bridge = FileAccess.get_file_as_bytes(BRIDGE_PATH) if FileAccess.file_exists(BRIDGE_PATH) else null
	_saved_profile = FileAccess.get_file_as_bytes(PROFILE_PATH) if FileAccess.file_exists(PROFILE_PATH) else null
	_saved_settings = FileAccess.get_file_as_bytes(SETTINGS_PATH) if FileAccess.file_exists(SETTINGS_PATH) else null


func _restore_files() -> void:
	_restore_bytes(BRIDGE_PATH, _saved_bridge)
	_restore_bytes(PROFILE_PATH, _saved_profile)
	_restore_bytes(SETTINGS_PATH, _saved_settings)


func _restore_bytes(path: String, data: Variant) -> void:
	var now: Variant = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null
	if now == data:
		return
	print("    note  %s changed during the run; putting it back" % path)
	if data == null:
		DirAccess.remove_absolute(path)
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_buffer(data)
		file.close()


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
