## Energy Slice tuning in one place. Change a value, save, and run the game.
## Pixel sizes are at 1080 p; the game scales them to the window height.
## The tests check a few defaults (points, lives, combo window), so a changed rule may fail them.
extends RefCounted


# --- Hand trail and hand sphere ---------------------------------------------

## Width of the trail ribbon at the hand, in pixels at 1080 p.
const TRAIL_WIDTH := 26.0
## Smallest and largest trail width after scaling to the window.
const TRAIL_WIDTH_MIN := 14.0
const TRAIL_WIDTH_MAX := 34.0
## Diameter of the bright sphere at the hand, as a multiple of the trail width.
const HAND_SPHERE_SCALE := 1.9
## Diameter of the soft glow around the sphere, as a multiple of the trail width.
const HAND_GLOW_SCALE := 5.0
## Width of the glow around the ribbon, as a multiple of the trail width.
const TRAIL_GLOW_SCALE := 2.6
## Ribbon width at the far end of the tail, as a share of its width at the hand.
const TRAIL_TAIL_WIDTH := 0.08

## Trail length, in seconds of hand path.
const TRAIL_SECONDS := 0.30
## Trail length with reduced motion on.
const TRAIL_REDUCED_SECONDS := 0.12
## Most points the trail keeps. At 60 fps, 48 points cover 0.8 s, so raise it with TRAIL_SECONDS.
const TRAIL_MAX_SAMPLES := 48
## Hand moves shorter than this, in pixels, update the last point instead of adding one.
const TRAIL_MIN_STEP := 3.0

## Sparkles appear while the hand moves faster than this, in pixels per second.
const SPARKLE_SPEED := 260.0
const SPARKLE_AMOUNT := 28
const SPARKLE_LIFETIME := 0.45


# --- Slicing ----------------------------------------------------------------

## Extra pixels around each item that still count as a hit.
const HIT_SLACK := 14.0
## A hand must move at least this far between frames to slice, in pixels.
const SLICE_MIN_MOVE := 18.0
## The same minimum as a share of the screen width; the larger of the two wins.
const SLICE_MIN_MOVE_SHARE := 0.012
## Jumps longer than this share of the screen width are tracking glitches and never slice.
const SLICE_MAX_JUMP_SHARE := 0.43


# --- Items ------------------------------------------------------------------

## Item hit radius as a share of the screen width, clamped to the pixel range below.
const ITEM_RADIUS_SHARE := 0.039
const ITEM_RADIUS_MIN := 42.0
const ITEM_RADIUS_MAX := 66.0
## Seconds between throws at the start of a round and after SPAWN_RAMP_SECONDS.
const SPAWN_INTERVAL_START := 1.55
const SPAWN_INTERVAL_END := 0.57
const SPAWN_RAMP_SECONDS := 95.0
## Seconds before the first throw of a round.
const FIRST_SPAWN_DELAY := 0.7
## Chance that a throw is a fossil source (cut it) rather than a renewable (spare it).
const FOSSIL_CHANCE := 0.72
## Seconds a cut item's halves stay on screen.
const FRAGMENT_SECONDS := 0.70


# --- Score and lives --------------------------------------------------------

const MAX_LIVES := 3
## Fossil cuts in a row that win back a lost life.
const RECOVERY_CUTS := 12
## Seconds between cuts that still continue a combo.
const COMBO_WINDOW := 1.4
## Points for one cut; a combo multiplies it, up to COMBO_MAX_MULTIPLIER.
const POINTS_PER_CUT := 10
const COMBO_MAX_MULTIPLIER := 5


# --- Combo fire -------------------------------------------------------------

## Combo count where the hand starts to burn, and where the fire is at full strength.
const FIRE_START_COMBO := 2
const FIRE_FULL_COMBO := 8
## Flames per second from each hand at full heat.
const FIRE_FLAMES_PER_SECOND := 80.0
## Height of the glow along the bottom of the screen, as a share of the screen height.
const FIRE_GLOW_HEIGHT := 0.34
## Heat at which a cut also throws a burst of embers, and how many.
const FIRE_BURST_HEAT := 0.65
const FIRE_BURST_EMBERS := 12


# --- Throws per difficulty --------------------------------------------------

## Throw gravity, as a share of the board height per second squared.
const GRAVITY_PER_HEIGHT := 0.91
## Easy: seconds an item hovers at the top of its throw.
const EASY_HOVER_SECONDS := 1.5
## Hard: share of throws that cross the screen at an angle, and share that peak above the top.
const HARD_ANGLED_SHARE := 0.30
const HARD_HIGH_SHARE := 0.25


# --- Background -------------------------------------------------------------

## Size of one background tile, in pixels at 1080 p.
const BACKGROUND_TILE_PX := 620.0
## How strongly the leaf pattern shows, from 0 (flat colour) to 1 (full contrast).
const BACKGROUND_PATTERN_STRENGTH := 0.5
