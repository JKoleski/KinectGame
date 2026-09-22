## A thing in the 3D world the cursor can be over.
##
## This is the base every pointing interaction in the game sits on. It knows one
## fact: whether the cursor is inside its radius right now, and it announces the
## two moments that changes. It does not time anything, score anything, or draw
## anything.
##
## [b]Targets are hit in screen space, not world space.[/b] The node's origin is
## projected to the screen with [method Camera3D.unproject_position] and tested
## against [member screen_radius], a number of PIXELS. Nothing is raycast into
## the scene and there is no collision shape.
##
## That is an accessibility decision, not a shortcut. What a player with limited
## motor control can actually hit is a number of pixels on the display. A sphere
## in world space would make the same object easy to select up close and nearly
## impossible further down the street, so the precision the game demanded would
## change every time the camera moved. Projecting the origin and testing a fixed
## pixel radius keeps every target the same difficulty wherever it sits, which is
## what the 140 px floor is for.
##
## A target whose origin is behind the camera is never hittable. That is checked
## before the distance, because [method Camera3D.unproject_position] happily
## returns a plausible-looking point for something behind the lens.
class_name Interactable
extends Node3D

signal focus_entered()
signal focus_exited()
signal interacted()

@export var enabled: bool = true:
	set = set_enabled

## Radius in SCREEN PIXELS at 1920x1080, never world units. The project floor is
## 140 px for anything the player must actually hit; this base class allows
## smaller because it is also used for passive hover regions.
@export var screen_radius: float = 140.0

## When true the node reads the cursor itself every frame. Turn it off and drive
## it with [method feed_cursor] instead, which is what a minigame does when it
## wants to test a target against something other than the live hand.
@export var auto_track_cursor: bool = true

## Camera to project against. Left empty the node uses the viewport's current
## 3D camera, which is the right answer in every scene that has one camera.
@export var camera_path: NodePath

var _focused: bool = false
var _cursor: Vector2 = Vector2.ZERO
var _camera: Camera3D = null


func _ready() -> void:
	set_process(auto_track_cursor)


func _process(_delta: float) -> void:
	feed_cursor(current_cursor_position())


func set_enabled(v: bool) -> void:
	if v == enabled:
		return
	enabled = v
	if not enabled and _focused:
		_focused = false
		focus_exited.emit()


## Is the cursor, in screen pixels, inside this target's screen radius?
##
## Pass a camera explicitly when testing, or leave it null to use the viewport's
## current one.
func contains_cursor(cursor: Vector2, camera: Camera3D = null) -> bool:
	if not enabled:
		return false
	var cam := camera if camera != null else get_camera()
	if cam == null or not is_instance_valid(cam):
		return false
	if cam.is_position_behind(global_position):
		return false
	return cam.unproject_position(global_position).distance_to(cursor) <= screen_radius


## Where this target's origin lands on the screen, in pixels.
##
## Meaningless for a target behind the camera; ask [method is_on_screen] first.
func screen_position(camera: Camera3D) -> Vector2:
	var cam := camera if camera != null else get_camera()
	if cam == null or not is_instance_valid(cam):
		return Vector2.ZERO
	return cam.unproject_position(global_position)


## False when the origin is behind the camera, which is the one case where a
## projected position is a lie.
func is_on_screen(camera: Camera3D = null) -> bool:
	var cam := camera if camera != null else get_camera()
	if cam == null or not is_instance_valid(cam):
		return false
	return not cam.is_position_behind(global_position)


## The camera this target projects against: the exported one if set, otherwise
## whatever the viewport is currently rendering with.
func get_camera() -> Camera3D:
	if not camera_path.is_empty():
		var explicit := get_node_or_null(camera_path) as Camera3D
		if explicit != null:
			return explicit
	if _camera != null and is_instance_valid(_camera) and _camera.is_current():
		return _camera
	var viewport := get_viewport()
	if viewport == null:
		return null
	_camera = viewport.get_camera_3d()
	return _camera


func is_focused() -> bool:
	return _focused


## The last cursor position this node was given, in screen pixels.
func get_cursor() -> Vector2:
	return _cursor


## Push a cursor position in screen pixels and let the node work out whether
## focus changed.
func feed_cursor(cursor: Vector2) -> void:
	_cursor = cursor
	var inside := contains_cursor(cursor)
	if inside == _focused:
		return
	_focused = inside
	if _focused:
		focus_entered.emit()
	else:
		focus_exited.emit()


## Fire the interaction directly. Dwell completion calls this; so can a debug key.
func interact() -> void:
	if not enabled:
		return
	interacted.emit()


## Where the player's hand is, in screen pixels.
func current_cursor_position() -> Vector2:
	return normalized_to_screen(get_viewport(), InputManager.get_normalized_hand_position())


## Normalized 0..1 hand position to a point on the screen, in pixels.
##
## x grows to the player's right and y grows upward, which is the opposite of
## screen y, hence the flip. This is the same space
## [method Camera3D.unproject_position] returns, so a projected target and the
## hand cursor are directly comparable with no further transform.
static func normalized_to_screen(viewport: Viewport, normalized: Vector2) -> Vector2:
	if viewport == null:
		return Vector2.ZERO
	var size := viewport.get_visible_rect().size
	return Vector2(
		clampf(normalized.x, 0.0, 1.0) * size.x,
		(1.0 - clampf(normalized.y, 0.0, 1.0)) * size.y
	)
