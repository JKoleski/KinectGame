extends SceneTree

const FilterScript = preload("res://addons/utfpr_kinect/core/hand_motion_filter.gd")


func _initialize() -> void:
	var filter = FilterScript.new()
	var position: Vector2 = filter.update(Vector2(0.5, 0.5), 1.0 / 30.0, 0.2)
	assert(position.is_equal_approx(Vector2(0.5, 0.5)))
	var low := 1.0
	var high := 0.0
	for index in range(60):
		var noise := 0.008 if index % 2 == 0 else -0.008
		position = filter.update(Vector2(0.5 + noise, 0.5), 1.0 / 30.0, 0.2)
		if index >= 10:
			low = minf(low, position.x)
			high = maxf(high, position.x)
	assert(high - low < 0.006, "A still hand should not visibly shake")
	position = filter.update(Vector2(0.9, 0.5), 1.0 / 30.0, 0.2)
	assert(position.x > 0.78, "A fast reach should arrive in the first sensor frame")
	filter.reset()
	filter.update(Vector2(0.5, 0.5), 1.0 / 60.0, 0.2)
	low = 1.0
	high = 0.0
	for frame in range(120):
		var noise := 0.008 if (frame / 2) % 2 == 0 else -0.008
		position = filter.update(Vector2(0.5 + noise, 0.5), 1.0 / 60.0, 0.2)
		if frame >= 20:
			low = minf(low, position.x)
			high = maxf(high, position.x)
	assert(high - low < 0.006, "A 30 Hz sensor should stay steady on a 60 Hz display")
	filter.reset()
	filter.update(Vector2(0.5, 0.5), 1.0 / 60.0, 0.75)
	position = filter.update(Vector2(0.9, 0.5), 1.0 / 60.0, 0.75)
	assert(position.x > 0.87, "Strong steadying must not make a sweep late")
	filter.reset()
	position = filter.update(Vector2(0.2, 0.3), 1.0 / 30.0, 0.2)
	assert(position.is_equal_approx(Vector2(0.2, 0.3)), "New tracking should not ease from the last player")
	# The saved profile uses 0.35 steadying. A comfortable, continuous reach at
	# 0.30 normalized units per second must not trail by hundreds of ms.
	filter.reset()
	filter.update(Vector2(0.2, 0.5), 1.0 / 30.0, 0.35)
	for frame in range(1, 46):
		position = filter.update(Vector2(0.2 + float(frame) * 0.01, 0.5), 1.0 / 30.0, 0.35)
	var lag := 0.65 - position.x
	print("Slow reach lag: %.3f normalized (%.0f ms)" % [lag, lag / 0.30 * 1000.0])
	if lag >= 0.03:
		push_error("A steady reach should stay within 100 ms of the hand")
		quit(1)
		return
	filter.reset()
	filter.update(Vector2(0.5, 0.5), 1.0 / 30.0, 0.35)
	low = 1.0
	high = 0.0
	for frame in range(60):
		var noise := 0.009 if frame % 2 == 0 else -0.009
		position = filter.update(Vector2(0.5 + noise, 0.5), 1.0 / 30.0, 0.35)
		if frame >= 10:
			low = minf(low, position.x)
			high = maxf(high, position.x)
	assert(high - low < 0.006, "The saved profile should steady v2-sized tracking noise")
	filter.reset()
	filter.update(Vector2(0.2, 0.5), 1.0 / 30.0, 0.35)
	for frame in range(1, 46):
		var noise := 0.009 if frame % 2 == 0 else -0.009
		position = filter.update(Vector2(0.2 + float(frame) * 0.01 + noise, 0.5), 1.0 / 30.0, 0.35)
	assert(0.65 - position.x < 0.03, "A noisy slow reach should remain responsive")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	filter.reset()
	filter.update(Vector2(0.5, 0.5), 1.0 / 30.0, 0.35)
	var squared_error := 0.0
	for frame in range(300):
		var noise := (rng.randf() * 2.0 - 1.0) * 0.009
		position = filter.update(Vector2(0.5 + noise, 0.5), 1.0 / 30.0, 0.35)
		squared_error += pow(position.x - 0.5, 2.0)
	var jitter_rms := sqrt(squared_error / 300.0)
	print("Rest jitter RMS: %.4f normalized" % jitter_rms)
	assert(jitter_rms < 0.003, "Random sensor noise should stay visually steady")
	filter.reset()
	var trusted := filter.update(Vector2(0.4, 0.5), 1.0 / 30.0, 0.35)
	assert(filter.update(Vector2(0.9, 0.5), 1.0 / 30.0, 0.35,
		UTFKctGenericJoint.Tracking.INFERRED).is_equal_approx(trusted),
		"An inferred hand must not move the trusted cursor")
	filter.reset()
	var torso := filter.update_joint(Vector3(0.0, 1.0, 2.0), 1.0 / 30.0, 0.35)
	assert(torso.is_equal_approx(Vector3(0.0, 1.0, 2.0)))
	torso = filter.update_joint(Vector3(0.2, 1.0, 2.0), 1.0 / 30.0, 0.35)
	assert(torso.x > 0.0 and torso.x < 0.2, "Non-hand joints also receive One Euro filtering")
	call_deferred("_test_inferred_dwell")


func _test_inferred_dwell() -> void:
	var manager := root.get_node(^"UTFKctInputManager")
	var prior_state: UTFKctPlayerInputState = manager._state
	var prior_tracked: bool = manager._tracked
	var prior_owner: StringName = manager.get_hand_owner(&"right")
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.body_id = 71
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT,
		UTFKctJointData.create(Vector3.ZERO, UTFKctGenericJoint.Tracking.TRACKED))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT,
		UTFKctJointData.create(Vector3.ZERO, UTFKctGenericJoint.Tracking.TRACKED))
	manager._state = state
	manager._tracked = true
	manager.set_hand_owner(&"right", &"filter_test")
	manager._feed_gestures(0.1)
	manager._feed_gestures(0.1)
	var before: float = manager.get_hand_dwell_progress(&"right")
	assert(before > 0.0)
	state.get_joint(UTFKctGenericJoint.Id.HAND_LEFT).tracking = UTFKctGenericJoint.Tracking.INFERRED
	state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT).tracking = UTFKctGenericJoint.Tracking.INFERRED
	manager._feed_gestures(0.1)
	assert(manager.get_hand_dwell_progress(&"right") < before,
		"Dwell must drain while only inferred hands are available")
	manager.set_hand_owner(&"right", prior_owner)
	manager._state = prior_state
	manager._tracked = prior_tracked
	print("Hand motion filter and inferred dwell: PASS")
	quit()
