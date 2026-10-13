## The player's accessibility profile on disk.
##
## The only hard rule here is that nothing this class returns can ever be null
## or half-built. A missing file, a truncated file, a file someone edited by
## hand, a file with a string where a number should be: all of them produce a
## working default profile and a warning, never a crash and never a stall in
## front of a player.
##
## The file path comes from utfpr_kinect/storage/profile_path. Only the
## [profile] keys listed in [constant KEYS] belong to the module. Any other key
## or section in the file is left as it is, so a host game can keep its own
## settings in the same file.
class_name UTFKctProfileStore
extends RefCounted

const SECTION_PROFILE: String = "profile"
const SECTION_META: String = "meta"
## Keys older builds wrote that no longer mean anything. They are ignored on
## load and dropped on the next save, so an old file still loads cleanly.
const LEGACY_KEYS: PackedStringArray = ["preferred_hand", "auto_hand", "timers_enabled"]
## Where builds before the module split kept the profile. read() and exists()
## fall back to it while the configured path has no file, so changing
## utfpr_kinect/storage/profile_path does not send an existing player back to
## calibration. Nothing is written here: the next save goes to the configured
## path.
const LEGACY_PATH: String = "user://profile.cfg"


## Always returns a usable profile. [param report] receives "loaded": true
## when the values came from the file rather than the defaults.
static func read(path: String, report: Dictionary = {}) -> UTFKctAccessibilityProfile:
	var profile := UTFKctAccessibilityProfile.new()
	report["loaded"] = false

	var source := source_path(path)
	var config := ConfigFile.new()
	var err := config.load(source)
	if err != OK:
		if err != ERR_FILE_NOT_FOUND:
			push_warning(
				"UTFKctProfileStore: %s could not be read (error %d). Using default settings."
				% [source, err]
			)
		return profile

	if not config.has_section(SECTION_PROFILE):
		push_warning("UTFKctProfileStore: %s has no profile section. Using default settings." % source)
		return profile

	# Every read is type checked against the default, so one bad value costs
	# that one setting and nothing else.
	profile.left_limit = _read_float(config, "left_limit", profile.left_limit)
	profile.right_limit = _read_float(config, "right_limit", profile.right_limit)
	profile.down_limit = _read_float(config, "down_limit", profile.down_limit)
	profile.up_limit = _read_float(config, "up_limit", profile.up_limit)
	profile.movement_sensitivity = _read_float(config, "movement_sensitivity", profile.movement_sensitivity)
	profile.dwell_duration = _read_float(config, "dwell_duration", profile.dwell_duration)
	profile.input_smoothing = _read_float(config, "input_smoothing", profile.input_smoothing)
	profile.smoothing_chosen = _read_bool(config, "smoothing_chosen", profile.smoothing_chosen)
	profile.swipe_threshold = _read_float(config, "swipe_threshold", profile.swipe_threshold)
	profile.swipe_max_duration = _read_float(config, "swipe_max_duration", profile.swipe_max_duration)
	profile.dead_zone = _read_float(config, "dead_zone", profile.dead_zone)
	profile.seated_mode = _read_bool(config, "seated_mode", profile.seated_mode)
	profile.reduced_motion = _read_bool(config, "reduced_motion", profile.reduced_motion)

	repair(profile)
	report["loaded"] = true
	return profile


## Writes the module keys and leaves every other key in the file alone.
static func write(p: UTFKctAccessibilityProfile, path: String) -> Error:
	if p == null:
		push_warning("UTFKctProfileStore: refusing to save a null profile.")
		return ERR_INVALID_PARAMETER

	var config := ConfigFile.new()
	# Keep whatever else is already in the file, such as a host's own keys.
	config.load(path)

	for key in LEGACY_KEYS:
		if config.has_section_key(SECTION_PROFILE, key):
			config.erase_section_key(SECTION_PROFILE, key)
	config.set_value(SECTION_PROFILE, "left_limit", p.left_limit)
	config.set_value(SECTION_PROFILE, "right_limit", p.right_limit)
	config.set_value(SECTION_PROFILE, "down_limit", p.down_limit)
	config.set_value(SECTION_PROFILE, "up_limit", p.up_limit)
	config.set_value(SECTION_PROFILE, "movement_sensitivity", p.movement_sensitivity)
	config.set_value(SECTION_PROFILE, "dwell_duration", p.dwell_duration)
	config.set_value(SECTION_PROFILE, "input_smoothing", p.input_smoothing)
	config.set_value(SECTION_PROFILE, "smoothing_chosen", p.smoothing_chosen)
	config.set_value(SECTION_PROFILE, "swipe_threshold", p.swipe_threshold)
	config.set_value(SECTION_PROFILE, "swipe_max_duration", p.swipe_max_duration)
	config.set_value(SECTION_PROFILE, "dead_zone", p.dead_zone)
	config.set_value(SECTION_PROFILE, "seated_mode", p.seated_mode)
	config.set_value(SECTION_PROFILE, "reduced_motion", p.reduced_motion)
	config.set_value(SECTION_META, "saved_at", Time.get_unix_time_from_system())

	var err := UTFKctSettings.save_config(config, path)
	if err != OK:
		push_warning("UTFKctProfileStore: could not write %s (error %d)." % [path, err])
	return err


## The file read() and exists() look at: [param path] when it exists, else
## [constant LEGACY_PATH] when that exists, else [param path].
static func source_path(path: String) -> String:
	if path == LEGACY_PATH or FileAccess.file_exists(path) or not FileAccess.file_exists(LEGACY_PATH):
		return path
	return LEGACY_PATH


## True when a calibrated profile is on disk. A host sends a first-time player
## to calibration when this is false.
static func exists(path: String) -> bool:
	var source := source_path(path)
	if not FileAccess.file_exists(source):
		return false
	var config := ConfigFile.new()
	if config.load(source) != OK:
		return false
	return config.has_section_key(SECTION_PROFILE, "left_limit")


## Last line of defence against values that parse but make no sense, such as a
## hand-edited file with inverted limits or a zero-length dwell.
static func repair(p: UTFKctAccessibilityProfile) -> void:
	if p.right_limit < p.left_limit:
		var swap := p.left_limit
		p.left_limit = p.right_limit
		p.right_limit = swap
	if p.up_limit < p.down_limit:
		var swap_v := p.down_limit
		p.down_limit = p.up_limit
		p.up_limit = swap_v
	if absf(p.right_limit - p.left_limit) < UTFKctAccessibilityProfile.MINIMUM_SPAN:
		p.left_limit = UTFKctAccessibilityProfile.DEFAULT_LEFT_LIMIT
		p.right_limit = UTFKctAccessibilityProfile.DEFAULT_RIGHT_LIMIT
	if absf(p.up_limit - p.down_limit) < UTFKctAccessibilityProfile.MINIMUM_SPAN:
		p.down_limit = UTFKctAccessibilityProfile.DEFAULT_DOWN_LIMIT
		p.up_limit = UTFKctAccessibilityProfile.DEFAULT_UP_LIMIT
	p.dwell_duration = clampf(p.dwell_duration, 0.3, 10.0)
	p.input_smoothing = clampf(p.input_smoothing, 0.0, 0.9)
	p.swipe_threshold = clampf(p.swipe_threshold, 0.02, 0.9)
	p.swipe_max_duration = clampf(p.swipe_max_duration, 0.1, 5.0)
	p.dead_zone = clampf(p.dead_zone, 0.0, 0.3)
	p.movement_sensitivity = clampf(p.movement_sensitivity, 0.1, 5.0)


static func _read_float(config: ConfigFile, key: String, fallback: float) -> float:
	var value: Variant = config.get_value(SECTION_PROFILE, key, fallback)
	var t := typeof(value)
	if t != TYPE_FLOAT and t != TYPE_INT:
		return fallback
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return fallback
	return number


static func _read_bool(config: ConfigFile, key: String, fallback: bool) -> bool:
	var value: Variant = config.get_value(SECTION_PROFILE, key, fallback)
	if typeof(value) != TYPE_BOOL:
		return fallback
	return bool(value)
