## Traffic conductor tuning in one place. Change a value, save, and run the game.
## Times are seconds, distances are metres on the map.
## The tests check a few defaults (points, the Easy crossroad count), so a changed rule may fail them.
extends RefCounted


# --- Points ------------------------------------------------------------------

## Points for one vehicle leaving its last crossroad, before the multiplier.
const POINTS_CAR := 5
## Police, fire truck, ambulance.
const POINTS_EMERGENCY := 15
## Trucks, garbage truck, delivery truck, bus.
const POINTS_BIG := 20
## Points for one pedestrian reaching the far side, before the multiplier.
const POINTS_PEDESTRIAN := 5


# --- Survival multiplier -----------------------------------------------------

## Every MULTIPLIER_STEP_SECONDS survived adds MULTIPLIER_STEP to the multiplier.
const MULTIPLIER_STEP_SECONDS := 30.0
const MULTIPLIER_STEP := 0.5
const MULTIPLIER_MAX := 5.0


# --- Signals -----------------------------------------------------------------

## Seconds to hold a hand on a traffic light to switch it. 0 uses the player's own hold time from settings.
const SIGNAL_HOLD_SECONDS := 0.6
## Whether a crossroad starts with one big signal instead of a light on each road.
## The player's saved choice in Settings, Game look, wins.
const ONE_SIGNAL_DEFAULT := false


# --- Vehicles ----------------------------------------------------------------

## length is bumper to bumper, speed is metres per second.
const VEHICLES := {
	&"car": {"points": POINTS_CAR, "speed": 8.0, "length": 4.5},
	&"emergency": {"points": POINTS_EMERGENCY, "speed": 10.0, "length": 5.5},
	&"big": {"points": POINTS_BIG, "speed": 6.5, "length": 8.5},
}
## Bumper-to-bumper space a queue keeps.
const MIN_GAP := 1.5


# --- New crossroads ----------------------------------------------------------

## Map sizes in the order they open up, as [columns, rows]. Every road crosses
## every other road at a crossroad, so a new row brings one crossroad per column.
const LAYOUTS: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 2)]
## Seconds a new crossroad spends being built before traffic uses it.
const BUILD_SECONDS := 4.0


# --- Per difficulty ----------------------------------------------------------

## Easy, Normal, Hard.
## interval_*: seconds between vehicles on one lane, at the start and after ramp_seconds.
## jam_limit: waiting vehicles at one crossroad that count as too big a jam.
## jam_grace: seconds the jam may stay that big before the round ends.
## max_crossroads: the map stops growing here. grow_seconds: time between new crossroads.
## emergency, big: share of arrivals of each kind; the rest are cars.
## pedestrians: off skips the ped_* values. ped_interval_*: seconds between
## pedestrians at one crossroad. ped_patience: seconds a pedestrian waits before
## turning furious. ped_limit: furious pedestrians at one crossroad that count as
## too many. ped_grace: seconds they may stay that many before the round ends.
## trains: off skips the train_* values. train_interval_*: seconds between trains
## on one track. train_warning: barriers down before the train. train_seconds: the train itself.
const TUNING: Array[Dictionary] = [
	{
		"interval_start": 11.0, "interval_end": 3.6, "ramp_seconds": 300.0,
		"amber": 2.0, "all_red": 1.0, "min_green": 2.0,
		"jam_limit": 12, "jam_grace": 20.0,
		"max_crossroads": 1, "grow_seconds": 0.0,
		"emergency": 0.06, "big": 0.12,
		"pedestrians": false, "trains": false,
	},
	{
		"interval_start": 9.5, "interval_end": 3.4, "ramp_seconds": 280.0,
		"amber": 1.6, "all_red": 0.8, "min_green": 1.5,
		"jam_limit": 12, "jam_grace": 18.0,
		"max_crossroads": 6, "grow_seconds": 70.0,
		"emergency": 0.08, "big": 0.14,
		"pedestrians": true, "ped_interval_start": 6.0, "ped_interval_end": 3.0,
		"ped_patience": 40.0, "ped_limit": 3, "ped_grace": 15.0,
		"trains": false,
	},
	{
		"interval_start": 8.0, "interval_end": 3.0, "ramp_seconds": 240.0,
		"amber": 1.4, "all_red": 0.7, "min_green": 1.2,
		"jam_limit": 12, "jam_grace": 16.0,
		"max_crossroads": 6, "grow_seconds": 55.0,
		"emergency": 0.1, "big": 0.16,
		"pedestrians": true, "ped_interval_start": 5.0, "ped_interval_end": 2.5,
		"ped_patience": 32.0, "ped_limit": 3, "ped_grace": 12.0,
		"trains": true, "train_interval_min": 26.0, "train_interval_max": 42.0,
		"train_warning": 3.0, "train_seconds": 6.0,
	},
]


# --- Trains ------------------------------------------------------------------

## Seconds before a train when vehicles stop entering a box they could not clear
## with the barriers down. Long enough for the slowest vehicle to get over the track.
const TRAIN_CLEAR_LEAD := 9.0


# --- Pedestrians -------------------------------------------------------------

## Walking speed.
const PED_SPEED := 2.4
## Most pedestrians on one crossroad at a time.
const PED_MAX_PER_CROSSROAD := 14


# --- Lost-round pressure -----------------------------------------------------

## The jam and pedestrian clocks count back at this rate once the problem clears.
const PRESSURE_RECOVERY_RATE := 1.0
## A vehicle has to stand still this long before it counts as part of a jam.
const JAM_STILL_SECONDS := 0.5
