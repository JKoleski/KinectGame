## Lays a run of the same model out along a line.
##
## A solar farm is eight identical panels, a street is twenty road tiles and a
## wind farm is three turbines. Authoring those one node at a time makes the city
## scene enormous and makes a spacing change a twenty-place edit, so this node
## takes one or more models and stamps them.
##
## It is scenery and nothing else: no interaction, no energy, no state. Anything
## the player touches gets its own node with its own [Interactable].
class_name ModelRow
extends Node3D

## Models to cycle through. More than one breaks up a row that would otherwise
## read as a wall of clones.
@export var models: Array[PackedScene] = []

@export_range(1, 64) var count: int = 1

## Offset from one copy to the next, in world units before this node's own scale.
@export var step: Vector3 = Vector3(1.0, 0.0, 0.0)

## More than one makes a grid instead of a line, which is how the empty ground
## between sites gets its trees and rocks without fifty hand-placed nodes.
@export_range(1, 32) var rows: int = 1
@export var row_step: Vector3 = Vector3(0.0, 0.0, 1.0)

## Uniform scale applied to each copy.
@export var model_scale: float = 1.0

@export var yaw_degrees: float = 0.0

## Tilt applied to each copy, not to the run. Solar panels need it: the Kenney
## panel is flat, and lying flat its recessed blue cells disappear behind their
## own rim once the fixed camera is looking at them edge-on. Tilting the face
## toward the camera is also what a real array does.
@export var pitch_degrees: float = 0.0

## Random yaw either side of [member yaw_degrees], in degrees. Useful on trees
## and rocks, harmful on road tiles.
@export var yaw_jitter: float = 0.0

## Random position wobble either side of the exact step, per axis.
@export var position_jitter: Vector3 = Vector3.ZERO

## Centre the run on this node instead of starting at it.
@export var centred: bool = true

## Same number, same row, every run.
@export var shape_seed: int = 0

var _copies: Array[Node3D] = []


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	for copy in _copies:
		if is_instance_valid(copy):
			copy.queue_free()
	_copies.clear()

	if models.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed

	var total := maxi(1, count)
	var row_total := maxi(1, rows)
	var origin := Vector3.ZERO
	if centred:
		origin = -step * (float(total - 1) * 0.5) - row_step * (float(row_total - 1) * 0.5)

	var n := 0
	for row in row_total:
		for i in total:
			var scene := models[n % models.size()]
			n += 1
			if scene == null:
				continue
			var instance := scene.instantiate() as Node3D
			if instance == null:
				continue
			instance.name = "Copy%d_%d" % [row, i]
			instance.scale = Vector3.ONE * maxf(0.01, model_scale)
			instance.rotation_degrees = Vector3(
				pitch_degrees,
				yaw_degrees + rng.randf_range(-yaw_jitter, yaw_jitter),
				0.0
			)
			instance.position = origin + step * float(i) + row_step * float(row) + Vector3(
				rng.randf_range(-position_jitter.x, position_jitter.x),
				rng.randf_range(-position_jitter.y, position_jitter.y),
				rng.randf_range(-position_jitter.z, position_jitter.z)
			)
			add_child(instance)
			_copies.append(instance)


## The copies, in the order they were placed. A site that wants to drive one of
## them (a rotor, a panel that turns) asks for it here rather than by path.
func get_copies() -> Array[Node3D]:
	return _copies
