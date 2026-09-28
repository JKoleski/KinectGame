## One Euro filter for a normalized hand position. A fast reach raises the
## cutoff, while a resting hand uses a lower cutoff to suppress sensor noise.
extends RefCounted

const MIN_CUTOFF_HZ := 1.0
const MAX_CUTOFF_HZ := 4.0
const SPEED_CUTOFF_HZ := 1.0
const SPEED_GAIN := 1.1

var _position := Vector2.ZERO
var _speed := Vector2.ZERO
var _initialized := false
var _position_3d := Vector3.ZERO
var _speed_3d := Vector3.ZERO
var _initialized_3d := false


func reset() -> void:
	_initialized = false
	_speed = Vector2.ZERO
	_initialized_3d = false
	_speed_3d = Vector3.ZERO


## Inferred joints are predictions from the sensor, not new measured positions.
## Keep the last trusted result until a tracked sample arrives.
func update(raw: Vector2, delta: float, strength: float,
		tracking: int = GenericJoint.Tracking.TRACKED) -> Vector2:
	if not _initialized:
		_position = raw
		_initialized = true
		return raw
	if tracking != GenericJoint.Tracking.TRACKED:
		return _position
	if strength <= 0.0:
		_position = raw
		_speed = Vector2.ZERO
		return raw
	var dt := maxf(delta, 1.0 / 240.0)
	var derivative := (raw - _position) / dt
	_speed = _speed.lerp(derivative, _alpha(SPEED_CUTOFF_HZ, dt))
	var minimum := lerpf(MAX_CUTOFF_HZ, MIN_CUTOFF_HZ, clampf(strength, 0.0, 1.0))
	var cutoff := minimum + SPEED_GAIN * _speed.length()
	if raw.distance_to(_position) > 0.10:
		cutoff = maxf(cutoff, 1000.0)
	_position = _position.lerp(raw, _alpha(cutoff, dt))
	return _position


func _alpha(cutoff_hz: float, dt: float) -> float:
	return 1.0 / (1.0 + 1.0 / (TAU * cutoff_hz * dt))


## Sensor-space joints are in metres. Scale speed to a typical 25 cm reach so
## their adaptive cutoff matches the normalized cursor's response.
func update_joint(raw: Vector3, delta: float, strength: float) -> Vector3:
	if not _initialized_3d:
		_position_3d = raw
		_initialized_3d = true
		return raw
	if strength <= 0.0:
		_position_3d = raw
		_speed_3d = Vector3.ZERO
		return raw
	var dt := maxf(delta, 1.0 / 240.0)
	var derivative := (raw - _position_3d) / dt
	_speed_3d = _speed_3d.lerp(derivative, _alpha(SPEED_CUTOFF_HZ, dt))
	var minimum := lerpf(MAX_CUTOFF_HZ, MIN_CUTOFF_HZ, clampf(strength, 0.0, 1.0))
	var cutoff := minimum + SPEED_GAIN * _speed_3d.length() / 0.25
	_position_3d = _position_3d.lerp(raw, _alpha(cutoff, dt))
	return _position_3d


func get_joint_position() -> Vector3:
	return _position_3d
