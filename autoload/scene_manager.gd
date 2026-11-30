## Every scene change goes through here, so nothing else has to know a path.
## A missing scene is reported on screen while the current one keeps running, instead of a black window.
extends Node

## Emitted when a requested scene is not on disk.
signal scene_unavailable(id: StringName, path: String)

const CALIBRATION_SCENE: String = "res://addons/utfpr_kinect/ui/calibration.tscn"
const SETTINGS_SCENE: String = "res://scenes/settings.tscn"
const LOBBY_SCENE: String = "res://addons/utfpr_kinect/ui/lobby.tscn"
const NO_TOUCH_SCENE: String = "res://addons/utfpr_kinect/ui/no_touch_editor.tscn"
const HUB_SCENE: String = "res://scenes/hub.tscn"
const CREDITS_SCENE: String = "res://scenes/credits.tscn"
const HUB_ID: StringName = &"hub"
const CREDITS_ID: StringName = &"credits"
const MENU_MUSIC: StringName = &"menu"
const Minigames = preload("res://data/minigames.gd")
const BASE_CANVAS := Vector2(1920.0, 1080.0)
## Smallest canvas-to-window scale in a minigame. A smaller window gets a smaller canvas instead, so 24 px text stays at least 18 px on screen.
const MIN_CANVAS_SCALE := 0.75

## Explicit id to path overrides, for tests or a scene that moves.
var _registered: Dictionary = {}
var _notice: CanvasLayer = null
var _current: StringName = &""
## Where Settings and the lobby send the player back to: the hub or the last minigame opened.
var _return_target: StringName = HUB_ID
## Only the minigames lay out for a small canvas; the module screens assume 1920 x 1080 or larger.
var _readable_canvas := false
## The window mode fullscreen returns to.
var _windowed_mode := Window.MODE_WINDOWED


func _ready() -> void:
	_fit_window_to_screen()
	get_tree().root.size_changed.connect(_fit_canvas)
	_fit_canvas()


## Alt+Enter toggles fullscreen. Handled in _input so a focused button does not also take the Enter.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.alt_pressed:
		return
	if key.keycode != KEY_ENTER and key.keycode != KEY_KP_ENTER:
		return
	get_viewport().set_input_as_handled()
	toggle_fullscreen()


func toggle_fullscreen() -> void:
	var window := get_tree().root
	if window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		window.mode = _windowed_mode
	else:
		_windowed_mode = window.mode
		window.mode = Window.MODE_FULLSCREEN


## A 1920 x 1080 window on a 1080 p screen runs under the taskbar and past the
## bottom edge, which hides the bin row and every bottom tile. Such a window is
## maximized instead, so the OS fits it to the usable area.
func _fit_window_to_screen() -> void:
	var window := get_tree().root
	if DisplayServer.get_name() == "headless" or window.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var outer := window.get_size_with_decorations()
	if outer.x > usable.size.x or outer.y > usable.size.y:
		window.mode = Window.MODE_MAXIMIZED


## A minigame calls this while it is on screen, so its HUD and cards use their small layouts on a small window.
func use_readable_canvas(on: bool) -> void:
	_readable_canvas = on
	_fit_canvas()


func _fit_canvas() -> void:
	var window := get_tree().root
	var real := Vector2(window.size)
	var scale := minf(real.x / BASE_CANVAS.x, real.y / BASE_CANVAS.y)
	var canvas := BASE_CANVAS
	# A headless run reports a tiny window; the suites lay out against the full canvas.
	var headless := DisplayServer.get_name() == "headless"
	if _readable_canvas and not headless and scale > 0.0 and scale < MIN_CANVAS_SCALE:
		canvas = (real / MIN_CANVAS_SCALE).floor()
	if window.content_scale_size != Vector2i(canvas):
		window.content_scale_size = Vector2i(canvas)


## Lets another part of the project point an id at a path of its own choosing.
func register_scene(id: StringName, path: String) -> void:
	if String(id).is_empty() or path.is_empty():
		return
	_registered[id] = path


func open_calibration() -> void:
	_go(&"calibration", _registered.get(&"calibration", CALIBRATION_SCENE))


func open_settings() -> void:
	_go(&"settings", _registered.get(&"settings", SETTINGS_SCENE))


## The no-touch areas editor. It returns to Settings, where it is opened from.
func open_no_touch() -> void:
	_go(&"no_touch", _registered.get(&"no_touch", NO_TOUCH_SCENE))


func open_credits() -> void:
	_go(CREDITS_ID, _registered.get(CREDITS_ID, CREDITS_SCENE))


func open_hub() -> void:
	_go(HUB_ID, _registered.get(HUB_ID, HUB_SCENE))


## Opens a minigame by its id in data/minigames.gd. An unknown id is reported like a missing scene.
func open_minigame(id: StringName) -> void:
	_go(id, _registered.get(id, Minigames.scene_path(id)))


## Start and Back both return to the return target.
func open_lobby() -> void:
	_go(&"lobby", _registered.get(&"lobby", LOBBY_SCENE))


func get_current_scene_id() -> StringName:
	return _current


func get_return_target() -> StringName:
	return _return_target


## Sets where Settings and the lobby return to. Only the hub or a registry id is accepted.
func set_return_target(id: StringName) -> void:
	if id == HUB_ID or Minigames.is_registered(id):
		_return_target = id


## Opens the hub or the minigame the player came from.
func open_return_target() -> void:
	if _return_target == HUB_ID:
		open_hub()
	else:
		open_minigame(_return_target)


func _go(id: StringName, path: String) -> void:
	if path.is_empty() or not ResourceLoader.exists(path):
		_report_missing(id, path)
		return

	_clear_notice()
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		_report_missing(id, path)
		return
	_current = id
	set_return_target(id)
	AudioManager.stop_instruction()
	_play_music_for(id)
	# The new scene is in the tree once scene_changed fires.
	await get_tree().scene_changed
	connect_screen(get_tree().current_scene)


## Settings, the lobby and calibration keep whatever is playing, so a game's track carries on behind them.
func _play_music_for(id: StringName) -> void:
	if id == HUB_ID or id == CREDITS_ID:
		AudioManager.play_music(MENU_MUSIC)
	elif Minigames.is_registered(id):
		AudioManager.play_music(Minigames.find(id).get("music", id))


## Routes a module screen's "done" signal: calibration to the hub, the lobby to the return target. Safe to call on any node and more than once.
func connect_screen(node: Node) -> void:
	if node is UTFKctCalibrationUI:
		var calibration := node as UTFKctCalibrationUI
		if not calibration.finished.is_connected(_on_calibration_finished):
			calibration.finished.connect(_on_calibration_finished)
	elif node is UTFKctPlayLobby:
		var lobby := node as UTFKctPlayLobby
		if not lobby.closed.is_connected(_on_lobby_closed):
			lobby.closed.connect(_on_lobby_closed)
	elif node is UTFKctNoTouchEditor:
		var editor := node as UTFKctNoTouchEditor
		if not editor.closed.is_connected(open_settings):
			editor.closed.connect(open_settings)


func _on_calibration_finished(_skipped: bool) -> void:
	open_hub()


func _on_lobby_closed(_start: bool) -> void:
	open_return_target()


func _report_missing(id: StringName, path: String) -> void:
	push_warning("SceneManager: \"%s\" is missing (%s)." % [String(id), path])
	scene_unavailable.emit(id, path)
	_show_notice(id, path)


## Deliberately plain: a build-time signpost, not part of the game.
func _show_notice(id: StringName, path: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_clear_notice()

	_notice = CanvasLayer.new()
	_notice.name = "SceneNotice"
	_notice.layer = 128

	var background := ColorRect.new()
	background.color = Color(0.043, 0.059, 0.078, 0.94)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_child(background)

	var label := Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 56)
	label.add_theme_color_override("font_color", Color(1, 1, 1))
	label.text = "Scene missing\n\n%s\n%s\n\nF1 debug overlay   F2 recalibrate" % [
		String(id), path
	]
	_notice.add_child(label)

	get_tree().root.add_child(_notice)


func _clear_notice() -> void:
	if _notice != null and is_instance_valid(_notice):
		_notice.queue_free()
	_notice = null
