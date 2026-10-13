## Headless check for the "touch the four corners" example. Run with:
## godot --headless --path . -s res://addons/utfpr_kinect/tests/test_four_corners.gd
##
## Drives synthetic hand positions straight into FourCorners.step(), then checks
## the real UTFKctInputManager path once with the mouse adapter's test hook.
extends SceneTree

const SCENE := "res://addons/utfpr_kinect/examples/four_corners/four_corners.tscn"
## FourCorners.Phase values. A preload here would compile the scene script
## before the autoloads exist, so the test mirrors the enum instead.
const LEFT := 0
const RIGHT := 1
const DONE := 2
const FRAME := 0.1

## The UTFKctInputManager autoload. Autoload names are not globals in a -s script.
var _input: Node
var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: " + message)


## Hold [param hands] still for [param seconds] in FRAME-sized steps.
func _hold(game: Node, hands: Dictionary, seconds: float, tracked: bool = true) -> void:
	var left := seconds
	while left > 0.0001:
		game.step(hands, tracked, minf(FRAME, left))
		left -= FRAME


## Touch every corner in order with one hand, holding long enough to count.
func _touch_all(game: Node, side: StringName) -> void:
	for index in 4:
		_hold(game, {side: game.corner_position(index)}, 0.5)


func _run() -> void:
	_input = root.get_node(^"UTFKctInputManager")
	var packed := load(SCENE) as PackedScene
	_check(packed != null, "scene loads")
	if packed == null:
		_finish()
		return
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	_check(game.has_method("step"), "scene script compiled and attached")
	if not game.has_method("step"):
		_finish()
		return
	# Drive step() by hand; the live _process would read the headless mouse.
	game.set_process(false)
	_check(game.size.x > 0.0 and game.size.y > 0.0, "scene has a size")

	# Mirror: the player's right and up land on the screen's right and top.
	var top_right: Vector2 = game.corner_position(1)
	_check(top_right.x > game.size.x * 0.5 and top_right.y < game.size.y * 0.5,
		"normalized (0.9, 0.9) maps to the top-right of the screen")

	# --- Phase 1, left hand -------------------------------------------------
	_check(game.phase == LEFT and game.active_hand() == &"left", "starts in the left phase")

	_hold(game, {&"right": game.corner_position(0)}, 1.0)
	_check(not game.corners_done.has(true), "right hand does not score in the left phase")

	# A pass-through shorter than HOLD_SECONDS does not count.
	_hold(game, {&"left": game.corner_position(0)}, 0.2)
	_hold(game, {&"left": game.size * 0.5}, 0.1)
	_check(not game.corners_done[0], "a 0.2 s pass-through does not count")
	_check(game.holding_corner == -1 and game.hold_time == 0.0, "leaving a corner drops the hold")

	# Losing tracking freezes the clock and drops the hold.
	_hold(game, {&"left": game.corner_position(0)}, 0.2)
	var time_before: float = game.phase_times[0]
	_hold(game, {&"left": game.corner_position(0)}, 1.0, false)
	_check(is_equal_approx(game.phase_times[0], time_before), "clock stops while untracked")
	_check(game.holding_corner == -1, "hold resets while untracked")
	_check(not game.corners_done[0], "no score while untracked")

	_hold(game, {&"left": game.corner_position(0)}, 0.5)
	_check(game.corners_done[0], "a 0.5 s hold with the left hand counts")

	# Both hands on one corner: only the left one matters here.
	_hold(game, {&"left": game.size * 0.5, &"right": game.corner_position(1)}, 1.0)
	_check(not game.corners_done[1], "right hand on a corner still does not score")

	_touch_all(game, &"left")
	_check(game.phase == RIGHT, "four left corners move to the right phase")
	_check(not game.corners_done.has(true), "corners reset for the right phase")
	_check(game.phase_times[0] > 0.0, "left phase time recorded")

	# --- Phase 2, right hand ------------------------------------------------
	_hold(game, {&"left": game.corner_position(2)}, 1.0)
	_check(not game.corners_done[2], "left hand does not score in the right phase")
	_touch_all(game, &"right")
	_check(game.phase == DONE, "four right corners finish the game")
	_check(game.phase_times[1] > 0.0, "right phase time recorded")
	_check(game.get_node("DonePanel").visible, "done panel shows")
	var frozen: Array = game.phase_times.duplicate()
	_hold(game, {&"right": game.corner_position(0)}, 1.0)
	_check(game.phase_times == frozen, "times stop on the done screen")

	# --- Restart --------------------------------------------------------------
	_input.hand_dwell_completed.emit(&"right", &"some_other_target")
	_check(game.phase == DONE, "another scene's dwell does not restart")
	_input.hand_dwell_completed.emit(&"right", &"four_corners_restart")
	_check(game.phase == LEFT, "dwell on Restart starts over")
	_check(game.phase_times[0] == 0.0 and game.phase_times[1] == 0.0 and not game.corners_done.has(true), "restart clears progress")
	_check(not game.get_node("DonePanel").visible, "done panel hides on restart")

	_touch_all(game, &"left")
	_touch_all(game, &"right")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	game._unhandled_input(enter)
	_check(game.phase == LEFT, "Enter restarts from the done screen")

	# --- Tracking signals -----------------------------------------------------
	_input.player_lost.emit()
	game._update_labels()
	_check(not game._tracked and game.get_node("Lost").visible, "player_lost shows the message")
	_input.player_detected.emit()
	game._update_labels()
	_check(game._tracked and not game.get_node("Lost").visible, "player_detected hides it")

	# The scene loads the saved profile, and a real calibration rescales the
	# mouse. Use default limits so the corner checks match on any machine.
	root.get_node(^"UTFKctAccessibilityManager").set_profile(UTFKctAccessibilityProfile.new())
	# --- Real UTFKctInputManager path with the mouse fallback -----------------------
	_check(_input.get_active_source() == &"mouse_keyboard", "headless run uses the mouse adapter")
	var mouse = _input.get("_active")
	mouse.set_normalized_for_test(Vector2(0.9, 0.9))
	for i in 5:
		await process_frame
	var hands: Dictionary = game._read_hands()
	_check(hands.has(&"right") and not hands.has(&"left"), "mouse drives the right hand")
	_check(hands.has(&"right") and Vector2(hands[&"right"]).distance_to(top_right) < game.corner_radius(),
		"mouse at (0.9, 0.9) lands inside the top-right corner")
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	game._unhandled_input(tab)
	hands = game._read_hands()
	_check(hands.has(&"left") and not hands.has(&"right"), "Tab makes the mouse play the left hand")
	game._unhandled_input(tab)
	mouse.set_normalized_for_test(Vector2(0.5, 0.5))

	# --- F2 with no host handler: calibration opens over the scene ----------------
	# Nothing here saves: finished is emitted by hand rather than through a
	# skip, which would write the profile file.
	var access := root.get_node(^"UTFKctAccessibilityManager")
	var overlay: Node = load("res://addons/utfpr_kinect/ui/debug_overlay.gd").call("install", self)
	var handlers: Array = overlay.get("recalibrate_requested").get_connections()
	_check(handlers.size() == 1, "run on its own, the scene handles F2 itself")
	game.restart()
	overlay.emit_signal(&"recalibrate_requested")
	await process_frame
	_check(game.is_calibrating(), "F2 opens calibration over the scene")
	var frozen_time: float = game.phase_times[0]
	await process_frame
	_check(game.phase_times[0] == frozen_time, "the round does not run while calibration is open")
	var calibration: Node = game.get("_calibration")
	calibration.emit_signal(&"finished", true)
	await process_frame
	_check(not game.is_calibrating() and game.phase == LEFT, "finishing calibration closes it and restarts the round")
	access.cancel_calibration()
	access.set_profile(UTFKctAccessibilityProfile.new())

	game.queue_free()
	await process_frame
	_check(_input.get_target_hand(&"four_corners_restart") == &"", "leaving the scene releases the restart button")
	_finish()


func _finish() -> void:
	print("Four corners: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
