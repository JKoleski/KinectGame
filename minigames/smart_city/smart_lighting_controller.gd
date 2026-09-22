## Turn off daylight waste across three districts, then watch night automation.
## Each district is a separate, generous dwell target so the player travels
## comfortably from one side of the city to the other. There is no deadline.
extends MinigameController

@export var switch_paths: Array[NodePath] = []
@export var lamp_rows: Array[NodePath] = []
@export var day_night_path: NodePath
@export var city_root_path: NodePath
@export var night_delay: float = 1.6
@export var night_audio: StringName = &""

var _switches: Array[Node3D] = []
var _current_district: int = 0
var _day_night: DayNightController = null


func _on_intro() -> void:
	_day_night = get_node_or_null(day_night_path) as DayNightController
	if _day_night != null:
		_day_night.night_changed.connect(_on_night_changed)
	for path in switch_paths:
		var cabinet := get_node_or_null(path) as Node3D
		if cabinet == null:
			continue
		var dwell := cabinet.get_node_or_null(^"Dwell") as DwellTarget
		if dwell == null:
			continue
		_switches.append(cabinet)
		dwell.activated.connect(_on_switch.bind(_switches.size() - 1))
	set_required_actions(_switches.size())
	_set_lamps(true)
	power_city(city_root_path)


func _on_activate() -> void:
	_point_current(true)


func _on_input_enabled(enabled: bool) -> void:
	# The base enables every target together; only the current district may act.
	for index in _switches.size():
		var cabinet := _switches[index]
		(cabinet.get_node(^"Dwell") as DwellTarget).enabled = enabled and index == _current_district
		point_at(cabinet.get_node(^"Highlight") as Highlightable, enabled and index == _current_district)


func _on_switch(index: int) -> void:
	if not is_input_enabled() or index != _current_district:
		return
	_point_current(false)
	_set_district_lamps(index, false)
	AudioManager.play_sfx(&"lights_off")
	feedback().emit_energy(false)
	_current_district += 1
	complete_objective()
	if state == State.ACTIVE:
		_point_current(true)


func _on_success() -> void:
	_announce_night()
	if _day_night == null or not is_inside_tree():
		return
	get_tree().create_timer(maxf(0.0, night_delay)).timeout.connect(_bring_night_in)


func _announce_night() -> void:
	var key := NarrationTexts.key_for(night_audio)
	if not key.is_empty() and LocalizationManager.has(key):
		instruct(LocalizationManager.text(key), night_audio)


func _bring_night_in() -> void:
	if _day_night != null:
		_day_night.set_night(true)


func _on_night_changed(is_night: bool) -> void:
	_set_lamps(is_night)
	feedback().emit_energy(is_night)


func _set_lamps(on: bool) -> void:
	for path in lamp_rows:
		var row := get_node_or_null(path) as ModelRow
		if row == null:
			continue
		for lamp in row.get_copies():
			_set_lamp(lamp, on)


func _set_district_lamps(index: int, on: bool) -> void:
	for path in lamp_rows:
		var row := get_node_or_null(path) as ModelRow
		if row == null:
			continue
		for lamp in row.get_copies():
			if _nearest_district(lamp.global_position.x) == index:
				_set_lamp(lamp, on)


func _nearest_district(world_x: float) -> int:
	var closest := 0
	var distance := INF
	for index in _switches.size():
		var current := absf(world_x - _switches[index].global_position.x)
		if current < distance:
			distance = current
			closest = index
	return closest


func _set_lamp(lamp: Node3D, on: bool) -> void:
	lamp.get_node(^"Head").visible = on
	lamp.get_node(^"Glow").visible = on


func _point_current(on: bool) -> void:
	if _current_district >= _switches.size():
		return
	var cabinet := _switches[_current_district]
	(cabinet.get_node(^"Dwell") as DwellTarget).enabled = on
	point_at(cabinet.get_node(^"Highlight") as Highlightable, on)
