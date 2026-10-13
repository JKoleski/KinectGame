## Example scene: touch the four corners.
##
## Phase 1: touch all four corners with the LEFT hand. The right hand does not
## count. Phase 2: the same with the RIGHT hand. Then a done screen shows the
## time for each phase and offers a restart.
##
## This is teaching code for addons/utfpr_kinect/docs/KINECT_INTEGRATION.md. It reads everything it
## needs from the UTFKctInputManager autoload and never touches an adapter or the
## bridge, so the same scene runs from Kinect v1, Kinect v2, SimBridge, or the
## mouse.
##
## Run it on its own with F6 in the editor, or from a terminal:
##   godot --path . res://addons/utfpr_kinect/examples/four_corners/four_corners.tscn
extends Control

## A hand must stay on a corner this long before the corner counts, so a hand
## that only passes through on its way somewhere else does not score.
const HOLD_SECONDS := 0.4

## Corner centres in UTFKctInputManager's normalized space: 0..1 on both axes,
## x grows to the player's right, y grows UP. Order: top-left, top-right,
## bottom-left, bottom-right. Kept 0.1 in from the edge so a player whose
## calibrated reach ends exactly at 0 or 1 can still cover the whole target.
const CORNERS: Array[Vector2] = [
	Vector2(0.1, 0.9),
	Vector2(0.9, 0.9),
	Vector2(0.1, 0.1),
	Vector2(0.9, 0.1),
]
## Target radius as a fraction of the shorter screen side.
const CORNER_RADIUS := 0.09

## The module's calibration screen. F2 opens it on top of this scene when no
## host game handles F2 (see _ready).
const CALIBRATION_SCENE := preload("res://addons/utfpr_kinect/ui/calibration.tscn")

## The id this scene uses when a hand claims UTFKctInputManager's dwell for the
## restart button. Any unique StringName works.
const RESTART_ID := &"four_corners_restart"

const LEFT_COLOUR := Color("4fc3f7")
const RIGHT_COLOUR := Color("ffb74d")
const DONE_COLOUR := Color("66bb6a")

enum Phase { LEFT, RIGHT, DONE }

var phase: Phase = Phase.LEFT
## One bool per entry in CORNERS, true once the active hand has held it.
var corners_done: Array[bool] = [false, false, false, false]
## Seconds spent in each phase. Index 0 is the left phase, 1 the right.
var phase_times: Array[float] = [0.0, 0.0]
## The corner the active hand is on right now, or -1, and how long it has
## been there.
var holding_corner := -1
var hold_time := 0.0

## Hand positions in SCREEN pixels, keyed &"left" and &"right". A hand that
## is missing this frame is missing from the dictionary.
var _hands_px: Dictionary = {}
var _tracked := false

## Mouse fallback only. UTFKctInputManager reports the mouse as the right hand and
## has no left hand to offer (is_hand_tracked(&"left") stays false). This scene lets
## Tab relabel the mouse as the left hand so both phases can be tried at a
## desk. It is a local practice aid, not an UTFKctInputManager feature.
var _mouse_plays := &"right"

## The calibration screen while F2 has it open, else null.
var _calibration: Node = null

@onready var _instruction: Label = $Instruction
@onready var _hint: Label = $Hint
@onready var _lost: Label = $Lost
@onready var _done_panel: Control = $DonePanel
@onready var _results: Label = $DonePanel/Results
@onready var _restart_button: Panel = $DonePanel/RestartButton
## Last child in the scene, so the hand cursors draw above every label and
## above the done panel.
@onready var _hand_layer: Control = $HandLayer


func _ready() -> void:
	# Running this scene directly (F6) skips ui/boot.gd, which normally does
	# these two things. Both are safe to repeat.
	# The F1 debug overlay installs itself on the window root.
	var overlay := UTFKctDebugOverlay.install(get_tree()) as UTFKctDebugOverlay
	# F2 only asks for calibration; the host decides how to show it. A game
	# that runs this scene has connected its own handler already. On its own,
	# the scene opens the calibration screen on top of itself.
	if overlay.recalibrate_requested.get_connections().is_empty():
		overlay.recalibrate_requested.connect(open_calibration)
	# Load the player's calibrated reach from the profile file
	# (utfpr_kinect/storage/profile_path). Without this the default profile is
	# used, which suits the mouse but not a real player.
	UTFKctAccessibilityManager.load_profile()

	# Tracking signals. player_detected fires when a body appears, player_lost
	# when it leaves. The mouse adapter always reports a tracked player, so with
	# the mouse neither fires after startup.
	UTFKctInputManager.player_detected.connect(_on_player_detected)
	UTFKctInputManager.player_lost.connect(_on_player_lost)
	# The source can change mid-session: a bridge starts streaming and takes
	# over from the mouse, or stops and hands control back.
	UTFKctInputManager.adapter_changed.connect(_on_adapter_changed)
	# UTFKctInputManager's own per-hand dwell. This scene uses it for the restart
	# button only (see _update_restart).
	UTFKctInputManager.hand_dwell_completed.connect(_on_hand_dwell_completed)

	_hand_layer.draw.connect(_draw_hands)

	# Read the starting state once. The signals only report changes.
	_tracked = UTFKctInputManager.is_player_tracked()
	restart()


func _exit_tree() -> void:
	# Give the hand back so a dwell cannot keep running for a node that is
	# gone. UTFKctInputManager is an autoload and outlives this scene.
	_release_restart()


func _process(delta: float) -> void:
	# Calibration has the hands. Nothing here moves until it finishes.
	if is_instance_valid(_calibration):
		return
	_hands_px = _read_hands()
	step(_hands_px, _tracked, delta)
	_update_restart()
	_update_labels()
	queue_redraw()
	_hand_layer.queue_redraw()


## Ask UTFKctInputManager where the hands are and convert them to screen pixels.
func _read_hands() -> Dictionary:
	# get_hand_ids() is [&"left", &"right"]. For each hand:
	# - is_hand_tracked() is true while the sensor sees that hand this frame. It
	#   is false when the sensor only infers the hand (for example when it is
	#   hidden behind the body) and for both hands when nobody is tracked, so a
	#   hand can be missing from the dictionary built here. Always use has()
	#   before reading a key.
	# - get_hand_cursor() is 0..1, scaled by the player's calibrated reach, so
	#   a player who can move 10 cm reaches the same corners as one who can
	#   move 80 cm. It is smoothed, and frozen while the hand is not tracked.
	# - x grows to the PLAYER's right. Drawing x straight onto the screen makes
	#   a mirror: raise your right hand and the right cursor moves right. Energy
	#   Slice does the same, so never flip x yourself.
	# - y grows UP, screen y grows down. UTFKctHandCursor.to_screen() does that one
	#   flip for you.
	# - With the mouse only &"right" is tracked, because the synthetic left
	#   arm just hangs at the side.
	var normalized: Dictionary = {}
	for side: StringName in UTFKctInputManager.get_hand_ids():
		if UTFKctInputManager.is_hand_tracked(side):
			normalized[side] = UTFKctInputManager.get_hand_cursor(side)

	# get_active_source() is &"kinect_v2", &"kinect_v1", or &"mouse_keyboard"
	# (UTFKctInputAdapter.SOURCE_*). SimBridge announces itself as a Kinect source.
	if UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE and normalized.has(&"right"):
		normalized = {_mouse_plays: normalized[&"right"]}

	var screen: Dictionary = {}
	for side in normalized:
		screen[side] = UTFKctHandCursor.to_screen(normalized[side], size)
	return screen


## Advance the game by one frame. [param hands] maps &"left" and &"right" to
## screen pixels. Kept apart from UTFKctInputManager so tests can feed it directly.
func step(hands: Dictionary, tracked: bool, delta: float) -> void:
	if phase == Phase.DONE:
		return
	# No player, no progress: the clock stops and a half-done hold is dropped,
	# so a flicker at the edge of the sensor's view costs nothing.
	if not tracked:
		_reset_hold()
		return

	phase_times[phase] += delta

	# Only the hand this phase asks for can score. The other hand is ignored
	# even when it sits right on a corner.
	var side := active_hand()
	if not hands.has(side):
		_reset_hold()
		return

	var corner := _corner_under(hands[side])
	if corner != holding_corner:
		# Moved onto a new corner, or off all of them: start the hold over.
		holding_corner = corner
		hold_time = 0.0
	if corner < 0:
		return

	hold_time += delta
	if hold_time >= HOLD_SECONDS:
		corners_done[corner] = true
		_reset_hold()
		if not corners_done.has(false):
			_next_phase()


## Shows the calibration screen over this scene. It saves the new reach to
## the profile itself and emits finished; then the round starts over, because
## the corners now sit somewhere else for the player's hands.
func open_calibration() -> void:
	if is_instance_valid(_calibration):
		return
	_release_restart()
	_calibration = CALIBRATION_SCENE.instantiate()
	_calibration.finished.connect(_on_calibration_finished)
	add_child(_calibration)


func is_calibrating() -> bool:
	return is_instance_valid(_calibration)


func _on_calibration_finished(_skipped: bool) -> void:
	_calibration.queue_free()
	_calibration = null
	restart()


## &"left" in phase 1, &"right" in phase 2.
func active_hand() -> StringName:
	return &"left" if phase == Phase.LEFT else &"right"


func restart() -> void:
	phase = Phase.LEFT
	phase_times = [0.0, 0.0]
	corners_done = [false, false, false, false]
	_reset_hold()
	_done_panel.visible = false
	_release_restart()


func corner_position(index: int) -> Vector2:
	return UTFKctHandCursor.to_screen(CORNERS[index], size)


func corner_radius() -> float:
	return CORNER_RADIUS * minf(size.x, size.y)


func _next_phase() -> void:
	if phase == Phase.LEFT:
		phase = Phase.RIGHT
		corners_done = [false, false, false, false]
	else:
		phase = Phase.DONE
		_done_panel.visible = true


## Index of the first corner not yet done that contains [param point], or -1.
func _corner_under(point: Vector2) -> int:
	for index in CORNERS.size():
		if corners_done[index]:
			continue
		if point.distance_to(corner_position(index)) <= corner_radius():
			return index
	return -1


func _reset_hold() -> void:
	holding_corner = -1
	hold_time = 0.0


## The done screen's restart button uses UTFKctInputManager's dwell instead of a
## local timer, to show the other way of doing a hold. Either hand can press it.
func _update_restart() -> void:
	if phase != Phase.DONE or not _tracked:
		_release_restart()
		return
	var button := _restart_button.get_global_rect()
	for hand: StringName in UTFKctInputManager.get_hand_ids():
		# is_hand_visible() is false for a hand with no cursor, such as the
		# mouse's left hand. A visible hand keeps its last cursor for a moment
		# after the sensor loses it, so one bad frame does not drop the claim.
		var cursor := UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(hand), size)
		if UTFKctInputManager.is_hand_visible(hand) and button.has_point(cursor):
			# Claim the button for this hand while the hand is over it. While
			# claimed, UTFKctInputManager counts up the player's dwell time
			# (UTFKctAccessibilityManager.get_dwell_duration(), 1.4 s by default), but
			# only while the hand is raised, and then emits hand_dwell_completed
			# with this id. A target belongs to one hand at a time, so the claim
			# is refused while the other hand holds it.
			UTFKctInputManager.set_hand_owner(hand, RESTART_ID)
		elif UTFKctInputManager.get_hand_owner(hand) == RESTART_ID:
			# Release with an empty id once the hand leaves.
			UTFKctInputManager.set_hand_owner(hand, &"")


## Lets go of the restart button, whichever hand holds it.
func _release_restart() -> void:
	var holder := UTFKctInputManager.get_target_hand(RESTART_ID)
	if not String(holder).is_empty():
		UTFKctInputManager.set_hand_owner(holder, &"")


func _on_hand_dwell_completed(_hand: StringName, target_id: StringName) -> void:
	# Other scenes may use dwell too, so check the id is ours.
	if target_id == RESTART_ID and phase == Phase.DONE:
		restart()


func _on_player_detected() -> void:
	_tracked = true


func _on_player_lost() -> void:
	_tracked = false
	_reset_hold()


func _on_adapter_changed(_source_id: StringName) -> void:
	# A new source may or may not have a player in view yet.
	_tracked = UTFKctInputManager.is_player_tracked()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if phase == Phase.DONE and (event.keycode == KEY_ENTER or event.keycode == KEY_R):
		restart()
	elif event.keycode == KEY_TAB and UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE:
		_mouse_plays = &"left" if _mouse_plays == &"right" else &"right"


# --- Presentation --------------------------------------------------------------


func _update_labels() -> void:
	# Show the message whenever tracking is lost. Gameplay already froze in step().
	_lost.visible = not _tracked
	if phase == Phase.DONE:
		_instruction.text = "Done!"
		var dwell := ""
		var holder := UTFKctInputManager.get_target_hand(RESTART_ID)
		if not String(holder).is_empty():
			dwell = "  (%d%%)" % roundi(UTFKctInputManager.get_hand_dwell_progress(holder) * 100.0)
		_results.text = "Left hand: %.1f s\nRight hand: %.1f s\n\nHold a hand on Restart, or press Enter%s" % [
			phase_times[0], phase_times[1], dwell]
	else:
		_instruction.text = "Touch all four corners with your %s hand  (%d/4)" % [
			"LEFT" if phase == Phase.LEFT else "RIGHT", corners_done.count(true)]
	# Tint the instruction with the colour of the hand it asks for.
	_instruction.add_theme_color_override("font_color",
		LEFT_COLOUR if phase == Phase.LEFT else RIGHT_COLOUR if phase == Phase.RIGHT else Color.WHITE)
	_hint.visible = UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE
	_hint.text = "Mouse plays the %s hand. Press Tab to switch." % String(_mouse_plays).to_upper()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101827"))
	if phase != Phase.DONE:
		_draw_corners()


func _draw_hands() -> void:
	for side in [&"left", &"right"]:
		if _hands_px.has(side):
			_draw_hand(side, _hands_px[side])


func _draw_corners() -> void:
	var colour := LEFT_COLOUR if phase == Phase.LEFT else RIGHT_COLOUR
	var radius := corner_radius()
	for index in CORNERS.size():
		var centre := corner_position(index)
		if corners_done[index]:
			draw_circle(centre, radius, DONE_COLOUR)
			draw_polyline(PackedVector2Array([
				centre + Vector2(-0.4, 0.0) * radius,
				centre + Vector2(-0.1, 0.3) * radius,
				centre + Vector2(0.45, -0.35) * radius,
			]), Color.WHITE, 8.0)
			continue
		draw_arc(centre, radius, 0.0, TAU, 64, colour, 6.0)
		if index == holding_corner:
			# Fill the ring as the hold completes.
			var fraction := clampf(hold_time / HOLD_SECONDS, 0.0, 1.0)
			draw_arc(centre, radius - 14.0, -PI / 2.0, -PI / 2.0 + TAU * fraction, 64, colour, 20.0)


## Left and right differ by colour AND by letter, so the cursors stay readable
## for colour-blind players. The hand the phase wants is drawn large and solid,
## the other small and faded.
func _draw_hand(side: StringName, point: Vector2) -> void:
	var active := side == active_hand() or phase == Phase.DONE
	var colour: Color = LEFT_COLOUR if side == &"left" else RIGHT_COLOUR
	var radius := 40.0 if active else 26.0
	if not active:
		colour.a = 0.4
	_hand_layer.draw_circle(point, radius, colour)
	if active:
		_hand_layer.draw_arc(point, radius + 6.0, 0.0, TAU, 48, Color.WHITE, 4.0)
	var font := ThemeDB.fallback_font
	var font_size := 40 if active else 26
	var letter := "L" if side == &"left" else "R"
	var text_size := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	_hand_layer.draw_string(font, point + Vector2(-text_size.x / 2.0, text_size.y / 3.0), letter,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("101827"))
