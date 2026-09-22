## Turn every turbine into the wind, one at a time.
##
## The wind decides where "into the wind" is. Each day picks a wind heading
## (seeded by the day, so a day replays the same way), the [WindIndicator]
## shows it on the ground and in drifting streamers, and every turbine must
## be aimed at it in turn: three targets, three holds, one wind.
##
## This is why sweeping a hand across the screen no longer finishes the
## activity. The aim has to settle inside a narrow band for [member align_hold]
## seconds on turbine one, then the next turbine starts from its own wrong
## angle and asks for the same hold again. Passing through the answer costs
## nothing and achieves nothing, which is the lesson: the blades only speed
## up while the aim is actually in the wind.
##
## How near each turbine ended up to dead centre is reported to GameManager as
## the activity's quality. Aim is the one thing measured, and it is never a
## measurement of the player's body.
extends MinigameController

## One RotatableTarget per turbine, in the order they are worked.
@export var rotatable_paths: Array[NodePath] = []

## One Highlightable per turbine, matching rotatable_paths.
@export var highlight_paths: Array[NodePath] = []

@export var indicator_path: NodePath
@export var producer_path: NodePath
@export var output_glow_path: NodePath

## Degrees between "the turbine model faces +X at rotatable angle 0" and
## reality, folded into the arrow's heading so the arrow and the target agree
## on which way the wind blows. A scene constant, tuned once per model.
@export var turbine_face_offset_degrees: float = 90.0

## Seconds the aim has to hold inside the tolerance before the turbine counts
## as caught. Longer than the solar farm's: the blades take a moment to come
## up to speed and the player should see that happen.
@export var align_hold: float = 1.1

## Which headings the wind may blow toward, as turbine yaw targets. The list
## grows from day three: the extremes ask for more of the calibrated range
## than the middle does.
const WIND_TARGETS_DAY_ONE: Array[float] = [-42.0, -21.0, 0.0, 21.0, 42.0]
const WIND_TARGETS_LATER: Array[float] = [-60.0, -42.0, -21.0, 0.0, 21.0, 42.0, 60.0]

## Tolerance is tighter than the solar farm's, but the band still covers a
## ninth of the whole calibrated range, and every turbine is one hold away
## from the next try forever.
const SUCCESS_TOLERANCE: float = 15.0

## Quality is aim, not speed: dead centre reports 1.0, the edge of the band
## reports 0.6, and the report happens once per turbine.
const QUALITY_FLOOR: float = 0.6

var _targets: Array[RotatableTarget] = []
var _highlights: Array[Highlightable] = []
var _indicator: WindIndicator = null
var _producer: EnergyProducer = null
var _glow: Sprite3D = null
var _index: int = 0
var _settled: float = 0.0
var _qualities: Array[float] = []


func _on_intro() -> void:
	set_process(false)
	for path in rotatable_paths:
		var rotatable := get_node_or_null(path) as RotatableTarget
		if rotatable != null:
			_targets.append(rotatable)
	for path in highlight_paths:
		var highlight := get_node_or_null(path) as Highlightable
		if highlight != null:
			_highlights.append(highlight)
	_indicator = get_node_or_null(indicator_path) as WindIndicator
	_producer = get_node_or_null(producer_path) as EnergyProducer
	_glow = get_node_or_null(output_glow_path) as Sprite3D
	if _targets.is_empty():
		return

	var wind := _choose_wind_target()
	for i in _targets.size():
		var rotatable := _targets[i]
		rotatable.target_angle = wind
		rotatable.success_tolerance = SUCCESS_TOLERANCE
		# Start every turbine well away from the wind, spread out so the row
		# reads as three problems rather than one mirrored three times.
		rotatable.set_angle(clampf(-wind + (float(i) - 1.0) * 24.0, rotatable.min_angle, rotatable.max_angle))
		rotatable.alignment_changed.connect(_on_alignment_changed)

	if _indicator != null:
		_indicator.set_wind_to_degrees(wind + turbine_face_offset_degrees + 180.0)
	_point_at_current()
	_on_alignment_changed(_current().alignment_score() if _current() != null else 0.0)


func _on_activate() -> void:
	set_process(true)
	_point_at_current()


func _on_input_enabled(_enabled: bool) -> void:
	_point_at_current()


func _process(delta: float) -> void:
	if not is_input_enabled() or _current() == null:
		_settled = 0.0
		return
	var rotatable := _current()
	rotatable.set_from_normalized(InputManager.get_normalized_hand_position().x)
	if not rotatable.is_aligned():
		_settled = 0.0
		return
	_settled += delta
	if _settled < align_hold:
		return
	_settled = 0.0
	_qualities.append(_quality_for(rotatable))
	AudioManager.play_sfx(&"wind_aligned")
	complete_objective()
	_index += 1
	if _index < _targets.size():
		_point_at_current()
		_on_alignment_changed(_current().alignment_score())
	else:
		set_process(false)


func _on_alignment_changed(score: float) -> void:
	if _producer != null:
		_producer.current_efficiency = score
	if _glow != null:
		_glow.modulate.a = score
		_glow.scale = Vector3.ONE * lerpf(0.6, 1.25, score)
	# Whole-activity progress: the turbines already caught, plus this aim.
	feedback().emit_progress((float(mini(_index, _targets.size())) + score) / float(maxi(1, _targets.size())))


## Exactly one turbine is live and lit. The ones already caught stay put,
## turning, so the row shows what is done and what is next without a word.
func _point_at_current() -> void:
	for i in _targets.size():
		var live := i == _index and is_input_enabled()
		if i < _highlights.size() and _highlights[i] != null:
			point_at(_highlights[i], live)


func _current() -> RotatableTarget:
	return _targets[_index] if _index < _targets.size() else null


## The day seeds the choice, so day three of one run meets the same wind as
## day three of another, and a replayed day is a fair rerun rather than a
## lottery. Day one keeps to the middle headings.
func _choose_wind_target() -> float:
	var pool := WIND_TARGETS_LATER if GameManager.get_current_day() >= 3 else WIND_TARGETS_DAY_ONE
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("wind-%d" % GameManager.get_current_day())
	return pool[rng.randi_range(0, pool.size() - 1)]


func _quality_for(rotatable: RotatableTarget) -> float:
	var band := maxf(0.1, rotatable.success_tolerance)
	return clampf(1.0 - (1.0 - QUALITY_FLOOR) * rotatable.error_degrees() / band, QUALITY_FLOOR, 1.0)


func _on_success() -> void:
	set_process(false)
	for rotatable in _targets:
		rotatable.set_angle(rotatable.target_angle)
	_on_alignment_changed(1.0)
	if not _qualities.is_empty():
		var total := 0.0
		for q in _qualities:
			total += q
		GameManager.report_quality(minigame_id(), total / float(_qualities.size()))
