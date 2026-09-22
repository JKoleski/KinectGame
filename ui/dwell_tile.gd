## A large panel the player activates by holding their hand over it.
##
## Dwell is the only selection gesture the game has, so a settings screen that
## needed a mouse would lock out exactly the players the settings are for. Every
## tile here is operated the same way as everything else in the game.
##
## The tile claims the cursor while it is inside it and hands the claim back on
## the way out. InputManager runs the actual hold, which means the tile inherits
## the player's own dwell duration and the same drift tolerance as gameplay
## without reimplementing any of it.
class_name DwellTile
extends PanelContainer

signal activated()
signal focus_changed(focused: bool)

## The accessibility floor from docs/ARCHITECTURE.md: every interactive target
## is at least 140 px radius at 1920x1080, so no tile is ever smaller than this.
const MINIMUM_SIDE: float = 280.0

## Extra forgiveness around the edge. A hand that is a few pixels outside a
## target the player is clearly aiming at should still count.
const EDGE_FORGIVENESS: float = 24.0

const COLOUR_FILL := Color(0.043, 0.059, 0.078, 0.94)
const COLOUR_BORDER := Color(0.541, 0.604, 0.753)
const COLOUR_BORDER_FOCUSED := Color(1.0, 0.824, 0.290)

@export var target_id: StringName = &""
@export var enabled: bool = true

var _focused: bool = false
## Set when a hold completes, cleared when the hand leaves. Without it a hand
## resting on a tile would fire it over and over, and a value tile would race
## through its options faster than anyone could read them.
var _spent: bool = false

var _style_idle: StyleBoxFlat
var _style_focused: StyleBoxFlat


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(
		maxf(custom_minimum_size.x, MINIMUM_SIDE),
		maxf(custom_minimum_size.y, MINIMUM_SIDE)
	)

	_build_styles()
	_apply_style()

	InputManager.dwell_completed.connect(_on_dwell_completed)
	set_process(true)


func _exit_tree() -> void:
	_release()


func _process(_delta: float) -> void:
	var inside := enabled and is_visible_in_tree() and contains_cursor()

	if inside != _focused:
		_focused = inside
		_apply_style()
		focus_changed.emit(_focused)

	if not inside:
		_spent = false
		_release()
		return

	if _spent:
		# Still resting on a tile that already fired. Do not re-arm until the
		# hand has actually moved away.
		return

	if InputManager.get_cursor_owner() != target_id:
		InputManager.set_cursor_owner(target_id)


## Screen-space hit test against the live cursor. Deliberately a rectangle
## rather than a circle: the tile is a rectangle, and a player aiming at its
## corner should not find a dead spot there.
func contains_cursor() -> bool:
	var viewport := get_viewport()
	if viewport == null:
		return false
	var point := HandCursor.to_screen(
		InputManager.get_normalized_hand_position(),
		viewport.get_visible_rect().size
	)
	return get_global_rect().grow(EDGE_FORGIVENESS).has_point(point)


func is_focused() -> bool:
	return _focused


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_release()


func _release() -> void:
	if InputManager.get_cursor_owner() == target_id:
		InputManager.set_cursor_owner(&"")


func _on_dwell_completed(completed_id: StringName) -> void:
	if completed_id != target_id or not enabled or _spent:
		return
	_spent = true
	_release()
	AudioManager.play_sfx(&"confirm")
	activated.emit()


## Focus reads as a thicker, brighter frame rather than a colour swap or a
## pulse. Thickness survives colour blindness, and nothing here animates, so
## reduced motion needs no special case.
func _build_styles() -> void:
	_style_idle = StyleBoxFlat.new()
	_style_idle.bg_color = COLOUR_FILL
	_style_idle.border_color = COLOUR_BORDER
	_style_idle.set_border_width_all(4)
	_style_idle.set_corner_radius_all(24)
	_style_idle.set_content_margin_all(36)

	_style_focused = StyleBoxFlat.new()
	_style_focused.bg_color = COLOUR_FILL
	_style_focused.border_color = COLOUR_BORDER_FOCUSED
	_style_focused.set_border_width_all(12)
	_style_focused.set_corner_radius_all(24)
	_style_focused.set_content_margin_all(28)


func _apply_style() -> void:
	add_theme_stylebox_override("panel", _style_focused if _focused else _style_idle)
