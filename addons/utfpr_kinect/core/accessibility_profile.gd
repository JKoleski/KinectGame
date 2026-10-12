## Everything the game needs to know about how one particular player moves.
##
## Limits are metres measured relative to the player's own shoulder centre, so
## a 10 cm reach and an 80 cm reach both map to the full 0..1 cursor span and the
## numbers mean the same thing on every sensor generation.
class_name UTFKctAccessibilityProfile
extends Resource

## How many hand trail looks and playfield backgrounds exist. Saved values
## outside these ranges fall back to the first option.
const TRAIL_STYLE_COUNT: int = 4
const BACKGROUND_COUNT: int = 3

## Reach before any calibration, in metres from the shoulder centre. The mouse
## adapter's synthetic arm spans exactly this, so an uncalibrated mouse covers
## the whole 0..1 cursor.
const DEFAULT_LEFT_LIMIT: float = -0.35
const DEFAULT_RIGHT_LIMIT: float = 0.35
const DEFAULT_DOWN_LIMIT: float = -0.30
const DEFAULT_UP_LIMIT: float = 0.25
## Smallest demonstrated range accepted, in metres. A player who barely moved
## during calibration would otherwise end up with a cursor that crosses the
## screen on a twitch.
const MINIMUM_SPAN: float = 0.06

@export var left_limit: float = DEFAULT_LEFT_LIMIT
@export var right_limit: float = DEFAULT_RIGHT_LIMIT
@export var down_limit: float = DEFAULT_DOWN_LIMIT
@export var up_limit: float = DEFAULT_UP_LIMIT
@export var movement_sensitivity: float = 1.0
@export var dwell_duration: float = 1.4
## 0 none .. 0.9 heavy
@export var input_smoothing: float = 0.25
## True once the player picked the smoothing themselves. A device's default
## smoothing then never overwrites it, also after a restart.
@export var smoothing_chosen: bool = false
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


func horizontal_span() -> float:
	return absf(right_limit - left_limit)


func vertical_span() -> float:
	return absf(up_limit - down_limit)


## Metres to a 0..1 point for one joint, relative to the player's own shoulder
## centre and through this profile's limits. x grows to the player's right, y
## up. Returns (-1, -1) when the body is not tracked or the joint is unusable.
## Every metres-to-cursor conversion in the project goes through here.
func normalize_joint(state: UTFKctPlayerInputState, id: int) -> Vector2:
	if state == null or not state.player_tracked:
		return Vector2(-1.0, -1.0)
	var joint := state.get_joint(id)
	if joint == null or not joint.is_usable():
		return Vector2(-1.0, -1.0)
	var rel := joint.position - state.shoulder_center()
	return Vector2(
		clampf(inverse_lerp(left_limit, right_limit, rel.x), 0.0, 1.0),
		clampf(inverse_lerp(down_limit, up_limit, rel.y), 0.0, 1.0)
	)
