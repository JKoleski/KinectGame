## Something that makes power. A solar array, a turbine, a dam, a battery that is
## currently giving back.
##
## Output is the maximum times an efficiency between 0 and 1, and nothing else.
## There is no weather model, no capacity factor and no ramp rate, because the
## thing the player needs to see is that pointing the panel at the sun makes the
## lights come on.
class_name EnergyProducer
extends Node

signal output_changed(output: float)

const GROUP: StringName = &"energy_producers"

## solar | wind | hydro | battery. A label for the UI and the summary, never a
## branch in this file.
@export var source_kind: StringName = &"solar"

@export var maximum_output: float = 100.0

@export var active: bool = true:
	set = set_active

## 0..1. Assigning this emits [signal output_changed].
var current_efficiency: float = 1.0:
	set = set_efficiency


func _ready() -> void:
	add_to_group(GROUP)


func output() -> float:
	if not active:
		return 0.0
	return maximum_output * clampf(current_efficiency, 0.0, 1.0)


func set_efficiency(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if is_equal_approx(clamped, current_efficiency):
		return
	current_efficiency = clamped
	output_changed.emit(output())


func set_active(value: bool) -> void:
	if value == active:
		return
	active = value
	output_changed.emit(output())
