## The narration id -> localization key map.
##
## AudioManager plays a recorded file when one is there, and otherwise speaks
## the words for the id's key, pulled from LocalizationManager (and so from
## `locales/<locale>.json`, with English behind every key). Dropping a
## recorded `assets/audio/narration/<id>.ogg` in later silences the TTS for
## that id with no code change, because the file always wins.
##
## The spoken words and the words on screen are the same words by
## construction: everything that narrates an id also shows the text for the
## key this table maps it to. tests/test_audio.gd fails if an id referenced
## anywhere in code, scenes or data is missing from the table, if a table
## entry is referenced nowhere, or if a mapped key stops following the
## `calibration.<edge>.prompt` convention the calibration screen reads.
##
## The source of truth for the words themselves is `locales/en.json`.
class_name NarrationTexts
extends RefCounted

## Narration id -> localization key.
const KEYS: Dictionary = {
	# Calibration, mirroring addons/utfpr_kinect/ui/calibration_ui.gd STEPS.
	&"calibrate_left": "calibration.left.prompt",
	&"calibrate_right": "calibration.right.prompt",
	&"calibrate_up": "calibration.up.prompt",
	&"calibrate_down": "calibration.down.prompt",
	# The Play together lobby, mirroring addons/utfpr_kinect/ui/lobby.gd. One prompt per seat,
	# because "Player 2" is a different sentence in every language.
	&"lobby_intro": "ui.lobby.instruction",
	&"lobby_raise_p1": "ui.lobby.raise_hand.p1",
	&"lobby_raise_p2": "ui.lobby.raise_hand.p2",
	&"lobby_raise_p3": "ui.lobby.raise_hand.p3",
	&"lobby_raise_p4": "ui.lobby.raise_hand.p4",
	&"lobby_raise_p5": "ui.lobby.raise_hand.p5",
	&"lobby_raise_p6": "ui.lobby.raise_hand.p6",
	&"lobby_joined_p1": "ui.lobby.joined.p1",
	&"lobby_joined_p2": "ui.lobby.joined.p2",
	&"lobby_joined_p3": "ui.lobby.joined.p3",
	&"lobby_joined_p4": "ui.lobby.joined.p4",
	&"lobby_joined_p5": "ui.lobby.joined.p5",
	&"lobby_joined_p6": "ui.lobby.joined.p6",
	&"lobby_ready": "ui.lobby.ready",
	&"lobby_full": "ui.lobby.full",
}


## The localization key behind a narration id, or "" when the id has none.
static func key_for(id: StringName) -> String:
	return str(KEYS.get(id, ""))


## The words for an id and the locale that served them: `{"text", "locale"}`.
## Empty when the id has no key, or the key has no words in any locale —
## which AudioManager then logs once and skips, as for a missing recording.
static func line_for(id: StringName) -> Dictionary:
	var key := key_for(id)
	if key.is_empty():
		return {}
	var found: Dictionary = LocalizationManager.lookup(key)
	if str(found.get("locale", "")).is_empty():
		return {}
	return found


## The sentence for an id, or "" when the id has no words.
static func text_for(id: StringName) -> String:
	return str(line_for(id).get("text", ""))
