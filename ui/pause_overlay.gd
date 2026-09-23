## The pause screen: three dwell choices over a dimmed activity.
##
## Opened by the small pause tile in the stage HUD (see [code]ui/hud_pause.gd[/code]).
## While it is up, the activity underneath has its input switched off, exactly
## as when the player steps out of view: nothing is lost, nothing is timed and
## nothing is said about the interruption.
##
## "Keep playing" hands control straight back. "Settings" mounts the settings
## panel above this one, minus its recalibrate tile, because recalibrating
## mid-activity would restart the session under the player. "Main menu" leaves
## the session; the menu's "Play" always starts a fresh day one.
class_name PauseOverlay
extends CanvasLayer

const LAYER: int = 60
const SETTINGS_LAYER: int = 65

const TILE_SIZE := Vector2(480.0, 320.0)
const ICON_SIZE := Vector2(112.0, 112.0)

const COLOUR_TILE_TITLE := Color(1.0, 1.0, 1.0)
const COLOUR_TITLE := Color(1.0, 1.0, 1.0)

const ICON_RESUME: Texture2D = preload("res://assets/ui/symbols/icon_play.svg")
const ICON_SETTINGS: Texture2D = preload("res://assets/ui/symbols/icon_settings.svg")
const ICON_MENU: Texture2D = preload("res://assets/ui/symbols/icon_city.svg")

var _game: MinigameController = null
var _settings_layer: CanvasLayer = null


func _ready() -> void:
	layer = LAYER
	_build()
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()
	LocalizationManager.locale_changed.connect(_on_locale_changed)


func _exit_tree() -> void:
	# Leaving the tree mid-pause means the scene changed under us; the session
	# was already abandoned, so there is nothing to hand back.
	_game = null


## Called by the HUD tile after instancing. Pauses the hosting activity, if the
## current scene is one; on any other screen the overlay is just a menu.
func open() -> void:
	_game = get_tree().current_scene as MinigameController
	if _game != null:
		_game.set_paused(true)
	AudioManager.play_instruction(&"pause_opened")


func _build() -> void:
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color(0.02, 0.03, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var layout := VBoxContainer.new()
	layout.name = "Layout"
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	layout.add_theme_constant_override("separation", 36)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)

	var title := Label.new()
	title.name = "Title"
	title.text = LocalizationManager.text(&"ui.pause.title")
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", COLOUR_TITLE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(title)

	var hint := Label.new()
	hint.name = "Hint"
	hint.text = LocalizationManager.text(&"ui.pause.hint")
	hint.add_theme_font_size_override("font_size", 32)
	hint.add_theme_color_override("font_color", Color(0.541, 0.604, 0.753))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(hint)

	var tiles := HBoxContainer.new()
	tiles.name = "Tiles"
	tiles.alignment = BoxContainer.ALIGNMENT_CENTER
	tiles.add_theme_constant_override("separation", 36)
	tiles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(tiles)

	var resume := _make_tile(&"pause_resume", ICON_RESUME)
	resume.activated.connect(_on_resume)
	tiles.add_child(resume)

	var settings := _make_tile(&"pause_settings", ICON_SETTINGS)
	settings.activated.connect(_on_settings)
	tiles.add_child(settings)

	var menu := _make_tile(&"pause_menu", ICON_MENU)
	menu.activated.connect(_on_menu)
	tiles.add_child(menu)


func _fit_layout() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var compact := viewport.x < 900.0 or viewport.y < 600.0
	var medium := viewport.x < 1500.0 or viewport.y < 850.0
	var gap := 12 if compact else (22 if medium else 36)
	var width := minf(TILE_SIZE.x, (viewport.x - 40.0 - 2.0 * gap) / 3.0)
	var height := minf(TILE_SIZE.y, viewport.y * (0.34 if compact else 0.40))
	var layout := get_node(^"Layout") as VBoxContainer
	var title := get_node(^"Layout/Title") as Label
	var hint := get_node(^"Layout/Hint") as Label
	var tiles := get_node(^"Layout/Tiles") as HBoxContainer
	layout.add_theme_constant_override("separation", 16 if compact else (24 if medium else 36))
	title.add_theme_font_size_override("font_size", 42 if compact else (64 if medium else 84))
	hint.add_theme_font_size_override("font_size", 21 if compact else (27 if medium else 32))
	tiles.add_theme_constant_override("separation", gap)
	for tile in tiles.get_children():
		var card := tile as DwellTile
		if card == null:
			continue
		card.custom_minimum_size = Vector2(width, height)
		var column := card.get_node(^"Column") as VBoxContainer
		var picture := card.get_node(^"Column/Icon") as TextureRect
		var words := card.get_node(^"Column/Words") as Label
		column.add_theme_constant_override("separation", 8 if compact else 16)
		picture.custom_minimum_size = Vector2(64, 64) if compact else (Vector2(88, 88) if medium else ICON_SIZE)
		words.add_theme_font_size_override("font_size", 27 if compact else (36 if medium else 44))


func _on_locale_changed(_code: String) -> void:
	(get_node(^"Layout/Title") as Label).text = LocalizationManager.text(&"ui.pause.title")
	(get_node(^"Layout/Hint") as Label).text = LocalizationManager.text(&"ui.pause.hint")
	for id: StringName in [&"pause_resume", &"pause_settings", &"pause_menu"]:
		var tile := get_node("Layout/Tiles/Tile_%s" % String(id)) as DwellTile
		(tile.get_node(^"Column/Words") as Label).text = _tile_text(id)


func _make_tile(id: StringName, icon: Texture2D) -> DwellTile:
	var tile := DwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	tile.custom_minimum_size = TILE_SIZE

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 20)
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
	words.text = _tile_text(id)
	words.add_theme_font_size_override("font_size", 44)
	words.add_theme_color_override("font_color", COLOUR_TILE_TITLE)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(words)

	return tile


func _tile_text(id: StringName) -> String:
	match id:
		&"pause_resume":
			return LocalizationManager.text(&"ui.pause.resume")
		&"pause_settings":
			return LocalizationManager.text(&"ui.pause.settings")
		&"pause_menu":
			return LocalizationManager.text(&"ui.pause.main_menu")
	return String(id)


func _on_resume() -> void:
	AudioManager.stop_instruction()
	if _game != null and is_instance_valid(_game):
		_game.set_paused(false)
	_game = null
	queue_free()


func _on_settings() -> void:
	if _settings_layer != null and is_instance_valid(_settings_layer):
		return
	_settings_layer = CanvasLayer.new()
	_settings_layer.layer = SETTINGS_LAYER
	add_child(_settings_layer)

	var panel := (preload("res://scenes/ui/accessibility_ui.tscn").instantiate()) as AccessibilityUI
	panel.allow_calibration = false
	panel.closed.connect(_on_settings_closed)
	_settings_layer.add_child(panel)


func _on_settings_closed() -> void:
	if _settings_layer != null and is_instance_valid(_settings_layer):
		_settings_layer.queue_free()
	_settings_layer = null


func _on_menu() -> void:
	AudioManager.stop_instruction()
	_game = null
	GameManager.abandon_session()
	SceneManager.open_menu()
