## Focused calibration transition check. Run with:
## Godot --headless --path . --script tests/test_calibration_flow.gd
##
## The player calibrates with both hands raised. The left edge is read from the
## LEFT hand, the right edge from the RIGHT hand, and up and down from whichever
## hand is further along. Each new edge needs a tracked move toward it first.
extends SceneTree

var _ran := false
var _access: Node
var _screen: Node
var _last_prompt := ""


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var scene := load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene
	if scene == null:
		push_error("calibration scene did not load")
		quit(1)
		return true
	_screen = scene.instantiate()
	root.add_child(_screen)
	_access = root.get_node(^"UTFKctAccessibilityManager")
	# The capture rule is under test; an in-flight sound is irrelevant and keeps
	# an Ogg playback resource alive during this short headless process.
	var audio := root.get_node(^"AudioManager")
	var sound_cache: Dictionary = audio.get("_cache")
	sound_cache[&"confirm"] = null
	audio.set("_cache", sound_cache)
	_screen.set("_tracked", true)

	# Left edge: the right hand crossed further left must not be what counts.
	_see(Vector3(-0.25, 0.0, -0.3), Vector3(-0.31, 0.0, -0.3))
	_screen.call("_on_confirm")
	if not _captured_near("0:-1", -0.25, "the left edge is the LEFT hand's reach"):
		return true

	# Advancing directly removes the visual pause from this check. The right
	# hand has not moved toward the right edge yet, so it cannot confirm.
	_screen.call("_advance_step")
	_screen.set("_pause_left", 0.0)
	_screen.call("_on_confirm")
	if _fail_if(_has("0:1"), "a held pose also recorded the right edge"):
		return true

	# Lost tracking or a small move does not rearm the next edge.
	_screen.set("_tracked", false)
	_see(Vector3(-0.25, 0.0, -0.3), Vector3(0.30, 0.0, -0.3))
	_rearm(0, 1)
	_screen.set("_tracked", true)
	_see(Vector3(-0.25, 0.0, -0.3), Vector3(-0.29, 0.0, -0.3))
	_rearm(0, 1)
	_screen.call("_on_confirm")
	if _fail_if(_has("0:1"), "lost tracking or a small move rearmed the next edge"):
		return true

	# The right hand moves right. The left hand wandering further right as an
	# INFERRED guess changes nothing.
	_see(Vector3(0.6, 0.0, -0.3), Vector3(0.29, 0.0, -0.3), true)
	_rearm(0, 1)
	_screen.call("_on_confirm")
	if not _captured_near("0:1", 0.29, "the right edge is the RIGHT hand's reach"):
		return true

	# Up: the higher of both hands, after a move upward from the last pose.
	_screen.call("_advance_step")
	_screen.set("_pause_left", 0.0)
	_screen.call("_on_confirm")
	if _fail_if(_has("1:1"), "the held right pose also recorded the up edge"):
		return true
	_see(Vector3(-0.2, -0.10, -0.3), Vector3(0.2, -0.10, -0.3))
	_rearm(1, 1)
	_screen.call("_on_confirm")
	if _fail_if(_has("1:1"), "moving downward rearmed the up edge"):
		return true
	_see(Vector3(-0.2, 0.28, -0.3), Vector3(0.2, 0.21, -0.3))
	_rearm(1, 1)
	_screen.call("_on_confirm")
	if not _captured_near("1:1", 0.28, "the up edge is the higher hand"):
		return true

	# Down: the lower of both hands.
	_screen.call("_advance_step")
	_screen.set("_pause_left", 0.0)
	_screen.call("_on_confirm")
	if _fail_if(_has("1:-1"), "the held up pose also recorded the down edge"):
		return true
	_see(Vector3(-0.2, -0.36, -0.3), Vector3(0.2, -0.22, -0.3))
	_rearm(1, -1)
	_screen.call("_on_confirm")
	if not _captured_near("1:-1", -0.36, "the down edge is the lower hand"):
		return true

	_access.cancel_calibration()
	_screen.free()
	_screen = null

	# The rest drives the screen's own _process and its real UTFKctDwellDetector,
	# the way a player completes a step: hold still until the hold fills.
	root.get_node(^"UTFKctInputManager").set("_tracked", true)
	if not _up_step_survives_two_equal_hands():
		return true
	if not _down_step_ignores_a_frozen_lower_hand():
		return true
	if not _one_arm_prompt_follows_the_hand_in_use():
		return true

	print("calibration reads the named hand and requires a tracked move in each new direction")
	call_deferred("quit", 0)
	return true


## Up step, both hands at almost the same height, the higher one swapping every
## frame. The reading must not jump between hands (a 0.4 m sideways jump each
## frame used to cancel the hold) and the step must complete.
func _up_step_survives_two_equal_hands() -> bool:
	_open_step(2)
	var frames := _hold_until("1:1", func(i: int) -> void:
		var high := 0.21 if i % 2 == 0 else 0.20
		var low := 0.20 if i % 2 == 0 else 0.21
		_observe(Vector3(-0.2, high, -0.3), Vector3(0.2, low, -0.3), true, true))
	if _fail_if(frames < 0, "two hands at equal height never completed the up step"):
		return false
	var captured := float(_access.get_captured_extremes()["1:1"])
	if _fail_if(captured < 0.199 or captured > 0.211, "the up edge came out at %.3f" % captured):
		return false
	_close_step()
	return true


## Down step: the right hand was seen lower but is now INFERRED (frozen, still
## within the grace period); the left hand is TRACKED. The TRACKED hand must
## win, or the hold never charges and the step stalls.
func _down_step_ignores_a_frozen_lower_hand() -> bool:
	_open_step(3)
	_observe(Vector3(-0.2, -0.25, -0.3), Vector3(0.2, -0.35, -0.3), true, true)
	var seen: Dictionary = _access.get("_hand_seen_ms")
	var frames := _hold_until("1:-1", func(_i: int) -> void:
		_observe(Vector3(-0.2, -0.25, -0.3), Vector3(0.2, -0.60, -0.3), true, false)
		# Keep the frozen hand inside its grace period for the whole hold.
		seen[&"right"] = Time.get_ticks_msec())
	if _fail_if(frames < 0, "a frozen lower hand stalled the down step"):
		return false
	if not _captured_near("1:-1", -0.25, "the down edge comes from the TRACKED hand"):
		return false
	_close_step()
	return true


## A player with one arm: the left hand is never seen. After the absence window
## the right hand stands in for the left edge, and the prompt stops naming the
## left hand.
func _one_arm_prompt_follows_the_hand_in_use() -> bool:
	_open_step(0)
	var seen: Dictionary = _access.get("_hand_seen_ms")
	seen.erase(&"left")
	var prompt := _screen.get("_prompt") as Label
	var frames := _hold_until("0:-1", func(_i: int) -> void:
		_observe(Vector3.ZERO, Vector3(-0.18, 0.0, -0.3), false, true)
		seen.erase(&"left")
		if prompt != null and not _has("0:-1"):
			_last_prompt = prompt.text)
	if _fail_if(frames < 0, "a one-armed player could not set the left edge"):
		return false
	if not _captured_near("0:-1", -0.18, "the left edge comes from the hand in use"):
		return false
	var wanted := str(root.get_node(^"LocalizationManager").call("text", &"calibration.left.prompt_any"))
	if _fail_if(prompt == null or _last_prompt != wanted,
			"the prompt still names the LEFT hand (\"%s\")" % _last_prompt):
		return false
	_close_step()
	return true


## A fresh calibration screen already on [param step], armed and not paused.
func _open_step(step: int) -> void:
	_screen = (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
	root.add_child(_screen)
	for i in step:
		_screen.call("_advance_step")
	_screen.set("_needs_rearm", false)
	_screen.set("_pause_left", 0.0)


func _close_step() -> void:
	_access.cancel_calibration()
	_screen.free()
	_screen = null


## Runs the screen's frames, calling [param pose] before each, until the step
## records [param key]. Returns the frame count, or -1 after 10 s of play.
func _hold_until(key: String, pose: Callable) -> int:
	for i in 200:
		pose.call(i)
		_screen.call("_process", 0.05)
		if _has(key):
			return i
	return -1


func _observe(left: Vector3, right: Vector3, left_tracked: bool, right_tracked: bool) -> void:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var inferred := UTFKctGenericJoint.Tracking.INFERRED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	if left_tracked or left != Vector3.ZERO:
		state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT,
			UTFKctJointData.create(centre + left, tracked if left_tracked else inferred))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT,
		UTFKctJointData.create(centre + right, tracked if right_tracked else inferred))
	_access.observe_hands(state)


## Shows UTFKctAccessibilityManager a body with both hands at these shoulder-relative
## offsets, the way UTFKctInputManager does every frame.
func _see(left: Vector3, right: Vector3, left_inferred := false) -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + left,
		UTFKctGenericJoint.Tracking.INFERRED if left_inferred else tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + right, tracked))
	_access.observe_hands(state)
	return state


func _rearm(axis: int, edge: int) -> void:
	var sample: Dictionary = _access.calibration_sample(axis, edge)
	if bool(sample["ok"]):
		_screen.call("_try_rearm", sample["offset"])


func _has(key: String) -> bool:
	return _access.get_captured_extremes().has(key)


func _captured_near(key: String, expected: float, what: String) -> bool:
	var captured: Dictionary = _access.get_captured_extremes()
	if not captured.has(key) or absf(float(captured[key]) - expected) > 0.001:
		push_error("%s: expected %.3f, got %s" % [what, expected, str(captured.get(key, "nothing"))])
		_abort()
		return false
	return true


func _fail_if(condition: bool, message: String) -> bool:
	if condition:
		push_error(message)
		_abort()
	return condition


func _abort() -> void:
	_access.cancel_calibration()
	_screen.free()
	quit(1)
