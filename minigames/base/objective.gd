## One countable thing the player is being asked to do.
##
## A minigame usually has exactly one of these. Three pieces of debris is one
## objective with three required actions, not three objectives, because the
## player is only ever shown one task at a time.
##
## It is a [Resource] so a designer can write the words next to the numbers, and
## it is deliberately dumber than [CompletionTrigger]: the trigger owns the
## fire-once rule and lives in the scene tree, this holds the wording and the
## count and can be handed around freely.
class_name Objective
extends Resource

signal advanced(done: int, required: int)
signal fulfilled()

@export var id: StringName = &""

## What the player reads while this objective is outstanding. Always present:
## an icon alone never carries meaning in this game.
@export_multiline var text: String = ""

## Semantic narration id for AudioManager. Empty means no narration.
@export var audio_id: StringName = &""

## How many reported actions fulfil it.
@export var required: int = 1

var done: int = 0


## Report progress. Returns true on the step that fulfils the objective, and
## false every time after, so a caller can act on the transition without
## tracking it themselves.
func report(amount: int = 1) -> bool:
	if amount <= 0 or is_fulfilled():
		return false
	done += amount
	advanced.emit(done, maxi(1, required))
	if is_fulfilled():
		fulfilled.emit()
		return true
	return false


func is_fulfilled() -> bool:
	return done >= maxi(1, required)


func remaining() -> int:
	return maxi(0, maxi(1, required) - done)


func progress() -> float:
	return clampf(float(done) / float(maxi(1, required)), 0.0, 1.0)


## Start again. There is no failure in this game, so this is never an undo of
## one: it is the player choosing to have another go.
func reset() -> void:
	done = 0
	advanced.emit(0, maxi(1, required))
