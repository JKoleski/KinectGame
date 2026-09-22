## Surplus goes into the battery now; the battery gives it back when the sun has
## gone.
##
## Two dwells on one target, which is why the definition asks for two actions.
## The first starts the charge and the activity waits, watching the gauge fill.
## The second hands the power back, and the city lights up on stored energy with
## no sun anywhere.
##
## There is nothing to read. [EnergyStorage] holds the number and [BatteryGauge]
## draws it as a count of blocks, so "how full" is a shape, not a figure and not
## a colour.
extends MinigameController

@export var battery_path: NodePath
@export var solar_producer_path: NodePath
@export var sun_path: NodePath
@export var city_root_path: NodePath

## What the player is asked once the battery is full. It belongs to this scene
## rather than to the definition, because the definition holds the one
## instruction the activity opens with and every other activity has exactly one.
## The words come from the locale files via the narration id below, so what is
## spoken and what is shown cannot drift apart.
@export var give_back_audio: StringName = &""

var _battery: Node3D = null
var _storage: EnergyStorage = null
var _dwell: DwellTarget = null
var _highlight: Highlightable = null
var _charging: bool = false
var _discharging: bool = false


func _on_intro() -> void:
	set_process(false)
	_battery = get_node_or_null(battery_path) as Node3D
	if _battery == null:
		return
	_storage = _battery.get_node(^"Storage") as EnergyStorage
	_dwell = _battery.get_node(^"Dwell") as DwellTarget
	_highlight = _battery.get_node(^"Highlight") as Highlightable
	_dwell.activated.connect(_on_dwell)
	_storage.filled.connect(_on_full)


func _on_activate() -> void:
	_point(true)


func _on_input_enabled(enabled: bool) -> void:
	# Never hand the target back while the battery is busy: the gauge filling is
	# the answer to the first dwell and a second one during it means nothing.
	_point(enabled and not _charging and not _discharging)


func _on_dwell() -> void:
	if _charging or _discharging:
		return
	if _storage.is_full():
		_give_back()
		return
	_charging = true
	_point(false)
	set_process(true)
	AudioManager.play_sfx(&"battery_charging")


func _process(delta: float) -> void:
	if _charging:
		_storage.charge(delta)
	elif _discharging:
		_storage.discharge(delta)
	else:
		set_process(false)


## The gauge has reached four blocks. That is the first of the two actions, and
## the activity now asks for the second in plain words.
func _on_full() -> void:
	if not _charging:
		return
	_charging = false
	set_process(false)
	complete_objective()
	_sun_goes_down()
	_ask_give_back()
	_point(true)


## Shows and speaks the give-back prompt: one narration id, one localization
## key, so the ear and the eye always get the same sentence.
func _ask_give_back() -> void:
	var key := NarrationTexts.key_for(give_back_audio)
	if not key.is_empty() and LocalizationManager.has(key):
		instruct(LocalizationManager.text(key), give_back_audio)


func _give_back() -> void:
	_point(false)
	complete_objective()


func _on_success() -> void:
	_discharging = true
	set_process(true)
	power_city(city_root_path)
	feedback().emit_progress(1.0)
	AudioManager.play_sfx(&"battery_discharging")


## The surplus stops. The solar producer goes quiet and the sun fades, so the
## only thing left feeding the city is what the player put away.
func _sun_goes_down() -> void:
	var producer := get_node_or_null(solar_producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = 0.0
	var sun := get_node_or_null(sun_path) as Sprite3D
	if sun != null:
		sun.modulate.a = 0.25


func _point(on: bool) -> void:
	if _dwell == null:
		return
	_dwell.enabled = on
	point_at(_highlight, on)
