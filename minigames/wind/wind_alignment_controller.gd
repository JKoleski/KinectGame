## Turn the turbines into the wind.
##
## The same [RotatableTarget] the solar farm uses, pointed at the turbine row
## instead of the panel array. Neither this file nor the scene writes a rotation.
##
## What differs from the solar activity is where the score goes. It becomes the
## [EnergyProducer]'s efficiency, and the three [TurbineAnimation] nodes read
## that producer every frame, so better aim is visible as faster blades without
## this controller touching a rotor. That chain, hand to component to producer to
## animation, is the whole feedback loop and none of it is written here.
extends MinigameController

@export var rotatable_path: NodePath
@export var producer_path: NodePath
@export var output_glow_path: NodePath

## Seconds the aim has to hold inside the tolerance before the activity ends.
## Slightly longer than the solar farm's, because the blades take a moment to
## come up to speed and the player should see that happen.
@export var align_hold: float = 0.9

var _rotatable: RotatableTarget
var _producer: EnergyProducer
var _glow: Sprite3D
var _settled: float = 0.0


func _on_intro() -> void:
	set_process(false)
	_rotatable = get_node_or_null(rotatable_path) as RotatableTarget
	_producer = get_node_or_null(producer_path) as EnergyProducer
	_glow = get_node_or_null(output_glow_path) as Sprite3D
	if _rotatable == null:
		return
	_rotatable.alignment_changed.connect(_on_alignment_changed)
	_rotatable.set_angle(_rotatable.max_angle)
	_on_alignment_changed(_rotatable.alignment_score())


func _on_activate() -> void:
	set_process(true)


func _process(delta: float) -> void:
	if not is_input_enabled() or _rotatable == null:
		_settled = 0.0
		return
	_rotatable.set_from_normalized(InputManager.get_normalized_hand_position().x)
	if not _rotatable.is_aligned():
		_settled = 0.0
		return
	_settled += delta
	if _settled >= align_hold:
		set_process(false)
		complete_objective()


func _on_alignment_changed(score: float) -> void:
	if _producer != null:
		_producer.current_efficiency = score
	if _glow != null:
		_glow.modulate.a = score
		_glow.scale = Vector3.ONE * lerpf(0.6, 1.25, score)
	feedback().emit_progress(score)


func _on_success() -> void:
	set_process(false)
	if _rotatable != null:
		_rotatable.set_angle(_rotatable.target_angle)
	_on_alignment_changed(1.0)
	AudioManager.play_sfx(&"wind_aligned")
