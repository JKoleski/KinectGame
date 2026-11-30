## Lixeira Inteligente: um alvo de Dwell grande que representa um tipo de lixeira.
##
## Todo o visual é construído em código no _ready(). Os filhos ficam atrás do
## desenho do próprio tile (show_behind_parent), então o anel de foco, a barra
## de carga do Dwell e o brilho de ativação do UTFKctDwellTile continuam visíveis
## por cima da lixeira. Por isso o fundo "panel" do tema é trocado por um estilo
## vazio e o texto fica sobre uma placa escura, com contraste alto em qualquer
## cor (inclusive o amarelo).
##
## Todos os filhos usam MOUSE_FILTER_IGNORE para nunca bloquear a detecção da mão.
class_name EcoSmartBinTile
extends UTFKctDwellTile

signal bin_selected(bin_type: int)

## Altura maior que a mínima de 380: o ícone da lixeira (130 px) mais a placa de
## texto e a faixa de dica precisam caber sem apertar a barra de carga do Dwell.
const TILE_SIZE: Vector2 = Vector2(340, 470)
const ICON_SIZE: Vector2 = Vector2(130, 130)
const COLOR_ICON_BACKING: Color = Color(1.0, 1.0, 1.0, 0.92)

const COLOR_PLATE: Color = Color("#14213A")
const COLOR_FRAME: Color = Color("#14213A")
const COLOR_TAG_TEXT: Color = Color("#CFD8DC")
const COLOR_TEXT: Color = Color("#FFFFFF")
const COLOR_HINT_TEXT: Color = Color("#FFEB3B")

const FONT_SIZE_TAG: int = 30
const FONT_SIZE_NAME: int = 44
const FONT_SIZE_COLOR_HINT: int = 28
const FONT_SIZE_HINT_BANNER: int = 36

const FRAME_WIDTH: int = 8
const HINT_BORDER_WIDTH: int = 20
const CORNER_RADIUS: int = 24

var bin_type: int = 0
## No modo de arrastar, a lixeira só carrega e confirma quando o jogador traz
## o resíduo até ela, sem disparar Dwell com a mão vazia.
var drop_mode: bool = true

var _bin_info: Dictionary = {}
var _built: bool = false
var _hint_active: bool = false
var _drop_elapsed: float = 0.0

var _visual_panel: PanelContainer = null
var _hint_banner: PanelContainer = null
var _hint_label: Label = null
var _hint_highlight: Panel = null
var _icon_backing: PanelContainer = null
var _icon_rect: TextureRect = null
var _tag_label: Label = null
var _name_label: Label = null
var _color_hint_label: Label = null
var _panel_style: StyleBoxFlat = null
var _highlight_style: StyleBoxFlat = null

var _anim_tween: Tween = null
var _shaking: bool = false
var _shake_base_x: float = 0.0


func _init() -> void:
	kind = Kind.CHOICE
	custom_minimum_size = TILE_SIZE


func _ready() -> void:
	super._ready()
	# Garante que se uma lixeira da nova fase nascer sob a mão do jogador (após
	# clicar em "Próxima Fase"), ela aguarde ARM_DELAY (0,35 s) e arme normalmente,
	# sem ficar travada em estado desarmado exigindo tirar e voltar a mão.
	set("_seen_outside", true)
	# O desenho do tile (foco, carga, brilho) passa a ser a única "moldura".
	add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	_build_visuals()
	activated.connect(_on_tile_activated)
	if _bin_info.is_empty():
		setup_bin(bin_type)
	else:
		_apply_bin_visuals()
	_apply_hint_state()


func _process(delta: float) -> void:
	if not drop_mode:
		super._process(delta)
		return
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()


func set_enabled(value: bool) -> void:
	super.set_enabled(value)
	if not value:
		reset_drop_hold()


## Retorna verdadeiro se um ponto em coordenadas globais de tela está sobre a lixeira.
func contains_screen_point(point: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	return get_global_rect().grow(EDGE_FORGIVENESS).has_point(point)


## Avança um quadro de confirmação de descarte quando o jogador segura o resíduo
## sobre esta lixeira. Retorna verdadeiro no instante em que o descarte é confirmado.
func step_drop_hold(is_over: bool, delta: float, hold_duration: float) -> bool:
	if not enabled or not is_visible_in_tree() or not is_over:
		reset_drop_hold()
		return false

	_armed = true
	if not _focused:
		_focused = true
		queue_redraw()
		focus_changed.emit(true)

	var duration: float = maxf(hold_duration, 0.05)
	_drop_elapsed += delta
	_set_charge(clampf(_drop_elapsed / duration, 0.0, 1.0))
	if _drop_elapsed >= duration:
		reset_drop_hold()
		if not UTFKctAccessibilityManager.is_reduced_motion():
			_flash = FLASH_TIME
			queue_redraw()
		UTFKctHost.play_sfx(&"confirm")
		bin_selected.emit(bin_type)
		return true
	return false


## Limpa o foco e a barra de confirmação de descarte.
func reset_drop_hold() -> void:
	var changed: bool = _focused or _charge > 0.0 or _armed
	_drop_elapsed = 0.0
	_armed = false
	if _focused:
		_focused = false
		focus_changed.emit(false)
	_set_charge(0.0)
	if changed:
		queue_redraw()


func get_drop_progress() -> float:
	return _charge


## Define o tipo de lixeira. Pode ser chamado antes ou depois de entrar na árvore.
func setup_bin(type: int) -> void:
	var info: Dictionary = EcoTrashCatalog.get_bin_info(type)
	if info.is_empty():
		return
	bin_type = type
	_bin_info = info
	target_id = StringName(str(info["id"]))
	if _built:
		_apply_bin_visuals()


## Tremida curta de erro. Com movimento reduzido, apenas escurece suavemente.
func play_error_shake() -> void:
	_stop_animation()
	if UTFKctAccessibilityManager.is_reduced_motion():
		_play_modulate_flash(Color(1.0, 1.0, 1.0, 0.55), 0.2, 0.3)
		return

	_shaking = true
	_shake_base_x = position.x
	_anim_tween = create_tween()
	var offsets: Array[float] = [-14.0, 14.0, -10.0, 10.0, -5.0, 0.0]
	for offset: float in offsets:
		_anim_tween.tween_property(self, "position:x", _shake_base_x + offset, 0.05)
	_anim_tween.tween_callback(_on_animation_finished)


## Pulso de acerto. Com movimento reduzido, apenas clareia suavemente.
func play_success_pulse() -> void:
	_stop_animation()
	if UTFKctAccessibilityManager.is_reduced_motion():
		_play_modulate_flash(Color(1.3, 1.3, 1.3, 1.0), 0.2, 0.3)
		return

	pivot_offset = size * 0.5
	_anim_tween = create_tween()
	_anim_tween.tween_property(self, "scale", Vector2(1.08, 1.08), 0.12) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(self, "scale", Vector2.ONE, 0.18) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_anim_tween.tween_callback(_on_animation_finished)


## Destaca esta lixeira como a correta (após o 2º erro): borda grossa clara
## e a etiqueta "--> AQUI! <--". Não depende só de cor nem de movimento.
func set_highlighted_hint(active: bool) -> void:
	_hint_active = active
	_apply_hint_state()


func _on_tile_activated() -> void:
	bin_selected.emit(bin_type)


# --- Construção do visual -------------------------------------------------------


func _build_visuals() -> void:
	_panel_style = StyleBoxFlat.new()
	_panel_style.border_color = COLOR_FRAME
	_panel_style.set_border_width_all(FRAME_WIDTH)
	_panel_style.set_corner_radius_all(CORNER_RADIUS)
	_panel_style.set_content_margin_all(18.0)

	_visual_panel = PanelContainer.new()
	_visual_panel.name = "BinPanel"
	_visual_panel.show_behind_parent = true
	_visual_panel.add_theme_stylebox_override(&"panel", _panel_style)
	add_child(_visual_panel)

	var content: VBoxContainer = VBoxContainer.new()
	content.name = "Content"
	content.add_theme_constant_override(&"separation", 8)
	_visual_panel.add_child(content)

	# Etiqueta "--> AQUI! <--": ocupa sempre o mesmo espaço, só muda a opacidade.
	var banner_style: StyleBoxFlat = _make_box(COLOR_PLATE, COLOR_HINT_TEXT, 4, 14, 6.0)
	_hint_banner = PanelContainer.new()
	_hint_banner.name = "HintBanner"
	_hint_banner.custom_minimum_size = Vector2(0, 56)
	_hint_banner.add_theme_stylebox_override(&"panel", banner_style)
	content.add_child(_hint_banner)
	var banner_text: String = EcoTrashCatalog.tr_key("ui.ecobot.here_banner")
	_hint_label = _make_label(banner_text, FONT_SIZE_HINT_BANNER, COLOR_HINT_TEXT)
	_hint_label.name = "HintLabel"
	_hint_banner.add_child(_hint_label)

	# Ícone da lixeira sobre um fundo claro, para não se perder na cor do cartão.
	_icon_backing = PanelContainer.new()
	_icon_backing.name = "IconBacking"
	_icon_backing.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_icon_backing.add_theme_stylebox_override(&"panel", _make_box(COLOR_ICON_BACKING, COLOR_PLATE, 3, 20, 6.0))
	content.add_child(_icon_backing)

	_icon_rect = TextureRect.new()
	_icon_rect.name = "BinIcon"
	_icon_rect.custom_minimum_size = ICON_SIZE
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_backing.add_child(_icon_rect)

	# Placa escura com o texto. A margem inferior reserva o espaço onde o
	# UTFKctDwellTile desenha a barra de carga do Dwell.
	var plate_style: StyleBoxFlat = _make_box(COLOR_PLATE, COLOR_PLATE, 0, 16, 12.0)
	plate_style.set_content_margin(SIDE_BOTTOM, 52.0)
	var plate: PanelContainer = PanelContainer.new()
	plate.name = "TextPlate"
	plate.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plate.add_theme_stylebox_override(&"panel", plate_style)
	content.add_child(plate)

	var texts: VBoxContainer = VBoxContainer.new()
	texts.name = "Texts"
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override(&"separation", 4)
	plate.add_child(texts)

	_tag_label = _make_label("", FONT_SIZE_TAG, COLOR_TAG_TEXT)
	_tag_label.name = "TagLabel"
	texts.add_child(_tag_label)

	_name_label = _make_label("", FONT_SIZE_NAME, COLOR_TEXT)
	_name_label.name = "NameLabel"
	texts.add_child(_name_label)

	_color_hint_label = _make_label("", FONT_SIZE_COLOR_HINT, COLOR_TEXT)
	_color_hint_label.name = "ColorHintLabel"
	texts.add_child(_color_hint_label)

	# Borda extra de destaque, desenhada sobre a lixeira (e sob o foco do tile).
	_highlight_style = StyleBoxFlat.new()
	_highlight_style.draw_center = false
	_highlight_style.set_border_width_all(HINT_BORDER_WIDTH)
	_highlight_style.set_corner_radius_all(CORNER_RADIUS)
	_hint_highlight = Panel.new()
	_hint_highlight.name = "HintHighlight"
	_hint_highlight.show_behind_parent = true
	_hint_highlight.visible = false
	_hint_highlight.add_theme_stylebox_override(&"panel", _highlight_style)
	add_child(_hint_highlight)

	for child: Node in get_children():
		_ignore_mouse(child)
	_built = true


func _apply_bin_visuals() -> void:
	_bin_info = EcoTrashCatalog.get_bin_info(bin_type)
	var bin_color: Color = _bin_info["color"] as Color
	_panel_style.bg_color = bin_color
	# Branco sobre as lixeiras escuras; preto sobre a clara (amarela).
	_highlight_style.border_color = Color.BLACK if bin_color.get_luminance() > 0.6 else Color.WHITE
	if _hint_label != null:
		_hint_label.text = EcoTrashCatalog.tr_key("ui.ecobot.here_banner")
	_tag_label.text = str(_bin_info["tag"])
	_name_label.text = str(_bin_info["name"]).to_upper()
	_color_hint_label.text = str(_bin_info["color_label"])
	# Sem a imagem, o cartão segue legível só com o texto.
	var icon: Texture2D = EcoUiAssets.load_texture(str(_bin_info.get("icon_path", "")))
	_icon_rect.texture = icon
	_icon_backing.visible = icon != null


func _apply_hint_state() -> void:
	if not _built:
		return
	_hint_banner.modulate.a = 1.0 if _hint_active else 0.0
	_hint_highlight.visible = _hint_active


# --- Animações ------------------------------------------------------------------


func _play_modulate_flash(peak: Color, in_time: float, out_time: float) -> void:
	_anim_tween = create_tween()
	_anim_tween.tween_property(self, "modulate", peak, in_time)
	_anim_tween.tween_property(self, "modulate", Color.WHITE, out_time)
	_anim_tween.tween_callback(_on_animation_finished)


## Interrompe a animação atual e devolve o tile ao estado de repouso.
func _stop_animation() -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	_anim_tween = null
	if _shaking:
		position.x = _shake_base_x
		_shaking = false
	scale = Vector2.ONE
	modulate = Color.WHITE


func _on_animation_finished() -> void:
	_shaking = false


# --- Utilitários ----------------------------------------------------------------


func _make_box(bg: Color, border: Color, border_width: int, radius: int, margin: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(margin)
	return box


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	return label


func _ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Node in node.get_children():
		_ignore_mouse(child)
