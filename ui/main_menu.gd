## The title screen. Three choices, all dwell.
##
## The session script never asks the player to navigate, but the game itself
## starts here: what to do and how it should feel are chosen on this screen
## with the same hold-a-hand-over-a-box gesture as everything else. A menu
## that needed a mouse would lock out the players the game is for.
##
## "Play" starts day one. When no calibrated profile exists yet it opens
## calibration instead, which hands off to the session by itself, so the
## first run is calibration first and the menu never has to explain that.
## "Settings" opens the settings scene, which comes back here when closed.
## Energy Slice is a standalone game and can start without calibration.
class_name MainMenu
extends Control

const COLOUR_TITLE := Color(1.0, 1.0, 1.0)
const COLOUR_SUBTITLE := Color("b5d9d9")
const COLOUR_TILE_TITLE := Color("b5d9d9")
const COLOUR_TILE_VALUE := Color(1.0, 1.0, 1.0)
const COLOUR_DAY := Color(1.0, 0.824, 0.290)

const TILE_SIZE := Vector2(480.0, 280.0)
const ICON_SIZE := Vector2(80.0, 80.0)

const ICON_PLAY: Texture2D = preload("res://assets/ui/symbols/icon_play.svg")
const ICON_SETTINGS: Texture2D = preload("res://assets/ui/symbols/icon_settings.svg")
const ICON_ENERGY: Texture2D = preload("res://assets/ui/kenney/star.svg")

@export var title_label_path: NodePath
@export var subtitle_label_path: NodePath
@export var day_label_path: NodePath
@export var hint_label_path: NodePath
@export var tiles_path: NodePath

var _title: Label
var _subtitle: Label
var _day: Label
var _hint: Label
var _tiles: GridContainer

var _play_tile: DwellTile
var _settings_tile: DwellTile
var _energy_tile: DwellTile


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Boot duties, inherited from the old boot scene: the debug overlay, and
	# the profile on disk in the accessibility manager before anything reads
	# it. Both are no-ops on a later return to this screen.
	DebugOverlay.install(get_tree())
	var profile := SaveManager.load_profile()
	AccessibilityManager.set_profile(profile)

	_title = get_node_or_null(title_label_path) as Label
	_subtitle = get_node_or_null(subtitle_label_path) as Label
	_day = get_node_or_null(day_label_path) as Label
	_hint = get_node_or_null(hint_label_path) as Label
	_tiles = get_node_or_null(tiles_path) as GridContainer

	_apply_language()
	LocalizationManager.locale_changed.connect(_on_locale_changed)

	_play_tile = _make_tile(&"menu_play", ICON_PLAY)
	_play_tile.activated.connect(_on_play)
	_tiles.add_child(_play_tile)

	_settings_tile = _make_tile(&"menu_settings", ICON_SETTINGS)
	_settings_tile.activated.connect(_on_settings)
	_tiles.add_child(_settings_tile)

	_energy_tile = _make_tile(&"menu_energy_slice", ICON_ENERGY)
	_energy_tile.activated.connect(_on_energy_slice)
	_tiles.add_child(_energy_tile)
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()

	AudioManager.play_instruction(&"menu_welcome")


## Everything the screen says, in one place, so a language switch re-renders
## the whole screen rather than whichever label happened to be listening.
func _apply_language() -> void:
	if _title != null:
		_title.text = LocalizationManager.text(&"ui.menu.title")
	if _subtitle != null:
		_subtitle.text = LocalizationManager.text(&"ui.menu.subtitle")
	if _day != null:
		var reached := SaveManager.get_reached_day()
		_day.visible = reached > 1
		_day.text = LocalizationManager.text(&"ui.menu.day") % reached if reached > 1 else ""
	if _hint != null:
		_hint.text = LocalizationManager.text(&"ui.menu.hint")


func _make_tile(id: StringName, icon: Texture2D) -> DwellTile:
	var tile := DwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	tile.custom_minimum_size = TILE_SIZE

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(column)

	var picture := TextureRect.new()
	picture.name = "Icon"
	picture.texture = icon
	picture.custom_minimum_size = ICON_SIZE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(picture)

	var words := Label.new()
	words.name = "Words"
	words.add_theme_font_size_override("font_size", 36)
	words.add_theme_color_override("font_color", COLOUR_TILE_VALUE)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(words)
	words.text = _tile_text(id)

	var detail := Label.new()
	detail.name = "Detail"
	detail.text = _tile_detail(id)
	detail.add_theme_font_size_override("font_size", 23)
	detail.add_theme_color_override("font_color", COLOUR_TILE_TITLE)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(detail)

	return tile


func _tile_text(id: StringName) -> String:
	match id:
		&"menu_play":
			return LocalizationManager.text(&"ui.menu.play")
		&"menu_settings":
			return LocalizationManager.text(&"ui.menu.settings")
		&"menu_energy_slice":
			return LocalizationManager.text(&"ui.menu.energy_slice")
	return String(id)


func _tile_detail(id: StringName) -> String:
	match id:
		&"menu_play":
			return LocalizationManager.text(&"ui.menu.play_detail")
		&"menu_settings":
			return LocalizationManager.text(&"ui.menu.settings_detail")
		&"menu_energy_slice":
			return LocalizationManager.text(&"ui.menu.energy_slice_detail")
	return ""


## First run: calibration measures the player's reach, saves the profile and
## starts the session itself. Every later run goes straight to day one.
func _on_play() -> void:
	AudioManager.stop_instruction()
	if SaveManager.has_profile():
		GameManager.start_session()
	else:
		SceneManager.open_calibration()


func _on_settings() -> void:
	AudioManager.stop_instruction()
	SceneManager.open_settings()


func _on_energy_slice() -> void:
	AudioManager.stop_instruction()
	SceneManager.open_energy_slice()


func _fit_layout() -> void:
	if _tiles == null:
		return
	var viewport := get_viewport_rect().size
	var viewport_width := viewport.x
	var preview := get_node_or_null(^"Layout/Hero/CityPreview") as Control
	var hero := get_node_or_null(^"Layout/Hero") as Control
	if preview != null:
		preview.visible = viewport_width >= 1450.0 and viewport.y >= 800.0
	if hero != null:
		hero.custom_minimum_size.y = 360.0 if preview != null and preview.visible else 225.0
	var available := viewport_width - 128.0 - 2.0 * 22.0
	var tile_width := minf(TILE_SIZE.x, maxf(DwellTile.MINIMUM_SIDE, available / 3.0))
	for tile in [_play_tile, _settings_tile, _energy_tile]:
		if tile != null:
			tile.custom_minimum_size = Vector2(tile_width, TILE_SIZE.y)
	if _title != null:
		_title.add_theme_font_size_override("font_size", 72 if viewport_width < 1450.0 else 104)
	if _subtitle != null:
		_subtitle.add_theme_font_size_override("font_size", 30 if viewport_width < 1450.0 else 37)


func _on_locale_changed(_code: String) -> void:
	_apply_language()
	if _play_tile != null:
		(_play_tile.get_node(^"Column/Words") as Label).text = _tile_text(&"menu_play")
		(_play_tile.get_node(^"Column/Detail") as Label).text = _tile_detail(&"menu_play")
	if _settings_tile != null:
		(_settings_tile.get_node(^"Column/Words") as Label).text = _tile_text(&"menu_settings")
		(_settings_tile.get_node(^"Column/Detail") as Label).text = _tile_detail(&"menu_settings")
	if _energy_tile != null:
		(_energy_tile.get_node(^"Column/Words") as Label).text = _tile_text(&"menu_energy_slice")
		(_energy_tile.get_node(^"Column/Detail") as Label).text = _tile_detail(&"menu_energy_slice")


## The tile ids on screen, for a test that wants to check the menu without
## walking the node tree.
func get_visible_target_ids() -> Array[StringName]:
	return [&"menu_play", &"menu_settings", &"menu_energy_slice"]
