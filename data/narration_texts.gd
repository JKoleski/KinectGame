## The narration id -> localization key map: the module's ids from
## UTFKctHost.NARRATION_KEYS, plus any the game adds or overrides here.
## tests/test_audio.gd checks that every referenced id is mapped and every entry is used.
class_name NarrationTexts
extends RefCounted

## Narration id -> localization key for the game's own ids and module overrides; key_for() falls back to UTFKctHost.NARRATION_KEYS.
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
