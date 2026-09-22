## Hold the hand still to select. This replaces grabbing, clicking and closed
## hands everywhere in the game, because it works on every sensor generation and
## it works for a player who cannot close a hand.
##
## Two behaviours matter more than the timer. Drift up to [member
## cancel_tolerance] does not slow the fill at all, so a tremor costs nothing.
## Past that, progress drains instead of snapping to zero, so a hand that slips
## out for a moment does not throw away a second of held effort.
class_name DwellDetector
extends Node

signal dwell_started()
signal dwell_progress_changed(progress: float)
signal dwell_completed()
signal dwell_cancelled()

## Normalized units of drift allowed before progress starts draining.
@export var cancel_tolerance: float = 0.12

## Progress drains this many times faster than it fills. Fast enough that
## leaving a target reads as leaving, slow enough to survive a slip.
const DECAY_RATE_MULTIPLIER: float = 1.5
## While filling, the anchor creeps toward the hand at this fraction per second,
## so a slow steady drift is forgiven but a quick slip is not.
const ANCHOR_FOLLOW_PER_SECOND: float = 0.35
const PROGRESS_EPSILON: float = 0.002
## Progress is accumulated a frame at a time, so the frame that lands exactly on
## the duration can come out a hair under 1.0. Completing a dwell that is short
## by a millionth of a second is right; making the player hold an extra frame is
## not.
const COMPLETION_EPSILON: float = 0.0001

## 0 means take the duration from the player's profile.
var duration_override: float = 0.0
var progress: float = 0.0

var _duration: float = 1.4
var _anchor: Vector2 = Vector2.ZERO
var _active: bool = false
var _completed: bool = false
var _reported_progress: float = 0.0


func _ready() -> void:
	_refresh_duration()
	AccessibilityManager.profile_changed.connect(_on_profile_changed)


func _on_profile_changed(_profile: AccessibilityProfile) -> void:
	_refresh_duration()


func _refresh_duration() -> void:
	_duration = maxf(0.1, AccessibilityManager.get_dwell_duration())


func effective_duration() -> float:
	return duration_override if duration_override > 0.0 else _duration


func feed(inside: bool, normalized: Vector2, delta: float) -> void:
	if _completed:
		return

	if not _active:
		if not inside:
			return
		_active = true
		progress = 0.0
		_reported_progress = 0.0
		_anchor = normalized
		dwell_started.emit()
		_report_progress()
		return

	var duration := effective_duration()
	var drift := _anchor.distance_to(normalized)
	var holding := inside and drift <= cancel_tolerance

	if holding:
		progress += delta / duration
		_anchor = _anchor.lerp(normalized, clampf(ANCHOR_FOLLOW_PER_SECOND * delta, 0.0, 1.0))
	else:
		progress -= (delta / duration) * DECAY_RATE_MULTIPLIER

	if progress <= 0.0:
		progress = 0.0
		_report_progress()
		_active = false
		dwell_cancelled.emit()
		return

	if progress >= 1.0 - COMPLETION_EPSILON:
		progress = 1.0
		_report_progress()
		_active = false
		_completed = true
		dwell_completed.emit()
		return

	_report_progress()


## Clears everything without announcing a cancellation. Use when the target goes
## away for a reason that is not the player's doing.
func reset() -> void:
	progress = 0.0
	_reported_progress = 0.0
	_active = false
	_completed = false
	_anchor = Vector2.ZERO


func is_active() -> bool:
	return _active


func is_completed() -> bool:
	return _completed


func _report_progress() -> void:
	if absf(progress - _reported_progress) < PROGRESS_EPSILON and progress > 0.0 and progress < 1.0:
		return
	_reported_progress = progress
	dwell_progress_changed.emit(progress)
