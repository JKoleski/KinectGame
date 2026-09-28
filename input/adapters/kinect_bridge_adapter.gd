## Shared client for the v1 bridge wire protocol (docs/PROTOCOL.md).
##
## The game links no sensor SDK. A standalone bridge process per device family
## streams generic joints here over loopback UDP. This class turns those
## datagrams into [PlayerInputState]; the per-generation subclasses add nothing
## but the device compensation they declare.
##
## Only one UDP socket may exist for the whole process, because both generation
## adapters are registered at once and two of them cannot both bind port 27015.
## The socket therefore lives in [SharedReceiver], a single refcounted instance
## held in a static var on this class. Every subclass instance acquires the same
## receiver, and the receiver drains the socket at most once per process frame
## no matter how many adapters ask it to. Each adapter then filters the shared
## state by the device the bridge announced, so exactly one of them reports
## available at a time.
class_name KinectBridgeAdapter
extends InputAdapter

const LISTEN_PORT: int = 27015
const LISTEN_ADDRESS: String = "127.0.0.1"
## No datagram of any kind for this long and the bridge is considered dead.
const LIVENESS_TIMEOUT_MS: int = 2000
const PROTOCOL_VERSION: int = 1
## Ceiling on datagrams drained per frame so a flood cannot stall the frame.
const MAX_PACKETS_PER_POLL: int = 64
const INTERPOLATION_MS: int = 33
const INTERPOLATION_MAX_GAP_MS: int = 100
const INFERRED_WEIGHT: float = 0.2
const SILHOUETTE_WIDTH: int = 64
const SILHOUETTE_HEIGHT: int = 53
const SILHOUETTE_MAX_BYTES: int = SILHOUETTE_WIDTH * SILHOUETTE_HEIGHT / 8
const SILHOUETTE_MAX_AGE_MS: int = 200
## Devices whose bridges send player-mask packets.
const SILHOUETTE_DEVS: Array[StringName] = [&"kinect_v1", &"kinect_v2"]


## The one socket. Never build this yourself; go through [method _receiver].
class SharedReceiver extends RefCounted:
	var socket: PacketPeerUDP = null
	var bound: bool = false
	var users: int = 0

	var last_polled_frame: int = -1
	var last_packet_ms: int = -1

	var active_dev: StringName = &""
	var hello: Dictionary = {}
	var last_ts: int = -1

	var tracked: bool = false
	var body_id: int = 0
	var joints: Dictionary = {}
	var body_ms: int = 0
	var previous_joints: Dictionary = {}
	var interpolation_from: Dictionary = {}
	var interpolate: bool = false
	var silhouette_bits: PackedByteArray = PackedByteArray()
	var silhouette_width: int = 0
	var silhouette_height: int = 0
	var silhouette_ts: int = -1
	var silhouette_body_id: int = 0
	var silhouette_received_ms: int = -1
	var silhouette_packets: int = 0
	var silhouette_accepted: int = 0
	var silhouette_pixels: int = 0
	var silhouette_last_reject: String = ""

	var parser: JSON = JSON.new()
	var packets_seen: int = 0
	var malformed_seen: int = 0
	var bind_error: int = OK
	var warned_proto: bool = false

	func acquire() -> bool:
		if bound:
			users += 1
			return true
		if socket == null:
			socket = PacketPeerUDP.new()
		var err := socket.bind(LISTEN_PORT, LISTEN_ADDRESS)
		bind_error = err
		if err != OK:
			push_warning(
				"Input bridge: could not bind %s:%d (error %d). Sensor input is off, the fallback adapter still works."
				% [LISTEN_ADDRESS, LISTEN_PORT, err]
			)
			return false
		bound = true
		users = 1
		return true

	func release() -> void:
		users -= 1
		if users > 0:
			return
		users = 0
		if socket != null and bound:
			socket.close()
		bound = false
		reset_source()

	## Drains the socket. Safe to call from every adapter every frame: the frame
	## guard means the work happens once.
	func pump(force: bool = false) -> void:
		if not bound:
			return
		var frame := int(Engine.get_process_frames())
		if not force and frame == last_polled_frame:
			return
		last_polled_frame = frame
		var guard := 0
		while socket.get_available_packet_count() > 0 and guard < MAX_PACKETS_PER_POLL:
			guard += 1
			var bytes := socket.get_packet()
			if socket.get_packet_error() != OK:
				malformed_seen += 1
				continue
			ingest(bytes)
		check_liveness()

	## Parses one datagram. Every value is type checked and nothing here throws,
	## so a malformed or hostile packet costs one increment of a counter.
	func ingest(bytes: PackedByteArray) -> void:
		if bytes.is_empty():
			malformed_seen += 1
			return
		var text := bytes.get_string_from_utf8()
		if text.strip_edges().is_empty():
			malformed_seen += 1
			return
		# A JSON instance rather than JSON.parse_string, because the static
		# helper logs an engine error on every bad packet. Noise on the wire is
		# expected and must stay quiet.
		if parser.parse(text) != OK:
			malformed_seen += 1
			return
		var parsed: Variant = parser.data
		if typeof(parsed) != TYPE_DICTIONARY:
			malformed_seen += 1
			return
		var msg: Dictionary = parsed
		var kind := str(msg.get("t", ""))
		if kind.is_empty():
			malformed_seen += 1
			return
		packets_seen += 1
		# Any well formed datagram proves the bridge is alive, including kinds a
		# later protocol revision adds that this build does not understand.
		last_packet_ms = Time.get_ticks_msec()
		match kind:
			"hello":
				on_hello(msg)
			"body":
				on_body(msg)
			"silhouette":
				on_silhouette(msg)
			"bye":
				on_bye(msg)
			_:
				pass

	func on_hello(msg: Dictionary) -> void:
		var proto := as_int(msg.get("proto", 0), -1)
		if proto != PROTOCOL_VERSION:
			if not warned_proto:
				warned_proto = true
				push_warning(
					"Input bridge: ignoring announcement with protocol %d, this build speaks %d."
					% [proto, PROTOCOL_VERSION]
				)
			return
		var dev := StringName(str(msg.get("dev", "")))
		if String(dev).is_empty():
			return
		if dev != active_dev:
			# A different source took over. Its timestamps start from scratch.
			active_dev = dev
			last_ts = -1
			tracked = false
			joints.clear()
			previous_joints.clear()
			interpolation_from.clear()
			interpolate = false
			clear_silhouette()
		hello = msg.duplicate(true)

	func on_body(msg: Dictionary) -> void:
		if String(active_dev).is_empty():
			return
		var ts := as_int(msg.get("ts", -1), -1)
		if ts < 0:
			return
		# The clock epoch changes only when the source is explicitly reset.
		# A large backward jump can also be an old queued UDP datagram.
		if last_ts >= 0 and ts <= last_ts:
			return
		var old_ts := last_ts
		last_ts = ts
		var now := Time.get_ticks_msec()
		var incoming_id := as_int(msg.get("bid", 0), 0)
		if incoming_id != body_id:
			clear_silhouette()
		var prior_display: Dictionary = {}
		for id: Variant in joints:
			var prior := joints[id] as JointData
			if prior != null:
				prior_display[id] = rendered_joint_position(id, now)
		interpolation_from = prior_display
		previous_joints = joints.duplicate()
		var was_tracked := tracked
		var same_body := incoming_id == body_id
		if not same_body or not was_tracked:
			previous_joints.clear()
			interpolation_from.clear()
		body_id = incoming_id
		var declared := bool(msg.get("tracked", false))
		joints.clear()
		if declared:
			var raw: Variant = msg.get("j", null)
			if typeof(raw) == TYPE_DICTIONARY:
				read_joints(raw)
		tracked = declared and has_minimum_joints()
		interpolate = was_tracked and tracked and same_body and old_ts >= 0 and ts - old_ts <= INTERPOLATION_MAX_GAP_MS
		body_ms = now
		if not tracked or (silhouette_ts >= 0 and last_ts > silhouette_ts):
			clear_silhouette()

	## A low-resolution player mask from Kinect v2 BodyIndexFrame or the Kinect v1
	## depth player index. Pixel i is bit (i & 7) of byte (i >> 3), with rows
	## ordered from top to bottom.
	func on_silhouette(msg: Dictionary) -> void:
		silhouette_packets += 1
		if not (active_dev in SILHOUETTE_DEVS) or not tracked or body_id <= 0:
			silhouette_last_reject = "no tracked Kinect body"
			return
		var ts := as_int(msg.get("ts", -1), -1)
		var bid := as_int(msg.get("bid", 0), 0)
		if ts < 0:
			silhouette_last_reject = "invalid timestamp"
			return
		if bid != body_id:
			silhouette_last_reject = "wrong body id"
			return
		if ts <= silhouette_ts:
			silhouette_last_reject = "old mask timestamp"
			return
		if last_ts < 0 or ts != last_ts:
			silhouette_last_reject = "mask/body timestamp mismatch"
			return
		var width := as_int(msg.get("w", 0), 0)
		var height := as_int(msg.get("h", 0), 0)
		if not ((width == 64 and height == 53) or (width == 48 and height == 40) or (width == 32 and height == 27)):
			silhouette_last_reject = "wrong mask dimensions"
			return
		var byte_count := (width * height) / 8
		if byte_count > SILHOUETTE_MAX_BYTES:
			silhouette_last_reject = "wrong mask dimensions"
			return
		var encoded: Variant = msg.get("bits", null)
		var encoded_length := 4 * ceili(float(byte_count) / 3.0)
		if typeof(encoded) != TYPE_STRING or (encoded as String).length() != encoded_length:
			silhouette_last_reject = "wrong base64 length"
			return
		# Reject bad characters before Marshalls, which logs an engine error for
		# invalid Base64 even though this is ordinary untrusted wire input.
		for i in (encoded as String).length():
			var ch := (encoded as String).unicode_at(i)
			if not ((ch >= 65 and ch <= 90) or (ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57) or ch == 43 or ch == 47 or (ch == 61 and i >= encoded_length - 2)):
				silhouette_last_reject = "invalid base64"
				return
		var decoded := Marshalls.base64_to_raw(encoded)
		if decoded.size() != byte_count or Marshalls.raw_to_base64(decoded) != encoded:
			silhouette_last_reject = "invalid mask bytes"
			return
		var foreground := 0
		for mask_byte in decoded:
			for bit in 8:
				foreground += (int(mask_byte) >> bit) & 1
		silhouette_bits = decoded
		silhouette_width = width
		silhouette_height = height
		silhouette_ts = ts
		silhouette_body_id = bid
		silhouette_received_ms = Time.get_ticks_msec()
		silhouette_pixels = foreground
		silhouette_accepted += 1
		silhouette_last_reject = ""

	func clear_silhouette() -> void:
		silhouette_bits = PackedByteArray()
		silhouette_width = 0
		silhouette_height = 0
		silhouette_ts = -1
		silhouette_body_id = 0
		silhouette_received_ms = -1
		silhouette_pixels = 0

	func get_silhouette() -> Dictionary:
		if not tracked or not (active_dev in SILHOUETTE_DEVS) or silhouette_bits.is_empty():
			return {}
		if silhouette_body_id != body_id or Time.get_ticks_msec() - silhouette_received_ms > SILHOUETTE_MAX_AGE_MS:
			return {}
		return {
			"width": silhouette_width,
			"height": silhouette_height,
			"bits": silhouette_bits.duplicate(),
			"body_id": silhouette_body_id,
			"timestamp_ms": silhouette_received_ms,
			"sensor_timestamp_ms": silhouette_ts,
		}

	func read_joints(raw: Dictionary) -> void:
		for key: Variant in raw:
			var id := GenericJoint.id_from_wire(str(key))
			if id < 0:
				continue
			var value: Variant = raw[key]
			if typeof(value) != TYPE_ARRAY:
				continue
			var triple: Array = value
			if triple.size() < 3:
				continue
			if not (is_number(triple[0]) and is_number(triple[1]) and is_number(triple[2])):
				continue
			var state := 0
			if triple.size() >= 4 and is_number(triple[3]):
				state = clampi(int(triple[3]), 0, 2)
			if state == GenericJoint.Tracking.NOT_TRACKED:
				continue
			var position := Vector3(float(triple[0]), float(triple[1]), float(triple[2]))
			if state == GenericJoint.Tracking.INFERRED:
				var prior := previous_joints.get(id, null) as JointData
				if prior != null and prior.is_usable():
					position = prior.position.lerp(position, INFERRED_WEIGHT)
			joints[id] = JointData.create(
				position, state
			)

	func on_bye(msg: Dictionary) -> void:
		var dev := str(msg.get("dev", ""))
		if dev.is_empty() or StringName(dev) == active_dev:
			reset_source()

	## The player counts as tracked with head, torso and at least one hand.
	func has_minimum_joints() -> bool:
		if not joint_usable(GenericJoint.Id.HEAD):
			return false
		if not joint_usable(GenericJoint.Id.TORSO):
			return false
		return joint_usable(GenericJoint.Id.HAND_LEFT) or joint_usable(GenericJoint.Id.HAND_RIGHT)

	func joint_usable(id: int) -> bool:
		var j := joints.get(id, null) as JointData
		return j != null and j.is_usable()

	func check_liveness() -> void:
		if String(active_dev).is_empty():
			return
		if last_packet_ms < 0:
			return
		if Time.get_ticks_msec() - last_packet_ms > LIVENESS_TIMEOUT_MS:
			reset_source()

	func reset_source() -> void:
		active_dev = &""
		hello = {}
		last_ts = -1
		tracked = false
		body_id = 0
		joints.clear()
		previous_joints.clear()
		interpolation_from.clear()
		interpolate = false
		clear_silhouette()
		last_packet_ms = -1

	func is_live(dev: StringName) -> bool:
		return bound and active_dev == dev and not String(dev).is_empty()

	func fill_state(state: PlayerInputState, now_ms: int = -1) -> void:
		state.player_tracked = tracked
		state.body_id = body_id
		state.timestamp_ms = last_ts if last_ts >= 0 else body_ms
		if now_ms < 0:
			now_ms = Time.get_ticks_msec()
		for id: Variant in joints:
			var j := joints[id] as JointData
			if j != null:
				var rendered := j.duplicate_joint()
				rendered.position = rendered_joint_position(id, now_ms)
				state.joints[id] = rendered

	func rendered_joint_position(id: int, now_ms: int) -> Vector3:
		var current := joints.get(id, null) as JointData
		if current == null:
			return Vector3.ZERO
		if not interpolate or current.tracking != GenericJoint.Tracking.TRACKED or not interpolation_from.has(id):
			return current.position
		var alpha := clampf(float(now_ms - body_ms) / float(INTERPOLATION_MS), 0.0, 1.0)
		return (interpolation_from[id] as Vector3).lerp(current.position, alpha)

	static func is_number(v: Variant) -> bool:
		var t := typeof(v)
		return t == TYPE_FLOAT or t == TYPE_INT

	static func as_int(v: Variant, fallback: int) -> int:
		return int(v) if is_number(v) else fallback


static var _shared: SharedReceiver = null

var _acquired: bool = false
var _announced: bool = false


static func _receiver() -> SharedReceiver:
	if _shared == null:
		_shared = SharedReceiver.new()
	return _shared


## Test and tooling hook: hand a raw datagram to the shared receiver with no
## socket behind it.
static func debug_ingest(bytes: PackedByteArray) -> void:
	_receiver().ingest(bytes)


## Counters the bridge supervisor watches to decide whether a bridge is alive.
## [code]packets[/code] only ever grows, so a supervisor can compare samples.
static func get_receiver_stats() -> Dictionary:
	var receiver := _receiver()
	return {
		"bound": receiver.bound,
		"packets": receiver.packets_seen,
		"last_packet_ms": receiver.last_packet_ms,
	}


## The supervisor killed or stopped the bridge. A killed process sends no bye,
## so drop its source now instead of waiting out the liveness timeout.
static func notify_bridge_stopped() -> void:
	if _shared != null:
		_shared.reset_source()


## Which announcement this adapter answers to. Subclasses override.
func get_expected_dev() -> StringName:
	return &""


func initialize() -> bool:
	if String(get_expected_dev()).is_empty():
		push_warning("KinectBridgeAdapter used directly, it has no expected device.")
		return false
	_acquired = _receiver().acquire()
	# Failing to bind is not fatal. The adapter simply never reports available
	# and arbitration falls through to the next one.
	return _acquired


func shutdown() -> void:
	if _acquired:
		_receiver().release()
		_acquired = false
	_announced = false


@warning_ignore("unused_parameter")
func poll(delta: float) -> void:
	if not _acquired:
		return
	var receiver := _receiver()
	receiver.pump()
	var live := receiver.is_live(get_expected_dev())
	if live and not _announced:
		_announced = true
		device_announced.emit(get_device_info())
	elif not live and _announced:
		_announced = false
		device_lost.emit()


func is_available() -> bool:
	if not _acquired:
		return false
	var receiver := _receiver()
	receiver.pump()
	return receiver.is_live(get_expected_dev())


func get_player_state() -> PlayerInputState:
	var state := PlayerInputState.new()
	state.source_id = get_source_id()
	var receiver := _receiver()
	if not receiver.is_live(get_expected_dev()):
		return state
	receiver.fill_state(state)
	return state


func get_player_silhouette() -> Dictionary:
	var receiver := _receiver()
	if not receiver.is_live(get_expected_dev()):
		return {}
	return receiver.get_silhouette()


func get_priority() -> int:
	return 100


## The announcement payload plus the compensation this adapter declares, so the
## layer above reads one dictionary and never asks what device it came from.
func get_device_info() -> Dictionary:
	var receiver := _receiver()
	if not receiver.is_live(get_expected_dev()):
		return {}
	var info := receiver.hello.duplicate(true)
	info["smoothing_default"] = get_smoothing_default()
	if not info.has("min_dist"):
		info["min_dist"] = get_min_player_distance()
	return info


## Live counters for the debug overlay. Never used by gameplay.
func get_diagnostics() -> Dictionary:
	var receiver := _receiver()
	var now := Time.get_ticks_msec()
	var report := {
		"bound": receiver.bound,
		"bind_error": receiver.bind_error,
		"port": LISTEN_PORT,
		"adapters_sharing_socket": receiver.users,
		"packets": receiver.packets_seen,
		"malformed": receiver.malformed_seen,
		"ms_since_packet": (now - receiver.last_packet_ms) if receiver.last_packet_ms >= 0 else -1,
		"joints_in_last_body": receiver.joints.size(),
	}
	if get_expected_dev() in SILHOUETTE_DEVS:
		var mask_age := now - receiver.silhouette_received_ms if receiver.silhouette_received_ms >= 0 else -1
		var status := "live" if mask_age >= 0 and mask_age <= SILHOUETTE_MAX_AGE_MS and receiver.silhouette_pixels > 0 else "absent"
		if mask_age >= 0 and mask_age <= SILHOUETTE_MAX_AGE_MS and receiver.silhouette_pixels == 0:
			status = "empty"
		elif mask_age > SILHOUETTE_MAX_AGE_MS:
			status = "stale"
		elif mask_age < 0 and not bool(receiver.hello.get("silhouette", false)):
			status = "bridge has no mask support"
		elif mask_age < 0:
			status = "waiting for depth frames"
		report["depth_mask"] = "%s; %d px; age %d ms; %d/%d accepted" % [
			status, receiver.silhouette_pixels, mask_age,
			receiver.silhouette_accepted, receiver.silhouette_packets]
		if not receiver.silhouette_last_reject.is_empty():
			report["mask_reject"] = receiver.silhouette_last_reject
	return report
