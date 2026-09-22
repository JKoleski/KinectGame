## Counts the actions an activity needs and says "done" once.
##
## Once, exactly once, no matter how many times it is told. A minigame whose
## controller reports twice, or a target the player activates again out of
## enthusiasm, must not finish the activity twice or advance the session twice.
##
## There is no timer, no minimum and no failure branch. The count only ever goes
## up, and [method reset] exists so a player can go again without anything
## calling that a retry after a loss.
class_name CompletionTrigger
extends Node

signal completed()
signal progress_changed(done: int, required: int)

@export var required_count: int = 1

var _done: int = 0
var _fired: bool = false


func report(amount: int = 1) -> void:
	if _fired or amount <= 0:
		return
	_done += amount
	progress_changed.emit(_done, maxi(1, required_count))
	if _done >= maxi(1, required_count):
		_fired = true
		completed.emit()


func reset() -> void:
	_done = 0
	_fired = false
	progress_changed.emit(0, maxi(1, required_count))


func is_complete() -> bool:
	return _fired


func done_count() -> int:
	return _done


func remaining() -> int:
	return maxi(0, maxi(1, required_count) - _done)


## 0..1, for a progress ring or bar.
func progress() -> float:
	return clampf(float(_done) / float(maxi(1, required_count)), 0.0, 1.0)
