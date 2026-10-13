## Teaches the game the player's own comfortable range.
##
## Four prompts, one per edge, each confirmed by holding still. Both hands take
## part on purpose: the LEFT hand shows the left edge, the RIGHT hand the right
## edge, and both hands go up together, then down together, where the higher
## (or lower) hand is recorded. Each step reads only the hand it asked for, so a
## flicker on the other hand cannot move the capture. The player moves toward
## each new edge before another hold can start. Nothing can be failed, and the
## whole screen can be skipped with a working default profile.
##
## Both hands share one calibrated range, which is how either hand can reach
## any menu tile: the left hand covers the left of the screen, the right hand
## the right.
##
## Two design decisions drive the code. Confirmation uses dwell rather than a
## button because dwell is the only selection gesture the game has, and a player
## about to be asked to hold still for a second on a target should meet that idea
## here first. And the hand trail is always on screen, because the first thing a
## player needs to know is that the machine can see them.
##
## The screen never changes scenes. When the player finishes or skips it saves
## the profile and emits [signal finished]; the host decides where to go next.
## Run on its own with nothing connected (F6 in the editor), it says so in a
## warning instead of sitting on "ready" with no explanation.
class_name UTFKctCalibrationUI
extends Control

## Emitted once, after the profile is saved. [param skipped] is true when the
## player skipped and got the default profile.
signal finished(skipped: bool)

## UTFKctAccessibilityManager's axis and edge constants, read from its script:
## autoload members cannot be read at compile time, and the step table has to
## be a constant.
const AccessibilityManagerScript = preload("res://addons/utfpr_kinect/core/accessibility_manager.gd")
const AXIS_HORIZONTAL: int = AccessibilityManagerScript.AXIS_HORIZONTAL
const AXIS_VERTICAL: int = AccessibilityManagerScript.AXIS_VERTICAL
const EDGE_MIN: int = AccessibilityManagerScript.EDGE_MIN
const EDGE_MAX: int = AccessibilityManagerScript.EDGE_MAX

## Order matters: horizontal first, because sideways reach is the one most
## games depend on. Prompt and hint are localization keys, resolved per step;
## the audio ids are semantic narration ids for the host's
## UTFKctHost.play_instruction hook.
const STEPS: Array[Dictionary] = [
	{
		"axis": AXIS_HORIZONTAL,
		"edge": EDGE_MIN,
		"prompt_key": "calibration.left.prompt",
		# Shown instead once the other hand stands in for a player with one arm.
		"fallback_key": "calibration.left.prompt_any",
		"hint_key": "calibration.left.hint",
		"audio": &"calibrate_left",
		"hands": [&"left"],
	},
	{
		"axis": AXIS_HORIZONTAL,
		"edge": EDGE_MAX,
		"prompt_key": "calibration.right.prompt",
		"fallback_key": "calibration.right.prompt_any",
		"hint_key": "calibration.right.hint",
		"audio": &"calibrate_right",
		"hands": [&"right"],
	},
	{
		"axis": AXIS_VERTICAL,
		"edge": EDGE_MAX,
		"prompt_key": "calibration.up.prompt",
		"hint_key": "calibration.up.hint",
		"audio": &"calibrate_up",
		"hands": [&"left", &"right"],
	},
	{
		"axis": AXIS_VERTICAL,
		"edge": EDGE_MIN,
		"prompt_key": "calibration.down.prompt",
		"hint_key": "calibration.down.hint",
		"audio": &"calibrate_down",
		"hands": [&"left", &"right"],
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

var _dwell: UTFKctDwellDetector
var _step_index: int = -1
var _current_axis: int = -1
var _pause_left: float = 0.0
var _finished: bool = false
var _needs_rearm: bool = false
## Where the next step's hand was at the moment of the last capture. The next
## edge arms only after that hand moves REARM_DISTANCE_METRES from here.
var _previous_capture: Vector3 = Vector3.ZERO
var _has_rearm_origin: bool = false

var _trail: Array[Vector2] = []
var _trail_timer: float = 0.0
var _cursor: Vector2 = Vector2(0.5, 0.5)
var _tracked: bool = false
## The hand this step reads is TRACKED right now, so a hold may fill.
var _sample_live: bool = false
## True while the prompt shows the step's fallback wording.
var _prompt_fallback: bool = false

## One warning per process when finished has no listener.
static var _warned_unconnected: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if theme == null:
		theme = UTFKctSettings.ui_theme()

	_prompt = get_node_or_null(prompt_label_path) as Label
	_hint = get_node_or_null(hint_label_path) as Label
	_skip = get_node_or_null(skip_label_path) as Label
	_status = get_node_or_null(status_label_path) as Label
	_step_label = get_node_or_null(step_label_path) as Label

	_dwell = UTFKctDwellDetector.new()
	_dwell.name = "ConfirmDwell"
	# More forgiving than gameplay dwell: the player is being asked to hold a
	# pose at the edge of their reach, which is the hardest place to be still.
	_dwell.cancel_tolerance = 0.18
	_dwell.dwell_completed.connect(_on_confirm)
	add_child(_dwell)

	if _skip != null:
		_skip.text = UTFKctHost.text(&"calibration.skip")
	UTFKctHost.events.locale_changed.connect(_on_locale_changed)

	_advance_step()
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	if _finished:
		return

	if InputMap.has_action(&"calibration_skip") and Input.is_action_just_pressed(&"calibration_skip"):
		_skip_calibration()
		return

	_tracked = UTFKctInputManager.is_player_tracked()
	var sample := _current_sample()
	var offset: Vector3 = sample["offset"]
	_sample_live = _tracked and bool(sample["tracked"])
	_cursor = _pseudo(offset)

	if _sample_live:
		_sample_trail(delta)
	elif not _tracked:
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
		if bool(sample["ok"]):
			_try_rearm(offset)
		_update_status()
		queue_redraw()
		return

	_update_prompt(sample)
	# The step's hand only has to be seen and be still. There is no target to
	# be inside of, because the whole point is that we do not know the range yet.
	# Only the axis being measured counts as drift: on an up or down step the
	# reading can pass from one hand to the other, and that sideways jump is not
	# the player moving.
	var held := _cursor
	if _current_axis == AXIS_VERTICAL:
		held.x = 0.5
	else:
		held.y = 0.5
	_dwell.feed(_sample_live, held, delta)
	_update_status()
	queue_redraw()


func _draw() -> void:
	var rect := get_rect()
	draw_rect(Rect2(Vector2.ZERO, rect.size), COLOUR_BACKGROUND, true)

	_draw_trail(rect.size)
	_draw_hands(rect.size)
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


## Pseudo-normalized: raw metres against a fixed reference span, so drift
## tolerance keeps its meaning before any range has been demonstrated.
func _pseudo(offset: Vector3) -> Vector2:
	return Vector2(0.5 + offset.x / TRAIL_REFERENCE_SPAN, 0.5 + offset.y / TRAIL_REFERENCE_SPAN)


## What this step reads, from UTFKctAccessibilityManager.calibration_sample().
func _current_sample() -> Dictionary:
	if _step_index < 0 or _step_index >= STEPS.size():
		return {"ok": false, "tracked": false, "hand": &"", "offset": Vector3.ZERO}
	var step := STEPS[_step_index]
	return UTFKctAccessibilityManager.calibration_sample(int(step["axis"]), int(step["edge"]))


func _step_hands() -> Array:
	if _step_index < 0 or _step_index >= STEPS.size():
		return []
	return STEPS[_step_index]["hands"]


func _draw_trail(size: Vector2) -> void:
	if _trail.size() < 2:
		return
	for i in range(1, _trail.size()):
		var age := float(i) / float(_trail.size())
		var colour := COLOUR_TRAIL
		colour.a = age * 0.55
		draw_line(
			UTFKctHandCursor.to_screen(_trail[i - 1], size),
			UTFKctHandCursor.to_screen(_trail[i], size),
			colour,
			maxf(3.0, 14.0 * age),
			true
		)


## Both hands, always. The hand or hands this step asks for are drawn large;
## the other is a small outline so the player can see it is not being read.
func _draw_hands(size: Vector2) -> void:
	if not _tracked:
		return
	var wanted := _step_hands()
	for hand: StringName in [&"left", &"right"]:
		if hand in wanted:
			continue
		var centre := UTFKctHandCursor.to_screen(_pseudo(UTFKctAccessibilityManager.get_hand_offset(hand)), size)
		var colour := COLOUR_TRAIL if UTFKctAccessibilityManager.is_hand_offset_live(hand) else COLOUR_DIM
		draw_arc(centre, 26.0, 0.0, TAU, 48, Color(colour.r, colour.g, colour.b, 0.6), 4.0, true)
	if wanted.size() < 2:
		return
	# Both hands count for up and down: mark the one not being recorded too.
	var sample := _current_sample()
	for hand: StringName in wanted:
		if hand == sample["hand"]:
			continue
		var centre := UTFKctHandCursor.to_screen(_pseudo(UTFKctAccessibilityManager.get_hand_offset(hand)), size)
		var colour := COLOUR_ACCENT if UTFKctAccessibilityManager.is_hand_offset_live(hand) else COLOUR_DIM
		draw_arc(centre, 40.0, 0.0, TAU, 56, colour, 5.0, true)
		draw_circle(centre, 12.0, colour)


func _draw_cursor(size: Vector2) -> void:
	var centre := UTFKctHandCursor.to_screen(_cursor, size)
	var colour := COLOUR_ACCENT if _sample_live else COLOUR_DIM
	draw_circle(centre, 52.0, Color(colour.r, colour.g, colour.b, 0.22))
	draw_arc(centre, 52.0, 0.0, TAU, 64, colour, 6.0, true)
	draw_circle(centre, 16.0, colour)


## The dwell fill, drawn as a ring around the hand so the player's attention
## never has to leave their own movement.
func _draw_progress(size: Vector2) -> void:
	if _dwell.progress <= 0.0:
		return
	var centre := UTFKctHandCursor.to_screen(_cursor, size)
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
		UTFKctAccessibilityManager.begin_calibration(axis)

	_prompt_fallback = false
	if _prompt != null:
		_prompt.text = UTFKctHost.text(str(step["prompt_key"]))
	if _hint != null:
		_hint.text = UTFKctHost.text(&"calibration.move_first") if _needs_rearm else UTFKctHost.text(str(step["hint_key"]))
	if _step_label != null:
		_step_label.text = _step_count_text()
	UTFKctHost.play_instruction(step["audio"] as StringName)


func _step_count_text() -> String:
	var step_format := UTFKctHost.text(&"calibration.step_count")
	return step_format % [_step_index + 1, STEPS.size()] if step_format.contains("%d") else step_format


## Puts every visible word back in the new language, in whatever state the
## screen is in: a step's prompt, its "got it" pause, or the final "ready".
func _on_locale_changed(_code: String) -> void:
	if _skip != null:
		_skip.text = "" if _finished else UTFKctHost.text(&"calibration.skip")
	if _finished:
		if _prompt != null:
			_prompt.text = UTFKctHost.text(&"calibration.ready")
		return
	if _step_index < 0 or _step_index >= STEPS.size():
		return
	var step := STEPS[_step_index]
	var got_it := _pause_left > 0.0
	if _prompt != null:
		if got_it:
			_prompt.text = UTFKctHost.text(&"calibration.got_it")
		else:
			var key := str(step["fallback_key"]) if _prompt_fallback and step.has("fallback_key") else str(step["prompt_key"])
			_prompt.text = UTFKctHost.text(key)
	if _hint != null:
		if got_it:
			_hint.text = ""
		else:
			_hint.text = UTFKctHost.text(&"calibration.move_first") if _needs_rearm else UTFKctHost.text(str(step["hint_key"]))
	if _step_label != null:
		_step_label.text = _step_count_text()
	_update_status()


## A new edge only arms after a real move in that edge's direction, measured on
## the hand the new step reads. The player can take as long as needed; losing
## tracking never counts as a release.
func _try_rearm(offset: Vector3) -> void:
	if not _tracked or not _needs_rearm:
		return
	var step := STEPS[_step_index]
	var axis := int(step["axis"])
	var direction := int(step["edge"])
	if not _has_rearm_origin:
		# The next hand was out of view at the capture: start measuring now.
		_previous_capture = offset
		_has_rearm_origin = true
		return
	var distance := offset.x - _previous_capture.x if axis == AXIS_HORIZONTAL else offset.y - _previous_capture.y
	if distance * float(direction) < REARM_DISTANCE_METRES:
		return
	_needs_rearm = false
	_dwell.reset()
	if _hint != null:
		_hint.text = UTFKctHost.text(str(step["hint_key"]))


## Snapshot the hand the next step reads, so holding a pose, or the other hand
## already sitting further along, cannot count as moving toward the new edge.
func _snapshot_rearm_origin() -> void:
	_has_rearm_origin = false
	var next := _step_index + 1
	if next >= STEPS.size():
		return
	var sample := UTFKctAccessibilityManager.calibration_sample(int(STEPS[next]["axis"]), int(STEPS[next]["edge"]))
	if bool(sample["ok"]):
		_previous_capture = sample["offset"]
		_has_rearm_origin = true


func _on_confirm() -> void:
	if _finished or not _tracked or _needs_rearm or _pause_left > 0.0 or _step_index < 0 or _step_index >= STEPS.size():
		return
	var step := STEPS[_step_index]
	var sample := _current_sample()
	if not bool(sample["ok"]):
		return
	if not UTFKctAccessibilityManager.record_calibration_extreme(int(step["axis"]), int(step["edge"])):
		return
	_snapshot_rearm_origin()
	UTFKctHost.play_sfx(&"confirm")
	if _prompt != null:
		_prompt.text = UTFKctHost.text(&"calibration.got_it")
	if _hint != null:
		_hint.text = ""
	_pause_left = STEP_PAUSE_SECONDS


## A side step names one hand. When the other hand is standing in for it, the
## prompt stops naming the hand the player is not using.
func _update_prompt(sample: Dictionary) -> void:
	if _prompt == null or _step_index < 0 or _step_index >= STEPS.size():
		return
	var step := STEPS[_step_index]
	if not step.has("fallback_key") or not bool(sample["ok"]):
		return
	var fallback: bool = not (sample["hand"] in (step["hands"] as Array))
	if fallback == _prompt_fallback:
		return
	_prompt_fallback = fallback
	var key := str(step["fallback_key"]) if fallback else str(step["prompt_key"])
	_prompt.text = UTFKctHost.text(key)


func _update_status() -> void:
	if _status == null:
		return
	if not _tracked:
		_status.text = UTFKctHost.text(&"calibration.looking_for_you")
		_status.add_theme_color_override("font_color", COLOUR_DIM)
		return
	_status.text = UTFKctHost.text(&"calibration.i_can_see_you")
	_status.add_theme_color_override("font_color", COLOUR_TRAIL)


func _skip_calibration() -> void:
	# A fresh default profile, not whatever half-finished capture is in flight.
	UTFKctAccessibilityManager.cancel_calibration()
	UTFKctAccessibilityManager.set_profile(UTFKctAccessibilityProfile.new())
	_hand_off(UTFKctAccessibilityManager.get_profile(), true)


func _complete() -> void:
	# Widening a too-small range happens here, inside finish_calibration.
	UTFKctAccessibilityManager.finish_calibration()
	_hand_off(UTFKctAccessibilityManager.get_profile())


func _hand_off(profile: UTFKctAccessibilityProfile, skipped: bool = false) -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	UTFKctAccessibilityManager.save_profile(profile)
	if _prompt != null:
		_prompt.text = UTFKctHost.text(&"calibration.ready")
	if _hint != null:
		_hint.text = ""
	if _skip != null:
		_skip.text = ""
	queue_redraw()
	if finished.get_connections().is_empty() and not _warned_unconnected:
		_warned_unconnected = true
		push_warning("UTFKctCalibrationUI: nothing is connected to finished(skipped), so the screen stays "
			+ "here. The host connects finished and changes scene from it.")
	finished.emit(skipped)
