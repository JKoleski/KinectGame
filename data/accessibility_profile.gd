## Everything the game needs to know about how one particular player moves.
##
## Limits are metres measured relative to the player's own shoulder centre, so
## a 10 cm reach and an 80 cm reach both map to the full 0..1 cursor span and the
## numbers mean the same thing on every sensor generation.
class_name AccessibilityProfile
extends Resource

## How many hand trail looks and playfield backgrounds exist. Saved values
## outside these ranges fall back to the first option.
const TRAIL_STYLE_COUNT: int = 4
const BACKGROUND_COUNT: int = 3

@export var preferred_hand: int = GenericJoint.Id.HAND_RIGHT
## Use whichever hand is better tracked rather than insisting on one arm.
@export var auto_hand: bool = true
@export var left_limit: float = -0.35
@export var right_limit: float = 0.35
@export var down_limit: float = -0.30
@export var up_limit: float = 0.25
@export var movement_sensitivity: float = 1.0
@export var dwell_duration: float = 1.4
## 0 none .. 0.9 heavy
@export var input_smoothing: float = 0.25
## Normalized units, not metres.
@export var swipe_threshold: float = 0.32
@export var swipe_max_duration: float = 1.2
@export var dead_zone: float = 0.02
@export var seated_mode: bool = true
@export var reduced_motion: bool = false
@export var voice_instructions: bool = true
@export var timers_enabled: bool = false
## Colour of the comet trail behind each hand: 0 blue, 1 orange, 2 green,
## 3 purple. Purely visual, so older saves without it get blue.
@export var trail_style: int = 0
## Tiled playfield background: 0 dark green, 1 mid green, 2 light green.
@export var background_style: int = 0


func duplicate_profile() -> AccessibilityProfile:
	return duplicate(true) as AccessibilityProfile


func horizontal_span() -> float:
	return absf(right_limit - left_limit)


func vertical_span() -> float:
	return absf(up_limit - down_limit)
