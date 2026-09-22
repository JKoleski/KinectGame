## Focused calibration transition check. Run with:
## Godot --headless --path . --script tests/test_calibration_flow.gd
extends SceneTree

var _ran := false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	var scene := load("res://scenes/calibration.tscn") as PackedScene
	if scene == null:
		push_error("calibration scene did not load")
		quit(1)
		return true
	var screen := scene.instantiate()
	root.add_child(screen)
	var access := root.get_node(^"AccessibilityManager")
	# The capture rule is under test; an in-flight sound is irrelevant and keeps
	# an Ogg playback resource alive during this short headless process.
	var audio := root.get_node(^"AudioManager")
	var sound_cache: Dictionary = audio.get("_cache")
	sound_cache[&"confirm"] = null
	audio.set("_cache", sound_cache)
	access.set("_last_offset", Vector3(-0.10, 0.0, 0.0))
	screen.set("_tracked", true)
	screen.call("_on_confirm")
	var captured: Dictionary = access.get_captured_extremes()
	if not captured.has("0:-1"):
		push_error("left edge did not record")
		quit(1)
		return true

	# Advancing directly removes the visual pause from this check. The old hand
	# position must still be unable to confirm the opposite edge.
	screen.call("_advance_step")
	screen.set("_pause_left", 0.0)
	screen.call("_on_confirm")
	captured = access.get_captured_extremes()
	if captured.has("0:1"):
		push_error("a held left pose also recorded the right edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true

	screen.set("_tracked", false)
	screen.call("_try_rearm", Vector3(0.20, 0.0, 0.0))
	screen.set("_tracked", true)
	screen.call("_try_rearm", Vector3(-0.08, 0.0, 0.0))
	screen.call("_on_confirm")
	if access.get_captured_extremes().has("0:1"):
		push_error("lost tracking or a small move rearmed the next edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true

	screen.call("_try_rearm", Vector3(-0.05, 0.0, 0.0))
	access.set("_last_offset", Vector3(-0.05, 0.0, 0.0))
	screen.call("_on_confirm")
	if not access.get_captured_extremes().has("0:1"):
		push_error("a deliberate move and hold did not record the right edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true

	# The two vertical prompts use the same rule, with the direction reversed
	# between up and down.
	screen.call("_advance_step")
	screen.set("_pause_left", 0.0)
	screen.call("_on_confirm")
	if access.get_captured_extremes().has("1:1"):
		push_error("the held right pose also recorded the up edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true
	screen.call("_try_rearm", Vector3(-0.05, -0.10, 0.0))
	screen.call("_on_confirm")
	if access.get_captured_extremes().has("1:1"):
		push_error("moving downward rearmed the up edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true
	screen.call("_try_rearm", Vector3(-0.05, 0.05, 0.0))
	access.set("_last_offset", Vector3(-0.05, 0.05, 0.0))
	screen.call("_on_confirm")
	if not access.get_captured_extremes().has("1:1"):
		push_error("a deliberate upward move did not record the up edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true

	screen.call("_advance_step")
	screen.set("_pause_left", 0.0)
	screen.call("_on_confirm")
	if access.get_captured_extremes().has("1:-1"):
		push_error("the held up pose also recorded the down edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true
	screen.call("_try_rearm", Vector3(-0.05, 0.01, 0.0))
	access.set("_last_offset", Vector3(-0.05, 0.01, 0.0))
	screen.call("_on_confirm")
	if not access.get_captured_extremes().has("1:-1"):
		push_error("a deliberate downward move did not record the down edge")
		access.cancel_calibration()
		screen.free()
		quit(1)
		return true

	print("calibration requires a tracked move in each new direction")
	access.cancel_calibration()
	screen.free()
	call_deferred("quit", 0)
	return true
