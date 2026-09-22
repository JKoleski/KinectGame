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
## A timestamp this far behind the last one means the bridge restarted and began
## a new epoch rather than a datagram arriving out of order.
const TS_EPOCH_RESET_MS: int = 5000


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
		hello = msg.duplicate(true)

	func on_body(msg: Dictionary) -> void:
		if String(active_dev).is_empty():
			return
		var ts := as_int(msg.get("ts", -1), -1)
		if ts >= 0:
			if last_ts >= 0 and ts <= last_ts and (last_ts - ts) < TS_EPOCH_RESET_MS:
				return
			last_ts = ts
		body_ms = Time.get_ticks_msec()
		body_id = as_int(msg.get("bid", 0), 0)
		var declared := bool(msg.get("tracked", false))
		joints.clear()
		if declared:
			var raw: Variant = msg.get("j", null)
			if typeof(raw) == TYPE_DICTIONARY:
				read_joints(raw)
		tracked = declared and has_minimum_joints()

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
			joints[id] = JointData.create(
				Vector3(float(triple[0]), float(triple[1]), float(triple[2])), state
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
		last_packet_ms = -1

	func is_live(dev: StringName) -> bool:
		return bound and active_dev == dev and not String(dev).is_empty()

	func fill_state(state: PlayerInputState) -> void:
		state.player_tracked = tracked
		state.body_id = body_id
		state.timestamp_ms = last_ts if last_ts >= 0 else body_ms
		for id: Variant in joints:
			var j := joints[id] as JointData
			if j != null:
				state.joints[id] = j.duplicate_joint()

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
	return {
		"bound": receiver.bound,
		"bind_error": receiver.bind_error,
		"port": LISTEN_PORT,
		"adapters_sharing_socket": receiver.users,
		"packets": receiver.packets_seen,
		"malformed": receiver.malformed_seen,
		"ms_since_packet": (now - receiver.last_packet_ms) if receiver.last_packet_ms >= 0 else -1,
		"joints_in_last_body": receiver.joints.size(),
	}
