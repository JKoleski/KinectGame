## The single value object every adapter produces and every consumer reads.
##
## Carries raw metres only. Turning metres into a 0..1 cursor is
## AccessibilityProfile.normalize_joint's job and never an adapter's.
class_name PlayerInputState
extends RefCounted

var player_tracked: bool = false
## int (GenericJoint.Id) -> JointData
var joints: Dictionary = {}
var source_id: StringName = &""
var body_id: int = 0
var timestamp_ms: int = 0


## Returns null when the joint is absent.
func get_joint(id: int) -> JointData:
	return joints.get(id, null) as JointData


func set_joint(id: int, joint: JointData) -> void:
	joints[id] = joint


## Midpoint of the shoulders. Falls back to the torso, then the origin, so
## body-relative maths never has to null-check.
func shoulder_center() -> Vector3:
	var left := get_joint(GenericJoint.Id.SHOULDER_LEFT)
	var right := get_joint(GenericJoint.Id.SHOULDER_RIGHT)
	var left_ok := left != null and left.is_usable()
	var right_ok := right != null and right.is_usable()
	if left_ok and right_ok:
		return (left.position + right.position) * 0.5
	if left_ok:
		return left.position
	if right_ok:
		return right.position
	var torso := get_joint(GenericJoint.Id.TORSO)
	if torso != null and torso.is_usable():
		return torso.position
	return Vector3.ZERO


func duplicate_state() -> PlayerInputState:
	var copy := PlayerInputState.new()
	copy.player_tracked = player_tracked
	copy.source_id = source_id
	copy.body_id = body_id
	copy.timestamp_ms = timestamp_ms
	for id: Variant in joints:
		var j := joints[id] as JointData
		copy.joints[id] = j.duplicate_joint() if j != null else null
	return copy
