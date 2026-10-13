## Headless checks for the mouse join and the Kinect / mouse control hand-off.
##
##     godot --headless --path . -s res://addons/utfpr_kinect/tests/test_mouse_control.gd
##
## Exits 0 when everything passes, 1 otherwise. The mouse join runs on the real
## mouse adapter through its test hooks. The hand-off runs on synthetic bodies
## that stand in for a Kinect (set_test_kinect_available), with mouse events
## pushed through push_mouse_event_for_test and the clock set by
## set_test_clock. Headless has no real mouse or OS cursor, so the cursor check
## reads the mode UTFKctInputManager asked for, not the OS.
##
## Like test_player_cursors.gd, nothing that names an autoload is
## referenced at compile time, and bridge.cfg / profile.cfg are put back
## byte-identical.
extends SceneTree

const BRIDGE_PATH := "user://bridge.cfg"
const PROFILE_PATH := "user://profile.cfg"
const SETTINGS_PATH := "user://settings.cfg"
const SCRATCH_CONFIG := "user://bridge.mousetest.cfg"
const FRAME_S: float = 1.0 / 30.0
const FRAME_MS: int = 33

const RAISED := Vector3(0.1, 0.30, -0.2)
const POINTING := Vector3(0.1, 0.0, -0.3)

var _im: Node
var _access: Node
var _mouse: Object

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false
var _clock: int = 200000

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
	_mouse = _im.get("_mouse_adapter")

	print("")
	print("=== Mouse join and control hand-off tests ===")
	print("")

	_backup_files()
	_hold_state()

	_test_head_sits_above_the_reach()
	_test_mouse_at_the_top_never_seats()
	_test_top_strip_is_still_reachable()
	_test_held_button_seats_p1()
	_test_raised_left_arm_gets_no_cursor()
	_test_no_kinect_changes_nothing()
	_test_kinect_hands_hide_and_ignore_the_mouse()
	_test_brief_dropout_does_not_flip()
	_test_hands_gone_hands_control_to_an_untracked_mouse()
	_test_kinect_with_nobody_tracks_nobody()
	_test_calibration_does_not_sample_an_idle_mouse()
	_test_small_jiggle_does_not_flip()
	_test_significant_motion_flips_to_mouse()
	_test_click_flips_to_mouse()
	_test_still_mouse_returns_control_to_kinect()
	_test_seats_survive_a_hand_off_both_ways()

	_restore_state()
	_restore_files()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


# --- fixtures ----------------------------------------------------------------


func _body(id: int, x: float, right: Variant = POINTING,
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


func _place(s: UTFKctPlayerInputState, joint: int, offset: Vector3) -> void:
	s.set_joint(joint, UTFKctJointData.create(s.shoulder_center() + offset, UTFKctGenericJoint.Tracking.TRACKED))


## One input frame. [param bodies] null drives the real mouse adapter.
func _step(bodies: Variant, frames: int = 1) -> void:
	for i in frames:
		_clock += FRAME_MS
		_im.call("set_test_clock", _clock)
		_im.call("set_test_bodies", bodies)
		_im.call("step_roster_for_test", FRAME_S)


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


func _diagonal() -> float:
	return root.get_visible_rect().size.length()


func _motion(pixels: float) -> bool:
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(pixels, 0.0)
	return _im.call("push_mouse_event_for_test", event)


func _click() -> bool:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	return _im.call("push_mouse_event_for_test", event)


func _control() -> StringName:
	return _im.call("get_control_state")


func _reset() -> void:
	_im.call("set_test_kinect_available", false)
	_im.call("set_multiplayer_enabled", false)
	_im.call("set_cursor_mode", &"follow")
	_im.call("set_accepting_joins", false)
	_roster().reset(_clock)
	_mouse.call("set_raise_held_for_test", false)
	_mouse.call("set_normalized_for_test", Vector2(0.5, 0.5))
	_im.call("set_test_bodies", [])
	_im.call("step_roster_for_test", FRAME_S)


## A connected Kinect with [param bodies] in view, already in KINECT.
func _kinect_with(bodies: Array) -> void:
	_im.call("set_test_kinect_available", true)
	_step(bodies, 2)


func _hold_state() -> void:
	var supervisor: Node = _im.call("get_bridge_supervisor")
	_saved = {
		"multiplayer": _im.call("is_multiplayer_enabled"),
		"cursor_mode": _im.call("get_cursor_mode"),
		"accepting": _im.call("is_accepting_joins"),
		"join_mode": _im.call("get_join_mode"),
		"config_path": supervisor.get("config_path") if supervisor != null else null,
		"profile": _access.call("get_profile"),
		"gesture": _roster().require_join_gesture,
	}
	if supervisor != null:
		supervisor.set("config_path", SCRATCH_CONFIG)
	_access.call("set_profile", UTFKctAccessibilityProfile.new())
	_roster().require_join_gesture = true
	_im.call("set_join_mode", &"raise_hand")


func _restore_state() -> void:
	_reset()
	_im.call("set_test_bodies", null)
	_im.call("set_test_clock", -1)
	_im.call("set_cursor_mode", _saved["cursor_mode"])
	_im.call("set_multiplayer_enabled", _saved["multiplayer"])
	_im.call("set_accepting_joins", _saved["accepting"])
	_im.call("set_join_mode", _saved["join_mode"])
	_roster().require_join_gesture = _saved["gesture"]
	var supervisor: Node = _im.call("get_bridge_supervisor")
	if supervisor != null and _saved["config_path"] != null:
		supervisor.set("config_path", _saved["config_path"])
	_access.call("set_profile", _saved["profile"])
	if FileAccess.file_exists(SCRATCH_CONFIG):
		DirAccess.remove_absolute(SCRATCH_CONFIG)


# --- Task 1: the mouse join ----------------------------------------------------


func _test_head_sits_above_the_reach() -> void:
	_begin("the synthetic head sits above everything the pointing hand reaches")
	_reset()
	_expect(_im.call("get_active_source") == &"mouse_keyboard", "headless runs on the mouse adapter")
	var margin := _roster().join_raise_margin_m
	for y: float in [1.0, 0.97, 0.93]:
		_mouse.call("set_normalized_for_test", Vector2(0.5, y))
		var s: UTFKctPlayerInputState = _mouse.call("get_player_state")
		var hand := s.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).position.y
		var head := s.get_joint(UTFKctGenericJoint.Id.HEAD).position.y
		_expect(hand < head, "pointer at y=%.2f: hand %.2f m stays below the head %.2f m" % [y, hand, head])
		_expect(hand < head + margin, "and below head + margin %.2f m" % (head + margin))
	_mouse.call("set_normalized_for_test", Vector2(0.5, 0.5))
	var idle: UTFKctPlayerInputState = _mouse.call("get_player_state")
	var idle_left := idle.get_joint(UTFKctGenericJoint.Id.HAND_LEFT).position
	_expect(idle_left.y < idle.shoulder_center().y - 0.2, "the idle left arm hangs while no button is held")


func _test_mouse_at_the_top_never_seats() -> void:
	_begin("a mouse resting at the top of the window never seats anyone")
	_reset()
	_im.call("set_test_bodies", null)
	_im.call("set_multiplayer_enabled", true)
	_im.call("set_accepting_joins", true)
	for point: Vector2 in [Vector2(0.0, 1.0), Vector2(0.5, 1.0), Vector2(1.0, 1.0)]:
		_mouse.call("set_normalized_for_test", point)
		_step(null, 60)
		_expect(_roster().occupied_count() == 0, "pointer at %s for 2 s: no seat" % point)
		_expect(_roster().get_join_progress().is_empty(), "and no join in progress")
	_reset()


func _test_top_strip_is_still_reachable() -> void:
	_begin("the cursor still reaches the top strip and the corners")
	_reset()
	_im.call("set_test_bodies", null)
	for point: Vector2 in [Vector2(0.5, 1.0), Vector2(0.02, 0.98), Vector2(0.98, 0.98)]:
		_mouse.call("set_normalized_for_test", point)
		_step(null, 45)
		var cursor: Vector2 = _im.call("get_hand_cursor", &"right")
		_expect(cursor.distance_to(point) < 0.01, "pointer %s puts the cursor at %s" % [point, cursor])
		_expect(_im.call("is_hand_pointing", &"right"), "and the hand can press there")
	_reset()


func _test_held_button_seats_p1() -> void:
	_begin("holding the left mouse button seats P1 through raise_hand")
	_reset()
	_im.call("set_test_bodies", null)
	_im.call("set_multiplayer_enabled", true)
	_im.call("set_accepting_joins", true)
	_mouse.call("set_normalized_for_test", Vector2(0.5, 0.5))
	_mouse.call("set_raise_held_for_test", true)
	var hold_frames := int(ceil(float(_roster().join_hold_ms) / FRAME_MS))
	_step(null, hold_frames / 2)
	_expect(_roster().occupied_count() == 0, "not seated before the join hold elapses")
	_expect(not _roster().get_join_progress().is_empty(), "but the join is in progress")
	_step(null, hold_frames)
	var slot := _roster().get_slot(0)
	_expect(slot != null and slot.is_occupied(), "P1 is seated after the usual hold")
	_mouse.call("set_raise_held_for_test", false)
	_step(null, 5)
	_expect(_roster().occupied_count() == 1, "P1 keeps the seat after letting go")
	_reset()


func _test_raised_left_arm_gets_no_cursor() -> void:
	_begin("the raised left arm never gets a cursor or a press")
	_reset()
	_im.call("set_test_bodies", null)
	_mouse.call("set_raise_held_for_test", true)
	_mouse.call("set_normalized_for_test", Vector2(0.3, 0.4))
	_step(null, 10)
	_expect(not _im.call("is_hand_tracked", &"left"), "single player: left is not tracked")
	_expect(not _im.call("is_hand_visible", &"left"), "single player: no left cursor")
	var hands: Array = []
	for hand: StringName in _im.call("get_hand_ids"):
		if _im.call("is_hand_tracked", hand):
			hands.append(hand)
	_expect(hands == [&"right"], "only the right hand is reported (%s)" % [hands])
	_im.call("set_multiplayer_enabled", true)
	_im.call("set_accepting_joins", true)
	_step(null, 30)
	_im.call("set_accepting_joins", false)
	var follow: Array[StringName] = [&"p1"]
	_expect(_im.call("get_pointer_ids") == follow, "follow mode: one pointer (%s)" % [_im.call("get_pointer_ids")])
	_expect(_im.call("get_pointer_hand", &"p1") == &"right", "and it stays on the right hand")
	_im.call("set_cursor_mode", &"both_hands")
	_step(null, 5)
	var both: Array[StringName] = [&"p1_right"]
	_expect(_im.call("get_pointer_ids") == both, "both-hands mode: right only (%s)" % [_im.call("get_pointer_ids")])
	_reset()


# --- Task 2: the control hand-off ----------------------------------------------


func _test_no_kinect_changes_nothing() -> void:
	_begin("with no Kinect the mouse works as before")
	_reset()
	_im.call("set_test_bodies", null)
	_step(null, 5)
	_expect(_control() == &"mouse", "control is MOUSE")
	_expect(not _im.call("is_os_cursor_hidden"), "the OS cursor stays visible")
	_expect(not _im.call("is_mouse_ignored"), "the mouse is not ignored")
	_expect(not _motion(400.0), "mouse motion is not swallowed")
	_expect(not _click(), "a click is not swallowed")
	_expect(_control() == &"mouse", "and control stays MOUSE")
	_reset()


func _test_kinect_hands_hide_and_ignore_the_mouse() -> void:
	_begin("Kinect hands on screen hide and ignore the mouse")
	_reset()
	var changes: Array = []
	var record := func(state: StringName) -> void: changes.append(state)
	_im.connect("control_state_changed", record)
	var player := _body(21, 0.0, Vector3(0.2, 0.05, -0.3))
	_kinect_with([player])
	_expect(_control() == &"kinect", "a body with a hand in view takes control")
	_expect(changes == [&"kinect"], "control_state_changed fired once (%s)" % [changes])
	_expect(_im.call("is_os_cursor_hidden"), "the OS cursor is hidden")
	_expect(_im.call("is_mouse_ignored"), "the mouse is ignored")
	_mouse.call("set_normalized_for_test", Vector2(0.05, 0.95))
	_step([player], 20)
	var state: UTFKctPlayerInputState = _im.call("get_player_state")
	_expect(state.body_id == 21, "the Kinect body feeds the pipeline, not the mouse")
	var cursor: Vector2 = _im.call("get_hand_cursor", &"right")
	_expect(cursor.distance_to(Vector2(0.05, 0.95)) > 0.3, "the cursor ignores the pointer (%s)" % cursor)
	_expect(_motion(2.0), "a small mouse motion is swallowed")
	_im.disconnect("control_state_changed", record)
	_reset()


func _test_brief_dropout_does_not_flip() -> void:
	_begin("a brief hand dropout keeps Kinect in control")
	_reset()
	var player := _body(22, 0.0)
	_kinect_with([player])
	var gone := _body(22, 0.0, null, null)
	_step([gone], 18)
	_expect(_control() == &"kinect", "0.6 s with no hands: still KINECT")
	_step([], 3)
	_expect(_control() == &"kinect", "a frame with no body at all: still KINECT")
	_step([player], 2)
	_step([gone], 18)
	_expect(_control() == &"kinect", "the timer restarts when the hands come back")
	_reset()


func _test_hands_gone_hands_control_to_an_untracked_mouse() -> void:
	_begin("hands gone for over a second: the mouse has control, nobody is tracked until it moves")
	_reset()
	var player := _body(23, 0.0)
	_kinect_with([player])
	_expect(_im.call("is_player_tracked"), "the Kinect player is tracked")
	_step([], 32)
	_expect(_control() == &"mouse", "1.06 s with no hands: MOUSE")
	_expect(not _im.call("is_os_cursor_hidden"), "the OS cursor is back")
	_expect(_im.call("get_active_source") == &"mouse_keyboard", "the mouse owns the pipeline")
	_mouse.call("set_normalized_for_test", Vector2(0.4, 0.6))
	_step([], 60)
	_expect(not _im.call("is_player_tracked"), "an untouched mouse tracks nobody, 2 s on")
	_expect(not _im.call("is_hand_visible", &"right"), "no cursor is drawn")
	_expect(not _im.call("is_hand_pointing", &"right"), "and nothing can be pressed")
	_motion(1.0)
	_step([], 2)
	_expect(_im.call("is_player_tracked"), "one small mouse motion makes the mouse tracked")
	_expect(_im.call("is_hand_pointing", &"right"), "and its hand can press")
	_reset()


func _test_kinect_with_nobody_tracks_nobody() -> void:
	_begin("a Kinect with nobody in front and an idle mouse tracks nobody")
	_reset()
	_im.call("set_test_kinect_available", true)
	_step([], 60)
	_expect(_control() == &"mouse", "control is MOUSE")
	_expect(not _im.call("is_player_tracked"), "nobody is tracked after 2 s")
	_expect(not _im.call("is_any_hand_tracked"), "no hand is found")
	_click()
	_step([], 2)
	_expect(_im.call("is_player_tracked"), "a click makes the mouse tracked")
	_reset()


## Review finding: an idle synthetic body must not feed calibration while the
## real player has not stepped in.
func _test_calibration_does_not_sample_an_idle_mouse() -> void:
	_begin("calibration does not sample an idle mouse over a connected Kinect")
	_reset()
	var scene := load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene
	var screen := scene.instantiate()
	root.add_child(screen)
	_im.call("set_test_kinect_available", true)
	_mouse.call("set_normalized_for_test", Vector2(0.1, 0.5))
	var live := false
	for i in 60:
		_step([], 1)
		screen.call("_process", FRAME_S)
		live = live or bool(screen.get("_sample_live"))
	_expect(not live, "2 s idle: the calibration screen never samples")
	_expect(not bool(screen.get("_tracked")), "and shows nobody tracked")
	_motion(5.0)
	for i in 30:
		_step([], 1)
		screen.call("_process", FRAME_S)
	_expect(bool(screen.get("_tracked")), "after a mouse motion the screen sees a player")
	root.remove_child(screen)
	screen.free()
	_reset()


func _test_small_jiggle_does_not_flip() -> void:
	_begin("a small jiggle or a slow drift does not take control")
	_reset()
	var player := _body(24, 0.0)
	_kinect_with([player])
	var bump := _diagonal() * 0.02 / 4.0
	for i in 4:
		_motion(bump)
		_step([player], 2)
	_expect(_control() == &"kinect", "2% of the diagonal in 0.26 s: still KINECT")
	var drift := _diagonal() * 0.01
	for i in 4:
		_motion(drift)
		_step([player], 18)
	_expect(_control() == &"kinect", "4% spread over 2.4 s: still KINECT")
	_reset()


func _test_significant_motion_flips_to_mouse() -> void:
	_begin("a real mouse movement takes control")
	_reset()
	var player := _body(25, 0.0)
	_kinect_with([player])
	var step := _diagonal() * 0.015
	for i in 3:
		_motion(step)
		_step([player], 3)
	_expect(_control() == &"mouse", "4.5% of the diagonal in 0.3 s: MOUSE")
	_expect(not _im.call("is_os_cursor_hidden"), "the OS cursor is back")
	_expect(not _im.call("is_mouse_ignored"), "and the mouse is read again")
	_mouse.call("set_normalized_for_test", Vector2(0.3, 0.7))
	_step([player], 30)
	var state: UTFKctPlayerInputState = _im.call("get_player_state")
	_expect(state.source_id == &"mouse_keyboard", "the mouse body feeds the pipeline")
	var cursor: Vector2 = _im.call("get_hand_cursor", &"right")
	_expect(cursor.distance_to(Vector2(0.3, 0.7)) < 0.02, "the cursor follows the pointer (%s)" % cursor)
	_expect(_im.call("is_hand_pointing", &"right"), "and can press")
	_expect(not _im.call("is_hand_visible", &"left"), "the mouse still plays one hand")
	_reset()


func _test_click_flips_to_mouse() -> void:
	_begin("a click takes control at once and is swallowed")
	_reset()
	var player := _body(26, 0.0)
	_kinect_with([player])
	_expect(_click(), "the click that takes control is swallowed")
	_expect(_control() == &"mouse", "control is MOUSE")
	_expect(not _click(), "the next click reaches the game")
	_reset()


func _test_still_mouse_returns_control_to_kinect() -> void:
	_begin("a still mouse hands control back to Kinect hands")
	_reset()
	var player := _body(27, 0.0)
	_kinect_with([player])
	_click()
	_step([player], 30)
	_expect(_control() == &"mouse", "1.0 s after the click: still MOUSE")
	_motion(1.0)
	_step([player], 40)
	_expect(_control() == &"mouse", "a tiny motion restarts the wait")
	_step([player], 8)
	_expect(_control() == &"kinect", "1.5 s still with hands in view: KINECT")
	_expect(_im.call("is_os_cursor_hidden"), "the OS cursor hides again")
	_click()
	_step([], 60)
	_expect(_control() == &"mouse", "no hands: a still mouse keeps control")
	_reset()


func _test_seats_survive_a_hand_off_both_ways() -> void:
	_begin("a hand-off frees no seat, in either direction")
	_reset()
	_im.call("set_test_kinect_available", true)
	_im.call("set_multiplayer_enabled", true)
	var p1 := _body(31, -0.6)
	var p2 := _body(32, 0.6)
	_step([p1, p2], 2)
	_seat([p1, p2])
	_expect(_control() == &"kinect", "Kinect has control")
	var seated: Array[StringName] = [&"p1", &"p2"]
	_expect(_im.call("get_pointer_ids") == seated, "two seat pointers")
	var joined_1 := _roster().get_slot(0).joined_ms
	var joined_2 := _roster().get_slot(1).joined_ms

	_click()
	_step([p1, p2], 2)
	_expect(_control() == &"mouse", "a click hands control to the mouse")
	_expect(_roster().occupied_count() == 2, "both seats are kept")
	var pair: Array[StringName] = [&"left", &"right"]
	_expect(_im.call("get_pointer_ids") == pair, "the mouse drives [left, right] meanwhile")
	_expect(not _im.call("is_together_active"), "together pauses during the override")
	_expect(_im.call("get_roster_source") != &"" , "the roster still has its source")
	for i in 6:
		_motion(40.0)
		_step([p1, p2], 15)
	_expect(_control() == &"mouse", "3 s of mouse use: still MOUSE")
	_expect(_roster().occupied_count() == 2, "and both seats are still kept")

	_step([p1, p2], 50)
	_expect(_control() == &"kinect", "a still mouse hands control back")
	_expect(_roster().get_slot(0).joined_ms == joined_1 and _roster().get_slot(1).joined_ms == joined_2,
		"the same players hold the same seats")
	_expect(_roster().get_slot(0).body_id == 31 and _roster().get_slot(1).body_id == 32,
		"with the same bodies")
	_expect(_im.call("get_pointer_ids") == seated, "and their pointers come back")
	_expect(_im.call("is_together_active"), "together is on again")

	# A player who walks off during an override still loses the seat through
	# the roster's own timing.
	_click()
	_step([p1], 60)
	_expect(_roster().get_slot(1).body_id != 32 or not _roster().get_slot(1).is_occupied(),
		"a player gone for 2 s during the override is dropped by the roster")
	_expect(_roster().get_slot(0).body_id == 31, "the player who stayed keeps the seat")
	_reset()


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
