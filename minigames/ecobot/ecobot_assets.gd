## Acesso seguro às imagens do jogo (ícones, expressões do EcoBot e cenários).
##
## Toda leitura passa por [method load_texture], que confere ResourceLoader.exists()
## antes de carregar. Se uma imagem não existir (ou ainda não tiver sido importada
## pelo editor), devolve null e quem chama usa o visual de texto como reserva.
class_name EcoUiAssets
extends RefCounted

const ECOBOT_TEXTURES: Dictionary = {
	&"neutral": "res://assets/ecobot/ecobot/ecobot_neutral.png",
	&"happy": "res://assets/ecobot/ecobot/ecobot_happy.png",
	&"hint": "res://assets/ecobot/ecobot/ecobot_hint.png",
}

const MENU_BACKGROUND: String = "res://assets/ecobot/backgrounds/bg_main_menu.png"

## Índice = índice da fase em EcoTrashCatalog.PHASES.
const PHASE_BACKGROUNDS: Array[String] = [
	"res://assets/ecobot/backgrounds/bg_phase_1_village.png",
	"res://assets/ecobot/backgrounds/bg_phase_2_commercial.png",
	"res://assets/ecobot/backgrounds/bg_phase_3_smart_hub.png",
]

## path -> Texture2D. Só guarda carregamentos que deram certo.
static var _cache: Dictionary = {}


## A textura em [param path], ou null se o caminho for vazio ou o recurso não existir.
static func load_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _cache.has(path):
		return _cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var texture: Texture2D = load(path) as Texture2D
	if texture != null:
		_cache[path] = texture
	return texture


## Rosto do EcoBot para [param mood] (&"neutral", &"happy" ou &"hint").
## Humores desconhecidos usam o neutro.
static func ecobot_texture(mood: StringName) -> Texture2D:
	var path: String = str(ECOBOT_TEXTURES.get(mood, ECOBOT_TEXTURES[&"neutral"]))
	return load_texture(path)


static func menu_background() -> Texture2D:
	return load_texture(MENU_BACKGROUND)


## Cenário da fase [param phase_index] (limitado ao intervalo válido).
static func phase_background(phase_index: int) -> Texture2D:
	var safe_index: int = clampi(phase_index, 0, PHASE_BACKGROUNDS.size() - 1)
	return load_texture(PHASE_BACKGROUNDS[safe_index])


## Pré-carrega todas as texturas de fases, lixeiras, EcoBot e itens na inicialização
## para evitar leitura de disco síncrona durante a transição entre fases.
static func preload_all() -> void:
	load_texture(MENU_BACKGROUND)
	for bg_path: String in PHASE_BACKGROUNDS:
		load_texture(bg_path)
	for mood_key: Variant in ECOBOT_TEXTURES:
		load_texture(str(ECOBOT_TEXTURES[mood_key]))
	for bin_key: Variant in EcoTrashCatalog.BINS:
		var bin_info: Dictionary = EcoTrashCatalog.BINS[bin_key] as Dictionary
		load_texture(str(bin_info.get("icon_path", "")))
	for item_info: Dictionary in EcoTrashCatalog.ITEMS:
		load_texture(str(item_info.get("icon_path", "")))
