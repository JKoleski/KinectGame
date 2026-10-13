## Player-facing words, one JSON file per language.
##
## Every string the player can read lives in `locales/<code>.json`, nested by
## domain (ui / calibration) and flattened to
## dot keys once at load. Consumers ask for a key and never learn which
## language answered: a key missing from the active locale falls back to the
## English value for that same key, so a half-finished translation still shows
## real words everywhere. A key with no words in any locale is logged once and
## resolves to the key itself, the same one-line-and-silence rule AudioManager
## uses for a missing id.
##
## The locale is chosen once at boot: the value saved through SaveManager
## wins (exact code), then the game's default, Brazilian Portuguese. The OS
## language is deliberately not consulted: the game's audience starts in
## Português unless a player has chosen otherwise, and a machine's locale is
## a weak guess at a person's. set_locale() writes the choice straight back
## through SaveManager and announces it on [signal locale_changed] so a live
## screen can re-read its labels.
##
## The utfpr_kinect module ships its own words in
## addons/utfpr_kinect/locales/<code>.json. They are merged under this game's
## tables at startup, so a key in locales/<code>.json overrides the module's
## words for the same key. This manager is also the module's text hook
## (UTFKctHost), so module screens show the same words as the rest of the game
## and re-read them on every language switch.
##
## This deliberately replaces nothing: Godot's own Object.tr() and CSV
## translation server are unused by this project and stay unused, so the two
## systems cannot collide.
extends Node

signal locale_changed(code: String)

const LOCALES_DIRECTORY: String = "res://locales"
## English is the authoritative table every other locale leans on.
const FALLBACK_LOCALE: String = "en"
## What a fresh save boots into when the player has chosen nothing. Brazilian
## Portuguese is this game's home language; the fallback table above is still
## English, because that is where a half-finished translation turns.
const DEFAULT_LOCALE: String = "pt-br"

var _active: String = FALLBACK_LOCALE
var _tables: Dictionary = {}             # code -> flat {dot.key -> String}
var _available: PackedStringArray = []
var _missing_reported: Dictionary = {}
## True on the autoload, which is the module's text hook.
var _module_host: bool = false


func _ready() -> void:
	_load_locales(LOCALES_DIRECTORY)
	_merge_module_tables()
	_active = _initial_locale()
	# Only the autoload speaks for the module. A private instance (the test
	# suite makes one for fixtures) leaves the hooks alone.
	if get_parent() == get_tree().root and name == &"LocalizationManager":
		_module_host = true
		UTFKctHost.set_hook(UTFKctHost.HOOK_TEXT, text)
		UTFKctHost.set_hook(UTFKctHost.HOOK_HAS_TEXT, has)
		UTFKctHost.notify_locale_changed(_active)


## The words for a key, or the key itself when no locale has words for it.
## Formatted strings ("%d of %d") come back raw; the caller formats.
func text(key: String) -> String:
	return str(lookup(key)["text"])


## One lookup, both answers: the words and which locale served them.
##
## `locale` is the code whose table actually supplied the text, which is what
## the narration path needs to pick a matching TTS voice — per-key fallback
## can serve an English sentence while the active locale is another language.
## `locale` is "" exactly when the text is the unresolved key.
func lookup(key: String) -> Dictionary:
	var active_table: Dictionary = _tables.get(_active, {})
	if active_table.has(key):
		return {"text": active_table[key], "locale": _active}
	var english: Dictionary = _tables.get(FALLBACK_LOCALE, {})
	if english.has(key):
		return {"text": english[key], "locale": FALLBACK_LOCALE}
	_report_missing(key)
	return {"text": key, "locale": ""}


## The words for a key in one given locale, with no fallback: the key itself
## when that table lacks it. The language picker uses it to name each language
## in its own words.
func text_in(code: String, key: String) -> String:
	return str((_tables.get(code, {}) as Dictionary).get(key, key))


## True when the active locale or English has words for the key. Callers use
## it to keep a graceful fallback of their own without tripping the
## missing-key log.
func has(key: String) -> bool:
	return _tables.get(_active, {}).has(key) or _tables.get(FALLBACK_LOCALE, {}).has(key)


## Switch the active locale and persist the choice. Unknown codes are refused
## with a warning rather than half-applied; re-setting the current code is a
## quiet no-op that writes nothing.
func set_locale(code: String) -> void:
	if code == _active:
		return
	if not _available.has(code):
		push_warning("LocalizationManager: \"%s\" is not an available locale. Keeping \"%s\"." % [code, _active])
		return
	_active = code
	SaveManager.save_locale(code)
	locale_changed.emit(code)
	if _module_host:
		UTFKctHost.notify_locale_changed(code)


func get_locale() -> String:
	return _active


func get_available_locales() -> PackedStringArray:
	return _available


## Code -> flat dot-key table for one locale, replacing whatever is loaded.
## Private by convention; the test suite points it at a fixture directory to
## exercise fallback without touching the shipped tables.
func _load_locales(directory: String) -> void:
	_tables.clear()
	_available.clear()
	var dir := DirAccess.open(directory)
	if dir == null:
		push_warning("LocalizationManager: %s could not be opened. Text falls back to keys." % directory)
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var code := file_name.get_basename()
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory + "/" + file_name))
			if parsed is Dictionary:
				_tables[code] = flatten(parsed)
				_available.append(code)
			else:
				push_warning("LocalizationManager: %s is not a JSON object." % file_name)
		file_name = dir.get_next()
	_available.sort()


## The module's words under this game's: a key both define keeps the game's
## words. Only codes this game ships are merged, so the module cannot add a
## language the rest of the game does not speak.
func _merge_module_tables() -> void:
	var module := UTFKctHost.module_tables()
	for code: String in _tables:
		(_tables[code] as Dictionary).merge(module.get(code, {}), false)


## Nested JSON to one dictionary of dot-key -> String. Named after what the
## words are, never after the language: "calibration.left.prompt", not
## "calibrate_left_en". A leaf that is not a string is skipped with a warning,
## because a number sneaking into a locale file should cost one label, not a
## crash.
static func flatten(data: Dictionary, prefix: String = "") -> Dictionary:
	var flat := {}
	for key: String in data:
		var path := key if prefix.is_empty() else "%s.%s" % [prefix, key]
		var value: Variant = data[key]
		if value is Dictionary:
			flat.merge(flatten(value, path))
		elif value is String:
			flat[path] = value
		else:
			push_warning("LocalizationManager: \"%s\" is not a string, skipped." % path)
	return flat


## Saved choice first (exact code: the player picked it, the game ships it),
## then the game's default, Brazilian Portuguese. When a build ships without
## the default locale, the English table answers instead, so a stripped test
## fixture still gets a real locale and not a dead one.
func _initial_locale() -> String:
	var saved := SaveManager.get_saved_locale()
	if _available.has(saved):
		return saved
	if _available.has(DEFAULT_LOCALE):
		return DEFAULT_LOCALE
	if _available.has(FALLBACK_LOCALE):
		return FALLBACK_LOCALE
	return _available[0] if not _available.is_empty() else FALLBACK_LOCALE


## One log line per missing key for the life of the process.
func _report_missing(key: String) -> void:
	if _missing_reported.has(key):
		return
	_missing_reported[key] = true
	print("LocalizationManager: no entry for \"%s\" in any locale, showing the key." % key)
