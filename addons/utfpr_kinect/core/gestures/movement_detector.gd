## Frame to frame movement of the normalized cursor, with the player's dead zone
## applied and their sensitivity multiplied in.
##
## For aiming that reads movement rather than position, so the player never
## has to hold an absolute pose. UTFKctInputManager feeds it the primary hand's
## cursor every tracked frame; nothing in the game listens to it today.
class_name UTFKctMovementDetector
extends Node

signal moved(normalized_delta: Vector2)

var horizontal_direction: int = 0
var vertical_direction: int = 0
var normalized_delta: Vector2 = Vector2.ZERO

var _dead_zone: float = 0.02
var _sensitivity: float = 1.0
var _last: Vector2 = Vector2.ZERO
var _has_last: bool = false


func _ready() -> void:
	_refresh_settings()
	UTFKctAccessibilityManager.profile_changed.connect(_on_profile_changed)


func _on_profile_changed(_profile: UTFKctAccessibilityProfile) -> void:
	_refresh_settings()


func _refresh_settings() -> void:
	_dead_zone = maxf(0.0, UTFKctAccessibilityManager.get_dead_zone())
	_sensitivity = maxf(0.01, UTFKctAccessibilityManager.get_movement_sensitivity())


@warning_ignore("unused_parameter")
func feed(normalized: Vector2, delta: float) -> void:
	if not _has_last:
		_last = normalized
		_has_last = true
		_clear()
		return

	var raw := normalized - _last
	_last = normalized

	if raw.length() < _dead_zone:
		_clear()
		return

	normalized_delta = raw * _sensitivity
	horizontal_direction = signi(int(signf(normalized_delta.x))) if absf(raw.x) >= _dead_zone else 0
	vertical_direction = signi(int(signf(normalized_delta.y))) if absf(raw.y) >= _dead_zone else 0
	moved.emit(normalized_delta)


func reset() -> void:
	_has_last = false
	_clear()


func _clear() -> void:
	normalized_delta = Vector2.ZERO
	horizontal_direction = 0
	vertical_direction = 0
