## The game's own settings on disk: trail, background, narration and language.
##
## The accessibility profile is the utfpr_kinect module's to save
## (UTFKctAccessibilityManager.load_profile / save_profile). What is left here
## is what only this game knows about, kept in user://settings.cfg.
##
## The only hard rule here is that nothing this class returns can ever be null
## or half-built. A missing file, a truncated file, a file someone edited by
## hand, a file with a string where a number should be: all of them produce
## working defaults and a warning, never a crash and never a stall in front of
## a player.
##
## Older builds kept these four values in the profile file next to the
## profile (user://profile.cfg here). Until settings.cfg exists they are read
## from wherever the module reads the profile, so an existing save keeps every
## value; the first save writes them to settings.cfg.
extends Node

## Emitted after any setting is saved.
signal settings_changed(settings: GameSettings)

const SETTINGS_PATH: String = "user://settings.cfg"
const SECTION_GAME: String = "game"
const SECTION_META: String = "meta"
## Where builds before the module split kept these settings: [profile] in the
## module's profile file (see _legacy_path).
const LEGACY_SECTION: String = "profile"

const KEY_TRAIL: String = "trail_style"
const KEY_BACKGROUND: String = "background_style"
const KEY_VOICE: String = "voice_instructions"
## Chosen language, read and written on LocalizationManager's behalf. Stored
## as the locale code ("en", "de"); whether the code is one the game ships is
## that manager's question, not this file's.
const KEY_LOCALE: String = "locale"

var _settings: GameSettings = null


func _ready() -> void:
	# Narration follows the saved switch from the first line the game speaks,
	# not only once the settings screen has been visited.
	_apply_voice(get_settings())
	settings_changed.connect(_apply_voice)


## Always returns usable settings. Loaded once, then shared.
func get_settings() -> GameSettings:
	if _settings == null:
		_settings = _read()
	return _settings


## Writes every setting and tells listeners. Pass nothing to save the shared
## settings after changing them in place.
func save_settings(settings: GameSettings = null) -> void:
	if settings != null:
		_settings = settings
	var current := get_settings()
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(SECTION_GAME, KEY_TRAIL, current.trail_style)
	config.set_value(SECTION_GAME, KEY_BACKGROUND, current.background_style)
	config.set_value(SECTION_GAME, KEY_VOICE, current.voice_instructions)
	if not current.locale.is_empty():
		config.set_value(SECTION_GAME, KEY_LOCALE, current.locale)
	config.set_value(SECTION_META, "saved_at", Time.get_unix_time_from_system())
	var err := config.save(SETTINGS_PATH)
	if err != OK:
		push_warning("SaveManager: could not write %s (error %d)." % [SETTINGS_PATH, err])
	settings_changed.emit(current)


## Forgets the loaded settings so the next read comes from disk. Tests use it
## after swapping files underneath.
func reload_settings() -> GameSettings:
	_settings = null
	return get_settings()


## The locale code the player chose last, or "" when none was saved.
func get_saved_locale() -> String:
	return get_settings().locale


## Records the chosen locale.
func save_locale(code: String) -> void:
	if code.is_empty():
		return
	get_settings().locale = code
	save_settings()


func _apply_voice(settings: GameSettings) -> void:
	AudioManager.set_narration_enabled(settings.voice_instructions)


func _read() -> GameSettings:
	var settings := GameSettings.new()
	var config := ConfigFile.new()
	var path := SETTINGS_PATH
	var section := SECTION_GAME
	if not FileAccess.file_exists(SETTINGS_PATH):
		# First run of this build over an older save: the values are still in
		# the combined profile file.
		path = _legacy_path()
		section = LEGACY_SECTION
		if not FileAccess.file_exists(path):
			return settings
	var err := config.load(path)
	if err != OK:
		push_warning("SaveManager: %s could not be read (error %d). Using default settings." % [path, err])
		return settings

	# Every read is type checked against the default, so one bad value costs
	# that one setting and nothing else.
	settings.trail_style = _read_choice(config, section, KEY_TRAIL, settings.trail_style,
		GameSettings.TRAIL_STYLE_COUNT)
	settings.background_style = _read_choice(config, section, KEY_BACKGROUND, settings.background_style,
		GameSettings.BACKGROUND_COUNT)
	settings.voice_instructions = _read_bool(config, section, KEY_VOICE, settings.voice_instructions)
	var locale: Variant = config.get_value(section, KEY_LOCALE, "")
	settings.locale = locale if typeof(locale) == TYPE_STRING else ""
	return settings


## The module's profile file, with the module's own fallback to the legacy
## user://profile.cfg, so this reads the same file the profile came from.
func _legacy_path() -> String:
	return UTFKctProfileStore.source_path(UTFKctSettings.profile_path())


## An option index. A value from a newer build with more options, or a
## hand-edited number, falls back to the default instead of indexing past
## the end of a list.
func _read_choice(config: ConfigFile, section: String, key: String, fallback: int, count: int) -> int:
	var value: Variant = config.get_value(section, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	var index := int(value)
	return index if index >= 0 and index < count else fallback


func _read_bool(config: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var value: Variant = config.get_value(section, key, fallback)
	if typeof(value) != TYPE_BOOL:
		return fallback
	return bool(value)
