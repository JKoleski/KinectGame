## Owns the player's profile and the one place metres become a 0..1 cursor.
##
## Normalization is body relative, never sensor absolute. The limits come from
## the player's own demonstrated range, which is why a 10 cm reach and an 80 cm
## reach both map to the full 0..1 span, and why the result is identical across
## sensor generations.
extends Node

signal profile_changed(profile: AccessibilityProfile)
signal calibration_completed(profile: AccessibilityProfile)

const AXIS_HORIZONTAL: int = 0
const AXIS_VERTICAL: int = 1
const EDGE_MIN: int = -1
const EDGE_MAX: int = 1

## How long a hand's last TRACKED offset stays usable for calibration after the
## hand drops to INFERRED or out of view. One flickering frame keeps the frozen
## value instead of jumping to the other hand.
const CALIBRATION_GRACE_MS: int = 600

## A horizontal edge falls back to the other hand only when the named hand has
## not been TRACKED for this long, so a player with one arm can still finish.
## Far longer than any flicker, so a two-handed player never gets the swap.
const CALIBRATION_ABSENT_MS: int = 3000

## On an up or down step, the hand already chosen keeps the step until the other
## hand is this many metres further along. Two hands held at almost the same
## height would otherwise trade the step frame by frame.
const CALIBRATION_SWITCH_METRES: float = 0.025

## Smallest demonstrated range we will accept, in metres. A player who barely
## moved during calibration would otherwise end up with a cursor that crosses
## the screen on a twitch.
const MINIMUM_SPAN: float = 0.06

var _profile: AccessibilityProfile = AccessibilityProfile.new()
## The most recent state seen by [method normalize_hand]. Calibration samples
## from here, which is how this manager captures extremes without ever reaching
## back down to the adapter layer.
var _last_state: PlayerInputState = null
var _last_offset: Vector3 = Vector3.ZERO
var _last_normalized: Vector2 = Vector2(0.5, 0.5)
## Per hand (&"left", &"right"): last TRACKED offset from the shoulder centre,
## when it was seen, and whether it is TRACKED in the latest state.
var _hand_offsets: Dictionary = {}
var _hand_seen_ms: Dictionary = {}
var _hand_tracked_now: Dictionary = {}
## Calibration step key ("axis:edge") -> the hand that step last read. Makes
## the choice between two near-equal hands sticky.
var _sample_hand: Dictionary = {}

var _calibrating_axis: int = -1
var _captured: Dictionary = {}
## True once the player edits smoothing themselves, after which a device default
## must not quietly overwrite their choice.
var _smoothing_is_player_choice: bool = false


func get_profile() -> AccessibilityProfile:
	return _profile


## Replaces the whole profile, for example with one loaded from disk at boot.
func set_profile(profile: AccessibilityProfile) -> void:
	if profile == null:
		return
	_profile = profile
	profile_changed.emit(_profile)


## Metres to a 0..1 cursor, measured from the player's own shoulder centre.
## [param hand_id] picks the joint; -1 means the right hand while it is usable,
## else the left. Also records both hands for calibration, so InputManager
## calls this once per frame.
func normalize_hand(state: PlayerInputState, hand_id: int = -1) -> Vector2:
	_observe(state)
	if state == null or not state.player_tracked:
		return _last_normalized
	var hand: JointData = null
	if GenericJoint.is_hand(hand_id):
		hand = state.get_joint(hand_id)
	else:
		hand = state.best_hand(GenericJoint.Id.HAND_RIGHT, true)
	if hand == null or not hand.is_usable():
		return _last_normalized

	var rel := hand.position - state.shoulder_center()
	_last_offset = rel
	var nx := inverse_lerp(_profile.left_limit, _profile.right_limit, rel.x)
	var ny := inverse_lerp(_profile.down_limit, _profile.up_limit, rel.y)
	_last_normalized = Vector2(clampf(nx, 0.0, 1.0), clampf(ny, 0.0, 1.0))
	return _last_normalized


## Remember where each hand is, TRACKED samples only.
func _observe(state: PlayerInputState) -> void:
	_last_state = state
	var now := Time.get_ticks_msec()
	for entry in [[&"left", GenericJoint.Id.HAND_LEFT], [&"right", GenericJoint.Id.HAND_RIGHT]]:
		var key: StringName = entry[0]
		var joint: JointData = null
		if state != null and state.player_tracked:
			joint = state.get_joint(int(entry[1]))
		var tracked := joint != null and joint.tracking == GenericJoint.Tracking.TRACKED
		_hand_tracked_now[key] = tracked
		if tracked:
			_hand_offsets[key] = joint.position - state.shoulder_center()
			_hand_seen_ms[key] = now


## Map one named hand through the calibrated range. InputManager builds each
## hand's cursor from this; an absent joint returns (-1, -1).
func normalize_joint(state: PlayerInputState, id: int) -> Vector2:
	if state == null or not state.player_tracked:
		return Vector2(-1.0, -1.0)
	var hand := state.get_joint(id)
	if hand == null or not hand.is_usable():
		return Vector2(-1.0, -1.0)
	var rel := hand.position - state.shoulder_center()
	return Vector2(
		clampf(inverse_lerp(_profile.left_limit, _profile.right_limit, rel.x), 0.0, 1.0),
		clampf(inverse_lerp(_profile.down_limit, _profile.up_limit, rel.y), 0.0, 1.0)
	)


func get_dwell_duration() -> float:
	return _profile.dwell_duration


## Normalized units, not metres.
func get_swipe_threshold() -> float:
	return _profile.swipe_threshold


func get_swipe_max_duration() -> float:
	return _profile.swipe_max_duration


func get_movement_sensitivity() -> float:
	return _profile.movement_sensitivity


func get_smoothing() -> float:
	return clampf(_profile.input_smoothing, 0.0, 0.95)


func get_dead_zone() -> float:
	return _profile.dead_zone


func is_reduced_motion() -> bool:
	return _profile.reduced_motion


func is_seated_mode() -> bool:
	return _profile.seated_mode


# --- Calibration -------------------------------------------------------------


## Start capturing one axis. 0 horizontal, 1 vertical.
func begin_calibration(axis: int) -> void:
	if axis != AXIS_HORIZONTAL and axis != AXIS_VERTICAL:
		push_warning("AccessibilityManager: unknown calibration axis %d" % axis)
		return
	_calibrating_axis = axis
	_captured.erase(_key(axis, EDGE_MIN))
	_captured.erase(_key(axis, EDGE_MAX))
	_sample_hand.erase(_key(axis, EDGE_MIN))
	_sample_hand.erase(_key(axis, EDGE_MAX))


func is_calibrating() -> bool:
	return _calibrating_axis >= 0


func get_calibrating_axis() -> int:
	return _calibrating_axis


## Store one end of one axis. edge -1 is the minimum (left, or down), +1 the
## maximum (right, or up). The sample comes from [method calibration_sample]:
## the left hand for the left edge, the right hand for the right edge, and the
## higher or lower of the two hands for up and down. Returns false, recording
## nothing, when the hand that step needs has not been seen recently.
func record_calibration_extreme(axis: int, edge: int) -> bool:
	if axis != AXIS_HORIZONTAL and axis != AXIS_VERTICAL:
		push_warning("AccessibilityManager: unknown calibration axis %d" % axis)
		return false
	if edge != EDGE_MIN and edge != EDGE_MAX:
		push_warning("AccessibilityManager: unknown calibration edge %d" % edge)
		return false
	var sample := calibration_sample(axis, edge)
	if not bool(sample["ok"]):
		return false
	var offset: Vector3 = sample["offset"]
	_captured[_key(axis, edge)] = offset.x if axis == AXIS_HORIZONTAL else offset.y
	return true


## The hand position one calibration step reads, as
## {ok, tracked, hand, offset}. Left edge: the left hand. Right edge: the right
## hand. If the named hand for a side edge has been out of view for
## CALIBRATION_ABSENT_MS, the other hand stands in, so one arm is enough.
##
## Up and down: whichever hand is higher (up) or lower (down), so both hands
## take part and a player who can lift only one still finishes. TRACKED hands
## are compared first; a frozen hand only counts when no hand is TRACKED, so a
## hand the sensor lost can never stall the step. The chosen hand is sticky and
## gives way only when the other is CALIBRATION_SWITCH_METRES further along.
##
## A hand that stops being TRACKED keeps its last offset for
## CALIBRATION_GRACE_MS; [code]tracked[/code] is false meanwhile, so a hold
## cannot complete on it.
func calibration_sample(axis: int, edge: int) -> Dictionary:
	var candidates: Array[StringName] = []
	var now := Time.get_ticks_msec()
	if axis == AXIS_HORIZONTAL:
		var named: StringName = &"left" if edge == EDGE_MIN else &"right"
		var other: StringName = &"right" if edge == EDGE_MIN else &"left"
		var absent := not _hand_seen_ms.has(named) \
				or now - int(_hand_seen_ms[named]) > CALIBRATION_ABSENT_MS
		candidates.append(other if absent else named)
	else:
		candidates.append_array([&"left", &"right"])

	var fresh: Array[StringName] = []
	var live: Array[StringName] = []
	for key in candidates:
		if not _hand_seen_ms.has(key) or now - int(_hand_seen_ms[key]) > CALIBRATION_GRACE_MS:
			continue
		fresh.append(key)
		if bool(_hand_tracked_now.get(key, false)):
			live.append(key)
	var pool := live if not live.is_empty() else fresh
	if pool.is_empty():
		return {"ok": false, "tracked": false, "hand": &"", "offset": Vector3.ZERO}

	var step := _key(axis, edge)
	var best: StringName = pool[0]
	for key in pool:
		if _reach(key, axis, edge) > _reach(best, axis, edge):
			best = key
	var kept: StringName = _sample_hand.get(step, &"")
	if kept != best and kept in pool \
			and _reach(best, axis, edge) - _reach(kept, axis, edge) < CALIBRATION_SWITCH_METRES:
		best = kept
	_sample_hand[step] = best
	return {
		"ok": true,
		"tracked": bool(_hand_tracked_now.get(best, false)),
		"hand": best,
		"offset": _hand_offsets[best],
	}


## How far a hand is along one calibration edge, in metres: larger is further.
func _reach(hand: StringName, axis: int, edge: int) -> float:
	var offset: Vector3 = _hand_offsets[hand]
	return (offset.x if axis == AXIS_HORIZONTAL else offset.y) * float(edge)


## A hand's last TRACKED offset from the shoulder centre, in metres, for the
## calibration screen to draw. Vector3.ZERO before the hand was ever seen.
func get_hand_offset(hand: StringName) -> Vector3:
	return _hand_offsets.get(hand, Vector3.ZERO)


## True when the hand is TRACKED in the latest observed state.
func is_hand_offset_live(hand: StringName) -> bool:
	return bool(_hand_tracked_now.get(hand, false))


## Apply everything captured so far, widening any range that came out too small
## to be usable, then announce the result.
func finish_calibration() -> void:
	_calibrating_axis = -1

	var horizontal := _resolve_axis(AXIS_HORIZONTAL, _profile.left_limit, _profile.right_limit)
	_profile.left_limit = horizontal.x
	_profile.right_limit = horizontal.y

	var vertical := _resolve_axis(AXIS_VERTICAL, _profile.down_limit, _profile.up_limit)
	_profile.down_limit = vertical.x
	_profile.up_limit = vertical.y

	_captured.clear()
	profile_changed.emit(_profile)
	calibration_completed.emit(_profile)


## Throw away anything captured and leave the profile alone.
func cancel_calibration() -> void:
	_calibrating_axis = -1
	_captured.clear()


## The primary hand right now, in metres relative to the shoulder centre. The
## debug overlay reads this; calibration reads calibration_sample() instead. It is metres, not a joint, so
## nothing above this layer has to know what a joint is.
func get_calibration_offset() -> Vector3:
	return _last_offset


## What has been captured so far this calibration run, for the UI to show
## progress. Keys are "0:-1" style axis and edge pairs.
func get_captured_extremes() -> Dictionary:
	return _captured.duplicate()


# --- Device compensation -----------------------------------------------------


## Called when the active input source changes. The dictionary is opaque here:
## this manager reads comfort settings out of it and never asks what produced it.
func apply_device_defaults(info: Dictionary) -> void:
	if info.is_empty():
		return
	var changed := false

	if not _smoothing_is_player_choice and info.has("smoothing_default"):
		var smoothing: Variant = info["smoothing_default"]
		if typeof(smoothing) == TYPE_FLOAT or typeof(smoothing) == TYPE_INT:
			var value := clampf(float(smoothing), 0.0, 0.9)
			if not is_equal_approx(value, _profile.input_smoothing):
				_profile.input_smoothing = value
				changed = true

	if info.has("seated"):
		var seated: Variant = info["seated"]
		if typeof(seated) == TYPE_BOOL and bool(seated) != _profile.seated_mode:
			_profile.seated_mode = bool(seated)
			changed = true

	if changed:
		profile_changed.emit(_profile)


## Mark smoothing as something the player chose, so device defaults stop
## touching it.
func set_player_smoothing(value: float) -> void:
	_smoothing_is_player_choice = true
	_profile.input_smoothing = clampf(value, 0.0, 0.9)
	profile_changed.emit(_profile)


# --- Internals ---------------------------------------------------------------


func _key(axis: int, edge: int) -> String:
	return "%d:%d" % [axis, edge]


## Returns Vector2(minimum, maximum) for one axis, falling back to whatever the
## profile already had for an end the player never demonstrated.
func _resolve_axis(axis: int, current_min: float, current_max: float) -> Vector2:
	var low := float(_captured.get(_key(axis, EDGE_MIN), current_min))
	var high := float(_captured.get(_key(axis, EDGE_MAX), current_max))

	if low > high:
		var swap := low
		low = high
		high = swap

	var span := high - low
	if span < MINIMUM_SPAN:
		# Widen around the middle of what the player showed us. This makes the
		# cursor less sensitive, not more, which is the safe direction.
		var centre := (low + high) * 0.5
		low = centre - MINIMUM_SPAN * 0.5
		high = centre + MINIMUM_SPAN * 0.5

	return Vector2(low, high)
