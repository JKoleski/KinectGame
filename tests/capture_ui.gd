## Renders one UI state to a PNG and quits. A development tool, not a test.
##
##     godot --path . -s tests/capture_ui.gd -- <state> <output.png> [WxH]
##
## Flags: "+dys" turns the dyslexia font on, "+scores" plays two rounds first, "+de" and "+pt" switch language, "+easy" sets Easy.
## States: settings, settings_page2, settings_page3, no_touch, picker, picker_lang,
## picker_trail, picker_background, two_hands, calibration_hands, title, readiness, countdown,
## hud, pause, calibration, calibration_edge, lobby, hub, credits, play_bg0, play_bg1, play_bg2, play_hard,
## play_combo_fire, play_combo_low, play_stickers, trails, sort_wrong, sort_missed, sort_queue, sort_time, sort_play,
## sort_cheer, energy_over, traffic_over, plant_over, traffic_play, plant_play, play_easy,
## traffic_title, sort_title, plant_title (on Hard, where the instructions are longest).
## ecobot and salvar_e_descartar show those games' own start screens.
## eco_play1..3, eco_hint, eco_carry, eco_pause, eco_phase, eco_victory; salvar_intro1..3, salvar_play1..3, salvar_pause,
## salvar_result, salvar_final; sort_, plant_ and traffic_ with readiness, countdown or pause;
## picker_swipe, picker_smoothing, picker_difficulty, picker_sound, picker_models, picker_hand.
## Any other name shows the Energy Slice title overlay.
##
## Runs windowed because reading the viewport back needs a real renderer.
extends SceneTree

const Throws = preload("res://minigames/energy_slice/energy_slice_throws.gd")
const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")

var _state: String = ""
var _output: String = ""
var _size := Vector2i(1920, 1080)
var _body: UTFKctPlayerInputState = null
var _easy := false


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
	if _state.contains("+easy"):
		_easy = true
		_state = _state.replace("+easy", "")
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
	if _state.contains("+de"):
		root.get_node(^"LocalizationManager").call("set_locale", "de")
		_state = _state.replace("+de", "")
	if _state.contains("+pt"):
		root.get_node(^"LocalizationManager").call("set_locale", "pt-br")
		_state = _state.replace("+pt", "")
	var node: Node = null
	# The parked pointer would hold whatever sits mid-screen and leave that screen before the capture.
	if not _state.ends_with("_hands") and _state != "two_hands":
		Input.warp_mouse(Vector2.ONE)
	match _state:
		"picker_swipe", "picker_smoothing", "picker_difficulty", "picker_sound", "picker_models", "picker_hand":
			node = (load("res://scenes/settings.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			var picker_panel := node.get_node("Panel")
			var pages := {"picker_difficulty": 1, "picker_sound": 1, "picker_models": 2, "picker_hand": 1}
			var ids := {"picker_hand": &"acc_slice_hand"}
			picker_panel.call("_show_page", pages.get(_state, 0))
			picker_panel.call("_open_picker", ids.get(_state, StringName("acc_" + _state.trim_prefix("picker_"))))
		"eco_play1", "eco_play2", "eco_play3", "eco_hint", "eco_carry", "eco_pause", "eco_phase", "eco_victory":
			node = (load("res://scenes/minigames/ecobot.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			await _stage_ecobot(node, _state.trim_prefix("eco_"))
		"salvar_intro1", "salvar_intro2", "salvar_intro3", "salvar_play1", "salvar_play2", "salvar_play3", \
				"salvar_pause", "salvar_result", "salvar_final":
			node = (load("res://scenes/minigames/salvar_e_descartar.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			await _stage_salvar(node, _state.trim_prefix("salvar_"))
		"sort_readiness", "sort_countdown", "sort_pause", "plant_readiness", "plant_countdown", "plant_pause", \
				"traffic_readiness", "traffic_countdown", "traffic_pause":
			var shell_scenes := {"sort": "sort_it", "traffic": "traffic", "plant": "plant_city"}
			node = (load("res://scenes/minigames/%s.tscn" % shell_scenes[_state.get_slice("_", 0)]) as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			node.call("_start_game")
			match _state.get_slice("_", 1):
				"countdown":
					node.set("_phase", 1)
					node.set("_ready_in", 2.4)
				"pause":
					node.set("_phase", 2)
					node.set("_ready_in", 0.0)
					for i in 20:
						await process_frame
					node.call("_toggle_pause")
		"no_touch":
			# The bottom corners and one cell above the left one, the way a lap and an armrest look.
			root.get_node(^"UTFKctAccessibilityManager").call("set_no_touch_cells",
				(1 << 40) | (1 << 41) | (1 << 46) | (1 << 47) | (1 << 33))
			node = (load("res://addons/utfpr_kinect/ui/no_touch_editor.tscn") as PackedScene).instantiate()
			root.add_child(node)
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
		"calibration", "calibration_hands", "calibration_edge":
			if _state == "calibration_hands":
				_pose(Vector3(-0.30, 0.02, -0.3), Vector3(0.0, -0.05, -0.3))
			elif _state == "calibration_edge":
				_pose(Vector3(-0.30, -0.30, -0.3), Vector3(0.12, 0.0, -0.3))
			node = (load("res://addons/utfpr_kinect/ui/calibration.tscn") as PackedScene).instantiate()
			root.add_child(node)
			if _state == "calibration_edge":
				node.set("_at_start", false)
				node.set("_step_index", 1)
				node.set("_needs_rearm", true)
				node.set("_reach", {"0:-1": -0.30})
				node.call("_refresh_texts")
		"lobby":
			node = (load("res://addons/utfpr_kinect/ui/lobby.tscn") as PackedScene).instantiate()
			root.add_child(node)
		"credits":
			node = (load("res://scenes/credits.tscn") as PackedScene).instantiate()
			root.add_child(node)
		"hub":
			# The parked pointer would hold whichever tile sits mid-screen and open that game before the capture.
			Input.warp_mouse(Vector2.ONE)
			node = (load("res://scenes/hub.tscn") as PackedScene).instantiate()
			root.add_child(node)
		"ecobot", "salvar_e_descartar":
			Input.warp_mouse(Vector2.ONE)
			node = (load("res://scenes/minigames/%s.tscn" % _state) as PackedScene).instantiate()
			root.add_child(node)
		"traffic_title", "sort_title", "plant_title":
			(root.get_node(^"SaveManager").call("get_settings") as GameSettings).difficulty = 2
			var scene_names := {"traffic": "traffic", "sort": "sort_it", "plant": "plant_city"}
			node = (load("res://scenes/minigames/%s.tscn" % scene_names[_state.get_slice("_", 0)]) as PackedScene).instantiate()
			root.add_child(node)
		"sort_wrong", "sort_missed", "sort_queue", "sort_time", "sort_play", "sort_cheer", "traffic_over", "traffic_play", "plant_over", "plant_play":
			var game := _state.get_slice("_", 0)
			var scenes := {"sort": "sort_it", "traffic": "traffic", "plant": "plant_city"}
			node = (load("res://scenes/minigames/%s.tscn" % scenes[game]) as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			await _stage_result(node, game, _state.get_slice("_", 1))
		_:
			node = (load("res://scenes/minigames/energy_slice.tscn") as PackedScene).instantiate()
			root.add_child(node)
			await process_frame
			match _state:
				"energy_over":
					node.call("_start_game")
					node.set("_phase", 2)
					node.call("_finish_round", 128)
				"play_easy":
					await _stage_easy(node)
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
					await _stage_combo_fire(node, 8)
				"play_combo_low":
					await _stage_combo_fire(node, 3)
				"play_stickers":
					await _stage_stickers(node)
				"trails":
					await _stage_trails(node)
	# The readiness card lasts well under a second once the mouse counts as a hand.
	var settle := 2 if _state.begins_with("play_") or _state == "trails" or _state.ends_with("readiness") else 30
	for i in range(settle):
		if _body != null:
			root.get_node(^"UTFKctInputManager").call("_update_hands", 1.0 / 60.0)
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var result := image.save_png(_output)
	print("CAPTURE ", _state, " ", result, " ", image.get_size())
	quit()


## EcoBot at the point [param how] names, reached through its own tiles.
func _stage_ecobot(shell: Node, how: String) -> void:
	_eco_tile(shell, "menu_play").emit_signal(&"activated")
	await process_frame
	var gameplay: Node = shell.get("_gameplay")
	var modal := gameplay.find_child("PhaseModal", true, false)
	var phases := {"play2": 1, "play3": 2, "victory": 3}
	for phase in phases.get(how, 0):
		await _eco_finish_phase(gameplay)
		if phase < 2:
			_eco_tile(modal, "phase_next").emit_signal(&"activated")
	match how:
		"hint":
			var bins: Dictionary = gameplay.get("_bin_tiles")
			var right := int((gameplay.get("_session").get("current_item") as Dictionary)["bin_type"])
			var wrong: Node = bins[1 if right == 0 else 0]
			_eco_drop(gameplay, wrong)
			_eco_drop(gameplay, wrong)
		"carry":
			_eco_pick_up(gameplay)
			Input.warp_mouse(Vector2(_size) * Vector2(0.5, 0.42))
		"pause":
			_eco_tile(gameplay, "gameplay_pause").emit_signal(&"activated")
		"phase":
			await _eco_finish_phase(gameplay)


func _eco_tile(parent: Node, id: String) -> Node:
	for tile: Node in parent.find_children("*", "UTFKctDwellTile", true, false):
		if String(tile.get("target_id")) == id:
			return tile
	push_error("capture_ui: no tile " + id)
	return null


func _eco_pick_up(gameplay: Node) -> void:
	var scanner := gameplay.find_child("Scanner", true, false)
	gameplay.call("step_pickup_at_point", (scanner.call("get_pickup_global_rect") as Rect2).get_center(), 0.3)


func _eco_drop(gameplay: Node, bin: Control) -> void:
	_eco_pick_up(gameplay)
	gameplay.call("step_carry_at_point", bin.get_global_rect().get_center(), float(gameplay.call("get_drop_hold_duration")) + 0.05)
	gameplay.call("cancel_active_carry")


func _eco_finish_phase(gameplay: Node) -> void:
	# Bins made this frame have no place on screen until the next one.
	await process_frame
	var session: RefCounted = gameplay.get("_session")
	var bins: Dictionary = gameplay.get("_bin_tiles")
	var target := int(session.get("target_count"))
	for i in target:
		_eco_drop(gameplay, bins[int((session.get("current_item") as Dictionary)["bin_type"])] as Control)
		if i < target - 1:
			gameplay.call("_on_next_item_timeout")


## Salvar e Descartar at the point [param how] names, reached through its own buttons.
func _stage_salvar(game: Node, how: String) -> void:
	_salvar_press(game, "PlayButton")
	await process_frame
	var phase := int(how.right(1)) if how.right(1).is_valid_int() else 1
	if how == "final":
		phase = 3
	for i in phase - 1:
		_salvar_press(game, "ContinueButton")
		await process_frame
		await process_frame
		_salvar_finish_phase(game)
		await process_frame
		_salvar_press(game, "ContinueButton")
		await process_frame
	if how.begins_with("intro"):
		return
	_salvar_press(game, "ContinueButton")
	await process_frame
	await process_frame
	match how:
		"pause":
			game.call("_toggle_pause")
		"result", "final":
			_salvar_finish_phase(game)


func _salvar_press(game: Node, button_name: String) -> void:
	var button := game.find_child(button_name, true, false) as Button
	if button == null:
		push_error("capture_ui: no button " + button_name)
		return
	button.pressed.emit()


## Four of the six items placed right, so the result shows both counts.
func _salvar_finish_phase(game: Node) -> void:
	var placed := 0
	while not (game.get("_energy_items") as Array).is_empty():
		var item: Dictionary = (game.get("_energy_items") as Array)[0]
		game.set("_grabbed_item", item)
		var right := placed < 4
		game.call("_place_carried_item", right, bool(item["good"]) == right)
		placed += 1


## An Easy round after a few seconds, with several items floating at their own heights.
func _stage_easy(node: Node) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.difficulty = GameSettings.DIFFICULTY_EASY
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_ready_in", 0.0)
	node.set_process(false)
	node.set("_difficulty", 0)
	node.get("rules").set("lives", 1000)
	for frame in 420:
		var spawn: float = float(node.get("_spawn_in")) - 1.0 / 60.0
		node.set("_spawn_in", spawn)
		if spawn <= 0.0:
			node.set("_spawn_in", 0.9 if node.call("_spawn_target") else 0.25)
		node.call("_advance_targets", 1.0 / 60.0)
	node.get("rules").set("lives", 3)
	node.get("_feedback").clear()
	node.call("_update_hud")
	node.call("_redraw_stage")


## A round in play, or finished in the way [param how] names.
func _stage_result(node: Node, game: String, how: String) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.difficulty = GameSettings.DIFFICULTY_NORMAL if game == "plant" else GameSettings.DIFFICULTY_HARD
	if _easy:
		settings.difficulty = GameSettings.DIFFICULTY_EASY
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_ready_in", 0.0)
	for i in 40:
		await process_frame
	var rules: Object = node.get("rules")
	if game == "sort":
		var item: StringName = &"old_pot"
		var bin: StringName = &"metal"
		rules.set("sorted", 9)
		rules.set("first_try", 9)
		rules.set("score", 128)
		match how:
			"wrong", "missed":
				rules.set("end_reason", &"wrong" if how == "wrong" else &"missed")
				rules.set("ending_item", item)
				rules.set("ending_bin", bin)
			"queue":
				rules.set("end_reason", &"queue")
			"time":
				rules.set("end_reason", &"time")
	if how == "play" or how == "cheer":
		node.call("_update_hud")
		if how == "cheer":
			var Kind: Dictionary = node.get("Stickers").Kind
			var view: Vector2 = node.get("size")
			node.call("_cheer", "+15", view * Vector2(0.25, 0.5), Kind.GOOD, 1.0, 30.0)
			node.call("_cheer", "+30  x3 combo", view * Vector2(0.45, 0.55), Kind.BONUS, 1.15, 30.0)
			node.call("_cheer", "-6", view * Vector2(0.72, 0.5), Kind.BAD, 1.0, 30.0)
			node.call("_cheer", "Try the Metal bin", view * Vector2(0.5, 0.72), Kind.INFO, 0.8, 30.0, "idea")
			node.call("_cheer", "", view * Vector2(0.85, 0.72), Kind.GOOD, 0.8, 30.0, "heart")
			node.get("_feedback").banner("A new crossroad is coming", Kind.INFO, 30.0)
		return
	node.call("_finish_round", 128)
	for i in 60:
		await process_frame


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
	node.call("_redraw_stage")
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
	node.call("_redraw_stage")
	node.set_process(false)
	await process_frame


## Holds every sticker fully popped in, because a software renderer's long frames would age them out before the shot.
func _freeze_stickers(node: Node) -> void:
	var feedback: Node = node.get("_feedback")
	feedback.set_process(false)
	for sticker: Dictionary in feedback.get("_stickers"):
		sticker["age"] = 0.3
	feedback.queue_redraw()


## A cut with its points and the combo counter next to a missed fossil and a cut renewable, each with its -1.
func _stage_stickers(node: Node) -> void:
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_elapsed", 20.0)
	node.set_process(false)
	var rules: Object = node.get("rules")
	rules.set("lives", 3000)
	rules.set("last_cut_time", 20.0)
	rules.set("score", 12400)
	node.call("_update_hud")
	await process_frame
	await process_frame
	var view: Vector2 = node.get("size")
	node.call("_create_target", &"solar", 0, 1.0, 0.0)
	var cut: Dictionary = node.get("_targets").back()
	cut["position"] = view * Vector2(0.3, 0.5)
	node.call("_slice_between", view * Vector2(0.3, 0.45), view * Vector2(0.3, 0.55))
	rules.set("combo", 11)
	node.call("_create_target", &"oil", 2, 1.0, 0.0)
	var hit: Dictionary = node.get("_targets").back()
	hit["position"] = view * Vector2(0.7, 0.5)
	node.call("_slice_between", view * Vector2(0.7, 0.45), view * Vector2(0.7, 0.55))
	node.call("_create_target", &"coal", 3, 1.0, 0.0)
	var missed: Dictionary = node.get("_targets").back()
	missed["position"] = Vector2(view.x * 0.5, view.y + 400.0)
	missed["velocity"] = Vector2(0.0, 10.0)
	var counter: Dictionary = node.get("_feedback").counter()
	node.call("_advance_targets", 1.0 / 60.0)
	node.get("_feedback").get("_stickers").append(counter)
	rules.set("lives", 2)
	node.call("_update_hud")
	await process_frame
	await process_frame
	_freeze_stickers(node)


## Extra graphics at full combo heat: burning trails sweeping through a
## volley, a burning cut and the glow along the bottom edge.
func _stage_combo_fire(node: Node, combo: int) -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	settings.extra_graphics = true
	node.call("_apply_look")
	node.call("_start_game")
	node.set("_phase", 2)
	node.set("_elapsed", 20.0)
	var rules: Object = node.get("rules")
	rules.set("combo", combo)
	rules.set("last_cut_time", 20.0)
	rules.set("score", 1240)
	node.set("_heat", float(node.get("ComboFire").heat_for(combo, 0.0)))
	var kinds := [&"oil", &"solar", &"gas", &"wind", &"coal"]
	for lane in 5:
		node.call("_create_target", kinds[lane], lane, 1.0, 0.0)
	for step in 44:
		node.call("_advance_targets", 1.0 / 60.0)
	node.call("_redraw_stage")
	node.set_process(false)
	node.call("_update_hud")
	await process_frame
	# Lets the embers fill the screen before the shot.
	for step in 150:
		node.call("_update_fire", 1.0 / 60.0)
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
		if frame == 18:
			var coal: Vector2 = node.get("_targets").back()["position"]
			node.call("_slice_between", coal - Vector2(60.0, 40.0), coal + Vector2(60.0, 40.0))
		node.call("_advance_fragments", 1.0 / 60.0)
		node.call("_advance_bursts", 1.0 / 60.0)
		node.call("_redraw_stage")
		await process_frame
	_freeze_stickers(node)
