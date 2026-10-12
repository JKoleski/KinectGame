## The ring that fills while the player holds still.
##
## 21 frames, picked by progress rather than played on a clock. docs/ASSETS.md is
## explicit about this and the reason is worth keeping in the file: dwell
## progress goes down as well as up. A tremor drifts the hand off target,
## UTFKctDwellDetector bleeds progress back rather than snapping to zero, and a timed
## animation would keep marching forward while the real hold was slipping away.
## Frame from progress always tells the truth.
##
## The ring also has to say its progress without colour, so the art carries a
## knob at the head of the arc and a complete circle at 100%. Reading the
## angle of the knob is enough.
class_name UTFKctDwellProgress
extends Sprite2D

const FRAME_COUNT: int = 21
const LAST_FRAME: int = FRAME_COUNT - 1

## How long a completed ring stays at full before it clears, so the player sees
## the thing they earned.
const HOLD_AFTER_COMPLETE: float = 0.35

const FRAMES: Array = [
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_00.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_01.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_02.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_03.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_04.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_05.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_06.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_07.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_08.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_09.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_10.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_11.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_12.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_13.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_14.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_15.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_16.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_17.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_18.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_19.svg"),
	preload("res://addons/utfpr_kinect/assets/dwell/dwell_ring_20.svg"),
]

## Leave empty to follow whichever target the cursor is dwelling on. Set it to
## show progress for one target only.
@export var only_target: StringName = &""
## Leave empty to follow holds from any pointer. Set to a pointer id (&"left",
## &"right", &"p1", &"p2_left", ...) to show only that pointer's hold, which is
## how each cursor gets its own ring. Set it before the ring enters the tree.
@export var only_hand: StringName = &""

var _progress: float = 0.0
var _hold_left: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	centered = true
	visible = false
	set_frame_index(0)

	UTFKctInputManager.hand_dwell_started.connect(_on_hand_started)
	UTFKctInputManager.hand_dwell_progress_changed.connect(_on_hand_progress)
	UTFKctInputManager.hand_dwell_completed.connect(_on_hand_completed)
	UTFKctInputManager.hand_dwell_cancelled.connect(_on_hand_cancelled)


func _process(delta: float) -> void:
	if _hold_left <= 0.0:
		return
	_hold_left -= delta
	if _hold_left <= 0.0:
		_clear()


## The whole rule, in one place, so a test can check it without a scene tree.
## Progress outside 0..1 clamps rather than erroring, because a caller feeding a
## slightly overshot value should still get a sensible ring.
static func frame_for_progress(progress: float) -> int:
	return clampi(int(round(clampf(progress, 0.0, 1.0) * float(LAST_FRAME))), 0, LAST_FRAME)


func set_progress(progress: float) -> void:
	_progress = clampf(progress, 0.0, 1.0)
	set_frame_index(frame_for_progress(_progress))


func get_frame_index() -> int:
	return frame_for_progress(_progress)


func set_frame_index(index: int) -> void:
	texture = FRAMES[clampi(index, 0, LAST_FRAME)] as Texture2D


func _accepts(target_id: StringName) -> bool:
	if String(only_target).is_empty():
		return true
	return target_id == only_target


func _wants_hand(hand: StringName) -> bool:
	return String(only_hand).is_empty() or hand == only_hand


func _on_hand_started(hand: StringName, target_id: StringName) -> void:
	if _wants_hand(hand):
		_on_started(target_id)


func _on_hand_progress(hand: StringName, target_id: StringName, progress: float) -> void:
	if _wants_hand(hand):
		_on_progress(target_id, progress)


func _on_hand_completed(hand: StringName, target_id: StringName) -> void:
	if _wants_hand(hand):
		_on_completed(target_id)


func _on_hand_cancelled(hand: StringName, target_id: StringName) -> void:
	if _wants_hand(hand):
		_on_cancelled(target_id)


func _on_started(target_id: StringName) -> void:
	if not _accepts(target_id):
		return
	_hold_left = 0.0
	visible = true
	set_progress(0.0)


func _on_progress(target_id: StringName, progress: float) -> void:
	if not _accepts(target_id):
		return
	_hold_left = 0.0
	visible = true
	set_progress(progress)


func _on_completed(target_id: StringName) -> void:
	if not _accepts(target_id):
		return
	set_progress(1.0)
	visible = true
	_hold_left = HOLD_AFTER_COMPLETE


func _on_cancelled(target_id: StringName) -> void:
	if not _accepts(target_id):
		return
	_clear()


## Cancellation is not a failure and gets no announcement. The ring simply is
## not there any more, and the player can start the hold again whenever.
func _clear() -> void:
	_hold_left = 0.0
	set_progress(0.0)
	visible = false
