## The shape every activity in the game has, so no activity has to have it twice.
##
## The state machine, the instruction on screen and in the ear, waiting for a
## player who has stepped out of view, switching the targets off the moment the
## task is done, and handing back to [GameManager] all live here. A subclass
## overrides [method _on_activate] and usually nothing else, which is why the
## seven minigames in this project are each well under a hundred lines.
##
## Three rules are enforced here rather than trusted to subclasses:
##
## 1. Input is off outside [constant State.ACTIVE]. A player who keeps swiping
##    during the celebration cannot complete the activity twice.
## 2. Losing the player is not a failure. The activity pauses in
##    WAITING_FOR_PLAYER with the instruction still on screen and resumes where
##    it was, with nothing lost and nothing said about it.
## 3. Completion fires once. [CompletionTrigger] owns that and this never
##    second-guesses it.
##
## There is no failure branch, no timer the player is racing and no path out of
## the activity that is not success. [member success_hold] is a pause to watch
## the water start flowing, not a clock.
class_name MinigameController
extends Node3D

enum State { INACTIVE, INTRO, WAITING_FOR_PLAYER, ACTIVE, SUCCESS, OUTRO, COMPLETE }

signal state_changed(state: int)
signal progress_changed(progress: float)
signal completed(minigame_id: StringName)

@export var definition: MinigameDefinition

## Start as soon as the scene is ready. Off only for a test that wants to set
## something up first.
@export var auto_start: bool = true

## Seconds the finished scene stays on screen so the player sees what their
## action did. Nothing is being measured during it and nothing can be lost.
@export var success_hold: float = 2.2

## Tell GameManager when the activity is done, which is what advances the
## session. A scene opened on its own for a test leaves this off.
@export var hand_back_to_session: bool = true

var state: int = State.INACTIVE

var _trigger: CompletionTrigger
var _feedback: FeedbackEmitter
var _gated: Array[Node] = []
var _input_enabled: bool = false
var _activated_once: bool = false
var _finished: bool = false
var _paused: bool = false


func _ready() -> void:
	_trigger = CompletionTrigger.new()
	_trigger.name = "Completion"
	_trigger.required_count = maxi(1, definition.required_actions if definition != null else 1)
	_trigger.completed.connect(_on_objective_complete)
	_trigger.progress_changed.connect(_on_trigger_progress)
	add_child(_trigger)

	_feedback = FeedbackEmitter.new()
	_feedback.name = "Feedback"
	_feedback.channel = minigame_id()
	add_child(_feedback)

	_collect_gated_nodes(self)
	_set_input_enabled(false)
	_apply_reduced_motion(self)

	InputManager.player_detected.connect(_on_player_detected)
	InputManager.player_lost.connect(_on_player_lost)

	if auto_start:
		# One frame late so every child, including the instruction panel in the
		# stage instance, has finished its own _ready before it is spoken to.
		start_minigame.call_deferred()


# --- The machine --------------------------------------------------------------


func start_minigame() -> void:
	if state != State.INACTIVE:
		return
	_set_state(State.INTRO)
	show_instruction()
	_on_intro()
	_gate_on_player()


## Report one unit of the thing the activity is counting. Ignored outside
## ACTIVE, so nothing that arrives during the celebration counts twice, or
## while the pause overlay is up.
func complete_objective(amount: int = 1) -> void:
	if state != State.ACTIVE or _paused:
		return
	_trigger.report(amount)


## Change how many reported actions finish the activity. Activities whose
## count depends on the day set this during [method _on_intro]; the trigger
## keeps whatever it was handed until then.
func set_required_actions(count: int) -> void:
	if _trigger != null:
		_trigger.required_count = maxi(1, count)


## Hand back to the session. Idempotent: calling it twice cannot advance the
## session twice.
func finish_minigame() -> void:
	if _finished:
		return
	_finished = true
	_set_state(State.COMPLETE)
	clear_instruction()
	completed.emit(minigame_id())
	if hand_back_to_session:
		GameManager.notify_minigame_completed(minigame_id())


## The player has asked to stop: the pause overlay is up. Input goes off
## exactly as when the player steps out of view, and comes back exactly where
## it left off. Not a state, because pausing is not a step in the activity;
## it is the absence of one, and it can happen inside ACTIVE or
## WAITING_FOR_PLAYER alike.
func set_paused(value: bool) -> void:
	if _paused == value:
		return
	_paused = value
	if _paused:
		_set_input_enabled(false)
	elif state == State.ACTIVE or state == State.WAITING_FOR_PLAYER:
		if InputManager.is_player_tracked():
			_activate()
		else:
			_set_state(State.WAITING_FOR_PLAYER)
			_set_input_enabled(false)


func is_paused() -> bool:
	return _paused


# --- Override points ----------------------------------------------------------


## Set the opening picture up. Runs before the player can do anything.
func _on_intro() -> void:
	pass


## The player can now act. This is the one a minigame nearly always overrides.
func _on_activate() -> void:
	pass


## The activity is over and the celebration has finished.
func _on_deactivate() -> void:
	pass


## The base has just switched the whole subtree on or off. A minigame that
## deliberately shows one target at a time re-applies that here, because the
## base's enable is blanket and does not know which piece is current.
func _on_input_enabled(_enabled: bool) -> void:
	pass


## The player has done it. Show the consequence: water flowing, lights coming on.
func _on_success() -> void:
	pass


# --- Helpers a subclass may use ----------------------------------------------


func minigame_id() -> StringName:
	return definition.id if definition != null else &""


func is_input_enabled() -> bool:
	return _input_enabled and state == State.ACTIVE


func feedback() -> FeedbackEmitter:
	return _feedback


func progress() -> float:
	return _trigger.progress() if _trigger != null else 0.0


## Put the activity's own instruction back on screen. Called at the start and
## available to a subclass that changed the wording mid-activity.
func show_instruction() -> void:
	if definition == null:
		return
	instruct(definition.instruction(), definition.instruction_audio)


## Replace what the player is being asked to do. There is only ever one, so this
## replaces rather than adds.
func instruct(text: String, audio_id: StringName = &"", site: StringName = &"") -> void:
	var panel := _instruction_panel()
	if panel == null:
		return
	var where := site if not String(site).is_empty() else _site_id()
	panel.show_instruction(audio_id, text, where)


func clear_instruction() -> void:
	var panel := _instruction_panel()
	if panel != null:
		panel.clear()


## Switch every [CityBuilding] under [param root_path] on or off.
##
## Four of the seven activities end by showing the power arriving somewhere, and
## each of them was writing the same ten-line walk to find the buildings. It
## lives here instead. The base still knows nothing about what any activity
## means; it only knows how to find a node type the world layer already defines.
func power_city(root_path: NodePath, powered: bool = true) -> void:
	var root := get_node_or_null(root_path)
	if root == null:
		return
	for child in root.get_children():
		var building := child as CityBuilding
		if building != null:
			building.get_consumer().powered = powered


## Make one thing, and only one thing, ask for attention.
##
## The one-task-at-a-time rule turns into this call in almost every activity, so
## the pulse-or-stop pair is written once rather than seven times.
func point_at(highlight: Highlightable, on: bool) -> void:
	if highlight == null or not is_instance_valid(highlight):
		return
	if on:
		highlight.pulse()
	else:
		highlight.unhighlight()


# --- Internals ----------------------------------------------------------------


func _site_id() -> StringName:
	return definition.site_id if definition != null else &""


func _instruction_panel() -> InstructionPanel:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group(&"instruction_panel") as InstructionPanel


func _set_state(next: int) -> void:
	if next == state:
		return
	state = next
	state_changed.emit(state)


## Everything in the subtree that can take player input, so the base can switch
## the lot off without any subclass keeping a list. Only nodes that carry an
## `enabled` flag qualify, which is exactly Interactable and SwipeReceiver.
func _collect_gated_nodes(node: Node) -> void:
	for child in node.get_children():
		if child is Interactable or child is SwipeReceiver:
			_gated.append(child)
		_collect_gated_nodes(child)


func _set_input_enabled(value: bool) -> void:
	_input_enabled = value
	for node in _gated:
		if is_instance_valid(node):
			node.set("enabled", value)
	_on_input_enabled(value)


## Decorative movement stops dead under reduced motion, everywhere, without any
## minigame having to remember. Nothing in this game carries meaning through an
## animation alone, so holding the first frame loses nothing.
##
## The world is 3D and the interface is not, so both families are covered here:
## a billboard flipbook in the world, a sprite sheet in the HUD, and the emitters
## that a celebration might throw. Components that own their own motion
## ([TurbineAnimation], [FlowingWater], [Highlightable]) read the profile
## themselves and are deliberately not touched from here.
func _apply_reduced_motion(node: Node) -> void:
	if not AccessibilityManager.is_reduced_motion():
		return
	for child in node.get_children():
		if child is AnimatedSprite3D:
			(child as AnimatedSprite3D).speed_scale = 0.0
		elif child is AnimatedSprite2D:
			(child as AnimatedSprite2D).speed_scale = 0.0
		elif child is GPUParticles3D:
			(child as GPUParticles3D).emitting = false
		_apply_reduced_motion(child)


func _gate_on_player() -> void:
	if InputManager.is_player_tracked():
		_activate()
		return
	_set_state(State.WAITING_FOR_PLAYER)
	_set_input_enabled(false)


func _activate() -> void:
	if _paused:
		return
	_set_state(State.ACTIVE)
	_set_input_enabled(true)
	if _activated_once:
		return
	_activated_once = true
	_on_activate()


func _on_player_detected() -> void:
	if state == State.WAITING_FOR_PLAYER:
		_activate()


## Stepping out of view pauses the activity and says nothing about it. The
## cursor already explains where the player went; this layer does not scold.
## A pause held through a lost player stays a pause: the un-pause path asks
## the input layer who is tracked before it hands control back.
func _on_player_lost() -> void:
	if state != State.ACTIVE or _paused:
		return
	_set_state(State.WAITING_FOR_PLAYER)
	_set_input_enabled(false)


func _on_trigger_progress(done: int, required: int) -> void:
	progress_changed.emit(clampf(float(done) / float(maxi(1, required)), 0.0, 1.0))


func _on_objective_complete() -> void:
	if state != State.ACTIVE:
		return
	_set_state(State.SUCCESS)
	_set_input_enabled(false)
	_feedback.emit_success()
	AudioManager.play_sfx(&"minigame_success")
	if definition != null:
		instruct(definition.completion(), definition.completion_audio)
	_on_success()
	_begin_outro()


func _begin_outro() -> void:
	var hold := maxf(0.0, success_hold)
	if hold <= 0.0 or not is_inside_tree():
		_finish_outro()
		return
	get_tree().create_timer(hold).timeout.connect(_finish_outro)


func _finish_outro() -> void:
	if _finished or state == State.OUTRO:
		return
	_set_state(State.OUTRO)
	_on_deactivate()
	finish_minigame()
