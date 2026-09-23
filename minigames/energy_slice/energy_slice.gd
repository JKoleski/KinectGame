extends Control

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")
const KENNEY_STAR: Texture2D = preload("res://assets/ui/kenney/star.svg")
const FOSSILS: Array[StringName] = [&"oil", &"gas", &"coal"]
const RENEWABLES: Array[StringName] = [&"water", &"wind", &"solar"]
const TEXT_KEYS := {
	"title": "ui.energy_slice.title",
	"instructions": "ui.energy_slice.instructions",
	"start": "ui.energy_slice.start",
	"score": "ui.energy_slice.score",
	"lives": "ui.energy_slice.lives",
	"hud_full": "ui.energy_slice.hud_full",
	"hud_recovery": "ui.energy_slice.hud_recovery",
	"pause": "ui.energy_slice.pause",
	"paused": "ui.energy_slice.paused",
	"pause_hint": "ui.energy_slice.pause_hint",
	"continue": "ui.energy_slice.continue",
	"menu": "ui.energy_slice.menu",
	"game_over": "ui.energy_slice.game_over",
	"game_over_hint": "ui.energy_slice.game_over_hint",
	"retry": "ui.energy_slice.retry",
	"missed": "ui.energy_slice.missed",
	"protect": "ui.energy_slice.protect",
	"life_gained": "ui.energy_slice.life_gained",
	"combo": "ui.energy_slice.combo",
	"ready": "ui.energy_slice.ready",
	"oil": "ui.energy_slice.oil",
	"gas": "ui.energy_slice.gas",
	"coal": "ui.energy_slice.coal",
	"water": "ui.energy_slice.water",
	"wind": "ui.energy_slice.wind",
	"solar": "ui.energy_slice.solar",
}
const TEAL := Color("57dfd2")
const AMBER := Color("f5ad57")
const BOARD := Color("101d30")

var rules = Rules.new()
var _rng := RandomNumberGenerator.new()
var _targets: Array[Dictionary] = []
var _elapsed := 0.0
var _spawn_in := 0.9
var _ready_in := 0.0
var _next_kind: StringName = &""
var _next_lane := -1
var _running := false
var _paused := false
var _mouse_dragging := false
var _cut_anchor := Vector2.ZERO
var _hand := Vector2.ZERO
var _trail_start := Vector2.ZERO
var _trail_end := Vector2.ZERO
var _trail_time := 0.0
var _message := ""
var _message_extra := ""
var _message_time := 0.0
var _hud: VBoxContainer
var _score_label: Label
var _life_label: Label
var _recovery_label: Label
var _recovery_bar: ProgressBar
var _pause_button: Button
var _overlay: Control
var _overlay_orb: Panel
var _dwell_button: Button
var _dwell_time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_rng.randomize()
	_build_hud()
	_on_resized()
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	resized.connect(_on_resized)
	_show_overlay(_t("title"), _t("instructions"), _t("start"), _start_game)
	_update_hud()


func _process(delta: float) -> void:
	_hand = Vector2(InputManager.get_normalized_hand_position().x * size.x,
		(1.0 - InputManager.get_normalized_hand_position().y) * size.y)
	_update_dwell(delta)
	if not _running or _paused:
		_cut_anchor = _hand
		queue_redraw()
		return
	# A lost sensor must not silently spend lives while the player cannot act.
	if not InputManager.is_player_tracked():
		_cut_anchor = _hand
		queue_redraw()
		return
	if _ready_in > 0.0:
		_ready_in = maxf(0.0, _ready_in - delta)
		_cut_anchor = _hand
		queue_redraw()
		return

	_elapsed += delta
	_spawn_in -= delta
	if _spawn_in <= 0.0:
		_spawn_in = _spawn_interval() if _spawn_target() else 0.25
	_advance_targets(delta)
	_handle_cut()
	_trail_time = maxf(0.0, _trail_time - delta)
	_message_time = maxf(0.0, _message_time - delta)
	_update_hud()
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_dragging = event.pressed
		_cut_anchor = event.position
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _running:
			_toggle_pause()


func _board_top() -> float:
	return minf(140.0, size.y * 0.20)


func _board_bottom() -> float:
	return size.y - minf(106.0, size.y * 0.17)


func _target_radius() -> float:
	return clampf(size.x * 0.039, 42.0, 66.0)


func _spawn_interval() -> float:
	return lerpf(1.55, 0.57, minf(_elapsed / 95.0, 1.0))


func _prepare_next_target() -> void:
	_next_kind = FOSSILS[_rng.randi_range(0, FOSSILS.size() - 1)] if _elapsed < 0.01 or _rng.randf() < 0.72 else RENEWABLES[_rng.randi_range(0, RENEWABLES.size() - 1)]
	_next_lane = -1
	var first_lane := _rng.randi_range(0, 4)
	for offset in range(5):
		var candidate := (first_lane + offset) % 5
		var safe := true
		for target in _targets:
			if Rules.is_fossil(target.kind) != Rules.is_fossil(_next_kind) and abs(candidate - int(target.lane)) < 2:
				safe = false
				break
		if safe:
			_next_lane = candidate
			break


func _spawn_target() -> bool:
	if _targets.size() >= 7:
		return false
	if _next_kind == &"" or _next_lane < 0:
		_prepare_next_target()
	if _next_lane < 0:
		return false
	var kind := _next_kind
	var lane := _next_lane
	var x := size.x * (0.17 + 0.165 * float(lane))
	var pace := 1.0 + 0.35 * minf(_elapsed / 95.0, 1.0)
	var height := maxf(420.0, size.y)
	_targets.append({
		"kind": kind,
		"lane": lane,
		"position": Vector2(x, _board_bottom() + _target_radius()),
		"velocity": Vector2(_rng.randf_range(-65.0, 65.0) * size.x / 1920.0,
			-0.98 * height * pace),
		"pace": pace,
		"radius": _target_radius(),
	})
	if _elapsed > 18.0 and Rules.is_fossil(kind) and _rng.randf() < 0.23 and _targets.size() < 6 and lane < 4:
		var companion: Dictionary = _targets.back().duplicate()
		companion.kind = FOSSILS[_rng.randi_range(0, FOSSILS.size() - 1)]
		companion.lane = lane + 1
		companion.position.x = size.x * (0.17 + 0.165 * float(lane + 1))
		companion.position.y += 32.0
		companion.velocity += Vector2(-40.0, -45.0)
		_targets.append(companion)
	_next_kind = &""
	_prepare_next_target()
	return true


func _advance_targets(delta: float) -> void:
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		var velocity: Vector2 = target.velocity
		velocity.y += maxf(420.0, size.y) * 0.91 * pow(float(target.pace), 2.0) * delta
		target.velocity = velocity
		target.position = Vector2(target.position) + velocity * delta
		_targets[index] = target
		if velocity.y > 0.0 and Vector2(target.position).y > _board_bottom() + float(target.radius) * 2.0:
			if Rules.is_fossil(target.kind):
				rules.miss_fossil()
				_flash(_t("missed") % _item(target.kind))
				AudioManager.play_sfx(&"lights_off")
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return


func _handle_cut() -> void:
	if not InputManager.is_player_tracked():
		_cut_anchor = _hand
		return
	if InputManager.get_active_source() == &"mouse_keyboard" and not _mouse_dragging:
		_cut_anchor = _hand
		return
	if _cut_anchor.distance_to(_hand) < 18.0:
		return
	var start := _cut_anchor
	_cut_anchor = _hand
	_trail_start = start
	_trail_end = _hand
	_trail_time = 0.0 if AccessibilityManager.is_reduced_motion() else 0.13
	var hit_fossil := false
	var gained_life := false
	var earned_points := 0
	var mistake_text := ""
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		if Rules.segment_hits_circle(start, _hand, target.position, float(target.radius) + 24.0):
			var result: Dictionary = rules.cut(target.kind, _elapsed)
			if result.mistake:
				mistake_text = _t("protect") % _item(target.kind)
				AudioManager.play_sfx(&"lights_off")
			else:
				hit_fossil = true
				earned_points += int(result.points)
				gained_life = gained_life or bool(result.life_gained)
				AudioManager.play_sfx(&"confirm")
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return
	if not mistake_text.is_empty():
		_flash(mistake_text)
	elif hit_fossil:
		_flash(_t("combo") % [earned_points, rules.combo], _t("life_gained") % 1 if gained_life else "")
		if gained_life:
			AudioManager.play_sfx(&"minigame_success")


func _start_game() -> void:
	rules = Rules.new()
	_targets.clear()
	_elapsed = 0.0
	_spawn_in = 0.7
	_ready_in = 1.4
	_next_kind = &""
	_prepare_next_target()
	_running = true
	_paused = false
	_message = ""
	_message_extra = ""
	_cut_anchor = _hand
	_close_overlay()
	_update_hud()


func _game_over() -> void:
	_running = false
	_mouse_dragging = false
	_pause_button.visible = false
	_show_overlay(_t("game_over"), _t("game_over_hint") % rules.score,
		_t("retry"), _start_game)


func _toggle_pause() -> void:
	_paused = not _paused
	if _paused:
		_show_overlay(_t("paused"), _t("pause_hint"), _t("continue"), _toggle_pause)
	else:
		_close_overlay()
		_ready_in = 1.0
		_cut_anchor = _hand
	_update_hud()


func _flash(text: String, extra: String = "") -> void:
	_message = text
	_message_extra = extra
	_message_time = 1.15


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("08121f"))
	var top := _board_top()
	var bottom := _board_bottom()
	draw_rect(Rect2(12.0, top, size.x - 24.0, bottom - top), BOARD)
	draw_rect(Rect2(12.0, top, size.x - 24.0, bottom - top), Color("38516a"), false, 3.0)
	for line_index in range(1, 5):
		var line_x := size.x * float(line_index) / 5.0
		draw_line(Vector2(line_x, top + 8.0), Vector2(line_x, bottom - 8.0),
			Color(0.35, 0.52, 0.62, 0.13), 2.0)
	for target in _targets:
		_draw_target(target)
	if _running and not _paused and _ready_in <= 0.0 and _spawn_in <= 0.55 and _next_lane >= 0:
		var cue_x := size.x * (0.17 + 0.165 * float(_next_lane))
		var cue_ink := AMBER if Rules.is_fossil(_next_kind) else TEAL
		draw_arc(Vector2(cue_x, bottom - 18.0), 34.0, PI, TAU, 18, cue_ink, 5.0, true)
		_draw_centered(_item(_next_kind), Vector2(cue_x, bottom - 34.0), 21, cue_ink)
	if _trail_time > 0.0:
		var alpha := _trail_time / 0.13
		draw_line(_trail_start, _trail_end, Color(0.22, 0.9, 0.95, 0.20 * alpha), 38.0)
		draw_line(_trail_start, _trail_end, Color(0.7, 1.0, 1.0, 0.8 * alpha), 8.0)
	if InputManager.is_player_tracked():
		draw_circle(_hand, 32.0, Color(0.18, 0.89, 0.96, 0.13))
		draw_circle(_hand, 22.0, Color(0.3, 0.95, 1.0, 0.24))
		draw_arc(_hand, 16.0, 0.0, TAU, 28, Color("9cffff"), 3.0, true)
		draw_circle(_hand, 8.0, Color.WHITE)
	if _message_time > 0.0:
		_draw_centered(_message, Vector2(size.x * 0.5, top + 50.0), 28, Color.WHITE)
		if not _message_extra.is_empty():
			_draw_centered(_message_extra, Vector2(size.x * 0.5, top + 82.0), 24, Color("b5ffff"))
	if _running and not _paused and _ready_in > 0.0:
		_draw_centered(_t("ready") + "  " + str(ceili(_ready_in)), size * 0.5, 42, Color.WHITE)
	if not _running and _overlay == null:
		_draw_centered(_t("ready"), size * 0.5, 32, Color.WHITE)
	for index in range(Rules.MAX_LIVES):
		var colour := Color.WHITE if index < rules.lives else Color(0.24, 0.32, 0.38, 0.8)
		draw_texture_rect(KENNEY_STAR, Rect2(Vector2(22.0 + index * 49.0, bottom + 22.0), Vector2(39.0, 38.0)), false, colour)


func _draw_target(target: Dictionary) -> void:
	var point: Vector2 = target.position
	var radius: float = target.radius
	var fossil: bool = Rules.is_fossil(target.kind)
	var accent := AMBER if fossil else TEAL
	draw_circle(point, radius + 9.0, accent.darkened(0.66))
	draw_arc(point, radius + 6.0, 0.0, TAU, 36, accent, 5.0, true)
	draw_circle(point, radius - 2.0, Color("243040") if fossil else Color("173c42"))
	var p := point + Vector2(0.0, -10.0)
	match target.kind:
		&"oil":
			draw_rect(Rect2(p + Vector2(-17, -21), Vector2(34, 42)), accent)
			draw_line(p + Vector2(-17, -10), p + Vector2(17, -10), Color("473020"), 4.0)
			draw_line(p + Vector2(-17, 10), p + Vector2(17, 10), Color("473020"), 4.0)
		&"gas":
			draw_rect(Rect2(p + Vector2(-16, -15), Vector2(32, 37)), accent)
			draw_rect(Rect2(p + Vector2(-8, -23), Vector2(16, 9)), accent)
			draw_line(p + Vector2(-10, 2), p + Vector2(10, 2), Color("473020"), 3.0)
		&"coal":
			draw_colored_polygon(PackedVector2Array([p + Vector2(-24, 14), p + Vector2(-14, -16),
			p + Vector2(1, -24), p + Vector2(24, -7), p + Vector2(20, 17), p + Vector2(-5, 23)]), accent)
		&"water":
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -28), p + Vector2(-23, 6),
			p + Vector2(-15, 23), p + Vector2(0, 28), p + Vector2(15, 23), p + Vector2(23, 6)]), accent)
		&"wind":
			draw_circle(p, 6.0, accent)
			for blade in range(3):
				var angle := float(blade) * TAU / 3.0
				var outer := p + Vector2.RIGHT.rotated(angle) * 25.0
				draw_line(p, outer, accent, 8.0)
				draw_circle(outer, 7.0, accent)
		&"solar":
			draw_circle(p, 15.0, accent)
			for ray in range(8):
				var direction := Vector2.RIGHT.rotated(float(ray) * TAU / 8.0)
				draw_line(p + direction * 21.0, p + direction * 29.0, accent, 4.0)
	_draw_centered(_item(target.kind), point + Vector2(0, radius - 12.0),
		clampi(int(radius * 0.35), 17, 23), Color.WHITE, radius * 2.0 - 12.0)


func _draw_centered(value: String, baseline: Vector2, font_size: int, ink: Color, max_width: float = -1.0) -> void:
	var font := ThemeDB.fallback_font
	var width_limit := max_width if max_width > 0.0 else maxf(80.0, size.x - 32.0)
	while font_size > 15 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width_limit:
		font_size -= 1
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, baseline - Vector2(text_width * 0.5, 0.0), value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)


func _build_hud() -> void:
	_hud = VBoxContainer.new()
	_hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud.anchor_right = 1.0
	_hud.offset_left = 22.0
	_hud.offset_right = -22.0
	_hud.offset_top = 14.0
	_hud.add_theme_constant_override("separation", 5)
	add_child(_hud)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_hud.add_child(row)
	_score_label = _label("", 30, Color.WHITE)
	_score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_score_label)
	_life_label = _label("", 26, Color("ffd58f"))
	_life_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_life_label)
	_pause_button = _button(_t("pause"))
	_pause_button.custom_minimum_size = Vector2(180, 84) if size.x >= 1100.0 else Vector2(130, 66)
	_pause_button.pressed.connect(_toggle_pause)
	row.add_child(_pause_button)
	_recovery_label = _label("", 20, Color("a8d9df"))
	_recovery_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud.add_child(_recovery_label)
	_recovery_bar = ProgressBar.new()
	_recovery_bar.custom_minimum_size = Vector2(0, 12)
	_recovery_bar.max_value = Rules.RECOVERY_CUTS
	_recovery_bar.show_percentage = false
	_recovery_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recovery_bar.add_theme_stylebox_override("background", _button_style(Color("305066")))
	_recovery_bar.add_theme_stylebox_override("fill", _button_style(Color("9ce4dc")))
	_hud.add_child(_recovery_bar)


func _update_hud() -> void:
	_score_label.text = _t("score") % rules.score
	_life_label.text = _t("lives") % [rules.lives, Rules.MAX_LIVES]
	if rules.lives < Rules.MAX_LIVES:
		_recovery_label.text = _t("hud_recovery") % [rules.recovery_progress, Rules.RECOVERY_CUTS]
		_recovery_bar.value = rules.recovery_progress
		_recovery_bar.visible = true
	else:
		_recovery_label.text = _t("hud_full") % rules.combo
		_recovery_bar.visible = false
	_pause_button.text = _t("pause")
	_pause_button.visible = _running


func _show_overlay(title: String, explanation: String, primary_text: String, action: Callable) -> void:
	_close_overlay()
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.06, 0.11, 0.82)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(centre)
	var panel := PanelContainer.new()
	var wide := size.x >= 760.0 and size.y >= 540.0
	var compact := size.y < 600.0
	panel.custom_minimum_size = Vector2(minf(1000.0 if wide else 700.0, size.x - 32.0), 0.0)
	panel.add_theme_stylebox_override("panel", _panel_style())
	centre.add_child(panel)
	var margin := MarginContainer.new()
	var padding := 16 if compact else 24
	margin.add_theme_constant_override("margin_left", padding)
	margin.add_theme_constant_override("margin_right", padding)
	margin.add_theme_constant_override("margin_top", padding)
	margin.add_theme_constant_override("margin_bottom", padding)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12 if compact else 18)
	margin.add_child(column)
	var heading := _label(title, 30 if compact else 36, Color.WHITE)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	var content: BoxContainer = HBoxContainer.new() if wide else VBoxContainer.new()
	content.add_theme_constant_override("separation", 18 if compact else 28)
	column.add_child(content)
	var body := _label(explanation, 18 if compact else 22, Color("d4e3ea"))
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if wide else HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(body)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 12 if compact else 18)
	if wide:
		actions.custom_minimum_size.x = 300.0 if size.x >= 1200.0 else 220.0
	content.add_child(actions)
	var main_button := _button(primary_text)
	main_button.custom_minimum_size = Vector2(0, 140 if size.x >= 1200.0 else (88 if wide else 68))
	main_button.pressed.connect(action)
	actions.add_child(main_button)
	var menu_button := _button(_t("menu"))
	menu_button.custom_minimum_size = Vector2(0, 140 if size.x >= 1200.0 else (82 if wide else 62))
	menu_button.pressed.connect(func() -> void: SceneManager.open_menu())
	actions.add_child(menu_button)
	_overlay_orb = Panel.new()
	_overlay_orb.name = "OverlayOrb"
	_overlay_orb.size = Vector2(44.0, 44.0)
	_overlay_orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var orb_style := StyleBoxFlat.new()
	orb_style.bg_color = Color("b5ffff")
	orb_style.set_corner_radius_all(22)
	orb_style.shadow_color = Color(0.30, 0.90, 1.0, 0.78)
	orb_style.shadow_size = 18
	_overlay_orb.add_theme_stylebox_override("panel", orb_style)
	_overlay.add_child(_overlay_orb)


func _close_overlay() -> void:
	_dwell_button = null
	_dwell_time = 0.0
	_overlay_orb = null
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


func _update_dwell(delta: float) -> void:
	if _overlay_orb != null:
		_overlay_orb.visible = InputManager.is_player_tracked()
		_overlay_orb.position = _hand - _overlay_orb.size * 0.5
	if not InputManager.is_player_tracked():
		_set_dwell_progress(_dwell_button, 0.0)
		_dwell_button = null
		_dwell_time = 0.0
		return
	var buttons: Array[Button] = []
	if _overlay != null:
		_collect_buttons(_overlay, buttons)
	elif _pause_button.visible:
		buttons.append(_pause_button)
	var hovered: Button = null
	for button in buttons:
		if button.is_visible_in_tree() and button.get_global_rect().has_point(_hand):
			hovered = button
			break
	if hovered != _dwell_button:
		_set_dwell_progress(_dwell_button, 0.0)
		_dwell_button = hovered
		_dwell_time = 0.0
	elif hovered != null:
		_dwell_time += delta
		_set_dwell_progress(hovered, minf(_dwell_time, 1.0))
		if _dwell_time >= 1.0:
			_dwell_time = 0.0
			_set_dwell_progress(hovered, 0.0)
			hovered.pressed.emit()


func _set_dwell_progress(button: Button, value: float) -> void:
	if button == null or not is_instance_valid(button):
		return
	var bar := button.get_node_or_null("DwellProgress") as ProgressBar
	if bar != null:
		bar.value = value * 100.0


func _collect_buttons(parent: Node, buttons: Array[Button]) -> void:
	for child in parent.get_children():
		if child is Button:
			buttons.append(child)
		_collect_buttons(child, buttons)


func _label(value: String, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", ink)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _button(value: String) -> Button:
	var button := Button.new()
	button.text = value
	button.add_theme_font_size_override("font_size", 24)
	button.add_theme_color_override("font_color", Color("132535"))
	button.add_theme_color_override("font_hover_color", Color("132535"))
	button.add_theme_stylebox_override("normal", _button_style(Color("9ce4dc")))
	button.add_theme_stylebox_override("hover", _button_style(Color("fff0ad")))
	button.add_theme_stylebox_override("pressed", _button_style(Color("f3b46c")))
	button.focus_mode = Control.FOCUS_ALL
	var progress := ProgressBar.new()
	progress.name = "DwellProgress"
	progress.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	progress.anchor_right = 1.0
	progress.anchor_top = 1.0
	progress.anchor_bottom = 1.0
	progress.offset_top = -11.0
	progress.offset_bottom = -3.0
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.add_theme_stylebox_override("background", _button_style(Color("305c68")))
	progress.add_theme_stylebox_override("fill", _button_style(Color("e2a34b")))
	button.add_child(progress)
	return button


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("1a3142")
	style.border_color = Color("9ce4dc")
	style.set_border_width_all(3)
	style.set_corner_radius_all(18)
	return style


func _button_style(ink: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = ink
	style.set_corner_radius_all(12)
	return style


func _t(key: String) -> String:
	return LocalizationManager.text(TEXT_KEYS[key])


func _item(kind: StringName) -> String:
	return _t(String(kind))


func _on_locale_changed(_code: String) -> void:
	_update_hud()
	if not _running and rules.lives <= 0:
		_show_overlay(_t("game_over"), _t("game_over_hint") % rules.score, _t("retry"), _start_game)
	elif _paused:
		_show_overlay(_t("paused"), _t("pause_hint"), _t("continue"), _toggle_pause)
	elif not _running:
		_show_overlay(_t("title"), _t("instructions"), _t("start"), _start_game)


func _on_resized() -> void:
	_pause_button.custom_minimum_size = Vector2(180, 84) if size.x >= 1100.0 else Vector2(130, 66)
	_score_label.add_theme_font_size_override("font_size", 23 if size.x < 900.0 else 30)
	_life_label.add_theme_font_size_override("font_size", 19 if size.x < 900.0 else 26)
	_recovery_label.add_theme_font_size_override("font_size", 16 if size.x < 900.0 else 20)
	if _overlay != null:
		_on_locale_changed(LocalizationManager.get_locale())
	queue_redraw()
