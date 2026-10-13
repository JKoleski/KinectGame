## The module's project settings, read with a fallback to the module default.
##
## Every setting lives under utfpr_kinect/ in Project Settings. The editor
## plugin registers them with these defaults and hints; a game that never
## enables the plugin still gets the defaults, because every read here passes
## its own default to ProjectSettings.get_setting.
class_name UTFKctSettings
extends RefCounted

const PREFIX := "utfpr_kinect/"

const PROFILE_PATH := "storage/profile_path"
const BRIDGE_CONFIG_PATH := "storage/bridge_config_path"
const BRIDGE_EDITOR_ROOT := "bridge/editor_root"
const BRIDGE_EXPORT_SUBFOLDER := "bridge/export_subfolder"
const BRIDGE_UDP_PORT := "bridge/udp_port"
const BRIDGE_AUTOSTART := "bridge/autostart"
const BRIDGE_DEFAULT_VARIANT := "bridge/default_variant"
const MAX_PLAYERS := "multiplayer/max_players"
const JOIN_MODE := "multiplayer/join_mode"
const CURSOR_MODE := "multiplayer/cursor_mode"
const UI_THEME := "ui/theme"

const DEFAULT_THEME := "res://addons/utfpr_kinect/ui/theme/utfpr_kinect_theme.tres"

## One warning per process for a theme path that does not load.
static var _theme_warned: bool = false

## name, default, and the property hint the plugin registers. One table so the
## plugin and the readers cannot disagree about a default.
const TABLE: Array[Dictionary] = [
	{"name": PROFILE_PATH, "default": "user://utfpr_kinect/profile.cfg",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_NONE, "hint_string": ""},
	{"name": BRIDGE_CONFIG_PATH, "default": "user://utfpr_kinect/bridge.cfg",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_NONE, "hint_string": ""},
	{"name": BRIDGE_EDITOR_ROOT, "default": "addons/utfpr_kinect/bridge",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_NONE, "hint_string": ""},
	{"name": BRIDGE_EXPORT_SUBFOLDER, "default": "bridge",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_NONE, "hint_string": ""},
	{"name": BRIDGE_UDP_PORT, "default": 27015,
		"type": TYPE_INT, "hint": PROPERTY_HINT_RANGE, "hint_string": "1024,65535"},
	{"name": BRIDGE_AUTOSTART, "default": true,
		"type": TYPE_BOOL, "hint": PROPERTY_HINT_NONE, "hint_string": ""},
	{"name": BRIDGE_DEFAULT_VARIANT, "default": "auto",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "auto,v2,v1,sim"},
	{"name": MAX_PLAYERS, "default": 6,
		"type": TYPE_INT, "hint": PROPERTY_HINT_RANGE, "hint_string": "1,6"},
	{"name": JOIN_MODE, "default": "raise_hand",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "raise_hand,stand_still,either"},
	{"name": CURSOR_MODE, "default": "follow",
		"type": TYPE_STRING, "hint": PROPERTY_HINT_ENUM, "hint_string": "follow,both_hands"},
	{"name": UI_THEME, "default": DEFAULT_THEME,
		"type": TYPE_STRING, "hint": PROPERTY_HINT_FILE, "hint_string": "*.tres,*.res"},
]


## The value of utfpr_kinect/[param setting], or its table default.
static func get_value(setting: String) -> Variant:
	return ProjectSettings.get_setting(PREFIX + setting, default_of(setting))


static func default_of(setting: String) -> Variant:
	for entry in TABLE:
		if entry["name"] == setting:
			return entry["default"]
	return null


static func get_string(setting: String) -> String:
	var value: Variant = get_value(setting)
	var fallback: Variant = default_of(setting)
	if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
		return str(fallback)
	return value if not str(value).is_empty() else str(fallback)


static func get_int(setting: String) -> int:
	var value: Variant = get_value(setting)
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return int(default_of(setting))
	return int(value)


static func get_bool(setting: String) -> bool:
	var value: Variant = get_value(setting)
	if typeof(value) != TYPE_BOOL:
		return bool(default_of(setting))
	return bool(value)


static func profile_path() -> String:
	return get_string(PROFILE_PATH)


static func bridge_config_path() -> String:
	return get_string(BRIDGE_CONFIG_PATH)


static func udp_port() -> int:
	return clampi(get_int(BRIDGE_UDP_PORT), 1, 65535)


## The theme module screens apply to their root.
##
## - utfpr_kinect/ui/theme unset: the module theme.
## - Set to a path that loads as a Theme: that theme.
## - Set to a path that does not load: a warning, then the module theme.
## - Set to "": null. Screens then set no root theme and inherit the project
##   theme (or their parent's), which is how a host opts out.
static func ui_theme() -> Theme:
	var value: Variant = get_value(UI_THEME)
	var is_text := typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME
	var path := str(value).strip_edges() if is_text else DEFAULT_THEME
	if path.is_empty():
		return null
	if ResourceLoader.exists(path):
		var theme := load(path) as Theme
		if theme != null:
			return theme
	if not _theme_warned:
		_theme_warned = true
		push_warning("UTFKctSettings: %s%s = \"%s\" is not a Theme. Using the module theme."
			% [PREFIX, UI_THEME, path])
	if ResourceLoader.exists(DEFAULT_THEME):
		return load(DEFAULT_THEME) as Theme
	return null


## Writes [param config] to [param path], creating the parent folder first so a
## path like user://utfpr_kinect/profile.cfg works on a fresh install.
static func save_config(config: ConfigFile, path: String) -> Error:
	var folder := path.get_base_dir()
	if not folder.is_empty() and not DirAccess.dir_exists_absolute(folder):
		var made := DirAccess.make_dir_recursive_absolute(folder)
		if made != OK:
			return made
	return config.save(path)
