extends SceneTree

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")


func _initialize() -> void:
	var rules = Rules.new()
	assert(rules.lives == 3)
	assert(rules.cut(&"oil", 1.0).points == 10)
	assert(rules.cut(&"gas", 1.8).points == 20)
	assert(rules.cut(&"coal", 4.0).points == 10)
	assert(rules.score == 40)
	assert(rules.cut(&"solar", 5.0).mistake)
	assert(rules.lives == 2 and rules.combo == 0)
	for i in range(12):
		var outcome: Dictionary = rules.cut(&"oil", 10.0 + float(i) * 0.2)
		if i < 11:
			assert(not outcome.life_gained)
		else:
			assert(outcome.life_gained)
	assert(rules.lives == 3 and rules.recovery_progress == 0)
	rules.miss_fossil()
	assert(rules.lives == 2 and rules.combo == 0)
	assert(Rules.segment_hits_circle(Vector2.ZERO, Vector2(100, 0), Vector2(50, 20), 21.0))
	assert(not Rules.segment_hits_circle(Vector2.ZERO, Vector2(100, 0), Vector2(50, 40), 21.0))
	assert(not Rules.segment_hits_circle(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 21.0))
	call_deferred("_check_scene")


func _check_scene() -> void:
	var packed := load("res://scenes/minigames/energy_slice.tscn") as PackedScene
	assert(packed != null)
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	assert(game.get_node_or_null("VBoxContainer") != null or game.get_child_count() > 0)
	game._start_game()
	assert(game._running and game.rules.lives == 3)
	assert(game._ready_in > 0.0)
	assert(Rules.is_fossil(game._next_kind))
	assert(not game._recovery_bar.visible)
	game.rules.lives = 2
	game.rules.recovery_progress = 5
	game._update_hud()
	assert(game._recovery_bar.visible and game._recovery_bar.value == 5.0)
	game.rules.lives = 3
	game._update_hud()
	var opening_interval: float = game._spawn_interval()
	game._elapsed = 95.0
	assert(game._spawn_interval() < opening_interval)
	game._elapsed = 0.0
	game._spawn_target()
	assert(game._targets.size() == 1)
	assert(Rules.is_fossil(game._targets[0].kind))
	assert(game._targets[0].has("lane"))
	var first_visual := game._targets[0].get("visual") as Node3D
	assert(first_visual != null)
	assert(not first_visual.find_children("*", "MeshInstance3D", true, false).is_empty())
	var original: Vector2 = game._targets[0].position
	game._advance_targets(0.1)
	assert(Vector2(game._targets[0].position).distance_to(original) > 5.0)
	game._split_target(game._targets[0])
	assert(game._fragments.size() == 2)
	for fragment in game._fragments:
		assert(fragment.visual is Node3D)
	game._start_game()
	assert(game._fragments.is_empty())
	# Spared renewables must leave the board without consuming a life or a spawn slot.
	game._targets.clear()
	game._targets.append({"kind": &"solar", "lane": 1,
		"position": Vector2(100, game._board_bottom() + 160.0),
		"velocity": Vector2(0, 100), "pace": 1.0, "radius": 42.0})
	var lives_before: int = game.rules.lives
	game._advance_targets(0.01)
	assert(game._targets.is_empty() and game.rules.lives == lives_before)
	# Opposite energy categories keep a free lane between them on compact screens.
	game._targets.append({"kind": &"water", "lane": 2,
		"position": Vector2(100, 200), "velocity": Vector2.ZERO,
		"pace": 1.0, "radius": 42.0})
	for attempt in range(80):
		game._elapsed = 25.0
		game._prepare_next_target()
		if Rules.is_fossil(game._next_kind):
			assert(game._next_lane < 0 or abs(game._next_lane - 2) >= 2)
	game._targets.clear()
	game._toggle_pause()
	assert(game._paused)
	game._toggle_pause()
	assert(not game._paused)
	game._toggle_pause()
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for locale in ["en", "de", "pt-br"]:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locales/%s.json" % locale))
		var words: Dictionary = table["ui"]["energy_slice"]
		for viewport_size in [Vector2(1920, 1080), Vector2(800, 600), Vector2(640, 480)]:
			game.size = viewport_size
			game._show_overlay(words["title"], words["instructions"], words["start"], game._start_game)
			await process_frame
			assert(game._overlay_orb != null)
			assert(game._overlay.get_children().back() == game._overlay_orb)
			var panels: Array[Node] = game._overlay.find_children("*", "PanelContainer", true, false)
			var panel := panels.front() as Control if not panels.is_empty() else null
			assert(panel != null)
			var panel_rect := panel.get_global_rect()
			assert(panel_rect.position.x >= -1.0 and panel_rect.position.y >= -1.0)
			assert(panel_rect.end.x <= viewport_size.x + 1.0 and panel_rect.end.y <= viewport_size.y + 1.0)
	print("Energy slice rules and scene: PASS")
	quit()
