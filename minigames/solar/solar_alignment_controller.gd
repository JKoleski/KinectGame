## Aim the solar array at the sun.
##
## The array is turned by [RotatableTarget] and by nothing here. This controller
## hands the component the player's hand position, watches the score come back,
## and spends that score on two things at once: how much power the array makes,
## and how brightly the panels read. Both move continuously, so the player sees
## the array getting better while they are still moving rather than only at the
## end.
##
## Alignment has to settle for [member align_hold] before the activity finishes.
## Without that, sweeping a hand across the screen would pass through the answer
## and end the activity before the player noticed they had aimed. Drifting off
## during the settle costs nothing: the count starts again, there is no failure
## and nothing is said about it.
extends MinigameController

@export var rotatable_path: NodePath
@export var array_highlight_path: NodePath
@export var output_glow_path: NodePath
@export var producer_path: NodePath

## Seconds the aim has to stay inside the tolerance. Short enough that a player
## holding still does not wonder whether it worked.
@export var align_hold: float = 0.8

## Quality is aim, never speed: dead centre reports 1.0, the edge of the
## tolerance band reports 0.6, and GameManager hears it once.
const QUALITY_FLOOR: float = 0.6

var _rotatable: RotatableTarget
var _highlight: Highlightable
var _glow: Sprite3D
var _producer: EnergyProducer
var _settled: float = 0.0
var _quality_reported: bool = false


func _on_intro() -> void:
	set_process(false)
	_rotatable = get_node_or_null(rotatable_path) as RotatableTarget
	_highlight = get_node_or_null(array_highlight_path) as Highlightable
	_glow = get_node_or_null(output_glow_path) as Sprite3D
	_producer = get_node_or_null(producer_path) as EnergyProducer
	if _rotatable == null:
		return
	_rotatable.alignment_changed.connect(_on_alignment_changed)
	_rotatable.target_reached.connect(_on_target_reached)
	_rotatable.target_lost.connect(_on_target_lost)
	# Start the array pointed away, so there is something to do.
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
		if not _quality_reported:
			_quality_reported = true
			var band := maxf(0.1, _rotatable.success_tolerance)
			GameManager.report_quality(
				minigame_id(),
				clampf(
					1.0 - (1.0 - QUALITY_FLOOR) * _rotatable.error_degrees() / band,
					QUALITY_FLOOR,
					1.0
				)
			)
		complete_objective()


## The only place the score is spent. Power and appearance move together, which
## is the whole lesson of this activity.
func _on_alignment_changed(score: float) -> void:
	if _producer != null:
		_producer.current_efficiency = score
	if _glow != null:
		_glow.modulate.a = score
		_glow.scale = Vector3.ONE * lerpf(0.6, 1.25, score)
	feedback().emit_progress(score)


func _on_target_reached() -> void:
	if _highlight != null:
		_highlight.highlight()


func _on_target_lost() -> void:
	if _highlight != null:
		_highlight.unhighlight()


func _on_success() -> void:
	set_process(false)
	if _rotatable != null:
		_rotatable.set_angle(_rotatable.target_angle)
	_on_alignment_changed(1.0)
	AudioManager.play_sfx(&"solar_aligned")
