## The fallback that is always registered and always available, so the project
## runs from the editor with no sensor and no bridge process.
##
## It does not shortcut the input pipeline. It synthesises a whole plausible
## upper body in metres and hands that up as an ordinary [UTFKctPlayerInputState], so
## normalization, smoothing, dwell, swipe, lean and every consumer above take
## the identical code path they take with a real sensor. There is no "if mouse"
## branch anywhere above this file, which is the point: what a developer tests
## with a mouse is what a player gets with a sensor.
class_name UTFKctMouseKeyboardAdapter
extends UTFKctInputAdapter

## The reach this synthetic body has, in metres from the shoulder centre. These
## match the default profile limits, so with an uncalibrated profile the mouse
## maps 1:1 onto the full 0..1 cursor span. After calibration the same synthetic
## metres run through the player's own limits, exactly as a real hand would.
const REACH_LEFT: float = UTFKctAccessibilityProfile.DEFAULT_LEFT_LIMIT
const REACH_RIGHT: float = UTFKctAccessibilityProfile.DEFAULT_RIGHT_LIMIT
const REACH_DOWN: float = UTFKctAccessibilityProfile.DEFAULT_DOWN_LIMIT
const REACH_UP: float = UTFKctAccessibilityProfile.DEFAULT_UP_LIMIT

## Synthetic skeleton, metres, sensor camera space.
const SHOULDER_HALF_WIDTH: float = 0.19
const SHOULDER_HEIGHT: float = 0.45
## How far the head sits above the highest point the pointing hand can reach.
## The roster counts a hand as raised at head + join_raise_margin_m, so with
## the head above the whole reach the pointing hand never joins anyone, even
## with the margin at 0. The top strip of the window stays reachable: the
## reach, not the head, sets the cursor span.
const HEAD_CLEARANCE: float = 0.06
const HEAD_HEIGHT: float = SHOULDER_HEIGHT + REACH_UP + HEAD_CLEARANCE
## Holding the join button lifts the idle left hand this far above the head,
## well past the roster's raise margin, so a mouse player joins through the
## same raise_hand rule and hold time as anyone at a sensor.
const RAISED_HAND_ABOVE_HEAD: float = 0.15
## The mouse button that raises the left hand while held.
const RAISE_BUTTON: MouseButton = MOUSE_BUTTON_LEFT
const TORSO_HEIGHT: float = 0.18
const STAND_DISTANCE: float = 2.10
## How far in front of the body the acting hand sits.
const HAND_FORWARD: float = 0.22

## A key press moves the synthetic hand this far sideways over this long, which
## is a real displacement the swipe detector picks up on its own merits. The
## distance is deliberately larger than any plausible calibrated threshold so a
## keyboard swipe still registers for a player with a very wide demonstrated
## range.
const SWIPE_IMPULSE_METRES: float = 0.34
const SWIPE_IMPULSE_SECONDS: float = 0.22

var _normalized: Vector2 = Vector2(0.5, 0.5)
var _impulse_time: float = 0.0
var _impulse_direction: int = 0
var _swipes_fired: int = 0
var _last_viewport_size: Vector2 = Vector2(1920, 1080)
## Set by the test hooks, so a headless run can drive the pointer without a
## window underneath it.
var _pointer_is_overridden: bool = false
## True while RAISE_BUTTON is held: the idle left arm is up above the head.
var _raise_held: bool = false
var _raise_is_overridden: bool = false


func initialize() -> bool:
	return true


func is_available() -> bool:
	return true


func get_priority() -> int:
	return 0


func get_source_id() -> StringName:
	return SOURCE_MOUSE


func is_fallback() -> bool:
	return true


func get_device_info() -> Dictionary:
	return {
		"dev": String(SOURCE_MOUSE),
		"rate": int(Engine.get_frames_per_second()),
		"min_dist": get_min_player_distance(),
		"smoothing_default": get_smoothing_default(),
		"seated": true,
		"synthetic": true,
	}


func get_smoothing_default() -> float:
	# The pointer has no sensor noise, so smoothing only adds lag here.
	return 0.05


func get_min_player_distance() -> float:
	return 0.0


func poll(delta: float) -> void:
	_read_pointer()
	_advance_swipe_impulse(delta)


func get_player_state() -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.source_id = get_source_id()
	state.player_tracked = true
	state.body_id = 1
	state.timestamp_ms = Time.get_ticks_msec()
	_build_body(state)
	return state


## Live counters for the debug overlay.
func get_diagnostics() -> Dictionary:
	return {
		"pointer_normalized": _normalized,
		"viewport": _last_viewport_size,
		"swipe_impulse_active": _impulse_direction != 0,
		"swipes_fired": _swipes_fired,
		"raise_held": _raise_held,
		"synthetic_reach_metres": Vector2(REACH_RIGHT - REACH_LEFT, REACH_UP - REACH_DOWN),
	}


func _read_pointer() -> void:
	if not _raise_is_overridden:
		_raise_held = Input.is_mouse_button_pressed(RAISE_BUTTON)
	if _pointer_is_overridden:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var viewport := tree.root as Viewport
	var size := Vector2(viewport.get_visible_rect().size)
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_last_viewport_size = size
	var pointer := viewport.get_mouse_position()
	# Screen y grows downward, the body-relative up axis grows upward.
	_normalized = Vector2(
		clampf(pointer.x / size.x, 0.0, 1.0),
		clampf(1.0 - (pointer.y / size.y), 0.0, 1.0)
	)


func _advance_swipe_impulse(delta: float) -> void:
	if _impulse_direction != 0:
		_impulse_time += delta
		if _impulse_time >= SWIPE_IMPULSE_SECONDS:
			_impulse_direction = 0
			_impulse_time = 0.0
		return
	if InputMap.has_action(&"debug_swipe_left") and Input.is_action_just_pressed(&"debug_swipe_left"):
		_start_impulse(-1)
	elif InputMap.has_action(&"debug_swipe_right") and Input.is_action_just_pressed(&"debug_swipe_right"):
		_start_impulse(1)


func _start_impulse(direction: int) -> void:
	_impulse_direction = direction
	_impulse_time = 0.0
	_swipes_fired += 1


## Ease out so the hand leaves fast and settles, which is the shape of a real
## flick and what the swipe detector's time window expects.
func _impulse_offset() -> float:
	if _impulse_direction == 0:
		return 0.0
	var t := clampf(_impulse_time / SWIPE_IMPULSE_SECONDS, 0.0, 1.0)
	var eased := sin(t * PI)
	return float(_impulse_direction) * SWIPE_IMPULSE_METRES * eased


## Test hook: drive the synthetic pointer without a window or a mouse.
func set_normalized_for_test(value: Vector2) -> void:
	_pointer_is_overridden = true
	_normalized = Vector2(clampf(value.x, 0.0, 1.0), clampf(value.y, 0.0, 1.0))


## Test hook: hold or release the raise button without a mouse.
func set_raise_held_for_test(held: bool) -> void:
	_raise_is_overridden = true
	_raise_held = held


## True while the raise button is held and the left hand is up.
func is_raise_held() -> bool:
	return _raise_held


## Test hook: fire a keyboard swipe without an input event.
func trigger_swipe_for_test(direction: int) -> void:
	_start_impulse(signi(direction))


func _build_body(state: UTFKctPlayerInputState) -> void:
	var shoulder_left := Vector3(-SHOULDER_HALF_WIDTH, SHOULDER_HEIGHT, STAND_DISTANCE)
	var shoulder_right := Vector3(SHOULDER_HALF_WIDTH, SHOULDER_HEIGHT, STAND_DISTANCE)
	var centre := (shoulder_left + shoulder_right) * 0.5

	var relative := Vector3(
		lerpf(REACH_LEFT, REACH_RIGHT, _normalized.x) + _impulse_offset(),
		lerpf(REACH_DOWN, REACH_UP, _normalized.y),
		-HAND_FORWARD
	)
	var hand := centre + relative
	var idle_hand := centre + Vector3(-SHOULDER_HALF_WIDTH * 0.8, REACH_DOWN, -0.05)
	if _raise_held:
		# Straight up over the left shoulder. UTFKctInputManager reads only the right
		# hand of a mouse body, so this arm never gets a cursor or a press; only
		# the roster's join rule, which reads both hands, sees it.
		idle_hand = Vector3(shoulder_left.x, HEAD_HEIGHT + RAISED_HAND_ABOVE_HEAD, STAND_DISTANCE - 0.05)

	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	state.set_joint(UTFKctGenericJoint.Id.HEAD, UTFKctJointData.create(
		Vector3(0.0, HEAD_HEIGHT, STAND_DISTANCE), tracked))
	state.set_joint(UTFKctGenericJoint.Id.TORSO, UTFKctJointData.create(
		Vector3(0.0, TORSO_HEIGHT, STAND_DISTANCE + 0.02), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HIP_CENTER, UTFKctJointData.create(
		Vector3(0.0, 0.0, STAND_DISTANCE + 0.03), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(shoulder_left, tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(shoulder_right, tracked))

	# The acting arm follows the pointer, the resting arm hangs (or is raised
	# while the join button is held). Which side acts does not matter to
	# anything downstream: the profile decides that.
	_build_arm(state, shoulder_right, hand,
		UTFKctGenericJoint.Id.ELBOW_RIGHT, UTFKctGenericJoint.Id.WRIST_RIGHT, UTFKctGenericJoint.Id.HAND_RIGHT)
	_build_arm(state, shoulder_left, idle_hand,
		UTFKctGenericJoint.Id.ELBOW_LEFT, UTFKctGenericJoint.Id.WRIST_LEFT, UTFKctGenericJoint.Id.HAND_LEFT)


func _build_arm(
	state: UTFKctPlayerInputState,
	shoulder: Vector3,
	hand: Vector3,
	elbow_id: int,
	wrist_id: int,
	hand_id: int
) -> void:
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	# A straight-line arm is enough: nothing in the game reads elbow angles, but
	# leaving the joints out would make a mouse session look like a degraded
	# sensor session, which is a worse lie than an approximate elbow.
	state.set_joint(elbow_id, UTFKctJointData.create(shoulder.lerp(hand, 0.45), tracked))
	state.set_joint(wrist_id, UTFKctJointData.create(shoulder.lerp(hand, 0.88), tracked))
	state.set_joint(hand_id, UTFKctJointData.create(hand, tracked))
