## Aiming. The only rotation logic in the game.
##
## Solar panels and wind turbines both use this node; neither writes its own
## rotation, which is why the feel of aiming is identical at both sites and why
## changing that feel is a one-file job.
##
## The whole calibrated 0..1 range of the player's reach maps onto the whole
## angle range, so a player with 10 cm of movement sweeps exactly as far as a
## player with 80 cm. [member success_tolerance] is deliberately generous: the
## point is understanding that a panel should face the sun, not proving fine
## motor control.
class_name RotatableTarget
extends Node

signal alignment_changed(score: float)
signal target_reached()
signal target_lost()

## Node whose yaw is driven. Any Node3D will do; this component never asks what
## it is beyond that.
##
## Yaw only, about the vertical axis. A solar panel turning to follow the sun and
## a turbine turning into the wind are both one axis, and no activity in this
## game ever asks a player to control two at once.
@export var visual_path: NodePath

@export var min_angle: float = -75.0
@export var max_angle: float = 75.0
@export var target_angle: float = 0.0

## Degrees of slack around [member target_angle] that still counts as aligned.
@export var success_tolerance: float = 22.0

## Multiplies how far the player's range carries across the angle range, pivoting
## about the middle. Below 1.0 the extremes become unreachable, so it is only for
## making a site feel coarser, never for making it harder.
@export var input_sensitivity: float = 1.0

var current_angle: float = 0.0

var _visual: Node3D = null
var _aligned: bool = false
var _score: float = -1.0


func _ready() -> void:
	_visual = get_node_or_null(visual_path) as Node3D
	current_angle = clampf(current_angle, minf(min_angle, max_angle), maxf(min_angle, max_angle))
	_drive_visual()
	_score = alignment_score()
	_aligned = is_aligned()
	# A parent connects in its own _ready, which runs after this one, so the
	# opening state is announced a frame later instead of into an empty room.
	_announce_initial_state.call_deferred()


func _announce_initial_state() -> void:
	alignment_changed.emit(_score)
	if _aligned:
		target_reached.emit()


## 0 is the minimum angle, 1 the maximum. Values outside are clamped, so the
## panel simply stops at its stop rather than wrapping or jittering.
func set_from_normalized(nx: float) -> void:
	var sensitivity := maxf(0.01, input_sensitivity)
	var t := clampf(0.5 + (clampf(nx, 0.0, 1.0) - 0.5) * sensitivity, 0.0, 1.0)
	set_angle(lerpf(min_angle, max_angle, t))


## Where the aim currently sits on the 0..1 range. The inverse of
## [method set_from_normalized] with sensitivity folded out.
func get_normalized() -> float:
	var span := max_angle - min_angle
	if is_zero_approx(span):
		return 0.5
	return clampf(inverse_lerp(min_angle, max_angle, current_angle), 0.0, 1.0)


## Move by a fraction of the full range. Used when aiming is driven by hand
## movement rather than absolute hand position.
func nudge(normalized_delta: float) -> void:
	var span := max_angle - min_angle
	set_angle(current_angle + normalized_delta * span * maxf(0.01, input_sensitivity))


func set_angle(degrees: float) -> void:
	var low := minf(min_angle, max_angle)
	var high := maxf(min_angle, max_angle)
	current_angle = clampf(degrees, low, high)
	_apply()


## 1.0 dead on target, falling linearly to 0.0 at the far end of the travel.
func alignment_score() -> float:
	var span := absf(max_angle - min_angle)
	if is_zero_approx(span):
		return 1.0
	return clampf(1.0 - absf(current_angle - target_angle) / span, 0.0, 1.0)


## Within tolerance of the target. This, not the score, is what "done" means.
func is_aligned() -> bool:
	return absf(current_angle - target_angle) <= success_tolerance


## How far off target the aim is, in degrees. Never negative.
func error_degrees() -> float:
	return absf(current_angle - target_angle)


func _drive_visual() -> void:
	if _visual == null or not is_instance_valid(_visual):
		_visual = get_node_or_null(visual_path) as Node3D
	if _visual != null:
		_visual.rotation_degrees.y = current_angle


func _apply() -> void:
	_drive_visual()

	var score := alignment_score()
	if not is_equal_approx(score, _score):
		_score = score
		alignment_changed.emit(score)

	var aligned := is_aligned()
	if aligned == _aligned:
		return
	_aligned = aligned
	if _aligned:
		target_reached.emit()
	else:
		target_lost.emit()
