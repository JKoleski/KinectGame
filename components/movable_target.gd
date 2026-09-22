## Something a swipe pushes out of the way. A log in a water intake, a cloud over
## a panel, a branch caught in a rotor.
##
## Every push travels exactly [member step_distance] world units along
## [member push_axis]. Not further for a faster hand, not less for a smaller one.
## That is the accessibility rule made concrete: a player who can only manage a
## few centimetres of movement clears the intake in the same number of pushes as
## anyone else, and the swipe detector already threw the magnitude away before it
## got here.
class_name MovableTarget
extends Node

signal moved(step: int)
signal departed()

## Node that actually travels. Any Node3D.
@export var visual_path: NodePath

## Fixed WORLD UNITS per push. Never scaled by speed, distance or hand size.
@export var step_distance: float = 1.5

## Direction one push travels, in the visual's parent space. Normalized on use,
## so any non-zero vector works and length here never becomes a second distance.
@export var push_axis: Vector3 = Vector3.RIGHT

## Pushes needed before the thing counts as gone.
@export var steps_to_clear: int = 2

## Seconds the visual takes to slide one step. The logical position updates the
## instant the push lands either way, so nothing waits on the animation. Reduced
## motion skips the slide entirely.
@export var travel_time: float = 0.28

var _steps_taken: int = 0
var _offset: Vector3 = Vector3.ZERO
var _visual: Node3D = null
var _home: Vector3 = Vector3.ZERO
var _departed: bool = false


func _ready() -> void:
	_visual = get_node_or_null(visual_path) as Node3D
	if _visual != null:
		_home = _visual.position
	set_process(false)


## direction is only ever read for its sign. Its magnitude is ignored.
func push(direction: int) -> void:
	if _departed or direction == 0:
		return

	var sign_only := signi(direction)
	_offset += axis() * step_distance * float(sign_only)
	_steps_taken += 1

	_start_travel()
	moved.emit(_steps_taken)

	if _steps_taken >= steps_to_clear:
		_departed = true
		departed.emit()


## The push direction as a unit vector. Falls back to +X if someone exports a
## zero vector, because a target that cannot move is worse than one that moves
## the wrong way.
func axis() -> Vector3:
	if push_axis.is_zero_approx():
		return Vector3.RIGHT
	return push_axis.normalized()


## Pushes landed so far.
func steps_taken() -> int:
	return _steps_taken


## Pushes still to go before the thing is clear.
func steps_remaining() -> int:
	return maxi(0, steps_to_clear - _steps_taken)


## Total travel since the start, in world units. Always a whole multiple of
## [member step_distance] along [member push_axis].
func total_offset() -> Vector3:
	return _offset


## How far it has travelled, as a plain distance. Convenient when the axis is
## not interesting and only the count of steps is.
func travelled() -> float:
	return _offset.length()


func has_departed() -> bool:
	return _departed


## Put it back where it started. Retry is always available.
func reset() -> void:
	_steps_taken = 0
	_departed = false
	_offset = Vector3.ZERO
	if _visual != null and is_instance_valid(_visual):
		_visual.position = _home
	set_process(false)


func _start_travel() -> void:
	if _visual == null or not is_instance_valid(_visual):
		return
	if travel_time <= 0.0 or AccessibilityManager.is_reduced_motion():
		_visual.position = _home + _offset
		return
	set_process(true)


func _process(delta: float) -> void:
	if _visual == null or not is_instance_valid(_visual):
		set_process(false)
		return
	var destination := _home + _offset
	var step := step_distance / maxf(0.01, travel_time) * delta
	_visual.position = _visual.position.move_toward(destination, step)
	if _visual.position.is_equal_approx(destination):
		_visual.position = destination
		set_process(false)
