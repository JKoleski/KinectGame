## Renders one UI state to a PNG and quits. A development tool, not a test.
##
##     godot --path . -s tests/capture_ui.gd -- <state> <output.png> [WxH]
##
## Flags: "+dys" turns the dyslexia font on, "+scores" plays two rounds first.
## States: settings, settings_page2, settings_page3, picker, picker_lang,
## picker_trail, picker_background, two_hands, calibration_hands, title, readiness, countdown,
## hud, pause, calibration, lobby, hub, play_bg0, play_bg1, play_bg2, play_hard,
## play_combo_fire, trails. Any other name shows the Energy Slice title overlay.
##
## Runs windowed because reading the viewport back needs a real renderer.
extends SceneTree

const Throws = preload("res://minigames/energy_slice/energy_slice_throws.gd")
const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")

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
	# "hub+dys" captures with the dyslexia font on, "hub+scores" after a few rounds.
	if _state.contains("+scores"):
		var games := root.get_node(^"GameManager")
		games.call("finish_round", 140, &"energy_slice")
		games.call("finish_round", 85, &"plant_city")
		_state = _state.replace("+scores", "")
	if _state.contains("+dys"):
		var save := root.get_node(^"SaveManager")
		(save.call("get_settings") as GameSettings).dyslexic_font = true
		GameFonts.apply(true)
		_state = _state.replace("+dys", "")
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
		"hub":
			node = (load("res://scenes/hub.tscn") as PackedScene).instantiate()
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
				"play_hard":
					await _stage_hard(node)
				"play_combo_fire":
					await _stage_combo_fire(node)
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
	var width := float(node.get("size").y) / 1080.0 * Config.TRAIL_WIDTH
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


## A Hard round: an angled throw crossing from the left edge, a high throw
## coming back into view and a straight one, frozen mid-flight.
func _stage_hard(node: Node) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.difficulty = GameSettings.DIFFICULTY_HARD
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_elapsed", 20.0)
	node.call("_create_target", &"oil", 0, 1.0, 0.0,
		{"throw": Throws.Throw.ANGLED, "from_left": true, "x_share": 0.05, "cross": 0.8})
	node.call("_create_target", &"gas", 2, 1.0, 0.0, {"throw": Throws.Throw.HIGH, "over": 0.2})
	node.call("_create_target", &"wind", 4, 1.0, 0.0)
	for step in 70:
		node.call("_advance_targets", 1.0 / 60.0)
	node.set_process(false)
	await process_frame


## Extra graphics at full combo heat: burning trails sweeping through a
## volley, a burning cut and the glow along the bottom edge.
func _stage_combo_fire(node: Node) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.extra_graphics = true
	node.call("_apply_look")
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_elapsed", 20.0)
	var rules: Object = node.get("rules")
	rules.set("combo", 8)
	rules.set("last_cut_time", 20.0)
	node.set("_heat", 1.0)
	var kinds := [&"oil", &"solar", &"gas", &"wind", &"coal"]
	for lane in 5:
		node.call("_create_target", kinds[lane], lane, 1.0, 0.0)
	for step in 44:
		node.call("_advance_targets", 1.0 / 60.0)
	var targets: Array = node.get("_targets")
	node.call("_split_target", targets.pop_back())
	node.set_process(false)
	var width := float(node.get("size").y) / 1080.0 * Config.TRAIL_WIDTH
	var layer: Node2D = node.get("_trail_layer")
	var trail: Node2D = load("res://minigames/energy_slice/hand_trail.gd").new()
	trail.set_style(0, false)
	trail.width = width
	layer.add_child(trail)
	var size: Vector2 = node.get("size")
	for frame in 24:
		var t := float(frame) / 23.0
		var hand := Vector2(lerpf(0.28, 0.70, t), 0.66 - sin(t * PI) * 0.24) * size
		trail.call("feed", hand, 1.0 / 60.0)
		node.set("_hands", {&"right": hand})
		node.call("_update_fire", 1.0 / 60.0)
		node.call("_advance_fragments", 1.0 / 60.0)
		await process_frame
