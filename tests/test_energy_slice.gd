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
	var opening_interval: float = game._spawn_interval()
	game._elapsed = 95.0
	assert(game._spawn_interval() < opening_interval)
	game._elapsed = 0.0
	game._spawn_target()
	assert(game._targets.size() == 1)
	var original: Vector2 = game._targets[0].position
	game._advance_targets(0.1)
	assert(Vector2(game._targets[0].position).distance_to(original) > 5.0)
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
