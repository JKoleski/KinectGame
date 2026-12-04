## Estado da partida: fase atual, progresso, item no scanner e contagem de erros.
##
## Não há derrota nem cronômetro: o jogador tenta quantas vezes precisar.
## A 1ª falha em um item só dá feedback leve; da 2ª em diante o EcoBot diz
## qual é a lixeira correta (texto + voz + destaque visual).
class_name EcoSessionState
extends RefCounted

var current_phase_index: int = 0
var recycled_count: int = 0
var target_count: int = 5
var active_bins: Array = []
var current_item: Dictionary = {}
var mistakes_on_current_item: int = 0


## Recomeça o jogo pela fase 0.
func start_new_game() -> void:
	start_phase(0)


## Carrega a fase, zera o progresso e sorteia o primeiro item.
func start_phase(phase_index: int) -> void:
	var config: Dictionary = EcoTrashCatalog.get_phase_config(phase_index)
	current_phase_index = int(config["index"])
	target_count = int(config["target_count"])
	var bins: Array = config["bins"]
	active_bins = bins.duplicate()
	recycled_count = 0
	mistakes_on_current_item = 0
	current_item = EcoTrashCatalog.pick_random_item(active_bins)


## Zera os erros e sorteia um novo item, evitando repetir o imediatamente anterior.
func advance_to_next_item() -> Dictionary:
	var previous_id: StringName = &""
	if current_item.has("id"):
		previous_id = StringName(str(current_item["id"]))
	mistakes_on_current_item = 0
	current_item = EcoTrashCatalog.pick_random_item(active_bins, previous_id)
	return current_item


## Avalia a lixeira escolhida contra o item atual e devolve o resultado.
func register_attempt(chosen_bin_type: int) -> Dictionary:
	if current_item.is_empty():
		push_warning("EcoSessionState: register_attempt sem item atual.")
		return {
			"correct": false,
			"mistake_count": mistakes_on_current_item,
			"correct_bin_type": -1,
			"feedback_message": "",
			"spoken_hint": "",
			"hint_audio": &"",
		}

	var correct_bin_type: int = int(current_item["bin_type"])

	if chosen_bin_type == correct_bin_type:
		recycled_count += 1
		var item_localized: Dictionary = EcoTrashCatalog.localize_item(current_item)
		var success_fmt: String = EcoTrashCatalog.tr_key("ui.ecobot.feedback_correct")
		return {
			"correct": true,
			"mistake_count": 0,
			"recycled_count": recycled_count,
			"target_count": target_count,
			"phase_completed": recycled_count >= target_count,
			"is_last_phase": current_phase_index >= EcoTrashCatalog.get_phase_count() - 1,
			"feedback_message": success_fmt % str(item_localized["name"]),
			"spoken_hint": "",
			"hint_audio": &"",
		}

	mistakes_on_current_item += 1
	var feedback_message: String = EcoTrashCatalog.tr_key("ui.ecobot.feedback_mistake_1")
	var spoken_hint: String = feedback_message
	var hint_audio: StringName = &"ecobot_feedback_mistake_1"
	if mistakes_on_current_item >= 2:
		var correct_bin: Dictionary = EcoTrashCatalog.get_bin_info(correct_bin_type)
		feedback_message = EcoTrashCatalog.tr_key(str(correct_bin["hint_key"]))
		spoken_hint = feedback_message
		hint_audio = StringName(str(correct_bin.get("hint_audio", "")))

	return {
		"correct": false,
		"mistake_count": mistakes_on_current_item,
		"correct_bin_type": correct_bin_type,
		"feedback_message": feedback_message,
		"spoken_hint": spoken_hint,
		"hint_audio": hint_audio,
	}
