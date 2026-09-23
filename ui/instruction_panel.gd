## The one thing the player is being asked to do, and nothing else.
##
## One instruction at a time is the rule the whole design rests on, so this
## panel holds exactly one. Calling [method show_instruction] again replaces
## what is there rather than adding to it, and there is no queue, no stack and
## no second line waiting its turn.
##
## Every instruction is an icon and a sentence together. An icon on its own asks
## the player to remember what it means, which is precisely the demand this game
## is built to avoid.
##
## Narration is requested by id. The panel never loads an audio file, never
## holds a stream and never knows whether the file exists: AudioManager answers
## that question, and a missing recording leaves the written instruction intact.
class_name InstructionPanel
extends Control

## Site id to icon. `smart_city` is the id GameManager uses; `city` is accepted
## too so a caller that says the obvious thing still gets an icon.
const SITE_ICONS: Dictionary = {
	&"solar": preload("res://assets/ui/symbols/icon_solar.svg"),
	&"wind": preload("res://assets/ui/symbols/icon_wind.svg"),
	&"hydro": preload("res://assets/ui/symbols/icon_hydro.svg"),
	&"battery": preload("res://assets/ui/symbols/icon_battery.svg"),
	&"smart_city": preload("res://assets/ui/symbols/icon_city.svg"),
	&"city": preload("res://assets/ui/symbols/icon_city.svg"),
}

const FALLBACK_ICON: Texture2D = preload("res://assets/ui/symbols/icon_city.svg")

const FADE_SECONDS: float = 0.25

@export var panel_path: NodePath
@export var icon_path: NodePath
@export var text_path: NodePath

var _panel: Control
var _icon: TextureRect
var _text: Label

var _instruction_id: StringName = &""
var _site: StringName = &""
var _showing: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_panel = get_node_or_null(panel_path) as Control
	_icon = get_node_or_null(icon_path) as TextureRect
	_text = get_node_or_null(text_path) as Label

	if _panel != null:
		_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.visible = false
		_panel.modulate.a = 0.0
	get_viewport().size_changed.connect(_fit_layout)
	_fit_layout()

	# Anyone who wants to put an instruction on screen finds this through the
	# group, so no minigame has to know where the panel lives in the tree.
	add_to_group(&"instruction_panel")
	set_process(true)


func _process(delta: float) -> void:
	if _panel == null:
		return
	if AccessibilityManager.is_reduced_motion():
		_panel.modulate.a = 1.0 if _showing else 0.0
		_panel.visible = _showing
		return
	var target := 1.0 if _showing else 0.0
	_panel.modulate.a = move_toward(_panel.modulate.a, target, delta / FADE_SECONDS)
	_panel.visible = _panel.modulate.a > 0.001


## Put one instruction on screen, replacing whatever was there.
##
## `id` is the semantic narration id handed to AudioManager. `text` is what the
## player reads and is required: an instruction with no words would be an icon
## carrying meaning alone. `site` picks the icon.
func show_instruction(id: StringName, text: String, site: StringName = &"", narrate: bool = true) -> void:
	var trimmed := text.strip_edges()
	if trimmed.is_empty():
		push_warning("InstructionPanel: refusing to show an instruction with no text (id \"%s\")." % String(id))
		return

	_instruction_id = id
	_site = site
	_showing = true

	if _text != null:
		_text.text = trimmed
	if _icon != null:
		_icon.texture = icon_for_site(site)

	if narrate and not String(id).is_empty():
		# Replaces any narration still playing, because the instruction on
		# screen and the instruction being spoken must be the same one.
		AudioManager.stop_instruction()
		AudioManager.play_instruction(id)


## Take the instruction away. Used when a minigame ends or the player is between
## activities, so an old prompt never sits under a new one.
func clear(stop_narration: bool = true) -> void:
	_showing = false
	_instruction_id = &""
	_site = &""
	if stop_narration:
		AudioManager.stop_instruction()


## Say the current instruction again. Useful for a player who looked away, and
## the only repeat path that exists, because nothing is ever auto-repeated at
## someone.
func repeat_narration() -> void:
	if String(_instruction_id).is_empty():
		return
	AudioManager.stop_instruction()
	AudioManager.play_instruction(_instruction_id)


static func icon_for_site(site: StringName) -> Texture2D:
	if SITE_ICONS.has(site):
		return SITE_ICONS[site] as Texture2D
	return FALLBACK_ICON


func is_showing() -> bool:
	return _showing


func get_instruction_id() -> StringName:
	return _instruction_id


func get_site() -> StringName:
	return _site


func get_text() -> String:
	return _text.text if _text != null else ""


func _fit_layout() -> void:
	if _panel == null:
		return
	var viewport := get_viewport().get_visible_rect().size
	var half_width := minf(560.0, maxf(120.0, (viewport.x - 28.0) * 0.5))
	var height := minf(176.0, viewport.y * 0.34)
	var bottom := -minf(42.0, viewport.y * 0.05)
	_panel.offset_left = -half_width
	_panel.offset_right = half_width
	_panel.offset_bottom = bottom
	_panel.offset_top = bottom - height
	var compact := viewport.x < 1000.0 or viewport.y < 650.0
	if _icon != null:
		_icon.custom_minimum_size = Vector2(64.0, 64.0) if compact else Vector2(92.0, 92.0)
	if _text != null:
		_text.add_theme_font_size_override("font_size", 28 if compact else 40)
