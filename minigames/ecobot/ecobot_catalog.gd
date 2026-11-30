## Catálogo estático de lixeiras, itens de resíduo e fases do EcoBot.
##
## Não guarda estado: apenas dados constantes e funções estáticas de consulta.
## Todos os métodos devolvem cópias profundas, então quem chama pode alterar
## o resultado sem corromper as constantes.
class_name EcoTrashCatalog
extends RefCounted

enum BinType { PLASTIC = 0, PAPER = 1, METAL = 2, GLASS = 3 }

## BinType -> { id, name_key, color_label_key, color, tag_key, icon_path, ... }.
const BINS: Dictionary = {
	BinType.PLASTIC: {
		"id": &"bin_plastic",
		"name_key": "ui.ecobot.bin_plastic_name",
		"color_label_key": "ui.ecobot.bin_plastic_color",
		"color": Color("#E53935"),
		"tag_key": "ui.ecobot.bin_plastic_tag",
		"hint_key": "ui.ecobot.hint_plastic",
		"hint_audio": &"ecobot_hint_plastic",
		"icon_path": "res://assets/ecobot/bins/bin_plastic.png",
	},
	BinType.PAPER: {
		"id": &"bin_paper",
		"name_key": "ui.ecobot.bin_paper_name",
		"color_label_key": "ui.ecobot.bin_paper_color",
		"color": Color("#1E88E5"),
		"tag_key": "ui.ecobot.bin_paper_tag",
		"hint_key": "ui.ecobot.hint_paper",
		"hint_audio": &"ecobot_hint_paper",
		"icon_path": "res://assets/ecobot/bins/bin_paper.png",
	},
	BinType.METAL: {
		"id": &"bin_metal",
		"name_key": "ui.ecobot.bin_metal_name",
		"color_label_key": "ui.ecobot.bin_metal_color",
		"color": Color("#FDD835"),
		"tag_key": "ui.ecobot.bin_metal_tag",
		"hint_key": "ui.ecobot.hint_metal",
		"hint_audio": &"ecobot_hint_metal",
		"icon_path": "res://assets/ecobot/bins/bin_metal.png",
	},
	BinType.GLASS: {
		"id": &"bin_glass",
		"name_key": "ui.ecobot.bin_glass_name",
		"color_label_key": "ui.ecobot.bin_glass_color",
		"color": Color("#43A047"),
		"tag_key": "ui.ecobot.bin_glass_tag",
		"hint_key": "ui.ecobot.hint_glass",
		"hint_audio": &"ecobot_hint_glass",
		"icon_path": "res://assets/ecobot/bins/bin_glass.png",
	},
}

## Três itens por BinType. "icon_path" é a ilustração do resíduo; "shape_key" é
## o texto grande usado como reserva quando a imagem não existe.
const ITEMS: Array[Dictionary] = [
	# Plástico
	{
		"id": &"item_pet_bottle",
		"name_key": "ui.ecobot.item_pet_bottle_name",
		"bin_type": BinType.PLASTIC,
		"shape_key": "ui.ecobot.shape_bottle",
		"audio": &"ecobot_item_pet_bottle",
		"icon_path": "res://assets/ecobot/items/item_pet_bottle.png",
	},
	{
		"id": &"item_plastic_bag",
		"name_key": "ui.ecobot.item_plastic_bag_name",
		"bin_type": BinType.PLASTIC,
		"shape_key": "ui.ecobot.shape_bag",
		"audio": &"ecobot_item_plastic_bag",
		"icon_path": "res://assets/ecobot/items/item_plastic_bag.png",
	},
	{
		"id": &"item_plastic_cup",
		"name_key": "ui.ecobot.item_plastic_cup_name",
		"bin_type": BinType.PLASTIC,
		"shape_key": "ui.ecobot.shape_cup",
		"audio": &"ecobot_item_plastic_cup",
		"icon_path": "res://assets/ecobot/items/item_plastic_cup.png",
	},
	# Papel
	{
		"id": &"item_cardboard_box",
		"name_key": "ui.ecobot.item_cardboard_box_name",
		"bin_type": BinType.PAPER,
		"shape_key": "ui.ecobot.shape_box",
		"audio": &"ecobot_item_cardboard_box",
		"icon_path": "res://assets/ecobot/items/item_cardboard_box.png",
	},
	{
		"id": &"item_old_newspaper",
		"name_key": "ui.ecobot.item_old_newspaper_name",
		"bin_type": BinType.PAPER,
		"shape_key": "ui.ecobot.shape_newspaper",
		"audio": &"ecobot_item_old_newspaper",
		"icon_path": "res://assets/ecobot/items/item_old_newspaper.png",
	},
	{
		"id": &"item_notebook_sheet",
		"name_key": "ui.ecobot.item_notebook_sheet_name",
		"bin_type": BinType.PAPER,
		"shape_key": "ui.ecobot.shape_sheet",
		"audio": &"ecobot_item_notebook_sheet",
		"icon_path": "res://assets/ecobot/items/item_notebook_sheet.png",
	},
	# Metal
	{
		"id": &"item_soda_can",
		"name_key": "ui.ecobot.item_soda_can_name",
		"bin_type": BinType.METAL,
		"shape_key": "ui.ecobot.shape_can",
		"audio": &"ecobot_item_soda_can",
		"icon_path": "res://assets/ecobot/items/item_soda_can.png",
	},
	{
		"id": &"item_corn_can",
		"name_key": "ui.ecobot.item_corn_can_name",
		"bin_type": BinType.METAL,
		"shape_key": "ui.ecobot.shape_can",
		"audio": &"ecobot_item_corn_can",
		"icon_path": "res://assets/ecobot/items/item_corn_can.png",
	},
	{
		"id": &"item_metal_lid",
		"name_key": "ui.ecobot.item_metal_lid_name",
		"bin_type": BinType.METAL,
		"shape_key": "ui.ecobot.shape_lid",
		"audio": &"ecobot_item_metal_lid",
		"icon_path": "res://assets/ecobot/items/item_metal_lid.png",
	},
	# Vidro
	{
		"id": &"item_jam_jar",
		"name_key": "ui.ecobot.item_jam_jar_name",
		"bin_type": BinType.GLASS,
		"shape_key": "ui.ecobot.shape_jar",
		"audio": &"ecobot_item_jam_jar",
		"icon_path": "res://assets/ecobot/items/item_jam_jar.png",
	},
	{
		"id": &"item_glass_bottle",
		"name_key": "ui.ecobot.item_glass_bottle_name",
		"bin_type": BinType.GLASS,
		"shape_key": "ui.ecobot.shape_bottle",
		"audio": &"ecobot_item_glass_bottle",
		"icon_path": "res://assets/ecobot/items/item_glass_bottle.png",
	},
	{
		"id": &"item_glass_cup",
		"name_key": "ui.ecobot.item_glass_cup_name",
		"bin_type": BinType.GLASS,
		"shape_key": "ui.ecobot.shape_cup",
		"audio": &"ecobot_item_glass_cup",
		"icon_path": "res://assets/ecobot/items/item_glass_cup.png",
	},
]

## Fases progressivas: mais lixeiras e metas maiores a cada nível.
const PHASES: Array[Dictionary] = [
	{
		"index": 0,
		"title_key": "ui.ecobot.phase_1_title",
		"bins": [BinType.PLASTIC, BinType.PAPER],
		"target_count": 5,
	},
	{
		"index": 1,
		"title_key": "ui.ecobot.phase_2_title",
		"bins": [BinType.PLASTIC, BinType.PAPER, BinType.METAL],
		"target_count": 8,
	},
	{
		"index": 2,
		"title_key": "ui.ecobot.phase_3_title",
		"bins": [BinType.PLASTIC, BinType.PAPER, BinType.METAL, BinType.GLASS],
		"target_count": 12,
	},
]


static func tr_key(key: String) -> String:
	return LocalizationManager.text(key)


## Dados da lixeira de [param bin_type], ou um dicionário vazio se o tipo for desconhecido.
static func get_bin_info(bin_type: int) -> Dictionary:
	if not BINS.has(bin_type):
		push_warning("EcoTrashCatalog: tipo de lixeira desconhecido: %d" % bin_type)
		return {}
	var info: Dictionary = (BINS[bin_type] as Dictionary).duplicate(true)
	info["name"] = tr_key(str(info["name_key"]))
	info["tag"] = tr_key(str(info["tag_key"]))
	info["color_label"] = tr_key(str(info["color_label_key"]))
	return info


## Configuração da fase [param phase_index]. Índices fora do intervalo são
## limitados à primeira ou à última fase.
static func get_phase_config(phase_index: int) -> Dictionary:
	var safe_index: int = clampi(phase_index, 0, PHASES.size() - 1)
	var config: Dictionary = (PHASES[safe_index] as Dictionary).duplicate(true)
	config["title"] = tr_key(str(config["title_key"]))
	return config


static func get_phase_count() -> int:
	return PHASES.size()


static func localize_item(item: Dictionary) -> Dictionary:
	if item.is_empty():
		return {}
	var copy: Dictionary = item.duplicate(true)
	if copy.has("name_key"):
		copy["name"] = tr_key(str(copy["name_key"]))
	if copy.has("shape_key"):
		copy["shape_hint"] = tr_key(str(copy["shape_key"]))
	return copy


## Sorteia um item cujo tipo esteja em [param allowed_bins]. Evita repetir
## [param avoid_item_id] sempre que houver outra opção. Dicionário vazio se
## nenhum item for compatível.
static func pick_random_item(allowed_bins: Array, avoid_item_id: StringName = &"") -> Dictionary:
	var candidates: Array[Dictionary] = []
	for item: Dictionary in ITEMS:
		if allowed_bins.has(int(item["bin_type"])):
			candidates.append(item)
	if candidates.is_empty():
		return {}

	if avoid_item_id != &"" and candidates.size() > 1:
		var filtered: Array[Dictionary] = []
		for item: Dictionary in candidates:
			if StringName(str(item["id"])) != avoid_item_id:
				filtered.append(item)
		if not filtered.is_empty():
			candidates = filtered

	var picked: Dictionary = candidates[randi() % candidates.size()]
	return localize_item(picked)
