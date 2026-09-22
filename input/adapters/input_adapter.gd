## Base class for everything that can produce a [PlayerInputState].
##
## This file and its siblings in input/adapters/ are the only place in the
## project allowed to know about transports, wire formats or device families.
## Everything above this layer sees metres and normalized numbers.
class_name InputAdapter
extends RefCounted

## Carries the device description an adapter learned about its source.
signal device_announced(info: Dictionary)
signal device_lost()

## Adapters InputManager should register, in no particular order. Loaded by path
## at runtime so the base class does not compile-depend on its own subclasses,
## and so nothing outside this folder has to name a device.
const REGISTRY: Array[String] = [
	"res://input/adapters/mouse_keyboard_adapter.gd",
	"res://input/adapters/kinect_v1_adapter.gd",
	"res://input/adapters/kinect_v2_adapter.gd",
]


## Builds one instance of every registered adapter. InputManager calls this so
## it never has to mention a device name.
static func create_all() -> Array[InputAdapter]:
	var built: Array[InputAdapter] = []
	for path: String in REGISTRY:
		if not ResourceLoader.exists(path):
			push_warning("InputAdapter: registered adapter missing at %s" % path)
			continue
		var script := load(path) as GDScript
		if script == null:
			push_warning("InputAdapter: %s is not a script" % path)
			continue
		var made: Variant = script.new()
		if made is InputAdapter:
			built.append(made)
		else:
			push_warning("InputAdapter: %s does not extend InputAdapter" % path)
	return built


## Acquire whatever the adapter needs. Returning false means "not usable on this
## machine", never "fatal"; InputManager just skips it.
func initialize() -> bool:
	return true


func shutdown() -> void:
	pass


## True when this adapter currently has a live source behind it.
func is_available() -> bool:
	return false


## Called once per frame by InputManager, for every registered adapter, so an
## adapter can notice a source appearing while a different one is active.
@warning_ignore("unused_parameter")
func poll(delta: float) -> void:
	pass


func get_player_state() -> PlayerInputState:
	var state := PlayerInputState.new()
	state.source_id = get_source_id()
	return state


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
