extends Control

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")
const Visuals = preload("res://minigames/energy_slice/energy_slice_visuals.gd")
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
var _fragments: Array[Dictionary] = []
var _bursts: Array[Dictionary] = []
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
var _hands: Dictionary = {}
var _anchors: Dictionary = {}
var _trails: Array[Dictionary] = []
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
var _stage_container: SubViewportContainer
var _stage_view: SubViewport
var _stage_camera: Camera3D
var _actors: Node3D
var _fx: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	_rng.randomize()
	_build_3d_stage()
	_build_hud()
	_on_resized()
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	resized.connect(_on_resized)
	_show_overlay(_t("title"), _t("instructions"), _t("start"), _start_game)
	_update_hud()


func _process(delta: float) -> void:
	_read_hands(delta)
	_update_dwell(delta)
	if not _running or _paused:
		_reset_anchors()
		_redraw_stage()
		return
	# A lost sensor must not silently spend lives while the player cannot act.
	if not InputManager.is_player_tracked():
		_reset_anchors()
		_redraw_stage()
		return
	if _ready_in > 0.0:
		_ready_in = maxf(0.0, _ready_in - delta)
		_reset_anchors()
		_redraw_stage()
		return

	_elapsed += delta
	_spawn_in -= delta
	if _spawn_in <= 0.0:
		_spawn_in = _spawn_interval() if _spawn_target() else 0.25
	_advance_targets(delta)
	_handle_cut()
	_advance_fragments(delta)
	_advance_bursts(delta)
	for index in range(_trails.size() - 1, -1, -1):
		_trails[index].time = float(_trails[index].time) - delta
		if float(_trails[index].time) <= 0.0:
			_trails.remove_at(index)
	_message_time = maxf(0.0, _message_time - delta)
	_update_hud()
	_redraw_stage()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_dragging = event.pressed
		_anchors[&"right"] = event.position
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _running:
			_toggle_pause()


func _build_3d_stage() -> void:
	_stage_container = SubViewportContainer.new()
	_stage_container.name = "EnergyModels3D"
	_stage_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_container.stretch = true
	_stage_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage_container)
	_stage_view = SubViewport.new()
	_stage_view.size = Vector2i(1280, 720)
	_stage_view.transparent_bg = true
	_stage_view.own_world_3d = true
	_stage_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_stage_container.add_child(_stage_view)
	var world := Node3D.new()
	_stage_view.add_child(world)
	_actors = Node3D.new()
	_actors.name = "ThrownEnergy"
	world.add_child(_actors)
	_stage_camera = Camera3D.new()
	_stage_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_stage_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_stage_camera.size = 16.0
	_stage_camera.position = Vector3(0.0, 0.0, 20.0)
	world.add_child(_stage_camera)
	_stage_camera.make_current()
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.TRANSPARENT
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("a7c9d0")
	environment.environment.ambient_light_energy = 0.75
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-28.0, -24.0, 0.0)
	light.light_energy = 1.5
	world.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(20.0, 155.0, 0.0)
	fill.light_color = Color("64dacc")
	fill.light_energy = 0.45
	world.add_child(fill)
	_fx = Control.new()
	_fx.name = "BladeAndLabels"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)


func _read_hands(delta: float) -> void:
	var point := InputManager.get_normalized_hand_position()
	_hand = Vector2(point.x * size.x, (1.0 - point.y) * size.y)
	var next: Dictionary = {}
	var live_hands := InputManager.get_normalized_hands()
	for key in live_hands:
		var normalized: Vector2 = live_hands[key]
		var destination := Vector2(normalized.x * size.x, (1.0 - normalized.y) * size.y)
		if _hands.has(key):
			var smoothing := AccessibilityManager.get_smoothing()
			var blend := 1.0 - pow(smoothing, maxf(delta, 0.001) * 60.0)
			destination = Vector2(_hands[key]).lerp(destination, blend)
		next[key] = destination
	_hands = next
	for key in _anchors.keys():
		if not _hands.has(key):
			_anchors.erase(key)


func _reset_anchors() -> void:
	_anchors = _hands.duplicate()
	_cut_anchor = _hand


func _screen_to_world(point: Vector2, depth: float = 0.0) -> Vector3:
	var width := maxf(1.0, size.x)
	return Vector3((point.x / width - 0.5) * 16.0,
		(0.5 - point.y / maxf(1.0, size.y)) * 16.0 * size.y / width, depth)


func _redraw_stage() -> void:
	queue_redraw()
	if _fx != null:
		_fx.queue_redraw()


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
	if _targets.size() >= 8:
		return false
	if _next_kind == &"" or _next_lane < 0:
		_prepare_next_target()
	if _next_lane < 0:
		return false
	var kind := _next_kind
	var lane := _next_lane
	var pace := 1.0 + 0.35 * minf(_elapsed / 95.0, 1.0)
	_create_target(kind, lane, pace, 0.0)
	# Throw matching fossil-energy props together: one long sweep can score
	# several cuts, while protected renewable props stay in their own lane.
	if _elapsed > 11.0 and Rules.is_fossil(kind) and _rng.randf() < 0.42:
		var second_lane := lane + 1 if lane < 4 else lane - 1
		if _lane_safe(second_lane, kind):
			_create_target(FOSSILS[_rng.randi_range(0, FOSSILS.size() - 1)],
				second_lane, pace, 0.10)
	if _elapsed > 38.0 and Rules.is_fossil(kind) and _rng.randf() < 0.16:
		var third_lane := lane - 1 if lane > 0 else lane + 2
		if _lane_safe(third_lane, kind) and _targets.size() < 8:
			_create_target(FOSSILS[_rng.randi_range(0, FOSSILS.size() - 1)],
				third_lane, pace, 0.20)
	_next_kind = &""
	_prepare_next_target()
	return true


func _lane_safe(lane: int, kind: StringName) -> bool:
	if lane < 0 or lane > 4:
		return false
	for target in _targets:
		if Rules.is_fossil(target.kind) != Rules.is_fossil(kind) and abs(lane - int(target.lane)) < 2:
			return false
	return true


func _create_target(kind: StringName, lane: int, pace: float, stagger: float) -> void:
	var point := Vector2(size.x * (0.17 + 0.165 * float(lane)),
		_board_bottom() + _target_radius() + stagger * size.y)
	var visual := Visuals.create_target(kind) as Node3D
	_actors.add_child(visual)
	visual.position = _screen_to_world(point)
	_targets.append({
		"kind": kind,
		"lane": lane,
		"position": point,
		"velocity": Vector2(_rng.randf_range(-55.0, 55.0) * size.x / 1920.0,
			-(1.12 + stagger * 0.20) * maxf(420.0, size.y) * pace),
		"pace": pace,
		"radius": _target_radius(),
		"visual": visual,
		"spin": _rng.randf_range(-1.9, 1.9),
	})


func _advance_targets(delta: float) -> void:
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		var velocity: Vector2 = target.velocity
		velocity.y += maxf(420.0, size.y) * 0.91 * pow(float(target.pace), 2.0) * delta
		target.velocity = velocity
		target.position = Vector2(target.position) + velocity * delta
		var visual := target.get("visual") as Node3D
		if visual != null:
			visual.position = _screen_to_world(target.position)
			visual.rotation.y += float(target.get("spin", 0.0)) * delta
			visual.rotation.z += float(target.get("spin", 0.0)) * delta * 0.4
		_targets[index] = target
		if velocity.y > 0.0 and Vector2(target.position).y > _board_bottom() + float(target.radius) * 2.0:
			if Rules.is_fossil(target.kind):
				rules.miss_fossil()
				_flash(_t("missed") % _item(target.kind))
				AudioManager.play_sfx(&"lights_off")
			if visual != null:
				visual.queue_free()
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return


func _handle_cut() -> void:
	if InputManager.get_active_source() == &"mouse_keyboard" and not _mouse_dragging:
		_reset_anchors()
		return
	for key in _hands:
		var end: Vector2 = _hands[key]
		if not _anchors.has(key):
			_anchors[key] = end
			continue
		var start: Vector2 = _anchors[key]
		_anchors[key] = end
		if start.distance_to(end) < maxf(18.0, size.x * 0.012):
			continue
		if start.distance_to(end) > size.x * 0.43:
			continue
		if not AccessibilityManager.is_reduced_motion():
			_trails.append({"start": start, "end": end, "time": 0.15,
				"color": TEAL if key == &"right" else Color("ffd18c")})
		_slice_between(start, end)
		if not _running:
			return


func _slice_between(start: Vector2, end: Vector2) -> void:
	var hit_fossil := false
	var gained_life := false
	var earned_points := 0
	var mistake_text := ""
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		if Rules.segment_hits_circle(start, end, target.position, float(target.radius) + 14.0):
			var result: Dictionary = rules.cut(target.kind, _elapsed)
			if result.mistake:
				mistake_text = _t("protect") % _item(target.kind)
				AudioManager.play_sfx(&"lights_off")
			else:
				hit_fossil = true
				earned_points += int(result.points)
				gained_life = gained_life or bool(result.life_gained)
				AudioManager.play_sfx(&"confirm")
			_split_target(target)
			_emit_burst(target.position, AMBER if Rules.is_fossil(target.kind) else TEAL)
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


func _split_target(target: Dictionary) -> void:
	var original := target.get("visual") as Node3D
	if original != null:
		original.queue_free()
	for side in [-1, 1]:
		var fragment := Visuals.create_fragment(target.kind, side) as Node3D
		_actors.add_child(fragment)
		fragment.position = _screen_to_world(target.position)
		_fragments.append({"visual": fragment, "position": Vector2(target.position),
			"velocity": Vector2(float(side) * _rng.randf_range(150.0, 230.0),
				_rng.randf_range(-210.0, -90.0)), "spin": float(side) * 4.5,
			"time": 0.70})


func _advance_fragments(delta: float) -> void:
	for index in range(_fragments.size() - 1, -1, -1):
		var part: Dictionary = _fragments[index]
		part.time = float(part.time) - delta
		var velocity: Vector2 = part.velocity
		velocity.y += maxf(420.0, size.y) * 1.25 * delta
		part.velocity = velocity
		part.position = Vector2(part.position) + velocity * delta
		var visual := part.visual as Node3D
		visual.position = _screen_to_world(part.position)
		visual.rotation.z += float(part.spin) * delta
		_fragments[index] = part
		if float(part.time) <= 0.0:
			visual.queue_free()
			_fragments.remove_at(index)


func _emit_burst(point: Vector2, ink: Color) -> void:
	if AccessibilityManager.is_reduced_motion():
		return
	for particle in range(10):
		var angle := _rng.randf_range(0.0, TAU)
		var speed := _rng.randf_range(90.0, 300.0)
		_bursts.append({"position": point, "velocity": Vector2.RIGHT.rotated(angle) * speed,
			"time": 0.42, "color": ink, "radius": _rng.randf_range(3.0, 8.0)})


func _advance_bursts(delta: float) -> void:
	for index in range(_bursts.size() - 1, -1, -1):
		var spark: Dictionary = _bursts[index]
		spark.time = float(spark.time) - delta
		spark.position = Vector2(spark.position) + Vector2(spark.velocity) * delta
		_bursts[index] = spark
		if float(spark.time) <= 0.0:
			_bursts.remove_at(index)


func _start_game() -> void:
	rules = Rules.new()
	for target in _targets:
		var visual := target.get("visual") as Node3D
		if visual != null:
			visual.queue_free()
	for part in _fragments:
		var visual := part.get("visual") as Node3D
		if visual != null:
			visual.queue_free()
	_targets.clear()
	_fragments.clear()
	_bursts.clear()
	_trails.clear()
	_elapsed = 0.0
	_spawn_in = 0.7
	_ready_in = 1.4
	_next_kind = &""
	_prepare_next_target()
	_running = true
	_paused = false
	_message = ""
	_message_extra = ""
	_reset_anchors()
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
		_reset_anchors()
	_update_hud()


func _flash(text: String, extra: String = "") -> void:
	_message = text
	_message_extra = extra
	_message_time = 1.15


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("091723"))
	var top := _board_top()
	var bottom := _board_bottom()
	draw_rect(Rect2(12.0, top, size.x - 24.0, bottom - top), BOARD)
	draw_rect(Rect2(12.0, top, size.x - 24.0, bottom - top), Color("32526b"), false, 2.0)
	for line_index in range(1, 4):
		var line_y := lerpf(top, bottom, float(line_index) / 4.0)
		draw_line(Vector2(24.0, line_y), Vector2(size.x - 24.0, line_y),
			Color(0.20, 0.43, 0.52, 0.10), 2.0)
	# A quiet city silhouette keeps the arcade game tied to the city the player
	# is restoring; the energy props and blade remain the focal point.
	for block in range(18):
		var width := size.x / 18.0
		var height := (24.0 + float((block * 17) % 5) * 12.0) * size.y / 1080.0
		draw_rect(Rect2(block * width, bottom - height, width - 4.0, height),
			Color("162d3b"))
		if rules.score > 0:
			var power := clampf(float(rules.score) / 500.0, 0.0, 1.0)
			if float(block) / 18.0 < power:
				draw_rect(Rect2(block * width + width * 0.35, bottom - height + 10.0,
					width * 0.22, 7.0), Color("89dac9"))


func _draw_fx() -> void:
	var top := _board_top()
	var bottom := _board_bottom()
	for target in _targets:
		_draw_target(target)
	if _running and not _paused and _ready_in <= 0.0 and _spawn_in <= 0.55 and _next_lane >= 0:
		var cue_x := size.x * (0.17 + 0.165 * float(_next_lane))
		var cue_ink := AMBER if Rules.is_fossil(_next_kind) else TEAL
		_fx.draw_arc(Vector2(cue_x, bottom - 18.0), 32.0, PI, TAU, 18, cue_ink, 4.0, true)
		_draw_centered(_item(_next_kind), Vector2(cue_x, bottom - 38.0), 20, cue_ink, -1.0, _fx)
	for spark in _bursts:
		var ink: Color = spark.color
		ink.a = clampf(float(spark.time) / 0.42, 0.0, 1.0)
		_fx.draw_circle(spark.position, float(spark.radius), ink)
	for trail in _trails:
		var alpha := clampf(float(trail.time) / 0.15, 0.0, 1.0)
		var ink: Color = trail.color
		_fx.draw_line(trail.start, trail.end, Color(ink.r, ink.g, ink.b, 0.18 * alpha), 34.0)
		_fx.draw_line(trail.start, trail.end, Color(ink.r, ink.g, ink.b, 0.95 * alpha), 7.0)
	if InputManager.is_player_tracked():
		for key in _hands:
			var point: Vector2 = _hands[key]
			var ink := TEAL if key == &"right" else Color("ffd18c")
			_fx.draw_circle(point, 27.0, Color(ink.r, ink.g, ink.b, 0.14))
			_fx.draw_arc(point, 17.0, 0.0, TAU, 28, ink, 3.0, true)
			_fx.draw_circle(point, 6.0, Color.WHITE)
	if _message_time > 0.0:
		_draw_centered(_message, Vector2(size.x * 0.5, top + 50.0), 28, Color.WHITE, -1.0, _fx)
		if not _message_extra.is_empty():
			_draw_centered(_message_extra, Vector2(size.x * 0.5, top + 82.0), 24, Color("b5ffff"), -1.0, _fx)
	if _running and not _paused and _ready_in > 0.0:
		_draw_centered(_t("ready") + "  " + str(ceili(_ready_in)), size * 0.5, 42, Color.WHITE, -1.0, _fx)
	if not _running and _overlay == null:
		_draw_centered(_t("ready"), size * 0.5, 32, Color.WHITE, -1.0, _fx)
	for index in range(Rules.MAX_LIVES):
		var colour := Color.WHITE if index < rules.lives else Color(0.24, 0.32, 0.38, 0.8)
		_fx.draw_texture_rect(KENNEY_STAR, Rect2(Vector2(22.0 + index * 49.0, bottom + 22.0), Vector2(39.0, 38.0)), false, colour)


func _draw_target(target: Dictionary) -> void:
	var point: Vector2 = target.position
	var radius: float = target.radius
	var fossil: bool = Rules.is_fossil(target.kind)
	var accent := AMBER if fossil else TEAL
	var label := _item(target.kind)
	var font := ThemeDB.fallback_font
	var font_size := clampi(int(size.x * 0.016), 14, 20)
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 26.0
	var plate := Rect2(point.x - width * 0.5, point.y + radius * 0.75, width, 31.0)
	_fx.draw_rect(plate, Color("102c3b") if not fossil else Color("443021"))
	_fx.draw_rect(plate, accent, false, 2.0)
	_draw_centered(label, plate.position + Vector2(width * 0.5, 23.0), font_size,
		Color.WHITE, -1.0, _fx)


func _draw_centered(value: String, baseline: Vector2, font_size: int, ink: Color,
		max_width: float = -1.0, canvas: CanvasItem = null) -> void:
	var font := ThemeDB.fallback_font
	var width_limit := max_width if max_width > 0.0 else maxf(80.0, size.x - 32.0)
	while font_size > 15 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width_limit:
		font_size -= 1
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var surface := canvas if canvas != null else self
	surface.draw_string(font, baseline - Vector2(text_width * 0.5, 0.0), value,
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
	if _fx != null:
		_fx.queue_redraw()
	_pause_button.custom_minimum_size = Vector2(180, 84) if size.x >= 1100.0 else Vector2(130, 66)
	_score_label.add_theme_font_size_override("font_size", 23 if size.x < 900.0 else 30)
	_life_label.add_theme_font_size_override("font_size", 19 if size.x < 900.0 else 26)
	_recovery_label.add_theme_font_size_override("font_size", 16 if size.x < 900.0 else 20)
	if _overlay != null:
		_on_locale_changed(LocalizationManager.get_locale())
	queue_redraw()
