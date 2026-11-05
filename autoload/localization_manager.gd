## Player-facing words, one JSON file per language, with per-key fallback to English.
## The OS language is deliberately ignored: the audience starts in Portuguese unless a player chooses otherwise.
## Godot's tr() and TranslationServer stay unused, so the two systems cannot collide.
extends Node

signal locale_changed(code: String)

const LOCALES_DIRECTORY: String = "res://locales"
## English is the authoritative table every other locale leans on.
const FALLBACK_LOCALE: String = "en"
## What a fresh save boots into. Fallback stays English, where a half-finished translation turns.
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
	# Only the autoload speaks for the module; a private test instance leaves the hooks alone.
	if get_parent() == get_tree().root and name == &"LocalizationManager":
		_module_host = true
		UTFKctHost.set_hook(UTFKctHost.HOOK_TEXT, text)
		UTFKctHost.set_hook(UTFKctHost.HOOK_HAS_TEXT, has)
		UTFKctHost.notify_locale_changed(_active)


## The words for a key, or the key itself when no locale has words for it.
## Formatted strings ("%d of %d") come back raw; the caller formats.
func text(key: String) -> String:
	return str(lookup(key)["text"])


## The words and the locale that served them, so narration can pick a matching TTS voice.
## `locale` is "" exactly when the text is the unresolved key.
func lookup(key: String) -> Dictionary:
	var found := UTFKctHost.find_text(_tables, _active, key)
	if str(found["locale"]).is_empty():
		_report_missing(key)
	return found


## The words for a key in one locale with no fallback, or the key itself when that table lacks it.
func text_in(code: String, key: String) -> String:
	return str((_tables.get(code, {}) as Dictionary).get(key, key))


## True when the active locale or English has words for the key, without tripping the missing-key log.
func has(key: String) -> bool:
	return not str(UTFKctHost.find_text(_tables, _active, key)["locale"]).is_empty()


## Switch the active locale and persist the choice. Unknown codes are refused with a warning.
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


## Replaces the loaded tables. Tests point it at a fixture directory.
func _load_locales(directory: String) -> void:
	_tables = UTFKctHost.load_tables(directory)
	_available = PackedStringArray(_tables.keys())
	_available.sort()


## The module's words under this game's. Only codes this game ships are merged, so the module cannot add a language.
func _merge_module_tables() -> void:
	var module := UTFKctHost.module_tables()
	for code: String in _tables:
		(_tables[code] as Dictionary).merge(module.get(code, {}), false)


## Saved choice, then the default, then English, so a stripped test fixture still gets a real locale.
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
