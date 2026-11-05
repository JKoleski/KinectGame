## Sizes and defaults shared by every screen. Change a value, save, and run the game.
## Energy Slice's own tuning lives in minigames/energy_slice/energy_slice_config.gd, and Sort it's in minigames/sort_it/sort_it_config.gd.
class_name GlobalSettings
extends RefCounted


# --- Hand cursor --------------------------------------------------------------

## Scale of the hand art that follows each hand. 0.76 is the module default; 1.0 is the art's own size.
const HAND_SIZE := 0.76
## Scale of the selector, the ring that fills around the hand while it holds still on a target.
const SELECTOR_SIZE := 0.72


# --- Play together ------------------------------------------------------------

## Each player points with both hands instead of one. Only used until someone
## picks a mode on the lobby or settings screen; that choice is saved and wins.
const TWO_HANDS_PER_PLAYER := false


# --- Energy Slice effects -----------------------------------------------------

## Combo fire on the hands even with "Extra graphics" off. Reduced motion still keeps it to a still glow.
const COMBO_FIRE_ALWAYS := true
## Sparks thrown by each cut, and their size range in pixels at 1080 p.
const CUT_SPARKS := 18
const CUT_SPARK_SIZE_MIN := 5.0
const CUT_SPARK_SIZE_MAX := 12.0
## Seconds a cut's sparks and flash ring last.
const CUT_SPARK_SECONDS := 0.6


## Hands the values above to the utfpr_kinect module. GameManager calls it once at startup.
static func apply() -> void:
	ProjectSettings.set_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_HAND_SCALE, HAND_SIZE)
	ProjectSettings.set_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_SELECTOR_SCALE, SELECTOR_SIZE)
	# Looked up at run time, so test scripts that name this class still compile before the autoloads exist.
	var tree := Engine.get_main_loop() as SceneTree
	var input_manager: Node = tree.root.get_node_or_null(^"UTFKctInputManager") if tree != null else null
	if input_manager != null and not _cursor_mode_saved():
		input_manager.call(&"set_cursor_mode", &"both_hands" if TWO_HANDS_PER_PLAYER else &"follow")


static func _cursor_mode_saved() -> bool:
	var config := ConfigFile.new()
	if config.load(UTFKctSettings.bridge_config_path()) != OK:
		return false
	return config.has_section_key("multiplayer", "cursor_mode")
