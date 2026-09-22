## Spins a wind turbine's rotor at a speed that follows what it is generating.
##
## Presentation only. It reads [method EnergyProducer.output] and turns nothing
## else; the producer decides how much power there is and this node just makes
## that visible from across the room, which is the one thing a still image of a
## turbine cannot do.
##
## The Kenney `windmill.glb` exposes its rotor as a child [MeshInstance3D] named
## `blades`, so no model surgery is needed: point [member blades_path] at it.
##
## Under reduced motion the rotor holds still. A turbine that never stops turning
## is continuous background movement, which is exactly what that setting is for,
## and the site is still readable because the energy meter and the lit buildings
## say the same thing.
class_name TurbineAnimation
extends Node

## The rotor. In an imported Kenney windmill this is `Model/windmill/blades`.
@export var blades_path: NodePath

## Optional [EnergyProducer] whose output sets the speed. Without one the rotor
## turns at [member idle_degrees_per_second] and never varies.
@export var producer_path: NodePath

## Axis the rotor turns about, in the blades node's own space. The Kenney sail is
## thin along X, so X is the shaft.
@export var spin_axis: Vector3 = Vector3.RIGHT

## Degrees per second at full output.
@export var max_degrees_per_second: float = 150.0

## Degrees per second with no output at all. A slow drift reads as "becalmed",
## not as "broken".
@export var idle_degrees_per_second: float = 12.0

var _blades: Node3D = null
var _producer: EnergyProducer = null


func _ready() -> void:
	_blades = get_node_or_null(blades_path) as Node3D
	_producer = get_node_or_null(producer_path) as EnergyProducer
	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	_refresh_processing()


func _on_profile_changed(_profile: AccessibilityProfile) -> void:
	_refresh_processing()


## Degrees per second the rotor should be turning at right now.
func current_speed() -> float:
	if _producer == null or not is_instance_valid(_producer):
		return idle_degrees_per_second
	if _producer.maximum_output <= 0.0:
		return idle_degrees_per_second
	var share := clampf(_producer.output() / _producer.maximum_output, 0.0, 1.0)
	return lerpf(idle_degrees_per_second, max_degrees_per_second, share)


func _refresh_processing() -> void:
	var can_spin := _blades != null and is_instance_valid(_blades)
	set_process(can_spin and not AccessibilityManager.is_reduced_motion())


func _process(delta: float) -> void:
	if _blades == null or not is_instance_valid(_blades):
		set_process(false)
		return
	var axis := spin_axis if not spin_axis.is_zero_approx() else Vector3.RIGHT
	_blades.rotate_object_local(axis.normalized(), deg_to_rad(current_speed() * delta))
