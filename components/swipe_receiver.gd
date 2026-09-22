## Turns the game's two swipe signals into one local signal, filtered.
##
## A swipe is a discrete event, never a magnitude. How far and how fast the
## player's hand actually travelled is thrown away by the detector on purpose, so
## a small seated gesture and a big standing one do exactly the same thing. What
## the swipe means is decided by whatever listens here.
class_name SwipeReceiver
extends Node

enum Accept { LEFT, RIGHT, BOTH }

signal swiped(direction: int)

@export_enum("Left", "Right", "Both") var accepts: int = Accept.BOTH
@export var enabled: bool = true


func _ready() -> void:
	InputManager.swipe_left.connect(_on_swipe_left)
	InputManager.swipe_right.connect(_on_swipe_right)


func accepts_direction(direction: int) -> bool:
	if accepts == Accept.BOTH:
		return true
	if accepts == Accept.LEFT:
		return direction < 0
	return direction > 0


## Deliver a swipe as if it came from the player. Tests and debug keys use this.
func receive(direction: int) -> void:
	if not enabled or direction == 0:
		return
	if not accepts_direction(direction):
		return
	swiped.emit(signi(direction))


func _on_swipe_left() -> void:
	receive(-1)


func _on_swipe_right() -> void:
	receive(1)
