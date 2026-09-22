## One tracked point on the player's body, in metres of sensor camera space.
##
## +X is the player's right, +Y is up, +Z is away from the sensor.
class_name JointData
extends RefCounted

var position: Vector3 = Vector3.ZERO
var tracking: int = GenericJoint.Tracking.NOT_TRACKED


static func create(p_position: Vector3, p_tracking: int) -> JointData:
	var j := JointData.new()
	j.position = p_position
	j.tracking = p_tracking
	return j


## Inferred joints count as usable so a brief dropout smooths through instead of
## reading as the player leaving.
func is_usable() -> bool:
	return tracking >= GenericJoint.Tracking.INFERRED


func duplicate_joint() -> JointData:
	return JointData.create(position, tracking)


func _to_string() -> String:
	return "JointData(%.3f, %.3f, %.3f, t=%d)" % [position.x, position.y, position.z, tracking]
