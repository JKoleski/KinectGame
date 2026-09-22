## Hold the hand still over this to activate it.
##
## The target does not time anything. [InputManager] owns the single dwell clock
## for the whole game, and this node's entire job is to claim that clock while
## the cursor is over it and to let go when the cursor leaves. Claiming is what
## [method InputManager.set_cursor_owner] means, and every dwell signal the
## manager emits carries the id of whoever held the claim, so a target can tell
## its own progress from someone else's.
##
## One clock means two targets can never both be filling, which for this audience
## matters more than any convenience a per-target timer would buy.
class_name DwellTarget
extends Interactable

signal activated()
signal progress_changed(progress: float)

## Identity used for the cursor claim and to filter the manager's signals. Must
## be unique within a scene. Empty means the target is inert.
@export var target_id: StringName = &""

## Seconds. 0 means use the player's calibrated dwell duration, which is almost
## always the right answer.
@export var duration_override: float = 0.0

## Screen pixels at 1920x1080, never world units, so a target down the street is
## exactly as easy to hit as one in the foreground. The project floor is 140 px.
## Smaller values are raised, with a warning, rather than silently shipping a
## target the player cannot hit.
@export var radius: float = 140.0

## Stop responding after the first activation. A retry-friendly target leaves
## this false.
@export var one_shot: bool = false

const MINIMUM_RADIUS: float = 140.0

var _activated_once: bool = false
var _holds_claim: bool = false
var _dwell_detector: DwellDetector = null


func _ready() -> void:
	if radius < MINIMUM_RADIUS:
		push_warning("DwellTarget \"%s\": radius %.0f raised to the %.0f px floor." % [
			String(target_id), radius, MINIMUM_RADIUS
		])
		radius = MINIMUM_RADIUS
	screen_radius = radius

	if String(target_id).is_empty():
		push_warning("DwellTarget at %s has no target_id and will never activate." % str(get_path()))

	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(_on_focus_exited)

	InputManager.dwell_started.connect(_on_dwell_started)
	InputManager.dwell_progress_changed.connect(_on_dwell_progress_changed)
	InputManager.dwell_completed.connect(_on_dwell_completed)
	InputManager.dwell_cancelled.connect(_on_dwell_cancelled)

	super()


func _exit_tree() -> void:
	_release_claim()


func set_enabled(v: bool) -> void:
	super(v)
	if not enabled:
		_release_claim()


## How full this target's ring is, 0..1. Zero unless this target holds the claim.
func get_progress() -> float:
	if not _holds_claim:
		return 0.0
	return InputManager.get_dwell_progress()


func has_activated() -> bool:
	return _activated_once


## Make the target available again. Retry is always allowed, so this never reads
## as undoing a failure.
func reset() -> void:
	_activated_once = false


# --- Claiming the shared dwell clock -----------------------------------------


func _on_focus_entered() -> void:
	if not _can_take_claim():
		return
	_holds_claim = true
	_apply_duration_override()
	InputManager.set_cursor_owner(target_id)


func _on_focus_exited() -> void:
	_release_claim()


func _can_take_claim() -> bool:
	if not enabled or String(target_id).is_empty():
		return false
	return not (one_shot and _activated_once)


func _release_claim() -> void:
	if not _holds_claim:
		return
	_holds_claim = false
	_clear_duration_override()
	if is_instance_valid(InputManager) and InputManager.get_cursor_owner() == target_id:
		InputManager.set_cursor_owner(&"")


## The one dwell clock lives inside InputManager as a named child. Reaching it by
## name on a singleton is not a path walk up the tree, and a missing detector
## simply means the profile duration is used, which is the safe default.
func _detector() -> DwellDetector:
	if _dwell_detector == null or not is_instance_valid(_dwell_detector):
		_dwell_detector = InputManager.get_node_or_null(^"DwellDetector") as DwellDetector
	return _dwell_detector


func _apply_duration_override() -> void:
	var detector := _detector()
	if detector != null:
		detector.duration_override = maxf(0.0, duration_override)


func _clear_duration_override() -> void:
	var detector := _detector()
	if detector != null:
		detector.duration_override = 0.0


# --- Signals from the shared clock, filtered to this target ------------------


func _is_mine(id: StringName) -> bool:
	return _holds_claim and id == target_id and not String(target_id).is_empty()


func _on_dwell_started(id: StringName) -> void:
	if _is_mine(id):
		progress_changed.emit(0.0)


func _on_dwell_progress_changed(id: StringName, progress: float) -> void:
	if _is_mine(id):
		progress_changed.emit(progress)


func _on_dwell_cancelled(id: StringName) -> void:
	if _is_mine(id):
		progress_changed.emit(0.0)


func _on_dwell_completed(id: StringName) -> void:
	if not _is_mine(id):
		return
	_activated_once = true
	progress_changed.emit(1.0)
	activated.emit()
	interact()
	# Let go so the clock is free for the next target, and so a player who keeps
	# their hand where it is does not retrigger.
	_release_claim()
