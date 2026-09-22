## Gameplay saying what just happened, in words a presentation node can act on.
##
## It never touches a tween, a particle, a sound or a UI node. It emits a kind
## and a strength; something in the presentation layer listens and decides that
## SUCCESS means a green flash and a chime, or a screen shake, or nothing at all
## under reduced motion. That separation is the reason the look of the game can
## change without a single edit to gameplay code.
class_name FeedbackEmitter
extends Node

enum Kind { SUCCESS, PROGRESS, ERROR, ENERGY_ON, ENERGY_OFF, FOCUS, HINT }

signal feedback(kind: int, strength: float)

const GROUP: StringName = &"feedback_emitters"

## A label the presentation layer can use to route this emitter's feedback, for
## example to a specific panel. Optional.
@export var channel: StringName = &""


func _ready() -> void:
	add_to_group(GROUP)


func emit_feedback(kind: int, strength: float = 1.0) -> void:
	feedback.emit(kind, clampf(strength, 0.0, 1.0))


## ERROR is the one kind that needs saying out loud: it means "that did not do
## anything", never "you got it wrong". There is no failure state in this game
## and nothing listening to it may present one.
func emit_success(strength: float = 1.0) -> void:
	emit_feedback(Kind.SUCCESS, strength)


func emit_progress(strength: float) -> void:
	emit_feedback(Kind.PROGRESS, strength)


func emit_focus(strength: float = 1.0) -> void:
	emit_feedback(Kind.FOCUS, strength)


func emit_hint(strength: float = 1.0) -> void:
	emit_feedback(Kind.HINT, strength)


func emit_energy(on: bool, strength: float = 1.0) -> void:
	emit_feedback(Kind.ENERGY_ON if on else Kind.ENERGY_OFF, strength)


static func kind_name(kind: int) -> StringName:
	match kind:
		Kind.SUCCESS: return &"success"
		Kind.PROGRESS: return &"progress"
		Kind.ERROR: return &"error"
		Kind.ENERGY_ON: return &"energy_on"
		Kind.ENERGY_OFF: return &"energy_off"
		Kind.FOCUS: return &"focus"
		Kind.HINT: return &"hint"
	return &"unknown"
