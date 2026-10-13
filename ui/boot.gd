## The first scene. It has nothing to show; it loads the saved profile and
## sends the player on.
##
## A first run goes to calibration, which measures the player's reach, saves the
## profile and then opens Energy Slice. Every later run opens Energy Slice
## directly. Calibration can be skipped with Space or Enter, which saves a
## default profile, so a mouse player only sees it once.
extends Control


func _ready() -> void:
	# Both calls are safe to repeat. The debug overlay installs itself once on
	# the root and survives scene changes.
	var overlay := UTFKctDebugOverlay.install(get_tree()) as UTFKctDebugOverlay
	if overlay != null and not overlay.recalibrate_requested.is_connected(SceneManager.open_calibration):
		overlay.recalibrate_requested.connect(SceneManager.open_calibration)
	UTFKctAccessibilityManager.load_profile()
	_route.call_deferred()


func _route() -> void:
	if UTFKctAccessibilityManager.has_saved_profile():
		SceneManager.open_energy_slice()
	else:
		SceneManager.open_calibration()
