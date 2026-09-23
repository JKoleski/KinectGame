## The small pause tile that lives in the stage HUD.
##
## A dwell target like every other interactive thing in the game, so a player
## can stop and adjust mid-activity without a keyboard. It stays live while
## the activity is paused, which is the point: it is the way out of the pause
## overlay too (via that overlay's own tiles).
##
## Keep a generous dwell target in the quiet corner below the world when space
## permits; on shorter displays it returns to the top-left.
class_name HudPause
extends DwellTile

const ICON: Texture2D = preload("res://assets/ui/symbols/icon_pause.svg")

const OVERLAY_SCENE: PackedScene = preload("res://scenes/ui/pause_overlay.tscn")

const COLOUR_WORD := Color(0.847, 0.871, 0.914)

var _overlay: PauseOverlay = null


func _ready() -> void:
	target_id = &"hud_pause"
	custom_minimum_size = Vector2(280.0, 280.0)
	activated.connect(_on_activated)
	super()
	_build_contents()
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()


func _fit_layout() -> void:
	var viewport := get_viewport().get_visible_rect().size
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	size = Vector2(280.0, 280.0)
	position = Vector2(32.0, viewport.y - 312.0) if viewport.x >= 1500.0 and viewport.y >= 850.0 else Vector2(24.0, 24.0)


func _build_contents() -> void:
	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 6)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)

	var picture := TextureRect.new()
	picture.name = "Icon"
	picture.texture = ICON
	picture.custom_minimum_size = Vector2(72.0, 72.0)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(picture)

	var word := Label.new()
	word.name = "Word"
	word.text = LocalizationManager.text(&"ui.pause.open_tile")
	word.add_theme_font_size_override("font_size", 28)
	word.add_theme_color_override("font_color", COLOUR_WORD)
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(word)

	LocalizationManager.locale_changed.connect(_on_locale_changed)


func _exit_tree() -> void:
	if LocalizationManager.locale_changed.is_connected(_on_locale_changed):
		LocalizationManager.locale_changed.disconnect(_on_locale_changed)


func _on_locale_changed(_code: String) -> void:
	var word := get_node_or_null(^"Column/Word") as Label
	if word != null:
		word.text = LocalizationManager.text(&"ui.pause.open_tile")


func _on_activated() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	_overlay = OVERLAY_SCENE.instantiate() as PauseOverlay
	get_tree().current_scene.add_child(_overlay)
	_overlay.open()
