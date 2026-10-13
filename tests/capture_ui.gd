## Renders one UI state to a PNG and quits. A development tool, not a test.
##
##     godot --path . -s tests/capture_ui.gd -- <state> <output.png> [WxH]
##
## States: settings, settings_page2, settings_page3, picker, picker_lang,
## picker_trail, picker_background, two_hands, calibration_hands, title, readiness, countdown,
## hud, pause, calibration, lobby, play_bg0, play_bg1, play_bg2 (a round with items
## mid-air and two hand trails on each background), trails (all four trail
## styles, large). two_hands and calibration_hands pose a fake body with both
## hands raised over the settings page and the calibration screen. Any other
## name shows the Energy Slice title overlay.
##
## Runs windowed (a real renderer is needed to read the viewport back). The
## optional size sets the window, so 1280x720 shows the same logical layout
## the canvas_items stretch mode produces on a smaller screen.
extends SceneTree

var _state: String = ""
var _output: String = ""
var _size := Vector2i(1920, 1080)
var _body: UTFKctPlayerInputState = null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("capture_ui: expected -- <state> <output.png> [WxH]")
		quit(2)
		return
	_state = args[0]
	# "countdown@2" captures a state on background 2 (dark 0, mid 1, light 2).
	if _state.contains("@"):
		var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
		settings.background_style = int(_state.get_slice("@", 1))
		_state = _state.get_slice("@", 0)
	_output = args[1]
	if args.size() >= 3:
		var parts := args[2].split("x")
		if parts.size() == 2:
			_size = Vector2i(int(parts[0]), int(parts[1]))
	_capture.call_deferred()


func _capture() -> void:
	DisplayServer.window_set_size(_size)
	root.size = _size
	await process_frame
	var node: Node = null
	match _state:
		"settings", "settings_page2", "settings_page3", "picker", "two_hands", "picker_lang", \
				"picker_trail", "picker_background":
			node = (load("res://scenes/settings.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			var panel := node.get_node("Panel")
			if _state == "settings_page2":
				panel.call("_show_page", 1)
			elif _state == "settings_page3":
				panel.call("_show_page", 2)
			elif _state == "picker_trail":
				panel.call("_show_page", 2)
				panel.call("_open_picker", &"acc_trail")
			elif _state == "picker_background":
				panel.call("_show_page", 2)
				panel.call("_open_picker", &"acc_background")
			elif _state == "picker":
				panel.call("_open_picker", &"acc_dwell")
			elif _state == "picker_lang":
				panel.call("_open_picker", &"acc_lang")
			elif _state == "two_hands":
				_pose(Vector3(-0.24, 0.12, -0.3), Vector3(0.05, 0.12, -0.3))
		"calibration", "calibration_hands":
			if _state == "calibration_hands":
				_pose(Vector3(-0.30, 0.02, -0.3), Vector3(0.18, -0.05, -0.3))
			node = (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
			root.add_child(node)
		"lobby":
			node = (load("res://addons/utfpr_kinect/ui/lobby.tscn") as PackedScene).instantiate()
			root.add_child(node)
		_:
			node = (load("res://scenes/minigames/energy_slice.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			match _state:
				"readiness":
					node.call("_start_game")
				"countdown":
					node.call("_start_game")
					node.set("_phase", 1)
					node.set("_ready_in", 2.4)
				"hud":
					node.call("_start_game")
					node.set("_phase", 2)
					node.set("_ready_in", 0.0)
					node.get("rules").set("score", 140)
					node.get("rules").set("lives", 2)
					node.call("_update_hud")
				"pause":
					node.call("_start_game")
					node.set("_phase", 2)
					node.set("_ready_in", 0.0)
					node.call("_toggle_pause")
				"play_bg0", "play_bg1", "play_bg2":
					await _stage_play(node, int(_state.right(1)))
				"trails":
					await _stage_trails(node)
	for i in range(30 if not _state.begins_with("play_") and _state != "trails" else 2):
		if _body != null:
			root.get_node(^"UTFKctInputManager").call("_update_hands", 1.0 / 60.0)
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var result := image.save_png(_output)
	print("CAPTURE ", _state, " ", result, " ", image.get_size())
	quit()


## Replaces the live input with a still body whose hands sit at these
## shoulder-relative offsets, so both cursors show.
func _pose(left: Vector3, right: Vector3) -> void:
	var im := root.get_node(^"UTFKctInputManager")
	im.set_process(false)
	_body = UTFKctPlayerInputState.new()
	_body.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	_body.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	_body.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	_body.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + left, tracked))
	_body.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + right, tracked))
	im.set("_active", null)
	im.set("_state", _body)
	im.set("_tracked", true)


## A round in play on one background: a volley of items thrown and advanced to
## mid-air, then frozen, with two hand trails sweeping through them.
func _stage_play(node: Node, background: int) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.background_style = background
	settings.trail_style = background
	node.call("_apply_look")
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_elapsed", 20.0)
	node.get("rules").set("score", 90)
	node.call("_update_hud")
	var kinds := [&"oil", &"solar", &"gas", &"wind", &"coal"]
	for lane in 5:
		node.call("_create_target", kinds[lane], lane, 1.0, 0.0)
	for step in 40 + background * 4:
		node.call("_advance_targets", 1.0 / 60.0)
	node.set_process(false)
	var width := float(node.get("size").y) / 1080.0 * 26.0
	var layer: Node2D = node.get("_trail_layer")
	var styles := [background, (background + 3) % 4]
	for hand in 2:
		var trail: Node2D = load("res://minigames/energy_slice/hand_trail.gd").new()
		trail.set_style(styles[hand], false)
		trail.width = width
		layer.add_child(trail)
	var size: Vector2 = node.get("size")
	for frame in 20:
		var t := float(frame) / 19.0
		var right := Vector2(lerpf(0.30, 0.66, t), 0.62 - sin(t * PI) * 0.22) * size
		var left := Vector2(lerpf(0.72, 0.40, t), 0.82 - t * 0.30) * size
		layer.get_child(0).call("feed", right, 1.0 / 60.0)
		layer.get_child(1).call("feed", left, 1.0 / 60.0)
		await process_frame


## All four trail styles at once, large, on the dark background: each sweeps
## a quarter of a ring, like the reference picture.
func _stage_trails(node: Node) -> void:
	node.call("_close_overlay")
	node.set_process(false)
	var layer: Node2D = node.get("_trail_layer")
	var size: Vector2 = node.get("size")
	var centre := size * 0.5
	var radius := Vector2(size.x * 0.34, size.y * 0.30)
	for style in 4:
		var trail: Node2D = load("res://minigames/energy_slice/hand_trail.gd").new()
		trail.set_style(style, false)
		trail.width = 40.0
		layer.add_child(trail)
	for frame in 20:
		for style in 4:
			var angle := PI * 0.5 * float(style) + lerpf(-0.9, 0.35, float(frame) / 19.0)
			var point := centre + Vector2(cos(angle), sin(angle)) * radius
			layer.get_child(style).call("feed", point, 1.0 / 60.0)
		await process_frame
