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
func normalize_hand(state: PlayerInputState) -> Vector2:
	_last_state = state
	if state == null or not state.player_tracked:
		return _last_normalized
	var hand := state.best_hand(_profile.preferred_hand, _profile.auto_hand)
	if hand == null:
		return _last_normalized

	var rel := hand.position - state.shoulder_center()
	_last_offset = rel
	var nx := inverse_lerp(_profile.left_limit, _profile.right_limit, rel.x)
	var ny := inverse_lerp(_profile.down_limit, _profile.up_limit, rel.y)
	_last_normalized = Vector2(clampf(nx, 0.0, 1.0), clampf(ny, 0.0, 1.0))
	return _last_normalized


## Map one named hand through the same calibrated range as the primary cursor.
## The slicing activity uses this for two-hand play; an absent joint is omitted.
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


func is_calibrating() -> bool:
	return _calibrating_axis >= 0


func get_calibrating_axis() -> int:
	return _calibrating_axis


## Store where the player's hand is right now as one end of one axis.
## edge -1 is the minimum (left, or down), +1 is the maximum (right, or up).
func record_calibration_extreme(axis: int, edge: int) -> void:
	if axis != AXIS_HORIZONTAL and axis != AXIS_VERTICAL:
		push_warning("AccessibilityManager: unknown calibration axis %d" % axis)
		return
	if edge != EDGE_MIN and edge != EDGE_MAX:
		push_warning("AccessibilityManager: unknown calibration edge %d" % edge)
		return
	var value := _last_offset.x if axis == AXIS_HORIZONTAL else _last_offset.y
	_captured[_key(axis, edge)] = value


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


## The player's hand right now, in metres relative to their shoulder centre.
## Calibration and the debug overlay read this. It is metres, not a joint, so
## nothing above this layer has to know what a joint is.
func get_calibration_offset() -> Vector3:
	return _last_offset


## How wide the currently applied range is on one axis, in metres.
func get_calibration_span(axis: int) -> float:
	if axis == AXIS_HORIZONTAL:
		return _profile.horizontal_span()
	return _profile.vertical_span()


## What has been captured so far this calibration run, for the UI to show
## progress. Keys are "0:-1" style axis and edge pairs.
func get_captured_extremes() -> Dictionary:
	return _captured.duplicate()


func has_captured(axis: int, edge: int) -> bool:
	return _captured.has(_key(axis, edge))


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
