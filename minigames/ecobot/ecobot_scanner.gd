## Painel superior do EcoBot: avatar e progresso, resíduo atual e balão de fala.
##
## O mostrador central usa um fundo neutro escuro e nenhuma cor de lixeira, para
## não entregar a resposta antes da hora. Os dados recebidos antes do _ready()
## são guardados e aplicados quando o visual estiver pronto.
##
## O resíduo e o rosto do EcoBot são ilustrações (EcoUiAssets). Se uma imagem não
## existir, o painel volta ao texto: o shape_hint do item e o rosto ASCII.
class_name EcoBotScanner
extends PanelContainer

const MOOD_NEUTRAL: StringName = &"neutral"
const MOOD_HAPPY: StringName = &"happy"
const MOOD_HINT: StringName = &"hint"

const MOOD_FACES: Dictionary = {
	&"neutral": "[ ^ _ ^ ]",
	&"happy": "[ * O * ]",
	&"hint": "[ o _ o ]",
}

## Tom suave do balão; a expressão do rosto também muda, então a cor nunca é a única pista.
const MOOD_BUBBLE_COLORS: Dictionary = {
	&"neutral": Color("#FFFFFF"),
	&"happy": Color("#E8F5E9"),
	&"hint": Color("#FFF8E1"),
}

const COLOR_PANEL: Color = Color("#102A43")
const COLOR_PANEL_BORDER: Color = Color("#4FC3F7")
const COLOR_VISOR_BG: Color = Color("#06201A")
const COLOR_VISOR_TEXT: Color = Color("#69F0AE")
const COLOR_SCANNER_BG: Color = Color("#263238")
const COLOR_SCANNER_BORDER: Color = Color("#B0BEC5")
const COLOR_SCANNER_FOCUS: Color = Color("#FFD54F")
const COLOR_SCANNER_CARRIED: Color = Color("#4FC3F7")
const COLOR_SCANNER_CAPTION: Color = Color("#B0BEC5")
const COLOR_SCANNER_SHAPE: Color = Color("#80DEEA")
const COLOR_CHARGE_TRACK: Color = Color("#37474F")
const COLOR_CHARGE_FILL: Color = Color("#FFD54F")
const COLOR_BUBBLE_BORDER: Color = Color("#14213A")
const COLOR_BUBBLE_TEXT: Color = Color("#14213A")
const COLOR_TEXT: Color = Color("#FFFFFF")

const MIN_HEIGHT: float = 400.0
const PICKUP_EDGE_FORGIVENESS: float = 24.0
const ITEM_ICON_SIZE: Vector2 = Vector2(190, 190)
const FACE_SIZE: Vector2 = Vector2(140, 140)

const FONT_SIZE_FACE: int = 54
const FONT_SIZE_PHASE_TITLE: int = 28
const FONT_SIZE_BATTERY: int = 26
const FONT_SIZE_CAPTION: int = 26
const FONT_SIZE_ITEM_NAME: int = 48
const FONT_SIZE_SHAPE: int = 40
const FONT_SIZE_BUBBLE: int = 34

var _built: bool = false

var _phase_title: String = ""
var _recycled: int = 0
var _target: int = 1
var _item: Dictionary = {}
var _message: String = ""
var _mood: StringName = MOOD_NEUTRAL
var _pickup_progress: float = 0.0
var _pickup_focused: bool = false
var _item_carried: bool = false
var _attention_pulse: float = 0.0

var _face_rect: TextureRect = null
var _face_label: Label = null
var _phase_title_label: Label = null
var _progress_bar: ProgressBar = null
var _battery_label: Label = null
var _scanner_column: PanelContainer = null
var _scanner_style: StyleBoxFlat = null
var _pickup_overlay: Control = null
var _caption_label: Label = null
var _item_icon: TextureRect = null
var _item_name_label: Label = null
var _shape_label: Label = null
var _bubble_panel: PanelContainer = null
var _bubble_style: StyleBoxFlat = null
var _bubble_label: Label = null


func _init() -> void:
	custom_minimum_size = Vector2(0, MIN_HEIGHT)


func _ready() -> void:
	set_process(true)
	_build_layout()
	_refresh_phase()
	_refresh_item()
	_refresh_scanner_state()
	_refresh_message()


func _process(delta: float) -> void:
	if _attention_pulse <= 0.0:
		return
	_attention_pulse = maxf(0.0, _attention_pulse - delta)
	if _built:
		_refresh_scanner_state()


## Título da fase e progresso da "Bateria da Cidade".
func set_phase_info(phase_title: String, recycled: int, target: int) -> void:
	_phase_title = phase_title
	_target = maxi(target, 1)
	_recycled = clampi(recycled, 0, _target)
	if _built:
		_refresh_phase()


## Mostra o resíduo atual (nome e formato). Dicionário vazio limpa o mostrador.
func show_item(item: Dictionary) -> void:
	_item = item
	_item_carried = false
	_pickup_progress = 0.0
	_pickup_focused = false
	_attention_pulse = 0.0
	if _built:
		_refresh_item()
		_refresh_scanner_state()


## Fala do EcoBot no balão. [param mood]: &"neutral", &"happy" ou &"hint".
func show_message(text: String, mood: StringName = &"neutral") -> void:
	_message = text
	_mood = mood if MOOD_FACES.has(mood) else MOOD_NEUTRAL
	if _built:
		_refresh_message()


## Área global onde a mão pode segurar brevemente para pegar o resíduo.
func get_pickup_global_rect() -> Rect2:
	if not _built or _scanner_column == null or _item.is_empty():
		return Rect2()
	return _scanner_column.get_global_rect().grow(PICKUP_EDGE_FORGIVENESS)


## Centro global do ícone do resíduo no scanner (destino quando o item volta).
func get_item_icon_global_center() -> Vector2:
	if _built and _item_icon != null and _item_icon.size != Vector2.ZERO:
		return _item_icon.get_global_rect().get_center()
	if _built and _scanner_column != null:
		return _scanner_column.get_global_rect().get_center()
	return get_global_rect().get_center()


## Atualiza o foco e a barra de progresso ao pegar o resíduo no scanner.
func set_pickup_progress(progress: float, focused: bool) -> void:
	_pickup_progress = clampf(progress, 0.0, 1.0)
	_pickup_focused = focused
	if focused:
		_attention_pulse = 0.0
	if _built:
		_refresh_scanner_state()


## Indica visualmente se o resíduo já está na mão do jogador sendo arrastado.
func set_item_carried(carried: bool) -> void:
	_item_carried = carried
	if carried:
		_pickup_progress = 0.0
		_pickup_focused = false
		_attention_pulse = 0.0
	if _built:
		_refresh_scanner_state()


func is_item_carried() -> bool:
	return _item_carried


## Destaca suavemente o mostrador central para lembrar o jogador de pegar o item primeiro.
func flash_pickup_attention() -> void:
	_attention_pulse = 0.9
	if _built:
		_refresh_scanner_state()


# --- Construção do layout ---------------------------------------------------------


func _build_layout() -> void:
	add_theme_stylebox_override(&"panel", _make_box(COLOR_PANEL, COLOR_PANEL_BORDER, 6, 28, 20.0))

	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Columns"
	row.add_theme_constant_override(&"separation", 24)
	add_child(row)

	row.add_child(_build_left_column())
	row.add_child(_build_center_column())
	row.add_child(_build_right_column())
	_built = true


func _build_left_column() -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "AvatarColumn"
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.0
	column.add_theme_constant_override(&"separation", 8)

	var visor: PanelContainer = PanelContainer.new()
	visor.name = "Visor"
	visor.custom_minimum_size = Vector2(0, FACE_SIZE.y + 16.0)
	visor.add_theme_stylebox_override(&"panel", _make_box(COLOR_VISOR_BG, COLOR_VISOR_TEXT, 4, 18, 8.0))
	column.add_child(visor)

	_face_rect = _make_icon_rect(FACE_SIZE)
	_face_rect.name = "FaceRect"
	_face_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_face_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	visor.add_child(_face_rect)

	# Reserva em texto, usada só se a imagem do EcoBot não existir.
	_face_label = _make_label("", FONT_SIZE_FACE, COLOR_VISOR_TEXT)
	_face_label.name = "FaceLabel"
	_face_label.visible = false
	visor.add_child(_face_label)

	_phase_title_label = _make_label("", FONT_SIZE_PHASE_TITLE, COLOR_TEXT)
	_phase_title_label.name = "PhaseTitleLabel"
	_phase_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_phase_title_label.custom_minimum_size = Vector2(200, 0)
	column.add_child(_phase_title_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.name = "BatteryBar"
	_progress_bar.custom_minimum_size = Vector2(0, 30)
	_progress_bar.show_percentage = false
	_progress_bar.min_value = 0.0
	_progress_bar.add_theme_stylebox_override(&"background", _make_box(Color("#37474F"), COLOR_SCANNER_BORDER, 2, 10, 0.0))
	_progress_bar.add_theme_stylebox_override(&"fill", _make_box(COLOR_VISOR_TEXT, COLOR_VISOR_TEXT, 0, 10, 0.0))
	column.add_child(_progress_bar)

	_battery_label = _make_label("", FONT_SIZE_BATTERY, COLOR_TEXT)
	_battery_label.name = "BatteryLabel"
	column.add_child(_battery_label)
	return column


func _build_center_column() -> PanelContainer:
	_scanner_style = _make_box(COLOR_SCANNER_BG, COLOR_SCANNER_BORDER, 4, 20, 16.0)
	_scanner_column = PanelContainer.new()
	_scanner_column.name = "ScannerColumn"
	_scanner_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scanner_column.size_flags_stretch_ratio = 1.1
	_scanner_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scanner_column.add_theme_stylebox_override(&"panel", _scanner_style)

	var box: VBoxContainer = VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 10)
	_scanner_column.add_child(box)

	var caption_text: String = EcoTrashCatalog.tr_key("ui.ecobot.scanner_caption")
	_caption_label = _make_label(caption_text, FONT_SIZE_CAPTION, COLOR_SCANNER_CAPTION)
	_caption_label.name = "CaptionLabel"
	box.add_child(_caption_label)

	_item_icon = _make_icon_rect(ITEM_ICON_SIZE)
	_item_icon.name = "ItemIcon"
	_item_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_item_icon)

	_item_name_label = _make_label("", FONT_SIZE_ITEM_NAME, COLOR_TEXT)
	_item_name_label.name = "ItemNameLabel"
	_item_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_item_name_label.custom_minimum_size = Vector2(200, 0)
	box.add_child(_item_name_label)

	# Reserva em texto, usada só se a imagem do resíduo não existir.
	_shape_label = _make_label("", FONT_SIZE_SHAPE, COLOR_SCANNER_SHAPE)
	_shape_label.name = "ShapeHintLabel"
	_shape_label.visible = false
	box.add_child(_shape_label)

	_pickup_overlay = Control.new()
	_pickup_overlay.name = "PickupOverlay"
	_pickup_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pickup_overlay.draw.connect(_on_pickup_overlay_draw)
	_scanner_column.add_child(_pickup_overlay)
	return _scanner_column


func _build_right_column() -> PanelContainer:
	_bubble_style = _make_box(MOOD_BUBBLE_COLORS[MOOD_NEUTRAL] as Color, COLOR_BUBBLE_BORDER, 6, 32, 20.0)

	_bubble_panel = PanelContainer.new()
	_bubble_panel.name = "SpeechBubble"
	_bubble_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bubble_panel.size_flags_stretch_ratio = 1.3
	_bubble_panel.add_theme_stylebox_override(&"panel", _bubble_style)

	_bubble_label = _make_label("", FONT_SIZE_BUBBLE, COLOR_BUBBLE_TEXT)
	_bubble_label.name = "BubbleLabel"
	_bubble_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_label.custom_minimum_size = Vector2(240, 0)
	_bubble_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bubble_panel.add_child(_bubble_label)
	return _bubble_panel


# --- Atualização ------------------------------------------------------------------


func _refresh_phase() -> void:
	_refresh_scanner_state()
	_phase_title_label.text = _phase_title
	_progress_bar.max_value = float(_target)
	_progress_bar.value = float(_recycled)
	var battery_fmt: String = EcoTrashCatalog.tr_key("ui.ecobot.city_battery")
	_battery_label.text = battery_fmt % [_recycled, _target]


func _refresh_item() -> void:
	if _item.is_empty():
		_item_name_label.text = "..."
		_item_icon.texture = null
		_shape_label.text = ""
		_shape_label.visible = false
		return
	var localized: Dictionary = EcoTrashCatalog.localize_item(_item)
	_item_name_label.text = str(localized.get("name", "")).to_upper()
	var icon: Texture2D = EcoUiAssets.load_texture(str(localized.get("icon_path", "")))
	_item_icon.texture = icon
	# Sem imagem, o formato volta a aparecer em texto grande.
	_shape_label.text = str(localized.get("shape_hint", ""))
	_shape_label.visible = icon == null


func _refresh_scanner_state() -> void:
	if _caption_label != null:
		if _item_carried:
			_caption_label.text = EcoTrashCatalog.tr_key("ui.ecobot.scanner_carrying_caption")
			_caption_label.add_theme_color_override(&"font_color", COLOR_SCANNER_SHAPE)
		else:
			_caption_label.text = EcoTrashCatalog.tr_key("ui.ecobot.scanner_caption")
			_caption_label.add_theme_color_override(&"font_color", COLOR_SCANNER_CAPTION)

	if _scanner_style != null:
		if _pickup_focused or _attention_pulse > 0.0:
			_scanner_style.border_color = COLOR_SCANNER_FOCUS
		elif _item_carried:
			_scanner_style.border_color = COLOR_SCANNER_CARRIED
		else:
			_scanner_style.border_color = COLOR_SCANNER_BORDER

	if _item_icon != null:
		_item_icon.modulate = Color(1.0, 1.0, 1.0, 0.22) if _item_carried else Color.WHITE
	if _shape_label != null:
		_shape_label.modulate = Color(1.0, 1.0, 1.0, 0.22) if _item_carried else Color.WHITE
	if _item_name_label != null:
		_item_name_label.modulate = Color(1.0, 1.0, 1.0, 0.58) if _item_carried else Color.WHITE

	if _scanner_column != null:
		_scanner_column.queue_redraw()
	if _pickup_overlay != null:
		_pickup_overlay.queue_redraw()


func _on_pickup_overlay_draw() -> void:
	if _pickup_overlay == null:
		return
	var rect: Rect2 = Rect2(Vector2.ZERO, _pickup_overlay.size)
	if _pickup_focused or _attention_pulse > 0.0:
		_pickup_overlay.draw_rect(rect.grow(8.0), COLOR_SCANNER_FOCUS, false, 6.0)
	if _pickup_progress > 0.0:
		var inset: float = 16.0
		var track_w: float = maxf(0.0, rect.size.x - inset * 2.0)
		var track: Rect2 = Rect2(inset, rect.size.y - 6.0, track_w, 12.0)
		_pickup_overlay.draw_rect(track, COLOR_CHARGE_TRACK)
		var fill: Rect2 = track
		fill.size.x = track.size.x * clampf(_pickup_progress, 0.0, 1.0)
		_pickup_overlay.draw_rect(fill, COLOR_CHARGE_FILL)


func _refresh_message() -> void:
	_bubble_label.text = _message
	var face: Texture2D = EcoUiAssets.ecobot_texture(_mood)
	_face_rect.texture = face
	_face_label.text = str(MOOD_FACES[_mood])
	_face_label.visible = face == null
	_bubble_style.bg_color = MOOD_BUBBLE_COLORS[_mood] as Color


# --- Utilitários ------------------------------------------------------------------


func _make_box(bg: Color, border: Color, border_width: int, radius: int, margin: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(margin)
	return box


## Imagem de tamanho fixo que nunca captura o mouse e mantém a proporção.
func _make_icon_rect(icon_size: Vector2) -> TextureRect:
	var rect: TextureRect = TextureRect.new()
	rect.custom_minimum_size = icon_size
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	return label
