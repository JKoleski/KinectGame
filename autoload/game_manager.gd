## Keeps each minigame's scores for the rounds played since the game started. Nothing is saved.
## A round left through Settings, Games or Play together is not counted.
extends Node

## Minigame id -> {"rounds": int, "last": int, "best": int}, in the order the games were first played.
var _scores: Dictionary = {}


func _ready() -> void:
	GlobalSettings.apply()
	# The debug overlay belongs to the utfpr_kinect module and knows nothing
	# about rounds; this block is how they show up on it.
	UTFKctDebugOverlay.add_section("SESSION", _overlay_rows)


func _overlay_rows() -> Dictionary:
	if _scores.is_empty():
		return {"rounds played": "0"}
	var rows: Dictionary = {}
	for id: StringName in _scores:
		var entry: Dictionary = _scores[id]
		rows[String(id)] = "%d rounds, last %d, best %d" % [entry["rounds"], entry["last"], entry["best"]]
	return rows


func finish_round(score: int, minigame_id: StringName) -> void:
	var entry: Dictionary = _scores.get(minigame_id, {"rounds": 0, "last": 0, "best": 0})
	entry["rounds"] = int(entry["rounds"]) + 1
	entry["last"] = maxi(0, score)
	entry["best"] = maxi(int(entry["best"]), int(entry["last"]))
	_scores[minigame_id] = entry


## {"rounds", "last", "best"} for [param minigame_id], all 0 before its first round.
func get_scores(minigame_id: StringName) -> Dictionary:
	return (_scores.get(minigame_id, {"rounds": 0, "last": 0, "best": 0}) as Dictionary).duplicate()
