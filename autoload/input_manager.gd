## Picks an input source, turns it into a smoothed 0..1 cursor, and runs the
## four gestures the whole game is built from.
##
## Everything above this node sees normalized numbers and signals. It never
## learns which source produced them, which is what lets the same minigame run
## from a sensor or from a mouse with no branch anywhere.
extends Node

const HandMotionFilter = preload("res://input/hand_motion_filter.gd")
const BridgeSupervisorScript = preload("res://input/bridge_supervisor.gd")

signal player_detected()
signal player_lost()
signal adapter_changed(source_id: StringName)
signal swipe_left()
signal swipe_right()
signal dwell_started(target_id: StringName)
signal dwell_progress_changed(target_id: StringName, progress: float)
signal dwell_completed(target_id: StringName)
signal dwell_cancelled(target_id: StringName)
signal lean_changed(direction: int)

var _adapters: Array[InputAdapter] = []
var _active: InputAdapter = null
var _state: PlayerInputState = PlayerInputState.new()
var _tracked: bool = false

var _normalized: Vector2 = Vector2(0.5, 0.5)
var _smoothed: Vector2 = Vector2(0.5, 0.5)
var _cursor_filter = HandMotionFilter.new()
var _cursor_body_id := -1
var _joint_filters: Dictionary = {}
var _joint_tracking: Dictionary = {}
var _joint_body_id := -1
var _cursor_owner: StringName = &""

var _swipe: SwipeDetector
var _dwell: DwellDetector
var _movement: MovementDetector
var _lean: LeanDetector
var _bridge_supervisor: Node = null


func _ready() -> void:
	process_priority = -100
	_build_detectors()
	_register_adapters()
	_select_adapter()
	# After the adapters, so the UDP receiver is bound before the supervisor
	# listens for an already running bridge.
	_bridge_supervisor = BridgeSupervisorScript.new()
	add_child(_bridge_supervisor)


func _exit_tree() -> void:
	if is_instance_valid(_bridge_supervisor):
		_bridge_supervisor.call("shutdown_now")
	for adapter in _adapters:
		adapter.shutdown()
	_adapters.clear()
	_active = null


func _process(delta: float) -> void:
	for adapter in _adapters:
		adapter.poll(delta)

	_select_adapter()

	if _active == null:
		return

	_state = _active.get_player_state()
	_update_tracking()
	_filter_joints(delta)
	_update_cursor(delta)
	_feed_gestures(delta)


# --- Public surface ----------------------------------------------------------


func is_player_tracked() -> bool:
	return _tracked


## True when a player is tracked and the hand that moves the cursor is itself
## TRACKED. The cursor freezes on an inferred or missing hand, so any hold,
## countdown or "hand found" message must ask this, not is_player_tracked().
func is_cursor_hand_tracked() -> bool:
	if not _tracked:
		return false
	var profile := AccessibilityManager.get_profile()
	return _state.cursor_hand_tracked(profile.preferred_hand, profile.auto_hand)


func get_player_state() -> PlayerInputState:
	return _state


## Most recent Kinect v2 depth mask for the tracked body, or an empty
## dictionary when no current mask is available. Pixels use row-major bits,
## least significant bit first within each byte.
func get_player_silhouette() -> Dictionary:
	if not _tracked or _active == null or not (get_active_source() in [&"kinect_v1", &"kinect_v2"]):
		return {}
	var bridge := _active as KinectBridgeAdapter
	return bridge.get_player_silhouette() if bridge != null else {}


## Raw metres, sensor camera space.
func get_hand_position() -> Vector3:
	var hand := _state.best_hand(
		AccessibilityManager.get_profile().preferred_hand,
		AccessibilityManager.get_profile().auto_hand
	)
	return hand.position if hand != null else Vector3.ZERO


## The cursor: 0..1 on both axes, calibrated to this player, smoothed.
## x grows to the player's right, y grows upward.
func get_normalized_hand_position() -> Vector2:
	return _smoothed


## Both usable Kinect hands, in calibrated 0..1 coordinates. Mouse play keeps
## one blade so the adapter's synthetic resting arm cannot cut targets.
func get_normalized_hands() -> Dictionary:
	var hands: Dictionary = {}
	if not _tracked:
		return hands
	if get_active_source() == &"mouse_keyboard":
		hands[&"right"] = _smoothed
		return hands
	for entry in [
		[&"left", GenericJoint.Id.HAND_LEFT],
		[&"right", GenericJoint.Id.HAND_RIGHT],
	]:
		var joint := _state.get_joint(int(entry[1]))
		if joint == null or joint.tracking != GenericJoint.Tracking.TRACKED:
			continue
		var point := AccessibilityManager.normalize_joint(_state, int(entry[1]))
		if point.x >= 0.0:
			hands[entry[0]] = point
	return hands


func get_torso_position() -> Vector3:
	var torso := _state.get_joint(GenericJoint.Id.TORSO)
	if torso != null and torso.is_usable():
		return torso.position
	return _state.shoulder_center()


func get_active_source() -> StringName:
	return _active.get_source_id() if _active != null else &""


func get_device_info() -> Dictionary:
	return _active.get_device_info() if _active != null else {}


## The node that launches and restarts the Kinect bridge process, or null.
## The debug overlay drives it; gameplay never needs it.
func get_bridge_supervisor() -> Node:
	return _bridge_supervisor


## A target claims the cursor while it is under it, and releases with an empty
## id. Dwell runs for whoever holds the claim.
func set_cursor_owner(target_id: StringName) -> void:
	if target_id == _cursor_owner:
		return
	var previous := _cursor_owner
	_cursor_owner = target_id
	if not String(previous).is_empty() and _dwell.is_active():
		_dwell.reset()
		dwell_cancelled.emit(previous)
	else:
		_dwell.reset()


func get_cursor_owner() -> StringName:
	return _cursor_owner


func get_dwell_progress() -> float:
	return _dwell.progress


## Everything the debug overlay needs about arbitration, with no device names
## hard coded anywhere but the adapters themselves.
func get_adapter_report() -> Array:
	var report: Array = []
	for adapter in _adapters:
		report.append({
			"source_id": adapter.get_source_id(),
			"priority": adapter.get_priority(),
			"available": adapter.is_available(),
			"active": adapter == _active,
			"diagnostics": adapter.get_diagnostics(),
		})
	return report


# --- Arbitration -------------------------------------------------------------


func _register_adapters() -> void:
	for adapter in InputAdapter.create_all():
		if adapter.initialize():
			_adapters.append(adapter)
			adapter.device_announced.connect(_on_device_announced)
			adapter.device_lost.connect(_on_device_lost)
	_adapters.sort_custom(func(a: InputAdapter, b: InputAdapter) -> bool:
		return a.get_priority() > b.get_priority())


## The available adapter with the highest priority wins. A source appearing
## mid-session takes over; a source disappearing hands control straight back.
func _select_adapter() -> void:
	var best: InputAdapter = null
	for adapter in _adapters:
		if not adapter.is_available():
			continue
		if best == null or adapter.get_priority() > best.get_priority():
			best = adapter
	if best == _active:
		return
	_active = best
	_reset_gestures()
	_cursor_filter.reset()
	_cursor_body_id = -1
	_joint_filters.clear()
	_joint_tracking.clear()
	_joint_body_id = -1
	if _active != null:
		AccessibilityManager.apply_device_defaults(_active.get_device_info())
		adapter_changed.emit(_active.get_source_id())


func _on_device_announced(info: Dictionary) -> void:
	AccessibilityManager.apply_device_defaults(info)


func _on_device_lost() -> void:
	_select_adapter()


# --- Per-frame work ----------------------------------------------------------


func _update_tracking() -> void:
	var now := _state.player_tracked
	if now == _tracked:
		return
	_tracked = now
	if _tracked:
		_cursor_filter.reset()
		_cursor_body_id = _state.body_id
		_joint_filters.clear()
		_joint_tracking.clear()
		_joint_body_id = _state.body_id
		player_detected.emit()
	else:
		_cursor_filter.reset()
		_cursor_body_id = -1
		_joint_filters.clear()
		_joint_tracking.clear()
		_joint_body_id = -1
		_reset_gestures()
		player_lost.emit()


## Filter the rendered sensor state once, before calibration and gestures read
## it. Inferred samples retain their confidence but cannot move a trusted joint.
func _filter_joints(delta: float) -> void:
	if not _tracked or get_active_source() == &"mouse_keyboard":
		return
	if _state.body_id != _joint_body_id:
		_joint_filters.clear()
		_joint_tracking.clear()
		_joint_body_id = _state.body_id
	var strength := AccessibilityManager.get_smoothing()
	for id in _state.joints.keys():
		var joint := _state.get_joint(int(id))
		if joint == null or joint.tracking == GenericJoint.Tracking.NOT_TRACKED:
			_joint_filters.erase(id)
			_joint_tracking.erase(id)
			continue
		if joint.tracking == GenericJoint.Tracking.TRACKED:
			if not _joint_filters.has(id):
				_joint_filters[id] = HandMotionFilter.new()
			var filter = _joint_filters[id]
			if _joint_tracking.get(id, GenericJoint.Tracking.TRACKED) != GenericJoint.Tracking.TRACKED:
				filter.reset()
			joint.position = filter.update_joint(joint.position, delta, strength)
		elif _joint_filters.has(id):
			joint.position = _joint_filters[id].get_joint_position()
		_joint_tracking[id] = joint.tracking
	for id in _joint_filters.keys():
		if not _state.joints.has(id):
			_joint_filters.erase(id)
			_joint_tracking.erase(id)


func _update_cursor(delta: float) -> void:
	_normalized = AccessibilityManager.normalize_hand(_state)
	if _tracked:
		if _state.body_id != _cursor_body_id:
			_cursor_filter.reset()
			_cursor_body_id = _state.body_id
		var hand := _state.best_hand(
			AccessibilityManager.get_profile().preferred_hand,
			AccessibilityManager.get_profile().auto_hand)
		if hand != null and hand.tracking == GenericJoint.Tracking.TRACKED:
			_smoothed = _cursor_filter.update(_normalized, delta,
				0.0 if get_active_source() != &"mouse_keyboard" else AccessibilityManager.get_smoothing(),
				hand.tracking)


func _feed_gestures(delta: float) -> void:
	if not _tracked:
		return
	_swipe.feed(_smoothed, delta)
	_movement.feed(_smoothed, delta)
	_lean.feed(_state, delta)
	_dwell.feed(not String(_cursor_owner).is_empty() and is_cursor_hand_tracked(), _smoothed, delta)


func _build_detectors() -> void:
	_swipe = SwipeDetector.new()
	_swipe.name = "SwipeDetector"
	_swipe.swiped.connect(_on_swiped)
	add_child(_swipe)

	_dwell = DwellDetector.new()
	_dwell.name = "DwellDetector"
	_dwell.dwell_started.connect(_on_dwell_started)
	_dwell.dwell_progress_changed.connect(_on_dwell_progress_changed)
	_dwell.dwell_completed.connect(_on_dwell_completed)
	_dwell.dwell_cancelled.connect(_on_dwell_cancelled)
	add_child(_dwell)

	_movement = MovementDetector.new()
	_movement.name = "MovementDetector"
	add_child(_movement)

	_lean = LeanDetector.new()
	_lean.name = "LeanDetector"
	_lean.lean_changed.connect(_on_lean_changed)
	add_child(_lean)


func _reset_gestures() -> void:
	_swipe.reset()
	# A hold in progress when the player is lost is cancelled out loud, so the
	# target that showed its charge clears it instead of freezing part-full.
	var holding := _dwell.is_active()
	_dwell.reset()
	if holding and not String(_cursor_owner).is_empty():
		dwell_cancelled.emit(_cursor_owner)
	_movement.reset()
	_lean.reset()


func _on_swiped(direction: int) -> void:
	if direction < 0:
		swipe_left.emit()
	else:
		swipe_right.emit()


func _on_dwell_started() -> void:
	dwell_started.emit(_cursor_owner)


func _on_dwell_progress_changed(progress: float) -> void:
	dwell_progress_changed.emit(_cursor_owner, progress)


func _on_dwell_completed() -> void:
	dwell_completed.emit(_cursor_owner)


func _on_dwell_cancelled() -> void:
	dwell_cancelled.emit(_cursor_owner)


func _on_lean_changed(direction: int) -> void:
	lean_changed.emit(direction)


## The movement detector, for a component that wants raw aim deltas rather than
## the absolute cursor. Rotation components use this.
func get_movement_detector() -> MovementDetector:
	return _movement
