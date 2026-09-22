## Turns normalized cursor movement into discrete left/right swipe events.
##
## The input is already calibrated and body relative, so a small flick from a
## seated player with 10 cm of reach clears exactly the same threshold as a big
## arm sweep. A swipe is one event: it never scales by speed or distance, and
## whatever receives it decides how far anything moves.
class_name SwipeDetector
extends Node

signal swiped(direction: int)

@export var cooldown: float = 0.6

## Ignore a sideways component that is really part of a vertical reach.
const VERTICAL_REJECT_RATIO: float = 1.2

var _threshold: float = 0.18
var _max_duration: float = 1.2

var _origin: Vector2 = Vector2.ZERO
var _origin_age: float = 0.0
var _has_origin: bool = false
var _cooldown_left: float = 0.0


func _ready() -> void:
	_refresh_thresholds()
	AccessibilityManager.profile_changed.connect(_on_profile_changed)


func _on_profile_changed(_profile: AccessibilityProfile) -> void:
	_refresh_thresholds()


func _refresh_thresholds() -> void:
	_threshold = maxf(0.02, AccessibilityManager.get_swipe_threshold())
	_max_duration = maxf(0.05, AccessibilityManager.get_swipe_max_duration())


func feed(normalized: Vector2, delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left -= delta
		# Keep the window pinned to the present while the cooldown runs, so the
		# hand returning to rest cannot be read as a second swipe.
		_origin = normalized
		_origin_age = 0.0
		_has_origin = true
		return

	if not _has_origin:
		_origin = normalized
		_origin_age = 0.0
		_has_origin = true
		return

	_origin_age += delta
	var travel := normalized - _origin

	if absf(travel.x) >= _threshold and absf(travel.x) >= absf(travel.y) * VERTICAL_REJECT_RATIO:
		var direction := -1 if travel.x < 0.0 else 1
		_cooldown_left = maxf(0.0, cooldown)
		_origin = normalized
		_origin_age = 0.0
		swiped.emit(direction)
		return

	# The window expired without a swipe, or the hand doubled back. Either way
	# start measuring again from where the hand is now.
	if _origin_age > _max_duration:
		_origin = normalized
		_origin_age = 0.0


## Drop any candidate gesture and any running cooldown.
func reset() -> void:
	_has_origin = false
	_origin_age = 0.0
	_cooldown_left = 0.0


func get_threshold() -> float:
	return _threshold


func is_in_cooldown() -> bool:
	return _cooldown_left > 0.0
