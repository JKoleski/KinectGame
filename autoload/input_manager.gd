## Picks an input source, turns both hands into steady 0..1 cursors, and runs
## the four gestures the whole game is built from.
##
## Both hands are always read. Each has its own cursor, filter, resting state,
## dwell hold and claimed target, keyed by a fixed id (&"left" or &"right"), so
## a hand that drops to INFERRED freezes only its own cursor and never swaps
## identity with the other. The legacy single-cursor calls follow a "primary"
## hand that changes only after the current one has been unable to point for
## PRIMARY_HANDOFF_SECONDS, never on one flickering frame.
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
## Per-hand dwell. The target-only dwell_* signals above still fire for every
## hand, so older listeners keep working; these add which hand is holding.
signal hand_dwell_started(hand: StringName, target_id: StringName)
signal hand_dwell_progress_changed(hand: StringName, target_id: StringName, progress: float)
signal hand_dwell_completed(hand: StringName, target_id: StringName)
signal hand_dwell_cancelled(hand: StringName, target_id: StringName)
## The legacy single cursor moved to the other hand.
signal primary_hand_changed(hand: StringName)
## Multiplayer roster signals, forwarded from [method get_roster]. Prefixed so
## they never mix with the single-player player_detected / player_lost above.
## They only fire while multiplayer is enabled.
signal roster_player_joined(slot: PlayerSlot)
signal roster_player_left(slot: PlayerSlot)
signal roster_slot_changed(slot: PlayerSlot, old_body_id: int)
signal roster_player_lost(slot: PlayerSlot)
signal roster_player_restored(slot: PlayerSlot)
signal multiplayer_changed(enabled: bool)
signal join_mode_changed(mode: StringName)

const HAND_LEFT: StringName = &"left"
const HAND_RIGHT: StringName = &"right"

## Resting-hand guard, in calibrated 0..1 height. A hand whose cursor is below
## REST_ENTER_Y hangs at the player's side: its cursor is drawn dim and it can
## neither hover nor charge a target. It wakes again above REST_EXIT_Y.
## Calibration's "down" step records the lowered arms as 0, so a relaxed arm
## lands here. The mouse is never resting.
const REST_ENTER_Y: float = 0.10
const REST_EXIT_Y: float = 0.16
## A hand that stops being TRACKED keeps its frozen cursor on screen, and keeps
## counting as "still over" whatever it was over, for this long.
const HAND_GRACE_SECONDS: float = 0.6
## How long the primary hand must be unable to point before the legacy cursor
## moves to the other hand.
const PRIMARY_HANDOFF_SECONDS: float = 0.4

## Multiplayer settings live beside the bridge debug settings, in their own
## section of the supervisor's config file.
const MULTIPLAYER_SECTION := "multiplayer"
## Raising a hand is the default because nobody does it by accident.
## stand_still and either stay available as an explicit setting.
const DEFAULT_JOIN_MODE: StringName = PlayerRoster.JOIN_RAISE_HAND


## One hand's cursor and hold. Never re-keyed: the left hand is always "left".
class Hand:
	var id: StringName
	var joint: int
	var smoothed: Vector2 = Vector2(0.5, 0.5)
	var filter = HandMotionFilter.new()
	var dwell: DwellDetector
	var owner: StringName = &""
	var resting: bool = false
	var seen: bool = false
	var since_tracked: float = INF

	func _init(p_id: StringName, p_joint: int) -> void:
		id = p_id
		joint = p_joint

	func reset() -> void:
		filter.reset()
		seen = false
		resting = false
		since_tracked = INF


var _adapters: Array[InputAdapter] = []
var _active: InputAdapter = null
var _state: PlayerInputState = PlayerInputState.new()
var _tracked: bool = false

var _hands: Dictionary = {}
var _primary: StringName = HAND_RIGHT
var _primary_idle: float = 0.0
var _cursor_body_id := -1
var _joint_filters: Dictionary = {}
var _joint_tracking: Dictionary = {}
var _joint_body_id := -1
## The target most recently claimed through the legacy set_cursor_owner().
var _legacy_target: StringName = &""

var _swipe: SwipeDetector
var _movement: MovementDetector
var _lean: LeanDetector
var _bridge_supervisor: Node = null

## Multiplayer is opt-in. The roster always exists so callers can hold a
## reference, but it is only fed while [member _multiplayer] is on. The single
## _state pipeline above never reads it.
var _roster: PlayerRoster = PlayerRoster.new(1)
var _multiplayer: bool = false
## Upper bound asked for; the roster is further capped by the device.
var _max_players: int = PlayerRoster.HARD_MAX_PLAYERS


func _ready() -> void:
	process_priority = -100
	_build_detectors()
	_connect_roster()
	_load_multiplayer_settings()
	_apply_multiplayer_cmdline(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	_register_adapters()
	_select_adapter()
	# After the adapters, so the UDP receiver is bound before the supervisor
	# listens for an already running bridge.
	_bridge_supervisor = BridgeSupervisorScript.new()
	# Before add_child: the supervisor's first launch must already carry --multi.
	_bridge_supervisor.set("multi", _multiplayer)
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
	_update_hands(delta)
	_update_primary(delta)
	_feed_gestures(delta)
	_update_roster()


# --- Public surface ----------------------------------------------------------


func is_player_tracked() -> bool:
	return _tracked


## The two hand ids, left first. Keys for every per-hand call.
func get_hand_ids() -> Array[StringName]:
	return [HAND_LEFT, HAND_RIGHT]


## "A hand is found": at least one hand is TRACKED right now. Readiness checks
## and "hand found" messages ask this.
func is_any_hand_tracked() -> bool:
	for id: StringName in get_hand_ids():
		if is_hand_tracked(id):
			return true
	return false


## True when this hand is TRACKED this frame. The mouse drives only "right".
func is_hand_tracked(hand: StringName) -> bool:
	if not _tracked or not _hands.has(hand):
		return false
	if get_active_source() == &"mouse_keyboard" and hand != HAND_RIGHT:
		return false
	var joint := _state.get_joint((_hands[hand] as Hand).joint)
	return joint != null and joint.tracking == GenericJoint.Tracking.TRACKED


## True while the hand hangs at the player's side (see REST_ENTER_Y).
func is_hand_resting(hand: StringName) -> bool:
	return _hands.has(hand) and (_hands[hand] as Hand).resting


## TRACKED and raised: this hand may charge a hold.
func is_hand_pointing(hand: StringName) -> bool:
	return is_hand_tracked(hand) and not is_hand_resting(hand)


## Raised, and either TRACKED or frozen for less than HAND_GRACE_SECONDS. A
## present hand still counts as "over" a target for arming rules, so one
## INFERRED frame cannot look like the hand leaving.
func is_hand_present(hand: StringName) -> bool:
	if is_hand_pointing(hand):
		return true
	return is_hand_visible(hand) and not is_hand_resting(hand)


## Whether a cursor should be drawn for this hand at all.
func is_hand_visible(hand: StringName) -> bool:
	if not _tracked or not _hands.has(hand):
		return false
	if get_active_source() == &"mouse_keyboard" and hand != HAND_RIGHT:
		return false
	if is_hand_tracked(hand):
		return true
	var h := _hands[hand] as Hand
	return h.seen and h.since_tracked < HAND_GRACE_SECONDS


## This hand's cursor: 0..1, calibrated, smoothed. Frozen while not TRACKED.
func get_hand_cursor(hand: StringName) -> Vector2:
	return (_hands[hand] as Hand).smoothed if _hands.has(hand) else Vector2(0.5, 0.5)


## The hand behind the legacy single cursor.
func get_primary_hand() -> StringName:
	return _primary


## True when the primary hand, the one behind the legacy single cursor, is
## TRACKED. New code asks is_any_hand_tracked() or is_hand_pointing().
func is_cursor_hand_tracked() -> bool:
	return is_hand_tracked(_primary)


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


## Raw metres, sensor camera space, of the primary hand.
func get_hand_position() -> Vector3:
	var joint := _state.get_joint((_hands[_primary] as Hand).joint)
	return joint.position if joint != null and joint.is_usable() else Vector3.ZERO


## The legacy single cursor: the primary hand's cursor, 0..1 on both axes,
## calibrated to this player, smoothed. x grows to the player's right, y up.
func get_normalized_hand_position() -> Vector2:
	return get_hand_cursor(_primary)


## Both usable Kinect hands, in calibrated 0..1 coordinates. Mouse play keeps
## one blade so the adapter's synthetic resting arm cannot cut targets.
func get_normalized_hands() -> Dictionary:
	var hands: Dictionary = {}
	if not _tracked:
		return hands
	if get_active_source() == &"mouse_keyboard":
		hands[HAND_RIGHT] = get_hand_cursor(HAND_RIGHT)
		return hands
	for entry in [
		[HAND_LEFT, GenericJoint.Id.HAND_LEFT],
		[HAND_RIGHT, GenericJoint.Id.HAND_RIGHT],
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


# --- Targets and holds -------------------------------------------------------


## A target claims one hand while that hand is over it, and releases it with an
## empty id. Dwell runs per hand for whatever it holds. A target belongs to one
## hand at a time, so two hands on one tile cannot both complete it: the claim
## is refused (returns false) while the other hand holds that target.
func set_hand_owner(hand: StringName, target_id: StringName) -> bool:
	if not _hands.has(hand):
		return false
	var h := _hands[hand] as Hand
	if target_id == h.owner:
		return true
	if not String(target_id).is_empty() and not String(get_target_hand(target_id)).is_empty():
		return false
	var previous := h.owner
	var holding := h.dwell.is_active()
	h.owner = target_id
	h.dwell.reset()
	if holding and not String(previous).is_empty():
		hand_dwell_cancelled.emit(hand, previous)
		dwell_cancelled.emit(previous)
	return true


func get_hand_owner(hand: StringName) -> StringName:
	return (_hands[hand] as Hand).owner if _hands.has(hand) else &""


## The hand holding a target, or an empty id.
func get_target_hand(target_id: StringName) -> StringName:
	if String(target_id).is_empty():
		return &""
	for id: StringName in get_hand_ids():
		if (_hands[id] as Hand).owner == target_id:
			return id
	return &""


func get_hand_dwell_progress(hand: StringName) -> float:
	return (_hands[hand] as Hand).dwell.progress if _hands.has(hand) else 0.0


## Legacy single-cursor claim: gives the target to the primary hand, taking it
## from the other hand if needed. An empty id releases the primary hand and any
## hand still holding the last legacy target.
func set_cursor_owner(target_id: StringName) -> void:
	if String(target_id).is_empty():
		set_hand_owner(_primary, &"")
		var holder := get_target_hand(_legacy_target)
		if not String(holder).is_empty():
			set_hand_owner(holder, &"")
		_legacy_target = &""
		return
	var other := get_target_hand(target_id)
	if not String(other).is_empty() and other != _primary:
		set_hand_owner(other, &"")
	_legacy_target = target_id
	set_hand_owner(_primary, target_id)


## The primary hand's target, or the other hand's when the primary holds none.
func get_cursor_owner() -> StringName:
	var own := get_hand_owner(_primary)
	if not String(own).is_empty():
		return own
	return get_hand_owner(_other_hand(_primary))


## Progress of the hold get_cursor_owner() reports.
func get_dwell_progress() -> float:
	var hand := _primary
	if String(get_hand_owner(hand)).is_empty():
		hand = _other_hand(_primary)
	return get_hand_dwell_progress(hand)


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
	_reset_hands()
	_joint_filters.clear()
	_joint_tracking.clear()
	_joint_body_id = -1
	# Body ids from one source mean nothing to another, so seats start over.
	if _multiplayer:
		_roster.reset(Time.get_ticks_msec())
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
		_reset_hands()
		_cursor_body_id = _state.body_id
		_joint_filters.clear()
		_joint_tracking.clear()
		_joint_body_id = _state.body_id
		player_detected.emit()
	else:
		_reset_hands()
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


## Each hand is normalized on its own through the calibrated range, and only a
## TRACKED sample moves its cursor. An INFERRED or missing hand freezes its own
## cursor and leaves the other hand alone.
func _update_hands(delta: float) -> void:
	# Keeps AccessibilityManager's calibration view of both hands current.
	AccessibilityManager.normalize_hand(_state, (_hands[_primary] as Hand).joint)
	if not _tracked:
		return
	if _state.body_id != _cursor_body_id:
		# A different person: the previous player's partial holds and claims
		# must not carry over, or the newcomer could finish someone else's hold.
		_cancel_holds(true)
		_reset_hands()
		_cursor_body_id = _state.body_id
	var mouse := get_active_source() == &"mouse_keyboard"
	# Sensor joints were already filtered in _filter_joints.
	var strength := AccessibilityManager.get_smoothing() if mouse else 0.0
	for id: StringName in get_hand_ids():
		var h := _hands[id] as Hand
		var point := AccessibilityManager.normalize_joint(_state, h.joint)
		if not is_hand_tracked(id) or point.x < 0.0:
			h.since_tracked += delta
			continue
		h.smoothed = h.filter.update(point, delta, strength, GenericJoint.Tracking.TRACKED)
		h.seen = true
		h.since_tracked = 0.0
		if mouse:
			h.resting = false
		elif h.resting:
			h.resting = h.smoothed.y < REST_EXIT_Y
		else:
			h.resting = h.smoothed.y < REST_ENTER_Y


## The primary hand moves to the other hand only after it has been unable to
## point for PRIMARY_HANDOFF_SECONDS while the other hand can.
func _update_primary(delta: float) -> void:
	if not _tracked or is_hand_pointing(_primary):
		_primary_idle = 0.0
		return
	_primary_idle += delta
	var other := _other_hand(_primary)
	if _primary_idle >= PRIMARY_HANDOFF_SECONDS and is_hand_pointing(other):
		_set_primary(other)


func _set_primary(hand: StringName) -> void:
	if hand == _primary:
		return
	_primary = hand
	_primary_idle = 0.0
	# The jump between hands is neither a swipe nor an aim movement.
	_swipe.reset()
	_movement.reset()
	primary_hand_changed.emit(hand)


func _other_hand(hand: StringName) -> StringName:
	return HAND_LEFT if hand == HAND_RIGHT else HAND_RIGHT


func _reset_hands() -> void:
	_cursor_body_id = -1
	for id: StringName in get_hand_ids():
		(_hands[id] as Hand).reset()
	_primary_idle = 0.0
	_set_primary(HAND_RIGHT)


func _feed_gestures(delta: float) -> void:
	if not _tracked:
		return
	var cursor := get_normalized_hand_position()
	_swipe.feed(cursor, delta)
	_movement.feed(cursor, delta)
	_lean.feed(_state, delta)
	for id: StringName in get_hand_ids():
		var h := _hands[id] as Hand
		h.dwell.feed(not String(h.owner).is_empty() and is_hand_pointing(id), h.smoothed, delta)


func _build_detectors() -> void:
	_swipe = SwipeDetector.new()
	_swipe.name = "SwipeDetector"
	_swipe.swiped.connect(_on_swiped)
	add_child(_swipe)

	for entry in [[HAND_LEFT, GenericJoint.Id.HAND_LEFT], [HAND_RIGHT, GenericJoint.Id.HAND_RIGHT]]:
		var id: StringName = entry[0]
		var h := Hand.new(id, int(entry[1]))
		h.dwell = DwellDetector.new()
		h.dwell.name = "DwellDetector_%s" % id
		h.dwell.dwell_started.connect(_on_dwell_started.bind(id))
		h.dwell.dwell_progress_changed.connect(_on_dwell_progress_changed.bind(id))
		h.dwell.dwell_completed.connect(_on_dwell_completed.bind(id))
		h.dwell.dwell_cancelled.connect(_on_dwell_cancelled.bind(id))
		add_child(h.dwell)
		_hands[id] = h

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
	_cancel_holds(false)
	_movement.reset()
	_lean.reset()


## Cancels every hand's hold, telling its target, and optionally drops every
## claim so targets have to be claimed afresh.
func _cancel_holds(release: bool) -> void:
	for id: StringName in get_hand_ids():
		var h := _hands[id] as Hand
		var holding := h.dwell.is_active()
		var owner := h.owner
		h.dwell.reset()
		if release:
			h.owner = &""
		if holding and not String(owner).is_empty():
			hand_dwell_cancelled.emit(id, owner)
			dwell_cancelled.emit(owner)


func _on_swiped(direction: int) -> void:
	if direction < 0:
		swipe_left.emit()
	else:
		swipe_right.emit()


func _on_dwell_started(hand: StringName) -> void:
	var target := get_hand_owner(hand)
	hand_dwell_started.emit(hand, target)
	dwell_started.emit(target)


func _on_dwell_progress_changed(progress: float, hand: StringName) -> void:
	var target := get_hand_owner(hand)
	hand_dwell_progress_changed.emit(hand, target, progress)
	dwell_progress_changed.emit(target, progress)


func _on_dwell_completed(hand: StringName) -> void:
	var target := get_hand_owner(hand)
	hand_dwell_completed.emit(hand, target)
	dwell_completed.emit(target)


func _on_dwell_cancelled(hand: StringName) -> void:
	var target := get_hand_owner(hand)
	hand_dwell_cancelled.emit(hand, target)
	dwell_cancelled.emit(target)


func _on_lean_changed(direction: int) -> void:
	lean_changed.emit(direction)


# --- Multiplayer roster ------------------------------------------------------


## The roster of player slots. Idle (no players, never updated) unless
## multiplayer is enabled.
func get_roster() -> PlayerRoster:
	return _roster


func is_multiplayer_enabled() -> bool:
	return _multiplayer


## Turns the roster on or off. Off frees every slot. The single-player state,
## both hand cursors, dwell and gestures behave the same either way. With
## [param persist] the choice is saved for the next session. The bridge
## supervisor restarts a bridge it launched so --multi matches.
func set_multiplayer_enabled(enabled: bool, persist: bool = false) -> void:
	if persist:
		_save_multiplayer_setting("enabled", enabled)
	if enabled == _multiplayer:
		return
	_multiplayer = enabled
	if not enabled:
		_roster.reset(Time.get_ticks_msec())
	if is_instance_valid(_bridge_supervisor) and _bridge_supervisor.has_method("set_multi"):
		_bridge_supervisor.call("set_multi", enabled)
	multiplayer_changed.emit(enabled)


func get_join_mode() -> StringName:
	return _roster.join_mode


## One of [constant PlayerRoster.JOIN_MODES]. Returns false for anything else.
func set_join_mode(mode: StringName, persist: bool = false) -> bool:
	var before := _roster.join_mode
	if not _roster.set_join_mode(mode):
		return false
	if persist:
		_save_multiplayer_setting("join_mode", String(mode))
	if mode != before:
		join_mode_changed.emit(mode)
	return true


func cycle_join_mode(persist: bool = false) -> StringName:
	set_join_mode(PlayerRoster.next_join_mode(_roster.join_mode), persist)
	return _roster.join_mode


## Most players wanted at once, 1..6. The live roster is also capped by how
## many bodies the active device tracks.
func set_max_players(count: int) -> void:
	_max_players = clampi(count, 1, PlayerRoster.HARD_MAX_PLAYERS)
	if _multiplayer:
		_sync_roster_size()


func get_max_players() -> int:
	return _max_players


## Bodies the active source can track at once.
func get_device_max_bodies() -> int:
	return _active.get_max_bodies() if _active != null else 1


## Feeds the roster after the single-player work, from fresh states that the
## single pipeline never touches.
func _update_roster() -> void:
	if not _multiplayer or _active == null:
		return
	_sync_roster_size()
	_roster.update(_active.get_all_player_states(), Time.get_ticks_msec())


func _sync_roster_size() -> void:
	_roster.set_max_players(mini(_max_players, get_device_max_bodies()), Time.get_ticks_msec())


func _connect_roster() -> void:
	_roster.set_join_mode(DEFAULT_JOIN_MODE)
	_roster.player_joined.connect(func(slot: PlayerSlot) -> void: roster_player_joined.emit(slot))
	_roster.player_left.connect(func(slot: PlayerSlot) -> void: roster_player_left.emit(slot))
	_roster.slot_changed.connect(func(slot: PlayerSlot, old_id: int) -> void: roster_slot_changed.emit(slot, old_id))
	_roster.player_lost.connect(func(slot: PlayerSlot) -> void: roster_player_lost.emit(slot))
	_roster.player_restored.connect(func(slot: PlayerSlot) -> void: roster_player_restored.emit(slot))


func _multiplayer_config_path() -> String:
	if is_instance_valid(_bridge_supervisor):
		return str(_bridge_supervisor.get("config_path"))
	return BridgeSupervisorScript.CONFIG_PATH


func _load_multiplayer_settings() -> void:
	var config := ConfigFile.new()
	if config.load(_multiplayer_config_path()) != OK:
		return
	_multiplayer = bool(config.get_value(MULTIPLAYER_SECTION, "enabled", false))
	_roster.set_join_mode(StringName(str(config.get_value(MULTIPLAYER_SECTION, "join_mode", DEFAULT_JOIN_MODE))))


## Writes one key and leaves the others as saved. The live values may carry
## command-line overrides that are meant for this run only, so saving the
## whole section would make them stick.
func _save_multiplayer_setting(key: String, value: Variant) -> void:
	var path := _multiplayer_config_path()
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(MULTIPLAYER_SECTION, key, value)
	config.save(path)


## --multiplayer / --no-multiplayer and --join-mode=raise_hand|stand_still|either
## override the saved settings for this run only.
func _apply_multiplayer_cmdline(args: PackedStringArray) -> void:
	for arg in args:
		if arg == "--multiplayer":
			_multiplayer = true
		elif arg == "--no-multiplayer":
			_multiplayer = false
		elif arg.begins_with("--join-mode="):
			_roster.set_join_mode(StringName(arg.get_slice("=", 1)))
		elif arg.begins_with("--max-players="):
			_max_players = clampi(int(arg.get_slice("=", 1)), 1, PlayerRoster.HARD_MAX_PLAYERS)


## The movement detector, for a component that wants raw aim deltas rather than
## the absolute cursor. Rotation components use this.
func get_movement_detector() -> MovementDetector:
	return _movement
