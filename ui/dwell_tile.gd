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
##
## A tile is born disarmed. It only accepts a hold once the cursor has been
## seen outside it and it has existed for ARM_DELAY. Without that, a new page
## or picker that appears under a resting hand would fire the tile beneath it
## the moment it is built, and one hold would turn into two choices.
class_name DwellTile
extends PanelContainer

signal activated()
signal focus_changed(focused: bool)

## The accessibility floor from docs/ARCHITECTURE.md: every interactive target
## is at least 140 px radius at 1920x1080, so no tile is ever smaller than this.
const MINIMUM_SIDE: float = 280.0

## Extra forgiveness around the edge. A hand that is a few pixels outside a
## target the player is clearly aiming at should still count. Neighbouring
## tiles can overlap inside this margin; the claim in _step is sticky, so the
## tile that already owns the cursor keeps it until the hand leaves it.
const EDGE_FORGIVENESS: float = 24.0

## Seconds a freshly built tile ignores the cursor, even one that arrives from
## outside. Covers a hand sweeping across a screen the moment it appears.
const ARM_DELAY: float = 0.35

const FLASH_TIME: float = 0.22

enum Kind { SETTING, NAV, PRIMARY, CHOICE }

const _VARIATIONS := {
	Kind.SETTING: &"TileSetting",
	Kind.NAV: &"TileNav",
	Kind.PRIMARY: &"TilePrimary",
	Kind.CHOICE: &"TileChoice",
}

const CHECK_ICON := preload("res://assets/ui/theme/icons/gi_checkmark.png")

@export var target_id: StringName = &""
@export var enabled: bool = true
@export var kind: Kind = Kind.SETTING:
	set(value):
		kind = value
		theme_type_variation = _VARIATIONS[kind]

## The current value of a picker. Drawn as a steady border and a check badge,
## so it never depends on colour alone.
var selected: bool = false:
	set(value):
		selected = value
		queue_redraw()

var _focused: bool = false
## False until the cursor has been outside the tile, and again after every
## activation until the hand leaves. A hand resting on a tile that already
## fired cannot fire it again, and a value tile cannot race through options.
var _armed: bool = false
var _seen_outside: bool = false
var _age: float = 0.0
var _charge: float = 0.0
var _flash: float = 0.0

## Live tiles by target id, so a tile can tell whether the current cursor owner
## is a neighbour that still has the hand.
static var _live: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	theme_type_variation = _VARIATIONS[kind]
	custom_minimum_size = Vector2(
		maxf(custom_minimum_size.x, MINIMUM_SIDE),
		maxf(custom_minimum_size.y, MINIMUM_SIDE)
	)
	InputManager.dwell_completed.connect(_on_dwell_completed)
	InputManager.dwell_progress_changed.connect(_on_dwell_progress)
	InputManager.dwell_cancelled.connect(_on_dwell_cancelled)
	set_process(true)


func _enter_tree() -> void:
	if not String(target_id).is_empty():
		_live[target_id] = self


func _exit_tree() -> void:
	_release()
	if _live.get(target_id) == self:
		_live.erase(target_id)


func _process(delta: float) -> void:
	_step(enabled and is_visible_in_tree() and contains_cursor(), delta)


## One frame of the tile's state machine, split out so tests can drive it
## without a real hand.
func _step(inside: bool, delta: float) -> void:
	_age += delta
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()

	if inside != _focused:
		_focused = inside
		queue_redraw()
		focus_changed.emit(_focused)

	if not inside:
		_seen_outside = true
		_set_charge(0.0)
		_release()
		if _age >= ARM_DELAY:
			_armed = true
		return

	if not _armed and _seen_outside and _age >= ARM_DELAY:
		_armed = true

	if not _armed:
		return

	var owner := InputManager.get_cursor_owner()
	if owner == target_id:
		return
	# Sticky claim. In the strip where two tiles' forgiveness margins overlap,
	# the tile that already has the hand keeps it; the neighbour waits until
	# that tile loses focus and lets go.
	var holder = _live.get(owner)
	if holder != null and holder != self and is_instance_valid(holder) \
			and not holder.is_queued_for_deletion() and holder.is_focused():
		return
	_live[target_id] = self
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


func is_armed() -> bool:
	return _armed


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_release()


func _release() -> void:
	if InputManager.get_cursor_owner() == target_id:
		InputManager.set_cursor_owner(&"")


func _on_dwell_progress(progress_id: StringName, progress: float) -> void:
	if progress_id == target_id and _armed:
		_set_charge(progress)


func _on_dwell_cancelled(cancelled_id: StringName) -> void:
	if cancelled_id == target_id:
		_set_charge(0.0)


func _on_dwell_completed(completed_id: StringName) -> void:
	if completed_id != target_id or not enabled or not _armed:
		return
	_armed = false
	# The hand has to leave before this tile can fire again.
	_seen_outside = false
	_set_charge(0.0)
	_release()
	if not AccessibilityManager.is_reduced_motion():
		_flash = FLASH_TIME
	queue_redraw()
	AudioManager.play_sfx(&"confirm")
	activated.emit()


func _set_charge(value: float) -> void:
	if not is_equal_approx(value, _charge):
		_charge = value
		queue_redraw()


## State layers on top of the themed panel. Focus is a thick yellow ring, the
## hold is a bar filling along the bottom lip, and a tile that is waiting for
## the hand to leave shows a thin grey ring instead, so the player can see why
## holding does nothing.
func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if selected:
		draw_style_box(get_theme_stylebox(&"selected"), rect)
	if _focused:
		var ring := get_theme_stylebox(&"focus" if _armed else &"waiting")
		draw_style_box(ring, rect)

	if _charge > 0.0:
		var inset := 30.0
		var track := Rect2(inset, size.y - 40.0, size.x - inset * 2.0, 12.0)
		draw_rect(track, get_theme_color(&"charge_track"))
		var fill := track
		fill.size.x = track.size.x * clampf(_charge, 0.0, 1.0)
		draw_rect(fill, get_theme_color(&"charge"))

	if selected:
		var centre := Vector2(size.x - 40.0, 40.0)
		draw_circle(centre, 30.0, get_theme_color(&"charge"))
		var icon_rect := Rect2(centre - Vector2(20, 20), Vector2(40, 40))
		draw_texture_rect(CHECK_ICON, icon_rect, false, Color("14213a"))

	if _flash > 0.0:
		var glow := Color(1, 1, 1, 0.35 * _flash / FLASH_TIME)
		draw_rect(rect.grow(-8.0), glow)
