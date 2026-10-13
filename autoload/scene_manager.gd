## Every scene change goes through here, so nothing else has to know a path.
##
## The game has four screens: calibration, Energy Slice, settings and the Play
## together lobby. The boot scene (scenes/main.tscn) picks the first one and
## never comes back.
##
## The calibration screen and the lobby come from the utfpr_kinect module and
## never change scenes themselves. They emit a signal when the player is done,
## and connect_screen() routes both back to Energy Slice.
##
## A requested scene that is missing from disk is reported on screen in plain
## words while the current scene keeps running, instead of failing into a black
## window.
extends Node

signal transition_started(to: StringName)
signal transition_finished(to: StringName)
## Emitted when a requested scene is not on disk.
signal scene_unavailable(id: StringName, path: String)

const CALIBRATION_SCENE: String = "res://addons/utfpr_kinect/ui/calibration.tscn"
const SETTINGS_SCENE: String = "res://scenes/settings.tscn"
const ENERGY_SLICE_SCENE: String = "res://scenes/minigames/energy_slice.tscn"
const LOBBY_SCENE: String = "res://addons/utfpr_kinect/ui/lobby.tscn"

## Explicit id to path overrides, for tests or a scene that moves.
var _registered: Dictionary = {}
var _notice: CanvasLayer = null
var _current: StringName = &""


## Lets another part of the project point an id at a path of its own choosing.
func register_scene(id: StringName, path: String) -> void:
	if String(id).is_empty() or path.is_empty():
		return
	_registered[id] = path


func open_calibration() -> void:
	_go(&"calibration", _registered.get(&"calibration", CALIBRATION_SCENE))


func open_settings() -> void:
	_go(&"settings", _registered.get(&"settings", SETTINGS_SCENE))


## The game itself. Calibration and settings both come back here.
func open_energy_slice() -> void:
	_go(&"energy_slice", _registered.get(&"energy_slice", ENERGY_SLICE_SCENE))


## The Play together lobby, reached from Energy Slice's title screen. Start and
## Back both return to Energy Slice.
func open_lobby() -> void:
	_go(&"lobby", _registered.get(&"lobby", LOBBY_SCENE))


func get_current_scene_id() -> StringName:
	return _current


func _go(id: StringName, path: String) -> void:
	if path.is_empty() or not ResourceLoader.exists(path):
		_report_missing(id, path)
		return

	transition_started.emit(id)
	_clear_notice()
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		_report_missing(id, path)
		return
	_current = id
	transition_finished.emit(id)
	# The new scene is in the tree once scene_changed fires.
	await get_tree().scene_changed
	connect_screen(get_tree().current_scene)


## Routes a module screen's "done" signal to the next scene. Safe to call on
## any node and more than once; anything that is not a module screen is left
## alone.
func connect_screen(node: Node) -> void:
	if node is UTFKctCalibrationUI:
		var calibration := node as UTFKctCalibrationUI
		if not calibration.finished.is_connected(_on_calibration_finished):
			calibration.finished.connect(_on_calibration_finished)
	elif node is UTFKctPlayLobby:
		var lobby := node as UTFKctPlayLobby
		if not lobby.closed.is_connected(_on_lobby_closed):
			lobby.closed.connect(_on_lobby_closed)


func _on_calibration_finished(_skipped: bool) -> void:
	open_energy_slice()


func _on_lobby_closed(_start: bool) -> void:
	open_energy_slice()


func _report_missing(id: StringName, path: String) -> void:
	push_warning("SceneManager: \"%s\" is missing (%s)." % [String(id), path])
	scene_unavailable.emit(id, path)
	_show_notice(id, path)


## A plain, readable panel over whatever is on screen. Deliberately ugly: it is
## a build-time signpost, not part of the game.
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
