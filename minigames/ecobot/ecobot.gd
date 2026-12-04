## Cena raiz do minigame EcoBot: Cidade Inteligente (versão modular).
##
## Mantém exatamente a interface visual original do EcoBotKinect (EcoMainMenu,
## EcoGameplayScreen, EcoBotScanner, EcoSmartBinTile, EcoPauseModal e
## EcoPhaseTransitionModal), integrando-se aos autoloads modulares do projeto
## UTFPR Kinect (AudioManager, LocalizationManager, GameManager e SceneManager).
extends Control

const CursorScene: PackedScene = preload("res://addons/utfpr_kinect/ui/cursor.tscn")
## data/minigames.gd builds these keys from the id, and the localization suite only sees literals.
const HUB_TEXT_KEYS: PackedStringArray = ["ui.ecobot.title", "ui.ecobot.tagline"]

const COLOR_BACKGROUND: Color = Color("#0E1726")
## The shared theme words are dark for cream cards; these screens put words straight on dark art.
const COLOR_SCREEN_TEXT: Color = Color.WHITE

var _screen_container: Control = null

var _menu: EcoMainMenu = null
var _gameplay: EcoGameplayScreen = null


func _ready() -> void:
	if theme == null:
		theme = UTFKctSettings.ui_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The project default is nearest, which breaks up the scaled art.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	var background: ColorRect = ColorRect.new()
	background.name = "Background"
	background.color = COLOR_BACKGROUND
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_screen_container = Control.new()
	_screen_container.name = "ScreenContainer"
	_screen_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_screen_container)
	_screen_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var cursor: Node = CursorScene.instantiate()
	cursor.name = "SharedCursor"
	add_child(cursor)

	if not LocalizationManager.locale_changed.is_connected(_on_locale_changed):
		LocalizationManager.locale_changed.connect(_on_locale_changed)

	EcoUiAssets.preload_all()
	UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_SFX, _silence_sfx)
	show_main_menu()


func _exit_tree() -> void:
	UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_SFX, AudioManager.play_sfx)
	UTFKctInputManager.set_game_in_progress(false)
	if LocalizationManager.locale_changed.is_connected(_on_locale_changed):
		LocalizationManager.locale_changed.disconnect(_on_locale_changed)
	AudioManager.stop_instruction()


func _silence_sfx(_id: StringName) -> void:
	pass


func _input(event: InputEvent) -> void:
	# Scene _input runs before UTFKctInputManager's, so check the mouse is not ignored here.
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT \
			or UTFKctInputManager.is_mouse_ignored():
		return
	var tile: UTFKctDwellTile = _live_tile_at(_screen_container, click.position)
	if tile == null:
		if _gameplay != null and is_instance_valid(_gameplay) and _gameplay.pick_up_at_click(click.position):
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	if tile is EcoSmartBinTile and not _gameplay.is_carrying_item():
		return
	# Finishing as a hold does, so a hand left on the tile cannot fire it a second time.
	tile._armed = true
	tile._on_dwell_completed(tile.target_id)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.keycode == KEY_M:
			var settings: GameSettings = SaveManager.get_settings()
			settings.voice_instructions = not settings.voice_instructions
			SaveManager.save_settings(settings)
			get_viewport().set_input_as_handled()


func _on_locale_changed(_code: String) -> void:
	if _menu != null and is_instance_valid(_menu):
		_menu.refresh_locale()
	if _gameplay != null and is_instance_valid(_gameplay):
		_gameplay.refresh_locale()


# --- Navegação --------------------------------------------------------------------


func show_main_menu() -> void:
	_menu = EcoMainMenu.new()
	_menu.name = "MainMenu"
	_menu.play_requested.connect(start_gameplay)
	_menu.settings_requested.connect(SceneManager.open_settings)
	_menu.games_requested.connect(SceneManager.open_hub)
	_screen_container.add_child(_menu)


## Começa uma partida nova.
func start_gameplay() -> void:
	_free_menu()
	_gameplay = EcoGameplayScreen.new()
	_gameplay.name = "GameplayScreen"
	_gameplay.settings_requested.connect(SceneManager.open_settings)
	_gameplay.games_requested.connect(SceneManager.open_hub)
	_screen_container.add_child(_gameplay)
	_gameplay.start_game()


# --- Gerenciamento de telas -------------------------------------------------------


func _free_menu() -> void:
	if _menu == null:
		return
	_menu.set_menu_enabled(false)
	_screen_container.remove_child(_menu)
	_menu.queue_free()
	_menu = null


func _live_tile_at(node: Node, point: Vector2) -> UTFKctDwellTile:
	for child: Node in node.get_children():
		var tile: UTFKctDwellTile = child as UTFKctDwellTile
		if tile != null and tile.enabled and tile.is_visible_in_tree() and tile.get_global_rect().has_point(point):
			return tile
		var nested: UTFKctDwellTile = _live_tile_at(child, point)
		if nested != null:
			return nested
	return null


# ==============================================================================
# EcoMainMenu: Play over Settings and Games
# ==============================================================================
class EcoMainMenu extends Control:
	signal play_requested()
	signal settings_requested()
	signal games_requested()

	const TILE_SIZE: Vector2 = Vector2(620, 300)
	const GRID_SEPARATION: int = 40
	const TILE_FONT_SIZE: int = 52
	const COLOR_VEIL: Color = Color(0.055, 0.09, 0.149, 0.6)

	var _tiles: Array[UTFKctDwellTile] = []
	var _title_label: Label = null
	var _subtitle_label: Label = null
	var _play_tile: UTFKctDwellTile = null
	var _settings_tile: UTFKctDwellTile = null
	var _games_tile: UTFKctDwellTile = null

	func _ready() -> void:
		if theme == null:
			theme = UTFKctSettings.ui_theme()
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_layout()
		set_menu_enabled(true)

	func set_menu_enabled(active: bool) -> void:
		for tile: UTFKctDwellTile in _tiles:
			tile.set_enabled(active)

	func refresh_locale() -> void:
		if _title_label != null:
			_title_label.text = EcoTrashCatalog.tr_key("ui.ecobot.menu_title")
		if _subtitle_label != null:
			_subtitle_label.text = EcoTrashCatalog.tr_key("ui.ecobot.subtitle")
		if _play_tile != null:
			(_play_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.ecobot.menu_play")
		if _settings_tile != null:
			(_settings_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.minigame.settings").to_upper()
		if _games_tile != null:
			(_games_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.minigame.games").to_upper()

	func _build_background() -> void:
		var texture: Texture2D = EcoUiAssets.menu_background()
		if texture == null:
			return

		var picture: TextureRect = TextureRect.new()
		picture.name = "BackgroundImage"
		picture.texture = texture
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(picture)
		picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var veil: ColorRect = ColorRect.new()
		veil.name = "BackgroundVeil"
		veil.color = COLOR_VEIL
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(veil)
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _build_layout() -> void:
		_build_background()

		var margin: MarginContainer = MarginContainer.new()
		margin.name = "Margin"
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override(&"margin_left", 64)
		margin.add_theme_constant_override(&"margin_right", 64)
		margin.add_theme_constant_override(&"margin_top", 48)
		margin.add_theme_constant_override(&"margin_bottom", 48)
		add_child(margin)
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var root: VBoxContainer = VBoxContainer.new()
		root.name = "Root"
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_theme_constant_override(&"separation", 32)
		margin.add_child(root)

		_title_label = Label.new()
		_title_label.name = "TitleLabel"
		_title_label.text = EcoTrashCatalog.tr_key("ui.ecobot.menu_title")
		_title_label.theme_type_variation = &"HeadingLabel"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title_label.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_title_label)

		_subtitle_label = Label.new()
		_subtitle_label.name = "SubtitleLabel"
		_subtitle_label.text = EcoTrashCatalog.tr_key("ui.ecobot.subtitle")
		_subtitle_label.theme_type_variation = &"BodyLabel"
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_subtitle_label.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_subtitle_label)

		var center: CenterContainer = CenterContainer.new()
		center.name = "GridArea"
		center.size_flags_vertical = Control.SIZE_EXPAND_FILL
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(center)

		var grid: VBoxContainer = VBoxContainer.new()
		grid.name = "Grid"
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		grid.add_theme_constant_override(&"separation", GRID_SEPARATION)
		center.add_child(grid)

		_play_tile = _make_tile(&"menu_play", UTFKctDwellTile.Kind.PRIMARY, EcoTrashCatalog.tr_key("ui.ecobot.menu_play"), &"PrimaryLabel")
		_play_tile.activated.connect(_on_play_activated)
		_play_tile.custom_minimum_size.x = TILE_SIZE.x * 2.0 + GRID_SEPARATION
		grid.add_child(_play_tile)

		var row: HBoxContainer = HBoxContainer.new()
		row.name = "Row"
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", GRID_SEPARATION)
		grid.add_child(row)

		_settings_tile = _make_tile(&"menu_settings", UTFKctDwellTile.Kind.SETTING, EcoTrashCatalog.tr_key("ui.minigame.settings").to_upper(), &"TileTitleLabel")
		_settings_tile.activated.connect(_on_settings_activated)
		row.add_child(_settings_tile)

		_games_tile = _make_tile(&"menu_games", UTFKctDwellTile.Kind.NAV, EcoTrashCatalog.tr_key("ui.minigame.games").to_upper(), &"NavLabel")
		_games_tile.activated.connect(_on_games_activated)
		row.add_child(_games_tile)

	func _make_tile(id: StringName, tile_kind: UTFKctDwellTile.Kind, text: String, label_variation: StringName) -> UTFKctDwellTile:
		var tile: UTFKctDwellTile = UTFKctDwellTile.new()
		tile.name = "Tile_%s" % String(id)
		tile.target_id = id
		ExtendedTime.tag(tile, id)
		tile.kind = tile_kind
		tile.enabled = false
		tile.custom_minimum_size = TILE_SIZE

		var label: Label = Label.new()
		label.name = "Label"
		label.text = text
		label.theme_type_variation = label_variation
		label.add_theme_font_size_override(&"font_size", TILE_FONT_SIZE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(label)

		_tiles.append(tile)
		return tile

	func _on_play_activated() -> void:
		play_requested.emit()

	func _on_settings_activated() -> void:
		settings_requested.emit()

	func _on_games_activated() -> void:
		games_requested.emit()


# ==============================================================================
# EcoPauseModal: Modal de pausa em jogo
# ==============================================================================
class EcoPauseModal extends Control:
	signal resume_requested()
	signal settings_requested()
	signal games_requested()

	const TILE_SIZE: Vector2 = Vector2(420, 320)
	const TILE_FONT_SIZE: int = 44
	const COLOR_DIM: Color = Color(0.0, 0.0, 0.0, 0.72)

	var _tiles: Array[UTFKctDwellTile] = []
	var _title_label: Label = null
	var _resume_tile: UTFKctDwellTile = null
	var _settings_tile: UTFKctDwellTile = null
	var _games_tile: UTFKctDwellTile = null

	func _ready() -> void:
		if theme == null:
			theme = UTFKctSettings.ui_theme()
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_layout()
		set_modal_open(false)

	func set_modal_open(open: bool) -> void:
		visible = open
		for tile: UTFKctDwellTile in _tiles:
			if open:
				tile.set("_armed", false)
				tile.set("_seen_outside", true)
				tile.set("_age", 0.0)
				tile.call("_set_charge", 0.0)
			tile.set_enabled(open)

	func refresh_locale() -> void:
		if _title_label != null:
			_title_label.text = EcoTrashCatalog.tr_key("ui.ecobot.pause_title")
		if _resume_tile != null:
			(_resume_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.ecobot.pause_resume")
		if _settings_tile != null:
			(_settings_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.minigame.settings")
		if _games_tile != null:
			(_games_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.minigame.games")

	func _build_layout() -> void:
		var dim: ColorRect = ColorRect.new()
		dim.name = "Dim"
		dim.color = COLOR_DIM
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(dim)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var center: CenterContainer = CenterContainer.new()
		center.name = "Center"
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var column: VBoxContainer = VBoxContainer.new()
		column.name = "Column"
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override(&"separation", 56)
		center.add_child(column)

		_title_label = Label.new()
		_title_label.name = "TitleLabel"
		_title_label.text = EcoTrashCatalog.tr_key("ui.ecobot.pause_title")
		_title_label.theme_type_variation = &"HeadingLabel"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(_title_label)

		var row: HBoxContainer = HBoxContainer.new()
		row.name = "Buttons"
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", 40)
		column.add_child(row)

		_resume_tile = _make_tile(&"pause_resume", UTFKctDwellTile.Kind.PRIMARY, EcoTrashCatalog.tr_key("ui.ecobot.pause_resume"), &"PrimaryLabel")
		_resume_tile.activated.connect(_on_resume_activated)
		row.add_child(_resume_tile)

		_settings_tile = _make_tile(&"pause_settings", UTFKctDwellTile.Kind.SETTING, EcoTrashCatalog.tr_key("ui.minigame.settings"), &"TileTitleLabel")
		_settings_tile.activated.connect(_on_settings_activated)
		row.add_child(_settings_tile)

		_games_tile = _make_tile(&"pause_games", UTFKctDwellTile.Kind.NAV, EcoTrashCatalog.tr_key("ui.minigame.games"), &"NavLabel")
		_games_tile.activated.connect(_on_games_activated)
		row.add_child(_games_tile)

	func _make_tile(id: StringName, tile_kind: UTFKctDwellTile.Kind, text: String, label_variation: StringName) -> UTFKctDwellTile:
		var tile: UTFKctDwellTile = UTFKctDwellTile.new()
		tile.name = "Tile_%s" % String(id)
		tile.target_id = id
		ExtendedTime.tag(tile, id)
		tile.kind = tile_kind
		tile.enabled = false
		tile.custom_minimum_size = TILE_SIZE

		var label: Label = Label.new()
		label.name = "Label"
		label.text = text
		label.theme_type_variation = label_variation
		label.add_theme_font_size_override(&"font_size", TILE_FONT_SIZE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(label)

		_tiles.append(tile)
		return tile

	func _on_resume_activated() -> void:
		resume_requested.emit()

	func _on_settings_activated() -> void:
		settings_requested.emit()

	func _on_games_activated() -> void:
		games_requested.emit()


# ==============================================================================
# EcoPhaseTransitionModal: Modal de comemoração ao concluir fase ou vencer o jogo
# ==============================================================================
class EcoPhaseTransitionModal extends Control:
	signal next_phase_requested()
	signal replay_game_requested()
	signal games_requested()

	const TILE_SIZE: Vector2 = Vector2(460, 300)
	const FACE_SIZE: Vector2 = Vector2(220, 220)
	const TILE_FONT_SIZE: int = 44
	const COLOR_DIM: Color = Color(0.0, 0.0, 0.0, 0.78)
	const COLOR_FACE: Color = Color("#69F0AE")

	var _tiles: Array[UTFKctDwellTile] = []
	var _is_final_phase: bool = false
	var _phase_index: int = 0

	var _title_label: Label = null
	var _subtitle_label: Label = null
	var _primary_label: Label = null
	var _games_tile: UTFKctDwellTile = null

	func _ready() -> void:
		if theme == null:
			theme = UTFKctSettings.ui_theme()
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_layout()
		close_modal()

	func open_for_phase(phase_index: int, is_final_phase: bool) -> void:
		_phase_index = phase_index
		_is_final_phase = is_final_phase
		_refresh_texts()
		visible = true
		for tile: UTFKctDwellTile in _tiles:
			tile.set("_armed", false)
			# The hand that dropped the last item is still over a bin, right where these tiles appear.
			tile.set("_seen_outside", false)
			tile.set("_age", 0.0)
			tile.call("_set_charge", 0.0)
			tile.set_enabled(true)

	func close_modal() -> void:
		visible = false
		for tile: UTFKctDwellTile in _tiles:
			tile.set_enabled(false)

	func refresh_locale() -> void:
		_refresh_texts()
		if _games_tile != null:
			(_games_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.minigame.games")

	func _refresh_texts() -> void:
		if _title_label == null or _subtitle_label == null or _primary_label == null:
			return
		if _is_final_phase:
			_title_label.text = EcoTrashCatalog.tr_key("ui.ecobot.victory_title")
			_subtitle_label.text = EcoTrashCatalog.tr_key("ui.ecobot.victory_subtitle")
			_primary_label.text = EcoTrashCatalog.tr_key("ui.ecobot.play_again")
		else:
			var fmt: String = EcoTrashCatalog.tr_key("ui.ecobot.phase_complete_title")
			_title_label.text = fmt % (_phase_index + 1)
			_subtitle_label.text = EcoTrashCatalog.tr_key("ui.ecobot.phase_complete_subtitle")
			_primary_label.text = EcoTrashCatalog.tr_key("ui.ecobot.next_phase")

	func _build_layout() -> void:
		var dim: ColorRect = ColorRect.new()
		dim.name = "Dim"
		dim.color = COLOR_DIM
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(dim)
		dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var center: CenterContainer = CenterContainer.new()
		center.name = "Center"
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var column: VBoxContainer = VBoxContainer.new()
		column.name = "Column"
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override(&"separation", 36)
		center.add_child(column)

		var happy_face: Texture2D = EcoUiAssets.ecobot_texture(&"happy")
		var face_rect: TextureRect = TextureRect.new()
		face_rect.name = "FaceRect"
		face_rect.texture = happy_face
		face_rect.custom_minimum_size = FACE_SIZE
		face_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		face_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		face_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face_rect.visible = happy_face != null
		column.add_child(face_rect)

		var face: Label = Label.new()
		face.name = "FaceLabel"
		face.text = "[ * O * ]"
		face.add_theme_font_size_override(&"font_size", 84)
		face.add_theme_color_override(&"font_color", COLOR_FACE)
		face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.visible = happy_face == null
		column.add_child(face)

		_title_label = Label.new()
		_title_label.name = "TitleLabel"
		_title_label.theme_type_variation = &"HeadingLabel"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_title_label.custom_minimum_size = Vector2(1400, 0)
		_title_label.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(_title_label)

		_subtitle_label = Label.new()
		_subtitle_label.name = "SubtitleLabel"
		_subtitle_label.theme_type_variation = &"BodyLabel"
		_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_subtitle_label.custom_minimum_size = Vector2(1400, 0)
		_subtitle_label.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_subtitle_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(_subtitle_label)

		var row: HBoxContainer = HBoxContainer.new()
		row.name = "Buttons"
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", 48)
		column.add_child(row)

		var primary_tile: UTFKctDwellTile = _make_tile(&"phase_next", UTFKctDwellTile.Kind.PRIMARY, EcoTrashCatalog.tr_key("ui.ecobot.next_phase"), &"PrimaryLabel")
		primary_tile.activated.connect(_on_primary_activated)
		_primary_label = primary_tile.get_node(^"Label") as Label
		row.add_child(primary_tile)

		_games_tile = _make_tile(&"phase_games", UTFKctDwellTile.Kind.NAV, EcoTrashCatalog.tr_key("ui.minigame.games"), &"NavLabel")
		_games_tile.activated.connect(_on_games_activated)
		row.add_child(_games_tile)

	func _make_tile(id: StringName, tile_kind: UTFKctDwellTile.Kind, text: String, label_variation: StringName) -> UTFKctDwellTile:
		var tile: UTFKctDwellTile = UTFKctDwellTile.new()
		tile.name = "Tile_%s" % String(id)
		tile.target_id = id
		ExtendedTime.tag(tile, id)
		tile.kind = tile_kind
		tile.enabled = false
		tile.custom_minimum_size = TILE_SIZE

		var label: Label = Label.new()
		label.name = "Label"
		label.text = text
		label.theme_type_variation = label_variation
		label.add_theme_font_size_override(&"font_size", TILE_FONT_SIZE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(label)

		_tiles.append(tile)
		return tile

	func _on_primary_activated() -> void:
		if _is_final_phase:
			replay_game_requested.emit()
		else:
			next_phase_requested.emit()

	func _on_games_activated() -> void:
		games_requested.emit()


# ==============================================================================
# EcoPauseTile: Botão compacto de Pausa alinhado exatamente à barra horizontal
# ==============================================================================
class EcoPauseTile extends UTFKctDwellTile:
	const TILE_SIZE: Vector2 = Vector2(228, 124)
	const FONT_SIZE: int = 38
	const COLOR_BG: Color = Color("#102A43")
	const COLOR_BORDER: Color = Color("#4FC3F7")
	const COLOR_TEXT: Color = Color("#FFFFFF")

	func _init() -> void:
		name = "Tile_gameplay_pause"
		target_id = &"gameplay_pause"
		kind = Kind.NAV
		custom_minimum_size = TILE_SIZE
		size_flags_vertical = Control.SIZE_SHRINK_BEGIN

	func _ready() -> void:
		super._ready()
		# Mantém exatamente a altura da barra horizontal (124 px) em vez de MINIMUM_SIDE.
		custom_minimum_size = TILE_SIZE
		ExtendedTime.tag(self, target_id)

		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = COLOR_BG
		box.border_color = COLOR_BORDER
		box.set_border_width_all(5)
		box.set_corner_radius_all(22)
		box.set_content_margin_all(12.0)
		add_theme_stylebox_override(&"panel", box)

		var label: Label = Label.new()
		label.name = "Label"
		label.text = EcoTrashCatalog.tr_key("ui.ecobot.pause_button")
		label.theme_type_variation = &"NavLabel"
		label.add_theme_font_size_override(&"font_size", FONT_SIZE)
		label.add_theme_color_override(&"font_color", COLOR_TEXT)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)

	func _draw() -> void:
		var rect: Rect2 = Rect2(Vector2.ZERO, size)
		if _focused:
			var ring: StyleBox = get_theme_stylebox(&"focus" if _armed else &"waiting")
			if ring != null:
				draw_style_box(ring, rect)
		if _charge > 0.0:
			var inset: float = 20.0
			var track: Rect2 = Rect2(inset, size.y - 22.0, maxf(0.0, size.x - inset * 2.0), 10.0)
			draw_rect(track, get_theme_color(&"charge_track"))
			var fill: Rect2 = track
			fill.size.x = track.size.x * clampf(_charge, 0.0, 1.0)
			draw_rect(fill, get_theme_color(&"charge"))
		if _flash > 0.0:
			var glow: Color = Color(1, 1, 1, 0.35 * _flash / FLASH_TIME)
			draw_rect(rect.grow(-6.0), glow)


# ==============================================================================
# EcoGameplayScreen: Tela da partida de reciclagem (arrastar resíduo até a lixeira)
# ==============================================================================
class EcoGameplayScreen extends Control:
	signal settings_requested()
	signal games_requested()

	const NEXT_ITEM_DELAY: float = 0.9
	const PICKUP_HOLD_SECONDS: float = 0.0
	const DROP_HOLD_MIN_SECONDS: float = 0.35
	const DROP_HOLD_MAX_SECONDS: float = 0.65
	const DROP_DWELL_SCALE: float = 0.45
	const EMPTY_BIN_REMINDER_SECONDS: float = 0.45
	const RETURN_ANIM_SECONDS: float = 0.28

	const PAUSE_TILE_SIZE: Vector2 = Vector2(228, 124)
	const DRAGGED_CARD_SIZE: Vector2 = Vector2(148, 148)
	const DRAGGED_ICON_SIZE: Vector2 = Vector2(116, 116)
	const TILE_FONT_SIZE: int = 38
	const DRAGGED_SHAPE_FONT_SIZE: int = 26

	const COLOR_BACKGROUND: Color = Color("#0E1726")
	const COLOR_VEIL: Color = Color(0.055, 0.09, 0.149, 0.6)
	const COLOR_DRAG_BG: Color = Color(0.063, 0.165, 0.263, 0.95)
	const COLOR_DRAG_BORDER: Color = Color("#FFD54F")
	const COLOR_DRAG_SHAPE: Color = Color("#80DEEA")

	enum State { PLAYING, PAUSED, PHASE_END }

	var _session: EcoSessionState = null
	var _state: State = State.PLAYING
	var _built: bool = false
	var _bins_locked: bool = false

	var _carrying: bool = false
	var _carried_pointer: StringName = &""
	var _pickup_pointer: StringName = &""
	var _pickup_hold: float = 0.0
	var _empty_bin_hover_elapsed: float = 0.0
	var _return_tween: Tween = null
	## The item arrived while the game was paused, so its name is still to be read aloud.
	var _unspoken_item: bool = false

	var _scanner: EcoBotScanner = null
	var _background_image: TextureRect = null
	var _pause_tile: UTFKctDwellTile = null
	var _bins_container: HBoxContainer = null
	var _tracking_notice: Label = null
	var _dragged_card: PanelContainer = null
	var _dragged_icon: TextureRect = null
	var _dragged_shape_label: Label = null
	var _pause_modal: EcoPauseModal = null
	var _phase_modal: EcoPhaseTransitionModal = null
	var _next_item_timer: Timer = null

	## BinType (int) -> EcoSmartBinTile da fase atual.
	var _bin_tiles: Dictionary = {}

	func _ready() -> void:
		if theme == null:
			theme = UTFKctSettings.ui_theme()
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_build_layout()
		_built = true
		if _session != null:
			_load_current_phase()

	func _process(delta: float) -> void:
		if not _built:
			return
		var tracked: bool = UTFKctInputManager.is_player_tracked()
		_tracking_notice.modulate.a = 0.0 if tracked else 1.0

		if _state != State.PLAYING or _bins_locked or _session == null or _session.current_item.is_empty():
			if _pickup_hold > 0.0:
				_pickup_hold = 0.0
				_pickup_pointer = &""
				_scanner.set_pickup_progress(0.0, false)
			return

		if _return_tween != null and _return_tween.is_running():
			return

		if not _carrying:
			_process_scanner_pickup(delta)
		else:
			_process_active_carry(delta)


	func _unhandled_input(event: InputEvent) -> void:
		if not _built or not is_visible_in_tree() or not event.is_action_pressed(&"ui_cancel"):
			return
		match _state:
			State.PLAYING:
				_open_pause()
				get_viewport().set_input_as_handled()
			State.PAUSED:
				_close_pause()
				get_viewport().set_input_as_handled()

	func start_game() -> void:
		_session = EcoSessionState.new()
		_session.start_new_game()
		_state = State.PLAYING
		UTFKctInputManager.set_game_in_progress(true)
		if _built:
			_load_current_phase()

	func is_carrying_item() -> bool:
		return _carrying

	func get_drop_hold_duration() -> float:
		return clampf(
			UTFKctAccessibilityManager.get_dwell_duration() * DROP_DWELL_SCALE,
			DROP_HOLD_MIN_SECONDS,
			DROP_HOLD_MAX_SECONDS
		)

	## Cancela imediatamente qualquer transporte ativo, devolvendo o resíduo ao scanner.
	func cancel_active_carry() -> void:
		_return_item_to_scanner(false)

	## Passo da máquina de estados de captura no scanner (usado pelo _process e pelos testes).
	func step_pickup_at_point(
		screen_pos: Vector2,
		delta: float,
		pointer: StringName = &"right",
		pointing: bool = true
	) -> bool:
		if _state != State.PLAYING or _bins_locked or _carrying or _session == null or _session.current_item.is_empty():
			return false
		var pickup_rect: Rect2 = _scanner.get_pickup_global_rect()
		if not pickup_rect.has_point(screen_pos):
			_pickup_pointer = &""
			_pickup_hold = 0.0
			_scanner.set_pickup_progress(0.0, false)
			return false

		_empty_bin_hover_elapsed = 0.0
		if not pointing:
			_scanner.set_pickup_progress(0.0, true)
			return false

		if PICKUP_HOLD_SECONDS <= 0.0:
			_begin_carry(pointer, screen_pos)
			return true

		if pointer != _pickup_pointer:
			_pickup_pointer = pointer
			_pickup_hold = 0.0
		_pickup_hold += delta
		_scanner.set_pickup_progress(_pickup_hold / PICKUP_HOLD_SECONDS, true)
		if _pickup_hold >= PICKUP_HOLD_SECONDS:
			_begin_carry(pointer, screen_pos)
			return true
		return false

	## Passo da máquina de estados de transporte e descarte nas lixeiras (usado pelo _process e pelos testes).
	func step_carry_at_point(screen_pos: Vector2, delta: float, pointing: bool = true) -> bool:
		if _state != State.PLAYING or _bins_locked or not _carrying:
			return false
		_position_dragged_card(screen_pos)
		if not pointing:
			_reset_all_bin_drops()
			return false

		var target_tile: EcoSmartBinTile = _find_closest_bin_containing(screen_pos)
		for tile_value: Variant in _bin_tiles.values():
			var tile: EcoSmartBinTile = tile_value as EcoSmartBinTile
			if tile != target_tile:
				tile.reset_drop_hold()
		if target_tile != null:
			return target_tile.step_drop_hold(true, delta, get_drop_hold_duration())
		return false

	## Um clique no scanner pega o resíduo na hora, como um clique num botão o aciona.
	func pick_up_at_click(screen_pos: Vector2) -> bool:
		if _state != State.PLAYING or _bins_locked or _carrying or _session == null or _session.current_item.is_empty():
			return false
		if not _scanner.get_pickup_global_rect().has_point(screen_pos):
			return false
		_begin_carry(&"right", screen_pos)
		return true

	func refresh_locale() -> void:
		if not _built:
			return
		if _pause_tile != null:
			(_pause_tile.get_node(^"Label") as Label).text = EcoTrashCatalog.tr_key("ui.ecobot.pause_button")
		if _tracking_notice != null:
			_tracking_notice.text = EcoTrashCatalog.tr_key("ui.ecobot.tracking_notice")
		for tile_value: Variant in _bin_tiles.values():
			(tile_value as EcoSmartBinTile)._apply_bin_visuals()
		if _session != null:
			var was_carried: bool = _carrying
			_scanner.set_phase_info(_phase_title(), _session.recycled_count, _session.target_count)
			_scanner.show_item(_session.current_item)
			if was_carried:
				_scanner.set_item_carried(true)
				_refresh_dragged_card_visuals()
		if _pause_modal != null:
			_pause_modal.refresh_locale()
		if _phase_modal != null:
			_phase_modal.refresh_locale()

	func _process_scanner_pickup(delta: float) -> void:
		var pickup_rect: Rect2 = _scanner.get_pickup_global_rect()
		var candidate: StringName = _find_pointer_in_rect(pickup_rect, _pickup_pointer)
		if not String(candidate).is_empty():
			step_pickup_at_point(
				_pointer_screen_pos(candidate),
				delta,
				candidate,
				UTFKctInputManager.is_hand_pointing(candidate)
			)
			return

		_pickup_pointer = &""
		_pickup_hold = 0.0
		_scanner.set_pickup_progress(0.0, false)

		if _any_pointer_over_bins():
			_empty_bin_hover_elapsed += delta
			if _empty_bin_hover_elapsed >= EMPTY_BIN_REMINDER_SECONDS:
				_empty_bin_hover_elapsed = 0.0
				_scanner.flash_pickup_attention()
		else:
			_empty_bin_hover_elapsed = 0.0

	func _process_active_carry(delta: float) -> void:
		if UTFKctInputManager.is_hand_present(_carried_pointer):
			step_carry_at_point(
				_pointer_screen_pos(_carried_pointer),
				delta,
				UTFKctInputManager.is_hand_pointing(_carried_pointer)
			)
			return

		# Quando a mão que segurava sai da tela, o lixo NUNCA é solto: se outra mão
		# estiver presente, assume o transporte; senão o lixo permanece aguardando
		# na tela até a mão voltar.
		var alternate: StringName = _find_any_present_pointer()
		if not String(alternate).is_empty():
			_carried_pointer = alternate
			step_carry_at_point(
				_pointer_screen_pos(_carried_pointer),
				delta,
				UTFKctInputManager.is_hand_pointing(_carried_pointer)
			)
			return

		if UTFKctInputManager.is_hand_visible(_carried_pointer) \
				and not UTFKctInputManager.is_hand_resting(_carried_pointer):
			_position_dragged_card(_pointer_screen_pos(_carried_pointer))
		_reset_all_bin_drops()

	func _begin_carry(pointer: StringName, screen_pos: Vector2) -> void:
		_stop_return_tween()
		_carrying = true
		_carried_pointer = pointer
		_pickup_pointer = &""
		_pickup_hold = 0.0
		_empty_bin_hover_elapsed = 0.0
		_scanner.set_pickup_progress(0.0, false)
		_scanner.set_item_carried(true)
		_refresh_dragged_card_visuals()
		_position_dragged_card(screen_pos)
		_dragged_card.visible = true

	func _return_item_to_scanner(animate: bool, from_center: Vector2 = Vector2.ZERO) -> void:
		_stop_return_tween()
		_carrying = false
		_carried_pointer = &""
		_pickup_pointer = &""
		_pickup_hold = 0.0
		_empty_bin_hover_elapsed = 0.0
		_reset_all_bin_drops()
		if _scanner != null:
			_scanner.set_pickup_progress(0.0, false)

		if not animate or _dragged_card == null or _scanner == null \
				or not is_inside_tree() or UTFKctAccessibilityManager.is_reduced_motion():
			if _dragged_card != null:
				_dragged_card.visible = false
			if _scanner != null:
				_scanner.set_item_carried(false)
			return

		var start_center: Vector2 = from_center
		if start_center == Vector2.ZERO:
			start_center = _dragged_card.global_position + _dragged_card.size * 0.5
		_position_dragged_card(start_center)
		_dragged_card.visible = true
		var target_pos: Vector2 = _scanner.get_item_icon_global_center() - _dragged_card.size * 0.5
		_return_tween = create_tween()
		_return_tween.tween_property(_dragged_card, "global_position", target_pos, RETURN_ANIM_SECONDS) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_return_tween.tween_callback(_on_return_to_scanner_finished)

	func _on_return_to_scanner_finished() -> void:
		_return_tween = null
		if _dragged_card != null:
			_dragged_card.visible = false
		if _scanner != null and not _carrying:
			_scanner.set_item_carried(false)

	func _stop_return_tween() -> void:
		if _return_tween != null and _return_tween.is_valid():
			_return_tween.kill()
		_return_tween = null

	func _load_current_phase() -> void:
		_next_item_timer.stop()
		_bins_locked = false
		_return_item_to_scanner(false)
		_pause_modal.set_modal_open(false)
		_phase_modal.close_modal()

		_clear_bins()
		for bin_type_value: Variant in _session.active_bins:
			var bin_type: int = int(bin_type_value)
			var tile: EcoSmartBinTile = EcoSmartBinTile.new()
			tile.name = "Bin_%d" % bin_type
			tile.setup_bin(bin_type)
			tile.bin_selected.connect(_on_bin_selected)
			_bins_container.add_child(tile)
			_bin_tiles[bin_type] = tile

		_scanner.set_phase_info(_phase_title(), _session.recycled_count, _session.target_count)
		_scanner.show_item(_session.current_item)
		_scanner.show_message("", &"neutral")
		_apply_phase_background()
		_speak_current_item()
		set_gameplay_tiles_enabled(_state == State.PLAYING)

	func _on_bin_selected(chosen_bin_type: int) -> void:
		if _state != State.PLAYING or _bins_locked or not _carrying:
			return

		var drop_center: Vector2 = _dragged_card.global_position + _dragged_card.size * 0.5
		_carrying = false
		_carried_pointer = &""
		_reset_all_bin_drops()

		var result: Dictionary = _session.register_attempt(chosen_bin_type)
		var chosen_tile: EcoSmartBinTile = _bin_tiles.get(chosen_bin_type) as EcoSmartBinTile

		if bool(result["correct"]):
			_dragged_card.visible = false
			_scanner.show_item({})
			_handle_correct(result, chosen_tile)
		else:
			_return_item_to_scanner(true, drop_center)
			_handle_mistake(result, chosen_tile)

	func _handle_correct(result: Dictionary, chosen_tile: EcoSmartBinTile) -> void:
		_clear_hints()
		if chosen_tile != null:
			chosen_tile.play_success_pulse()
		_scanner.set_phase_info(_phase_title(), int(result["recycled_count"]), int(result["target_count"]))
		_scanner.show_message("", &"happy")

		if bool(result["phase_completed"]):
			var is_final: bool = bool(result["is_last_phase"])
			AudioManager.stop_instruction()
			if is_final:
				GameManager.finish_round(int(result["recycled_count"]), &"ecobot")
				UTFKctInputManager.set_game_in_progress(false)
				AudioManager.play_instruction(&"ecobot_game_victory")
			else:
				AudioManager.play_instruction(&"ecobot_phase_complete")
			_state = State.PHASE_END
			set_gameplay_tiles_enabled(false)
			_phase_modal.open_for_phase(_session.current_phase_index, is_final)
			return

		_bins_locked = true
		_next_item_timer.start()

	func _handle_mistake(result: Dictionary, chosen_tile: EcoSmartBinTile) -> void:
		if chosen_tile != null:
			chosen_tile.play_error_shake()

		if int(result["mistake_count"]) >= 2:
			_scanner.show_message("", &"hint")
			var correct_tile: EcoSmartBinTile = _bin_tiles.get(int(result["correct_bin_type"])) as EcoSmartBinTile
			if correct_tile != null:
				correct_tile.set_highlighted_hint(true)
		else:
			_scanner.show_message("", &"neutral")

		# Feedback de erro apenas por voz (sem texto na tela e sem efeito sonoro de erro).
		var hint_id: StringName = result.get("hint_audio", &"") as StringName
		if not String(hint_id).is_empty():
			AudioManager.stop_instruction()
			AudioManager.play_instruction(hint_id)

	func _on_next_item_timeout() -> void:
		_return_item_to_scanner(false)
		_session.advance_to_next_item()
		_scanner.show_item(_session.current_item)
		_scanner.show_message("", &"neutral")
		_bins_locked = false
		_unspoken_item = _state != State.PLAYING
		if not _unspoken_item:
			_speak_current_item()

	func set_gameplay_tiles_enabled(enabled: bool) -> void:
		if not enabled:
			_return_item_to_scanner(false)
		if _pause_tile != null:
			_pause_tile.set_enabled(enabled)
		_set_bins_enabled(enabled)

	func _open_pause() -> void:
		if _state != State.PLAYING:
			return
		_state = State.PAUSED
		set_gameplay_tiles_enabled(false)
		_pause_modal.set_modal_open(true)

	func _close_pause() -> void:
		_pause_modal.set_modal_open(false)
		_state = State.PLAYING
		set_gameplay_tiles_enabled(true)
		if _unspoken_item:
			_unspoken_item = false
			_speak_current_item()

	func _on_next_phase_requested() -> void:
		_state = State.PLAYING
		_session.start_phase(_session.current_phase_index + 1)
		_load_current_phase()

	func _on_replay_game_requested() -> void:
		_state = State.PLAYING
		UTFKctInputManager.set_game_in_progress(true)
		_session.start_new_game()
		_load_current_phase()

	func _build_layout() -> void:
		var background: ColorRect = ColorRect.new()
		background.name = "Background"
		background.color = COLOR_BACKGROUND
		background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(background)
		background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		_background_image = TextureRect.new()
		_background_image.name = "BackgroundImage"
		_background_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_background_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_background_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_background_image.visible = false
		add_child(_background_image)
		_background_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var veil: ColorRect = ColorRect.new()
		veil.name = "BackgroundVeil"
		veil.color = COLOR_VEIL
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_background_image.add_child(veil)
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var margin: MarginContainer = MarginContainer.new()
		margin.name = "Margin"
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override(&"margin_left", 32)
		margin.add_theme_constant_override(&"margin_right", 32)
		margin.add_theme_constant_override(&"margin_top", 24)
		margin.add_theme_constant_override(&"margin_bottom", 12)
		add_child(margin)
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

		var root: VBoxContainer = VBoxContainer.new()
		root.name = "Root"
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_theme_constant_override(&"separation", 14)
		margin.add_child(root)

		var top_bar: HBoxContainer = HBoxContainer.new()
		top_bar.name = "TopBar"
		top_bar.alignment = BoxContainer.ALIGNMENT_CENTER
		top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_bar.add_theme_constant_override(&"separation", 20)
		root.add_child(top_bar)

		_scanner = EcoBotScanner.new()
		_scanner.name = "Scanner"
		_scanner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scanner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		top_bar.add_child(_scanner)

		_pause_tile = _make_pause_tile()
		top_bar.add_child(_pause_tile)

		root.add_child(_scanner.build_pickup_section())

		_tracking_notice = Label.new()
		_tracking_notice.name = "TrackingNotice"
		_tracking_notice.text = EcoTrashCatalog.tr_key("ui.ecobot.tracking_notice")
		_tracking_notice.theme_type_variation = &"CaptionLabel"
		_tracking_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_tracking_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_tracking_notice.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_tracking_notice.custom_minimum_size = Vector2(0, 28)
		_tracking_notice.add_theme_color_override(&"font_color", COLOR_SCREEN_TEXT)
		_tracking_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(_tracking_notice)

		var center: CenterContainer = CenterContainer.new()
		center.name = "BinsArea"
		center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		center.size_flags_vertical = Control.SIZE_SHRINK_END
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(center)

		_bins_container = HBoxContainer.new()
		_bins_container.name = "BinsContainer"
		_bins_container.alignment = BoxContainer.ALIGNMENT_CENTER
		_bins_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bins_container.add_theme_constant_override(&"separation", 36)
		center.add_child(_bins_container)

		_dragged_card = _build_dragged_card()
		add_child(_dragged_card)

		_next_item_timer = Timer.new()
		_next_item_timer.name = "NextItemTimer"
		_next_item_timer.one_shot = true
		_next_item_timer.wait_time = NEXT_ITEM_DELAY
		_next_item_timer.timeout.connect(_on_next_item_timeout)
		add_child(_next_item_timer)

		_pause_modal = EcoPauseModal.new()
		_pause_modal.name = "PauseModal"
		_pause_modal.resume_requested.connect(_close_pause)
		_pause_modal.settings_requested.connect(settings_requested.emit)
		_pause_modal.games_requested.connect(games_requested.emit)
		add_child(_pause_modal)

		_phase_modal = EcoPhaseTransitionModal.new()
		_phase_modal.name = "PhaseModal"
		_phase_modal.next_phase_requested.connect(_on_next_phase_requested)
		_phase_modal.replay_game_requested.connect(_on_replay_game_requested)
		_phase_modal.games_requested.connect(games_requested.emit)
		add_child(_phase_modal)

	func _build_dragged_card() -> PanelContainer:
		var card_style: StyleBoxFlat = StyleBoxFlat.new()
		card_style.bg_color = COLOR_DRAG_BG
		card_style.border_color = COLOR_DRAG_BORDER
		card_style.set_border_width_all(6)
		card_style.set_corner_radius_all(28)
		card_style.set_content_margin_all(14.0)
		card_style.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		card_style.shadow_size = 16

		var card: PanelContainer = PanelContainer.new()
		card.name = "DraggedItem"
		card.custom_minimum_size = DRAGGED_CARD_SIZE
		card.size = DRAGGED_CARD_SIZE
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.visible = false
		card.add_theme_stylebox_override(&"panel", card_style)

		_dragged_icon = TextureRect.new()
		_dragged_icon.name = "DraggedIcon"
		_dragged_icon.custom_minimum_size = DRAGGED_ICON_SIZE
		_dragged_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_dragged_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_dragged_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_dragged_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_dragged_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(_dragged_icon)

		_dragged_shape_label = Label.new()
		_dragged_shape_label.name = "DraggedShapeLabel"
		_dragged_shape_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_dragged_shape_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_dragged_shape_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_dragged_shape_label.add_theme_font_size_override(&"font_size", DRAGGED_SHAPE_FONT_SIZE)
		_dragged_shape_label.add_theme_color_override(&"font_color", COLOR_DRAG_SHAPE)
		_dragged_shape_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dragged_shape_label.visible = false
		card.add_child(_dragged_shape_label)
		return card

	func _refresh_dragged_card_visuals() -> void:
		if _dragged_card == null or _session == null or _session.current_item.is_empty():
			return
		var localized: Dictionary = EcoTrashCatalog.localize_item(_session.current_item)
		var icon: Texture2D = EcoUiAssets.load_texture(str(localized.get("icon_path", "")))
		_dragged_icon.texture = icon
		_dragged_icon.visible = icon != null
		_dragged_shape_label.text = str(localized.get("shape_hint", ""))
		_dragged_shape_label.visible = icon == null

	func _position_dragged_card(screen_pos: Vector2) -> void:
		if _dragged_card == null:
			return
		var card_size: Vector2 = _dragged_card.size
		if card_size == Vector2.ZERO:
			card_size = DRAGGED_CARD_SIZE
		var viewport: Viewport = get_viewport()
		var vp_size: Vector2 = viewport.get_visible_rect().size if viewport != null else Vector2(1920, 1080)
		var raw_pos: Vector2 = screen_pos - card_size * 0.5
		var min_pos: Vector2 = Vector2(16.0, 16.0)
		var max_pos: Vector2 = Vector2(
			maxf(min_pos.x, vp_size.x - card_size.x - 16.0),
			maxf(min_pos.y, vp_size.y - card_size.y - 16.0)
		)
		_dragged_card.global_position = raw_pos.clamp(min_pos, max_pos)

	func _find_any_present_pointer() -> StringName:
		var ids: Array[StringName] = UTFKctInputManager.get_pointer_ids()
		if ids.has(&"right") and UTFKctInputManager.is_hand_present(&"right"):
			return &"right"
		for p: StringName in ids:
			if UTFKctInputManager.is_hand_present(p):
				return p
		return &""

	func _pointer_screen_pos(pointer: StringName) -> Vector2:
		var viewport: Viewport = get_viewport()
		var vp_size: Vector2 = viewport.get_visible_rect().size if viewport != null else Vector2(1920, 1080)
		return UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(pointer), vp_size)

	func _find_pointer_in_rect(rect: Rect2, preferred: StringName) -> StringName:
		if rect.size == Vector2.ZERO:
			return &""
		var ids: Array[StringName] = UTFKctInputManager.get_pointer_ids()
		if not String(preferred).is_empty() and ids.has(preferred) \
				and UTFKctInputManager.is_hand_present(preferred) \
				and rect.has_point(_pointer_screen_pos(preferred)):
			return preferred
		var order: Array[StringName] = []
		if ids.has(&"right"):
			order.append(&"right")
		for p: StringName in ids:
			if not order.has(p):
				order.append(p)
		for p: StringName in order:
			if UTFKctInputManager.is_hand_present(p) and rect.has_point(_pointer_screen_pos(p)):
				return p
		return &""

	func _any_pointer_over_bins() -> bool:
		for p: StringName in UTFKctInputManager.get_pointer_ids():
			if not UTFKctInputManager.is_hand_present(p):
				continue
			if _find_closest_bin_containing(_pointer_screen_pos(p)) != null:
				return true
		return false

	func _find_closest_bin_containing(screen_pos: Vector2) -> EcoSmartBinTile:
		var best: EcoSmartBinTile = null
		var best_dist_sq: float = INF
		for tile_value: Variant in _bin_tiles.values():
			var tile: EcoSmartBinTile = tile_value as EcoSmartBinTile
			if not tile.contains_screen_point(screen_pos):
				continue
			var center: Vector2 = tile.get_global_rect().get_center()
			var d2: float = center.distance_squared_to(screen_pos)
			if d2 < best_dist_sq:
				best_dist_sq = d2
				best = tile
		return best

	func _reset_all_bin_drops() -> void:
		for tile_value: Variant in _bin_tiles.values():
			(tile_value as EcoSmartBinTile).reset_drop_hold()

	func _make_pause_tile() -> UTFKctDwellTile:
		var tile: EcoPauseTile = EcoPauseTile.new()
		tile.activated.connect(_open_pause)
		return tile

	func _clear_bins() -> void:
		for child: Node in _bins_container.get_children():
			if child is EcoSmartBinTile:
				var bin_tile: EcoSmartBinTile = child as EcoSmartBinTile
				bin_tile._stop_animation()
				bin_tile.set_enabled(false)
			_bins_container.remove_child(child)
			child.queue_free()
		_bin_tiles.clear()

	func _clear_hints() -> void:
		for tile_value: Variant in _bin_tiles.values():
			(tile_value as EcoSmartBinTile).set_highlighted_hint(false)

	func _set_bins_enabled(enabled: bool) -> void:
		for tile_value: Variant in _bin_tiles.values():
			(tile_value as EcoSmartBinTile).set_enabled(enabled)

	func _apply_phase_background() -> void:
		var texture: Texture2D = EcoUiAssets.phase_background(_session.current_phase_index)
		_background_image.texture = texture
		_background_image.visible = texture != null

	func _phase_title() -> String:
		var config: Dictionary = EcoTrashCatalog.get_phase_config(_session.current_phase_index)
		return str(config["title"])

	func _speak_current_item() -> void:
		if _session.current_item.is_empty():
			return
		var item_narration: StringName = _session.current_item.get("audio", &"") as StringName
		if not String(item_narration).is_empty():
			AudioManager.stop_instruction()
			AudioManager.play_instruction(item_narration)
