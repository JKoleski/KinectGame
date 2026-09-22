## Three logs in the tailrace on day one, one more for every day after, up to
## six. Two small swipes ease each log out of the intake.
##
## The controller does not move anything, does not time anything and does not
## know what a swipe is. [MovableTarget] guarantees that every push travels the
## same fixed distance however the player moved, [SwipeReceiver] turns the
## game's swipe into a local signal, and [CompletionTrigger] in the base counts.
## What is left here is: decide how many pieces today wants, point at the piece
## that is current, and turn the river on when the last one has gone.
##
## Only the current piece's receiver is enabled. A receiver is not positional, so
## three enabled receivers would all fire on one swipe. That is also the
## one-task-at-a-time rule made literal.
extends MinigameController

@export var debris_root_path: NodePath
@export var spill_water_path: NodePath
@export var river_water_path: NodePath
@export var producer_path: NodePath
@export var city_root_path: NodePath

## Pieces on the table for a given day: three on day one, one more per day,
## capped by however many the scene provides.
static func pieces_for_day(day: int, available: int) -> int:
	return mini(available, 3 + maxi(0, day - 1))

var _pieces: Array[Node3D] = []
var _active: int = 0
var _index: int = 0


func _on_intro() -> void:
	var root := get_node_or_null(debris_root_path)
	if root == null:
		return
	for piece: Node3D in root.get_children():
		_pieces.append(piece)
		_movable(piece).departed.connect(_on_piece_gone)
		_movable(piece).moved.connect(_on_piece_moved)
		_swipe(piece).swiped.connect(_on_swiped)

	# Day one is three pieces and the tutorial pacing the session was built
	# around; later days ask for more without asking for anything new.
	_active = pieces_for_day(GameManager.get_current_day(), _pieces.size())
	set_required_actions(_active)
	for i in _pieces.size():
		_pieces[i].visible = i < _active
	var river := get_node_or_null(river_water_path) as FlowingWater
	if river != null:
		river.flowing = false
	var producer := get_node_or_null(producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = 0.0


func _on_activate() -> void:
	_point_at_current()


func _on_input_enabled(_enabled: bool) -> void:
	_point_at_current()


## Whichever way the player swept, the log leaves. A one-armed player should not
## have to produce a particular direction to be understood, so the sign of the
## swipe is thrown away and the piece's own push_axis decides where it goes.
func _on_swiped(_direction: int) -> void:
	var piece := _current()
	if piece != null:
		_movable(piece).push(1)


func _on_piece_moved(step: int) -> void:
	var piece := _current()
	if piece == null:
		return
	var steps := maxi(1, _movable(piece).steps_to_clear)
	var share := (float(_index) + float(step) / float(steps)) / float(maxi(1, _active))
	var river := get_node_or_null(river_water_path) as FlowingWater
	if river != null:
		river.flowing = true
		river.flow_speed = lerpf(0.12, 0.45, share)
	var producer := get_node_or_null(producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = share
	feedback().emit_progress(share)


func _on_piece_gone() -> void:
	_index += 1
	_point_at_current()
	AudioManager.play_sfx(&"debris_cleared")
	complete_objective()


func _on_success() -> void:
	var river := get_node_or_null(river_water_path) as FlowingWater
	if river != null:
		river.flowing = true
	var producer := get_node_or_null(producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = 1.0
	power_city(city_root_path)
	AudioManager.play_sfx(&"water_flowing")


func _current() -> Node3D:
	if _index >= _active:
		return null
	return _pieces[_index] if _index < _pieces.size() else null


## Exactly one piece is live and lit. The rest stay visible but inert, so the
## player can see what is still to do without being asked to choose.
func _point_at_current() -> void:
	for i in _pieces.size():
		var live := i == _index and i < _active and is_input_enabled()
		_swipe(_pieces[i]).enabled = live
		point_at(_highlight(_pieces[i]), live)


func _movable(piece: Node3D) -> MovableTarget:
	return piece.get_node(^"Movable") as MovableTarget


func _swipe(piece: Node3D) -> SwipeReceiver:
	return piece.get_node(^"Swipe") as SwipeReceiver


func _highlight(piece: Node3D) -> Highlightable:
	return piece.get_node(^"Highlight") as Highlightable
