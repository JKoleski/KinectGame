## The multiplayer settings UTFKctInputManager persists, and its command-line flags.
##
## They live beside the bridge debug settings, in their own [multiplayer]
## section of the supervisor's config file
## (utfpr_kinect/storage/bridge_config_path). Only the keys a player changes are
## written, one at a time, so command-line overrides meant for one run never
## stick. Before anything is saved, the defaults come from the
## utfpr_kinect/multiplayer/* project settings.
extends RefCounted

const SECTION := "multiplayer"

## follow: one cursor per seated player, on whichever hand that player raises.
## both_hands: two cursors per seated player.
const CURSOR_MODE_FOLLOW: StringName = &"follow"
const CURSOR_MODE_BOTH_HANDS: StringName = &"both_hands"
const CURSOR_MODES: Array[StringName] = [CURSOR_MODE_FOLLOW, CURSOR_MODE_BOTH_HANDS]
const DEFAULT_CURSOR_MODE: StringName = CURSOR_MODE_FOLLOW
## Raising a hand is the default because nobody does it by accident.
## stand_still and either stay available as an explicit setting.
const DEFAULT_JOIN_MODE: StringName = UTFKctPlayerRoster.JOIN_RAISE_HAND


## utfpr_kinect/multiplayer/join_mode, or [constant DEFAULT_JOIN_MODE] when the
## setting names no join mode.
static func default_join_mode() -> StringName:
	var mode := StringName(UTFKctSettings.get_string(UTFKctSettings.JOIN_MODE))
	return mode if UTFKctPlayerRoster.JOIN_MODES.has(mode) else DEFAULT_JOIN_MODE


## utfpr_kinect/multiplayer/cursor_mode, or [constant DEFAULT_CURSOR_MODE].
static func default_cursor_mode() -> StringName:
	var mode := StringName(UTFKctSettings.get_string(UTFKctSettings.CURSOR_MODE))
	return mode if CURSOR_MODES.has(mode) else DEFAULT_CURSOR_MODE


## utfpr_kinect/multiplayer/max_players, 1..6.
static func default_max_players() -> int:
	return clampi(UTFKctSettings.get_int(UTFKctSettings.MAX_PLAYERS), 1, UTFKctPlayerRoster.HARD_MAX_PLAYERS)


## The saved settings as {enabled, join_mode, cursor_mode}, or an empty
## dictionary when the file cannot be read. join_mode is returned as saved, for
## the roster to accept or refuse; cursor_mode is left out unless it is valid.
static func load_saved(path: String) -> Dictionary:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return {}
	var saved := {
		"enabled": bool(config.get_value(SECTION, "enabled", false)),
		"join_mode": StringName(str(config.get_value(SECTION, "join_mode", default_join_mode()))),
	}
	var mode := StringName(str(config.get_value(SECTION, "cursor_mode", default_cursor_mode())))
	if CURSOR_MODES.has(mode):
		saved["cursor_mode"] = mode
	return saved


## Writes one key and leaves the others as saved.
static func save_value(path: String, key: String, value: Variant) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, key, value)
	UTFKctSettings.save_config(config, path)


## --multiplayer / --no-multiplayer, --join-mode=raise_hand|stand_still|either,
## --cursor-mode=follow|both_hands, --max-players=N and --accept-joins (dev:
## seat players outside the lobby), for this run only. Returns only the flags
## given, under the keys multiplayer, join_mode, cursor_mode, max_players and
## accept_joins. The last valid value of a flag wins; unknown modes are ignored.
static func parse_cmdline(args: PackedStringArray) -> Dictionary:
	var found := {}
	for arg in args:
		if arg == "--multiplayer":
			found["multiplayer"] = true
		elif arg == "--no-multiplayer":
			found["multiplayer"] = false
		elif arg == "--accept-joins":
			found["accept_joins"] = true
		elif arg.begins_with("--cursor-mode="):
			var cursor_mode := StringName(arg.get_slice("=", 1))
			if CURSOR_MODES.has(cursor_mode):
				found["cursor_mode"] = cursor_mode
		elif arg.begins_with("--join-mode="):
			var join_mode := StringName(arg.get_slice("=", 1))
			if UTFKctPlayerRoster.JOIN_MODES.has(join_mode):
				found["join_mode"] = join_mode
		elif arg.begins_with("--max-players="):
			found["max_players"] = clampi(int(arg.get_slice("=", 1)), 1, UTFKctPlayerRoster.HARD_MAX_PLAYERS)
	return found
