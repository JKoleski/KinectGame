## A small torso lean, left or right, as an optional binary choice.
##
## Nothing in the game may ever require this. It is a second way to answer a
## two-way question for a player who finds it easier than moving a hand, and it
## has to be ignorable by everyone else. The lean is measured against the hips,
## so it reads the same whether the player is seated, standing or off centre in
## front of the sensor.
class_name UTFKctLeanDetector
extends Node

signal lean_changed(direction: int)

## Metres of sideways offset that counts as a lean. Small on purpose.
const LEAN_ENTER_METRES: float = 0.075
## Coming back to centre needs less offset than leaving it, so the reading does
## not chatter at the boundary.
const LEAN_EXIT_METRES: float = 0.045
## A lean has to be held this long before it counts, so shifting in a chair or
## reaching sideways does not register as an answer.
const HOLD_SECONDS: float = 0.30

var _direction: int = 0
var _candidate: int = 0
var _candidate_time: float = 0.0
var _seated: bool = true


func _ready() -> void:
	_refresh_settings()
	UTFKctAccessibilityManager.profile_changed.connect(_on_profile_changed)


func _on_profile_changed(_profile: UTFKctAccessibilityProfile) -> void:
	_refresh_settings()


func _refresh_settings() -> void:
	_seated = UTFKctAccessibilityManager.is_seated_mode()


func feed(state: UTFKctPlayerInputState, delta: float) -> void:
	if state == null or not state.player_tracked:
		_set_candidate(0, delta)
		return

	var offset := _lateral_offset(state)
	if is_nan(offset):
		_set_candidate(0, delta)
		return

	var enter := LEAN_ENTER_METRES
	var exit_threshold := LEAN_EXIT_METRES
	if _seated:
		# Seated players have less torso travel available, so ask for less.
		enter *= 0.75
		exit_threshold *= 0.75

	var wanted := _direction
	if _direction == 0:
		if absf(offset) >= enter:
			wanted = -1 if offset < 0.0 else 1
	elif absf(offset) < exit_threshold or signi(int(signf(offset))) != _direction:
		wanted = 0

	_set_candidate(wanted, delta)


## Sideways distance between the upper body and the hips. Returns NAN when the
## joints needed are not being tracked.
func _lateral_offset(state: UTFKctPlayerInputState) -> float:
	var hips := state.get_joint(UTFKctGenericJoint.Id.HIP_CENTER)
	if hips == null or not hips.is_usable():
		return NAN
	var upper := state.get_joint(UTFKctGenericJoint.Id.TORSO)
	if upper == null or not upper.is_usable():
		upper = state.get_joint(UTFKctGenericJoint.Id.HEAD)
	if upper == null or not upper.is_usable():
		return NAN
	return upper.position.x - hips.position.x


func _set_candidate(wanted: int, delta: float) -> void:
	if wanted == _direction:
		_candidate = _direction
		_candidate_time = 0.0
		return
	if wanted != _candidate:
		_candidate = wanted
		_candidate_time = 0.0
		return
	_candidate_time += delta
	if _candidate_time >= HOLD_SECONDS:
		_direction = _candidate
		_candidate_time = 0.0
		lean_changed.emit(_direction)


func reset() -> void:
	_direction = 0
	_candidate = 0
	_candidate_time = 0.0
