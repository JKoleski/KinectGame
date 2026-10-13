## The game's own settings: how Energy Slice looks, whether narration speaks,
## and the chosen language.
##
## The accessibility profile (reach, dwell, swipe, smoothing and the rest)
## belongs to the utfpr_kinect module and is saved by it. These four belong to
## this game, and SaveManager saves them.
class_name GameSettings
extends RefCounted

## How many hand trail looks and playfield backgrounds exist. Saved values
## outside these ranges fall back to the first option.
const TRAIL_STYLE_COUNT: int = 4
const BACKGROUND_COUNT: int = 3

## Colour of the comet trail behind each hand: 0 blue, 1 orange, 2 green,
## 3 purple. Purely visual, so older saves without it get blue.
var trail_style: int = 0
## Tiled playfield background: 0 dark green, 1 mid green, 2 light green.
var background_style: int = 0
## Spoken instructions on or off.
var voice_instructions: bool = true
## The locale code the player chose, or "" before they chose one.
var locale: String = ""
