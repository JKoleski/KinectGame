## A branch is caught in a rotor. Hold a hand on it and it comes away.
##
## The shortest activity in the game: one target, one gesture, one thing to
## watch happen. [DwellTarget] owns the hold, [MovableTarget] owns the branch
## coming loose, and [TurbineAnimation] owns the blades coming back up to speed
## once the producer has something to report. This file connects them and nothing
## else.
##
## The two turbines behind are already turning. They are the reference that makes
## the stopped one read as stopped, which is why the broken state needs no words.
extends MinigameController

@export var branch_path: NodePath
@export var producer_path: NodePath
@export var output_glow_path: NodePath

var _branch: Node3D = null
var _producer: EnergyProducer = null


func _on_intro() -> void:
	_branch = get_node_or_null(branch_path) as Node3D
	_producer = get_node_or_null(producer_path) as EnergyProducer
	if _producer != null:
		# Jammed. The rotor holds still because its producer has nothing to say.
		_producer.current_efficiency = 0.0
	if _branch != null:
		(_branch.get_node(^"Dwell") as DwellTarget).activated.connect(_on_branch_cleared)


func _on_activate() -> void:
	_point(true)


func _on_input_enabled(enabled: bool) -> void:
	_point(enabled)


func _on_branch_cleared() -> void:
	_point(false)
	(_branch.get_node(^"Movable") as MovableTarget).push(1)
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
	(_branch.get_node(^"Dwell") as DwellTarget).enabled = on
	point_at(_branch.get_node(^"Highlight") as Highlightable, on)
