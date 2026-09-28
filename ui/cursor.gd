## The player's hand, drawn where the game thinks it is.
##
## It reads one number from the input layer, the normalized 0..1 hand position,
## and turns it into a point on screen. It never learns what produced that
## number, so the same cursor runs from a sensor or from a mouse.
##
## The Kenney hand keeps its black outline and white fill. A separate central
## aim mark identifies the exact cursor point without changing the source art.
##
## When nobody is tracked the hand goes away rather than freezing at its last
## position, because a frozen cursor looks like a working cursor and the player
## keeps trying to move it. A calm hint takes its place.
class_name HandCursor
extends CanvasLayer

## Aim point in the 128x128 hand. The Kenney paths keep their original
## coordinates through an SVG viewBox. The aim mark sits at its centre.
const HOTSPOT: Vector2 = Vector2(64.0, 64.0)

## How long the hint waits before appearing. Tracking flickers for a frame or
## two at the edge of the sensor's view, and a hint that blinks on and off is
## worse than no hint at all.
const HINT_DELAY_SECONDS: float = 0.6
const FADE_SECONDS: float = 0.25

@export var hand_path: NodePath
@export var ring_path: NodePath
@export var hint_path: NodePath
@export var hint_label_path: NodePath

## Plain, unhurried, and not a correction. Nothing here says the player did
## anything wrong, because they did not. Key into the locale files; the words
## live there, not here.
@export var hint_key: String = "ui.cursor.hint"

var _hand: Sprite2D
var _ring: CanvasItem
var _hint: Control
var _hint_label: Label

var _tracked: bool = true
var _untracked_for: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_hand = get_node_or_null(hand_path) as Sprite2D
	_ring = get_node_or_null(ring_path) as CanvasItem
	_hint = get_node_or_null(hint_path) as Control
	_hint_label = get_node_or_null(hint_label_path) as Label

	_apply_hint_text()
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	if _hint != null:
		_hint.visible = false
		_hint.modulate.a = 0.0
		_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE

	set_process(true)


func _apply_hint_text() -> void:
	if _hint_label != null and not hint_key.is_empty():
		_hint_label.text = LocalizationManager.text(hint_key)


func _on_locale_changed(_locale: String) -> void:
	_apply_hint_text()


func _process(delta: float) -> void:
	# The same projection every dwell tile uses, so the point under the drawn
	# hand and the point a tile tests against are one number.
	var point := to_screen(
		InputManager.get_normalized_hand_position(), get_viewport().get_visible_rect().size
	)

	# The art is kept fully on screen; the aim mark stays on the true point.
	# Without this the hand is cut in half at the edges of the view, exactly
	# where a player with limited reach spends a lot of time.
	var drawn := _clamp_art(point)
	if _hand != null:
		_hand.position = drawn
		var aim := _hand.get_node_or_null(^"Aim") as Node2D
		if aim != null and not is_zero_approx(_hand.scale.x) and not is_zero_approx(_hand.scale.y):
			aim.position = (point - drawn) / _hand.scale
	if _ring != null:
		_ring.position = drawn

	_update_presence(delta)


## Normalized 0..1 to a point in a viewport of the given size.
##
## Body-relative up is positive and screen y grows downward, so the vertical
## axis flips here and nowhere else.
static func to_screen(normalized: Vector2, viewport_size: Vector2) -> Vector2:
	return Vector2(
		clampf(normalized.x, 0.0, 1.0) * viewport_size.x,
		(1.0 - clampf(normalized.y, 0.0, 1.0)) * viewport_size.y
	)


## The inverse, for a Control that wants to know where a screen rect sits in
## cursor space.
static func to_normalized(point: Vector2, viewport_size: Vector2) -> Vector2:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Vector2(0.5, 0.5)
	return Vector2(
		clampf(point.x / viewport_size.x, 0.0, 1.0),
		clampf(1.0 - point.y / viewport_size.y, 0.0, 1.0)
	)


func _clamp_art(point: Vector2) -> Vector2:
	if _hand == null or _hand.texture == null:
		return point
	var half := _hand.texture.get_size() * _hand.scale.abs() * 0.5
	var view := _viewport_size()
	return Vector2(
		clampf(point.x, half.x, maxf(half.x, view.x - half.x)),
		clampf(point.y, half.y, maxf(half.y, view.y - half.y))
	)


func is_hint_visible() -> bool:
	return _hint != null and _hint.visible


func _viewport_size() -> Vector2:
	var viewport := get_viewport()
	if viewport == null:
		return Vector2(1920.0, 1080.0)
	return viewport.get_visible_rect().size


func _update_presence(delta: float) -> void:
	var tracked := InputManager.is_player_tracked()

	if tracked:
		_untracked_for = 0.0
	else:
		_untracked_for += delta

	var want_hand := tracked or _untracked_for < HINT_DELAY_SECONDS
	if want_hand != _tracked:
		_tracked = want_hand

	if _hand != null:
		_hand.visible = want_hand
	if _ring != null and not want_hand:
		_ring.visible = false

	_fade(_hint, not want_hand, delta)


## Appear and disappear without a flash. Reduced motion skips the fade entirely,
## because a fade is still motion and some players find it harder to read than
## a clean cut.
func _fade(control: Control, wanted: bool, delta: float) -> void:
	if control == null:
		return
	if AccessibilityManager.is_reduced_motion():
		control.modulate.a = 1.0 if wanted else 0.0
		control.visible = wanted
		return

	var target := 1.0 if wanted else 0.0
	var step := delta / FADE_SECONDS
	control.modulate.a = move_toward(control.modulate.a, target, step)
	control.visible = control.modulate.a > 0.001
