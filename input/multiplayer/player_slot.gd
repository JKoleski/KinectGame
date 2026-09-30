## One seat in a multiplayer session.
##
## A slot keeps its index, colour and label for as long as the player holds it,
## even when the sensor loses the body for a moment or hands out a new body id.
## [PlayerRoster] is the only writer of the binding fields. Gameplay reads them.
##
## Nothing in here touches the live bridge or any autoload, so a slot can be
## built and driven entirely from test data.
class_name PlayerSlot
extends RefCounted

enum Status {
	## Free. Nobody is bound.
	EMPTY,
	## Bound and seen this frame.
	ACTIVE,
	## Bound, but the body was missing this frame. The slot is reserved until
	## the roster's grace period runs out.
	LOST,
}

const HandMotionFilterScript := preload("res://input/hand_motion_filter.gd")

## Okabe-Ito colours, chosen to stay distinct under the common colour vision
## deficiencies. Always pair a colour with [member label] on screen.
const COLORS: Array[Color] = [
	Color(0.902, 0.624, 0.0),
	Color(0.337, 0.706, 0.914),
	Color(0.0, 0.620, 0.451),
	Color(0.941, 0.894, 0.259),
	Color(0.800, 0.475, 0.655),
	Color(0.835, 0.369, 0.0),
]

var index: int = 0
var status: int = Status.EMPTY
## The bridge's body id currently bound to this slot, 0 when empty.
var body_id: int = 0
## The most recent state for the bound body. Owned by whoever fed the roster;
## the roster does not copy it.
var state: PlayerInputState = null
## Last known body root (hip centre, torso, or shoulder centre) in metres.
## Used to re-acquire the player when the sensor issues a new body id.
var root_position: Vector3 = Vector3.ZERO
var joined_ms: int = -1
var last_seen_ms: int = -1
var lost_since_ms: int = -1
var left_ms: int = -1
## How many times this slot moved to a different body id without the player
## leaving. Diagnostics only.
var rebind_count: int = 0
var color: Color = Color.WHITE
## Short, language-neutral tag such as "P1". Screens that need words should
## build them from [member index] through the locale tables.
var label: String = ""
## This player's own calibration. When null the slot uses the shared profile
## passed to [method resolve_profile].
var profile: AccessibilityProfile = null

## int (GenericJoint.Id) -> hand_motion_filter.gd instance
var _filters: Dictionary = {}


func _init(p_index: int = 0) -> void:
	index = p_index
	color = COLORS[p_index % COLORS.size()]
	label = "P%d" % (p_index + 1)


func is_occupied() -> bool:
	return status != Status.EMPTY


func is_active() -> bool:
	return status == Status.ACTIVE


func is_lost() -> bool:
	return status == Status.LOST


## The profile this player's input should be normalized with.
func resolve_profile(shared: AccessibilityProfile) -> AccessibilityProfile:
	return profile if profile != null else shared


## Metres to a 0..1 point for one joint, relative to this player's own
## shoulder centre and through this player's profile. Mirrors
## AccessibilityManager.normalize_joint so both paths agree on the maths.
## Returns (-1, -1) when the slot is not active or the joint is unusable.
func normalize_joint(id: int, shared: AccessibilityProfile) -> Vector2:
	var p := resolve_profile(shared)
	if p == null or status != Status.ACTIVE or state == null or not state.player_tracked:
		return Vector2(-1.0, -1.0)
	var joint := state.get_joint(id)
	if joint == null or not joint.is_usable():
		return Vector2(-1.0, -1.0)
	var rel := joint.position - state.shoulder_center()
	return Vector2(
		clampf(inverse_lerp(p.left_limit, p.right_limit, rel.x), 0.0, 1.0),
		clampf(inverse_lerp(p.down_limit, p.up_limit, rel.y), 0.0, 1.0)
	)


## Runs a normalized point through this player's own filter for [param id].
## Each slot keeps separate filters so one player's motion never smooths into
## another's cursor.
func filter_point(id: int, raw: Vector2, delta: float, strength: float,
		tracking: int = GenericJoint.Tracking.TRACKED) -> Vector2:
	var filter: Variant = _filters.get(id, null)
	if filter == null:
		filter = HandMotionFilterScript.new()
		_filters[id] = filter
	return filter.update(raw, delta, strength, tracking)


func reset_filters() -> void:
	for id: Variant in _filters:
		_filters[id].reset()


func has_filter(id: int) -> bool:
	return _filters.has(id)


## Roster only. A new player takes the slot.
func _bind_new(p_body_id: int, p_state: PlayerInputState, p_root: Vector3, now_ms: int) -> void:
	status = Status.ACTIVE
	body_id = p_body_id
	state = p_state
	root_position = p_root
	joined_ms = now_ms
	last_seen_ms = now_ms
	lost_since_ms = -1
	left_ms = -1
	rebind_count = 0
	reset_filters()


## Roster only. The same player was seen this frame, possibly under a new id.
func _refresh(p_body_id: int, p_state: PlayerInputState, p_root: Vector3, now_ms: int) -> void:
	if p_body_id != body_id:
		rebind_count += 1
		# A new id means a fresh skeleton fit. Do not ease from the old one.
		reset_filters()
	status = Status.ACTIVE
	body_id = p_body_id
	state = p_state
	root_position = p_root
	last_seen_ms = now_ms
	lost_since_ms = -1


## Roster only. The body was not seen this frame.
func _mark_lost(now_ms: int) -> void:
	if status == Status.ACTIVE:
		status = Status.LOST
		lost_since_ms = now_ms


## Roster only. The player left.
func _clear(now_ms: int) -> void:
	status = Status.EMPTY
	body_id = 0
	state = null
	lost_since_ms = -1
	left_ms = now_ms
	reset_filters()
