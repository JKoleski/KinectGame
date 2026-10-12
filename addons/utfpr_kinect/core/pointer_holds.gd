## Every pointer's cursor record, claimed target and dwell hold.
##
## A pointer is one cursor: &"left" or &"right" for the single player, or a
## seat pointer such as &"p1" or &"p2_left" (see UTFKctInputManager). Each keeps its
## own filter, resting state, claim and UTFKctDwellDetector, keyed by a fixed id that
## is never re-used for another hand. UTFKctInputManager decides where the cursors
## are; this node only keeps the records and runs the holds.
##
## A target claims one pointer while that pointer is over it. A target belongs
## to one pointer at a time, so two hands on one tile cannot both complete it.
## Every hold that ends without the player finishing it is announced through
## [signal hand_dwell_cancelled], so the target that showed its charge clears
## it instead of freezing part-full.
extends Node

signal hand_dwell_started(hand: StringName, target_id: StringName)
signal hand_dwell_progress_changed(hand: StringName, target_id: StringName, progress: float)
signal hand_dwell_completed(hand: StringName, target_id: StringName)
signal hand_dwell_cancelled(hand: StringName, target_id: StringName)

const HandMotionFilter = preload("res://addons/utfpr_kinect/core/hand_motion_filter.gd")

## Resting-hand guard, in calibrated 0..1 height. A hand whose cursor is below
## REST_ENTER_Y hangs at the player's side: its cursor is drawn dim and it can
## neither hover nor charge a target. It wakes again above REST_EXIT_Y.
## Calibration's "down" step records the lowered arms as 0, so a relaxed arm
## lands here. The mouse is never resting.
const REST_ENTER_Y: float = 0.10
const REST_EXIT_Y: float = 0.16

const HAND_LEFT: StringName = &"left"
const HAND_RIGHT: StringName = &"right"


## One pointer's cursor and hold. Never re-keyed: the left hand is always
## "left". A seat pointer also records its slot and which hand it reads now.
class Pointer:
	var id: StringName
	var joint: int
	var smoothed: Vector2 = Vector2(0.5, 0.5)
	var filter = HandMotionFilter.new()
	var dwell: UTFKctDwellDetector
	## The claimed target, empty for none.
	var owner: StringName = &""
	var resting: bool = false
	var seen: bool = false
	var since_tracked: float = INF
	## Slot index for a seat pointer, -1 for the single-player hands.
	var slot: int = -1
	## &"left" or &"right": the hand this pointer reads right now.
	var side: StringName = &""
	## Follow mode: seconds the followed hand has been unable to point.
	var idle: float = 0.0
	## The slot's joined_ms when this pointer was made. A different value means
	## a different player took the seat, so the pointer starts over.
	var joined_ms: int = -1

	func _init(p_id: StringName, p_side: StringName) -> void:
		id = p_id
		side = p_side
		joint = joint_for(p_side)

	func reset() -> void:
		filter.reset()
		seen = false
		resting = false
		since_tracked = INF

	## A TRACKED sample moved the cursor to [param point]. A pointer that
	## [param can_rest] (not the mouse) goes resting below REST_ENTER_Y and
	## wakes above REST_EXIT_Y.
	func take_sample(point: Vector2, can_rest: bool) -> void:
		smoothed = point
		seen = true
		since_tracked = 0.0
		if not can_rest:
			resting = false
		elif resting:
			resting = smoothed.y < REST_EXIT_Y
		else:
			resting = smoothed.y < REST_ENTER_Y

	## Follows the other hand from now on.
	func switch_side(next: StringName) -> void:
		side = next
		joint = joint_for(next)
		idle = 0.0
		resting = false
		filter.reset()

	static func joint_for(hand: StringName) -> int:
		return UTFKctGenericJoint.Id.HAND_LEFT if hand == HAND_LEFT else UTFKctGenericJoint.Id.HAND_RIGHT


## pointer id -> Pointer
var _pointers: Dictionary = {}


func has_pointer(id: StringName) -> bool:
	return _pointers.has(id)


## The record for one pointer, or null.
func get_pointer(id: StringName) -> Pointer:
	return _pointers.get(id, null) as Pointer


func get_ids() -> Array:
	return _pointers.keys()


## Makes a pointer reading [param side]. [param slot] and [param joined_ms]
## tie a seat pointer to the player holding that seat.
func add_pointer(id: StringName, side: StringName, slot: int = -1, joined_ms: int = -1) -> Pointer:
	var pointer := Pointer.new(id, side)
	pointer.slot = slot
	pointer.joined_ms = joined_ms
	var dwell := UTFKctDwellDetector.new()
	dwell.name = "DwellDetector_%s" % id
	dwell.dwell_started.connect(func() -> void: hand_dwell_started.emit(id, get_claim(id)))
	dwell.dwell_progress_changed.connect(func(progress: float) -> void:
		hand_dwell_progress_changed.emit(id, get_claim(id), progress))
	dwell.dwell_completed.connect(func() -> void: hand_dwell_completed.emit(id, get_claim(id)))
	dwell.dwell_cancelled.connect(func() -> void: hand_dwell_cancelled.emit(id, get_claim(id)))
	add_child(dwell)
	pointer.dwell = dwell
	_pointers[id] = pointer
	return pointer


## Drops a pointer, cancelling its hold out loud.
func remove_pointer(id: StringName) -> void:
	var pointer := get_pointer(id)
	if pointer == null:
		return
	_pointers.erase(id)
	end_hold(pointer, &"")
	remove_child(pointer.dwell)
	pointer.dwell.queue_free()


## Gives [param target_id] to a pointer, or releases it with an empty id. The
## claim is refused (false) while another pointer holds that target. Changing
## the claim ends the pointer's current hold.
func claim(id: StringName, target_id: StringName) -> bool:
	var pointer := get_pointer(id)
	if pointer == null:
		return false
	if target_id == pointer.owner:
		return true
	if not String(target_id).is_empty() and not String(find_holder(target_id)).is_empty():
		return false
	end_hold(pointer, target_id)
	return true


func get_claim(id: StringName) -> StringName:
	var pointer := get_pointer(id)
	return pointer.owner if pointer != null else &""


## The pointer holding a target, or an empty id.
func find_holder(target_id: StringName) -> StringName:
	if String(target_id).is_empty():
		return &""
	for id: StringName in _pointers:
		if (_pointers[id] as Pointer).owner == target_id:
			return id
	return &""


func get_progress(id: StringName) -> float:
	var pointer := get_pointer(id)
	return pointer.dwell.progress if pointer != null else 0.0


## Ends a pointer's hold for a reason that is not the player's doing.
## [param next_claim] replaces the claim (empty releases it); null keeps it.
## The target that was charging hears [signal hand_dwell_cancelled] once the
## pointer is already updated.
func end_hold(pointer: Pointer, next_claim: Variant = null) -> void:
	var holding := pointer.dwell.is_active()
	var previous := pointer.owner
	pointer.dwell.reset()
	if next_claim != null:
		pointer.owner = next_claim
	if holding and not String(previous).is_empty():
		hand_dwell_cancelled.emit(pointer.id, previous)


## Ends the holds of the listed pointers; [param release] also drops their
## claims so targets have to be claimed afresh.
func cancel_holds(ids: Array, release: bool) -> void:
	for id: StringName in ids:
		var pointer := get_pointer(id)
		if pointer == null:
			continue
		if release:
			end_hold(pointer, &"")
		else:
			end_hold(pointer)


## One frame of a pointer's hold. Only a claimed, pointing hand charges.
func feed(id: StringName, pointing: bool, delta: float) -> void:
	var pointer := get_pointer(id)
	if pointer != null:
		pointer.dwell.feed(not String(pointer.owner).is_empty() and pointing, pointer.smoothed, delta)
