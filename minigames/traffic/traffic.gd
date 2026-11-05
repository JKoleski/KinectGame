## Traffic conductor: keep an endless, growing city moving. The title, pause,
## readiness and overlay holds come from the shell.
##
## Hold a hand on a traffic light (any sensor, and the mouse) to give its road
## green. With the one big signal setting, hold it to give green to the other road.
## Closing the hand over a light skips the hold where the sensor reports hand
## shapes, and a mouse click does the same. Keys: Left/Right for the
## left/right road, Up/Down for the up/down road, Space to switch, all at the
## crossroad nearest the hand or mouse.
extends "res://minigames/common/minigame_base.gd"

const Rules = preload("res://minigames/traffic/traffic_rules.gd")
const Config = preload("res://minigames/traffic/traffic_config.gd")
const Stage = preload("res://minigames/traffic/traffic_stage.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const TEXT_KEYS := {
	"title": "ui.traffic.title",
	"tagline": "ui.traffic.tagline",
	"instructions": "ui.traffic.instructions",
	"instructions_pedestrians": "ui.traffic.instructions_pedestrians",
	"instructions_trains": "ui.traffic.instructions_trains",
	"gesture": "ui.traffic.gesture",
	"game_over": "ui.traffic.round_over",
	"game_over_hint": "ui.traffic.game_over_hint",
	"reason_jam": "ui.traffic.reason_jam",
	"reason_people": "ui.traffic.reason_people",
	"survived": "ui.traffic.survived",
	"vehicles": "ui.traffic.vehicles",
	"crossed": "ui.traffic.crossed",
	"hud_score": "ui.traffic.hud_score",
	"hud_multiplier": "ui.traffic.hud_multiplier",
	"hud_jam": "ui.traffic.hud_jam",
	"hud_people": "ui.traffic.hud_people",
	"jam_warning": "ui.traffic.jam_warning",
	"people_warning": "ui.traffic.people_warning",
	"train_warning": "ui.traffic.train_warning",
	"new_crossroad": "ui.traffic.new_crossroad",
	"points": "ui.traffic.points",
}
const SIGNAL_PREFIX := "traffic_signal_"
const POP_SECONDS := 1.1
const MESSAGE_SECONDS := 2.4
## Well under the 3 Hz flash limit.
const WARNING_PULSE_HZ := 1.2
const INK_SAFE := Color("8ff0b0")
const INK_CLOSE := Color("ffd447")
const INK_OVER := Color("ff6a4d")
## The hold target around a light, in metres on the map and clamped in pixels.
const SIGNAL_TARGET_METRES := 13.0
const SIGNAL_TARGET_MIN := 120.0
const SIGNAL_TARGET_MAX := 190.0
## The one big signal's target, in place of the three above.
const BIG_SIGNAL_METRES := 22.0
const BIG_SIGNAL_MIN := 170.0
const BIG_SIGNAL_MAX := 300.0
## Where each lamp of the big signal sits, around its hub: the road it shows and the way that traffic drives.
const BIG_SIGNAL_LAMPS: Array[Dictionary] = [
	{"road": Rules.ROAD_H, "at": Vector2(-1.0, 0.0), "travel": Vector2(1.0, 0.0)},
	{"road": Rules.ROAD_H, "at": Vector2(1.0, 0.0), "travel": Vector2(-1.0, 0.0)},
	{"road": Rules.ROAD_V, "at": Vector2(0.0, -1.0), "travel": Vector2(0.0, 1.0)},
	{"road": Rules.ROAD_V, "at": Vector2(0.0, 1.0), "travel": Vector2(0.0, -1.0)},
]
const PATIENCE_BAR_WIDTH := 28.0
const MAX_POPS := 24

var rules: Rules = Rules.new()
var _stage: Stage
var _stage_view: SubViewport
var _fx: Control
var _score_label: Label
var _multiplier_label: Label
var _jam_label: Label
var _people_panel: Control
var _people_label: Label
## Pointer id -> whether its hand was closed last frame.
var _closed: Dictionary = {}
## Pointer id -> the signal target it must leave before it can charge again.
var _signal_blocked: Dictionary = {}
var _pops: Array[Dictionary] = []
var _message := ""
var _message_time := 0.0
var _clock := 0.0
## Fixed for the round from the saved setting.
var _one_signal := false


func _minigame_id() -> StringName:
	return &"traffic"


func _text_keys() -> Dictionary:
	return TEXT_KEYS


func _shows_hand_cursors() -> bool:
	return true


func _build_game() -> void:
	_stage_view = StageViewport.add_viewport(self, "TrafficStage3D", Vector2i.ZERO, false)
	_stage = Stage.new()
	_stage.name = "Stage"
	_stage_view.add_child(_stage)
	_stage.reduced_motion = _reduced_motion()
	_read_signal_setting()
	_stage.start_round(rules)
	_fx = Control.new()
	_fx.name = "SignalsAndLabels"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	UTFKctInputManager.set_target_dwell_seconds(SIGNAL_PREFIX, Config.SIGNAL_HOLD_SECONDS)
	UTFKctInputManager.hand_dwell_completed.connect(_on_signal_dwell_completed)


func _exit_tree() -> void:
	UTFKctInputManager.set_target_dwell_seconds(SIGNAL_PREFIX, 0.0)
	super()


func _build_hud_items(row: HBoxContainer) -> void:
	_score_label = _hud_label(row, "ScorePanel", "Score")
	_multiplier_label = _hud_label(row, "MultiplierPanel", "Multiplier")
	_jam_label = _hud_label(row, "JamPanel", "Jam")
	_people_label = _hud_label(row, "PeoplePanel", "People")
	_people_panel = _people_label.get_parent() as Control


func _hud_label(row: HBoxContainer, panel_name: String, label_name: String) -> Label:
	var panel := _hud_panel(panel_name)
	row.add_child(panel)
	var label := Label.new()
	label.name = label_name
	label.theme_type_variation = &"ScoreLabel"
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return label


func _on_layout_changed() -> void:
	if _stage != null:
		_stage.frame(size, true)
	if _score_label == null:
		return
	# Four panels have to clear the pause corner in every language.
	for label: Label in [_score_label, _multiplier_label, _jam_label, _people_label]:
		label.add_theme_font_size_override("font_size", 20 if _is_small() else 32)
	if _fx != null:
		_fx.queue_redraw()


func _on_hud_refresh() -> void:
	if _score_label == null:
		return
	_score_label.text = _t("hud_score") % rules.score
	_multiplier_label.text = _t("hud_multiplier") % rules.multiplier()
	var jam := rules.worst_jam()
	_jam_label.text = _t("hud_jam") % [jam, rules.jam_limit]
	_jam_label.add_theme_color_override("font_color", _level_ink(jam, rules.jam_limit))
	_people_panel.visible = rules.has_pedestrians
	if rules.has_pedestrians:
		var furious := rules.worst_furious()
		_people_label.text = _t("hud_people") % [furious, rules.ped_limit]
		_people_label.add_theme_color_override("font_color", _level_ink(furious, rules.ped_limit))


func _read_signal_setting() -> void:
	_one_signal = SaveManager.get_settings().traffic_one_signal
	_stage.one_signal = _one_signal


func _level_ink(value: int, limit: int) -> Color:
	if value >= limit:
		return INK_OVER
	return INK_CLOSE if float(value) >= float(limit) * 0.6 else INK_SAFE


func _on_frame(delta: float) -> void:
	var live := _is_round_live()
	_update_signal_holds(live)
	_feed_closed_hands(live)
	if not _paused:
		_clock += delta
		_message_time = maxf(0.0, _message_time - delta)
		for i in range(_pops.size() - 1, -1, -1):
			_pops[i]["age"] = float(_pops[i]["age"]) + delta
			if float(_pops[i]["age"]) >= POP_SECONDS:
				_pops.remove_at(i)
	_fx.queue_redraw()


func _on_round_started() -> void:
	var level := clampi(SaveManager.get_settings().difficulty, Rules.EASY, Rules.HARD)
	rules = Rules.new(level, randi(), _seat_count())
	_stage.reduced_motion = _reduced_motion()
	_read_signal_setting()
	_stage.start_round(rules)
	_stage.frame(size, true)
	_closed.clear()
	_signal_blocked.clear()
	_pops.clear()
	_message = ""
	_message_time = 0.0
	_release_holds_with_prefix(SIGNAL_PREFIX)
	_refresh_lights()


func _on_round_process(delta: float) -> void:
	var over := false
	for event in rules.step(delta):
		if event["type"] == &"round_over":
			over = true
		else:
			_handle_event(event)
	_stage.sync(rules, delta)
	_update_hud()
	if over:
		_finish_round(rules.score)


func _on_round_paused(_now_paused: bool) -> void:
	_release_holds_with_prefix(SIGNAL_PREFIX)


func _on_game_over(_score: int) -> void:
	_release_holds_with_prefix(SIGNAL_PREFIX)


func _show_title() -> void:
	var text := _t("instructions")
	var level := clampi(SaveManager.get_settings().difficulty, Rules.EASY, Rules.HARD)
	if Rules.TUNING[level]["pedestrians"]:
		text += "\n" + _t("instructions_pedestrians")
	if Rules.TUNING[level]["trains"]:
		text += "\n" + _t("instructions_trains")
	_show_overlay(_t("title"), text, _t("start"), _start_game, true)


func _show_game_over() -> void:
	var seconds := floori(rules.elapsed)
	var lines: Array[String] = []
	if rules.lost_reason == Rules.REASON_JAM:
		lines.append(_t("reason_jam"))
	elif rules.lost_reason == Rules.REASON_PEOPLE:
		lines.append(_t("reason_people"))
	lines.append(_t("game_over_hint") % _last_score)
	lines.append(_t("survived") % [seconds / 60, seconds % 60])
	lines.append(_t("vehicles") % rules.vehicles_moved)
	if rules.has_pedestrians:
		lines.append(_t("crossed") % rules.people_crossed)
	_show_overlay(_t("game_over"), "\n".join(lines), _t("retry"), _start_game)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and _is_round_live():
		var key := (event as InputEventKey).keycode
		var c := _nearest_crossroad()
		if key == KEY_LEFT or key == KEY_RIGHT:
			_request(c, Rules.ROAD_H)
		elif key == KEY_UP or key == KEY_DOWN:
			_request(c, Rules.ROAD_V)
		elif key == KEY_SPACE and rules.is_built(c):
			_request(c, Rules.other_road(rules.target_road(c)))
	super(event)


#region Input

func _nearest_crossroad() -> int:
	var best := 0
	var best_distance := INF
	for point: Vector2 in _pointers.values():
		for c in range(rules.crossroad_count()):
			if not rules.is_built(c):
				continue
			var distance := point.distance_squared_to(_stage.screen_point(_stage.crossroad_centre(c)))
			if distance < best_distance:
				best_distance = distance
				best = c
	return best


func _request(c: int, road: int) -> bool:
	if not rules.request_road(c, road):
		return false
	AudioManager.play_sfx(&"confirm")
	return true


## Holds on the traffic lights. A light that just fired waits for the hand to leave it.
func _update_signal_holds(live: bool) -> void:
	for hand: StringName in _game_hand_ids():
		var target: StringName = &""
		if live and UTFKctInputManager.is_hand_present(hand):
			target = _signal_under(hand)
		var blocked: StringName = _signal_blocked.get(hand, &"")
		if blocked != &"":
			if target == blocked:
				target = &""
			else:
				_signal_blocked.erase(hand)
		_claim_game_target(hand, target)


func _on_signal_dwell_completed(hand: StringName, target_id: StringName) -> void:
	if not _is_signal_id(target_id):
		return
	UTFKctInputManager.set_hand_owner(hand, &"")
	_select_signal(hand, target_id)


## A hand closing over a light picks it without the hold. Reads the pointer ids,
## which carry the hand state in shared play too, and only where the source
## reports hand shapes; everything else works without it.
func _feed_closed_hands(live: bool) -> void:
	for pointer: StringName in UTFKctInputManager.get_pointer_ids():
		var closed := UTFKctInputManager.supports_hand_states_for(pointer) \
			and UTFKctInputManager.is_hand_closed(pointer)
		var was := bool(_closed.get(pointer, false))
		if closed:
			_closed[pointer] = true
		else:
			_closed.erase(pointer)
		if live and closed and not was:
			var target := _signal_under(pointer)
			if target != &"":
				if UTFKctInputManager.get_hand_owner(pointer) == target:
					UTFKctInputManager.set_hand_owner(pointer, &"")
				_select_signal(pointer, target)


func _select_signal(hand: StringName, target_id: StringName) -> void:
	_signal_blocked[hand] = target_id
	if not _is_round_live():
		return
	var parts := String(target_id).substr(SIGNAL_PREFIX.length()).split("_")
	if parts.size() == 2:
		var c := int(parts[0])
		var road := int(parts[1])
		_request(c, Rules.other_road(rules.target_road(c)) if road == Rules.ROAD_NONE else road)


func _signal_id(c: int, road: int) -> StringName:
	return StringName("%s%d_%d" % [SIGNAL_PREFIX, c, road])


func _is_signal_id(target_id: StringName) -> bool:
	return String(target_id).begins_with(SIGNAL_PREFIX)


## The light under [param hand], if its road is not already green or coming. The big
## signal's id stays the same whichever road is green, so one hold flips it once.
func _signal_under(hand: StringName) -> StringName:
	var point: Vector2 = _pointers.get(hand, _cursor_point(hand))
	for c in range(rules.crossroad_count()):
		if not rules.is_built(c):
			continue
		if _one_signal:
			if _signal_rect(c, Rules.ROAD_NONE).has_point(point):
				return _signal_id(c, Rules.ROAD_NONE)
			continue
		for road in [Rules.ROAD_H, Rules.ROAD_V]:
			if rules.target_road(c) != road and _signal_rect(c, road).has_point(point):
				return _signal_id(c, road)
	return &""


## The hold target of a light, or of the big signal when [param road] is ROAD_NONE.
func _signal_rect(c: int, road: int) -> Rect2:
	if road == Rules.ROAD_NONE:
		var middle := _stage.screen_point(_stage.crossroad_centre(c))
		var wide := clampf(_stage.pixels_per_metre() * BIG_SIGNAL_METRES, BIG_SIGNAL_MIN, BIG_SIGNAL_MAX)
		return Rect2(middle - Vector2(wide, wide) * 0.5, Vector2(wide, wide))
	var centre := _stage.screen_point(_stage.post_point(c, road))
	var side := clampf(_stage.pixels_per_metre() * SIGNAL_TARGET_METRES, SIGNAL_TARGET_MIN, SIGNAL_TARGET_MAX)
	return Rect2(centre - Vector2(side, side) * 0.5, Vector2(side, side))


func _game_hold_prefix() -> String:
	return SIGNAL_PREFIX

#endregion


#region Events and drawing

func _handle_event(event: Dictionary) -> void:
	match event["type"]:
		&"signal":
			_refresh_lights()
			if int(event["phase"]) == Rules.PHASE_AMBER:
				AudioManager.play_sfx(&"lights_off")
		&"scored":
			var kind: StringName = event["kind"]
			_pop(_t("points") % int(event["points"]), _stage.vehicle_position(int(event["id"])), kind != &"car")
		&"crossed":
			if _stage.has_person(int(event["id"])):
				_pop(_t("points") % int(event["points"]), _stage.person_position(int(event["id"])), false)
		&"multiplier":
			_flash(_t("hud_multiplier") % float(event["value"]))
			AudioManager.play_sfx(&"minigame_success")
		&"grow_started":
			_stage.apply_layout(rules, true)
			_stage.frame(size)
			_flash(_t("new_crossroad"))
		&"grow_done":
			for c: int in event["crossroads"]:
				_stage.finish_crossroad(c, true)
			_refresh_lights()
			AudioManager.play_sfx(&"minigame_success")
		&"train_warning":
			_flash(_t("train_warning"))
			AudioManager.play_sfx(&"lights_off")
		&"train":
			var r := int(event["rail"])
			_stage.start_train(r, float(event["seconds"]), int(event["number"]), rules.get_rails()[r].x)


func _pop(text: String, world: Vector3, big: bool) -> void:
	if _pops.size() < MAX_POPS:
		_pops.append({"text": text, "world": world, "age": 0.0, "big": big})


func _flash(text: String) -> void:
	_message = text
	_message_time = MESSAGE_SECONDS


func _refresh_lights() -> void:
	for c in range(rules.crossroad_count()):
		if rules.is_built(c):
			for road in [Rules.ROAD_H, Rules.ROAD_V]:
				_stage.set_light(c, road, rules.get_light(c, road))


func _draw_fx() -> void:
	if _stage == null:
		return
	if _running and _overlay == null:
		for c in range(rules.crossroad_count()):
			if rules.is_built(c):
				_draw_patience(c)
				if _one_signal:
					_draw_big_signal(c)
				else:
					for road in [Rules.ROAD_H, Rules.ROAD_V]:
						_draw_signal(c, road)
				_draw_jam(c)
			else:
				_draw_building(c)
		_draw_warnings()
	for pop in _pops:
		var share := float(pop["age"]) / POP_SECONDS
		var point := _stage.screen_point(pop["world"]) - Vector2(0.0, 0.0 if _reduced_motion() else 46.0 * share)
		var ink := Color(ACCENT if bool(pop["big"]) else Color.WHITE, 1.0 - share * share)
		_draw_centered(String(pop["text"]), point, 40 if bool(pop["big"]) else 30, ink, 200.0, _fx)
	if _message_time > 0.0:
		_draw_centered(_message, Vector2(size.x * 0.5, size.y * 0.24), 44, Color.WHITE, -1.0, _fx)


func _draw_signal(c: int, road: int) -> void:
	var rect := _signal_rect(c, road)
	var centre := rect.get_center()
	var radius := rect.size.x * 0.5
	var light := rules.get_light(c, road)
	var ink: Color = Stage.LAMP_COLOURS[light]
	var holder := UTFKctInputManager.get_target_hand(_signal_id(c, road))
	var held := not String(holder).is_empty()
	var alpha := 0.45 if rules.target_road(c) == road else 0.9
	_fx.draw_arc(centre, radius, 0.0, TAU, 48, Color(TEXT_OUTLINE, alpha * 0.7), 10.0, true)
	_fx.draw_arc(centre, radius, 0.0, TAU, 48, Color(ink, alpha), 12.0 if held else 6.0, true)
	if rules.get_pending(c) == road:
		_fx.draw_arc(centre, radius + 10.0, 0.0, TAU, 48, ACCENT, 5.0, true)
	_draw_lamps(centre - Vector2(radius * 0.2, 0.0), radius * 0.17, light)
	# Inside the ring, so it never covers the road beside the light.
	var axis := Vector2(radius * 0.2, 0.0) if road == Rules.ROAD_H else Vector2(0.0, radius * 0.34)
	var base := centre + Vector2(radius * 0.62, 0.0)
	_fx.draw_line(base - axis, base + axis, TEXT_OUTLINE, 9.0, true)
	_fx.draw_line(base - axis, base + axis, Color.WHITE, 5.0, true)
	for end: float in [-1.0, 1.0]:
		var tip := base + axis * end
		var way := axis.normalized() * end
		var side := way.orthogonal() * 10.0
		_fx.draw_colored_polygon(PackedVector2Array([tip + way * 6.0, tip - way * 10.0 + side,
			tip - way * 10.0 - side]), Color.WHITE)


## One target with four lamps in two pairs, each pair showing one road.
func _draw_big_signal(c: int) -> void:
	var rect := _signal_rect(c, Rules.ROAD_NONE)
	var centre := rect.get_center()
	var radius := rect.size.x * 0.5
	var holder := UTFKctInputManager.get_target_hand(_signal_id(c, Rules.ROAD_NONE))
	var held := not String(holder).is_empty()
	_fx.draw_arc(centre, radius, 0.0, TAU, 56, Color(TEXT_OUTLINE, 0.6), 10.0, true)
	_fx.draw_arc(centre, radius, 0.0, TAU, 56, ACCENT if held else Color(Color.WHITE, 0.85), 10.0 if held else 5.0, true)
	if rules.get_pending(c) != Rules.ROAD_NONE:
		_fx.draw_arc(centre, radius + 10.0, 0.0, TAU, 56, ACCENT, 5.0, true)
	var reach := radius * 0.62
	var lamp := radius * 0.25
	var body := Color(TEXT_OUTLINE, 0.92)
	_fx.draw_rect(Rect2(centre - Vector2(reach + lamp * 1.25, lamp * 1.25), Vector2((reach + lamp * 1.25) * 2.0, lamp * 2.5)), body)
	_fx.draw_rect(Rect2(centre - Vector2(lamp * 1.25, reach + lamp * 1.25), Vector2(lamp * 2.5, (reach + lamp * 1.25) * 2.0)), body)
	_fx.draw_circle(centre, lamp * 1.5, body)
	for entry: Dictionary in BIG_SIGNAL_LAMPS:
		var at: Vector2 = centre + (entry["at"] as Vector2) * reach
		_draw_road_lamp(at, lamp, rules.get_light(c, int(entry["road"])), entry["travel"])


## A lamp whose mark says what its colour says: an arrow for go, a dot for amber, a bar for stop.
func _draw_road_lamp(at: Vector2, lamp: float, light: int, travel: Vector2) -> void:
	_fx.draw_circle(at, lamp, Stage.LAMP_COLOURS[light])
	var mark := TEXT_OUTLINE
	if light == Rules.LIGHT_GREEN:
		var side := travel.orthogonal() * lamp * 0.55
		_fx.draw_colored_polygon(PackedVector2Array([at + travel * lamp * 0.65, at - travel * lamp * 0.45 + side,
			at - travel * lamp * 0.45 - side]), mark)
	elif light == Rules.LIGHT_AMBER:
		_fx.draw_circle(at, lamp * 0.32, mark)
	else:
		var across := travel.orthogonal() * lamp * 0.6
		_fx.draw_line(at - across, at + across, mark, maxf(4.0, lamp * 0.34), true)


## Red, amber and green in fixed positions, so the state never rests on colour alone.
func _draw_lamps(centre: Vector2, lamp: float, light: int) -> void:
	var box := Rect2(centre - Vector2(lamp * 1.5, lamp * 3.9), Vector2(lamp * 3.0, lamp * 7.8))
	_fx.draw_rect(box, Color(TEXT_OUTLINE, 0.95))
	var row := -2.5
	for state: int in [Rules.LIGHT_RED, Rules.LIGHT_AMBER, Rules.LIGHT_GREEN]:
		var ink: Color = Stage.LAMP_COLOURS[state]
		_fx.draw_circle(centre + Vector2(0.0, row * lamp), lamp, ink if state == light else ink.darkened(0.78))
		row += 2.5


## The number waiting at a crossroad, over its centre.
func _draw_jam(c: int) -> void:
	var jam := rules.get_jam(c)
	if jam <= 0:
		return
	var point := _stage.screen_point(_stage.crossroad_centre(c))
	var ink := _level_ink(jam, rules.jam_limit)
	var ring := 62.0
	var font_size := 46
	if _one_signal:
		ring = _signal_rect(c, Rules.ROAD_NONE).size.x * 0.5 + 18.0
		font_size = 34
	if jam >= rules.jam_limit:
		var glow := 0.75 if _reduced_motion() else 0.5 + 0.35 * sin(TAU * WARNING_PULSE_HZ * _clock)
		_fx.draw_arc(point, ring, 0.0, TAU, 56, Color(INK_OVER, glow), 7.0, true)
	_draw_centered(str(jam), point + Vector2(0.0, font_size * 0.36), font_size, ink, 120.0, _fx)


## A small bar over each waiting pedestrian, emptying as their patience does.
func _draw_patience(c: int) -> void:
	if not rules.has_pedestrians:
		return
	for p in rules.get_pedestrians(c):
		if int(p["state"]) != Rules.PED_WAIT:
			continue
		var point := _stage.screen_point(_stage.person_point(c, p)) - Vector2(PATIENCE_BAR_WIDTH * 0.5, 62.0)
		var share := float(p["patience"])
		_fx.draw_rect(Rect2(point, Vector2(PATIENCE_BAR_WIDTH, 7.0)), TEXT_OUTLINE)
		var ink := INK_OVER if share < 0.25 else (INK_CLOSE if share < 0.6 else INK_SAFE)
		_fx.draw_rect(Rect2(point, Vector2(maxf(3.0, PATIENCE_BAR_WIDTH * share), 7.0)), ink)


func _draw_building(c: int) -> void:
	var point := _stage.screen_point(_stage.crossroad_centre(c))
	var progress := rules.build_progress(c)
	_fx.draw_arc(point, 58.0, 0.0, TAU, 40, Color(TEXT_OUTLINE, 0.7), 12.0, true)
	_fx.draw_arc(point, 58.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, ACCENT, 8.0, true)


func _draw_warnings() -> void:
	var line := size.y * 0.16
	var jam_left := rules.jam_seconds_left()
	if jam_left >= 0.0:
		_draw_centered(_t("jam_warning") % ceili(jam_left), Vector2(size.x * 0.5, line), 46, INK_OVER, -1.0, _fx)
		line += 52.0
	var people_left := rules.people_seconds_left()
	if rules.has_pedestrians and people_left >= 0.0:
		_draw_centered(_t("people_warning") % ceili(people_left), Vector2(size.x * 0.5, line), 46, INK_OVER, -1.0, _fx)

#endregion
