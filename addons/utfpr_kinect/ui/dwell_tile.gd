## A large panel the player activates by holding their hand over it.
##
## Dwell is the only selection gesture the game has, so a settings screen that
## needed a mouse would lock out exactly the players the settings are for. Every
## tile here is operated the same way as everything else in the game.
##
## Either hand can operate a tile. The tile claims one hand while that hand is
## over it and hands the claim back on the way out. UTFKctInputManager runs the hold
## per hand, which means the tile inherits the player's own dwell duration and
## the same drift tolerance as gameplay without reimplementing any of it. A
## tile holds at most one hand at a time: a second hand over the same tile only
## lights the focus ring, so two hands can never fire it twice. If the charging
## hand leaves, the other hand takes over and starts its own hold.
##
## The same rules cover several players. Tiles read UTFKctInputManager's pointers:
## the two hands in single-player, or one pointer per seated player (two in
## both-hands mode) once a seat is taken. The first pointer to charge owns the
## tile, every other pointer over it only lights the focus ring, and when the
## owner leaves another pointer takes over. Spectators have no pointer.
##
## A hand at the player's side is "resting" (UTFKctInputManager.REST_ENTER_Y) and is
## ignored entirely, so an arm hanging down cannot charge tiles near the bottom
## edge. A hand frozen for a moment (not TRACKED) still counts as over the tile
## for arming, so one flickering frame is never read as the hand leaving.
##
## A tile is born disarmed. It only accepts a hold once no hand has been over it
## and it has existed for ARM_DELAY. Without that, a new page or picker that
## appears under a raised hand would fire the tile beneath it the moment it is
## built, and one hold would turn into two choices. The same rule re-arms a
## tile after it fires: every hand has to leave first.
class_name UTFKctDwellTile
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

const CHECK_ICON := preload("res://addons/utfpr_kinect/ui/theme/icons/gi_checkmark.png")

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
## Hand id -> true for each hand over the tile this frame.
var _inside: Dictionary = {}
## False until the cursor has been outside the tile, and again after every
## activation until the hand leaves. A hand resting on a tile that already
## fired cannot fire it again, and a value tile cannot race through options.
var _armed: bool = false
var _seen_outside: bool = false
var _age: float = 0.0
var _charge: float = 0.0
var _flash: float = 0.0

## Live tiles by target id, so a tile can tell whether a hand's current owner
## is a neighbour that still has that hand.
static var _live: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	theme_type_variation = _VARIATIONS[kind]
	custom_minimum_size = Vector2(
		maxf(custom_minimum_size.x, MINIMUM_SIDE),
		maxf(custom_minimum_size.y, MINIMUM_SIDE)
	)
	UTFKctInputManager.hand_dwell_completed.connect(_on_hand_dwell_completed)
	UTFKctInputManager.hand_dwell_progress_changed.connect(_on_hand_dwell_progress)
	UTFKctInputManager.hand_dwell_cancelled.connect(_on_hand_dwell_cancelled)
	set_process(true)


func _enter_tree() -> void:
	if not String(target_id).is_empty():
		_live[target_id] = self


func _exit_tree() -> void:
	_release()
	if _live.get(target_id) == self:
		_live.erase(target_id)


func _process(delta: float) -> void:
	var live := enabled and is_visible_in_tree()
	var inside: Dictionary = {}
	var pointing: Dictionary = {}
	for hand: StringName in UTFKctInputManager.get_pointer_ids():
		inside[hand] = live and contains_hand(hand)
		pointing[hand] = bool(inside[hand]) and UTFKctInputManager.is_hand_pointing(hand)
	_step_hands(inside, delta, pointing)


## Single-hand form of [method _step_hands], kept so tests can drive the state
## machine with one boolean. It stands for the right hand, the mouse's hand.
func _step(inside: bool, delta: float) -> void:
	_step_hands({&"left": false, &"right": inside}, delta)


## One frame of the tile's state machine, split out so tests can drive it
## without real hands. [param inside] maps pointer id to "over this tile" (a
## present hand, possibly frozen). [param pointing] maps hand id to "over this
## tile and TRACKED": only those hands may make a new claim, so a frozen hand
## can never take the tile from a hand that is really there. Null treats every
## inside hand as pointing.
func _step_hands(inside: Dictionary, delta: float, pointing = null) -> void:
	if pointing == null:
		pointing = inside
	_age += delta
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()

	_inside = inside.duplicate()
	var any_inside := false
	for hand: StringName in _inside:
		if bool(_inside[hand]):
			any_inside = true
		elif UTFKctInputManager.get_hand_owner(hand) == target_id:
			# This hand left; a hand that is not over the tile cannot hold it.
			UTFKctInputManager.set_hand_owner(hand, &"")

	if any_inside != _focused:
		_focused = any_inside
		queue_redraw()
		focus_changed.emit(_focused)

	if not any_inside:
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

	if not String(UTFKctInputManager.get_target_hand(target_id)).is_empty():
		return
	# The right hand first when it is one of the pointers, so a tie between
	# two fresh hands is stable; then the pointers in the order given.
	var order: Array[StringName] = []
	if inside.has(&"right"):
		order.append(&"right")
	for hand: StringName in inside:
		if not hand in order:
			order.append(hand)
	for hand in order:
		if not bool(pointing.get(hand, false)):
			continue
		# Sticky claim, per hand. In the strip where two tiles' forgiveness
		# margins overlap, the tile that already has this hand keeps it; the
		# neighbour waits until that tile loses the hand and lets go.
		var holder = _live.get(UTFKctInputManager.get_hand_owner(hand))
		if holder != null and holder != self and is_instance_valid(holder) \
				and not holder.is_queued_for_deletion() and holder.has_hand(hand):
			continue
		_live[target_id] = self
		if UTFKctInputManager.set_hand_owner(hand, target_id):
			return


## Screen-space hit test for one hand. Deliberately a rectangle rather than a
## circle: the tile is a rectangle, and a player aiming at its corner should not
## find a dead spot there. A resting or vanished hand is never inside.
func contains_hand(hand: StringName) -> bool:
	var viewport := get_viewport()
	if viewport == null or not UTFKctInputManager.is_hand_present(hand):
		return false
	var point := UTFKctHandCursor.to_screen(
		UTFKctInputManager.get_hand_cursor(hand),
		viewport.get_visible_rect().size
	)
	return get_global_rect().grow(EDGE_FORGIVENESS).has_point(point)


## True when any pointer is over the tile.
func contains_cursor() -> bool:
	for hand: StringName in UTFKctInputManager.get_pointer_ids():
		if contains_hand(hand):
			return true
	return false


## Whether this hand was over the tile on its last frame.
func has_hand(hand: StringName) -> bool:
	return _focused and bool(_inside.get(hand, false))


func is_focused() -> bool:
	return _focused


func is_armed() -> bool:
	return _armed


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_release()


func _release() -> void:
	var hand := UTFKctInputManager.get_target_hand(target_id)
	if not String(hand).is_empty():
		UTFKctInputManager.set_hand_owner(hand, &"")


func _on_hand_dwell_progress(_hand: StringName, progress_id: StringName, progress: float) -> void:
	if progress_id == target_id and _armed:
		_set_charge(progress)


func _on_hand_dwell_cancelled(_hand: StringName, cancelled_id: StringName) -> void:
	if cancelled_id == target_id:
		_set_charge(0.0)


func _on_hand_dwell_completed(_hand: StringName, completed_id: StringName) -> void:
	_on_dwell_completed(completed_id)


func _on_dwell_completed(completed_id: StringName) -> void:
	if completed_id != target_id or not enabled or not _armed:
		return
	_armed = false
	# Every hand has to leave before this tile can fire again.
	_seen_outside = false
	_set_charge(0.0)
	_release()
	if not UTFKctAccessibilityManager.is_reduced_motion():
		_flash = FLASH_TIME
	queue_redraw()
	UTFKctHost.play_sfx(&"confirm")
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
