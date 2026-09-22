## The narration id -> localization key map.
##
## AudioManager plays a recorded file when one is there, and otherwise speaks
## the words for the id's key, pulled from LocalizationManager (and so from
## `locales/<locale>.json`, with English behind every key). Dropping a
## recorded `assets/audio/narration/<id>.ogg` in later silences the TTS for
## that id with no code change, because the file always wins.
##
## The spoken words and the words on screen are the same words by
## construction: everything that narrates an id also shows the text for the
## key this table maps it to. tests/test_audio.gd fails if an id referenced
## anywhere in code, scenes or data is missing from the table, if a table
## entry is referenced nowhere, or if a mapped key stops following the
## `gameplay.<site>.<id>.<kind>` / `calibration.<edge>.prompt` conventions the
## screens read.
##
## The source of truth for the words themselves is `locales/en.json`.
class_name NarrationTexts
extends RefCounted

## Narration id -> localization key.
const KEYS: Dictionary = {
	# Calibration, mirroring ui/calibration_ui.gd STEPS.
	&"calibrate_left": "calibration.left.prompt",
	&"calibrate_right": "calibration.right.prompt",
	&"calibrate_up": "calibration.up.prompt",
	&"calibrate_down": "calibration.down.prompt",

	# Minigame instructions and completions, mirroring data/minigames/*.tres.
	&"instruction_hydro_blockage": "gameplay.hydro.hydro_blockage.instruction",
	&"completion_hydro_blockage": "gameplay.hydro.hydro_blockage.completion",
	&"instruction_solar_alignment": "gameplay.solar.solar_alignment.instruction",
	&"completion_solar_alignment": "gameplay.solar.solar_alignment.completion",
	&"instruction_solar_clouds": "gameplay.solar.solar_clouds.instruction",
	&"completion_solar_clouds": "gameplay.solar.solar_clouds.completion",
	&"instruction_solar_clouds_battery": "gameplay.battery.solar_clouds_battery.instruction",
	&"completion_solar_clouds_battery": "gameplay.battery.solar_clouds_battery.completion",
	&"instruction_battery_storage": "gameplay.battery.battery_storage.instruction",
	&"completion_battery_storage": "gameplay.battery.battery_storage.completion",
	&"instruction_battery_give_back": "gameplay.battery.battery_storage.give_back",
	&"instruction_wind_alignment": "gameplay.wind.wind_alignment.instruction",
	&"completion_wind_alignment": "gameplay.wind.wind_alignment.completion",
	&"instruction_wind_obstruction": "gameplay.wind.wind_obstruction.instruction",
	&"completion_wind_obstruction": "gameplay.wind.wind_obstruction.completion",
	&"instruction_smart_lighting": "gameplay.smart_city.smart_lighting.instruction",
	&"instruction_smart_lighting_night": "gameplay.smart_city.smart_lighting.night",
	&"completion_smart_lighting": "gameplay.smart_city.smart_lighting.completion",

	# End of session, shown in writing on the completion screen as its title.
	&"session_complete": "completion.session_complete",

	# The menu and the pause overlay, mirroring ui/main_menu.gd and
	# ui/pause_overlay.gd.
	&"menu_welcome": "ui.menu.welcome",
	&"pause_opened": "ui.pause.title",
}


## The localization key behind a narration id, or "" when the id has none.
static func key_for(id: StringName) -> String:
	return str(KEYS.get(id, ""))


## The words for an id and the locale that served them: `{"text", "locale"}`.
## Empty when the id has no key, or the key has no words in any locale —
## which AudioManager then logs once and skips, as for a missing recording.
static func line_for(id: StringName) -> Dictionary:
	var key := key_for(id)
	if key.is_empty():
		return {}
	var found: Dictionary = LocalizationManager.lookup(key)
	if str(found.get("locale", "")).is_empty():
		return {}
	return found


## The sentence for an id, or "" when the id has no words.
static func text_for(id: StringName) -> String:
	return str(line_for(id).get("text", ""))
