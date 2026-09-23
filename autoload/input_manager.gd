## Picks an input source, turns it into a smoothed 0..1 cursor, and runs the
## four gestures the whole game is built from.
##
## Everything above this node sees normalized numbers and signals. It never
## learns which source produced them, which is what lets the same minigame run
## from a sensor or from a mouse with no branch anywhere.
extends Node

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
var _cursor_owner: StringName = &""

var _swipe: SwipeDetector
var _dwell: DwellDetector
var _movement: MovementDetector
var _lean: LeanDetector


func _ready() -> void:
	process_priority = -100
	_build_detectors()
	_register_adapters()
	_select_adapter()


func _exit_tree() -> void:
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
	_update_cursor(delta)
	_feed_gestures(delta)


# --- Public surface ----------------------------------------------------------


func is_player_tracked() -> bool:
	return _tracked


func get_player_state() -> PlayerInputState:
	return _state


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
		player_detected.emit()
	else:
		_reset_gestures()
		player_lost.emit()


func _update_cursor(delta: float) -> void:
	_normalized = AccessibilityManager.normalize_hand(_state)
	var smoothing := AccessibilityManager.get_smoothing()
	if smoothing <= 0.0:
		_smoothed = _normalized
		return
	# Frame rate independent exponential smoothing, tuned so the profile number
	# means the same thing at 30 and at 144 frames per second.
	var alpha := 1.0 - pow(smoothing, delta * 60.0)
	_smoothed = _smoothed.lerp(_normalized, clampf(alpha, 0.0, 1.0))


func _feed_gestures(delta: float) -> void:
	if not _tracked:
		return
	_swipe.feed(_smoothed, delta)
	_movement.feed(_smoothed, delta)
	_lean.feed(_state, delta)
	_dwell.feed(not String(_cursor_owner).is_empty(), _smoothed, delta)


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
	_dwell.reset()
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
