## Teaches the game the player's own comfortable range.
##
## Four prompts, one per edge, each confirmed by holding the hand still. The
## player moves toward each new edge before another hold can start. Nothing can
## be failed, and the whole screen can be skipped with a working default profile.
##
## Two design decisions drive the code. Confirmation uses dwell rather than a
## button because dwell is the only selection gesture the game has, and a player
## about to be asked to hold still for a second on a target should meet that idea
## here first. And the hand trail is always on screen, because the first thing a
## player needs to know is that the machine can see them.
extends Control

## Mirrors of AccessibilityManager's axis and edge constants. Autoload members
## cannot be read at compile time, and the step table has to be a constant.
const AXIS_HORIZONTAL: int = 0
const AXIS_VERTICAL: int = 1
const EDGE_MIN: int = -1
const EDGE_MAX: int = 1

## Order matters: horizontal first, because sideways reach is the one Energy
## Slice depends on most. Prompt and hint are localization keys, resolved per
## step; the audio ids are untouched semantic ids for AudioManager.
const STEPS: Array[Dictionary] = [
	{
		"axis": AXIS_HORIZONTAL,
		"edge": EDGE_MIN,
		"prompt_key": "calibration.left.prompt",
		"hint_key": "calibration.left.hint",
		"audio": &"calibrate_left",
	},
	{
		"axis": AXIS_HORIZONTAL,
		"edge": EDGE_MAX,
		"prompt_key": "calibration.right.prompt",
		"hint_key": "calibration.right.hint",
		"audio": &"calibrate_right",
	},
	{
		"axis": AXIS_VERTICAL,
		"edge": EDGE_MAX,
		"prompt_key": "calibration.up.prompt",
		"hint_key": "calibration.up.hint",
		"audio": &"calibrate_up",
	},
	{
		"axis": AXIS_VERTICAL,
		"edge": EDGE_MIN,
		"prompt_key": "calibration.down.prompt",
		"hint_key": "calibration.down.hint",
		"audio": &"calibrate_down",
	},
]

## Metres of reach one screen width of trail represents. Fixed, because during
## calibration there is no calibrated range to scale by yet.
const TRAIL_REFERENCE_SPAN: float = 0.80
const TRAIL_LENGTH: int = 48
const TRAIL_SAMPLE_SECONDS: float = 0.02
## Beat between confirming one edge and asking for the next, so the player sees
## their own success before the prompt changes.
const STEP_PAUSE_SECONDS: float = 0.9
## Smaller than the minimum accepted calibration span, so limited reach still
## works while a pose held at one edge cannot count for the next one.
const REARM_DISTANCE_METRES: float = 0.035

const COLOUR_BACKGROUND := Color(0.043, 0.059, 0.078)
const COLOUR_TEXT := Color(1.0, 1.0, 1.0)
const COLOUR_ACCENT := Color(1.0, 0.824, 0.290)
const COLOUR_TRAIL := Color(0.373, 0.788, 1.0)
const COLOUR_DIM := Color(0.42, 0.47, 0.54)

@export var prompt_label_path: NodePath
@export var hint_label_path: NodePath
@export var skip_label_path: NodePath
@export var status_label_path: NodePath
@export var step_label_path: NodePath

var _prompt: Label
var _hint: Label
var _skip: Label
var _status: Label
var _step_label: Label

var _dwell: DwellDetector
var _step_index: int = -1
var _current_axis: int = -1
var _pause_left: float = 0.0
var _finished: bool = false
var _needs_rearm: bool = false
var _previous_capture: Vector3 = Vector3.ZERO

var _trail: Array[Vector2] = []
var _trail_timer: float = 0.0
var _cursor: Vector2 = Vector2(0.5, 0.5)
var _tracked: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_prompt = get_node_or_null(prompt_label_path) as Label
	_hint = get_node_or_null(hint_label_path) as Label
	_skip = get_node_or_null(skip_label_path) as Label
	_status = get_node_or_null(status_label_path) as Label
	_step_label = get_node_or_null(step_label_path) as Label

	_dwell = DwellDetector.new()
	_dwell.name = "ConfirmDwell"
	# More forgiving than gameplay dwell: the player is being asked to hold a
	# pose at the edge of their reach, which is the hardest place to be still.
	_dwell.cancel_tolerance = 0.18
	_dwell.dwell_completed.connect(_on_confirm)
	add_child(_dwell)

	if _skip != null:
		_skip.text = LocalizationManager.text(&"calibration.skip")

	_advance_step()
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	if _finished:
		return

	if Input.is_action_just_pressed(&"calibration_skip"):
		_skip_calibration()
		return

	_tracked = InputManager.is_player_tracked()
	var offset := AccessibilityManager.get_calibration_offset()
	# Pseudo-normalized: raw metres against a fixed reference span, so drift
	# tolerance keeps its meaning before any range has been demonstrated.
	_cursor = Vector2(
		0.5 + offset.x / TRAIL_REFERENCE_SPAN,
		0.5 + offset.y / TRAIL_REFERENCE_SPAN
	)

	if _tracked:
		_sample_trail(delta)
	else:
		_trail.clear()

	if _pause_left > 0.0:
		_pause_left -= delta
		if _pause_left <= 0.0:
			_pause_left = 0.0
			_advance_step()
		_update_status()
		queue_redraw()
		return

	if _needs_rearm:
		_try_rearm(offset)
		_update_status()
		queue_redraw()
		return

	# The player only has to be seen and be still. There is no target to be
	# inside of, because the whole point is that we do not know their range yet.
	_dwell.feed(_tracked, _cursor, delta)
	_update_status()
	queue_redraw()


func _draw() -> void:
	var rect := get_rect()
	draw_rect(Rect2(Vector2.ZERO, rect.size), COLOUR_BACKGROUND, true)

	_draw_trail(rect.size)
	_draw_cursor(rect.size)
	_draw_progress(rect.size)
	_draw_step_dots(rect.size)


func _sample_trail(delta: float) -> void:
	_trail_timer += delta
	if _trail_timer < TRAIL_SAMPLE_SECONDS:
		return
	_trail_timer = 0.0
	_trail.append(_cursor)
	while _trail.size() > TRAIL_LENGTH:
		_trail.remove_at(0)


func _to_screen(normalized: Vector2, size: Vector2) -> Vector2:
	# Body-relative up is positive, screen y grows downward.
	return Vector2(
		clampf(normalized.x, 0.0, 1.0) * size.x,
		(1.0 - clampf(normalized.y, 0.0, 1.0)) * size.y
	)


func _draw_trail(size: Vector2) -> void:
	if _trail.size() < 2:
		return
	for i in range(1, _trail.size()):
		var age := float(i) / float(_trail.size())
		var colour := COLOUR_TRAIL
		colour.a = age * 0.55
		draw_line(
			_to_screen(_trail[i - 1], size),
			_to_screen(_trail[i], size),
			colour,
			maxf(3.0, 14.0 * age),
			true
		)


func _draw_cursor(size: Vector2) -> void:
	var centre := _to_screen(_cursor, size)
	var colour := COLOUR_ACCENT if _tracked else COLOUR_DIM
	draw_circle(centre, 52.0, Color(colour.r, colour.g, colour.b, 0.22))
	draw_arc(centre, 52.0, 0.0, TAU, 64, colour, 6.0, true)
	draw_circle(centre, 16.0, colour)


## The dwell fill, drawn as a ring around the hand so the player's attention
## never has to leave their own movement.
func _draw_progress(size: Vector2) -> void:
	if _dwell.progress <= 0.0:
		return
	var centre := _to_screen(_cursor, size)
	draw_arc(
		centre,
		74.0,
		-PI * 0.5,
		-PI * 0.5 + TAU * clampf(_dwell.progress, 0.0, 1.0),
		96,
		COLOUR_ACCENT,
		12.0,
		true
	)


## Four dots, one per edge, filled as each is confirmed. Position in a short
## sequence is the only progress information on this screen.
func _draw_step_dots(size: Vector2) -> void:
	var count := STEPS.size()
	var spacing := 64.0
	var total := spacing * float(count - 1)
	var origin := Vector2(size.x * 0.5 - total * 0.5, size.y * 0.85)
	for i in count:
		var centre := origin + Vector2(spacing * float(i), 0.0)
		var done := i < _step_index or _finished
		if done:
			draw_circle(centre, 16.0, COLOUR_ACCENT)
		else:
			draw_arc(centre, 16.0, 0.0, TAU, 32, COLOUR_DIM, 4.0, true)


func _advance_step() -> void:
	_step_index += 1
	_dwell.reset()
	_trail.clear()

	if _step_index >= STEPS.size():
		_complete()
		return

	var step := STEPS[_step_index]
	_needs_rearm = _step_index > 0
	var axis := int(step["axis"])
	# begin_calibration clears both ends of an axis, so it runs once per axis
	# rather than once per prompt. Calling it again for the second edge would
	# throw away the first one.
	if axis != _current_axis:
		_current_axis = axis
		AccessibilityManager.begin_calibration(axis)

	if _prompt != null:
		_prompt.text = LocalizationManager.text(str(step["prompt_key"]))
	if _hint != null:
		_hint.text = LocalizationManager.text(&"calibration.move_first") if _needs_rearm else LocalizationManager.text(str(step["hint_key"]))
	if _step_label != null:
		var step_format := LocalizationManager.text(&"calibration.step_count")
		_step_label.text = step_format % [_step_index + 1, STEPS.size()] if step_format.contains("%d") else step_format
	AudioManager.play_instruction(step["audio"] as StringName)


## A new edge only arms after a real move in that edge's direction. The player
## can take as long as needed; losing tracking never counts as a release.
func _try_rearm(offset: Vector3) -> void:
	if not _tracked or not _needs_rearm:
		return
	var step := STEPS[_step_index]
	var axis := int(step["axis"])
	var direction := int(step["edge"])
	var distance := offset.x - _previous_capture.x if axis == AXIS_HORIZONTAL else offset.y - _previous_capture.y
	if distance * float(direction) < REARM_DISTANCE_METRES:
		return
	_needs_rearm = false
	_dwell.reset()
	if _hint != null:
		_hint.text = LocalizationManager.text(str(step["hint_key"]))


func _on_confirm() -> void:
	if _finished or not _tracked or _needs_rearm or _pause_left > 0.0 or _step_index < 0 or _step_index >= STEPS.size():
		return
	var step := STEPS[_step_index]
	_previous_capture = AccessibilityManager.get_calibration_offset()
	AccessibilityManager.record_calibration_extreme(int(step["axis"]), int(step["edge"]))
	AudioManager.play_sfx(&"confirm")
	if _prompt != null:
		_prompt.text = LocalizationManager.text(&"calibration.got_it")
	if _hint != null:
		_hint.text = ""
	_pause_left = STEP_PAUSE_SECONDS


func _update_status() -> void:
	if _status == null:
		return
	if not _tracked:
		_status.text = LocalizationManager.text(&"calibration.looking_for_you")
		_status.add_theme_color_override("font_color", COLOUR_DIM)
		return
	_status.text = LocalizationManager.text(&"calibration.i_can_see_you")
	_status.add_theme_color_override("font_color", COLOUR_TRAIL)


func _skip_calibration() -> void:
	# A fresh default profile, not whatever half-finished capture is in flight.
	AccessibilityManager.cancel_calibration()
	AccessibilityManager.set_profile(AccessibilityProfile.new())
	_hand_off(AccessibilityManager.get_profile())


func _complete() -> void:
	# Widening a too-small range happens here, inside finish_calibration.
	AccessibilityManager.finish_calibration()
	_hand_off(AccessibilityManager.get_profile())


func _hand_off(profile: AccessibilityProfile) -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	SaveManager.save_profile(profile)
	if _prompt != null:
		_prompt.text = LocalizationManager.text(&"calibration.ready")
	if _hint != null:
		_hint.text = ""
	if _skip != null:
		_skip.text = ""
	queue_redraw()
	SceneManager.open_energy_slice()
