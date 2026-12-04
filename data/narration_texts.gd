## The narration id -> localization key map: the module's ids from
## UTFKctHost.NARRATION_KEYS, plus any the game adds or overrides here.
## tests/test_audio.gd checks that every referenced id is mapped and every entry is used.
class_name NarrationTexts
extends RefCounted

## Narration id -> localization key for the game's own ids and module overrides; key_for() falls back to UTFKctHost.NARRATION_KEYS.
const KEYS: Dictionary = {
	&"salvar_descartar_phase_1_description": "ui.salvar_e_descartar.phase_1_description",
	&"salvar_descartar_phase_2_description": "ui.salvar_e_descartar.phase_2_description",
	&"salvar_descartar_phase_3_description": "ui.salvar_e_descartar.phase_3_description",
	&"salvar_descartar_phase_1_hint": "ui.salvar_e_descartar.phase_1_hint",
	&"salvar_descartar_phase_2_hint": "ui.salvar_e_descartar.phase_2_hint",
	&"salvar_descartar_phase_3_hint": "ui.salvar_e_descartar.phase_3_hint",
	&"ecobot_phase_complete": "ui.ecobot.phase_complete_speech",
	&"ecobot_game_victory": "ui.ecobot.victory_title",
	&"ecobot_feedback_mistake_1": "ui.ecobot.feedback_mistake_1",
	&"ecobot_hint_plastic": "ui.ecobot.hint_plastic",
	&"ecobot_hint_paper": "ui.ecobot.hint_paper",
	&"ecobot_hint_metal": "ui.ecobot.hint_metal",
	&"ecobot_hint_glass": "ui.ecobot.hint_glass",
	&"ecobot_item_pet_bottle": "ui.ecobot.item_pet_bottle_name",
	&"ecobot_item_plastic_bag": "ui.ecobot.item_plastic_bag_name",
	&"ecobot_item_plastic_cup": "ui.ecobot.item_plastic_cup_name",
	&"ecobot_item_cardboard_box": "ui.ecobot.item_cardboard_box_name",
	&"ecobot_item_old_newspaper": "ui.ecobot.item_old_newspaper_name",
	&"ecobot_item_notebook_sheet": "ui.ecobot.item_notebook_sheet_name",
	&"ecobot_item_soda_can": "ui.ecobot.item_soda_can_name",
	&"ecobot_item_corn_can": "ui.ecobot.item_corn_can_name",
	&"ecobot_item_metal_lid": "ui.ecobot.item_metal_lid_name",
	&"ecobot_item_jam_jar": "ui.ecobot.item_jam_jar_name",
	&"ecobot_item_glass_bottle": "ui.ecobot.item_glass_bottle_name",
	&"ecobot_item_glass_cup": "ui.ecobot.item_glass_cup_name",
}


## The localization key behind a narration id, or "" when the id has none.
static func key_for(id: StringName) -> String:
	if KEYS.has(id):
		return str(KEYS[id])
	return UTFKctHost.narration_key(id)


## Every narration id with its key: the module's, then the game's on top.
static func all_keys() -> Dictionary:
	var keys := UTFKctHost.NARRATION_KEYS.duplicate()
	keys.merge(KEYS, true)
	return keys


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
