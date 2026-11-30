## Focused calibration flow check. Run with:
## Godot --headless --path . --script tests/test_calibration_flow.gd
##
## Each hand is calibrated on its own: it holds still in the start square, then
## reaches left, right, up and down. Only that hand is read, and each new edge
## needs a tracked move toward it first. One-hand mode calibrates only that hand.
extends SceneTree

const PROFILE_SETTING := "utfpr_kinect/storage/profile_path"
const SCRATCH_PROFILE := "user://profile.calibration_flow_test.cfg"

var _ran := false
var _access: Node
var _screen: Node
var _saved_path: Variant
var _saved_profile: Resource
var _finished: Array = []


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	_access = root.get_node(^"UTFKctAccessibilityManager")
	_saved_path = ProjectSettings.get_setting(PROFILE_SETTING)
	ProjectSettings.set_setting(PROFILE_SETTING, SCRATCH_PROFILE)
	_saved_profile = (_access.call("get_profile") as Resource).duplicate()
	_access.call("set_profile", UTFKctAccessibilityProfile.new())
	# The capture rule is under test; an in-flight sound is irrelevant and keeps
	# an Ogg playback resource alive during this short headless process.
	var audio := root.get_node(^"AudioManager")
	var sound_cache: Dictionary = audio.get("_cache")
	sound_cache[&"confirm"] = null
	audio.set("_cache", sound_cache)

	if not _both_hands_each_get_their_own_reach():
		return true
	if not _one_hand_mode_calibrates_that_hand():
		return true
	root.get_node(^"UTFKctInputManager").set("_tracked", true)
	if not _start_square_needs_a_hold():
		return true

	_restore()
	print("calibration reads one hand at a time, starts from the square, and needs a move toward each edge")
	call_deferred("quit", 0)
	return true


func _both_hands_each_get_their_own_reach() -> bool:
	_open()
	if _fail_if(_screen.call("get_current_hand") != &"right" or not _screen.call("is_at_start"),
			"calibration opens on the right hand's start square"):
		return false

	# The right hand is off to the side: holding there does not start.
	_see(Vector3(-0.2, -0.06, -0.3), Vector3(-0.25, -0.06, -0.3))
	_screen.call("_on_confirm")
	if _fail_if(float(_screen.get("_pause_left")) > 0.0, "a hand outside the square started calibration"):
		return false
	# The left hand in the square is not the hand being calibrated.
	_see(_square(), Vector3(0.3, 0.2, -0.3))
	_screen.call("_on_confirm")
	if _fail_if(float(_screen.get("_pause_left")) > 0.0, "the left hand started the right hand's calibration"):
		return false
	_see(Vector3(-0.3, -0.2, -0.3), _square())
	_screen.call("_on_confirm")
	_next()
	if _fail_if(_screen.call("is_at_start") or int(_screen.get("_step_index")) != 0, "the square opens the left edge"):
		return false

	# Holding still where the square was does not record the left edge.
	_screen.call("_on_confirm")
	if _fail_if(_has("0:-1"), "the left edge recorded without a move toward it"):
		return false
	# The left hand reaches further left, but only the right hand counts.
	if not _reach_edge("0:-1", Vector3(-0.45, 0.0, -0.3), Vector3(-0.30, 0.0, -0.3), -0.30, "right hand, left edge"):
		return false
	_next()
	if not _reach_edge("0:1", Vector3(0.0, 0.0, -0.3), Vector3(0.28, 0.0, -0.3), 0.28, "right hand, right edge"):
		return false
	_next()
	if not _reach_edge("1:1", Vector3(0.0, 0.4, -0.3), Vector3(0.2, 0.22, -0.3), 0.22, "right hand, top edge"):
		return false
	_next()
	if not _reach_edge("1:-1", Vector3(0.0, -0.5, -0.3), Vector3(0.2, -0.30, -0.3), -0.30, "right hand, bottom edge"):
		return false
	_next()

	var profile: UTFKctAccessibilityProfile = _access.call("get_profile")
	if _fail_if(not _near4(profile.limits_for(UTFKctGenericJoint.Id.HAND_RIGHT), Vector4(-0.30, 0.28, -0.30, 0.22)),
			"the right hand's reach is saved (%s)" % profile.limits_for(UTFKctGenericJoint.Id.HAND_RIGHT)):
		return false
	if _fail_if(_screen.call("get_current_hand") != &"left" or not _screen.call("is_at_start"),
			"then the left hand gets its own start square"):
		return false

	_see(Vector3(-0.3, -0.2, -0.3), _square())
	_screen.call("_on_confirm")
	if _fail_if(float(_screen.get("_pause_left")) > 0.0, "the right hand started the left hand's calibration"):
		return false
	_see(_square(), Vector3(0.3, -0.2, -0.3))
	_screen.call("_on_confirm")
	_next()
	if not _reach_edge("0:-1", Vector3(-0.36, 0.0, -0.3), Vector3(-0.5, 0.0, -0.3), -0.36, "left hand, left edge"):
		return false
	_next()
	# Across the body the left hand reaches less far right; that is its own range.
	if not _reach_edge("0:1", Vector3(0.12, 0.0, -0.3), Vector3(0.5, 0.0, -0.3), 0.12, "left hand, right edge"):
		return false
	_next()
	if not _reach_edge("1:1", Vector3(-0.2, 0.18, -0.3), Vector3(0.0, 0.5, -0.3), 0.18, "left hand, top edge"):
		return false
	_next()
	if not _reach_edge("1:-1", Vector3(-0.2, -0.26, -0.3), Vector3(0.0, -0.5, -0.3), -0.26, "left hand, bottom edge"):
		return false
	_next()

	profile = _access.call("get_profile")
	if _fail_if(not profile.left_hand_calibrated
			or not _near4(profile.limits_for(UTFKctGenericJoint.Id.HAND_LEFT), Vector4(-0.36, 0.12, -0.26, 0.18)),
			"the left hand's own reach is saved (%s)" % profile.left_hand_limits):
		return false
	if _fail_if(not _near4(profile.limits_for(UTFKctGenericJoint.Id.HAND_RIGHT), Vector4(-0.30, 0.28, -0.30, 0.22)),
			"and the right hand's reach is kept"):
		return false
	var body := _see(Vector3(0.12, 0.18, -0.3), Vector3(0.28, 0.22, -0.3))
	if _fail_if(profile.normalize_joint(body, UTFKctGenericJoint.Id.HAND_LEFT).distance_to(Vector2.ONE) > 0.001
			or profile.normalize_joint(body, UTFKctGenericJoint.Id.HAND_RIGHT).distance_to(Vector2.ONE) > 0.001,
			"each hand reaches the top right corner at its own limit"):
		return false
	if _fail_if(_finished != [false], "finishing both hands emits finished(false) once (%s)" % [_finished]):
		return false
	var saved := UTFKctProfileStore.read(SCRATCH_PROFILE)
	if _fail_if(not saved.left_hand_calibrated or not _near4(saved.left_hand_limits, Vector4(-0.36, 0.12, -0.26, 0.18)),
			"the left hand's reach is on disk"):
		return false
	_close()
	return true


func _one_hand_mode_calibrates_that_hand() -> bool:
	var profile := UTFKctAccessibilityProfile.new()
	profile.hand_use = UTFKctAccessibilityProfile.HandUse.LEFT
	_access.call("set_profile", profile)
	_open()
	var hands: Array = _screen.get("_hands")
	if _fail_if(hands.size() != 1 or hands[0] != &"left", "left only: only the left hand is calibrated (%s)" % [hands]):
		return false
	_see(_square(), Vector3(0.3, -0.2, -0.3))
	_screen.call("_on_confirm")
	_next()
	for edge: Array in [["0:-1", -0.3], ["0:1", 0.2], ["1:1", 0.2], ["1:-1", -0.25]]:
		var step: Dictionary = _constant("STEPS")[int(_screen.get("_step_index"))]
		var axis := int(step["axis"])
		var value := float(edge[1])
		var left := Vector3(value, -0.06, -0.3) if axis == 0 else Vector3(0.0, value, -0.3)
		if not _reach_edge(str(edge[0]), left, Vector3(0.5, -0.5, -0.3), value, "left only, edge " + str(edge[0])):
			return false
		_next()
	if _fail_if(_finished != [false], "one hand finishes the calibration"):
		return false
	var limits: Vector4 = (_access.call("get_profile") as UTFKctAccessibilityProfile).limits_for(UTFKctGenericJoint.Id.HAND_LEFT)
	if _fail_if(not _near4(limits, Vector4(-0.3, 0.2, -0.25, 0.2)), "the left hand's reach is set (%s)" % limits):
		return false
	_close()
	_access.call("set_profile", UTFKctAccessibilityProfile.new())
	return true


## The screen's own frames and its real UTFKctDwellDetector: a hand passing
## through the square does not start, a hand held there does.
func _start_square_needs_a_hold() -> bool:
	_open()
	for i in 40:
		var x := -0.3 + 0.6 * float(i) / 40.0
		_observe(Vector3(-0.3, -0.25, -0.3), Vector3(x, -0.06, -0.3))
		_screen.call("_process", 0.05)
	if _fail_if(not _screen.call("is_at_start") or float(_screen.get("_pause_left")) > 0.0,
			"a hand sweeping through the square started calibration"):
		return false
	var started := false
	for i in 120:
		_observe(Vector3(-0.3, -0.25, -0.3), _square())
		_screen.call("_process", 0.05)
		if float(_screen.get("_pause_left")) > 0.0:
			started = true
			break
	if _fail_if(not started, "holding still in the square never started calibration"):
		return false
	_close()
	return true


## A shoulder-relative hand offset at the start square's centre.
func _square() -> Vector3:
	var centre: Vector2 = _constant("START_CENTRE")
	var span: float = 0.8
	return Vector3((centre.x - 0.5) * span, (centre.y - 0.5) * span, -0.3)


func _constant(name: String) -> Variant:
	return (load("res://addons/utfpr_kinect/ui/calibration_ui.gd") as GDScript).get_script_constant_map()[name]


func _reach_edge(key: String, left: Vector3, right: Vector3, expected: float, what: String) -> bool:
	_see(left, right)
	_rearm()
	_screen.call("_on_confirm")
	return _captured_near(key, expected, what)


func _open() -> void:
	_finished.clear()
	_screen = (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
	root.add_child(_screen)
	_screen.connect(&"finished", func(skipped: bool) -> void: _finished.append(skipped))
	_screen.set("_tracked", true)


func _close() -> void:
	_access.call("cancel_calibration")
	_screen.free()
	_screen = null


## Skips the "got it" pause.
func _next() -> void:
	_screen.set("_pause_left", 0.0)
	_screen.call("_advance_step")


func _rearm() -> void:
	var sample: Dictionary = _screen.call("_current_sample")
	if bool(sample["ok"]):
		_screen.call("_try_rearm", sample["offset"])


func _observe(left: Vector3, right: Vector3) -> void:
	_see(left, right)


## Shows UTFKctAccessibilityManager a body with both hands at these shoulder-relative
## offsets, the way UTFKctInputManager does every frame.
func _see(left: Vector3, right: Vector3) -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + left, tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + right, tracked))
	_access.call("observe_hands", state)
	return state


func _has(key: String) -> bool:
	return (_access.call("get_captured_extremes") as Dictionary).has(key)


func _near4(a: Vector4, b: Vector4) -> bool:
	return (a - b).length() < 0.002


func _captured_near(key: String, expected: float, what: String) -> bool:
	var captured: Dictionary = _access.call("get_captured_extremes")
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


func _restore() -> void:
	_access.call("set_profile", _saved_profile)
	ProjectSettings.set_setting(PROFILE_SETTING, _saved_path)
	if FileAccess.file_exists(SCRATCH_PROFILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH_PROFILE))


func _abort() -> void:
	if _screen != null:
		_access.call("cancel_calibration")
		_screen.free()
		_screen = null
	_restore()
	quit(1)
