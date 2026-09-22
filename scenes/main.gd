## Boot. Decides between calibration and the session, and nothing else.
##
## Scenes this project needs are being written in parallel, so "the next scene
## does not exist yet" is a normal state here. When that happens the player, or
## more likely the developer, gets a readable panel instead of a black window.
extends Control

@export var title_label_path: NodePath
@export var status_label_path: NodePath

var _title: Label
var _status: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	_title = get_node_or_null(title_label_path) as Label
	_status = get_node_or_null(status_label_path) as Label

	SceneManager.scene_unavailable.connect(_on_scene_unavailable)
	# Boot on the next frame. Installing the overlay and changing scene both
	# touch the tree, which is still building children during _ready.
	_boot.call_deferred()


func _boot() -> void:
	DebugOverlay.install(get_tree())

	# Load before anything reads the profile, so calibration and gameplay share
	# the same numbers from the first frame.
	var profile := SaveManager.load_profile()
	AccessibilityManager.set_profile(profile)

	if not SaveManager.has_profile():
		_say("First run. Setting up how you move.")
		SceneManager.open_calibration()
		return

	_say("Starting the city.")
	GameManager.start_session()


func _on_scene_unavailable(id: StringName, path: String) -> void:
	_say("\"%s\" is not built yet.\n%s\n\nEverything else is running.\nF1 debug overlay    F2 recalibrate" % [
		String(id), path
	])


func _say(message: String) -> void:
	if _status != null:
		_status.text = message
	print("main: ", message.replace("\n", " "))
