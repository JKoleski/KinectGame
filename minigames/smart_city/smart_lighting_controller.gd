## Street lights that waste power in daylight, and then look after themselves.
##
## The player does one thing: hold a hand on the control cabinet, and the
## daytime lights go out. Everything after that happens without them.
## [DayNightController] brings the night on and the lamps come back by
## themselves, which is the concept the activity exists to show. Automation is
## only legible if the player watches it act on its own.
##
## The lamps are found through [method ModelRow.get_copies] rather than by path,
## so adding a sixth lamp to the row is a number in the scene and not an edit
## here.
extends MinigameController

@export var switch_path: NodePath

## The [ModelRow]s that stamped the lamps. Every copy in them is switched.
@export var lamp_rows: Array[NodePath] = []

@export var day_night_path: NodePath
@export var city_root_path: NodePath

## Seconds between the lights going out and the night starting to come in. Long
## enough that the two read as two separate events rather than one.
@export var night_delay: float = 1.6

## What the player is told once the lights are off, while the night comes in
## on its own. The words come from the locale files via the narration id
## below, so what is spoken and what is shown cannot drift apart.
@export var night_audio: StringName = &""
var _switch: Node3D = null
var _day_night: DayNightController = null


func _on_intro() -> void:
	_switch = get_node_or_null(switch_path) as Node3D
	_day_night = get_node_or_null(day_night_path) as DayNightController
	if _day_night != null:
		_day_night.night_changed.connect(_on_night_changed)
	if _switch != null:
		(_switch.get_node(^"Dwell") as DwellTarget).activated.connect(_on_switch)
	# Daylight, and every lamp burning anyway. That is the waste.
	_set_lamps(true)
	power_city(city_root_path)


func _on_activate() -> void:
	_point(true)


func _on_input_enabled(enabled: bool) -> void:
	_point(enabled)


func _on_switch() -> void:
	_point(false)
	_set_lamps(false)
	AudioManager.play_sfx(&"lights_off")
	feedback().emit_energy(false)
	complete_objective()


## Nothing more is asked of the player. The night is brought in on a timer and
## the lamps answer it themselves.
func _on_success() -> void:
	_announce_night()
	if _day_night == null or not is_inside_tree():
		return
	get_tree().create_timer(maxf(0.0, night_delay)).timeout.connect(_bring_night_in)


## Shows and speaks the night prompt: one narration id, one localization key,
## so the ear and the eye always get the same sentence.
func _announce_night() -> void:
	var key := NarrationTexts.key_for(night_audio)
	if not key.is_empty() and LocalizationManager.has(key):
		instruct(LocalizationManager.text(key), night_audio)


func _bring_night_in() -> void:
	if _day_night != null:
		_day_night.set_night(true)


## The automation, and the only place the lamps come on without being asked.
func _on_night_changed(is_night: bool) -> void:
	_set_lamps(is_night)
	feedback().emit_energy(is_night)


func _set_lamps(on: bool) -> void:
	for path in lamp_rows:
		var row := get_node_or_null(path) as ModelRow
		if row == null:
			continue
		for lamp in row.get_copies():
			lamp.get_node(^"Head").visible = on
			lamp.get_node(^"Glow").visible = on


func _point(on: bool) -> void:
	if _switch == null:
		return
	(_switch.get_node(^"Dwell") as DwellTarget).enabled = on
	point_at(_switch.get_node(^"Highlight") as Highlightable, on)
