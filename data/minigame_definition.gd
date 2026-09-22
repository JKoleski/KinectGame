## Everything about one activity that is not code.
##
## Two of the eight steps in the session script share a scene and a controller
## and differ only in one of these resources, which is the whole point of the
## file existing. If a change to a minigame can be expressed here, it belongs
## here and not in a second controller.
##
## `scene` is left unset on every shipped definition. [SceneManager] resolves a
## minigame from its id (`res://scenes/minigames/<id>.tscn`), and a scene that
## points at its definition while the definition points back at the scene is a
## cyclic resource reference Godot has no reason to be asked to untangle. The
## field stays because the contract declares it and an external tool may want it.
class_name MinigameDefinition
extends Resource

@export var id: StringName = &""
@export var title: String = ""

## Semantic narration id handed to AudioManager. A missing recording is silent,
## never fatal. The words themselves live in locales/<locale>.json under
## gameplay.<site_id>.<id>.instruction.
@export var instruction_audio: StringName = &""

## What is said once the player has done it. Never a score, never a time.
@export var completion_audio: StringName = &""

## How many reported actions finish the activity.
@export var required_actions: int = 3

## Unused by the shipped data; see the note at the top of this file.
@export var scene: PackedScene = null

## hydro | solar | battery | wind | smart_city. Picks the instruction icon and
## tells the world layer which site to light up.
@export var site_id: StringName = &""

## What the player met here, for the completion summary. A concept id, not a
## sentence: the completion screen reads the words for it from
## completion.concepts.<id> in the locale files.
@export var concept_tags: PackedStringArray = PackedStringArray()

## 0 means use the player's calibrated dwell duration, which is nearly always
## the right answer.
@export var dwell_duration_override: float = 0.0
@export var swipe_threshold_override: float = 0.0

# --- Additive: the data that makes two minigames out of one scene ------------

## Whether the clouds over the solar farm can be swept away.
##
## True is the ordinary cloud activity. False is the one where the sun has gone
## for good and swiping achieves nothing, so the player is routed to the battery
## instead. That is the entire difference between session steps 3 and 5.
@export var clouds_removable: bool = true

## Whether the activity is resolved by drawing on stored energy rather than by
## fixing the generator.
@export var uses_stored_energy: bool = false


## The instruction, from locales/<locale>.json at
## gameplay.<site_id>.<id>.instruction. With no words there, a half-filled
## resource still puts something on screen: the title, then the id.
func instruction() -> String:
	var key := _text_key("instruction")
	if LocalizationManager.has(key):
		return LocalizationManager.text(key)
	return title if not title.is_empty() else String(id)


## What is said once the player has done it, from
## gameplay.<site_id>.<id>.completion, falling back to the shared "Done." in
## ui.done.
func completion() -> String:
	var key := _text_key("completion")
	if LocalizationManager.has(key):
		return LocalizationManager.text(key)
	return LocalizationManager.text(&"ui.done")


func _text_key(kind: String) -> String:
	return "gameplay.%s.%s.%s" % [String(site_id), String(id), kind]
