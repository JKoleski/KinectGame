## Per-joint One Euro filtering for the body that feeds the single pipeline.
##
## Runs once per frame on the rendered sensor state, before calibration and
## gestures read it, and moves the joints in place. A TRACKED sample moves its
## joint's filter. An INFERRED sample keeps its confidence but takes the
## filter's last trusted position, so a sensor guess cannot drag a joint. A
## NOT_TRACKED or vanished joint drops its filter, and a different body id
## starts every filter over.
extends RefCounted

const HandMotionFilter = preload("res://addons/utfpr_kinect/core/hand_motion_filter.gd")

## joint id -> hand_motion_filter.gd instance
var _filters: Dictionary = {}
## joint id -> the tracking level it had last frame
var _tracking: Dictionary = {}
var _body_id := -1


## Forgets every joint. [param body_id] is the body the next frames belong to,
## -1 for none.
func reset(body_id: int = -1) -> void:
	_filters.clear()
	_tracking.clear()
	_body_id = body_id


func apply(state: UTFKctPlayerInputState, delta: float, strength: float) -> void:
	if state.body_id != _body_id:
		reset(state.body_id)
	for id in state.joints.keys():
		var joint := state.get_joint(int(id))
		if joint == null or joint.tracking == UTFKctGenericJoint.Tracking.NOT_TRACKED:
			_filters.erase(id)
			_tracking.erase(id)
			continue
		if joint.tracking == UTFKctGenericJoint.Tracking.TRACKED:
			if not _filters.has(id):
				_filters[id] = HandMotionFilter.new()
			var filter = _filters[id]
			if _tracking.get(id, UTFKctGenericJoint.Tracking.TRACKED) != UTFKctGenericJoint.Tracking.TRACKED:
				filter.reset()
			joint.position = filter.update_joint(joint.position, delta, strength)
		elif _filters.has(id):
			joint.position = _filters[id].get_joint_position()
		_tracking[id] = joint.tracking
	for id in _filters.keys():
		if not state.joints.has(id):
			_filters.erase(id)
			_tracking.erase(id)
