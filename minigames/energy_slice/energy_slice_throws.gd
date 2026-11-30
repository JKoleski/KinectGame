## Throw physics for Energy Slice, per difficulty. Pure maths on plain values
## and target dictionaries, so the tests can drive it without a scene.
##
## Normal: one parabola, the game's original throw.
## Easy: each throw rises to its own height. Gravity weakens as the item nears
## speed 0 and recovers as it picks up speed falling, so it drifts through its peak.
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


## The speed under which gravity weakens for an Easy item, the same going up and coming down.
static func easy_window(g: float) -> float:
	return g * Config.EASY_SLOW_WINDOW_SECONDS


## The share of gravity on an Easy item moving at [param vy]: full outside the window, down to
## EASY_SLOW_MIN_GRAVITY at speed 0.
static func easy_gravity_share(vy: float, g: float) -> float:
	return lerpf(Config.EASY_SLOW_MIN_GRAVITY, 1.0, minf(absf(vy) / easy_window(g), 1.0))


## How far an Easy item climbs from entering the window until its peak, and falls until leaving it.
static func easy_window_rise(g: float) -> float:
	var slope := (1.0 - Config.EASY_SLOW_MIN_GRAVITY) / easy_window(g)
	var low := Config.EASY_SLOW_MIN_GRAVITY
	return (easy_window(g) / slope + low / (slope * slope) * log(low)) / g


## Launch speed that makes an Easy throw from [param start_y] peak at [param peak_y].
static func easy_vy_for_peak(start_y: float, peak_y: float, g: float) -> float:
	var full_gravity_climb := maxf(start_y - peak_y - easy_window_rise(g), 0.0)
	return -sqrt(easy_window(g) * easy_window(g) + 2.0 * g * full_gravity_climb)


## True while an Easy item is still climbing or inside its window, so its peak is taken.
static func easy_holds_peak(target: Dictionary, g: float) -> bool:
	return float(Vector2(target.velocity).y) < easy_window(g)


## A height in [param top]..[param bottom] for an item at [param x] with a glow of [param reach] that
## clears every spot in [param others] ({"x", "y", "reach"}) by [param gap]. Random rolls also keep
## [param min_step] from [param last_peak], so neighbours in time differ. Returns NAN when no height
## is clear, and the caller holds the throw back.
static func pick_float_peak(x: float, reach: float, others: Array, top: float, bottom: float, last_peak: float,
		min_step: float, gap: float, rng: RandomNumberGenerator) -> float:
	for attempt in Config.EASY_PEAK_TRIES:
		var roll := rng.randf_range(top, bottom)
		if absf(roll - last_peak) >= min_step and spot_clear(x, roll, reach, others, gap):
			return roll
	var scan_steps := 24
	var start := rng.randi_range(0, scan_steps - 1)
	for step in scan_steps:
		var share := float((start + step) % scan_steps) / float(scan_steps - 1)
		var height := lerpf(top, bottom, share)
		if spot_clear(x, height, reach, others, gap):
			return height
	return NAN


static func spot_clear(x: float, y: float, reach: float, others: Array, gap: float) -> bool:
	for other: Dictionary in others:
		var need := reach + float(other.reach) + gap
		if Vector2(x - float(other.x), y - float(other.y)).length_squared() < need * need:
			return false
	return true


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
static func new_state(difficulty: int, throw_type: int) -> Dictionary:
	return {
		"difficulty": difficulty,
		"throw": throw_type,
		"time_scale": 1.0,
	}


## Moves [param target] (position, velocity, plus the fields from [method new_state]) on by
## [param delta] seconds. [param g] is the full gravity at the target's pace. [code]time_scale[/code]
## is the share of it applied, which also slows the item's spin.
static func advance(target: Dictionary, delta: float, g: float) -> void:
	var velocity: Vector2 = target.velocity
	var share := 1.0
	if int(target.get("difficulty", NORMAL)) == EASY:
		share = easy_gravity_share(velocity.y, g)
	target.time_scale = share
	velocity.y += g * share * delta
	target.velocity = velocity
	target.position = Vector2(target.position) + velocity * delta
