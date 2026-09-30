## The player's two hands, each drawn where the game thinks it is.
##
## One cursor per hand, each with a fixed identity: the right hand is the art
## as drawn, the left hand is the same art mirrored. A hand never takes over
## the other's cursor. Each reads its own normalized 0..1 position from the
## input layer and turns it into a point on screen, without learning what
## produced that number, so the same cursors run from a sensor or from a mouse
## (which only ever shows the right hand).
##
## A hand that is frozen (not seen clearly for a moment) is drawn half faded,
## and a hand resting at the player's side is drawn faint: both are visibly not
## able to choose anything. A hand gone for longer than the grace time is not
## drawn.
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
const ALPHA_FROZEN: float = 0.5
const ALPHA_RESTING: float = 0.3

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
## Hand id -> {"hand": Sprite2D, "ring": CanvasItem}. The scene's Hand and
## DwellRing nodes are the right hand; the left pair is built from them.
var _pointers: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	_hand = get_node_or_null(hand_path) as Sprite2D
	_ring = get_node_or_null(ring_path) as CanvasItem
	_hint = get_node_or_null(hint_path) as Control
	_hint_label = get_node_or_null(hint_label_path) as Label
	_build_pointers()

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


func _build_pointers() -> void:
	if _hand == null:
		return
	var left_hand := _hand.duplicate() as Sprite2D
	left_hand.name = "HandLeft"
	left_hand.flip_h = true
	add_child(left_hand)
	move_child(left_hand, _hand.get_index() + 1)
	var left_ring: CanvasItem = null
	if _ring != null:
		_ring.set("only_hand", &"right")
		left_ring = _ring.duplicate() as CanvasItem
		left_ring.name = "DwellRingLeft"
		left_ring.set("only_hand", &"left")
		add_child(left_ring)
		move_child(left_ring, _ring.get_index())
	_pointers[&"right"] = {"hand": _hand, "ring": _ring}
	_pointers[&"left"] = {"hand": left_hand, "ring": left_ring}


func _process(delta: float) -> void:
	var view := _viewport_size()
	for id: StringName in _pointers:
		var entry: Dictionary = _pointers[id]
		var hand := entry["hand"] as Sprite2D
		var ring := entry["ring"] as CanvasItem
		# The same projection every dwell tile uses, so the point under the
		# drawn hand and the point a tile tests against are one number.
		var point := to_screen(InputManager.get_hand_cursor(id), view)

		# The art is kept fully on screen; the aim mark stays on the true point.
		# Without this the hand is cut in half at the edges of the view,
		# exactly where a player with limited reach spends a lot of time.
		var drawn := _clamp_art(hand, point)
		hand.position = drawn
		var aim := hand.get_node_or_null(^"Aim") as Node2D
		if aim != null and not is_zero_approx(hand.scale.x) and not is_zero_approx(hand.scale.y):
			aim.position = (point - drawn) / hand.scale
		if ring != null:
			ring.position = drawn
		hand.modulate.a = hand_alpha(id)

	_update_presence(delta)


## How strongly a hand is drawn: full while it can choose, faded while frozen,
## faint while resting at the player's side, and 0 when it is not shown.
func hand_alpha(id: StringName) -> float:
	if not InputManager.is_hand_visible(id):
		return 0.0
	if InputManager.is_hand_resting(id):
		return ALPHA_RESTING
	if not InputManager.is_hand_tracked(id):
		return ALPHA_FROZEN
	return 1.0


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


func _clamp_art(hand: Sprite2D, point: Vector2) -> Vector2:
	if hand == null or hand.texture == null:
		return point
	var half := hand.texture.get_size() * hand.scale.abs() * 0.5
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

	for id: StringName in _pointers:
		var entry: Dictionary = _pointers[id]
		var shown := want_hand and InputManager.is_hand_visible(id)
		(entry["hand"] as Sprite2D).visible = shown
		var ring := entry["ring"] as CanvasItem
		if ring != null and not shown:
			ring.visible = false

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
