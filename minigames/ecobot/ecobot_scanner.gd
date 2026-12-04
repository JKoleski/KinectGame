## Topo enxuto do EcoBot: barra horizontal (robô pequeno + barra de progresso)
## no topo e o cartão do resíduo atual centralizado logo abaixo para pegar e
## arrastar até a lixeira, sem balão de texto para ampliar a área de jogo.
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

const COLOR_PANEL: Color = Color("#102A43")
const COLOR_PANEL_BORDER: Color = Color("#4FC3F7")
const COLOR_VISOR_BG: Color = Color("#06201A")
const COLOR_VISOR_TEXT: Color = Color("#69F0AE")
const COLOR_SCANNER_BG: Color = Color("#263238")
const COLOR_SCANNER_BORDER: Color = Color("#B0BEC5")
const COLOR_SCANNER_FOCUS: Color = Color("#FFD54F")
const COLOR_SCANNER_CARRIED: Color = Color("#4FC3F7")
const COLOR_SCANNER_SHAPE: Color = Color("#80DEEA")
const COLOR_CHARGE_TRACK: Color = Color("#37474F")
const COLOR_CHARGE_FILL: Color = Color("#FFD54F")
const COLOR_TEXT: Color = Color("#FFFFFF")

const MIN_HEIGHT: float = 124.0
const PICKUP_EDGE_FORGIVENESS: float = 38.0
const PICKUP_CARD_MIN_SIZE: Vector2 = Vector2(300, 206)
const ITEM_ICON_SIZE: Vector2 = Vector2(128, 128)
const FACE_SIZE: Vector2 = Vector2(76, 76)

const FONT_SIZE_FACE: int = 32
const FONT_SIZE_PHASE_TITLE: int = 28
const FONT_SIZE_BATTERY: int = 26
const FONT_SIZE_ITEM_NAME: int = 38
const FONT_SIZE_SHAPE: int = 34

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

var _header_bar: PanelContainer = null
var _face_rect: TextureRect = null
var _face_label: Label = null
var _phase_title_label: Label = null
var _progress_bar: ProgressBar = null
var _battery_label: Label = null
var _pickup_center: CenterContainer = null
var _scanner_column: PanelContainer = null
var _scanner_style: StyleBoxFlat = null
var _pickup_overlay: Control = null
var _item_icon: TextureRect = null
var _item_name_label: Label = null
var _shape_label: Label = null


func _init() -> void:
	custom_minimum_size = Vector2(0, MIN_HEIGHT)
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN


func _ready() -> void:
	set_process(true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_layout()
	_refresh_phase()
	_refresh_item()
	_refresh_scanner_state()
	_refresh_mood()


## Constrói (ou retorna) o cartão centralizado do resíduo para ser posicionado
## abaixo do TopBar na largura total da tela.
func build_pickup_section() -> CenterContainer:
	if _pickup_center != null and is_instance_valid(_pickup_center):
		return _pickup_center
	_pickup_center = CenterContainer.new()
	_pickup_center.name = "PickupCenter"
	_pickup_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pickup_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pickup_center.add_child(_build_center_pickup_card())
	_refresh_item()
	_refresh_scanner_state()
	return _pickup_center


func _process(delta: float) -> void:
	if _attention_pulse <= 0.0:
		return
	_attention_pulse = maxf(0.0, _attention_pulse - delta)
	if _built:
		_refresh_scanner_state()


## Título da fase e progresso da "Bateria da Cidade" na barra horizontal.
func set_phase_info(phase_title: String, recycled: int, target: int) -> void:
	_phase_title = phase_title
	_target = maxi(target, 1)
	_recycled = clampi(recycled, 0, _target)
	if _built:
		_refresh_phase()


## Mostra o resíduo atual (ícone e nome curto). Dicionário vazio limpa o mostrador.
func show_item(item: Dictionary) -> void:
	_item = item
	_item_carried = false
	_pickup_progress = 0.0
	_pickup_focused = false
	_attention_pulse = 0.0
	if _built:
		_refresh_item()
		_refresh_scanner_state()


## Atualiza a expressão do robô na barra horizontal (sem balão de texto na tela).
func show_message(text: String, mood: StringName = &"neutral") -> void:
	_message = text
	_mood = mood if MOOD_FACES.has(mood) else MOOD_NEUTRAL
	if _built:
		_refresh_mood()


## Área global onde a mão pode tocar/segurar para pegar o resíduo.
func get_pickup_global_rect() -> Rect2:
	if _scanner_column == null or not is_instance_valid(_scanner_column) or _item.is_empty():
		return Rect2()
	return _scanner_column.get_global_rect().grow(PICKUP_EDGE_FORGIVENESS)


## Centro global do ícone do resíduo no scanner (destino quando o item volta).
func get_item_icon_global_center() -> Vector2:
	if _item_icon != null and is_instance_valid(_item_icon) and _item_icon.size != Vector2.ZERO:
		return _item_icon.get_global_rect().get_center()
	if _scanner_column != null and is_instance_valid(_scanner_column):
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
	add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	add_child(_build_horizontal_header())
	_built = true


func _build_horizontal_header() -> PanelContainer:
	_header_bar = PanelContainer.new()
	_header_bar.name = "HeaderBar"
	_header_bar.custom_minimum_size = Vector2(0, MIN_HEIGHT)
	_header_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_header_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_bar.add_theme_stylebox_override(&"panel", _make_box(COLOR_PANEL, COLOR_PANEL_BORDER, 5, 22, 12.0))

	var row: HBoxContainer = HBoxContainer.new()
	row.name = "HeaderRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 18)
	_header_bar.add_child(row)

	var visor: PanelContainer = PanelContainer.new()
	visor.name = "Visor"
	visor.custom_minimum_size = FACE_SIZE + Vector2(14.0, 14.0)
	visor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	visor.add_theme_stylebox_override(&"panel", _make_box(COLOR_VISOR_BG, COLOR_VISOR_TEXT, 3, 14, 6.0))
	row.add_child(visor)

	_face_rect = _make_icon_rect(FACE_SIZE)
	_face_rect.name = "FaceRect"
	_face_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_face_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	visor.add_child(_face_rect)

	_face_label = _make_label("", FONT_SIZE_FACE, COLOR_VISOR_TEXT)
	_face_label.name = "FaceLabel"
	_face_label.visible = false
	visor.add_child(_face_label)

	var progress_column: VBoxContainer = VBoxContainer.new()
	progress_column.name = "ProgressColumn"
	progress_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_column.alignment = BoxContainer.ALIGNMENT_CENTER
	progress_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress_column.add_theme_constant_override(&"separation", 6)
	row.add_child(progress_column)

	var info_row: HBoxContainer = HBoxContainer.new()
	info_row.name = "InfoRow"
	info_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_row.add_theme_constant_override(&"separation", 16)
	progress_column.add_child(info_row)

	_phase_title_label = _make_label("", FONT_SIZE_PHASE_TITLE, COLOR_TEXT)
	_phase_title_label.name = "PhaseTitleLabel"
	_phase_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_phase_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_row.add_child(_phase_title_label)

	_battery_label = _make_label("", FONT_SIZE_BATTERY, COLOR_TEXT)
	_battery_label.name = "BatteryLabel"
	_battery_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info_row.add_child(_battery_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.name = "BatteryBar"
	_progress_bar.custom_minimum_size = Vector2(0, 32)
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_bar.show_percentage = false
	_progress_bar.min_value = 0.0
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.add_theme_stylebox_override(&"background", _make_box(Color("#37474F"), COLOR_SCANNER_BORDER, 2, 10, 0.0))
	_progress_bar.add_theme_stylebox_override(&"fill", _make_box(COLOR_VISOR_TEXT, COLOR_VISOR_TEXT, 0, 10, 0.0))
	progress_column.add_child(_progress_bar)

	return _header_bar


func _build_center_pickup_card() -> PanelContainer:
	_scanner_style = _make_box(COLOR_SCANNER_BG, COLOR_SCANNER_BORDER, 4, 22, 14.0)
	_scanner_column = PanelContainer.new()
	_scanner_column.name = "ScannerColumn"
	_scanner_column.custom_minimum_size = PICKUP_CARD_MIN_SIZE
	_scanner_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scanner_column.add_theme_stylebox_override(&"panel", _scanner_style)

	var box: VBoxContainer = VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 6)
	_scanner_column.add_child(box)

	_item_icon = _make_icon_rect(ITEM_ICON_SIZE)
	_item_icon.name = "ItemIcon"
	_item_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(_item_icon)

	_item_name_label = _make_label("", FONT_SIZE_ITEM_NAME, COLOR_TEXT)
	_item_name_label.name = "ItemNameLabel"
	_item_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_item_name_label.custom_minimum_size = Vector2(220, 0)
	box.add_child(_item_name_label)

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


# --- Atualização ------------------------------------------------------------------


func _refresh_phase() -> void:
	_refresh_scanner_state()
	_phase_title_label.text = _phase_title
	_progress_bar.max_value = float(_target)
	_progress_bar.value = float(_recycled)
	var battery_fmt: String = EcoTrashCatalog.tr_key("ui.ecobot.city_battery")
	_battery_label.text = battery_fmt % [_recycled, _target]


func _refresh_item() -> void:
	if _item_name_label == null or _item_icon == null or _shape_label == null:
		return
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
	_shape_label.text = str(localized.get("shape_hint", ""))
	_shape_label.visible = icon == null


func _refresh_scanner_state() -> void:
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


func _refresh_mood() -> void:
	var face: Texture2D = EcoUiAssets.ecobot_texture(_mood)
	_face_rect.texture = face
	_face_label.text = str(MOOD_FACES[_mood])
	_face_label.visible = face == null


# --- Utilitários ------------------------------------------------------------------


func _make_box(bg: Color, border: Color, border_width: int, radius: int, margin: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(margin)
	return box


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
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", font_size)
	label.add_theme_color_override(&"font_color", color)
	return label
