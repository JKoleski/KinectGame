## Who drives the cursors while a Kinect is connected: the sensor or the mouse.
##
## KINECT: a Kinect is the active adapter and a tracked body has a hand on
## screen; the OS cursor is hidden and the mouse is ignored. MOUSE: everything
## else. With no Kinect connected it is always MOUSE and the mouse works
## exactly as before; with one connected, MOUSE means the mouse adapter drives
## the single pipeline while the roster keeps reading Kinect.
##
## This object only keeps the timing rules. UTFKctInputManager feeds it the facts
## (is a Kinect connected, are its hands on screen, did the mouse move) and
## reacts to [signal state_changed]; it never reads an adapter itself.
extends RefCounted

signal state_changed(state: StringName)

const KINECT: StringName = &"kinect"
const MOUSE: StringName = &"mouse"
## KINECT gives way to MOUSE once no Kinect hand has been on screen for this
## long, so one dropped frame or a hand briefly out of view does not flip it.
const HANDS_GONE_SECONDS: float = 1.0
## MOUSE gives way to KINECT once Kinect hands are on screen and the mouse has
## not moved or clicked for this long.
const MOUSE_STILL_SECONDS: float = 1.5
## In KINECT, mouse travel adding up to this fraction of the viewport diagonal
## within MOUSE_TRAVEL_WINDOW_SECONDS takes control (about 88 px at
## 1920x1080). A desk bump moves a few pixels and does not count. Any mouse
## button press takes control at once.
const MOUSE_TRAVEL_FRACTION: float = 0.04
const MOUSE_TRAVEL_WINDOW_SECONDS: float = 0.5

var state: StringName = MOUSE
## True after control fell to the mouse without the mouse being touched (the
## Kinect player left, or a Kinect just connected). The single pipeline is then
## untracked, exactly as a Kinect with nobody in front: no cursor, no press, no
## calibration sample. Any mouse motion or click wakes it; the hands are gone
## already, so no travel threshold applies.
var dormant: bool = false
## What the hand-off asked of the OS cursor. Headless display servers ignore
## Input.mouse_mode, so tests read this instead.
var os_cursor_hidden: bool = false

## Last time a Kinect hand was on screen, -1 for never.
var _hands_seen_ms: int = -1
## Last mouse motion or button press, -1 for never.
var _mouse_used_ms: int = -1
## Recent mouse travel in KINECT, as [ms, pixels] pairs inside the window.
var _travel: Array = []


## Starts the timing over for a new arbitration winner. A Kinect that just
## connected starts with the mouse in control but dormant, until hands show up
## or someone touches the mouse. [param forget_mouse] also forgets the last
## mouse use.
func restart(kinect: bool, forget_mouse: bool = false) -> void:
	_hands_seen_ms = -1
	if forget_mouse:
		_mouse_used_ms = -1
	_travel.clear()
	dormant = kinect
	if not kinect:
		set_state(MOUSE)


## One frame of the rule. [param hands] is true while a tracked Kinect body has
## a hand on screen.
func update(kinect: bool, hands: bool, now_ms: int) -> void:
	if not kinect:
		set_state(MOUSE)
		return
	if hands:
		_hands_seen_ms = now_ms
	if state == KINECT:
		if _hands_seen_ms < 0 or now_ms - _hands_seen_ms >= int(HANDS_GONE_SECONDS * 1000.0):
			# The player left. The mouse gets control but stays untracked until
			# touched.
			dormant = true
			set_state(MOUSE)
	elif hands and (_mouse_used_ms < 0 or now_ms - _mouse_used_ms >= int(MOUSE_STILL_SECONDS * 1000.0)):
		set_state(KINECT)


func note_mouse_motion(pixels: float, now_ms: int, viewport_diagonal: float) -> void:
	if pixels <= 0.0:
		return
	_mouse_used_ms = now_ms
	dormant = false
	if state != KINECT:
		return
	_travel.append([now_ms, pixels])
	var window_ms := int(MOUSE_TRAVEL_WINDOW_SECONDS * 1000.0)
	var total := 0.0
	var kept: Array = []
	for sample: Array in _travel:
		if now_ms - int(sample[0]) <= window_ms:
			kept.append(sample)
			total += float(sample[1])
	_travel = kept
	if total >= viewport_diagonal * MOUSE_TRAVEL_FRACTION:
		set_state(MOUSE)


func note_mouse_press(now_ms: int) -> void:
	_mouse_used_ms = now_ms
	dormant = false
	set_state(MOUSE)


func set_state(next: StringName) -> void:
	if next == state:
		return
	state = next
	_travel.clear()
	set_os_cursor_hidden(next == KINECT)
	state_changed.emit(next)


func set_os_cursor_hidden(hidden: bool) -> void:
	if hidden == os_cursor_hidden:
		return
	os_cursor_hidden = hidden
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if hidden else Input.MOUSE_MODE_VISIBLE
