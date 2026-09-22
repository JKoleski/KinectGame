## Clouds over the solar farm. Two session steps, one scene, one controller.
##
## [member MinigameDefinition.clouds_removable] is the entire difference between
## step 3 and step 5. True and the clouds can be swept off the array. False and
## they cannot: the sun has gone for the day, the battery is what is on screen,
## and the player draws on what was stored earlier instead.
##
## A player who swipes during the second variant gets nothing and is told
## nothing. Not being able to blow the weather away is not a mistake, and this
## game has no way of saying "wrong" because it has nothing to say it about.
extends MinigameController

@export var clouds_root_path: NodePath
@export var battery_path: NodePath
@export var output_glow_path: NodePath
@export var sun_path: NodePath
@export var producer_path: NodePath

## Clouds over the array for a given day: two on day one, one more per day,
## capped by however many the scene provides.
static func clouds_for_day(day: int, available: int) -> int:
	return mini(available, 2 + maxi(0, day - 1))

var _clouds: Array[Node3D] = []
var _active: int = 0
var _index: int = 0
var _removable: bool = true
var _battery: Node3D = null
var _draining: bool = false


func _on_intro() -> void:
	set_process(false)
	_removable = definition == null or definition.clouds_removable
	_battery = get_node_or_null(battery_path) as Node3D

	var root := get_node_or_null(clouds_root_path)
	if root != null:
		for cloud: Node3D in root.get_children():
			_clouds.append(cloud)
			(cloud.get_node(^"Movable") as MovableTarget).departed.connect(_on_cloud_gone)
			(cloud.get_node(^"Swipe") as SwipeReceiver).swiped.connect(_on_swiped)

	# Day one carries the two clouds the session was written around; later
	# days crowd the sky a little more.
	_active = clouds_for_day(GameManager.get_current_day(), _clouds.size())
	for i in _clouds.size():
		_clouds[i].visible = i < _active
	if _removable:
		set_required_actions(_active)

	if _battery != null:
		# The battery is only on screen in the variant that needs it. One task.
		_battery.visible = not _removable
		# It arrives holding what session step 4 put into it.
		var storage := _battery.get_node(^"Storage") as EnergyStorage
		storage.add_energy(storage.capacity)
		(_battery.get_node(^"Dwell") as DwellTarget).activated.connect(complete_objective.bind(1))

	# Clouds are on the array when the activity opens, whichever variant this is.
	_show_sunlight(0.0)


func _on_activate() -> void:
	_apply_variant()


func _on_input_enabled(_enabled: bool) -> void:
	_apply_variant()


## Which single thing is live right now. Called again whenever the base switches
## the subtree on, because the base's enable is blanket and this is not.
func _apply_variant() -> void:
	var live := is_input_enabled()
	for i in _clouds.size():
		var current := _removable and live and i == _index and i < _active
		(_clouds[i].get_node(^"Swipe") as SwipeReceiver).enabled = current
		point_at(_clouds[i].get_node(^"Highlight") as Highlightable, current)
	if _battery == null:
		return
	var dwell := _battery.get_node(^"Dwell") as DwellTarget
	dwell.enabled = live and not _removable
	point_at(_battery.get_node(^"Highlight") as Highlightable, dwell.enabled)


func _on_swiped(_direction: int) -> void:
	if _index < _active:
		(_clouds[_index].get_node(^"Movable") as MovableTarget).push(1)


func _on_cloud_gone() -> void:
	_index += 1
	_apply_variant()
	_show_sunlight(float(_index) / float(maxi(1, _active)))
	AudioManager.play_sfx(&"cloud_cleared")
	complete_objective()


func _on_success() -> void:
	if _removable:
		_show_sunlight(1.0)
		return
	# The stored power is what keeps the lights on now, so the battery empties
	# while the player watches and the output rises even though the sun has not.
	_draining = true
	_show_sunlight(0.85)
	set_process(true)


## The battery empties as a falling count of blocks. No number, no bar, nothing
## to read.
func _process(delta: float) -> void:
	if not _draining or _battery == null:
		set_process(false)
		return
	(_battery.get_node(^"Storage") as EnergyStorage).discharge(delta)


## How much sun is reaching the array, 0..1. Spent on the generated output, on
## how bright the sun reads, and on the output mark over the array, so all three
## move together.
func _show_sunlight(share: float) -> void:
	var producer := get_node_or_null(producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = share
	var sun := get_node_or_null(sun_path) as Sprite3D
	if sun != null:
		sun.modulate.a = lerpf(0.3, 1.0, share)
	var glow := get_node_or_null(output_glow_path) as Sprite3D
	if glow != null:
		glow.modulate.a = share
	feedback().emit_progress(share)

