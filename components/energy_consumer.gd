## Something that needs power. A building, a school, a bus charger, a street
## light.
##
## It does not decide whether it is powered. [EnergyNetwork] does, from the total
## generation available, and tells it. All this node owns is how much it wants,
## how early it gets served, and the moment its answer changes.
class_name EnergyConsumer
extends Node

signal powered_changed(powered: bool)

const GROUP: StringName = &"energy_consumers"

@export var energy_required: float = 20.0

## Higher goes first when there is not enough to go round. The school and the
## hospital-shaped things sit above the ornamental lighting.
@export var priority: int = 0

var powered: bool = false:
	set = set_powered


func _ready() -> void:
	add_to_group(GROUP)


func set_powered(value: bool) -> void:
	if value == powered:
		return
	powered = value
	powered_changed.emit(powered)


func demand() -> float:
	return maxf(0.0, energy_required)
