## The first scene. It loads the saved profile, then opens calibration on a first run and the game hub otherwise.
extends Control


func _ready() -> void:
	# Safe to repeat: the overlay installs once on the root and survives scene changes.
	var overlay := UTFKctDebugOverlay.install(get_tree()) as UTFKctDebugOverlay
	if overlay != null and not overlay.recalibrate_requested.is_connected(SceneManager.open_calibration):
		overlay.recalibrate_requested.connect(SceneManager.open_calibration)
	UTFKctAccessibilityManager.load_profile()
	_route.call_deferred()


func _route() -> void:
	if UTFKctAccessibilityManager.has_saved_profile():
		SceneManager.open_hub()
	else:
		SceneManager.open_calibration()
