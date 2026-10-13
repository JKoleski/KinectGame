## The settings screen: the accessibility panel, mounted where the player can
## reach it, with a way back.
##
## All of the settings live in [UTFKctAccessibilityUI]; this host exists so the
## panel is a scene the player can enter and leave rather than a widget some
## other scene has to remember to instance. The panel never changes scenes
## itself: closed goes back to Energy Slice, which is the only door in, and the
## calibrate tile opens calibration.
class_name SettingsHost
extends Control


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := get_node_or_null(^"Panel") as UTFKctAccessibilityUI
	if panel != null:
		panel.closed.connect(_on_panel_closed)
		panel.calibration_requested.connect(SceneManager.open_calibration)
		GameSettingsPages.install(panel)


func _on_panel_closed() -> void:
	SceneManager.open_energy_slice()
