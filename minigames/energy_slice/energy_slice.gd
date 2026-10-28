extends Control

const Rules = preload("res://minigames/energy_slice/energy_slice_rules.gd")
const Visuals = preload("res://minigames/energy_slice/energy_slice_visuals.gd")
const HandTrail = preload("res://minigames/energy_slice/hand_trail.gd")
const ORB_SHADER := preload("res://minigames/energy_slice/shaders/energy_orb.gdshader")
## Tiled playfield backgrounds, in the order of GameSettings.background_style.
const BACKGROUNDS: Array[Texture2D] = [
	preload("res://assets/ui/backgrounds/leaves_dark.webp"),
	preload("res://assets/ui/backgrounds/leaves_mid.webp"),
	preload("res://assets/ui/backgrounds/leaves_light.webp"),
]
## How the tile is drawn over the base colour, per background. The mid and
## light tiles are dimmed and a little desaturated so white text, the
## coloured orbs and the trails keep their contrast against them.
const BACKGROUND_TINTS: Array[Color] = [
	Color(1.0, 1.0, 1.0),
	Color(0.62, 0.66, 0.64),
	Color(0.80, 0.84, 0.80),
]
## One tile spans this many pixels at 1080 p, so the leaves stay the same
## size on screen whatever the window height.
const BACKGROUND_TILE_PX := 620.0
## The orb body is ORB_BODY of the orb quad's half-width; the rest is glow.
## Matches the `body` uniform in energy_orb.gdshader.
const ORB_BODY := 0.7
## How far the orb reaches beyond the hit radius, as a multiple of it.
const ORB_REACH := 1.0 / ORB_BODY
## Orb glow: orange around oil, gas and coal, blue around clean sources.
const ORB_FOSSIL_GLOW := Color("ff8a2a")
const ORB_CLEAN_GLOW := Color("3f9dff")
## Outline behind text drawn straight on the play area.
const TEXT_OUTLINE := Color(0.05, 0.08, 0.14, 0.85)
const FOSSILS: Array[StringName] = [&"oil", &"gas", &"coal"]
const RENEWABLES: Array[StringName] = [&"water", &"wind", &"solar"]
const TEXT_KEYS := {
	"title": "ui.energy_slice.title",
	"instructions": "ui.energy_slice.instructions",
	"start": "ui.energy_slice.start",
	"score": "ui.energy_slice.score",
	"lives": "ui.energy_slice.lives",
	"pause": "ui.energy_slice.pause",
	"paused": "ui.energy_slice.paused",
	"pause_hint": "ui.energy_slice.pause_hint",
	"continue": "ui.energy_slice.continue",
	"settings": "ui.energy_slice.settings",
	"together": "ui.energy_slice.together",
	"game_over": "ui.energy_slice.game_over",
	"game_over_hint": "ui.energy_slice.game_over_hint",
	"retry": "ui.energy_slice.retry",
	"missed": "ui.energy_slice.missed",
	"protect": "ui.energy_slice.protect",
	"life_gained": "ui.energy_slice.life_gained",
	"combo": "ui.energy_slice.combo",
	"ready": "ui.energy_slice.ready",
	"go": "ui.energy_slice.go",
	"hand_searching": "ui.energy_slice.hand_searching",
	"hand_found": "ui.energy_slice.hand_found",
	"mouse_ready": "ui.energy_slice.mouse_ready",
	"gesture": "ui.energy_slice.gesture",
	"starts_when_seen": "ui.energy_slice.starts_when_seen",
	"oil": "ui.energy_slice.oil",
	"gas": "ui.energy_slice.gas",
	"coal": "ui.energy_slice.coal",
	"water": "ui.energy_slice.water",
	"wind": "ui.energy_slice.wind",
	"solar": "ui.energy_slice.solar",
}
const TEAL := Color("57dfd2")
const AMBER := Color("f5ad57")
const ACCENT := Color("ffd447")

## Before play: check the player is visible, then count down. Play only
## starts once a hand (or the mouse) has been seen for READY_HOLD_SECONDS.
enum Phase { READY_CHECK, COUNTDOWN, PLAY }
const READY_HOLD_SECONDS := 1.0
const COUNTDOWN_SECONDS := 3.0
const GO_SECONDS := 0.6
## A button that appears under a resting hand, or has just fired, waits for
## the hand to leave it; any button also ignores the hand for this long after
## a screen opens.
const ARM_DELAY := 0.35
## A hand faster than this is slicing, not aiming, so the pause corner does
## not charge. Pixels per second at the game's logical resolution.
const PAUSE_MAX_SPEED := 420.0
const PAUSE_SIZE := 168.0
const ICONS := "res://assets/ui/theme/icons/"
const HAND_ART := preload("res://assets/ui/kenney/hand_open.svg")
const STAR := preload("res://assets/ui/kenney/star.svg")
const STAR_EMPTY := preload("res://assets/ui/kenney/star_outline.svg")
const PLAYER_CURSORS := preload("res://addons/utfpr_kinect/ui/cursor.tscn")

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
var _hands: Dictionary = {}
var _anchors: Dictionary = {}
## A pointer can follow a different hand or be rebound to a new sensor body.
var _hand_sources: Dictionary = {}
var _hand_trails: Dictionary = {}
var _trail_layer: Node2D
var _orb_layer: Control
var _trail_style := -1
var _background_style := 0
var _look_reduced := false
var _message := ""
var _message_extra := ""
var _message_time := 0.0
var _hud: Control
var _score_label: Label
var _life_label: Label
var _pause_button: Button
var _overlay: Control
var _overlay_orb: Control
## Seated players' labelled cursors, over menus and the shared playfield.
var _player_cursors: CanvasLayer
## Overlay and pause holds: either hand can charge a button, one hold at a
## time, so two hands on one button cannot fire it twice.
var _dwell_button: Button
var _dwell_hand: StringName = &""
var _dwell_time := 0.0
## Buttons that wait for every hand to leave them: whatever was under a hand
## when the overlay opened, and a button that just fired.
var _dwell_blocked: Array[Button] = []
var _dwell_capture := true
var _dwell_age := 0.0
## Hand id -> screen point of that hand's cursor, refreshed every frame.
var _pointers: Dictionary = {}
var _hand_speeds: Dictionary = {}
var _last_pointers: Dictionary = {}
var _phase: Phase = Phase.PLAY
var _seen_for := 0.0
var _go_time := 0.0
var _lives_row: HBoxContainer
var _prep: Control
var _ready_card: PanelContainer
var _ready_icon: TextureRect
var _ready_status: Label
var _ready_gesture: Label
var _ready_bar: ProgressBar
var _ready_hint: Label
var _countdown: VBoxContainer
var _countdown_caption: Label
var _countdown_number: Label
var _countdown_box: MarginContainer
var _ink_text := ""
var _ink_shift := 0.0
var _stage_container: SubViewportContainer
var _stage_view: SubViewport
var _stage_camera: Camera3D
var _actors: Node3D
var _fx: Control
var _silhouette_texture: ImageTexture
var _silhouette_layers: Dictionary = {}
var _silhouette_visible := false
var _shadow_view: TextureRect
var _shadow_key := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_rng.randomize()
	_build_3d_stage()
	_build_hud()
	_apply_look()
	UTFKctAccessibilityManager.profile_changed.connect(_apply_look.unbind(1))
	SaveManager.settings_changed.connect(_apply_look.unbind(1))
	_on_resized()
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	UTFKctInputManager.pointers_changed.connect(_on_pointers_changed)
	resized.connect(_on_resized)
	_show_title()
	_update_hud()


func _process(delta: float) -> void:
	_read_hands(delta)
	_update_trails(delta)
	_track_hand_speed(delta)
	_update_silhouette()
	_update_dwell(delta)
	if not _running or _paused:
		_hold_frame()
		return
	var tracked := _has_active_player()
	if _phase != Phase.PLAY:
		# Readiness waits for a TRACKED hand, not just a body in view.
		_advance_readiness(delta, _has_tracked_hand())
		_hold_frame()
		return
	# A lost sensor must not silently spend lives while the player cannot act.
	if not tracked:
		_hold_frame()
		return
	if _go_time > 0.0:
		_go_time = maxf(0.0, _go_time - delta)
		_update_prep()

	_elapsed += delta
	_spawn_in -= delta
	if _spawn_in <= 0.0:
		_spawn_in = _spawn_interval() if _spawn_target() else 0.25
	_advance_targets(delta)
	_handle_cut()
	_advance_fragments(delta)
	_advance_bursts(delta)
	_message_time = maxf(0.0, _message_time - delta)
	_update_hud()
	_redraw_stage()


## Nothing moves: the readiness check, the countdown, a pause, or a lost
## player. The cut anchors reset so the first frame back cannot slice.
func _hold_frame() -> void:
	_update_prep()
	_reset_anchors()
	_redraw_stage()


func _advance_readiness(delta: float, tracked: bool) -> void:
	match _phase:
		Phase.READY_CHECK:
			_seen_for = _seen_for + delta if tracked else 0.0
			if _seen_for >= READY_HOLD_SECONDS:
				_phase = Phase.COUNTDOWN
				_ready_in = COUNTDOWN_SECONDS
		Phase.COUNTDOWN:
			if not tracked:
				# Counting down to a player who is not there would start the
				# round without them. Go back to looking for them instead.
				_phase = Phase.READY_CHECK
				_seen_for = 0.0
				_ready_in = COUNTDOWN_SECONDS
			else:
				_ready_in = maxf(0.0, _ready_in - delta)
				if _ready_in <= 0.0:
					_phase = Phase.PLAY
					_go_time = GO_SECONDS


func _track_hand_speed(delta: float) -> void:
	for hand: StringName in _pointers:
		var point: Vector2 = _pointers[hand]
		if delta > 0.0 and _last_pointers.has(hand):
			var speed := point.distance_to(_last_pointers[hand]) / delta
			# Smoothed so one jittery frame neither opens nor closes the gate.
			_hand_speeds[hand] = lerpf(float(_hand_speeds.get(hand, 0.0)), speed,
				clampf(delta * 12.0, 0.0, 1.0))
		_last_pointers[hand] = point


func _input(event: InputEvent) -> void:
	# Scene _input runs before UTFKctInputManager's, so check here that the mouse is
	# not being ignored while Kinect hands have control. A release always ends
	# a drag, so no drag outlives a hand-off.
	var ignored := event.is_pressed() and UTFKctInputManager.is_mouse_ignored()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not ignored:
		_mouse_dragging = event.pressed
		_anchors[&"right"] = event.position
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _running:
			_toggle_pause()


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
	# Orbs sit behind the 3D props, so they are a layer under the stage.
	_orb_layer = Control.new()
	_orb_layer.name = "Orbs"
	_orb_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_orb_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_orb_layer)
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
	_trail_layer = Node2D.new()
	_trail_layer.name = "HandTrails"
	add_child(_trail_layer)
	_fx = Control.new()
	_fx.name = "BladeAndLabels"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)


func _read_hands(delta: float) -> void:
	var pointers: Dictionary = {}
	# The same seated pointers drive menus, visible hands and slicing.
	for hand: StringName in UTFKctInputManager.get_pointer_ids():
		var cursor := UTFKctInputManager.get_hand_cursor(hand)
		pointers[hand] = Vector2(cursor.x * size.x, (1.0 - cursor.y) * size.y)
	_pointers = pointers
	var next: Dictionary = {}
	# Every TRACKED hand cuts. The mouse drives the right hand only, so its
	# synthetic resting arm can never cut a target.
	for key: StringName in _game_hand_ids():
		if not UTFKctInputManager.is_hand_tracked(key):
			continue
		var slot_index := UTFKctInputManager.get_pointer_slot(key)
		var body_id := UTFKctInputManager.get_player_state().body_id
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
		var normalized := UTFKctInputManager.get_hand_cursor(key)
		next[key] = Vector2(normalized.x * size.x, (1.0 - normalized.y) * size.y)
	_hands = next
	for key in _anchors.keys():
		if not _hands.has(key):
			_anchors.erase(key)
	for key in _hand_sources.keys():
		if not _hands.has(key):
			_hand_sources.erase(key)
			_last_pointers.erase(key)
			_hand_speeds.erase(key)


func _game_hand_ids() -> Array[StringName]:
	return UTFKctInputManager.get_pointer_ids() if UTFKctInputManager.is_together_active() \
		else UTFKctInputManager.get_hand_ids()


func _has_tracked_hand() -> bool:
	for hand: StringName in _game_hand_ids():
		if UTFKctInputManager.is_hand_tracked(hand):
			return true
	return false


func _has_active_player() -> bool:
	if not UTFKctInputManager.is_together_active():
		return UTFKctInputManager.is_player_tracked()
	for slot: UTFKctPlayerSlot in UTFKctInputManager.get_roster().get_slots():
		if slot.is_active() and slot.state != null and slot.state.player_tracked:
			return true
	return false


func _reset_anchors() -> void:
	_anchors = _hands.duplicate()


func _screen_to_world(point: Vector2, depth: float = 0.0) -> Vector3:
	var width := maxf(1.0, size.x)
	return Vector3((point.x / width - 0.5) * 16.0,
		(0.5 - point.y / maxf(1.0, size.y)) * 16.0 * size.y / width, depth)


func _redraw_stage() -> void:
	queue_redraw()
	if _fx != null:
		_fx.queue_redraw()


func _update_silhouette() -> void:
	_silhouette_visible = false
	_shadow_view.hide()
	if not _running or _paused or not _has_active_player():
		return
	if UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE:
		return
	var composed := UTFKctInputManager.get_shadow_frame()
	if not composed.is_empty():
		_apply_shadow_frame(composed)
		return
	_apply_silhouettes(UTFKctInputManager.get_player_silhouettes())


func _apply_shadow_frame(frame: Dictionary) -> void:
	_shadow_view.hide()
	_silhouette_visible = false
	_silhouette_layers.clear()
	var image := frame.get("image") as Image
	var labels := int(frame.get("visible_labels", 0))
	if image == null or image.get_size() != Vector2i(1280, 720) or labels == 0 \
			or Time.get_ticks_msec() - int(frame.get("timestamp_ms", -1)) > 200:
		return
	var key := "%s:%s" % [frame.get("session", 0), frame.get("sensor_timestamp_ms", -1)]
	if key != _shadow_key or _shadow_view.texture == null:
		var texture := _shadow_view.texture as ImageTexture
		if texture == null:
			texture = ImageTexture.create_from_image(image)
			_shadow_view.texture = texture
		else:
			texture.update(image)
		_shadow_key = key
	(_shadow_view.material as ShaderMaterial).set_shader_parameter("visible_labels", labels)
	_shadow_view.show()


func _apply_silhouette(silhouette: Dictionary) -> void:
	_apply_silhouettes({int(silhouette.get("body_id", -1)): silhouette})


func _apply_silhouettes(silhouettes: Dictionary) -> void:
	if _shadow_view != null:
		_shadow_view.hide()
	_silhouette_visible = false
	var current: Dictionary = {}
	for silhouette: Dictionary in silhouettes.values():
		if not _valid_silhouette(silhouette):
			continue
		var body_id := int(silhouette["body_id"])
		var timestamp := int(silhouette["timestamp_ms"])
		var dimensions := Vector2(int(silhouette["width"]), int(silhouette["height"]))
		var layer: Dictionary = _silhouette_layers.get(body_id, {})
		var texture := layer.get("texture") as ImageTexture
		if texture == null or int(layer.get("timestamp", -1)) != timestamp \
				or texture.get_size() != dimensions:
			var image := _silhouette_image(silhouette)
			if texture == null or texture.get_size() != dimensions:
				texture = ImageTexture.create_from_image(image)
			else:
				texture.update(image)
		current[body_id] = {"texture": texture, "timestamp": timestamp}
	_silhouette_layers = current
	_silhouette_visible = not current.is_empty()
	_silhouette_texture = current.values()[0]["texture"] if _silhouette_visible else null


func _valid_silhouette(silhouette: Dictionary) -> bool:
	var width := int(silhouette.get("width", 0))
	var height := int(silhouette.get("height", 0))
	var bits: PackedByteArray = silhouette.get("bits", PackedByteArray())
	var timestamp := int(silhouette.get("timestamp_ms", -1))
	var body_id := int(silhouette.get("body_id", -1))
	if width <= 0 or height <= 0 or width > 512 or height > 424 \
			or bits.size() != (width * height + 7) / 8 or body_id < 0 or timestamp < 0:
		return false
	return Time.get_ticks_msec() - timestamp <= 300


func _silhouette_image(silhouette: Dictionary) -> Image:
	var width := int(silhouette["width"])
	var height := int(silhouette["height"])
	var bits: PackedByteArray = silhouette["bits"]
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	for y in range(height):
		for x in range(width):
			var index := y * width + x
			var byte_index := index >> 3
			var core: bool = (bits[byte_index] & (1 << (index & 7))) != 0
			var neighbors := 0
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var px := x + ox
					var py := y + oy
					if px < 0 or py < 0 or px >= width or py >= height:
						continue
					var nearby := py * width + px
					if (bits[nearby >> 3] & (1 << (nearby & 7))) != 0:
						neighbors += 1
			var alpha := 0.58 if core else (0.20 if neighbors >= 3 else 0.0)
			image.set_pixel(x, y, Color(0.36, 0.52, 0.62, alpha))
	return image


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
	var radius := _target_radius()
	var launch := launch_for(stagger, pace)
	var point := Vector2(size.x * (0.17 + 0.165 * float(lane)), float(launch["y"]))
	var visual := Visuals.create_target(kind) as Node3D
	_actors.add_child(visual)
	visual.position = _screen_to_world(point)
	var orb := _make_orb(kind, radius)
	orb.position = point - orb.size * 0.5
	_targets.append({
		"kind": kind,
		"lane": lane,
		"position": point,
		"velocity": Vector2(_rng.randf_range(-55.0, 55.0) * size.x / 1920.0, float(launch["vy"])),
		"pace": pace,
		"radius": radius,
		"visual": visual,
		"orb": orb,
		"spin": _rng.randf_range(-1.9, 1.9),
	})


## Where a throw starts and how fast it leaves. Items start fully below the
## screen, glow included, so the player never sees them waiting. The launch
## speed is raised to match, so each throw still peaks where it did when
## items started at the bottom of the board: the peak is
## start_y - vy^2 / (2 * gravity), so vy grows with the extra distance.
func launch_for(stagger: float, pace: float) -> Dictionary:
	var height := maxf(420.0, size.y)
	var radius := _target_radius()
	var gravity := height * 0.91 * pow(pace, 2.0)
	var old_y := _board_bottom() + radius + stagger * size.y
	var old_vy := (1.12 + stagger * 0.20) * height * pace
	var peak := old_y - old_vy * old_vy / (2.0 * gravity)
	var start_y := size.y + radius * ORB_REACH + 4.0 + stagger * size.y
	var speed := sqrt(2.0 * gravity * (start_y - peak))
	return {"y": start_y, "vy": -speed, "peak": peak}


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
		var velocity: Vector2 = target.velocity
		velocity.y += maxf(420.0, size.y) * 0.91 * pow(float(target.pace), 2.0) * delta
		target.velocity = velocity
		target.position = Vector2(target.position) + velocity * delta
		var visual := target.get("visual") as Node3D
		if visual != null:
			visual.position = _screen_to_world(target.position)
			visual.rotation.y += float(target.get("spin", 0.0)) * delta
			visual.rotation.z += float(target.get("spin", 0.0)) * delta * 0.4
		var orb := target.get("orb") as Control
		if orb != null:
			orb.position = Vector2(target.position) - orb.size * 0.5
		_targets[index] = target
		if velocity.y > 0.0 and Vector2(target.position).y > _board_bottom() + float(target.radius) * 2.0:
			if Rules.is_fossil(target.kind):
				rules.miss_fossil()
				_flash(_t("missed") % _item(target.kind))
				AudioManager.play_sfx(&"lights_off")
			_free_target(target)
			_targets.remove_at(index)
			if rules.lives <= 0:
				_game_over()
				return


func _handle_cut() -> void:
	if UTFKctInputManager.get_active_source() == &"mouse_keyboard" and not _mouse_dragging:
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
	_free_target(target)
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
	if UTFKctAccessibilityManager.is_reduced_motion():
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
	_elapsed = 0.0
	_spawn_in = 0.7
	_ready_in = COUNTDOWN_SECONDS
	_phase = Phase.READY_CHECK
	_seen_for = 0.0
	_go_time = 0.0
	_next_kind = &""
	_prepare_next_target()
	_running = true
	_paused = false
	_message = ""
	_message_extra = ""
	_reset_anchors()
	_close_overlay()
	_update_hud()
	GameManager.start_round()


func _game_over() -> void:
	_running = false
	GameManager.finish_round(rules.score)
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
		# Resuming goes through the same check and count as starting, so a
		# player who stepped away is not dropped straight into play.
		_phase = Phase.READY_CHECK
		_seen_for = 0.0
		_ready_in = COUNTDOWN_SECONDS
		_reset_anchors()
	_update_hud()
	_update_prep()


func _flash(text: String, extra: String = "") -> void:
	_message = text
	_message_extra = extra
	_message_time = 1.15


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101827"))
	_draw_background()
	if _silhouette_visible:
		for layer: Dictionary in _silhouette_layers.values():
			var texture: ImageTexture = layer["texture"]
			var image_size := Vector2(texture.get_size())
			var scale := minf(size.x / image_size.x, size.y / image_size.y)
			var display_size := image_size * scale
			var silhouette_rect := Rect2((size - display_size) * 0.5, display_size)
			draw_texture_rect(texture, silhouette_rect, false)


## The chosen leaf tile, repeated across the whole screen at a fixed on-screen
## size. Drawn tile by tile (a dozen draws at 1080 p) rather than with texture
## repeat, because repeat on this node would be inherited by every HUD panel.
func _draw_background() -> void:
	var tile: Texture2D = BACKGROUNDS[_background_style]
	var side := maxf(64.0, BACKGROUND_TILE_PX * maxf(size.y, 1.0) / 1080.0)
	var tint: Color = BACKGROUND_TINTS[_background_style]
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


## Reads the trail style and background from the game settings and reduced
## motion from the profile. Called at start and whenever either changes.
func _apply_look() -> void:
	var settings := SaveManager.get_settings()
	var background := settings.background_style
	_background_style = background if background >= 0 and background < BACKGROUNDS.size() else 0
	_trail_style = clampi(settings.trail_style, 0, HandTrail.STYLES.size() - 1)
	_look_reduced = UTFKctAccessibilityManager.get_profile().reduced_motion
	for trail in _hand_trails.values():
		trail.set_style(_trail_style, _look_reduced)
	for target in _targets:
		var orb := target.get("orb") as Control
		if orb != null:
			(orb.material as ShaderMaterial).set_shader_parameter(&"pulse_amount", 0.0 if _look_reduced else 0.05)
	queue_redraw()


func get_background_style() -> int:
	return _background_style


func get_trail_style() -> int:
	return _trail_style


## One comet trail per tracked hand, following the hand wherever it goes. The
## trails replace the old hand markers, so they show during the readiness
## check and the countdown too, but not under an overlay, which has its own
## hand marker.
func _update_trails(delta: float) -> void:
	var show := not _hands.is_empty() and _overlay == null
	var width := clampf(26.0 * size.y / 1080.0, 14.0, 34.0)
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
		trail.feed(_hands[key], delta)


func _draw_fx() -> void:
	var top := _board_top()
	var bottom := _board_bottom()
	if _running and not _paused and _phase == Phase.PLAY and _spawn_in <= 0.55 and _next_lane >= 0:
		var cue_x := size.x * (0.17 + 0.165 * float(_next_lane))
		var cue_ink := AMBER if Rules.is_fossil(_next_kind) else TEAL
		_fx.draw_arc(Vector2(cue_x, bottom - 18.0), 32.0, PI, TAU, 18, cue_ink, 4.0, true)
	for spark in _bursts:
		var ink: Color = spark.color
		ink.a = clampf(float(spark.time) / 0.42, 0.0, 1.0)
		_fx.draw_circle(spark.position, float(spark.radius), ink)
	if _message_time > 0.0:
		_draw_centered(_message, Vector2(size.x * 0.5, top + 50.0), 28, Color.WHITE, -1.0, _fx)
		if not _message_extra.is_empty():
			_draw_centered(_message_extra, Vector2(size.x * 0.5, top + 82.0), 24, Color("b5ffff"), -1.0, _fx)
	if not _running and _overlay == null:
		_draw_centered(_t("ready"), size * 0.5, 32, Color.WHITE, -1.0, _fx)


func _draw_centered(value: String, baseline: Vector2, font_size: int, ink: Color,
		max_width: float = -1.0, canvas: CanvasItem = null) -> void:
	var font := ThemeDB.fallback_font
	var width_limit := max_width if max_width > 0.0 else maxf(80.0, size.x - 32.0)
	while font_size > 15 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width_limit:
		font_size -= 1
	var text_width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var surface := canvas if canvas != null else self
	surface.draw_string_outline(font, baseline - Vector2(text_width * 0.5, 0.0), value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, maxi(4, font_size / 6), Color(TEXT_OUTLINE, ink.a * TEXT_OUTLINE.a))
	surface.draw_string(font, baseline - Vector2(text_width * 0.5, 0.0), value,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)


## The hand marker on overlays: the Kenney open hand with the hold drawn as a
## yellow arc around it, so the player sees the hold filling where they look.
class OverlayOrb extends Control:
	var progress := 0.0:
		set(value):
			if not is_equal_approx(value, progress):
				progress = value
				queue_redraw()

	func _draw() -> void:
		var centre := size * 0.5
		var radius := size.x * 0.5 - 6.0
		draw_circle(centre, radius, Color(0.05, 0.09, 0.15, 0.55))
		var art := Rect2(centre - size * 0.3, size * 0.6)
		draw_texture_rect(HAND_ART, art, false)
		draw_arc(centre, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 4.0, true)
		if progress > 0.0:
			draw_arc(centre, radius, -PI * 0.5, -PI * 0.5 + TAU * clampf(progress, 0.0, 1.0),
				48, ACCENT, 8.0, true)


func _build_hud() -> void:
	_hud = Control.new()
	_hud.name = "ArcadeHud"
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)

	var top_left := HBoxContainer.new()
	top_left.name = "TopLeft"
	top_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_left.add_theme_constant_override("separation", 16)
	_hud.add_child(top_left)
	var score_panel := _hud_panel("ScorePanel")
	top_left.add_child(score_panel)
	_score_label = Label.new()
	_score_label.name = "Score"
	_score_label.theme_type_variation = &"ScoreLabel"
	_score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_score_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_panel.add_child(_score_label)
	var lives_panel := _hud_panel("LivesPanel")
	top_left.add_child(lives_panel)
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

	# The pause target sits in the top-right corner, outside every lane, and
	# only charges while the hand is nearly still (see _update_dwell), so a
	# slice that sweeps across it does not pause the round.
	_pause_button = Button.new()
	_pause_button.name = "Pause"
	_pause_button.theme_type_variation = &"NavButton"
	_pause_button.icon = load(ICONS + "gi_pause.png")
	_pause_button.expand_icon = true
	_pause_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	_pause_button.add_theme_font_size_override("font_size", 28)
	_pause_button.focus_mode = Control.FOCUS_ALL
	_pause_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_button.pressed.connect(_toggle_pause)
	_hud.add_child(_pause_button)
	var dwell_bar := _dwell_bar()
	dwell_bar.visible = false
	_pause_button.add_child(dwell_bar)

	_build_prep()
	_on_resized()


func _hud_panel(panel_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.theme_type_variation = &"HudPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


## The readiness card and the countdown. A sibling of the HUD, drawn under any
## overlay, and hidden once play starts.
func _build_prep() -> void:
	_prep = CenterContainer.new()
	_prep.name = "Prep"
	_prep.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prep.visible = false
	add_child(_prep)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prep.add_child(stack)

	_ready_card = PanelContainer.new()
	_ready_card.name = "ReadyCard"
	_ready_card.theme_type_variation = &"Card"
	_ready_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_ready_card)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 22)
	_ready_card.add_child(column)
	var status := HBoxContainer.new()
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_theme_constant_override("separation", 18)
	column.add_child(status)
	_ready_icon = TextureRect.new()
	_ready_icon.custom_minimum_size = Vector2(56, 56)
	_ready_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ready_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ready_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(_ready_icon)
	_ready_status = Label.new()
	_ready_status.name = "Status"
	_ready_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_child(_ready_status)
	_ready_gesture = Label.new()
	_ready_gesture.name = "Gesture"
	_ready_gesture.theme_type_variation = &"BodyLabel"
	_ready_gesture.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ready_gesture.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_gesture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_ready_gesture)
	_ready_bar = ProgressBar.new()
	_ready_bar.name = "ReadyBar"
	_ready_bar.theme_type_variation = &"DwellBar"
	_ready_bar.show_percentage = false
	_ready_bar.max_value = 100.0
	_ready_bar.custom_minimum_size = Vector2(0, 14)
	_ready_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_ready_bar)
	_ready_hint = Label.new()
	_ready_hint.theme_type_variation = &"CaptionLabel"
	_ready_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ready_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ready_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_ready_hint)

	_countdown = VBoxContainer.new()
	_countdown.name = "Countdown"
	_countdown.alignment = BoxContainer.ALIGNMENT_CENTER
	_countdown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_countdown)
	_countdown_caption = Label.new()
	_countdown_caption.theme_type_variation = &"AccentLabel"
	_countdown_caption.add_theme_font_size_override("font_size", 52)
	_countdown_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outline_label(_countdown_caption, 10)
	_countdown.add_child(_countdown_caption)
	_countdown_number = Label.new()
	_countdown_number.name = "Number"
	_countdown_number.theme_type_variation = &"CountdownLabel"
	_countdown_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_outline_label(_countdown_number, 18)
	# Label ignores stylebox margins when it centres text, so the ink
	# correction in _centre_ink is a real layout margin on this wrapper.
	_countdown_box = MarginContainer.new()
	_countdown_box.name = "NumberBox"
	_countdown_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_countdown.add_child(_countdown_box)
	_countdown_box.add_child(_countdown_number)


## A dark outline so light text over the play area still reads on the light
## background tile.
func _outline_label(label: Label, outline: int) -> void:
	label.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
	label.add_theme_constant_override("outline_size", outline)


func _update_prep() -> void:
	if _prep == null:
		return
	var live := _running and not _paused
	var checking := live and _phase == Phase.READY_CHECK
	var counting := live and (_phase == Phase.COUNTDOWN or (_phase == Phase.PLAY and _go_time > 0.0))
	_prep.visible = checking or counting
	_ready_card.visible = checking
	_countdown.visible = counting
	if checking:
		var seen := _has_tracked_hand()
		var key := "hand_searching"
		if seen:
			key = "mouse_ready" if UTFKctInputManager.get_active_source() == &"mouse_keyboard" else "hand_found"
		_ready_status.text = _t(key)
		_ready_status.theme_type_variation = &"OkLabel" if seen else &"CaptionLabel"
		_ready_icon.texture = load(ICONS + ("gi_checkmark.png" if seen else "bgi_hourglass.png"))
		_ready_icon.modulate = Color("57dfd2") if seen else Color("b8c7d9")
		_ready_gesture.text = _t("gesture")
		_ready_hint.text = _t("starts_when_seen")
		_ready_bar.value = clampf(_seen_for / READY_HOLD_SECONDS, 0.0, 1.0) * 100.0
	if counting:
		var calm := UTFKctAccessibilityManager.is_reduced_motion()
		# Scale around the ink's centre, which sits _ink_shift left of the
		# label's own centre.
		_countdown_number.pivot_offset = _countdown_number.size * 0.5 - Vector2(_ink_shift, 0.0)
		if _phase == Phase.COUNTDOWN:
			_countdown_caption.visible = true
			_countdown_caption.text = _t("ready")
			_countdown_number.text = str(ceili(_ready_in))
			_countdown_number.modulate = Color.WHITE
			# Each number lands slightly large and settles within a quarter
			# second: enough to mark the beat, too short to distract.
			var into := 1.0 - fposmod(_ready_in, 1.0)
			var pop := 1.0 if calm else lerpf(1.3, 1.0, clampf(into / 0.25, 0.0, 1.0))
			_countdown_number.scale = Vector2.ONE * pop
		else:
			_countdown_caption.visible = false
			_countdown_number.text = _t("go")
			_countdown_number.scale = Vector2.ONE
			var fade := 1.0 if calm else clampf(_go_time / GO_SECONDS, 0.0, 1.0)
			_countdown_number.modulate = Color(ACCENT, fade)
		_centre_ink(_countdown_number)


## Kenney Future gives every glyph a wide right bearing, so a label centred on
## advance width draws its ink about 27 px left of centre at countdown size.
## Shift the text by the measured ink bounds instead, using an asymmetric
## margin on the label's wrapper, so the digit sits on the true centre line.
func _centre_ink(label: Label) -> void:
	if label.text == _ink_text:
		return
	_ink_text = label.text
	_ink_shift = ink_shift(label.get_theme_font(&"font"), label.get_theme_font_size(&"font_size"), label.text)
	_countdown_box.add_theme_constant_override(&"margin_left", roundi(maxf(0.0, _ink_shift * 2.0)))
	_countdown_box.add_theme_constant_override(&"margin_right", roundi(maxf(0.0, -_ink_shift * 2.0)))


## How far right the ink of [param text] must move so its visible bounds, not
## its advance width, are centred. Negative means left.
static func ink_shift(font: Font, font_size: int, text: String) -> float:
	if font == null or text.is_empty():
		return 0.0
	var ts := TextServerManager.get_primary_interface()
	var shaped := ts.create_shaped_text()
	ts.shaped_text_add_string(shaped, text, font.get_rids(), font_size)
	ts.shaped_text_shape(shaped)
	var pen := 0.0
	var left := INF
	var right := -INF
	for glyph in ts.shaped_text_get_glyphs(shaped):
		var key := Vector2i(int(glyph["font_size"]), 0)
		var offset: Vector2 = ts.font_get_glyph_offset(glyph["font_rid"], key, glyph["index"])
		var ink: Vector2 = ts.font_get_glyph_size(glyph["font_rid"], key, glyph["index"])
		if ink.x > 0.0:
			var start: float = pen + Vector2(glyph.get("offset", Vector2.ZERO)).x + offset.x
			left = minf(left, start)
			right = maxf(right, start + ink.x)
		pen += float(glyph["advance"])
	ts.free_rid(shaped)
	if left > right:
		return 0.0
	return pen * 0.5 - (left + right) * 0.5


func _update_hud() -> void:
	_score_label.text = _t("score") % rules.score
	_life_label.text = _t("lives") % [rules.lives, Rules.MAX_LIVES]
	for index in range(_lives_row.get_child_count()):
		var star := _lives_row.get_child(index) as TextureRect
		star.texture = STAR if index < rules.lives else STAR_EMPTY
		star.modulate = ACCENT if index < rules.lives else Color(1, 1, 1, 0.45)
	_pause_button.tooltip_text = _t("pause")
	_pause_button.text = "" if size.x < 900.0 else _t("pause")
	_pause_button.visible = _running


## The title screen, which is also the game's main menu: Start, Play together
## and Settings.
func _show_title() -> void:
	_show_overlay(_t("title"), _t("instructions"), _t("start"), _start_game, true)


func _show_overlay(title: String, explanation: String, primary_text: String, action: Callable,
		together: bool = false) -> void:
	_close_overlay()
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.06, 0.11, 0.84)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(centre)

	var wide := size.x >= 760.0 and size.y >= 540.0
	var large := size.x >= 1200.0 and size.y >= 800.0
	var compact := size.y < 600.0
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"Card"
	panel.custom_minimum_size = Vector2(minf(1240.0 if large else (1000.0 if wide else 700.0), size.x - 32.0), 0.0)
	centre.add_child(panel)
	if not large:
		# The card's 44 px padding is right at 1080p and wasteful on a small
		# window, so small layouts get a copy with tighter margins.
		var box := panel.get_theme_stylebox(&"panel").duplicate() as StyleBox
		var padding := 16.0 if compact else 26.0
		box.content_margin_left = padding
		box.content_margin_right = padding
		box.content_margin_top = padding
		box.content_margin_bottom = padding + 8.0
		panel.add_theme_stylebox_override("panel", box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 28 if large else (12 if compact else 18))
	panel.add_child(column)
	var heading := Label.new()
	heading.text = title
	heading.theme_type_variation = &"HeadingLabel"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not large:
		heading.add_theme_font_size_override("font_size", 28 if compact else 40)
	column.add_child(heading)
	var content: BoxContainer = HBoxContainer.new() if wide else VBoxContainer.new()
	content.add_theme_constant_override("separation", 40 if large else (16 if compact else 28))
	column.add_child(content)
	var body := Label.new()
	body.text = explanation
	body.theme_type_variation = &"BodyLabel"
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if wide else HORIZONTAL_ALIGNMENT_CENTER
	body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not large:
		body.add_theme_font_size_override("font_size", 19 if compact else 24)
	content.add_child(body)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 24 if large else (10 if compact else 16))
	if wide:
		actions.custom_minimum_size.x = 440.0 if large else 260.0
	content.add_child(actions)
	var main_button := _button(primary_text, &"PrimaryButton", "gi_right.png", large, compact)
	main_button.pressed.connect(action)
	actions.add_child(main_button)
	# Secondary buttons stack beside the primary on a wide card, and share a row
	# under it on a narrow one so the card still fits a small window.
	var secondary: BoxContainer = actions
	if together and not wide:
		secondary = HBoxContainer.new()
		secondary.add_theme_constant_override("separation", 10 if compact else 16)
		actions.add_child(secondary)
	if together:
		var together_button := _button(_t("together"), &"NavButton", "gi_target.png", large, compact)
		together_button.name = "TogetherButton"
		together_button.icon = HAND_ART
		together_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		together_button.pressed.connect(func() -> void: SceneManager.open_lobby())
		secondary.add_child(together_button)
	var settings_button := _button(_t("settings"), &"NavButton", "gi_gear.png", large, compact)
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.pressed.connect(func() -> void: SceneManager.open_settings())
	secondary.add_child(settings_button)
	if secondary != actions and compact:
		# Two long labels side by side ("Zusammen spielen", "Einstellungen")
		# only fit a very small window in a smaller size and without icons.
		for button: Button in [secondary.get_child(0), settings_button]:
			button.icon = null
			button.add_theme_font_size_override("font_size", 18)
	_sync_player_cursors()

	var orb := OverlayOrb.new()
	orb.name = "OverlayOrb"
	orb.size = Vector2(110.0, 110.0) if large else Vector2(72.0, 72.0)
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_orb = orb
	_overlay.add_child(_overlay_orb)


func _close_overlay() -> void:
	_dwell_button = null
	_dwell_hand = &""
	_dwell_time = 0.0
	_overlay_orb = null
	# Whatever sits under the hand when the screen changes waits for the hand
	# to leave it; nothing fires on a hand that was resting.
	_dwell_capture = true
	_dwell_age = 0.0
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	# Deferred, so an overlay that is only being replaced keeps its cursors.
	_sync_player_cursors.call_deferred()


## Every seated player keeps the same colour and badge from menu to play.
func _sync_player_cursors() -> void:
	var wanted := UTFKctInputManager.is_together_active()
	if wanted and _player_cursors == null:
		_player_cursors = PLAYER_CURSORS.instantiate()
		_player_cursors.name = "PlayerCursors"
		add_child(_player_cursors)
	elif not wanted and _player_cursors != null:
		_player_cursors.queue_free()
		_player_cursors = null


func _on_pointers_changed(_ids: Array[StringName]) -> void:
	_sync_player_cursors()


func _update_dwell(delta: float) -> void:
	# Only a TRACKED, raised hand charges (UTFKctInputManager.is_hand_pointing). A
	# frozen hand still counts as over its button for the blocking rule, so one
	# flickering frame cannot unblock a button that just fired.
	var pointing: Dictionary = {}
	var present: Dictionary = {}
	for hand: StringName in _dwell_hands():
		if not _pointers.has(hand):
			continue
		if UTFKctInputManager.is_hand_present(hand):
			present[hand] = _pointers[hand]
		if UTFKctInputManager.is_hand_pointing(hand):
			pointing[hand] = _pointers[hand]
	if _overlay_orb != null:
		_overlay_orb.visible = not present.is_empty()
		if not present.is_empty():
			var orb_at: Vector2 = present.get(_dwell_hand, present.values()[0])
			_overlay_orb.position = orb_at - _overlay_orb.size * 0.5
	if present.is_empty():
		_set_dwell_progress(_dwell_button, 0.0)
		_dwell_button = null
		_dwell_hand = &""
		_dwell_time = 0.0
		return
	_dwell_age += delta
	var buttons: Array[Button] = []
	if _overlay != null:
		_collect_buttons(_overlay, buttons)
	elif _pause_button.visible:
		buttons.append(_pause_button)

	var over: Array[Button] = []
	for hand: StringName in present:
		var button := _button_at(buttons, present[hand])
		if button != null and not button in over:
			over.append(button)
	if _dwell_capture:
		_dwell_capture = false
		_dwell_blocked = over.duplicate()
	for button in _dwell_blocked.duplicate():
		if not button in over:
			_dwell_blocked.erase(button)

	# Keep the hand that is already charging while it stays on its button,
	# including frames where it is only frozen (present but not TRACKED): one
	# INFERRED frame pauses the hold instead of restarting it or handing it to
	# the other hand. Otherwise the first free pointing hand on an armed button
	# starts a new hold.
	var hovered: Button = null
	var holder: StringName = &""
	if _dwell_button != null and present.has(_dwell_hand) \
			and _button_at(buttons, present[_dwell_hand]) == _dwell_button:
		hovered = _dwell_button
		holder = _dwell_hand
	else:
		for hand: StringName in pointing:
			var button := _button_at(buttons, pointing[hand])
			if button == null or button in _dwell_blocked or _dwell_age < ARM_DELAY:
				continue
			hovered = button
			holder = hand
			break

	if hovered != _dwell_button or holder != _dwell_hand:
		_set_dwell_progress(_dwell_button, 0.0)
		_dwell_button = hovered
		_dwell_hand = holder
		_dwell_time = 0.0
	elif hovered != null:
		if not pointing.has(holder):
			# Frozen holder: drain like UTFKctInputManager's dwell does, never reset.
			_dwell_time = maxf(0.0, _dwell_time - delta * UTFKctDwellDetector.DECAY_RATE_MULTIPLIER)
		elif hovered == _pause_button and float(_hand_speeds.get(holder, 0.0)) > PAUSE_MAX_SPEED:
			_dwell_time = 0.0
		else:
			_dwell_time += delta
		var duration := maxf(0.2, UTFKctAccessibilityManager.get_dwell_duration())
		_set_dwell_progress(hovered, minf(_dwell_time / duration, 1.0))
		if _dwell_time >= duration:
			_dwell_time = 0.0
			_set_dwell_progress(hovered, 0.0)
			# One activation per hold: the button waits for every hand to leave.
			_dwell_blocked.append(hovered)
			_dwell_button = null
			_dwell_hand = &""
			AudioManager.play_sfx(&"confirm")
			hovered.pressed.emit()


## The primary hand first, so a tie between two free hands is stable. While
## players are seated the pointers are theirs, in seat order.
## The pointers that can press a button now. Over a menu that is every
## pointer. During play the lead player controls pause for the group. Alone,
## left/right and the lead slot are both -1, so both hands still count.
func _dwell_hands() -> Array[StringName]:
	var order := _hand_order()
	if _overlay != null:
		return order
	var lead := UTFKctInputManager.get_lead_slot()
	var hands: Array[StringName] = []
	for hand: StringName in order:
		if UTFKctInputManager.get_pointer_slot(hand) == lead:
			hands.append(hand)
	return hands


func _hand_order() -> Array[StringName]:
	var pointers := UTFKctInputManager.get_pointer_ids()
	var order: Array[StringName] = []
	# The right hand first when it is a pointer, so a tie is stable.
	if &"right" in pointers:
		order.append(&"right")
	for hand: StringName in pointers:
		if not hand in order:
			order.append(hand)
	return order


func _button_at(buttons: Array[Button], point: Vector2) -> Button:
	for button in buttons:
		if is_instance_valid(button) and button.is_visible_in_tree() \
				and button.get_global_rect().has_point(point):
			return button
	return null


func _set_dwell_progress(button: Button, value: float) -> void:
	if _overlay_orb != null and (button == _dwell_button or button == null):
		(_overlay_orb as OverlayOrb).progress = value
	if button == null or not is_instance_valid(button):
		return
	var bar := button.get_node_or_null("DwellProgress") as ProgressBar
	if bar != null:
		bar.value = value * 100.0
		if button == _pause_button:
			bar.visible = value > 0.0


func _collect_buttons(parent: Node, buttons: Array[Button]) -> void:
	for child in parent.get_children():
		if child is Button:
			buttons.append(child)
		_collect_buttons(child, buttons)


func _dwell_bar() -> ProgressBar:
	var progress := ProgressBar.new()
	progress.name = "DwellProgress"
	progress.theme_type_variation = &"DwellBar"
	progress.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	progress.offset_left = 22.0
	progress.offset_right = -22.0
	progress.offset_top = -30.0
	progress.offset_bottom = -20.0
	progress.show_percentage = false
	progress.max_value = 100.0
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return progress


func _button(value: String, variation: StringName, icon_file: String, large: bool, compact: bool) -> Button:
	var button := Button.new()
	button.text = value
	button.theme_type_variation = variation
	button.icon = load(ICONS + icon_file)
	button.expand_icon = true
	button.focus_mode = Control.FOCUS_ALL
	button.custom_minimum_size = Vector2(0, 150 if large else (68 if compact else 88))
	if not large:
		button.add_theme_font_size_override("font_size", 22 if compact else 26)
		button.add_theme_constant_override("icon_max_width", 30 if compact else 40)
	button.add_child(_dwell_bar())
	return button


func _t(key: String) -> String:
	return LocalizationManager.text(TEXT_KEYS[key])


func _item(kind: StringName) -> String:
	return _t(String(kind))


func _on_locale_changed(_code: String) -> void:
	_update_hud()
	_update_prep()
	if not _running and rules.lives <= 0:
		_show_overlay(_t("game_over"), _t("game_over_hint") % rules.score, _t("retry"), _start_game)
	elif _paused:
		_show_overlay(_t("paused"), _t("pause_hint"), _t("continue"), _toggle_pause)
	elif not _running:
		_show_title()


func _on_resized() -> void:
	if _fx != null:
		_fx.queue_redraw()
	if _score_label == null or _life_label == null:
		return
	var small := size.x < 900.0
	var margin := 14.0 if small else 28.0
	if small:
		_score_label.add_theme_font_size_override("font_size", 28)
	else:
		_score_label.remove_theme_font_size_override("font_size")
	_life_label.visible = not small
	var star_side := 26.0 if small else 40.0
	for star in _lives_row.get_children():
		(star as Control).custom_minimum_size = Vector2(star_side, star_side)
	var top_left := _hud.get_node("TopLeft") as Control
	top_left.position = Vector2(margin, margin)
	top_left.reset_size()

	var side := Vector2(112.0, 104.0) if small else Vector2(210.0, PAUSE_SIZE)
	_pause_button.position = Vector2(maxf(0.0, size.x - side.x - margin), margin)
	_pause_button.size = side
	_pause_button.add_theme_constant_override("icon_max_width", 48 if small else 72)
	_update_hud()

	if _ready_gesture != null:
		_ready_gesture.custom_minimum_size.x = minf(980.0, size.x - 140.0)
		_ready_hint.custom_minimum_size.x = _ready_gesture.custom_minimum_size.x
	if _overlay != null:
		_on_locale_changed(LocalizationManager.get_locale())
	queue_redraw()
