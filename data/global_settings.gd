## Sizes and defaults shared by every screen. Change a value, save, and run the game.
## Energy Slice's own tuning lives in minigames/energy_slice/energy_slice_config.gd, and Sort it's in minigames/sort_it/sort_it_config.gd.
class_name GlobalSettings
extends RefCounted


## Scale of the hand art that follows each hand. 0.76 is the module default; 1.0 is the art's own size.
const HAND_SIZE := 0.76
## Scale of the selector, the ring that fills around the hand while it holds still on a target.
const SELECTOR_SIZE := 0.72
## Side of the module's hand art at scale 1.0, in pixels. The hand itself is about HAND_ART_FILL of that side.
const MODULE_HAND_ART := 128.0
const HAND_ART_FILL := 0.9
## Share of a game's hand marker the hand art takes; the rest is the ring that fills during a hold.
const MARKER_ART_SHARE := 0.75


## Each player points with both hands instead of one. Only used until someone
## picks a mode on the lobby or settings screen; that choice is saved and wins.
const TWO_HANDS_PER_PLAYER := false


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
	# Looked up at run time, so test scripts that name this class still compile before the autoloads exist.
	var tree := Engine.get_main_loop() as SceneTree
	var save: Node = tree.root.get_node_or_null(^"SaveManager") if tree != null else null
	var settings: Variant = save.call(&"get_settings") if save != null else null
	apply_cursor_size(int(settings.get("slice_hand_size")) if settings != null else CURSOR_SIZE_DEFAULT)
	var input_manager: Node = tree.root.get_node_or_null(^"UTFKctInputManager") if tree != null else null
	if input_manager != null and not _cursor_mode_saved():
		input_manager.call(&"set_cursor_mode", &"both_hands" if TWO_HANDS_PER_PLAYER else &"follow")


## The cursor size setting HAND_SIZE and SELECTOR_SIZE belong to, in pixels: Energy Slice's smallest hand sphere.
const CURSOR_SIZE_DEFAULT := 50


## Sets the module cursor for the player's cursor size, in pixels at 1080 p. Every hand cursor, selector and
## hand marker grows by size / CURSOR_SIZE_DEFAULT; open cursors follow on their next frame.
static func apply_cursor_size(pixels: int) -> void:
	var factor := float(maxi(pixels, 1)) / float(CURSOR_SIZE_DEFAULT)
	ProjectSettings.set_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_HAND_SCALE, HAND_SIZE * factor)
	ProjectSettings.set_setting(UTFKctSettings.PREFIX + UTFKctSettings.UI_SELECTOR_SCALE, SELECTOR_SIZE * factor)


## The hand cursor's height on screen at 1080 p for a cursor size setting. Every game draws its hands this big.
static func hand_pixels_for(cursor_size: int) -> float:
	return MODULE_HAND_ART * HAND_SIZE * float(cursor_size) / float(CURSOR_SIZE_DEFAULT) * HAND_ART_FILL


## Side of a hand marker a game draws itself, so its hand art is the module hand cursor's size.
static func hand_marker_side() -> float:
	return MODULE_HAND_ART * UTFKctSettings.hand_scale() / MARKER_ART_SHARE


static func _cursor_mode_saved() -> bool:
	var config := ConfigFile.new()
	if config.load(UTFKctSettings.bridge_config_path()) != OK:
		return false
	return config.has_section_key("multiplayer", "cursor_mode")
