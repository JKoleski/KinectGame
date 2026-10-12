## Turns a per-frame list of tracked bodies into stable player slots.
##
## Feed [method update] every body the sensor reports this frame plus a clock
## value. The roster never reads the bridge, the scene tree or wall time, so the
## same input always gives the same slots. See docs/MULTIPLAYER.md.
##
## Assignment order each frame:
## 1. A slot whose body id is present keeps it. Crossing bodies keep their
##    slots because both SDKs keep the id through a cross.
## 2. A slot whose id vanished may re-acquire the nearest unclaimed body within
##    [member reacquire_radius_m] of where it was last seen. Kinect hands out a
##    new id after a full loss, and this is how the player keeps their seat.
## 3. A slot missing for longer than [member leave_grace_ms] is freed.
## 4. Any body still unclaimed is a join candidate, while
##    [member accepting_joins] is on. With
##    [member require_join_gesture] it must complete the join route picked by
##    [member join_mode]; otherwise it joins at once. It takes the lowest free
##    slot, or waits when the roster is full.
##
## Join routes ([member join_mode]):
## - [code]raise_hand[/code]: hold a sensor-tracked hand above the head for
##   [member join_hold_ms].
## - [code]stand_still[/code]: stay inside the play area, with the body root
##   inside [member still_radius_m] of where it settled, for
##   [member still_hold_ms], while holding a sensor-tracked hand out in front
##   of the torso and above the hip. No overhead reach, so it suits seated and
##   wheelchair players. The hand rule keeps a resting spectator out. It only
##   runs while a seat is free, so a spectator never queues for one.
## - [code]either[/code]: whichever of the two completes first.
##
## [code]raise_hand[/code] is the default. The others are an explicit choice.
##
## Signals fire after the whole frame is resolved, so a listener always sees
## a consistent roster.
class_name PlayerRoster
extends RefCounted

## A new player took [param slot].
signal player_joined(slot: PlayerSlot)
## [param slot] was freed. Its fields still describe the player that left
## except for body_id and state, which are cleared.
signal player_left(slot: PlayerSlot)
## [param slot] kept its player but now follows a different body id.
signal slot_changed(slot: PlayerSlot, old_body_id: int)
## [param slot]'s body went missing. The seat is held for the grace period.
signal player_lost(slot: PlayerSlot)
## [param slot]'s player came back inside the grace period.
signal player_restored(slot: PlayerSlot)

## Kinect v2 tracks six bodies. Kinect v1 fully tracks two.
const HARD_MAX_PLAYERS: int = 6

const JOIN_RAISE_HAND: StringName = &"raise_hand"
const JOIN_STAND_STILL: StringName = &"stand_still"
const JOIN_EITHER: StringName = &"either"
const JOIN_MODES: Array[StringName] = [JOIN_RAISE_HAND, JOIN_STAND_STILL, JOIN_EITHER]

## How long a vanished player keeps their seat. Matches the bridge BodyLock's
## release time so single and multiplayer feel the same.
var leave_grace_ms: int = 1500
## Largest floor distance, in metres, between where a slot was last seen and a
## new body for the new body to count as the same player.
var reacquire_radius_m: float = 0.45
var require_join_gesture: bool = true
var join_hold_ms: int = 600
## How far above the head a hand must be to count as raised.
var join_raise_margin_m: float = 0.05
## Which join route counts. One of [constant JOIN_MODES]. Set it through
## [method set_join_mode] so unknown names are refused.
var join_mode: StringName = JOIN_RAISE_HAND
## stand_still: how long the body must stay put.
var still_hold_ms: int = 2000
## stand_still: how far, in metres, the body root may drift from where it
## settled before the timer restarts. Covers sensor jitter and breathing, not
## a step.
var still_radius_m: float = 0.12
## stand_still: the play area, in sensor metres. Only a body standing or sitting
## inside it can join this way, so people walking past or waiting at the back
## of the room do not.
var play_area_near_m: float = 1.0
var play_area_far_m: float = 3.5
var play_area_half_width_m: float = 1.0
## stand_still: stillness alone is not enough, or someone resting on a sofa
## would join. A sensor-tracked hand must also be held out: at least this far
## above the hip ...
var still_hand_above_hip_m: float = 0.15
## ... and at least this far in front of the torso, toward the sensor.
var still_hand_forward_m: float = 0.15
## Used by [method normalize_joint] for slots without their own profile.
var shared_profile: AccessibilityProfile = null
## The join gate. While false, step 4 seats nobody new; steps 1 to 3 still
## keep, re-find and drop seats, so a lost player can come back. True by
## default so the roster works on its own; the game opens it only in the
## lobby. A roster with [member require_join_gesture] off seats at once and
## ignores the gate, because nothing it does could be an accidental gesture.
var accepting_joins: bool = true

var _slots: Array[PlayerSlot] = []
## body id -> ms the join gesture started
var _pending: Dictionary = {}
## body id -> [settled root Vector3, ms it settled there], for stand_still
var _still: Dictionary = {}
## body id -> 0..1 join progress for the last frame, for UI
var _progress: Dictionary = {}
var _events: Array = []


func _init(max_players: int = 2) -> void:
	_resize(clampi(max_players, 1, HARD_MAX_PLAYERS), -1)


func get_max_players() -> int:
	return _slots.size()


## Switches the join route. Returns false for an unknown mode. Every join in
## progress starts over, so a half-finished hold cannot finish under rules the
## player never saw.
func set_join_mode(mode: StringName) -> bool:
	if not JOIN_MODES.has(mode):
		return false
	if mode == join_mode:
		return true
	join_mode = mode
	_pending.clear()
	_still.clear()
	_progress.clear()
	return true


## Opens or closes the join gate. Closing drops every join in progress, so a
## half-held hand cannot finish the moment the gate opens again.
func set_accepting_joins(accepting: bool) -> void:
	accepting_joins = accepting
	if not accepting:
		_pending.clear()
		_still.clear()
		_progress.clear()


## The mode after [param mode] in [constant JOIN_MODES], wrapping.
static func next_join_mode(mode: StringName) -> StringName:
	var index := JOIN_MODES.find(mode)
	return JOIN_MODES[(index + 1) % JOIN_MODES.size()]


## Growing adds empty slots. Shrinking frees the highest slots first and emits
## [signal player_left] for any occupied one.
func set_max_players(count: int, now_ms: int = 0) -> void:
	count = clampi(count, 1, HARD_MAX_PLAYERS)
	if count == _slots.size():
		return
	_resize(count, now_ms)
	_flush_events()


func get_slot(index: int) -> PlayerSlot:
	if index < 0 or index >= _slots.size():
		return null
	return _slots[index]


func get_slots() -> Array[PlayerSlot]:
	return _slots.duplicate()


func get_active_slots() -> Array[PlayerSlot]:
	var out: Array[PlayerSlot] = []
	for slot in _slots:
		if slot.is_active():
			out.append(slot)
	return out


## Returns null when no slot follows [param body_id].
func get_slot_for_body(body_id: int) -> PlayerSlot:
	if body_id <= 0:
		return null
	for slot in _slots:
		if slot.is_occupied() and slot.body_id == body_id:
			return slot
	return null


func active_count() -> int:
	return get_active_slots().size()


func occupied_count() -> int:
	var n := 0
	for slot in _slots:
		if slot.is_occupied():
			n += 1
	return n


func is_full() -> bool:
	return occupied_count() >= _slots.size()


## body id -> 0..1 progress of an unfinished join gesture, as of the last
## update. A join prompt can draw a ring from this.
func get_join_progress() -> Dictionary:
	return _progress.duplicate()


## 0..1 point for one joint of one slot, through that slot's profile or the
## shared one. (-1, -1) when unavailable.
func normalize_joint(slot_index: int, joint_id: int) -> Vector2:
	var slot := get_slot(slot_index)
	if slot == null:
		return Vector2(-1.0, -1.0)
	return slot.normalize_joint(joint_id, shared_profile)


## Frees every slot. Emits [signal player_left] for each occupied one.
func reset(now_ms: int = 0) -> void:
	for slot in _slots:
		if slot.is_occupied():
			slot._clear(now_ms)
			_events.append([&"player_left", slot])
	_pending.clear()
	_still.clear()
	_progress.clear()
	_flush_events()


## Feed every body the sensor reported this frame. [param bodies] holds
## PlayerInputState values; untracked ones, ones without a positive body id
## or without a usable root joint are ignored. [param now_ms] is any
## monotonic clock in milliseconds.
func update(bodies: Array, now_ms: int) -> void:
	# Deduplicate and index by id. Later duplicates of an id are dropped.
	var by_id: Dictionary = {}
	var order: Array[int] = []
	for item: Variant in bodies:
		var body := item as PlayerInputState
		if body == null or not body.player_tracked or body.body_id <= 0:
			continue
		if by_id.has(body.body_id) or not _has_root(body):
			continue
		by_id[body.body_id] = body
		order.append(body.body_id)
	order.sort()

	var claimed: Dictionary = {}
	var matched: Dictionary = {}

	# 1. Exact id.
	for slot in _slots:
		if slot.is_occupied() and by_id.has(slot.body_id):
			var was_lost := slot.is_lost()
			var body := by_id[slot.body_id] as PlayerInputState
			slot._refresh(slot.body_id, body, _root_of(body), now_ms)
			claimed[slot.body_id] = true
			matched[slot.index] = true
			if was_lost:
				_events.append([&"player_restored", slot])

	# 2. Proximity re-acquire, nearest pairs first.
	var pairs: Array = []
	for slot in _slots:
		if not slot.is_occupied() or matched.has(slot.index):
			continue
		for id in order:
			if claimed.has(id):
				continue
			var root := _root_of(by_id[id])
			var d := _floor_distance(slot.root_position, root)
			if d <= reacquire_radius_m:
				pairs.append([d, slot.index, id])
	pairs.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	for pair: Array in pairs:
		var slot_index: int = pair[1]
		var id: int = pair[2]
		if matched.has(slot_index) or claimed.has(id):
			continue
		var slot := _slots[slot_index]
		var was_lost := slot.is_lost()
		var old_id := slot.body_id
		var body := by_id[id] as PlayerInputState
		slot._refresh(id, body, _root_of(body), now_ms)
		claimed[id] = true
		matched[slot_index] = true
		_events.append([&"slot_changed", slot, old_id])
		if was_lost:
			_events.append([&"player_restored", slot])

	# 3. Missing slots go lost, then leave after the grace period.
	for slot in _slots:
		if not slot.is_occupied() or matched.has(slot.index):
			continue
		if slot.is_active():
			slot._mark_lost(now_ms)
			_events.append([&"player_lost", slot])
		if now_ms - slot.lost_since_ms >= leave_grace_ms:
			slot._clear(now_ms)
			_events.append([&"player_left", slot])

	# 4. Joins.
	_progress.clear()
	if require_join_gesture and not accepting_joins:
		_pending.clear()
		_still.clear()
		_flush_events()
		return
	for timers: Dictionary in [_pending, _still]:
		for id: Variant in timers.keys():
			if not by_id.has(id) or claimed.has(id):
				timers.erase(id)
	for id in order:
		if claimed.has(id):
			continue
		var body := by_id[id] as PlayerInputState
		if require_join_gesture:
			var progress := _join_progress(id, body, now_ms)
			if progress < 0.0:
				continue
			if progress < 1.0:
				_progress[id] = progress
				continue
		var seat := _first_free_slot()
		if seat == null:
			# Full. A raised hand is deliberate, so keep it pending: that player
			# joins the moment a seat opens and sees a full ring meanwhile.
			# Stillness is not, so it must be earned again once a seat frees.
			_still.erase(id)
			if _pending.has(id):
				_progress[id] = 1.0
			else:
				_progress.erase(id)
			continue
		seat._bind_new(id, body, _root_of(body), now_ms)
		claimed[id] = true
		_pending.erase(id)
		_still.erase(id)
		_events.append([&"player_joined", seat])

	_flush_events()


## Advances the join timers of [param body] under [member join_mode]. Returns
## -1 when no join route is under way, else 0..1 where 1 means ready.
func _join_progress(id: int, body: PlayerInputState, now_ms: int) -> float:
	var best := -1.0
	if join_mode == JOIN_RAISE_HAND or join_mode == JOIN_EITHER:
		best = maxf(best, _raise_progress(id, body, now_ms))
	else:
		_pending.erase(id)
	if join_mode == JOIN_STAND_STILL or join_mode == JOIN_EITHER:
		best = maxf(best, _still_progress(id, body, now_ms))
	else:
		_still.erase(id)
	return best


func _raise_progress(id: int, body: PlayerInputState, now_ms: int) -> float:
	if not _is_join_gesture(body):
		_pending.erase(id)
		return -1.0
	if not _pending.has(id):
		_pending[id] = now_ms
	return _held_fraction(now_ms - int(_pending[id]), join_hold_ms)


func _still_progress(id: int, body: PlayerInputState, now_ms: int) -> float:
	var root := _root_of(body)
	# No seat to take, outside the play area, or no hand held out: no timer.
	if _first_free_slot() == null or not is_in_play_area(root) or not _is_offering_hand(body):
		_still.erase(id)
		return -1.0
	var entry: Array = _still.get(id, [])
	if entry.is_empty() or (entry[0] as Vector3).distance_to(root) > still_radius_m:
		# Moved: settle again from here.
		_still[id] = [root, now_ms]
		entry = _still[id]
	return _held_fraction(now_ms - int(entry[1]), still_hold_ms)


static func _held_fraction(held_ms: int, needed_ms: int) -> float:
	if needed_ms <= 0:
		return 1.0
	return clampf(float(held_ms) / float(needed_ms), 0.0, 1.0)


## True when a body root at [param root] (sensor metres) stands inside the
## stand_still play area.
func is_in_play_area(root: Vector3) -> bool:
	return root.z >= play_area_near_m and root.z <= play_area_far_m \
		and absf(root.x) <= play_area_half_width_m


func _is_join_gesture(body: PlayerInputState) -> bool:
	var head := body.get_joint(GenericJoint.Id.HEAD)
	if head == null or not head.is_usable():
		return false
	for hand_id: int in [GenericJoint.Id.HAND_LEFT, GenericJoint.Id.HAND_RIGHT]:
		var hand := body.get_joint(hand_id)
		# Inferred hands are guesses. Joining needs a hand the sensor saw.
		if hand == null or hand.tracking != GenericJoint.Tracking.TRACKED:
			continue
		if hand.position.y >= head.position.y + join_raise_margin_m:
			return true
	return false


## stand_still needs a sensor-tracked hand held out in front of the torso and
## above the hip, a pose that works seated but that a resting body does not make.
func _is_offering_hand(body: PlayerInputState) -> bool:
	if not _usable(body, GenericJoint.Id.HIP_CENTER):
		return false
	var hip := body.get_joint(GenericJoint.Id.HIP_CENTER).position
	var torso_z := hip.z
	if _usable(body, GenericJoint.Id.TORSO):
		torso_z = body.get_joint(GenericJoint.Id.TORSO).position.z
	for hand_id: int in [GenericJoint.Id.HAND_LEFT, GenericJoint.Id.HAND_RIGHT]:
		var hand := body.get_joint(hand_id)
		if hand == null or hand.tracking != GenericJoint.Tracking.TRACKED:
			continue
		if hand.position.y >= hip.y + still_hand_above_hip_m \
				and hand.position.z <= torso_z - still_hand_forward_m:
			return true
	return false


func _first_free_slot() -> PlayerSlot:
	for slot in _slots:
		if not slot.is_occupied():
			return slot
	return null


func _resize(count: int, now_ms: int) -> void:
	while _slots.size() > count:
		var slot: PlayerSlot = _slots.pop_back()
		if slot.is_occupied():
			slot._clear(now_ms)
			_events.append([&"player_left", slot])
	while _slots.size() < count:
		_slots.append(PlayerSlot.new(_slots.size()))


func _flush_events() -> void:
	var events := _events
	_events = []
	for event: Array in events:
		match event[0]:
			&"player_joined":
				player_joined.emit(event[1])
			&"player_left":
				player_left.emit(event[1])
			&"slot_changed":
				slot_changed.emit(event[1], event[2])
			&"player_lost":
				player_lost.emit(event[1])
			&"player_restored":
				player_restored.emit(event[1])


static func _usable(body: PlayerInputState, id: int) -> bool:
	var j := body.get_joint(id)
	return j != null and j.is_usable()


static func _has_root(body: PlayerInputState) -> bool:
	return _usable(body, GenericJoint.Id.HIP_CENTER) \
		or _usable(body, GenericJoint.Id.TORSO) \
		or _usable(body, GenericJoint.Id.SHOULDER_LEFT) \
		or _usable(body, GenericJoint.Id.SHOULDER_RIGHT)


static func _root_of(body: PlayerInputState) -> Vector3:
	if _usable(body, GenericJoint.Id.HIP_CENTER):
		return body.get_joint(GenericJoint.Id.HIP_CENTER).position
	if _usable(body, GenericJoint.Id.TORSO):
		return body.get_joint(GenericJoint.Id.TORSO).position
	return body.shoulder_center()


## Distance on the floor plane. Height changes when a player sits or crouches
## and says nothing about who they are.
static func _floor_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
