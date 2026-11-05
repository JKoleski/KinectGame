## Throw physics for Energy Slice, per difficulty. Pure maths on plain values
## and target dictionaries, so the tests can drive it without a scene.
##
## Normal: one parabola, the game's original throw.
## Easy: the same rise, a hover at the peak, then a fall whose gravity starts
## low and ramps back to Normal.
## Hard: a mix of straight throws, angled throws that cross the screen from
## one edge, and high throws that peak above the top of the screen.
extends RefCounted

const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")

## Same values as GameSettings.DIFFICULTY_*.
const EASY := 0
const NORMAL := 1
const HARD := 2

enum Throw { STRAIGHT, ANGLED, HIGH }

## Throws fall at this fraction of the board height per second squared at pace 1.
const GRAVITY_PER_HEIGHT := Config.GRAVITY_PER_HEIGHT

const EASY_HOVER_SECONDS := Config.EASY_HOVER_SECONDS
## Easy's fall starts at the gravity of a 3 m/s^2 world against Normal's 9.8.
const EASY_FALL_GRAVITY_START := 3.0 / 9.8
const EASY_GRAVITY_RAMP_SECONDS := 1.2
## The hover bob, as a share of the screen height, and its rate.
const EASY_BOB_SHARE := 0.010
const EASY_BOB_HZ := 0.6

const HARD_ANGLED_SHARE := Config.HARD_ANGLED_SHARE
const HARD_HIGH_SHARE := Config.HARD_HIGH_SHARE
## Angled throws start this close to an edge, as a share of the screen width.
const HARD_EDGE_MIN := 0.03
const HARD_EDGE_MAX := 0.08
## How much of the screen width an angled throw crosses over its flight.
const HARD_CROSS_MIN := 0.5
const HARD_CROSS_MAX := 1.0
## How far above the top a high throw peaks, as a share of the screen height.
const HARD_HIGH_OVER_MIN := 0.10
const HARD_HIGH_OVER_MAX := 0.40

enum Stage { RISE, HOVER, FALL }


## Downward acceleration of a throw at [param pace], in pixels per second squared.
static func gravity(screen_height: float, pace: float) -> float:
	return maxf(420.0, screen_height) * GRAVITY_PER_HEIGHT * pace * pace


## Where a straight throw starts and how fast it leaves. Items start fully
## below the screen, glow included. The peak matches the original throw, which
## started at the board bottom, so vy grows with the extra distance below it.
static func launch(screen_height: float, board_bottom: float, radius: float, orb_reach: float,
		stagger: float, pace: float) -> Dictionary:
	var height := maxf(420.0, screen_height)
	var g := gravity(screen_height, pace)
	var old_y := board_bottom + radius + stagger * screen_height
	var old_vy := (1.12 + stagger * 0.20) * height * pace
	var peak := old_y - old_vy * old_vy / (2.0 * g)
	var start_y := screen_height + radius * orb_reach + 4.0 + stagger * screen_height
	var speed := sqrt(2.0 * g * (start_y - peak))
	return {"y": start_y, "vy": -speed, "peak": peak}


## The throw type for a uniform [param roll] in 0..1. Only Hard mixes types.
static func pick_throw(roll: float) -> int:
	if roll < HARD_ANGLED_SHARE:
		return Throw.ANGLED
	if roll < HARD_ANGLED_SHARE + HARD_HIGH_SHARE:
		return Throw.HIGH
	return Throw.STRAIGHT


## Start x of an angled throw as a share of the screen width, for a uniform [param roll].
static func edge_share(from_left: bool, roll: float) -> float:
	var inset := lerpf(HARD_EDGE_MIN, HARD_EDGE_MAX, clampf(roll, 0.0, 1.0))
	return inset if from_left else 1.0 - inset


## Seconds from launch until a throw is back at its start height.
static func flight_seconds(vy: float, g: float) -> float:
	return 2.0 * absf(vy) / maxf(g, 1.0)


## Horizontal speed that carries an angled throw [param cross] of the screen
## width toward the far side over its flight.
static func angled_vx(screen_width: float, from_left: bool, cross: float, vy: float, g: float) -> float:
	var direction := 1.0 if from_left else -1.0
	return direction * cross * screen_width / flight_seconds(vy, g)


## Launch speed that puts a throw's peak [param over] of the screen height above the top.
static func high_vy(start_y: float, screen_height: float, over: float, g: float) -> float:
	var peak := -over * screen_height
	return -sqrt(2.0 * g * (start_y - peak))


## Per-target fields for [method advance].
static func new_state(difficulty: int, throw_type: int, screen_height: float) -> Dictionary:
	return {
		"difficulty": difficulty,
		"throw": throw_type,
		"stage": Stage.RISE,
		"hover_left": EASY_HOVER_SECONDS,
		"hover_y": 0.0,
		"fall_time": 0.0,
		"bob_px": screen_height * EASY_BOB_SHARE,
	}


## Easy's gravity multiplier [param fall_time] seconds after the hover ends.
static func fall_gravity_scale(fall_time: float) -> float:
	return lerpf(EASY_FALL_GRAVITY_START, 1.0, smoothstep(0.0, EASY_GRAVITY_RAMP_SECONDS, fall_time))


## Moves [param target] (position, velocity, plus the fields from
## [method new_state]) on by [param delta] seconds. [param g] is Normal's
## gravity at the target's pace. [param calm] stills Easy's hover bob.
static func advance(target: Dictionary, delta: float, g: float, calm: bool) -> void:
	var velocity: Vector2 = target.velocity
	var position: Vector2 = target.position
	if int(target.get("difficulty", NORMAL)) != EASY:
		velocity.y += g * delta
		target.velocity = velocity
		target.position = position + velocity * delta
		return
	match int(target.get("stage", Stage.RISE)):
		Stage.RISE:
			var next_vy := velocity.y + g * delta
			if velocity.y < 0.0 and next_vy >= 0.0:
				target.stage = Stage.HOVER
				target.hover_left = EASY_HOVER_SECONDS
				target.hover_y = position.y
				target.velocity = Vector2.ZERO
				return
			velocity.y = next_vy
		Stage.HOVER:
			var left := float(target.get("hover_left", EASY_HOVER_SECONDS)) - delta
			target.hover_left = maxf(left, 0.0)
			var bob := 0.0
			if not calm:
				var held := EASY_HOVER_SECONDS - maxf(left, 0.0)
				# The envelope starts and ends at zero, so the fall begins exactly at the peak.
				bob = float(target.get("bob_px", 0.0)) * sin(PI * held / EASY_HOVER_SECONDS) \
					* sin(TAU * EASY_BOB_HZ * held)
			target.position = Vector2(position.x, float(target.hover_y) + bob)
			if left <= 0.0:
				target.stage = Stage.FALL
				target.fall_time = 0.0
			return
		_:
			var fall := float(target.get("fall_time", 0.0)) + delta
			target.fall_time = fall
			velocity.y += g * fall_gravity_scale(fall) * delta
	target.velocity = velocity
	target.position = position + velocity * delta
