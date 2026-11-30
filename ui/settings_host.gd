## The settings screen. It hosts [UTFKctAccessibilityUI] and does the scene changes the panel never does itself.
class_name SettingsHost
extends Control


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var panel := get_node_or_null(^"Panel") as UTFKctAccessibilityUI
	if panel != null:
		panel.closed.connect(_on_panel_closed)
		panel.calibration_requested.connect(SceneManager.open_calibration)
		panel.no_touch_requested.connect(SceneManager.open_no_touch)
		panel.allow_no_touch = true
		GameSettingsPages.install(panel)


func _on_panel_closed() -> void:
	SceneManager.open_return_target()
