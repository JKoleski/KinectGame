## The player's profile on disk, and which tutorials they have already seen.
##
## The only hard rule here is that nothing this class returns can ever be null
## or half-built. A missing file, a truncated file, a file someone edited by
## hand, a file with a string where a number should be: all of them produce a
## working default profile and a warning, never a crash and never a stall in
## front of a player.
extends Node

const PROFILE_PATH: String = "user://profile.cfg"
const SECTION_PROFILE: String = "profile"
const SECTION_TUTORIALS: String = "tutorials"
const SECTION_META: String = "meta"
## Chosen language, read and written on LocalizationManager's behalf. Stored
## as the locale code ("en", "de"); whether the code is one the game ships is
## that manager's question, not this file's.
const KEY_LOCALE: String = "locale"
## Highest day reached, under the meta section. A number, never a verdict.
const KEY_REACHED_DAY: String = "reached_day"
## Mirrors the minimum demonstrated range AccessibilityManager enforces. Kept
## local so loading a profile never depends on another autoload being ready.
const MINIMUM_SPAN: float = 0.06

var _tutorials: Dictionary = {}
var _tutorials_loaded: bool = false
## Set when the last load had to fall back. The calibration flow reads this to
## decide whether it is a first run.
var _last_load_was_default: bool = true


## Always returns a usable profile.
func load_profile() -> AccessibilityProfile:
	var profile := AccessibilityProfile.new()
	_last_load_was_default = true

	var config := ConfigFile.new()
	var err := config.load(PROFILE_PATH)
	if err != OK:
		if err != ERR_FILE_NOT_FOUND:
			push_warning(
				"SaveManager: %s could not be read (error %d). Using default settings."
				% [PROFILE_PATH, err]
			)
		return profile

	if not config.has_section(SECTION_PROFILE):
		push_warning("SaveManager: %s has no profile section. Using default settings." % PROFILE_PATH)
		return profile

	# Every read is type checked against the default, so one bad value costs
	# that one setting and nothing else.
	profile.preferred_hand = clampi(
		_read_int(config, "preferred_hand", profile.preferred_hand),
		0,
		GenericJoint.Id.HAND_RIGHT
	)
	profile.auto_hand = _read_bool(config, "auto_hand", profile.auto_hand)
	profile.left_limit = _read_float(config, "left_limit", profile.left_limit)
	profile.right_limit = _read_float(config, "right_limit", profile.right_limit)
	profile.down_limit = _read_float(config, "down_limit", profile.down_limit)
	profile.up_limit = _read_float(config, "up_limit", profile.up_limit)
	profile.movement_sensitivity = _read_float(config, "movement_sensitivity", profile.movement_sensitivity)
	profile.dwell_duration = _read_float(config, "dwell_duration", profile.dwell_duration)
	profile.input_smoothing = _read_float(config, "input_smoothing", profile.input_smoothing)
	profile.swipe_threshold = _read_float(config, "swipe_threshold", profile.swipe_threshold)
	profile.swipe_max_duration = _read_float(config, "swipe_max_duration", profile.swipe_max_duration)
	profile.dead_zone = _read_float(config, "dead_zone", profile.dead_zone)
	profile.seated_mode = _read_bool(config, "seated_mode", profile.seated_mode)
	profile.reduced_motion = _read_bool(config, "reduced_motion", profile.reduced_motion)
	profile.voice_instructions = _read_bool(config, "voice_instructions", profile.voice_instructions)
	profile.timers_enabled = _read_bool(config, "timers_enabled", profile.timers_enabled)

	_repair(profile)
	_last_load_was_default = false
	return profile


func save_profile(p: AccessibilityProfile) -> void:
	if p == null:
		push_warning("SaveManager: refusing to save a null profile.")
		return

	var config := ConfigFile.new()
	# Keep whatever else is already in the file, such as seen tutorials.
	config.load(PROFILE_PATH)

	config.set_value(SECTION_PROFILE, "preferred_hand", p.preferred_hand)
	config.set_value(SECTION_PROFILE, "auto_hand", p.auto_hand)
	config.set_value(SECTION_PROFILE, "left_limit", p.left_limit)
	config.set_value(SECTION_PROFILE, "right_limit", p.right_limit)
	config.set_value(SECTION_PROFILE, "down_limit", p.down_limit)
	config.set_value(SECTION_PROFILE, "up_limit", p.up_limit)
	config.set_value(SECTION_PROFILE, "movement_sensitivity", p.movement_sensitivity)
	config.set_value(SECTION_PROFILE, "dwell_duration", p.dwell_duration)
	config.set_value(SECTION_PROFILE, "input_smoothing", p.input_smoothing)
	config.set_value(SECTION_PROFILE, "swipe_threshold", p.swipe_threshold)
	config.set_value(SECTION_PROFILE, "swipe_max_duration", p.swipe_max_duration)
	config.set_value(SECTION_PROFILE, "dead_zone", p.dead_zone)
	config.set_value(SECTION_PROFILE, "seated_mode", p.seated_mode)
	config.set_value(SECTION_PROFILE, "reduced_motion", p.reduced_motion)
	config.set_value(SECTION_PROFILE, "voice_instructions", p.voice_instructions)
	config.set_value(SECTION_PROFILE, "timers_enabled", p.timers_enabled)
	config.set_value(SECTION_META, "saved_at", Time.get_unix_time_from_system())

	var err := config.save(PROFILE_PATH)
	if err != OK:
		push_warning("SaveManager: could not write %s (error %d)." % [PROFILE_PATH, err])
		return
	_last_load_was_default = false


## True when a real profile is on disk. The boot scene sends the player to
## calibration when this is false.
func has_profile() -> bool:
	if not FileAccess.file_exists(PROFILE_PATH):
		return false
	var config := ConfigFile.new()
	if config.load(PROFILE_PATH) != OK:
		return false
	return config.has_section_key(SECTION_PROFILE, "left_limit")


func mark_tutorial_seen(id: StringName) -> void:
	if String(id).is_empty():
		return
	_ensure_tutorials()
	if _tutorials.get(id, false):
		return
	_tutorials[id] = true
	var config := ConfigFile.new()
	config.load(PROFILE_PATH)
	config.set_value(SECTION_TUTORIALS, String(id), true)
	var err := config.save(PROFILE_PATH)
	if err != OK:
		push_warning("SaveManager: could not record tutorial \"%s\" (error %d)." % [String(id), err])


func has_seen_tutorial(id: StringName) -> bool:
	_ensure_tutorials()
	return bool(_tutorials.get(id, false))


## The locale code the player chose last, or "" when none was saved. Type
## checked like every other read here, so a hand-edited file costs the value
## and not a crash.
func get_saved_locale() -> String:
	if not FileAccess.file_exists(PROFILE_PATH):
		return ""
	var config := ConfigFile.new()
	if config.load(PROFILE_PATH) != OK:
		return ""
	var value: Variant = config.get_value(SECTION_PROFILE, KEY_LOCALE, "")
	if typeof(value) != TYPE_STRING:
		return ""
	return value


## Records the chosen locale without touching anything else in the file.
func save_locale(code: String) -> void:
	if code.is_empty():
		return
	var config := ConfigFile.new()
	config.load(PROFILE_PATH)
	config.set_value(SECTION_PROFILE, KEY_LOCALE, code)
	var err := config.save(PROFILE_PATH)
	if err != OK:
		push_warning("SaveManager: could not record locale \"%s\" (error %d)." % [code, err])


## Records the highest day the player has reached, so the menu can say where
## they got to without keeping a session alive. Never decreases.
func record_reached_day(day: int) -> void:
	if day <= get_reached_day():
		return
	var config := ConfigFile.new()
	config.load(PROFILE_PATH)
	config.set_value(SECTION_META, KEY_REACHED_DAY, day)
	var err := config.save(PROFILE_PATH)
	if err != OK:
		push_warning("SaveManager: could not record day %d (error %d)." % [day, err])


## The highest day on record, or 1 when nothing was recorded yet.
func get_reached_day() -> int:
	if not FileAccess.file_exists(PROFILE_PATH):
		return 1
	var config := ConfigFile.new()
	if config.load(PROFILE_PATH) != OK:
		return 1
	var value: Variant = config.get_value(SECTION_META, KEY_REACHED_DAY, 1)
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return 1
	return maxi(1, int(value))


## Deletes the saved profile. Used by the recalibrate shortcut.
func clear_profile() -> void:
	if FileAccess.file_exists(PROFILE_PATH):
		DirAccess.remove_absolute(PROFILE_PATH)
	_tutorials.clear()
	_tutorials_loaded = false
	_last_load_was_default = true


func last_load_used_defaults() -> bool:
	return _last_load_was_default


func _ensure_tutorials() -> void:
	if _tutorials_loaded:
		return
	_tutorials_loaded = true
	_tutorials.clear()
	var config := ConfigFile.new()
	if config.load(PROFILE_PATH) != OK:
		return
	if not config.has_section(SECTION_TUTORIALS):
		return
	for key: String in config.get_section_keys(SECTION_TUTORIALS):
		_tutorials[StringName(key)] = bool(config.get_value(SECTION_TUTORIALS, key, false))


## Last line of defence against values that parse but make no sense, such as a
## hand-edited file with inverted limits or a zero-length dwell.
func _repair(p: AccessibilityProfile) -> void:
	if p.right_limit < p.left_limit:
		var swap := p.left_limit
		p.left_limit = p.right_limit
		p.right_limit = swap
	if p.up_limit < p.down_limit:
		var swap_v := p.down_limit
		p.down_limit = p.up_limit
		p.up_limit = swap_v
	if absf(p.right_limit - p.left_limit) < MINIMUM_SPAN:
		p.left_limit = -0.35
		p.right_limit = 0.35
	if absf(p.up_limit - p.down_limit) < MINIMUM_SPAN:
		p.down_limit = -0.30
		p.up_limit = 0.25
	p.dwell_duration = clampf(p.dwell_duration, 0.3, 10.0)
	p.input_smoothing = clampf(p.input_smoothing, 0.0, 0.9)
	p.swipe_threshold = clampf(p.swipe_threshold, 0.02, 0.9)
	p.swipe_max_duration = clampf(p.swipe_max_duration, 0.1, 5.0)
	p.dead_zone = clampf(p.dead_zone, 0.0, 0.3)
	p.movement_sensitivity = clampf(p.movement_sensitivity, 0.1, 5.0)
	if not GenericJoint.is_hand(p.preferred_hand):
		p.preferred_hand = GenericJoint.Id.HAND_RIGHT


func _read_float(config: ConfigFile, key: String, fallback: float) -> float:
	var value: Variant = config.get_value(SECTION_PROFILE, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


func _read_int(config: ConfigFile, key: String, fallback: int) -> int:
	var value: Variant = config.get_value(SECTION_PROFILE, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	return int(value)


func _read_bool(config: ConfigFile, key: String, fallback: bool) -> bool:
	var value: Variant = config.get_value(SECTION_PROFILE, key, fallback)
	if typeof(value) != TYPE_BOOL:
		return fallback
	return bool(value)
