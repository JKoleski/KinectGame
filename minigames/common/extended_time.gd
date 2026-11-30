## Menu buttons inside a minigame (pause, continue, settings, games, retry)
## join the "extended_time" group and hold for SCALE times the player's dwell
## time, so a hand resting on one during play does not fire it. The hub and
## Settings never tag their buttons, so there they keep the player's time.
class_name ExtendedTime
extends Node

const GROUP := &"extended_time"
const SCALE := 2.0
const NODE_NAME := "ExtendedTime"

## Target id -> tagged nodes in the tree. A modal rebuilt with the same ids
## enters before the old one is freed, so the override stays until the last one leaves.
static var _live: Dictionary = {}

var _target_id: StringName = &""


## Tags [param button]. [param target_id] is its module hold id. Leave it empty
## for a button that times its own hold with seconds_for().
static func tag(button: Node, target_id: StringName = &"") -> void:
	button.add_to_group(GROUP)
	if String(target_id).is_empty() or button.has_node(NODE_NAME):
		return
	var helper := ExtendedTime.new()
	helper.name = NODE_NAME
	helper._target_id = target_id
	button.add_child(helper, false, Node.INTERNAL_MODE_BACK)


## The hold time for [param node]: doubled when tagged, the player's own otherwise.
static func seconds_for(node: Node) -> float:
	var base := UTFKctAccessibilityManager.get_dwell_duration()
	return base * SCALE if node != null and node.is_in_group(GROUP) else base


func _enter_tree() -> void:
	_live[_target_id] = int(_live.get(_target_id, 0)) + 1
	_apply()
	if not UTFKctAccessibilityManager.profile_changed.is_connected(_on_profile_changed):
		UTFKctAccessibilityManager.profile_changed.connect(_on_profile_changed)


func _exit_tree() -> void:
	if UTFKctAccessibilityManager.profile_changed.is_connected(_on_profile_changed):
		UTFKctAccessibilityManager.profile_changed.disconnect(_on_profile_changed)
	var count := int(_live.get(_target_id, 0)) - 1
	if count > 0:
		_live[_target_id] = count
		return
	_live.erase(_target_id)
	UTFKctInputManager.set_target_dwell_seconds(String(_target_id), 0.0)


func _apply() -> void:
	UTFKctInputManager.set_target_dwell_seconds(String(_target_id), seconds_for(get_parent()))


func _on_profile_changed(_profile: UTFKctAccessibilityProfile) -> void:
	_apply()
