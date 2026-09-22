## Drives the fixed session and holds what the player has been through.
##
## The session is a data array, not a graph the player navigates. Nobody chooses
## anything from a menu: finishing one activity opens the next.
##
## This is deliberately the thin version. It owns the script, the completion
## record, the star rule and the summary, and it asks SceneManager to open
## things. World wiring, energy totals from real producers and camera moves
## belong to the world layer and are not faked here.
extends Node

signal city_energy_changed(value: float)
signal minigame_started(id: StringName)
signal minigame_completed(id: StringName)
signal site_restored(site_id: StringName)
signal session_complete(summary: Dictionary)

## The scripted session from docs/ARCHITECTURE.md. Step 0 is calibration and the
## last step is the completion screen, so neither appears here. "concept" is an
## id, not a sentence: the completion screen reads its words from
## completion.concepts.<id> in the locale files.
const SESSION: Array[Dictionary] = [
	{
		"id": &"hydro_blockage",
		"site": &"hydro",
		"concept": &"flowing_water_turns_turbines",
	},
	{
		"id": &"solar_alignment",
		"site": &"solar",
		"concept": &"panels_facing_the_sun_make_power",
	},
	{
		"id": &"solar_clouds",
		"site": &"solar",
		"concept": &"clouds_cut_solar_output",
	},
	{
		"id": &"battery_storage",
		"site": &"battery",
		"concept": &"surplus_power_can_be_stored",
	},
	{
		"id": &"solar_clouds_battery",
		"site": &"solar",
		"concept": &"storage_covers_the_gap",
	},
	{
		"id": &"wind_alignment",
		"site": &"wind",
		"concept": &"turbines_face_the_wind",
	},
	{
		"id": &"wind_obstruction",
		"site": &"wind",
		"concept": &"maintenance_keeps_generation_up",
	},
	{
		"id": &"smart_lighting",
		"site": &"smart_city",
		"concept": &"automation_avoids_waste",
	},
]

## Index into SESSION of the step being played. -1 before the session starts.
var _step: int = -1
var _completed: Array[StringName] = []
var _restored_sites: Dictionary = {}
var _city_energy: float = 0.0
var _running: bool = false
## Which day of the run this is. Day one is the scripted introduction; every
## day after adds more to do and a fresh wind. It exists so that finishing the
## session is the start of something rather than the end of the game.
var _day: int = 1
## Minigame id -> how well the player did it, 0..1. The activities that have a
## notion of quality report it; the ones that do not count as 1.0, because a
## swipe cleared is a swipe cleared. Never a measurement of the body: how
## near the aim came to the target, not how fast or how precisely it moved.
var _qualities: Dictionary = {}


## Day one, from the top. The menu's Play and the calibration hand-off both
## land here.
func start_session() -> void:
	start_day(1)


## A specific day, from the top. Days beyond the first ask a little more of
## the player: more debris, more clouds, wind from further round.
func start_day(day: int) -> void:
	_day = maxi(1, day)
	_step = -1
	_completed.clear()
	_restored_sites.clear()
	_qualities.clear()
	_running = true
	_set_city_energy(0.0)
	advance()


## The next day of the same run, offered by the completion screen.
func start_next_day() -> void:
	start_day(_day + 1)


## The player left for the menu. Nothing is judged and nothing is kept
## running; the next Play starts day one fresh.
func abandon_session() -> void:
	_running = false


## Opens the next scripted step, or finishes the session when the script runs out.
func advance() -> void:
	if not _running:
		return
	_step += 1
	if _step >= SESSION.size():
		_finish_session()
		return
	var id := _current_id()
	minigame_started.emit(id)
	SceneManager.open_minigame(id)


## A minigame reports itself done. Recording is idempotent, so a controller that
## reports twice cannot inflate the summary.
func notify_minigame_completed(id: StringName) -> void:
	if String(id).is_empty():
		return
	if not _completed.has(id):
		_completed.append(id)
		var site := _site_for(id)
		if not String(site).is_empty() and not _restored_sites.has(site):
			_restored_sites[site] = true
			site_restored.emit(site)
	minigame_completed.emit(id)
	_recompute_city_energy()
	advance()


func get_completed() -> Array:
	return _completed.duplicate()


func get_city_energy() -> float:
	return _city_energy


## An activity reports how well it went, 0..1. The first report wins, so a
## controller that reports twice cannot inflate the average. Activities that
## report nothing are recorded as 1.0 when they complete.
func report_quality(id: StringName, quality: float) -> void:
	if String(id).is_empty() or _qualities.has(id):
		return
	_qualities[id] = clampf(quality, 0.0, 1.0)


## The mean quality over the completed activities, with every unreported one
## counting as 1.0. One decimal place, so the average cannot twitch.
func get_average_quality() -> float:
	if _completed.is_empty():
		return 1.0
	var total := 0.0
	for id: StringName in _completed:
		total += float(_qualities.get(id, 1.0))
	var mean := total / float(_completed.size())
	return roundf(mean * 10.0) / 10.0


## Which day of the run is playing. Activities read this to scale what they
## ask for; nothing else needs to know.
func get_current_day() -> int:
	return _day


## Stars measure two things the player controls, and neither is their body:
## how far through the session they went, and how well the city ended up
## running. Quality is about aim, never about speed: how near the turbines
## ended up pointing into the wind, not how quickly anyone moved.
func get_stars() -> int:
	var done := _completed.size()
	var quality := get_average_quality()
	return 1 + int(done >= 3 and quality >= 0.75) + int(done >= 6 and quality >= 0.92)


func get_summary() -> Dictionary:
	var sites: Dictionary = {}
	var concepts: Array[String] = []
	for entry: Dictionary in SESSION:
		var site := entry["site"] as StringName
		var id := entry["id"] as StringName
		var done := _completed.has(id)
		if not sites.has(site):
			sites[site] = done
		elif done:
			sites[site] = true
		if done:
			var concept := str(entry["concept"])
			if not concepts.has(concept):
				concepts.append(concept)
	return {
		"sites": sites,
		"concepts": concepts,
		"stars": get_stars(),
		"completed": _completed.duplicate(),
		"total_steps": SESSION.size(),
		"day": _day,
	}


func is_running() -> bool:
	return _running


func get_current_minigame() -> StringName:
	return _current_id()


func get_current_site() -> StringName:
	if _step < 0 or _step >= SESSION.size():
		return &""
	return SESSION[_step]["site"] as StringName


## The list of steps, for a world scene that wants to lay out its sites.
func get_session_script() -> Array[Dictionary]:
	return SESSION.duplicate()


func _current_id() -> StringName:
	if _step < 0 or _step >= SESSION.size():
		return &""
	return SESSION[_step]["id"] as StringName


func _site_for(id: StringName) -> StringName:
	for entry: Dictionary in SESSION:
		if entry["id"] == id:
			return entry["site"] as StringName
	return &""


## A placeholder until the world layer registers real producers. It rises as the
## session progresses so the city visibly comes back to life, and the world layer
## overrides it with actual generation totals through [method set_city_energy].
func _recompute_city_energy() -> void:
	if SESSION.is_empty():
		return
	_set_city_energy(float(_completed.size()) / float(SESSION.size()))


## The energy network calls this once it exists.
func set_city_energy(value: float) -> void:
	_set_city_energy(value)


func _set_city_energy(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if is_equal_approx(clamped, _city_energy):
		return
	_city_energy = clamped
	city_energy_changed.emit(_city_energy)


func _finish_session() -> void:
	_running = false
	_step = SESSION.size()
	SaveManager.record_reached_day(_day)
	var summary := get_summary()
	session_complete.emit(summary)
	SceneManager.open_completion()
