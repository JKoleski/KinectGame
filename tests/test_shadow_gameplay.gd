## Exercises the one-texture path and player-label filtering with a real shader.
extends SceneTree

var passed := 0
var failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := (load("res://scenes/minigames/energy_slice.tscn") as PackedScene).instantiate() as Control
	root.add_child(game)
	game.set_process(false)
	await process_frame
	var pixels := PackedByteArray()
	pixels.resize(1280 * 720)
	for rect in [Rect2i(330, 130, 120, 360), Rect2i(800, 160, 130, 350)]:
		for y in range(rect.position.y, rect.end.y):
			# This is fixture construction; the production path never scans pixels.
			for x in range(rect.position.x, rect.end.x):
				pixels[y * 1280 + x] = 1 if rect.position.x == 330 else 2
	var image := Image.create_from_data(1280, 720, false, Image.FORMAT_L8, pixels)
	var frame := {"image": image, "visible_labels": 6, "body_ids": [101, 202, 0, 0, 0, 0],
		"timestamp_ms": Time.get_ticks_msec(), "sensor_timestamp_ms": 1000, "session": 1234}
	game._apply_shadow_frame(frame)
	check(game._shadow_view.visible, "both player shadows use one visible texture")
	check(game._silhouette_layers.is_empty(), "composed path creates no per-player image layers")
	var texture: ImageTexture = game._shadow_view.texture
	check(texture.get_size() == Vector2(1280, 720) and texture.get_image().get_data() == pixels,
		"texture preserves the complete lossless label image")
	frame["visible_labels"] = 4
	game._apply_shadow_frame(frame)
	check(game._shadow_view.texture == texture and (game._shadow_view.material as ShaderMaterial).get_shader_parameter("visible_labels") == 4,
		"a departing player changes shader visibility without rebuilding the image")
	frame["visible_labels"] = 0
	game._apply_shadow_frame(frame)
	check(not game._shadow_view.visible, "no active player labels hides the composed image")
	frame["visible_labels"] = 6
	frame["timestamp_ms"] = Time.get_ticks_msec() - 201
	game._apply_shadow_frame(frame)
	check(not game._shadow_view.visible, "expired image leaves no old shadows")
	frame["timestamp_ms"] = Time.get_ticks_msec()
	game._apply_shadow_frame(frame)
	# Render only the shadow control over black to inspect shader pixels.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var shadow := game._shadow_view.duplicate() as TextureRect
	shadow.set_anchors_preset(Control.PRESET_TOP_LEFT)
	shadow.position = Vector2.ZERO
	shadow.size = Vector2(1280, 720)
	viewport.add_child(shadow)
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var rendered := viewport.get_texture().get_image()
		check(rendered.get_pixel(380, 250).r > 0.1 and rendered.get_pixel(850, 250).r > 0.1,
			"real renderer displays both labeled shadows")
		(shadow.material as ShaderMaterial).set_shader_parameter("visible_labels", 4)
		await process_frame
		await RenderingServer.frame_post_draw
		rendered = viewport.get_texture().get_image()
		check(rendered.get_pixel(380, 250).r < 0.05 and rendered.get_pixel(850, 250).r > 0.1,
			"shader hides P1 while preserving P2")
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--capture="):
				(shadow.material as ShaderMaterial).set_shader_parameter("visible_labels", 6)
				await process_frame
				await RenderingServer.frame_post_draw
				viewport.get_texture().get_image().save_png(arg.trim_prefix("--capture="))
	viewport.queue_free()
	game.queue_free()
	await process_frame
	print("Shadow gameplay: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func check(value: bool, message: String) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error(message)
