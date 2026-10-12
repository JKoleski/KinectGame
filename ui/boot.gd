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
	UTFKctDebugOverlay.install(get_tree())
	UTFKctAccessibilityManager.set_profile(SaveManager.load_profile())
	_route.call_deferred()


func _route() -> void:
	if SaveManager.has_profile():
		SceneManager.open_energy_slice()
	else:
		SceneManager.open_calibration()
