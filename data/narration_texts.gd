## The narration id -> localization key map: the module's ids from
## UTFKctHost.NARRATION_KEYS, plus any the game adds or overrides here.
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

## Narration id -> localization key, for the game's own ids and for module
## ids the game wants to say differently. Every id the module's screens narrate
## is already mapped in UTFKctHost.NARRATION_KEYS; key_for() falls back to it.
## The game narrates nothing of its own yet.
const KEYS: Dictionary = {}


## The localization key behind a narration id, or "" when the id has none.
static func key_for(id: StringName) -> String:
	if KEYS.has(id):
		return str(KEYS[id])
	return UTFKctHost.narration_key(id)


## Every narration id with its key: the module's, then the game's on top.
static func all_keys() -> Dictionary:
	var keys := UTFKctHost.NARRATION_KEYS.duplicate()
	keys.merge(KEYS, true)
	return keys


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
