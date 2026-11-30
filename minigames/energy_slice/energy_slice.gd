## Energy Slice: slash fossil fuels as they fly, spare renewables. The title,
## pause, readiness and holds come from the minigame shell.
extends "res://minigames/common/minigame_base.gd"

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")
const Visuals = preload("res://minigames/energy_slice/energy_slice_visuals.gd")
const Throws = preload("res://minigames/energy_slice/energy_slice_throws.gd")
const ComboFire = preload("res://minigames/energy_slice/energy_slice_fire.gd")
const HandTrail = preload("res://minigames/energy_slice/hand_trail.gd")
const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const ORB_SHADER := preload("res://minigames/common/shaders/energy_orb.gdshader")
## One tile spans this many pixels at 1080 p, so the leaves stay the same
## size on screen whatever the window height.
const BACKGROUND_TILE_PX := Config.BACKGROUND_TILE_PX
## The orb body is ORB_BODY of the orb quad's half-width; the rest is glow.
## Matches the `body` uniform in energy_orb.gdshader.
const ORB_BODY := 0.7
## How far the orb reaches beyond the hit radius, as a multiple of it.
const ORB_REACH := 1.0 / ORB_BODY
## Orb glow: orange around oil, gas and coal, blue around clean sources.
const ORB_FOSSIL_GLOW := Visuals.FOSSIL_GLOW
const ORB_CLEAN_GLOW := Visuals.CLEAN_GLOW
const TEXT_KEYS := {
	"title": "ui.energy_slice.title",
	"tagline": "ui.energy_slice.tagline",
	"instructions": "ui.energy_slice.instructions",
	"start": "ui.energy_slice.start",
	"score": "ui.energy_slice.score",
	"lives": "ui.energy_slice.lives",
	"combo": "ui.energy_slice.combo",
	"pause": "ui.energy_slice.pause",
	"paused": "ui.energy_slice.paused",
	"continue": "ui.energy_slice.continue",
	"settings": "ui.energy_slice.settings",
	"together": "ui.energy_slice.together",
	"game_over": "ui.energy_slice.game_over",
	"game_over_hint": "ui.energy_slice.game_over_hint",
	"retry": "ui.energy_slice.retry",
	"life_gained": "ui.energy_slice.life_gained",
	"ready": "ui.energy_slice.ready",
	"hand_searching": "ui.energy_slice.hand_searching",
	"hand_found": "ui.energy_slice.hand_found",
	"mouse_ready": "ui.energy_slice.mouse_ready",
	"gesture": "ui.energy_slice.gesture",
	"starts_when_seen": "ui.energy_slice.starts_when_seen",
}
## The composed shadow image from the bridge, and how old it may be.
const SHADOW_SIZE := Vector2i(1280, 720)
const SHADOW_MAX_AGE_MS := 200
## How much the two previous shadow frames count against the newest, so a limb
## the sensor drops for one frame dims instead of blinking out.
const SHADOW_HISTORY_WEIGHT := 0.4
const LANES := 5
## Points and lost lives are a small, quick number, so they stay out of the way of the next throw.
const NUMBER_SCALE := 0.7
const NUMBER_HOLD := 0.35
## A lost life wears a heart, so its -1 never reads as points.
const LIFE_EMOTE := "heart"
## Combo heat eases toward its target at these rates per second.
const HEAT_RISE := 4.0
const HEAT_FALL := 1.8
## Cuts at or above this heat throw an ember burst.
const HEAT_BURST := Config.FIRE_BURST_HEAT
const BURST_EMBERS := Config.FIRE_BURST_EMBERS
const FRAGMENT_SECONDS := Config.FRAGMENT_SECONDS
const NO_HANDS: Dictionary = {}

var rules = Rules.new()
var _rng := RandomNumberGenerator.new()
var _targets: Array[Dictionary] = []
var _fragments: Array[Dictionary] = []
var _bursts: Array[Dictionary] = []
var _elapsed := 0.0
var _spawn_in := 0.9
var _next_kind: StringName = &""
var _next_lane := -1
## How the next throw flies: empty for straight, else Hard's throw type and its rolls.
var _next_plan: Dictionary = {}
var _difficulty := Throws.NORMAL
var _model_style := 0
var _prewarmed := false
var _extra := false
## Only exists while extra graphics are on.
var _fire: ComboFire
var _heat := 0.0
var _fire_lit := false
## Hand sphere diameter in pixels at 1080 p, from the settings.
var _hand_size: int = Config.HAND_SIZE_MIN
var _mouse_dragging := false
var _hands: Dictionary = {}
var _anchors: Dictionary = {}
## pointer -> seconds its cut anchor has waited for the hand to cover the minimum distance.
var _anchor_age: Dictionary = {}
## A pointer can follow a different hand or be rebound to a new sensor body.
var _hand_sources: Dictionary = {}
var _hand_trails: Dictionary = {}
var _trail_layer: Node2D
var _orb_layer: Control
var _item_glow_layer: Control
var _trail_style := -1
var _background_style := 0
var _look_reduced := false
## Easy: where the last throw peaks, so the next one picks a different height.
var _last_peak := -INF
var _score_label: Label
var _life_label: Label
var _lives_row: HBoxContainer
var _stage_container: SubViewportContainer
var _stage_view: SubViewport
var _stage_camera: Camera3D
var _actors: Node3D
var _fx: Control
var _shadow_view: TextureRect
var _shadow_key := ""
## The newest shadow frames, newest first, reused so no frame allocates a texture.
var _shadow_textures: Array[ImageTexture] = []
## How many of _shadow_textures hold frames of the current stretch of play.
var _shadow_history := 0
static var _ground_colors: Dictionary = {}
static var _item_glow: Texture2D


func _minigame_id() -> StringName:
	return &"energy_slice"


func _text_keys() -> Dictionary:
	return TEXT_KEYS


func _build_game() -> void:
	_rng.randomize()
	_build_3d_stage()
	_apply_look()
	UTFKctAccessibilityManager.profile_changed.connect(_apply_look.unbind(1))
	SaveManager.settings_changed.connect(_apply_look.unbind(1))


func _build_hud_items(row: HBoxContainer) -> void:
	var score_panel := _hud_panel("ScorePanel")
	row.add_child(score_panel)
	_score_label = Label.new()
	_score_label.name = "Score"
	_score_label.theme_type_variation = &"ScoreLabel"
	_score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_score_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_panel.add_child(_score_label)
	var lives_panel := _hud_panel("LivesPanel")
	row.add_child(lives_panel)
	var lives_column := VBoxContainer.new()
	lives_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lives_column.alignment = BoxContainer.ALIGNMENT_CENTER
	lives_column.add_theme_constant_override("separation", 2)
	lives_panel.add_child(lives_column)
	_life_label = Label.new()
	_life_label.name = "Lives"
	_life_label.theme_type_variation = &"CaptionLabel"
	_life_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lives_column.add_child(_life_label)
	_lives_row = HBoxContainer.new()
	_lives_row.name = "Stars"
	_lives_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lives_row.add_theme_constant_override("separation", 6)
	lives_column.add_child(_lives_row)
	for index in range(Rules.MAX_LIVES):
		var star := TextureRect.new()
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lives_row.add_child(star)


func _on_layout_changed() -> void:
	if _fx != null:
		_fx.queue_redraw()
	if _score_label == null:
		return
	var small := _is_small()
	if small:
		_score_label.add_theme_font_size_override("font_size", 28)
	else:
		_score_label.remove_theme_font_size_override("font_size")
	_life_label.visible = not small
	var star_side := 26.0 if small else 40.0
	for star in _lives_row.get_children():
		(star as Control).custom_minimum_size = Vector2(star_side, star_side)


func _on_hud_refresh() -> void:
	if _score_label == null:
		return
	_score_label.text = _t("score") % rules.score
	_life_label.text = _t("lives") % [rules.lives, Rules.MAX_LIVES]
	for index in range(_lives_row.get_child_count()):
		var star := _lives_row.get_child(index) as TextureRect
		star.texture = STAR if index < rules.lives else STAR_EMPTY
		star.modulate = Color.WHITE if index < rules.lives else get_theme_color(&"text_soft", &"GameColors")


func _on_frame(delta: float) -> void:
	_read_hands(delta)
	_update_trails(delta)
	_update_shadow()
	if _fire != null:
		_update_fire(delta)
	# Outside live play nothing moves, so the cut anchors follow the hands and
	# the first frame back cannot slice.
	if not _is_round_live():
		_reset_anchors()
	_redraw_stage()


func _on_round_started() -> void:
	rules = Rules.new()
	for target in _targets:
		_free_target(target)
	for part in _fragments:
		var visual := part.get("visual") as Node3D
		if visual != null:
			visual.queue_free()
	_targets.clear()
	_fragments.clear()
	_bursts.clear()
	for trail in _hand_trails.values():
		trail.clear()
	_difficulty = clampi(SaveManager.get_settings().difficulty, Throws.EASY, Throws.HARD)
	_read_hand_size()
	_heat = 0.0
	_fire_lit = false
	if _fire != null:
		_fire.clear()
	_elapsed = 0.0
	_spawn_in = Config.FIRST_SPAWN_DELAY
	_next_kind = &""
	_prepare_next_target()
	_last_peak = -INF
	_reset_anchors()


func _on_round_process(delta: float) -> void:
	_elapsed += delta
	_spawn_in -= delta
	if _spawn_in <= 0.0:
		_spawn_in = _spawn_interval() if _spawn_target() else 0.25
	_advance_targets(delta)
	if not _fossil_in_view():
		rules.hold_combo(delta)
	_handle_cut(delta)
	_advance_fragments(delta)
	_advance_bursts(delta)
	_update_hud()
	_redraw_stage()


func _on_round_paused(now_paused: bool) -> void:
	if not now_paused:
		_reset_anchors()


func _on_game_over(_score: int) -> void:
	_mouse_dragging = false


func _game_over() -> void:
	AudioManager.play_sfx(&"round_over")
	_finish_round(rules.score)


func _input(event: InputEvent) -> void:
	# Scene _input runs before UTFKctInputManager's, so check the mouse is not ignored here. A release always ends a drag.
	var ignored := event.is_pressed() and UTFKctInputManager.is_mouse_ignored()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not ignored:
		_mouse_dragging = event.pressed
		_anchors[&"right"] = event.position
	super(event)


## Eases combo heat toward its target and runs the fire. Heat falls away
## outside play; a pause holds it, and the flames with it.
func _update_fire(delta: float) -> void:
	if _paused:
		return
	var target := 0.0
	if _running and _phase == Phase.PLAY:
		target = ComboFire.heat_for(rules.combo, _elapsed - rules.last_cut_time)
	if target > 0.0 and not _fire_lit:
		AudioManager.play_sfx(&"on_fire")
	_fire_lit = target > 0.0
	var rate := HEAT_RISE if target > _heat else HEAT_FALL
	_heat = lerpf(_heat, target, 1.0 - exp(-rate * delta))
	if target == 0.0 and _heat < 0.003:
		_heat = 0.0
	var heads: Dictionary = _hands if _overlay == null else NO_HANDS
	_fire.tick(delta, _heat, heads, _flame_size(), size)


func _build_3d_stage() -> void:
	_shadow_view = TextureRect.new()
	_shadow_view.name = "ComposedShadows"
	_shadow_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shadow_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shadow_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_shadow_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shadow_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shadow_material := ShaderMaterial.new()
	shadow_material.shader = preload("res://minigames/energy_slice/shadow.gdshader")
	_shadow_view.material = shadow_material
	_shadow_view.hide()
	add_child(_shadow_view)
	_item_glow_layer = Control.new()
	_item_glow_layer.name = "ItemGlows"
	_item_glow_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_item_glow_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_item_glow_layer.draw.connect(_draw_item_glows)
	# Additive shows the same on every background; a plain blend fades on the light ones.
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_item_glow_layer.material = additive
	add_child(_item_glow_layer)
	# Orbs sit behind the 3D props, so they are a layer under the stage.
	_orb_layer = Control.new()
	_orb_layer.name = "Orbs"
	_orb_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_orb_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_orb_layer)
	_stage_view = StageViewport.add_viewport(self, "EnergyModels3D", SHADOW_SIZE)
	_stage_container = _stage_view.get_parent() as SubViewportContainer
	var world := Node3D.new()
	_stage_view.add_child(world)
	_actors = Node3D.new()
	_actors.name = "ThrownEnergy"
	world.add_child(_actors)
	_stage_camera = StageViewport.add_camera(world, 16.0)
	StageViewport.add_environment(world, Color("a7c9d0"), 0.75)
	StageViewport.add_light(world, Vector3(-28.0, -24.0, 0.0), 1.5)
	StageViewport.add_light(world, Vector3(20.0, 155.0, 0.0), 0.45, Color("64dacc"))
	_trail_layer = Node2D.new()
	_trail_layer.name = "HandTrails"
	add_child(_trail_layer)
	_fx = Control.new()
	_fx.name = "BladeAndLabels"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)


## The same seated pointers drive menus, visible hands and slicing. Reads each
## cursor itself rather than _pointers, so a test can call it between frames.
func _read_hands(_delta: float) -> void:
	var next: Dictionary = {}
	var single_body := UTFKctInputManager.get_player_state().body_id
	# Every pointing hand cuts. A hand resting at the side or in a no-touch area
	# never does, so items thrown up past a lap pass it untouched. The mouse
	# drives the right hand only, so its synthetic resting arm never cuts.
	for key: StringName in _game_hand_ids():
		if not UTFKctInputManager.is_hand_pointing(key):
			continue
		var slot_index := UTFKctInputManager.get_pointer_slot(key)
		var body_id := single_body
		if slot_index >= 0:
			body_id = UTFKctInputManager.get_roster().get_slot(slot_index).body_id
		var source: Array = [UTFKctInputManager.get_active_source(), body_id,
			UTFKctInputManager.get_pointer_hand(key)]
		if _hand_sources.get(key, []) != source:
			_anchors.erase(key)
			_last_pointers.erase(key)
			_hand_speeds.erase(key)
			if _hand_trails.has(key):
				_hand_trails[key].clear()
		_hand_sources[key] = source
		next[key] = _cursor_point(key)
	_hands = next
	for key in _anchors.keys():
		if not _hands.has(key):
			_anchors.erase(key)
	for key in _hand_sources.keys():
		if not _hands.has(key):
			_hand_sources.erase(key)
			_last_pointers.erase(key)
			_hand_speeds.erase(key)


func _reset_anchors() -> void:
	_anchors = _hands.duplicate()
	_anchor_age.clear()


func _screen_to_world(point: Vector2, depth: float = 0.0) -> Vector3:
	var width := maxf(1.0, size.x)
	return Vector3((point.x / width - 0.5) * 16.0,
		(0.5 - point.y / maxf(1.0, size.y)) * 16.0 * size.y / width, depth)


func _redraw_stage() -> void:
	queue_redraw()
	if _fx != null:
		_fx.queue_redraw()
	if _item_glow_layer != null:
		_item_glow_layer.queue_redraw()


## The bridge's composed shadow image, filtered to the seats playing now. The
## mouse has no camera, so it never shows one.
func _update_shadow() -> void:
	var frame: Dictionary = {}
	if _running and not _paused and _has_active_player() \
			and UTFKctInputManager.get_active_source() != UTFKctInputAdapter.SOURCE_MOUSE:
		frame = UTFKctInputManager.get_shadow_frame()
	_apply_shadow_frame(frame)


func _apply_shadow_frame(frame: Dictionary) -> void:
	var image := frame.get("image") as Image
	var labels := int(frame.get("visible_labels", 0))
	var fresh := image != null and image.get_size() == SHADOW_SIZE and labels != 0 \
			and Time.get_ticks_msec() - int(frame.get("timestamp_ms", -1)) <= SHADOW_MAX_AGE_MS
	_shadow_view.visible = fresh
	var material := _shadow_view.material as ShaderMaterial
	if not fresh:
		# Old frames must not ghost into the next shadow.
		_shadow_history = 0
		material.set_shader_parameter("history_weight", 0.0)
		return
	var key := "%s:%s" % [frame.get("session", 0), frame.get("sensor_timestamp_ms", -1)]
	if key != _shadow_key or _shadow_view.texture == null:
		var texture: ImageTexture
		if _shadow_textures.size() < 3:
			texture = ImageTexture.create_from_image(image)
		else:
			texture = _shadow_textures.pop_back()
			texture.update(image)
		_shadow_textures.push_front(texture)
		_shadow_history = mini(_shadow_history + 1, 3)
		_shadow_view.texture = texture
		material.set_shader_parameter("current_labels", texture)
		var previous := _shadow_textures[1] if _shadow_history > 1 else texture
		material.set_shader_parameter("previous_labels", previous)
		material.set_shader_parameter("older_labels", _shadow_textures[2] if _shadow_history > 2 else previous)
		material.set_shader_parameter("history_weight", SHADOW_HISTORY_WEIGHT if _shadow_history > 1 else 0.0)
		_shadow_key = key
	material.set_shader_parameter("visible_labels", labels)


func _board_bottom() -> float:
	return size.y - minf(106.0, size.y * 0.17)


func _target_radius() -> float:
	return clampf(size.x * Config.ITEM_RADIUS_SHARE, Config.ITEM_RADIUS_MIN, Config.ITEM_RADIUS_MAX)


func _spawn_interval() -> float:
	return lerpf(Config.SPAWN_INTERVAL_START, Config.SPAWN_INTERVAL_END, minf(_elapsed / Config.SPAWN_RAMP_SECONDS, 1.0))


func _prepare_next_target() -> void:
	# A kind with no safe lane waits for one. Rolling again would favour renewables, which then block every fossil lane.
	if _next_kind == &"":
		var fossil := _elapsed < 0.01 or _rng.randf() < Config.FOSSIL_CHANCE
		_next_kind = _pick(Rules.FOSSILS if fossil else Rules.RENEWABLES)
	_next_lane = -1
	_next_plan = {}
	var first_lane := _rng.randi_range(0, LANES - 1)
	if _difficulty == Throws.HARD and _plan_hard_throw():
		return
	for offset in range(LANES):
		var candidate := (first_lane + offset) % LANES
		if _lane_safe(candidate, _next_kind):
			_next_lane = candidate
			break


## Rolls Hard's throw type into _next_plan. An angled throw takes the edge
## lane on its side, or the other side's, and returns true once it has one;
## with neither lane safe it falls back to a straight throw.
func _plan_hard_throw() -> bool:
	var throw_type := Throws.pick_throw(_rng.randf())
	if throw_type == Throws.Throw.HIGH:
		_next_plan = {"throw": throw_type, "over": lerpf(Throws.HARD_HIGH_OVER_MIN,
			Throws.HARD_HIGH_OVER_MAX, _rng.randf())}
		return false
	if throw_type != Throws.Throw.ANGLED:
		return false
	var from_left := _rng.randf() < 0.5
	var edge_roll := _rng.randf()
	var cross := lerpf(Throws.HARD_CROSS_MIN, Throws.HARD_CROSS_MAX, _rng.randf())
	for _attempt in range(2):
		var lane := 0 if from_left else LANES - 1
		if _lane_safe(lane, _next_kind):
			_next_lane = lane
			_next_plan = {"throw": throw_type, "from_left": from_left,
				"x_share": Throws.edge_share(from_left, edge_roll), "cross": cross}
			return true
		from_left = not from_left
	return false


func _pick(kinds: Array) -> StringName:
	return kinds[_rng.randi_range(0, kinds.size() - 1)]


func _spawn_target() -> bool:
	if _targets.size() >= 8:
		return false
	# An angled throw changes lane as it crosses, so the lane picked at the last
	# spawn may no longer be safe.
	if _next_kind == &"" or _next_lane < 0 or not _lane_safe(_next_lane, _next_kind):
		_prepare_next_target()
	if _next_lane < 0:
		return false
	var kind := _next_kind
	var lane := _next_lane
	var pace := 1.0 + 0.35 * minf(_elapsed / 95.0, 1.0)
	_create_target(kind, lane, pace, 0.0, _next_plan)
	# Throw matching fossil-energy props together: one long sweep can score
	# several cuts, while protected renewable props stay in their own lane.
	if _elapsed > 11.0 and Rules.is_fossil(kind) and _rng.randf() < 0.42:
		var second_lane := lane + 1 if lane < LANES - 1 else lane - 1
		if _lane_safe(second_lane, kind):
			_create_target(_pick(Rules.FOSSILS), second_lane, pace, 0.10)
	if _elapsed > 38.0 and Rules.is_fossil(kind) and _rng.randf() < 0.16:
		var third_lane := lane - 1 if lane > 0 else lane + 2
		if _lane_safe(third_lane, kind) and _targets.size() < 8:
			_create_target(_pick(Rules.FOSSILS), third_lane, pace, 0.20)
	_next_kind = &""
	_prepare_next_target()
	return true


func _lane_safe(lane: int, kind: StringName) -> bool:
	if lane < 0 or lane >= LANES:
		return false
	for target in _targets:
		if Rules.is_fossil(target.kind) != Rules.is_fossil(kind) and abs(lane - int(target.lane)) < 2:
			return false
		# Easy gives each item its lane until it has gone, so nothing rises through something floating.
		if _difficulty == Throws.EASY and lane == int(target.lane):
			return false
	return _difficulty != Throws.EASY or not is_nan(_float_peak_at(_lane_x(lane)))


## A height where an Easy item at [param x] floats clear of every other floating item, or NAN.
func _float_peak_at(x: float) -> float:
	var others: Array = []
	for target in _targets:
		if target.has("peak_y") and Throws.easy_holds_peak(target, _gravity(float(target.pace))):
			others.append({"x": Vector2(target.position).x, "y": float(target.get("peak_y", 0.0)),
				"reach": float(target.radius) * ORB_REACH})
	return Throws.pick_float_peak(x, _target_radius() * ORB_REACH, others,
		size.y * Config.EASY_PEAK_TOP_SHARE, size.y * Config.EASY_PEAK_BOTTOM_SHARE, _last_peak,
		size.y * Config.EASY_PEAK_MIN_STEP_SHARE,
		Config.EASY_FLOAT_GAP * size.y / 1080.0 + Throws.easy_window_rise(_gravity(1.0)), _rng)


## [param plan] is a throw from _plan_hard_throw; empty means straight up the lane.
func _create_target(kind: StringName, lane: int, pace: float, stagger: float,
		plan: Dictionary = {}) -> void:
	var radius := _target_radius()
	var launch := launch_for(stagger, pace)
	var throw_type := int(plan.get("throw", Throws.Throw.STRAIGHT))
	var x := size.x * float(plan["x_share"]) if plan.has("x_share") else _lane_x(lane)
	var point := Vector2(x, float(launch["y"]))
	var visual := Visuals.create_target(kind, _model_style) as Node3D
	_actors.add_child(visual)
	visual.position = _screen_to_world(point)
	if _extra:
		Visuals.apply_extra(visual, true)
	var orb := _make_orb(kind, radius)
	orb.position = point - orb.size * 0.5
	var target := {
		"kind": kind,
		"lane": lane,
		"position": point,
		"velocity": Vector2(_rng.randf_range(-55.0, 55.0) * size.x / 1920.0, float(launch["vy"])),
		"pace": pace,
		"radius": radius,
		"visual": visual,
		"orb": orb,
		"spin": _rng.randf_range(-1.9, 1.9),
		"style": _model_style,
		"rotor": Visuals.rotor_of(visual),
	}
	target.merge(Throws.new_state(_difficulty, throw_type))
	var gravity := _gravity(pace)
	var velocity: Vector2 = target.velocity
	if _difficulty == Throws.EASY:
		var peak := _float_peak_at(x)
		if is_nan(peak):
			peak = size.y * lerpf(Config.EASY_PEAK_TOP_SHARE, Config.EASY_PEAK_BOTTOM_SHARE, _rng.randf())
		_last_peak = peak
		target["peak_y"] = peak
		velocity = Vector2(0.0, Throws.easy_vy_for_peak(point.y, peak, gravity))
	if throw_type == Throws.Throw.HIGH:
		velocity.y = Throws.high_vy(point.y, size.y, float(plan.get("over", Throws.HARD_HIGH_OVER_MIN)), gravity)
	elif throw_type == Throws.Throw.ANGLED:
		velocity.x = Throws.angled_vx(size.x, bool(plan.get("from_left", true)),
			float(plan.get("cross", Throws.HARD_CROSS_MIN)), velocity.y, gravity)
	target.velocity = velocity
	_targets.append(target)


func _lane_x(lane: int) -> float:
	return size.x * (0.17 + 0.165 * float(lane))


## The lane nearest [param x], for keeping a crossing throw's lane current.
func _lane_at(x: float) -> int:
	return clampi(roundi((x / maxf(1.0, size.x) - 0.17) / 0.165), 0, LANES - 1)


## Downward acceleration of a throw at [param pace], in pixels per second squared.
func _gravity(pace: float) -> float:
	return Throws.gravity(size.y, pace)


## Where a straight throw starts and how fast it leaves; see Throws.launch.
func launch_for(stagger: float, pace: float) -> Dictionary:
	return Throws.launch(size.y, _board_bottom(), _target_radius(), ORB_REACH, stagger, pace)


func _make_orb(kind: StringName, radius: float) -> ColorRect:
	var orb := ColorRect.new()
	orb.name = "Orb_%s" % String(kind)
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orb.size = Vector2.ONE * radius * ORB_REACH * 2.0
	var material := ShaderMaterial.new()
	material.shader = ORB_SHADER
	material.set_shader_parameter(&"glow_color",
		ORB_FOSSIL_GLOW if Rules.is_fossil(kind) else ORB_CLEAN_GLOW)
	material.set_shader_parameter(&"body", ORB_BODY)
	material.set_shader_parameter(&"pulse_amount", 0.0 if _look_reduced else 0.05)
	material.set_shader_parameter(&"phase", _rng.randf_range(0.0, TAU))
	orb.material = material
	_orb_layer.add_child(orb)
	return orb


func _free_target(target: Dictionary) -> void:
	var visual := target.get("visual") as Node3D
	if visual != null and is_instance_valid(visual):
		visual.queue_free()
	var orb := target.get("orb") as Control
	if orb != null and is_instance_valid(orb):
		orb.queue_free()


func _advance_targets(delta: float) -> void:
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		Throws.advance(target, delta, _gravity(float(target.pace)))
		var slowed := delta * float(target.get("time_scale", 1.0))
		var velocity: Vector2 = target.velocity
		var at: Vector2 = target.position
		var visual := target.get("visual") as Node3D
		if visual != null:
			visual.position = _screen_to_world(at)
			visual.rotation.y += float(target.get("spin", 0.0)) * slowed
			visual.rotation.z += float(target.get("spin", 0.0)) * slowed * 0.4
		var rotor := target.get("rotor") as Node3D
		if rotor != null:
			Visuals.turn_rotor(rotor, slowed, _look_reduced)
		var orb := target.get("orb") as Control
		if orb != null:
			orb.position = at - orb.size * 0.5
		if int(target.get("throw", Throws.Throw.STRAIGHT)) == Throws.Throw.ANGLED:
			target.lane = _lane_at(at.x)
		_targets[index] = target
		# Off either side counts like off the bottom, once the orb's glow is fully gone.
		var reach := float(target.radius) * ORB_REACH
		var off_side := at.x + reach < 0.0 or at.x - reach > size.x
		if off_side or (velocity.y > 0.0 and at.y > _board_bottom() + float(target.radius) * 2.0):
			if Rules.is_fossil(target.kind):
				rules.miss_fossil()
				_feedback.drop_counter()
				AudioManager.play_sfx(&"item_lost")
				_cheer("-1", Vector2(at.x, _board_bottom() - _feedback.font_px()), Stickers.Kind.BAD, NUMBER_SCALE, NUMBER_HOLD, LIFE_EMOTE)
			_free_target(target)
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return


## A fossil the player could cut now: its orb has cleared the bottom of the board.
func _fossil_in_view() -> bool:
	for target in _targets:
		if Rules.is_fossil(target.kind) and Vector2(target.position).y - float(target.radius) < _board_bottom():
			return true
	return false


func _handle_cut(delta: float = 0.0) -> void:
	if UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE and not _mouse_dragging:
		_reset_anchors()
		return
	for key in _hands:
		var end: Vector2 = _hands[key]
		if not _anchors.has(key):
			_anchors[key] = end
			_anchor_age[key] = 0.0
			continue
		var start: Vector2 = _anchors[key]
		if start.distance_to(end) < maxf(Config.SLICE_MIN_MOVE, size.x * Config.SLICE_MIN_MOVE_SHARE):
			_anchor_age[key] = float(_anchor_age.get(key, 0.0)) + delta
			if float(_anchor_age[key]) >= Config.SLICE_ANCHOR_SECONDS:
				_anchors[key] = end
				_anchor_age[key] = 0.0
			continue
		var elapsed := float(_anchor_age.get(key, 0.0)) + delta
		_anchors[key] = end
		_anchor_age[key] = 0.0
		if start.distance_to(end) > size.x * Config.SLICE_MAX_JUMP_SHARE:
			continue
		if elapsed > 0.0 and start.distance_to(end) / elapsed < size.x * Config.SLICE_MIN_SPEED_SHARE:
			continue
		_slice_between(start, end)
		if not _running:
			return


func _slice_between(start: Vector2, end: Vector2) -> void:
	var hit_fossil := false
	var gained_life := false
	var earned_points := 0
	var lives_lost := 0
	var last_cut := Vector2.ZERO
	var hit_radius_extra := Config.HIT_SLACK + _hand_reach()
	for index in range(_targets.size() - 1, -1, -1):
		var target: Dictionary = _targets[index]
		if Rules.segment_hits_circle(start, end, target.position, float(target.radius) + hit_radius_extra):
			var result: Dictionary = rules.cut(target.kind, _elapsed)
			last_cut = target.position
			if result.mistake:
				lives_lost += 1
				AudioManager.play_sfx(&"mistake")
			else:
				hit_fossil = true
				earned_points += int(result.points)
				gained_life = gained_life or bool(result.life_gained)
				AudioManager.play_sfx(&"slice_cut", true)
			_split_target(target)
			_emit_burst(target.position, AMBER if Rules.is_fossil(target.kind) else TEAL)
			if _fire != null and not result.mistake:
				_fire.flare(target.position, _heat, _flame_size())
				if _heat >= HEAT_BURST:
					_fire.burst(target.position, BURST_EMBERS)
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return
	if lives_lost > 0:
		_feedback.drop_counter()
		_cheer("-%d" % lives_lost, last_cut, Stickers.Kind.BAD, NUMBER_SCALE, NUMBER_HOLD, LIFE_EMOTE)
	elif hit_fossil:
		_cheer("+%d" % earned_points, last_cut, Stickers.Kind.GOOD, NUMBER_SCALE, NUMBER_HOLD)
		_show_combo()
		if gained_life:
			_banner(_t("life_gained") % 1, Stickers.Kind.BONUS, "hearts")
			AudioManager.play_sfx(&"life_gained")


## The running combo, in the gap between the score and the pause button, or under the score when that gap is too small.
func _show_combo() -> void:
	if rules.combo < Config.COMBO_COUNTER_FROM:
		return
	_feedback.reduced_motion = _reduced_motion()
	var gap := _hud_margin()
	var hud := _hud_row.get_rect()
	var pause := _pause_button.get_rect()
	var right := pause.position.x - gap
	var left := hud.end.x + gap
	var room := Rect2(left, pause.position.y, right - left, pause.size.y)
	var spare := Rect2(gap, hud.end.y + gap, right - gap, 0.0)
	_feedback.pop_counter(_t("combo") % rules.combo, room, spare, Stickers.Kind.BONUS,
		Config.COMBO_COUNTER_SCALE, Config.COMBO_COUNTER_HOLD)


func _split_target(target: Dictionary) -> void:
	_free_target(target)
	var style := int(target.get("style", _model_style))
	var fire: ShaderMaterial = null
	var burn := 0.0
	if _fire != null and Rules.is_fossil(target.kind) and _heat > 0.05:
		burn = _heat
		fire = Visuals.fire_material(true, burn, not _look_reduced, _fire.random_phase())
	for side in [-1, 1]:
		var fragment := Visuals.create_fragment(target.kind, side, style) as Node3D
		_actors.add_child(fragment)
		fragment.position = _screen_to_world(target.position)
		if _extra:
			Visuals.apply_extra(fragment, true)
		if fire != null:
			Visuals.ignite(fragment, fire)
		var part := {"visual": fragment, "position": Vector2(target.position),
			"velocity": Vector2(float(side) * _rng.randf_range(150.0, 230.0),
				_rng.randf_range(-210.0, -90.0)), "spin": float(side) * 4.5,
			"time": FRAGMENT_SECONDS}
		if fire != null:
			part["fire"] = fire
			part["burn"] = burn
		_fragments.append(part)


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
		var fire := part.get("fire") as ShaderMaterial
		if fire != null:
			var burn := float(part.burn) * clampf(float(part.time) / FRAGMENT_SECONDS, 0.0, 1.0)
			fire.set_shader_parameter(&"fire_amount", burn)
			if _fire != null:
				_fire.smoulder(part.position, burn, delta)
		_fragments[index] = part
		if float(part.time) <= 0.0:
			visual.queue_free()
			_fragments.remove_at(index)


func _emit_burst(point: Vector2, ink: Color) -> void:
	if UTFKctAccessibilityManager.is_reduced_motion():
		return
	var px := maxf(size.y, 1.0) / 1080.0
	var life := GlobalSettings.CUT_SPARK_SECONDS
	_bursts.append({"position": point, "velocity": Vector2.ZERO, "time": life, "life": life,
		"color": ink, "radius": _target_radius(), "ring": true})
	for particle in range(GlobalSettings.CUT_SPARKS):
		var angle := _rng.randf_range(0.0, TAU)
		var speed := _rng.randf_range(160.0, 520.0) * px
		_bursts.append({"position": point, "velocity": Vector2.RIGHT.rotated(angle) * speed,
			"time": life, "life": life, "color": ink, "ring": false,
			"radius": _rng.randf_range(GlobalSettings.CUT_SPARK_SIZE_MIN, GlobalSettings.CUT_SPARK_SIZE_MAX) * px})


func _advance_bursts(delta: float) -> void:
	for index in range(_bursts.size() - 1, -1, -1):
		var spark: Dictionary = _bursts[index]
		spark.time = float(spark.time) - delta
		spark.position = Vector2(spark.position) + Vector2(spark.velocity) * delta
		spark.velocity = Vector2(spark.velocity) * exp(-3.0 * delta)
		_bursts[index] = spark
		if float(spark.time) <= 0.0:
			_bursts.remove_at(index)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101827"))
	_draw_background()


## Drawn tile by tile rather than with texture repeat, because repeat on this node would be inherited by every HUD panel.
func _draw_background() -> void:
	var background: Dictionary = GameSettings.BACKGROUNDS[_background_style]
	var tile: Texture2D = background["texture"]
	var side := maxf(64.0, BACKGROUND_TILE_PX * maxf(size.y, 1.0) / 1080.0)
	var tint: Color = background["tint"]
	# Sample one texel in from each edge: linear filtering at a clamped edge
	# otherwise draws a faint line where two tiles meet.
	var source := Rect2(Vector2.ONE, tile.get_size() - Vector2.ONE * 2.0)
	var y := 0.0
	while y < size.y:
		var x := 0.0
		while x < size.x:
			draw_texture_rect_region(tile, Rect2(x, y, side, side), source, tint)
			x += side
		y += side
	# A veil of the tile's own average colour flattens the leaves without changing the background's tone.
	var veil := 1.0 - clampf(Config.BACKGROUND_PATTERN_STRENGTH, 0.0, 1.0)
	if veil > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(_ground_color(tile) * tint, veil))
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, Config.BACKGROUND_DIM + Config.BACKGROUND_FIRE_DIM * _heat))


static func _ground_color(tile: Texture2D) -> Color:
	if _ground_colors.has(tile):
		return _ground_colors[tile]
	var ground := Color("101827")
	var image := tile.get_image()
	if image != null and not image.is_empty():
		if image.is_compressed():
			image.decompress()
		while image.get_width() > 1 or image.get_height() > 1:
			image.shrink_x2()
		ground = image.get_pixel(0, 0)
	_ground_colors[tile] = ground
	return ground


## Reads trail, background, hand size and reduced motion. Called at start and whenever either source changes.
func _apply_look() -> void:
	var settings := SaveManager.get_settings()
	var background := settings.background_style
	_background_style = background if background >= 0 and background < GameSettings.BACKGROUNDS.size() else 0
	_trail_style = clampi(settings.trail_style, 0, GameSettings.TRAILS.size() - 1)
	_read_hand_size()
	_look_reduced = _reduced_motion()
	var style := clampi(settings.model_style, Visuals.STYLE_KENNEY, Visuals.STYLE_STYLIZED)
	if style != _model_style or not _prewarmed:
		_model_style = style
		_prewarmed = true
		# Builds the fit and outline caches now, not on the first throw of each kind.
		for kind: StringName in Rules.FOSSILS + Rules.RENEWABLES:
			Visuals.create_target(kind, style).free()
	if settings.extra_graphics != _extra:
		_set_extra(settings.extra_graphics)
	_set_fire(GlobalSettings.COMBO_FIRE_ALWAYS or _extra)
	if _fire != null:
		_fire.set_calm(_look_reduced)
	for trail in _hand_trails.values():
		trail.set_style(_trail_style, _look_reduced)
	for target in _targets:
		var orb := target.get("orb") as Control
		if orb != null:
			(orb.material as ShaderMaterial).set_shader_parameter(&"pulse_amount", 0.0 if _look_reduced else 0.05)
	queue_redraw()


## Switches every prop on screen between looks.
func _set_extra(on: bool) -> void:
	_extra = on
	for target in _targets:
		var visual := target.get("visual") as Node3D
		if visual != null:
			Visuals.apply_extra(visual, on)
	for part in _fragments:
		var visual := part.get("visual") as Node3D
		if visual != null:
			Visuals.apply_extra(visual, on)


## Builds or frees the combo fire.
func _set_fire(on: bool) -> void:
	if on == (_fire != null):
		return
	if on:
		_fire = ComboFire.new()
		add_child(_fire)
		move_child(_fire, _trail_layer.get_index() + 1)
		add_child(_fire.glow)
		# Under the orbs and props, so the glow never hides what the player must read.
		move_child(_fire.glow, _orb_layer.get_index())
		_fire.set_calm(_look_reduced)
		return
	_fire.dispose()
	_fire = null
	_heat = 0.0
	for part in _fragments:
		part.erase("fire")


func get_background_style() -> int:
	return _background_style


func _show_title() -> void:
	_show_overlay(_t("title"), _t("instructions") % Rules.RECOVERY_CUTS, _t("start"), _start_game, true)


func get_trail_style() -> int:
	return _trail_style


func _trail_width() -> float:
	return clampf(Config.TRAIL_WIDTH * size.y / 1080.0, Config.TRAIL_WIDTH_MIN, Config.TRAIL_WIDTH_MAX)


func _read_hand_size() -> void:
	_hand_size = clampi(SaveManager.get_settings().slice_hand_size, Config.HAND_SIZE_MIN, Config.HAND_SIZE_MAX)


## The hand sphere's diameter on screen: the hand cursor's size in every other game, scaled with the window as the trail width is.
func _hand_diameter() -> float:
	return GlobalSettings.hand_pixels_for(_hand_size) * _trail_width() / Config.TRAIL_WIDTH


## How much further than the smallest sphere this one cuts.
func _hand_reach() -> float:
	var smallest := GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MIN) * _trail_width() / Config.TRAIL_WIDTH
	return maxf(0.0, _hand_diameter() - smallest) * 0.5


## 0 for the smallest sphere, 1 for the biggest. The solid core grows with it, so every step shows.
func _hand_fill() -> float:
	return inverse_lerp(float(Config.HAND_SIZE_MIN), float(Config.HAND_SIZE_MAX), float(_hand_size))


## Flames grow with the hand sphere.
func _flame_size() -> float:
	return _trail_width() * _hand_diameter() / GlobalSettings.hand_pixels_for(Config.HAND_SIZE_MIN)


## One comet trail per tracked hand, hidden under an overlay, which has its own hand marker.
func _update_trails(delta: float) -> void:
	var show := not _hands.is_empty() and _overlay == null
	var width := _trail_width()
	var diameter := _hand_diameter()
	for key in _hand_trails.keys():
		if not show or not _hands.has(key):
			_hand_trails[key].clear()
	if not show:
		return
	for key in _hands:
		var trail = _hand_trails.get(key)
		if trail == null:
			trail = HandTrail.new()
			trail.name = "Trail_%s" % String(key)
			trail.set_style(_trail_style, _look_reduced)
			_trail_layer.add_child(trail)
			_hand_trails[key] = trail
		if not is_equal_approx(trail.width, width):
			trail.width = width
		if not is_equal_approx(trail.sphere_diameter, diameter):
			trail.sphere_diameter = diameter
		trail.sphere_fill = _hand_fill()
		trail.feed(_hands[key], delta)


## A soft light on the background behind each item, in its category colour.
func _draw_item_glows() -> void:
	if _item_glow == null:
		_item_glow = _make_item_glow()
	for target in _targets:
		var reach := float(target.radius) * Config.ITEM_GLOW_REACH
		var ink: Color = AMBER if Rules.is_fossil(target.kind) else TEAL
		ink.a = Config.ITEM_GLOW_STRENGTH
		_item_glow_layer.draw_texture_rect(_item_glow,
			Rect2(Vector2(target.position) - Vector2.ONE * reach, Vector2.ONE * reach * 2.0), false, ink)


static func _make_item_glow() -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	gradient.add_point(0.55, Color(1.0, 1.0, 1.0, 0.55))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = 128
	texture.height = 128
	return texture


func _draw_fx() -> void:
	for spark in _bursts:
		var left := clampf(float(spark.time) / maxf(float(spark.get("life", 0.42)), 0.01), 0.0, 1.0)
		var ink: Color = spark.color
		if bool(spark.get("ring", false)):
			# A flash ring that grows out of the cut and fades.
			ink.a = left * 0.9
			_fx.draw_arc(spark.position, float(spark.radius) * lerpf(2.4, 0.9, left), 0.0, TAU, 48, ink,
				lerpf(2.0, 10.0, left), true)
			continue
		ink.a = left
		var radius := float(spark.radius) * lerpf(0.4, 1.0, left)
		_fx.draw_circle(spark.position, radius * 1.8, Color(ink, left * 0.25))
		_fx.draw_circle(spark.position, radius, ink.lightened(0.35))
	if not _running and _overlay == null:
		_draw_centered(_t("ready"), size * 0.5, 32, Color.WHITE, -1.0, _fx)
