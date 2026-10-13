## Cross-boundary check: does the game's Kinect adapter actually understand the
## packets a real bridge process emits?
##
## Every other test fakes one side of this seam. This one does not: start a real
## SimBridge first, then run
##
##     godot --headless --path . --script res://addons/utfpr_kinect/tests/test_bridge_integration.gd
##
## Pass the generation the bridge is announcing, default kinect_v1:
##
##     godot --headless --path . --script res://addons/utfpr_kinect/tests/test_bridge_integration.gd -- kinect_v2
##
## Exits 0 on success, 1 on failure, 2 when no bridge was heard at all.
extends SceneTree

const TIMEOUT_SECONDS: float = 6.0

var _expected_dev: StringName = &"kinect_v1"
var _v1: UTFKctInputAdapter
var _v2: UTFKctInputAdapter
var _elapsed: float = 0.0
var _saw_hello: bool = false
var _saw_tracked: bool = false
var _device_info: Dictionary = {}
var _joint_names: Array = []
var _failures: Array[String] = []
var _checks: Array[String] = []


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("kinect_"):
			_expected_dev = StringName(arg)

	print("Listening for a bridge announcing '%s' ..." % _expected_dev)

	var adapters := UTFKctInputAdapter.create_all()
	for adapter: UTFKctInputAdapter in adapters:
		match adapter.get_source_id():
			&"kinect_v1":
				_v1 = adapter
			&"kinect_v2":
				_v2 = adapter

	if _v1 == null or _v2 == null:
		_fail("both sensor adapters were built")
		_report()
		return

	# Both must come up even though only one socket can be bound.
	if not _v1.initialize():
		_fail("kinect_v1 adapter initialized")
	if not _v2.initialize():
		_fail("kinect_v2 adapter initialized")


func _process(delta: float) -> bool:
	_elapsed += delta
	if _v1 == null or _v2 == null:
		return true

	_v1.poll(delta)
	_v2.poll(delta)

	var active: UTFKctInputAdapter = _v1 if _expected_dev == &"kinect_v1" else _v2
	var other: UTFKctInputAdapter = _v2 if _expected_dev == &"kinect_v1" else _v1

	var info: Dictionary = active.get_device_info()
	if not _saw_hello and not info.is_empty():
		_saw_hello = true
		_device_info = info.duplicate(true)
		print("  heard hello: %s" % info)

	if active.is_available():
		var state: UTFKctPlayerInputState = active.get_player_state()
		if state != null and state.player_tracked:
			if not _saw_tracked:
				_saw_tracked = true
				for key: int in state.joints.keys():
					_joint_names.append(UTFKctGenericJoint.wire_from_id(key))
				_joint_names.sort()
				print("  first tracked body after %.2fs" % _elapsed)

			_check(state.source_id == _expected_dev,
				"state is stamped '%s'" % _expected_dev)
			_check(not other.is_available(),
				"the other generation's adapter stays unavailable")
			_check(active.get_priority() > 0,
				"a sensor outranks the mouse/keyboard fallback")
			_evaluate_state(state)
			_report()
			return true

	if _elapsed > TIMEOUT_SECONDS:
		if not _saw_hello:
			printerr("No bridge heard in %.0fs. Start SimBridge first." % TIMEOUT_SECONDS)
			quit(2)
			return true
		_fail("a tracked body arrived within %.0fs" % TIMEOUT_SECONDS)
		_report()
		return true

	return false


func _evaluate_state(state: UTFKctPlayerInputState) -> void:
	_check(_saw_hello, "the bridge announced itself before any body arrived")

	# The protocol's eleven generic joints, and nothing outside them.
	var expected := ["elbow_left", "elbow_right", "hand_left", "hand_right",
		"head", "hip_center", "shoulder_left", "shoulder_right", "torso",
		"wrist_left", "wrist_right"]
	_check(_joint_names == expected,
		"all eleven generic joints arrived and nothing else (got %d)" % _joint_names.size())

	# The values have to be plausible metres, not parse garbage.
	var head: UTFKctJointData = state.get_joint(UTFKctGenericJoint.Id.HEAD)
	_check(head != null and head.is_usable(), "the head joint is usable")
	if head != null:
		_check(head.position.z > 0.3 and head.position.z < 6.0,
			"head depth %.2f m is a believable distance" % head.position.z)
		_check(head.position.y > 0.2,
			"head sits above the shoulder-centre origin (%.2f m)" % head.position.y)

	var centre: Vector3 = state.shoulder_center()
	_check(centre.length() > 0.0, "a shoulder centre could be derived")

	var hand: UTFKctJointData = state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	if hand == null or not hand.is_usable():
		hand = state.get_joint(UTFKctGenericJoint.Id.HAND_LEFT)
	_check(hand != null and hand.is_usable(), "a usable hand was selected")

	# The whole point of the abstraction: a normalized cursor comes out the far
	# end, from a real datagram, with no gameplay code touching a joint.
	# Autoload names do not resolve at compile time inside a --script main loop,
	# so reach it through the tree instead.
	var access: Node = root.get_node_or_null("/root/UTFKctAccessibilityManager")
	_check(access != null, "UTFKctAccessibilityManager is reachable")
	if access != null:
		access.observe_hands(state)
		var normalized: Vector2 = access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_RIGHT)
		if normalized.x < 0.0:
			normalized = access.normalize_joint(state, UTFKctGenericJoint.Id.HAND_LEFT)
		_check(normalized.x >= 0.0 and normalized.x <= 1.0
				and normalized.y >= 0.0 and normalized.y <= 1.0,
			"normalized cursor %s is inside 0..1" % normalized)

	# Device compensation should differ by generation, and match the hello.
	if _expected_dev == &"kinect_v1":
		_check(is_equal_approx(_v1.get_smoothing_default(), 0.35),
			"v1 asks for heavier smoothing")
		_check(is_equal_approx(_v1.get_min_player_distance(), 0.8),
			"v1 declares the longer minimum distance")
	else:
		_check(is_equal_approx(_v2.get_smoothing_default(), 0.20),
			"v2 asks for lighter smoothing")
		_check(is_equal_approx(_v2.get_min_player_distance(), 0.5),
			"v2 declares the shorter minimum distance")

	if _device_info.has("dev"):
		_check(StringName(_device_info["dev"]) == _expected_dev,
			"hello's dev field agrees with the adapter that claimed it")


func _check(ok: bool, what: String) -> void:
	if ok:
		_checks.append("    ok    %s" % what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures.append(what)
	_checks.append("    FAIL  %s" % what)


func _report() -> void:
	for line: String in _checks:
		print(line)
	if _v1 != null:
		_v1.shutdown()
	if _v2 != null:
		_v2.shutdown()
	print("")
	print("=== %d passed, %d failed ===" % [_checks.size() - _failures.size(), _failures.size()])
	quit(1 if _failures.size() > 0 else 0)
