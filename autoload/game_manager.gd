## Keeps what the player has done in Energy Slice since the game started.
##
## Nothing here is saved. A round starts when the player picks Start or Retry
## and ends at game over; the Energy Slice scene reports both.
extends Node

signal round_started()
signal round_finished(score: int)

var _rounds_played: int = 0
var _last_score: int = 0
var _best_score: int = 0
var _running: bool = false


func _ready() -> void:
	# The debug overlay belongs to the utfpr_kinect module and knows nothing
	# about rounds; this block is how they show up on it.
	UTFKctDebugOverlay.add_section("SESSION", _overlay_rows)


func _overlay_rows() -> Dictionary:
	return {
		"rounds played": str(_rounds_played),
		"last score": str(_last_score),
		"best score": str(_best_score),
	}


func start_round() -> void:
	_running = true
	round_started.emit()


func finish_round(score: int) -> void:
	_running = false
	_rounds_played += 1
	_last_score = maxi(0, score)
	_best_score = maxi(_best_score, _last_score)
	round_finished.emit(_last_score)


func is_running() -> bool:
	return _running


func get_rounds_played() -> int:
	return _rounds_played


func get_last_score() -> int:
	return _last_score


func get_best_score() -> int:
	return _best_score
