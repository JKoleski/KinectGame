## The game's own settings on disk: difficulty, look, fonts, narration and language.
## Nothing this class returns is ever null: a missing or malformed file gives defaults and a warning.
## Until settings.cfg exists, the values are read from the module's profile file, where older builds kept them.
extends Node

## Emitted after any setting is saved.
signal settings_changed(settings: GameSettings)

const SETTINGS_PATH: String = "user://settings.cfg"
const SECTION_GAME: String = "game"
const SECTION_META: String = "meta"
## The section older builds used in the module's profile file (see _legacy_path).
const LEGACY_SECTION: String = "profile"

const KEY_TRAIL: String = "trail_style"
const KEY_BACKGROUND: String = "background_style"
const KEY_VOICE: String = "voice_instructions"
const KEY_DIFFICULTY: String = "difficulty"
const KEY_SORT_IT_REMOVE_HARD: String = "sort_it_remove_hard_items"
const KEY_TRAFFIC_ONE_SIGNAL: String = "traffic_one_signal"
const KEY_MODEL_STYLE: String = "model_style"
const KEY_EXTRA_GRAPHICS: String = "extra_graphics"
const KEY_DYSLEXIC_FONT: String = "dyslexic_font"
const KEY_SLICE_HAND_SIZE: String = "slice_hand_size"
const KEY_VOLUME: String = "volume"
const KEY_MUSIC_VOLUME: String = "music_volume"
const KEY_VOICE_VOLUME: String = "voice_volume"
const KEY_VOICE_SPEED: String = "voice_speed"
## Locale code ("en", "de"), stored for LocalizationManager, which decides whether the game ships it.
const KEY_LOCALE: String = "locale"
const SliceConfig = preload("res://minigames/energy_slice/energy_slice_config.gd")

var _settings: GameSettings = null


func _ready() -> void:
	# Narration follows the saved switch from the first line, not only after the settings screen.
	_apply_voice(get_settings())
	settings_changed.connect(_apply_voice)
	_apply_volume(get_settings())
	settings_changed.connect(_apply_volume)
	settings_changed.connect(_apply_cursor_size)
	GameFonts.apply(get_settings().dyslexic_font)
	settings_changed.connect(_apply_font)


## Always returns usable settings. Loaded once, then shared.
func get_settings() -> GameSettings:
	if _settings == null:
		_settings = _read()
	return _settings


## Writes every setting and tells listeners. Pass nothing to save the shared settings after changing them in place.
func save_settings(settings: GameSettings = null) -> void:
	if settings != null:
		_settings = settings
	var current := get_settings()
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(SECTION_GAME, KEY_TRAIL, current.trail_style)
	config.set_value(SECTION_GAME, KEY_BACKGROUND, current.background_style)
	config.set_value(SECTION_GAME, KEY_VOICE, current.voice_instructions)
	config.set_value(SECTION_GAME, KEY_DIFFICULTY, current.difficulty)
	config.set_value(SECTION_GAME, KEY_SORT_IT_REMOVE_HARD, current.sort_it_remove_hard_items)
	config.set_value(SECTION_GAME, KEY_TRAFFIC_ONE_SIGNAL, current.traffic_one_signal)
	config.set_value(SECTION_GAME, KEY_MODEL_STYLE, current.model_style)
	config.set_value(SECTION_GAME, KEY_EXTRA_GRAPHICS, current.extra_graphics)
	config.set_value(SECTION_GAME, KEY_DYSLEXIC_FONT, current.dyslexic_font)
	config.set_value(SECTION_GAME, KEY_SLICE_HAND_SIZE, current.slice_hand_size)
	config.set_value(SECTION_GAME, KEY_VOLUME, current.volume)
	config.set_value(SECTION_GAME, KEY_MUSIC_VOLUME, current.music_volume)
	config.set_value(SECTION_GAME, KEY_VOICE_VOLUME, current.voice_volume)
	config.set_value(SECTION_GAME, KEY_VOICE_SPEED, current.voice_speed)
	if not current.locale.is_empty():
		config.set_value(SECTION_GAME, KEY_LOCALE, current.locale)
	config.set_value(SECTION_META, "saved_at", Time.get_unix_time_from_system())
	var err := config.save(SETTINGS_PATH)
	if err != OK:
		push_warning("SaveManager: could not write %s (error %d)." % [SETTINGS_PATH, err])
	settings_changed.emit(current)


## Forgets the loaded settings so the next read comes from disk.
func reload_settings() -> GameSettings:
	_settings = null
	return get_settings()


## The locale code the player chose last, or "" when none was saved.
func get_saved_locale() -> String:
	return get_settings().locale


func save_locale(code: String) -> void:
	if code.is_empty():
		return
	get_settings().locale = code
	save_settings()


func _apply_voice(settings: GameSettings) -> void:
	AudioManager.set_narration_enabled(settings.voice_instructions)


func _apply_cursor_size(settings: GameSettings) -> void:
	GlobalSettings.apply_cursor_size(settings.slice_hand_size)


func _apply_volume(settings: GameSettings) -> void:
	AudioManager.set_volume(settings.volume)
	AudioManager.set_music_volume(settings.music_volume)
	AudioManager.set_voice_volume(settings.voice_volume)
	AudioManager.set_voice_speed(settings.voice_speed)


func _apply_font(settings: GameSettings) -> void:
	GameFonts.apply(settings.dyslexic_font)


func _read() -> GameSettings:
	var settings := GameSettings.new()
	var config := ConfigFile.new()
	var path := SETTINGS_PATH
	var section := SECTION_GAME
	if not FileAccess.file_exists(SETTINGS_PATH):
		# An older save still keeps the values in the combined profile file.
		path = _legacy_path()
		section = LEGACY_SECTION
		if not FileAccess.file_exists(path):
			return settings
	var err := config.load(path)
	if err != OK:
		push_warning("SaveManager: %s could not be read (error %d). Using default settings." % [path, err])
		return settings

	# Each read is type checked, so one bad value costs only that setting.
	settings.trail_style = _read_choice(config, section, KEY_TRAIL, settings.trail_style,
		GameSettings.TRAILS.size())
	settings.background_style = _read_choice(config, section, KEY_BACKGROUND, settings.background_style,
		GameSettings.BACKGROUNDS.size())
	settings.voice_instructions = _read_bool(config, section, KEY_VOICE, settings.voice_instructions)
	settings.difficulty = _read_choice(config, section, KEY_DIFFICULTY, settings.difficulty,
		GameSettings.DIFFICULTIES.size())
	settings.sort_it_remove_hard_items = _read_bool(config, section, KEY_SORT_IT_REMOVE_HARD, settings.sort_it_remove_hard_items)
	settings.traffic_one_signal = _read_bool(config, section, KEY_TRAFFIC_ONE_SIGNAL, settings.traffic_one_signal)
	settings.model_style = _read_choice(config, section, KEY_MODEL_STYLE, settings.model_style,
		GameSettings.MODEL_STYLES.size())
	settings.extra_graphics = _read_bool(config, section, KEY_EXTRA_GRAPHICS, settings.extra_graphics)
	settings.dyslexic_font = _read_bool(config, section, KEY_DYSLEXIC_FONT, settings.dyslexic_font)
	settings.slice_hand_size = _read_clamped(config, section, KEY_SLICE_HAND_SIZE, settings.slice_hand_size,
		SliceConfig.HAND_SIZE_MIN, SliceConfig.HAND_SIZE_MAX)
	settings.volume = _read_clamped(config, section, KEY_VOLUME, settings.volume, 0, 100)
	settings.music_volume = _read_clamped(config, section, KEY_MUSIC_VOLUME, settings.music_volume, 0, 100)
	settings.voice_volume = _read_clamped(config, section, KEY_VOICE_VOLUME, settings.voice_volume, 0, 100)
	settings.voice_speed = _read_clamped(config, section, KEY_VOICE_SPEED, settings.voice_speed,
		-GameSettings.VOICE_SPEED_LIMIT, GameSettings.VOICE_SPEED_LIMIT)
	var locale: Variant = config.get_value(section, KEY_LOCALE, "")
	settings.locale = locale if typeof(locale) == TYPE_STRING else ""
	return settings


## The same file the module read the profile from, including its legacy fallback.
func _legacy_path() -> String:
	return UTFKctProfileStore.source_path(UTFKctSettings.profile_path())


## An option index. An out-of-range value from a newer build or a hand edit falls back to the default.
func _read_choice(config: ConfigFile, section: String, key: String, fallback: int, count: int) -> int:
	var value: Variant = config.get_value(section, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	var index := int(value)
	return index if index >= 0 and index < count else fallback


## A number kept inside its range. A value that is not a number falls back to the default.
func _read_clamped(config: ConfigFile, section: String, key: String, fallback: int, low: int, high: int) -> int:
	var value: Variant = config.get_value(section, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	return clampi(int(value), low, high)


func _read_bool(config: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var value: Variant = config.get_value(section, key, fallback)
	if typeof(value) != TYPE_BOOL:
		return fallback
	return bool(value)
