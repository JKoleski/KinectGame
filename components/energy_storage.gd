## A battery. Takes surplus in, gives it back later.
##
## This is the whole of the storage concept for the game: a number between zero
## and a capacity, filled at one rate and emptied at another. The battery station
## sprite shows it as a count of four blocks precisely so it can be read without
## colour vision, so the useful output here is [method fill_ratio], not a
## percentage anyone has to interpret.
class_name EnergyStorage
extends Node

signal stored_changed(stored: float, capacity: float)
signal emptied()
signal filled()

const GROUP: StringName = &"energy_storage"

@export var capacity: float = 200.0

## Units per second while charging.
@export var charge_rate: float = 40.0

## Units per second while discharging.
@export var discharge_rate: float = 30.0

var stored_energy: float = 0.0

var _was_full: bool = false
var _was_empty: bool = true


func _ready() -> void:
	add_to_group(GROUP)
	stored_energy = clampf(stored_energy, 0.0, maxf(0.0, capacity))
	_was_full = stored_energy >= capacity
	_was_empty = stored_energy <= 0.0


## Add [member charge_rate] * delta, stopping at capacity.
func charge(delta: float) -> void:
	_set_stored(stored_energy + charge_rate * maxf(0.0, delta))


## Take [member discharge_rate] * delta out and return how much actually came,
## which is less than asked for when the battery runs dry mid-step.
func discharge(delta: float) -> float:
	var wanted := discharge_rate * maxf(0.0, delta)
	var delivered := minf(wanted, stored_energy)
	_set_stored(stored_energy - delivered)
	return delivered


## Put energy in directly, ignoring the rate. Returns how much was accepted.
func add_energy(amount: float) -> float:
	var room := maxf(0.0, capacity) - stored_energy
	var accepted := clampf(amount, 0.0, room)
	_set_stored(stored_energy + accepted)
	return accepted


func fill_ratio() -> float:
	if capacity <= 0.0:
		return 0.0
	return clampf(stored_energy / capacity, 0.0, 1.0)


## 0 to 4, matching the block count drawn on the battery sprite.
func block_count(blocks: int = 4) -> int:
	return int(round(fill_ratio() * float(maxi(1, blocks))))


func is_full() -> bool:
	return stored_energy >= maxf(0.0, capacity)


func is_empty() -> bool:
	return stored_energy <= 0.0


func _set_stored(value: float) -> void:
	var limit := maxf(0.0, capacity)
	var clamped := clampf(value, 0.0, limit)
	if is_equal_approx(clamped, stored_energy):
		return
	stored_energy = clamped
	stored_changed.emit(stored_energy, limit)

	var full := stored_energy >= limit
	if full and not _was_full:
		filled.emit()
	_was_full = full

	var empty := stored_energy <= 0.0
	if empty and not _was_empty:
		emptied.emit()
	_was_empty = empty
