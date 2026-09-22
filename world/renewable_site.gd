## One place on the map that makes power: the solar farm, the wind farm, the
## hydro plant, the battery station, the smart-city lighting.
##
## The site owns the visible state of a place, not the mechanics of fixing it. A
## problem being active is the site saying "look here", and the city controller
## answers by pointing the camera. The player is never asked to pick a site, so
## there is no selection interaction on this node and none should be added.
class_name RenewableSite
extends Node3D

signal problem_activated(site_id: StringName)
signal problem_resolved(site_id: StringName)
signal energy_output_changed(site_id: StringName, output: float)

const GROUP: StringName = &"renewable_sites"

## Must match the site names in the session script: hydro, solar, battery, wind,
## smart_city.
@export var site_id: StringName = &""

## Shown to the player. Always words, never an icon alone.
@export var display_name: String = ""

@export var associated_minigames: Array[StringName] = []

## Optional EnergyProducer child. When set, [method set_energy_output] drives its
## efficiency, which is how a fixed site starts feeding the network.
@export var producer_path: NodePath

## Optional Highlightable child. A site with a live problem highlights itself so
## the player can see where the camera just took them.
@export var highlightable_path: NodePath

## What the camera should aim at when looking at this site, in this node's local
## space. Usually a little above the ground so the site sits in the middle of
## the frame rather than at the bottom of it.
@export var camera_focus_offset: Vector3 = Vector3(0.0, 1.2, 0.0)

## Output before anything is fixed, and after. Absolute units matching
## [member EnergyProducer.maximum_output].
@export var broken_output: float = 0.0
@export var restored_output: float = 100.0

var problem_active: bool = false
var energy_output: float = 0.0
var resolved: bool = false

var _producer: EnergyProducer = null
var _highlight: Highlightable = null


func _ready() -> void:
	add_to_group(GROUP)
	_producer = get_node_or_null(producer_path) as EnergyProducer
	_highlight = get_node_or_null(highlightable_path) as Highlightable
	# Unconditionally, because a producer defaults to full efficiency and a site
	# that has not been fixed yet must not be quietly generating.
	energy_output = maxf(0.0, broken_output)
	_push_to_producer()


func handles_minigame(id: StringName) -> bool:
	return associated_minigames.has(id)


## The world point the camera should aim at to see this site.
func camera_focus_point() -> Vector3:
	return global_position + camera_focus_offset


## Something here needs attention. The site makes itself obvious; it does not
## open anything, because the session script decides what the player does next.
func activate_problem() -> void:
	if problem_active:
		return
	problem_active = true
	if _highlight != null and is_instance_valid(_highlight):
		_highlight.pulse()
	problem_activated.emit(site_id)


## Fixed. The site stops asking for attention and starts producing.
func resolve_problem() -> void:
	problem_active = false
	resolved = true
	if _highlight != null and is_instance_valid(_highlight):
		_highlight.unhighlight()
	set_energy_output(restored_output)
	problem_resolved.emit(site_id)


## Absolute output in the same units as the producer's maximum. The efficiency
## the producer actually stores is derived from it, so callers never have to hold
## two numbers that mean the same thing.
func set_energy_output(v: float) -> void:
	var value := maxf(0.0, v)
	if is_equal_approx(value, energy_output):
		return
	energy_output = value
	_push_to_producer()
	energy_output_changed.emit(site_id, energy_output)


func _push_to_producer() -> void:
	if _producer == null or not is_instance_valid(_producer):
		return
	if _producer.maximum_output <= 0.0:
		return
	_producer.current_efficiency = energy_output / _producer.maximum_output


func get_producer() -> EnergyProducer:
	return _producer
