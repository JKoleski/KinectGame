## Base class for everything that can produce a [UTFKctPlayerInputState].
##
## This file and its siblings in addons/utfpr_kinect/core/adapters/ are the only place in the
## project allowed to know about transports, wire formats or device families.
## Everything above this layer sees metres and normalized numbers.
class_name UTFKctInputAdapter
extends RefCounted

## Carries the device description an adapter learned about its source.
signal device_announced(info: Dictionary)
signal device_lost()

## Source ids, spelled out once. Each adapter returns its own from
## [method get_source_id]; a bridge announces the same string as its wire
## "dev". Code above this folder that has to name a source uses these.
const SOURCE_MOUSE: StringName = &"mouse_keyboard"
const SOURCE_KINECT_V1: StringName = &"kinect_v1"
const SOURCE_KINECT_V2: StringName = &"kinect_v2"

## Adapters UTFKctInputManager should register, in no particular order. Loaded by path
## at runtime so the base class does not compile-depend on its own subclasses,
## and so nothing outside this folder has to name a device.
const REGISTRY: Array[String] = [
	"res://addons/utfpr_kinect/core/adapters/mouse_keyboard_adapter.gd",
	"res://addons/utfpr_kinect/core/adapters/kinect_v1_adapter.gd",
	"res://addons/utfpr_kinect/core/adapters/kinect_v2_adapter.gd",
]


## Builds one instance of every registered adapter. UTFKctInputManager calls this so
## it never has to mention a device name.
static func create_all() -> Array[UTFKctInputAdapter]:
	var built: Array[UTFKctInputAdapter] = []
	for path: String in REGISTRY:
		if not ResourceLoader.exists(path):
			push_warning("UTFKctInputAdapter: registered adapter missing at %s" % path)
			continue
		var script := load(path) as GDScript
		if script == null:
			push_warning("UTFKctInputAdapter: %s is not a script" % path)
			continue
		var made: Variant = script.new()
		if made is UTFKctInputAdapter:
			built.append(made)
		else:
			push_warning("UTFKctInputAdapter: %s does not extend UTFKctInputAdapter" % path)
	return built


## Acquire whatever the adapter needs. Returning false means "not usable on this
## machine", never "fatal"; UTFKctInputManager just skips it.
func initialize() -> bool:
	return true


func shutdown() -> void:
	pass


## True when this adapter currently has a live source behind it.
func is_available() -> bool:
	return false


## Called once per frame by UTFKctInputManager, for every registered adapter, so an
## adapter can notice a source appearing while a different one is active.
@warning_ignore("unused_parameter")
func poll(delta: float) -> void:
	pass


func get_player_state() -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.source_id = get_source_id()
	return state


## Every body this source tracks right now, one fresh state each, for the
## multiplayer roster. Single-body sources return their one tracked state, so
## the roster also runs on a desk with the mouse.
func get_all_player_states() -> Array[UTFKctPlayerInputState]:
	var out: Array[UTFKctPlayerInputState] = []
	var state := get_player_state()
	if state != null and state.player_tracked:
		out.append(state)
	return out


## Most recent player mask for the tracked body, or an empty dictionary when
## this source has none. See UTFKctKinectBridgeAdapter for the format.
func get_player_silhouette() -> Dictionary:
	return {}


## True for the always-available fallback that arbitration ends on when no
## sensor is live. UTFKctInputManager hands control to it when the mouse is used
## over a connected Kinect.
func is_fallback() -> bool:
	return false


## How many bodies this source can track at once. Caps the roster size.
func get_max_bodies() -> int:
	return 1


## Higher wins arbitration. Sensors 100, the always-there fallback 0.
func get_priority() -> int:
	return 0


func get_source_id() -> StringName:
	return &""


## Empty until the source has described itself.
func get_device_info() -> Dictionary:
	return {}


## How much smoothing this device's noise floor asks for, 0 none .. 0.9 heavy.
func get_smoothing_default() -> float:
	return 0.25


## Closest the player can stand and still be tracked, in metres. The calibration
## screen words its distance prompt from this.
func get_min_player_distance() -> float:
	return 0.5
