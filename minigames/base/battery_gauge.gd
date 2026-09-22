## A battery drawn as a count of blocks, standing in the 3D world.
##
## Presentation only, and shared by everything that owns an [EnergyStorage] so no
## controller has to hold five textures and a rounding rule.
##
## The level is a count of blocks rather than a bar, a colour or a percentage,
## exactly as docs/ASSETS.md draws it. Zero to four filled blocks is readable
## with no colour vision at all and there is no number for the player to
## interpret, which is why this is the cue the battery station leans on.
##
## It is a billboarded [Sprite3D] rather than a HUD element on purpose: the
## charge belongs to the thing on the ground that is charging, not to the corner
## of the screen. Billboarding keeps it square to the fixed camera, and
## [member Sprite3D.no_depth_test] keeps it in front of the containers it is
## describing instead of half-buried in one.
class_name BatteryGauge
extends Sprite3D

const LEVELS: Array[Texture2D] = [
	preload("res://assets/ui/symbols/battery_empty.svg"),
	preload("res://assets/ui/symbols/battery_low.svg"),
	preload("res://assets/ui/symbols/battery_half.svg"),
	preload("res://assets/ui/symbols/battery_high.svg"),
	preload("res://assets/ui/symbols/battery_full.svg"),
]

## The storage being reported. Optional: a gauge with no storage shows empty
## rather than erroring, so a scene half-built still renders.
@export var storage_path: NodePath

var _storage: EnergyStorage = null


func _ready() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	shaded = false
	no_depth_test = true
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_storage = get_node_or_null(storage_path) as EnergyStorage
	if _storage != null:
		_storage.stored_changed.connect(_on_stored_changed)
	refresh()


## Which storage this gauge follows. Lets a controller point a gauge at a
## storage it built at runtime, without the scene having to know the path.
func watch(storage: EnergyStorage) -> void:
	if _storage != null and is_instance_valid(_storage):
		if _storage.stored_changed.is_connected(_on_stored_changed):
			_storage.stored_changed.disconnect(_on_stored_changed)
	_storage = storage
	if _storage != null:
		_storage.stored_changed.connect(_on_stored_changed)
	refresh()


func blocks() -> int:
	return _storage.block_count(4) if _storage != null and is_instance_valid(_storage) else 0


func refresh() -> void:
	texture = LEVELS[clampi(blocks(), 0, LEVELS.size() - 1)]


func _on_stored_changed(_stored: float, _capacity: float) -> void:
	refresh()
