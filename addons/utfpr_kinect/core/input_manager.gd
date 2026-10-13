## Picks an input source, turns both hands into steady 0..1 cursors, and runs
## the gestures and holds the whole game is built from.
##
## Both hands are always read. Each has its own cursor, filter, resting state,
## dwell hold and claimed target, keyed by a fixed id (&"left" or &"right"), so
## a hand that drops to INFERRED freezes only its own cursor and never swaps
## identity with the other. The swipe and movement detectors read one hand, the
## "primary", which moves to the other hand only after the current one has been
## unable to point for PRIMARY_HANDOFF_SECONDS, never on one flickering frame.
##
## Everything above this node sees normalized numbers and signals. It never
## learns which source produced them, which is what lets the same minigame run
## from a sensor or from a mouse with no branch anywhere.
##
## Menus work with pointers, a superset of hands. With multiplayer off, or on
## with no seat taken, the pointers are exactly &"left" and &"right". Once a
## seat is taken they are the seated players' pointers in slot order: &"p1"..
## &"p6" in follow mode (one cursor per player, on the raised hand), or
## &"pN_left" / &"pN_right" in both-hands mode. Every per-hand call accepts a
## pointer id. Spectators have no pointer, so they cannot press anything. The
## lowest occupied seat (the lead) feeds the single-player pipeline, so
## gameplay that reads &"left" / &"right" follows that player.
##
## With a Kinect connected, control moves between the sensor and the mouse
## (see CONTROL_KINECT). While Kinect hands are on screen the OS cursor is
## hidden and every mouse event is swallowed; real mouse use takes control
## back. The sensor stays the arbitration winner the whole time, so the roster
## keeps reading Kinect bodies and no seat is freed by the hand-off itself.
##
## This node is the facade. The parts with their own rules live beside it in
## addons/utfpr_kinect/core/: pointer_holds.gd keeps every pointer's record, claim and hold,
## control_handoff.gd the Kinect/mouse timing, joint_smoother.gd the per-joint
## filtering, and multiplayer/multiplayer_settings.gd the saved settings and
## command-line flags.
extends Node

const BridgeSupervisorScript = preload("res://addons/utfpr_kinect/core/bridge_supervisor.gd")
const PointerHoldsScript = preload("res://addons/utfpr_kinect/core/pointer_holds.gd")
const ControlHandoffScript = preload("res://addons/utfpr_kinect/core/control_handoff.gd")
const JointSmootherScript = preload("res://addons/utfpr_kinect/core/joint_smoother.gd")
const MultiplayerSettings = preload("res://addons/utfpr_kinect/core/multiplayer/multiplayer_settings.gd")

signal player_detected()
signal player_lost()
signal adapter_changed(source_id: StringName)
signal swipe_left()
signal swipe_right()
signal lean_changed(direction: int)
## Per-pointer dwell: which hand or pointer is holding which target.
signal hand_dwell_started(hand: StringName, target_id: StringName)
signal hand_dwell_progress_changed(hand: StringName, target_id: StringName, progress: float)
signal hand_dwell_completed(hand: StringName, target_id: StringName)
signal hand_dwell_cancelled(hand: StringName, target_id: StringName)
## Multiplayer roster signals, forwarded from [method get_roster]. Prefixed so
## they never mix with the single-player player_detected / player_lost above.
## They only fire while multiplayer is enabled.
signal roster_player_joined(slot: UTFKctPlayerSlot)
signal roster_player_left(slot: UTFKctPlayerSlot)
signal roster_slot_changed(slot: UTFKctPlayerSlot, old_body_id: int)
signal roster_player_lost(slot: UTFKctPlayerSlot)
signal roster_player_restored(slot: UTFKctPlayerSlot)
signal multiplayer_changed(enabled: bool)
signal join_mode_changed(mode: StringName)
signal cursor_mode_changed(mode: StringName)
## The list [method get_pointer_ids] returns changed.
signal pointers_changed(ids: Array[StringName])
signal accepting_joins_changed(accepting: bool)
## Who drives the cursors changed: CONTROL_KINECT or CONTROL_MOUSE.
signal control_state_changed(state: StringName)

const HAND_LEFT: StringName = PointerHoldsScript.HAND_LEFT
const HAND_RIGHT: StringName = PointerHoldsScript.HAND_RIGHT

## Resting-hand guard, in calibrated 0..1 height. See pointer_holds.gd.
const REST_ENTER_Y: float = PointerHoldsScript.REST_ENTER_Y
const REST_EXIT_Y: float = PointerHoldsScript.REST_EXIT_Y
## A hand that stops being TRACKED keeps its frozen cursor on screen, and keeps
## counting as "still over" whatever it was over, for this long.
const HAND_GRACE_SECONDS: float = 0.6
## How long the primary hand must be unable to point before the swipe and
## movement detectors move to the other hand.
const PRIMARY_HANDOFF_SECONDS: float = 0.4

## Multiplayer settings live beside the bridge debug settings, in their own
## section of the supervisor's config file.
const MULTIPLAYER_SECTION := MultiplayerSettings.SECTION
const DEFAULT_JOIN_MODE: StringName = MultiplayerSettings.DEFAULT_JOIN_MODE

## follow: one cursor per seated player, on whichever hand that player raises.
## both_hands: two cursors per seated player.
const CURSOR_MODE_FOLLOW: StringName = MultiplayerSettings.CURSOR_MODE_FOLLOW
const CURSOR_MODE_BOTH_HANDS: StringName = MultiplayerSettings.CURSOR_MODE_BOTH_HANDS
const CURSOR_MODES: Array[StringName] = MultiplayerSettings.CURSOR_MODES
const DEFAULT_CURSOR_MODE: StringName = MultiplayerSettings.DEFAULT_CURSOR_MODE
## Follow mode: how long a seat's hand must be unable to point, while the other
## hand can, before the cursor moves to the other hand.
const SLOT_FOLLOW_HANDOFF_SECONDS: float = 0.4

## Control states and their timing. See control_handoff.gd.
const CONTROL_KINECT: StringName = ControlHandoffScript.KINECT
const CONTROL_MOUSE: StringName = ControlHandoffScript.MOUSE
const CONTROL_HANDS_GONE_SECONDS: float = ControlHandoffScript.HANDS_GONE_SECONDS
const CONTROL_MOUSE_STILL_SECONDS: float = ControlHandoffScript.MOUSE_STILL_SECONDS
const CONTROL_MOUSE_TRAVEL_FRACTION: float = ControlHandoffScript.MOUSE_TRAVEL_FRACTION
const CONTROL_MOUSE_TRAVEL_WINDOW_SECONDS: float = ControlHandoffScript.MOUSE_TRAVEL_WINDOW_SECONDS
const MOUSE_SOURCE: StringName = UTFKctInputAdapter.SOURCE_MOUSE

## Seat pointer ids, by slot index.
const SLOT_POINTERS: Array[StringName] = [&"p1", &"p2", &"p3", &"p4", &"p5", &"p6"]
const SLOT_LEFT_POINTERS: Array[StringName] = [
	&"p1_left", &"p2_left", &"p3_left", &"p4_left", &"p5_left", &"p6_left",
]
const SLOT_RIGHT_POINTERS: Array[StringName] = [
	&"p1_right", &"p2_right", &"p3_right", &"p4_right", &"p5_right", &"p6_right",
]


var _adapters: Array[UTFKctInputAdapter] = []
var _active: UTFKctInputAdapter = null
var _state: UTFKctPlayerInputState = UTFKctPlayerInputState.new()
var _tracked: bool = false

## Every pointer's cursor, claim and hold, &"left" and &"right" included.
var _holds: PointerHoldsScript = null
## The hand the swipe and movement detectors read.
var _primary: StringName = HAND_RIGHT
var _primary_idle: float = 0.0
var _cursor_body_id := -1
var _joints: JointSmootherScript = JointSmootherScript.new()

var _swipe: UTFKctSwipeDetector
var _movement: UTFKctMovementDetector
var _lean: UTFKctLeanDetector
var _bridge_supervisor: BridgeSupervisorScript = null

## Multiplayer is opt-in. The roster always exists so callers can hold a
## reference, but it is only fed while [member _multiplayer] is on. The single
## _state pipeline above never reads it.
var _roster: UTFKctPlayerRoster = UTFKctPlayerRoster.new(1)
var _multiplayer: bool = false
## Upper bound asked for; the roster is further capped by the device.
var _max_players: int = MultiplayerSettings.default_max_players()
var _cursor_mode: StringName = MultiplayerSettings.default_cursor_mode()
## What get_pointer_ids() returns, rebuilt by _sync_pointers().
var _pointer_ids: Array[StringName] = [HAND_LEFT, HAND_RIGHT]
## Joins are only accepted while the lobby is open, unless --accept-joins.
var _accept_joins_default: bool = false
var _lobby_open: bool = false
## Multiplayer as it was before the first lobby of a session, restored by Back.
## Null when no lobby session is running.
var _lobby_restore: Variant = null

## Test hooks. Null / -1 mean "use the adapter" / "use the real clock".
var _test_bodies: Variant = null
var _test_clock_ms: int = -1
## Test hook: test bodies stand in for a connected Kinect, so the control
## hand-off runs without a bridge.
var _test_kinect: bool = false

## Control hand-off between Kinect and mouse. See CONTROL_KINECT.
var _handoff: ControlHandoffScript = ControlHandoffScript.new()
## The always-registered fallback, kept so a mouse override can read it while
## the Kinect adapter stays active for the roster.
var _mouse_adapter: UTFKctInputAdapter = null
## Bodies the active source (or the test hooks) report this frame. Read once
## per frame by the control check and the roster.
var _frame_bodies: Array = []


func _ready() -> void:
	process_priority = -100
	_handoff.state_changed.connect(_on_control_changed)
	_build_detectors()
	_connect_roster()
	_load_multiplayer_settings()
	_apply_multiplayer_cmdline(OS.get_cmdline_args() + OS.get_cmdline_user_args())
	# The roster's class default accepts joins so its unit tests stay simple.
	# The game only seats players while the lobby is open.
	_roster.set_accepting_joins(_accept_joins_default)
	_register_adapters()
	_select_adapter()
	# After the adapters, so the UDP receiver is bound before the supervisor
	# listens for an already running bridge.
	_bridge_supervisor = BridgeSupervisorScript.new()
	# Before add_child: the supervisor's first launch must already carry --multi.
	_bridge_supervisor.multi = _multiplayer
	add_child(_bridge_supervisor)


func _exit_tree() -> void:
	# Never leave the player without an OS cursor.
	_handoff.set_os_cursor_hidden(false)
	if is_instance_valid(_bridge_supervisor):
		_bridge_supervisor.shutdown_now()
	for adapter in _adapters:
		adapter.shutdown()
	_adapters.clear()
	_active = null


func _process(delta: float) -> void:
	for adapter in _adapters:
		adapter.poll(delta)

	_select_adapter()

	if _active == null and _test_bodies == null:
		return

	_step(delta)


## In KINECT every mouse event is read for the hand-off, then swallowed so no
## Control, _unhandled_input or later handler sees it. Scene nodes that read
## mouse events in their own _input run before this autoload (Godot sends
## _input in reverse tree order), so they must ask is_mouse_ignored() first.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse and _handle_mouse_event(event as InputEventMouse):
		get_viewport().set_input_as_handled()


## Reads one mouse event for the control hand-off. Returns true when the event
## arrived while the mouse was ignored and must be swallowed.
func _handle_mouse_event(event: InputEventMouse) -> bool:
	if not _kinect_available():
		return false
	var ignored := is_mouse_ignored()
	if event is InputEventMouseMotion:
		_handoff.note_mouse_motion((event as InputEventMouseMotion).relative.length(),
			_now_ms(), _viewport_diagonal())
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_handoff.note_mouse_press(_now_ms())
	return ignored


## One frame of input work after the adapters were polled. Without a seated
## player this is the single-player order unchanged, with the roster fed last.
## With one, the roster goes first so the lead seat feeds the single pipeline
## in the same frame.
func _step(delta: float) -> void:
	_frame_bodies = _all_states() if (_multiplayer or _kinect_available()) else []
	_handoff.update(_kinect_available(), _kinect_hands_on_screen(), _now_ms())
	var together := is_together_active()
	if together:
		_update_roster()
		_update_slot_pointers(delta)
		_state = _lead_state()
	else:
		_state = _single_state()
	_update_tracking()
	_filter_joints(delta)
	_update_hands(delta)
	_update_primary(delta)
	_feed_gestures(delta)
	if not together:
		_update_roster()
		_update_slot_pointers(delta)
	_feed_slot_dwell(delta)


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


## True when this hand or pointer is TRACKED this frame. The mouse drives only
## right hands.
func is_hand_tracked(hand: StringName) -> bool:
	var h := _holds.get_pointer(hand)
	if h == null:
		return false
	if _is_mouse() and h.side != HAND_RIGHT:
		return false
	var state := _source_state(h)
	if state == null:
		return false
	var joint := state.get_joint(h.joint)
	return joint != null and joint.tracking == UTFKctGenericJoint.Tracking.TRACKED


## True while the hand hangs at the player's side (see REST_ENTER_Y).
func is_hand_resting(hand: StringName) -> bool:
	var h := _holds.get_pointer(hand)
	return h != null and h.resting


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
	var h := _holds.get_pointer(hand)
	if h == null:
		return false
	if h.slot < 0 and not _tracked:
		return false
	if _is_mouse() and h.side != HAND_RIGHT:
		return false
	if is_hand_tracked(hand):
		return true
	return h.seen and h.since_tracked < HAND_GRACE_SECONDS


## This hand's cursor: 0..1 on both axes, calibrated to this player, smoothed.
## x grows to the player's right, y up. Frozen while not TRACKED.
func get_hand_cursor(hand: StringName) -> Vector2:
	var h := _holds.get_pointer(hand)
	return h.smoothed if h != null else Vector2(0.5, 0.5)


func get_player_state() -> UTFKctPlayerInputState:
	return _state


## Most recent depth mask for the tracked body, or an empty dictionary when no
## current mask is available. Pixels use row-major bits, least significant bit
## first within each byte. Only sensor bridges cut masks; the mouse never has
## one.
func get_player_silhouette() -> Dictionary:
	if _mouse_override() or not _tracked or _active == null:
		return {}
	var mask := _active.get_player_silhouette()
	# In together mode the single state follows the lead seat, which need not
	# be the body the bridge cut the mask for.
	if not mask.is_empty() and int(mask.get("body_id", _state.body_id)) != _state.body_id:
		return {}
	return mask


## The source driving the single pipeline and the cursors: &"mouse_keyboard"
## while the mouse has control, even with a Kinect connected.
func get_active_source() -> StringName:
	if _mouse_override():
		return _mouse_adapter.get_source_id()
	return _active.get_source_id() if _active != null else &""


## The source the multiplayer roster reads: the arbitration winner. Differs
## from get_active_source() only while the mouse has control over a Kinect.
func get_roster_source() -> StringName:
	return _active.get_source_id() if _active != null else &""


## CONTROL_KINECT or CONTROL_MOUSE.
func get_control_state() -> StringName:
	return _handoff.state


## True while the game ignores the mouse: it drives no cursor and its events
## are swallowed. Scene code that reads mouse events in _input asks this.
func is_mouse_ignored() -> bool:
	return _handoff.state == CONTROL_KINECT


func get_device_info() -> Dictionary:
	return _active.get_device_info() if _active != null else {}


## The node that launches and restarts the Kinect bridge process, or null.
## The debug overlay and the lobby read it; gameplay never needs it.
func get_bridge_supervisor() -> BridgeSupervisorScript:
	return _bridge_supervisor


# --- Targets and holds -------------------------------------------------------


## A target claims one hand while that hand is over it, and releases it with an
## empty id. Dwell runs per hand for whatever it holds. A target belongs to one
## hand at a time, so two hands on one tile cannot both complete it: the claim
## is refused (returns false) while the other hand holds that target.
func set_hand_owner(hand: StringName, target_id: StringName) -> bool:
	return _holds.claim(hand, target_id)


func get_hand_owner(hand: StringName) -> StringName:
	return _holds.get_claim(hand)


## The hand or pointer holding a target, or an empty id. Searches every
## pointer, seats included.
func get_target_hand(target_id: StringName) -> StringName:
	return _holds.find_holder(target_id)


func get_hand_dwell_progress(hand: StringName) -> float:
	return _holds.get_progress(hand)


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
	for adapter in UTFKctInputAdapter.create_all():
		if adapter.initialize():
			_adapters.append(adapter)
			if adapter.is_fallback():
				_mouse_adapter = adapter
			adapter.device_announced.connect(_on_device_announced)
			adapter.device_lost.connect(_on_device_lost)
	_adapters.sort_custom(func(a: UTFKctInputAdapter, b: UTFKctInputAdapter) -> bool:
		return a.get_priority() > b.get_priority())


## The available adapter with the highest priority wins. A source appearing
## mid-session takes over; a source disappearing hands control straight back.
func _select_adapter() -> void:
	var best: UTFKctInputAdapter = null
	for adapter in _adapters:
		if not adapter.is_available():
			continue
		if best == null or adapter.get_priority() > best.get_priority():
			best = adapter
	if best == _active:
		return
	_active = best
	# A Kinect that just connected starts with the mouse in control but
	# untracked, until hands show up or someone touches the mouse.
	_handoff.restart(_kinect_available())
	_reset_gestures()
	_reset_hands()
	_joints.reset()
	# Body ids from one source mean nothing to another, so seats start over.
	if _multiplayer:
		_roster.reset(_now_ms())
		_sync_pointers()
	if _active != null:
		UTFKctAccessibilityManager.apply_device_defaults(_active.get_device_info())
		adapter_changed.emit(get_active_source())


func _on_device_announced(info: Dictionary) -> void:
	UTFKctAccessibilityManager.apply_device_defaults(info)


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
		_joints.reset(_state.body_id)
		player_detected.emit()
	else:
		_reset_hands()
		_joints.reset()
		_reset_gestures()
		player_lost.emit()


## Filter the rendered sensor state once, before calibration and gestures read
## it. Inferred samples retain their confidence but cannot move a trusted joint.
func _filter_joints(delta: float) -> void:
	if not _tracked or _is_mouse():
		return
	_joints.apply(_state, delta, UTFKctAccessibilityManager.get_smoothing())


## Each hand is normalized on its own through the calibrated range, and only a
## TRACKED sample moves its cursor. An INFERRED or missing hand freezes its own
## cursor and leaves the other hand alone.
func _update_hands(delta: float) -> void:
	# Keeps UTFKctAccessibilityManager's calibration view of both hands current.
	UTFKctAccessibilityManager.observe_hands(_state)
	if not _tracked:
		return
	if _state.body_id != _cursor_body_id:
		# A different person: the previous player's partial holds and claims
		# must not carry over, or the newcomer could finish someone else's hold.
		_cancel_holds(true)
		_reset_hands()
		_cursor_body_id = _state.body_id
	var mouse := _is_mouse()
	# Sensor joints were already filtered in _filter_joints.
	var strength := UTFKctAccessibilityManager.get_smoothing() if mouse else 0.0
	for id: StringName in get_hand_ids():
		var h := _holds.get_pointer(id)
		var point := UTFKctAccessibilityManager.normalize_joint(_state, h.joint)
		if not is_hand_tracked(id) or point.x < 0.0:
			h.since_tracked += delta
			continue
		h.take_sample(h.filter.update(point, delta, strength, UTFKctGenericJoint.Tracking.TRACKED), not mouse)


## The primary hand moves to the other hand only after it has been unable to
## point for PRIMARY_HANDOFF_SECONDS while the other hand can. Only the swipe
## and movement detectors follow it.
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


func _other_hand(hand: StringName) -> StringName:
	return HAND_LEFT if hand == HAND_RIGHT else HAND_RIGHT


func _reset_hands() -> void:
	_cursor_body_id = -1
	for id: StringName in get_hand_ids():
		_holds.get_pointer(id).reset()
	_primary_idle = 0.0
	_set_primary(HAND_RIGHT)


func _feed_gestures(delta: float) -> void:
	if not _tracked:
		return
	var cursor := get_hand_cursor(_primary)
	_swipe.feed(cursor, delta)
	_movement.feed(cursor, delta)
	_lean.feed(_state, delta)
	if not _pointer_ids.has(HAND_LEFT):
		return
	for id: StringName in get_hand_ids():
		_holds.feed(id, is_hand_pointing(id), delta)


## The pointer records exist from construction, so the per-hand API answers
## with defaults even when another autoload calls it before this one's _ready.
func _init() -> void:
	_holds = PointerHoldsScript.new()
	_holds.name = "PointerHolds"
	_holds.hand_dwell_started.connect(hand_dwell_started.emit)
	_holds.hand_dwell_progress_changed.connect(hand_dwell_progress_changed.emit)
	_holds.hand_dwell_completed.connect(hand_dwell_completed.emit)
	_holds.hand_dwell_cancelled.connect(hand_dwell_cancelled.emit)
	add_child(_holds)
	for id: StringName in get_hand_ids():
		_holds.add_pointer(id, id)


func _build_detectors() -> void:
	_swipe = UTFKctSwipeDetector.new()
	_swipe.name = "SwipeDetector"
	_swipe.swiped.connect(_on_swiped)
	add_child(_swipe)

	_movement = UTFKctMovementDetector.new()
	_movement.name = "MovementDetector"
	add_child(_movement)

	_lean = UTFKctLeanDetector.new()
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


## Cancels both single-player hands' holds, telling their targets, and
## optionally drops their claims so targets have to be claimed afresh.
func _cancel_holds(release: bool) -> void:
	_holds.cancel_holds(get_hand_ids(), release)


func _on_swiped(direction: int) -> void:
	if direction < 0:
		swipe_left.emit()
	else:
		swipe_right.emit()


func _on_lean_changed(direction: int) -> void:
	lean_changed.emit(direction)


# --- Multiplayer roster ------------------------------------------------------


## The roster of player slots. Idle (no players, never updated) unless
## multiplayer is enabled.
func get_roster() -> UTFKctPlayerRoster:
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
	if not _lobby_open:
		_lobby_restore = null
	if enabled == _multiplayer:
		return
	_multiplayer = enabled
	if not enabled:
		_roster.reset(_now_ms())
	if is_instance_valid(_bridge_supervisor):
		_bridge_supervisor.set_multi(enabled)
	_sync_pointers()
	multiplayer_changed.emit(enabled)


func get_join_mode() -> StringName:
	return _roster.join_mode


## One of [constant UTFKctPlayerRoster.JOIN_MODES]. Returns false for anything else.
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
	set_join_mode(UTFKctPlayerRoster.next_join_mode(_roster.join_mode), persist)
	return _roster.join_mode


## Most players wanted at once, 1..6. The live roster is also capped by how
## many bodies the active device tracks.
func set_max_players(count: int) -> void:
	_max_players = clampi(count, 1, UTFKctPlayerRoster.HARD_MAX_PLAYERS)
	if _multiplayer:
		_sync_roster_size()


func get_max_players() -> int:
	return _max_players


## Bodies the active source can track at once. Test bodies count as a full
## sensor.
func get_device_max_bodies() -> int:
	if _test_bodies != null:
		return UTFKctPlayerRoster.HARD_MAX_PLAYERS
	return _active.get_max_bodies() if _active != null else 1


## Feeds the roster from fresh states that the single pipeline never touches.
## Always the arbitration winner's bodies, also during a mouse override.
func _update_roster() -> void:
	if not _multiplayer or (_active == null and _test_bodies == null):
		return
	_sync_roster_size()
	_roster.update(_frame_bodies, _now_ms())


func _sync_roster_size() -> void:
	_roster.set_max_players(mini(_max_players, get_device_max_bodies()), _now_ms())


func _connect_roster() -> void:
	_roster.set_join_mode(MultiplayerSettings.default_join_mode())
	_roster.player_joined.connect(func(slot: UTFKctPlayerSlot) -> void: roster_player_joined.emit(slot))
	_roster.player_left.connect(func(slot: UTFKctPlayerSlot) -> void: roster_player_left.emit(slot))
	_roster.slot_changed.connect(func(slot: UTFKctPlayerSlot, old_id: int) -> void: roster_slot_changed.emit(slot, old_id))
	_roster.player_lost.connect(func(slot: UTFKctPlayerSlot) -> void: roster_player_lost.emit(slot))
	_roster.player_restored.connect(func(slot: UTFKctPlayerSlot) -> void: roster_player_restored.emit(slot))


func _multiplayer_config_path() -> String:
	if is_instance_valid(_bridge_supervisor):
		return _bridge_supervisor.config_path
	return UTFKctSettings.bridge_config_path()


func _load_multiplayer_settings() -> void:
	var saved := MultiplayerSettings.load_saved(_multiplayer_config_path())
	if saved.is_empty():
		return
	_multiplayer = bool(saved["enabled"])
	_roster.set_join_mode(saved["join_mode"])
	if saved.has("cursor_mode"):
		_cursor_mode = saved["cursor_mode"]


## Writes one key and leaves the others as saved. The live values may carry
## command-line overrides that are meant for this run only, so saving the
## whole section would make them stick.
func _save_multiplayer_setting(key: String, value: Variant) -> void:
	MultiplayerSettings.save_value(_multiplayer_config_path(), key, value)


## The multiplayer command-line flags (see multiplayer_settings.gd) override
## the saved settings for this run only.
func _apply_multiplayer_cmdline(args: PackedStringArray) -> void:
	var flags := MultiplayerSettings.parse_cmdline(args)
	if flags.has("multiplayer"):
		_multiplayer = bool(flags["multiplayer"])
	if flags.has("accept_joins"):
		_accept_joins_default = true
	if flags.has("cursor_mode"):
		_cursor_mode = flags["cursor_mode"]
	if flags.has("join_mode"):
		_roster.set_join_mode(flags["join_mode"])
	if flags.has("max_players"):
		_max_players = int(flags["max_players"])


# --- Pointers and seats ------------------------------------------------------


## The ids menus loop over. Exactly [&"left", &"right"] unless multiplayer is on
## and at least one seat is taken; then the seated players' pointers in slot
## order. Spectators never get one.
func get_pointer_ids() -> Array[StringName]:
	return _pointer_ids.duplicate()


func get_cursor_mode() -> StringName:
	return _cursor_mode


## One of [constant CURSOR_MODES]; false for anything else. Every seat pointer
## is rebuilt, so a hold in progress is cancelled out loud. With
## [param persist] the mode is saved in [multiplayer] cursor_mode; otherwise it
## lasts this run.
func set_cursor_mode(mode: StringName, persist: bool = false) -> bool:
	if not CURSOR_MODES.has(mode):
		return false
	if persist:
		_save_multiplayer_setting("cursor_mode", String(mode))
	if mode == _cursor_mode:
		return true
	_cursor_mode = mode
	_clear_slot_pointers()
	_sync_pointers(true)
	cursor_mode_changed.emit(mode)
	return true


## Multiplayer is on, at least one seat is taken, and the seats drive the
## pointers. False during a mouse override: the mouse then drives [left,
## right] while the seats wait in the roster.
func is_together_active() -> bool:
	return _multiplayer and _roster.occupied_count() >= 1 and not _mouse_override()


## The lowest occupied seat, which feeds the single-player pipeline. -1 when
## no seat is taken or multiplayer is off.
func get_lead_slot() -> int:
	if not _multiplayer:
		return -1
	for slot: UTFKctPlayerSlot in _roster.get_slots():
		if slot.is_occupied():
			return slot.index
	return -1


## Slot index behind a seat pointer, -1 for &"left" / &"right".
func get_pointer_slot(pointer: StringName) -> int:
	for i in SLOT_POINTERS.size():
		if pointer == SLOT_POINTERS[i] or pointer == SLOT_LEFT_POINTERS[i] \
				or pointer == SLOT_RIGHT_POINTERS[i]:
			return i
	return -1


## &"left" or &"right": the hand a pointer reads. In follow mode this is the
## hand the seat's cursor follows right now.
func get_pointer_hand(pointer: StringName) -> StringName:
	var h := _holds.get_pointer(pointer)
	if h != null:
		return h.side
	return HAND_LEFT if SLOT_LEFT_POINTERS.has(pointer) else HAND_RIGHT


## The seat's colour. White for the single-player hands.
func get_pointer_color(pointer: StringName) -> Color:
	var slot := get_pointer_slot(pointer)
	return UTFKctPlayerSlot.COLORS[slot % UTFKctPlayerSlot.COLORS.size()] if slot >= 0 else Color.WHITE


## "P1".."P6", or "" for the single-player hands.
func get_pointer_label(pointer: StringName) -> String:
	var slot := get_pointer_slot(pointer)
	return "P%d" % (slot + 1) if slot >= 0 else ""


## The join gate. Seats held already keep, re-find and drop their players
## either way; only new joins wait for the gate.
func set_accepting_joins(accepting: bool) -> void:
	if accepting == _roster.accepting_joins:
		return
	_roster.set_accepting_joins(accepting)
	accepting_joins_changed.emit(accepting)


func is_accepting_joins() -> bool:
	return _roster.accepting_joins


## The lobby opened: multiplayer goes on for this run only (never saved) and
## the join gate opens. Seats already taken stay.
func open_lobby_session() -> void:
	if _lobby_restore == null:
		_lobby_restore = _multiplayer
	_lobby_open = true
	set_multiplayer_enabled(true)
	set_accepting_joins(true)


## The lobby closed. [param start] keeps the seats and leaves multiplayer on
## (unsaved). Otherwise every seat is freed and multiplayer goes back to what
## it was before the first lobby. The gate closes either way.
func close_lobby_session(start: bool) -> void:
	if not _lobby_open:
		return
	_lobby_open = false
	set_accepting_joins(_accept_joins_default)
	if start:
		return
	var restore := bool(_lobby_restore) if _lobby_restore != null else _multiplayer
	_lobby_restore = null
	_roster.reset(_now_ms())
	set_multiplayer_enabled(restore)
	_sync_pointers()


func is_lobby_open() -> bool:
	return _lobby_open


## Test hook: an Array of UTFKctPlayerInputState replaces the adapter's bodies, at
## most UTFKctPlayerRoster.HARD_MAX_PLAYERS of them. The first tracked one stands in
## for the adapter's single body. Null hands input back to the adapter.
func set_test_bodies(bodies: Variant) -> void:
	if bodies == null:
		_test_bodies = null
		return
	var list: Array[UTFKctPlayerInputState] = []
	for item: Variant in bodies:
		if item is UTFKctPlayerInputState and list.size() < UTFKctPlayerRoster.HARD_MAX_PLAYERS:
			list.append(item)
	_test_bodies = list


## Test hook: the roster's clock in ms. -1 goes back to the real clock.
func set_test_clock(now_ms: int) -> void:
	_test_clock_ms = now_ms


## Test hook: one input frame now, without polling the adapters. Runs the
## control check, the roster, the seat pointers, the lead feed and every hold.
func step_roster_for_test(delta: float = 1.0 / 60.0) -> void:
	_step(delta)


## Test hook: test bodies count as a connected Kinect for the control hand-off.
## Off puts control back to MOUSE.
func set_test_kinect_available(on: bool) -> void:
	_test_kinect = on
	_handoff.restart(on, true)


## Test hook: run one mouse event through the hand-off exactly as _input
## would. Returns true when the event would have been swallowed.
func push_mouse_event_for_test(event: InputEventMouse) -> bool:
	return _handle_mouse_event(event)


## The OS cursor mode the hand-off asked for. Headless display servers ignore
## Input.mouse_mode, so tests read this instead.
func is_os_cursor_hidden() -> bool:
	return _handoff.os_cursor_hidden


func _now_ms() -> int:
	return _test_clock_ms if _test_clock_ms >= 0 else Time.get_ticks_msec()


## The mouse drives one right hand. Test bodies are a sensor, unless a mouse
## override has the pipeline.
func _is_mouse() -> bool:
	if _mouse_override():
		return true
	return _test_bodies == null and _active != null and _active.is_fallback()


# --- Kinect / mouse control hand-off -----------------------------------------


## A Kinect is the arbitration winner (or the test hook says so).
func _kinect_available() -> bool:
	if _test_kinect:
		return true
	return _active != null and _active != _mouse_adapter


## The mouse drives the single pipeline while a Kinect stays active for the
## roster.
func _mouse_override() -> bool:
	return _handoff.state == CONTROL_MOUSE and _mouse_adapter != null and _kinect_available()


## A tracked Kinect body has at least one TRACKED hand. Any hand counts,
## resting ones too: a player who lowers both arms is still there and must not
## lose control to the mouse.
func _kinect_hands_on_screen() -> bool:
	for body: Variant in _frame_bodies:
		var state := body as UTFKctPlayerInputState
		if state == null or not state.player_tracked:
			continue
		for joint_id: int in [UTFKctGenericJoint.Id.HAND_LEFT, UTFKctGenericJoint.Id.HAND_RIGHT]:
			var joint := state.get_joint(joint_id)
			if joint != null and joint.tracking == UTFKctGenericJoint.Tracking.TRACKED:
				return true
	return false


func _viewport_diagonal() -> float:
	var viewport := get_viewport()
	var size := viewport.get_visible_rect().size if viewport != null else Vector2(1920.0, 1080.0)
	return maxf(size.length(), 1.0)


## Who drives the single pipeline changed. Seats are left alone: the roster
## keeps reading the active (Kinect) adapter either way, so only its own
## lost-player timing or a real source change can free a seat. With a Kinect
## connected every change flips the mouse override, so a different body feeds
## the pipeline: drop holds, claims and filters as an adapter change would.
func _on_control_changed(state: StringName) -> void:
	if _mouse_adapter != null and _kinect_available():
		_cancel_holds(true)
		_reset_gestures()
		_reset_hands()
		_joints.reset()
		_sync_pointers()
		adapter_changed.emit(get_active_source())
	control_state_changed.emit(state)


## The body a pointer reads this frame, or null when it has none.
func _source_state(h: PointerHoldsScript.Pointer) -> UTFKctPlayerInputState:
	if h.slot < 0:
		return _state if _tracked else null
	var slot := _roster.get_slot(h.slot)
	if slot == null or not slot.is_active() or slot.state == null or not slot.state.player_tracked:
		return null
	return slot.state


func _all_states() -> Array:
	if _test_bodies != null:
		return (_test_bodies as Array).duplicate()
	return _active.get_all_player_states() if _active != null else []


## The single pipeline's body with no seat taken: the adapter's own, exactly as
## before seats existed.
func _single_state() -> UTFKctPlayerInputState:
	if _mouse_override():
		if _handoff.dormant:
			# Nobody has touched the mouse: nobody is there.
			var idle := UTFKctPlayerInputState.new()
			idle.source_id = _mouse_adapter.get_source_id()
			return idle
		return _mouse_adapter.get_player_state()
	if _test_bodies != null:
		for body: UTFKctPlayerInputState in _test_bodies:
			if body.player_tracked:
				return body.duplicate_state()
		return UTFKctPlayerInputState.new()
	if _active == null:
		return UTFKctPlayerInputState.new()
	return _active.get_player_state()


## The single pipeline's body in together mode: the lead seat's, untracked
## while the lead is lost.
func _lead_state() -> UTFKctPlayerInputState:
	var single := _single_state()
	var lead := _roster.get_slot(get_lead_slot())
	if lead == null:
		return single
	if not lead.is_active() or lead.state == null or not lead.state.player_tracked:
		var empty := UTFKctPlayerInputState.new()
		empty.source_id = single.source_id
		return empty
	# When the adapter's body is the lead's, use it as is, so that player gets
	# exactly the single-player input. Otherwise copy the seat's state:
	# _filter_joints moves joints in place and the seat must keep raw ones.
	if single.player_tracked and single.body_id == lead.body_id:
		return single
	return lead.state.duplicate_state()


## Rebuilds the pointer list from the roster and the cursor mode. A pointer
## whose seat was freed, or taken by someone new, is dropped with its hold.
func _sync_pointers(force: bool = false) -> void:
	var wanted: Array[StringName] = []
	if is_together_active():
		for slot: UTFKctPlayerSlot in _roster.get_slots():
			if not slot.is_occupied() or slot.index >= SLOT_POINTERS.size():
				continue
			if _cursor_mode == CURSOR_MODE_FOLLOW:
				wanted.append(SLOT_POINTERS[slot.index])
			else:
				if not _is_mouse():
					wanted.append(SLOT_LEFT_POINTERS[slot.index])
				wanted.append(SLOT_RIGHT_POINTERS[slot.index])
	else:
		wanted.append(HAND_LEFT)
		wanted.append(HAND_RIGHT)
	for id: StringName in _holds.get_ids():
		var h := _holds.get_pointer(id)
		if h.slot < 0:
			continue
		var slot := _roster.get_slot(h.slot)
		if not wanted.has(id) or slot == null or slot.joined_ms != h.joined_ms:
			_holds.remove_pointer(id)
	for id: StringName in wanted:
		if not _holds.has_pointer(id):
			_add_pointer(id)
	if force or wanted != _pointer_ids:
		# Left/right go hidden when seat pointers take over; drop their claims
		# so an invisible hold can't finish a tile.
		if _pointer_ids.has(HAND_LEFT) and not wanted.has(HAND_LEFT):
			_cancel_holds(true)
		_pointer_ids = wanted
		pointers_changed.emit(wanted.duplicate())


func _add_pointer(id: StringName) -> void:
	var side := HAND_LEFT if SLOT_LEFT_POINTERS.has(id) else HAND_RIGHT
	var index := get_pointer_slot(id)
	var slot := _roster.get_slot(index)
	_holds.add_pointer(id, side, index, slot.joined_ms if slot != null else -1)


func _clear_slot_pointers() -> void:
	for id: StringName in _holds.get_ids():
		if _holds.get_pointer(id).slot >= 0:
			_holds.remove_pointer(id)


## Each seat's hands, normalized through the seat's own profile and filtered
## by the seat's own per-joint filters, straight from the seat's raw state.
## Each hand is filtered once per frame however many pointers read it.
func _update_slot_pointers(delta: float) -> void:
	_sync_pointers()
	if not is_together_active():
		return
	var profile := UTFKctAccessibilityManager.get_profile()
	var strength := UTFKctAccessibilityManager.get_smoothing()
	var mouse := _is_mouse()
	var points: Dictionary = {}
	for slot: UTFKctPlayerSlot in _roster.get_slots():
		var state := slot.state
		if not slot.is_active() or state == null or not state.player_tracked:
			continue
		var found: Dictionary = {}
		for joint: int in [UTFKctGenericJoint.Id.HAND_LEFT, UTFKctGenericJoint.Id.HAND_RIGHT]:
			if mouse and joint == UTFKctGenericJoint.Id.HAND_LEFT:
				continue
			var data := state.get_joint(joint)
			if data == null or data.tracking != UTFKctGenericJoint.Tracking.TRACKED:
				continue
			var raw := slot.normalize_joint(joint, profile)
			if raw.x < 0.0:
				continue
			found[joint] = slot.filter_point(joint, raw, delta, strength)
		points[slot.index] = found
	for id: StringName in _pointer_ids.duplicate():
		var h := _holds.get_pointer(id)
		if h == null or h.slot < 0:
			continue
		var found: Dictionary = points.get(h.slot, {})
		if _cursor_mode == CURSOR_MODE_FOLLOW and not mouse:
			_update_follow(h, found, delta)
		if not found.has(h.joint):
			h.since_tracked += delta
			continue
		h.take_sample(found[h.joint], not mouse)


## Follow mode: the seat's cursor moves to the other hand only after the
## followed hand has been unable to point for SLOT_FOLLOW_HANDOFF_SECONDS while
## the other can. A fresh pointer starts on a hand that can point, right first.
func _update_follow(h: PointerHoldsScript.Pointer, found: Dictionary, delta: float) -> void:
	var other := _other_hand(h.side)
	var other_joint := PointerHoldsScript.Pointer.joint_for(other)
	var other_can := found.has(other_joint) and (found[other_joint] as Vector2).y >= REST_EXIT_Y
	if not h.seen:
		var own_can := found.has(h.joint) and (found[h.joint] as Vector2).y >= REST_EXIT_Y
		if not own_can and other_can:
			_switch_follow(h, other)
		return
	if found.has(h.joint) and not h.resting:
		h.idle = 0.0
		return
	h.idle += delta
	if h.idle >= SLOT_FOLLOW_HANDOFF_SECONDS and other_can:
		_switch_follow(h, other)


## The cursor jumps to the other hand: the hold is cancelled and the claim
## released, because the target was chosen by the other hand. The new hand's
## filter is the seat's own and already warm, so nothing eases across.
func _switch_follow(h: PointerHoldsScript.Pointer, side: StringName) -> void:
	h.switch_side(side)
	_holds.end_hold(h, &"")


func _feed_slot_dwell(delta: float) -> void:
	# A completion can close the lobby or change the cursor mode, which rebuilds
	# _pointer_ids and drops seat pointers, so walk a copy and skip the dropped.
	for id: StringName in _pointer_ids.duplicate():
		var h := _holds.get_pointer(id)
		if h == null or h.slot < 0:
			continue
		_holds.feed(id, is_hand_pointing(id), delta)
