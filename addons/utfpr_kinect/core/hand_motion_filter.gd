## One Euro filter for a normalized hand position. A fast reach raises the
## cutoff, while a resting hand uses a lower cutoff to suppress sensor noise.
extends RefCounted

const MIN_CUTOFF_HZ := 1.0
const MAX_CUTOFF_HZ := 4.0
const SPEED_CUTOFF_HZ := 1.0
const SPEED_GAIN := 1.1
## A normalized cursor that jumps further than this in one sample follows at
## once instead of easing across: the hand really is somewhere else now.
const JUMP_SNAP := 0.10
## Sensor-space joints are in metres. Their speed is divided by a typical
## 25 cm reach so the adaptive cutoff matches the normalized cursor's response.
const JOINT_REACH_METRES := 0.25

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
		tracking: int = UTFKctGenericJoint.Tracking.TRACKED) -> Vector2:
	if not _initialized:
		_position = raw
		_initialized = true
		return raw
	if tracking != UTFKctGenericJoint.Tracking.TRACKED:
		return _position
	if strength <= 0.0:
		_position = raw
		_speed = Vector2.ZERO
		return raw
	var next := _step(_position, _speed, raw, delta, strength, 1.0, JUMP_SNAP)
	_position = next[0]
	_speed = next[1]
	return _position


## The same filter for a sensor-space joint in metres. No jump snap: a joint
## that moves far in one sample is eased like any other.
func update_joint(raw: Vector3, delta: float, strength: float) -> Vector3:
	if not _initialized_3d:
		_position_3d = raw
		_initialized_3d = true
		return raw
	if strength <= 0.0:
		_position_3d = raw
		_speed_3d = Vector3.ZERO
		return raw
	var next := _step(_position_3d, _speed_3d, raw, delta, strength, JOINT_REACH_METRES, 0.0)
	_position_3d = next[0]
	_speed_3d = next[1]
	return _position_3d


func get_joint_position() -> Vector3:
	return _position_3d


## One filter step, shared by the 2D cursor and the 3D joint: Vector2 and
## Vector3 take the same operations. Returns [position, speed]. Speed is divided
## by [param speed_scale] before it raises the cutoff; a jump longer than
## [param snap] follows at once (0 never snaps).
static func _step(position: Variant, speed: Variant, raw: Variant, delta: float, strength: float,
		speed_scale: float, snap: float) -> Array:
	var dt := maxf(delta, 1.0 / 240.0)
	var derivative: Variant = (raw - position) / dt
	speed = speed.lerp(derivative, _alpha(SPEED_CUTOFF_HZ, dt))
	var minimum := lerpf(MAX_CUTOFF_HZ, MIN_CUTOFF_HZ, clampf(strength, 0.0, 1.0))
	var cutoff: float = minimum + SPEED_GAIN * speed.length() / speed_scale
	if snap > 0.0 and raw.distance_to(position) > snap:
		cutoff = maxf(cutoff, 1000.0)
	return [position.lerp(raw, _alpha(cutoff, dt)), speed]


static func _alpha(cutoff_hz: float, dt: float) -> float:
	return 1.0 / (1.0 + 1.0 / (TAU * cutoff_hz * dt))
