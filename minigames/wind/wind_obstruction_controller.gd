## A branch is caught in a rotor. Three comfortable swipes ease it free.
##
## [SwipeReceiver] accepts a small movement in either direction. [MovableTarget]
## moves the branch a fixed distance each time, independent of the player's
## speed or reach. The rotor starts moving as the blockage clears.
##
## The two turbines behind are already turning. They are the reference that makes
## the stopped one read as stopped, which is why the broken state needs no words.
extends MinigameController

@export var branch_path: NodePath
@export var producer_path: NodePath
@export var output_glow_path: NodePath

var _branch: Node3D = null
var _producer: EnergyProducer = null
var _movable: MovableTarget = null
var _swipe: SwipeReceiver = null


func _on_intro() -> void:
	_branch = get_node_or_null(branch_path) as Node3D
	_producer = get_node_or_null(producer_path) as EnergyProducer
	if _producer != null:
		# Jammed. The rotor holds still because its producer has nothing to say.
		_producer.current_efficiency = 0.0
	if _branch != null:
		_movable = _branch.get_node(^"Movable") as MovableTarget
		_swipe = _branch.get_node(^"Swipe") as SwipeReceiver
		_swipe.swiped.connect(_on_swiped)
		_movable.moved.connect(_on_branch_moved)
		_movable.departed.connect(_on_branch_cleared)


func _on_activate() -> void:
	_point(true)


func _on_input_enabled(enabled: bool) -> void:
	_point(enabled)


func _on_swiped(_direction: int) -> void:
	if is_input_enabled() and _movable != null:
		_movable.push(1)


func _on_branch_moved(step: int) -> void:
	var share := float(step) / float(maxi(1, _movable.steps_to_clear))
	if _producer != null:
		_producer.current_efficiency = share
	feedback().emit_progress(share)
	var glow := get_node_or_null(output_glow_path) as Sprite3D
	if glow != null:
		glow.modulate.a = share


func _on_branch_cleared() -> void:
	_point(false)
	AudioManager.play_sfx(&"branch_cleared")
	complete_objective()


func _on_success() -> void:
	if _producer != null:
		_producer.current_efficiency = 1.0
	var glow := get_node_or_null(output_glow_path) as Sprite3D
	if glow != null:
		glow.modulate.a = 1.0
	feedback().emit_progress(1.0)


## The branch is the only thing on screen asking for attention, so it pulses
## while it is live and stops the moment it is not.
func _point(on: bool) -> void:
	if _branch == null:
		return
	_swipe.enabled = on
	point_at(_branch.get_node(^"Highlight") as Highlightable, on)
