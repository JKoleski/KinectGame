## The game's own settings, saved by SaveManager. The accessibility profile belongs to the module and is saved there.
class_name GameSettings
extends RefCounted

## Voice speed changes in steps of this many percent, at most VOICE_SPEED_LIMIT either way.
const VOICE_SPEED_STEP := 5
const VOICE_SPEED_LIMIT := 30

## The hand trail looks, in trail_style order. Saved values outside this table fall back to the first entry.
const TRAILS: Array[Dictionary] = [
	{"key": &"ui.accessibility.trail.blue",
		"core": Color("e8f6ff"), "edge": Color("2f7dff"), "glow": Color("3d8bff")},
	{"key": &"ui.accessibility.trail.orange",
		"core": Color("fff0dc"), "edge": Color("ff6414"), "glow": Color("ff7a2e")},
	{"key": &"ui.accessibility.trail.green",
		"core": Color("eaffdf"), "edge": Color("20c048"), "glow": Color("3ce05e")},
	{"key": &"ui.accessibility.trail.purple",
		"core": Color("fbeaff"), "edge": Color("a23cf0"), "glow": Color("b85cff")},
]
## The playfield backgrounds, in background_style order. Saved values outside this table fall back to the first entry.
## The mid and light tints dim the tile so white text, orbs and trails keep their contrast.
const BACKGROUNDS: Array[Dictionary] = [
	{"key": &"ui.accessibility.background.dark",
		"texture": preload("res://assets/ui/backgrounds/leaves_dark.webp"), "tint": Color(1.0, 1.0, 1.0)},
	{"key": &"ui.accessibility.background.mid",
		"texture": preload("res://assets/ui/backgrounds/leaves_mid.webp"), "tint": Color(0.62, 0.66, 0.64)},
	{"key": &"ui.accessibility.background.light",
		"texture": preload("res://assets/ui/backgrounds/leaves_light.webp"), "tint": Color(0.80, 0.84, 0.80)},
]

const DIFFICULTY_EASY := 0
const DIFFICULTY_NORMAL := 1
const DIFFICULTY_HARD := 2
## In difficulty order: the name key the settings page shows.
const DIFFICULTIES: Array[Dictionary] = [
	{"key": &"ui.accessibility.difficulty.easy"},
	{"key": &"ui.accessibility.difficulty.normal"},
	{"key": &"ui.accessibility.difficulty.hard"},
]
## In model_style order: 0 is the Kenney set (A), 1 the stylized set (B).
const MODEL_STYLES: Array[Dictionary] = [
	{"key": &"ui.accessibility.models.classic"},
	{"key": &"ui.accessibility.models.stylized"},
]

## Trail colour: 0 blue, 1 orange, 2 green, 3 purple. Older saves without it get blue.
var trail_style: int = 0
## Tiled playfield background: 0 dark green, 1 mid green, 2 light green.
var background_style: int = 0
## How Energy Slice throws its items: DIFFICULTY_EASY, DIFFICULTY_NORMAL or DIFFICULTY_HARD.
var difficulty: int = DIFFICULTY_NORMAL
## Sort it leaves out the items on its HARD_ITEMS list.
var sort_it_remove_hard_items: bool = preload("res://minigames/sort_it/sort_it_config.gd").REMOVE_HARD_ITEMS_DEFAULT
## Traffic conductor shows one big signal per crossroad instead of a light on each road.
var traffic_one_signal: bool = preload("res://minigames/traffic/traffic_config.gd").ONE_SIGNAL_DEFAULT
## The prop set, an index into MODEL_STYLES.
var model_style: int = 0
## Stylized effects and combo fire on or off.
var extra_graphics: bool = false
## The cursor size in every game, in pixels at 1080 p, between HAND_SIZE_MIN and HAND_SIZE_MAX. Saved as
## slice_hand_size because it started as Energy Slice's hand sphere; that is still its exact diameter.
var slice_hand_size: int = preload("res://minigames/energy_slice/energy_slice_config.gd").HAND_SIZE_MIN
## All game audio, in percent.
var volume: int = 100
## Music, in percent, under the main volume.
var music_volume: int = 40
## Spoken instructions, in percent, under the main volume.
var voice_volume: int = 100
## Spoken instructions' speed, in percent faster (+) or slower (-) than normal.
var voice_speed: int = 0
## Spoken instructions on or off.
var voice_instructions: bool = true
## Every font swapped for OpenDyslexic Bold. Applied by GameFonts.
var dyslexic_font: bool = false
## The locale code the player chose, or "" before they chose one.
var locale: String = ""
