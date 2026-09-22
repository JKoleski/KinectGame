## One line of instruction, said once, remembered afterwards.
##
## The prompt does not draw itself and does not know the instruction panel
## exists. It emits text and lets the presentation layer show it, and it asks
## [AudioManager] for the matching narration by semantic id, so a missing audio
## file is silent rather than fatal.
##
## [member once_per_player] is what keeps the game from re-explaining the same
## gesture on the fourth visit to the same site, while still explaining it the
## first time on a fresh profile.
class_name TutorialPrompt
extends Node

signal prompt_shown(prompt_id: StringName, text: String)
signal prompt_hidden(prompt_id: StringName)

## Identity used to remember whether this prompt has been seen. Empty means the
## prompt is always shown and never recorded.
@export var prompt_id: StringName = &""

## The words. Always present: an icon never carries meaning on its own here.
@export_multiline var text: String = ""

## Semantic narration id handed to AudioManager. Empty means no narration.
@export var audio_id: StringName = &""

## Skip the prompt if this profile has already seen it.
@export var once_per_player: bool = true

## Show as soon as the node enters the tree.
@export var auto_show: bool = false

## Seconds before the prompt hides itself. 0 leaves it up until something calls
## [method hide_prompt], which is the default because nothing in this game should
## disappear on a clock the player did not ask for.
@export var auto_hide_after: float = 0.0

var _visible: bool = false
var _timer: SceneTreeTimer = null


func _ready() -> void:
	if auto_show:
		show_prompt()


func has_been_seen() -> bool:
	if String(prompt_id).is_empty():
		return false
	return SaveManager.has_seen_tutorial(prompt_id)


func is_showing() -> bool:
	return _visible


## force ignores [member once_per_player], for a player who asks to hear it
## again.
func show_prompt(force: bool = false) -> void:
	if _visible:
		return
	if once_per_player and not force and has_been_seen():
		return
	if text.is_empty() and String(audio_id).is_empty():
		return

	_visible = true
	prompt_shown.emit(prompt_id, text)
	if not String(audio_id).is_empty():
		AudioManager.play_instruction(audio_id)
	mark_seen()

	if auto_hide_after > 0.0 and is_inside_tree():
		_timer = get_tree().create_timer(auto_hide_after)
		_timer.timeout.connect(_on_auto_hide)


func hide_prompt() -> void:
	if not _visible:
		return
	_visible = false
	_timer = null
	prompt_hidden.emit(prompt_id)


func mark_seen() -> void:
	if String(prompt_id).is_empty():
		return
	SaveManager.mark_tutorial_seen(prompt_id)


func _on_auto_hide() -> void:
	_timer = null
	hide_prompt()
