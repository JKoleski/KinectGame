## Sort it: move each piece of waste from the belt into the bin of the right
## colour. The title, pause, readiness and overlay holds come from the
## minigame shell.
##
## Two input paths run side by side. Hold works everywhere: the module's dwell
## runs on items and on the bin under a carried item. Grab needs hand states
## (Kinect v2 or the mouse button): close the hand on an item, open it over a bin.
## The rules live in sort_it_rules.gd and their numbers in sort_it_config.gd.
extends "res://minigames/common/minigame_base.gd"

const Rules = preload("res://minigames/sort_it/sort_it_rules.gd")
const Config = preload("res://minigames/sort_it/sort_it_config.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const TEXT_KEYS := {
	"title": "ui.sort_it.title",
	"tagline": "ui.sort_it.tagline",
	"instructions": "ui.sort_it.instructions",
	"instructions_hold": "ui.sort_it.instructions_hold",
	"gesture": "ui.sort_it.gesture",
	"game_over": "ui.sort_it.round_over",
	"game_over_hint": "ui.sort_it.game_over_hint",
	"score": "ui.sort_it.score",
	"sorted": "ui.sort_it.sorted",
	"streak": "ui.sort_it.streak",
	"correct": "ui.sort_it.correct",
	"try_again": "ui.sort_it.try_again",
	"guided": "ui.sort_it.guided",
	"stars": "ui.sort_it.stars",
	"first_try": "ui.sort_it.first_try",
	"penalty": "ui.sort_it.penalty",
	"belt_full": "ui.sort_it.belt_full",
	"over_queue": "ui.sort_it.over_queue",
	"over_missed": "ui.sort_it.over_missed",
	"over_wrong": "ui.sort_it.over_wrong",
	"why_queue": "ui.sort_it.why_queue",
	"why_missed": "ui.sort_it.why_missed",
	"why_wrong": "ui.sort_it.why_wrong",
	"mode_easy": "ui.sort_it.mode_easy",
	"mode_normal": "ui.sort_it.mode_normal",
	"mode_hard": "ui.sort_it.mode_hard",
}
## In difficulty order: the line the title card adds, and the round-over titles by end reason.
const MODE_TEXTS: Array[String] = ["mode_easy", "mode_normal", "mode_hard"]
const OVER_TITLES := {Rules.END_QUEUE: "over_queue", Rules.END_MISSED: "over_missed", Rules.END_WRONG: "over_wrong"}
const OVER_REASONS := {Rules.END_QUEUE: "why_queue", Rules.END_MISSED: "why_missed", Rules.END_WRONG: "why_wrong"}
const HOLD_PREFIX := "sort_it_target_"
const BIN_PICTURE_TILT := 12.0
const ITEM_TARGET := HOLD_PREFIX + "item_"
## Bin targets carry the pointer id, so two seats can drop into one bin at once.
const BIN_TARGET := HOLD_PREFIX + "bin_"
const BACKGROUND_TILE_PX := 620.0
## World units across the stage; the orthographic camera keeps this width.
const STAGE_WIDTH := 16.0
const BELT_Y_SHARE := 0.31
const BELT_ENTRY_SHARE := 0.92
const BELT_EXIT_SHARE := 0.08
const ITEM_HEIGHT_SHARE := 0.15
const ITEM_WIDTH_SHARE := 0.11
const ENTER_SECONDS := 0.6
const BOUNCE_SECONDS := 0.45
const SINK_SECONDS := 0.25
const GUIDE_SECONDS := 0.8
const FADE_SECONDS := 0.5
## How fast an item catches up when the line shifts under it, in item widths per second.
const FOLLOW_ITEMS_PER_SECOND := 6.0
## The last drop's feedback plays out before the round-over card covers it.
const END_DELAY := 1.0
const STREAK_SHOW_AT := 3
const BELT_STRIPE_PX := 64.0
const SWAY_DEGREES := 14.0
const SWAY_HZ := 0.3

var rules: Rules = Rules.new()
## uid -> {"node", "pos", "from", "t", "dur", "arc"}. t below 1 means gliding from `from` to its belt spot.
var _visuals: Dictionary = {}
## Items on their way out: {"node", "from", "to", "t", "dur"}.
var _leaving: Array[Dictionary] = []
var _bin_nodes: Array[Node3D] = []
var _bin_rects: Array[Rect2] = []
## {"bin": index, "left": seconds, "text": String}
var _hints: Array[Dictionary] = []
## pointer -> seconds its carried item has spent away from every bin.
var _carry_idle: Dictionary = {}
## pointer -> true while that pointer's item was taken with a closed hand.
var _grabbed: Dictionary = {}
## pointer -> {"uid", "left"}: a hand closed on an item, waiting out Config.GRAB_SECONDS.
var _grab_pending: Dictionary = {}
var _hand_states: Dictionary = {}
var _end_in := -1.0
var _clock := 0.0
var _background_style := 0
var _score_label: Label
var _sorted_label: Label
var _board: Control
var _fx: Control
var _stage_view: SubViewport
var _actors: Node3D


#region Shell hooks

func _minigame_id() -> StringName:
	return &"sort_it"


func _text_keys() -> Dictionary:
	return TEXT_KEYS


func _game_hold_prefix() -> String:
	return HOLD_PREFIX


## Solo play has no other hand marker, and the player must see where the hand is to pick an item.
func _shows_hand_cursors() -> bool:
	return true


func _build_game() -> void:
	_board = Control.new()
	_board.name = "BeltAndBins"
	_board.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.draw.connect(_draw_board)
	add_child(_board)
	_stage_view = StageViewport.add_viewport(self, "SortModels3D", Vector2i(1280, 720))
	var world := Node3D.new()
	_stage_view.add_child(world)
	_actors = Node3D.new()
	_actors.name = "Props"
	world.add_child(_actors)
	StageViewport.add_camera(world, STAGE_WIDTH)
	StageViewport.add_environment(world, Color("c9d6dc"), 0.8)
	StageViewport.add_light(world, Vector3(-30.0, -24.0, 0.0), 1.1)
	_fx = Control.new()
	_fx.name = "Feedback"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	_apply_look()
	SaveManager.settings_changed.connect(_apply_look.unbind(1))
	UTFKctInputManager.hand_state_changed.connect(_on_hand_state_changed)
	UTFKctInputManager.set_target_dwell_seconds(ITEM_TARGET, Config.PICK_HOLD_SECONDS)
	UTFKctInputManager.set_target_dwell_seconds(BIN_TARGET, Config.DROP_HOLD_SECONDS)
	UTFKctInputManager.hand_dwell_completed.connect(_on_target_dwell_completed)
	_build_bins()


func _exit_tree() -> void:
	UTFKctInputManager.set_target_dwell_seconds(ITEM_TARGET, 0.0)
	UTFKctInputManager.set_target_dwell_seconds(BIN_TARGET, 0.0)
	super()


func _build_hud_items(row: HBoxContainer) -> void:
	var score_panel := _hud_panel("ScorePanel")
	row.add_child(score_panel)
	_score_label = Label.new()
	_score_label.name = "Score"
	_score_label.theme_type_variation = &"ScoreLabel"
	_score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_panel.add_child(_score_label)
	var sorted_panel := _hud_panel("SortedPanel")
	row.add_child(sorted_panel)
	_sorted_label = Label.new()
	_sorted_label.name = "Sorted"
	_sorted_label.theme_type_variation = &"CaptionLabel"
	_sorted_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sorted_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sorted_panel.add_child(_sorted_label)


func _on_layout_changed() -> void:
	_bin_rects = Rules.bin_rects(rules.bins.size(), size, rules.bin_gap_share)
	if _score_label != null:
		if _is_small():
			_score_label.add_theme_font_size_override("font_size", 28)
		else:
			_score_label.remove_theme_font_size_override("font_size")
	_place_bins()
	_redraw()


func _on_hud_refresh() -> void:
	if _score_label == null:
		return
	_score_label.text = _t("score") % rules.score
	_sorted_label.text = _t("sorted") % (rules.sorted + rules.guided)


func _on_frame(delta: float) -> void:
	_clock += delta
	_update_visuals(delta)
	_redraw()


func _on_round_started() -> void:
	_release_holds_with_prefix(HOLD_PREFIX)
	for visual: Dictionary in _visuals.values():
		(visual.node as Node3D).queue_free()
	for leaving in _leaving:
		(leaving.node as Node3D).queue_free()
	_visuals.clear()
	_leaving.clear()
	_hints.clear()
	_carry_idle.clear()
	_grabbed.clear()
	_grab_pending.clear()
	_end_in = -1.0
	var settings := SaveManager.get_settings()
	var difficulty := clampi(settings.difficulty, Rules.EASY, Rules.HARD)
	rules = Rules.new(difficulty, _seat_count(), randi(), settings.sort_it_remove_hard_items)
	_build_bins()


func _on_round_process(delta: float) -> void:
	for event: Dictionary in rules.advance(delta, _items_being_held()):
		if event.type == &"spawn":
			_add_visual(int(event.uid), event.id)
		elif event.type == &"missed":
			_on_missed(int(event.uid), int(event.penalty))
	var hands := _game_hand_ids()
	_release_absent(hands)
	for i in range(_hints.size() - 1, -1, -1):
		_hints[i].left -= delta
		if _hints[i].left <= 0.0:
			_hints.remove_at(i)
	if rules.is_over():
		_let_go_all()
		if _end_in < 0.0:
			_end_in = END_DELAY
		_end_in -= delta
		if _end_in <= 0.0:
			if rules.end_reason == Rules.END_TIME:
				AudioManager.play_sfx(&"round_win")
			else:
				AudioManager.play_sfx(&"round_over")
			_finish_round(rules.score)
		_update_hud()
		return
	for hand: StringName in hands:
		# Present, not tracked: a hand frozen for one INFERRED frame keeps its item.
		if _pointers.has(hand) and UTFKctInputManager.is_hand_present(hand):
			_step_hand(hand, _pointers[hand], delta)
		else:
			_lose_pointer(hand)
	_update_hud()


## Items a hand is charging a pick-up hold or a grab on. They stop on the belt until it ends.
func _items_being_held() -> Array:
	var uids: Array = []
	for pending: Dictionary in _grab_pending.values():
		uids.append(int(pending.uid))
	for hand: StringName in _game_hand_ids():
		var claimed := String(UTFKctInputManager.get_hand_owner(hand))
		if claimed.begins_with(ITEM_TARGET):
			uids.append(int(claimed.trim_prefix(ITEM_TARGET)))
	return uids


func _on_round_paused(now_paused: bool) -> void:
	if now_paused:
		_let_go_all()


func _on_game_over(_score: int) -> void:
	_let_go_all()


func _show_title() -> void:
	var key := "instructions" if UTFKctInputManager.supports_hand_states() else "instructions_hold"
	var difficulty := clampi(SaveManager.get_settings().difficulty, Rules.EASY, Rules.HARD)
	var multiplier := String.num(float(Rules.tuning(difficulty).score_multiplier), 2)
	var body := "%s\n%s" % [_t(key), _t(MODE_TEXTS[difficulty]) % multiplier]
	_show_overlay(_t("title"), body, _t("start"), _start_game, true)


func _show_game_over() -> void:
	var total := rules.sorted + rules.guided
	var reason := ""
	if OVER_REASONS.has(rules.end_reason):
		reason = _t(OVER_REASONS[rules.end_reason])
		if reason.contains("%d"):
			reason = reason % total
	var stats := PackedStringArray([_t("sorted") % total, _t("first_try") % rules.first_try])
	_show_result(_t(OVER_TITLES.get(rules.end_reason, "game_over")), reason, rules.stars(), stats, _correction_art())


## The item that ended the round beside the bin it belongs in, or null when no single item did.
func _correction_art() -> Control:
	if rules.ending_item == &"":
		return null
	var tier := _result_tier()
	var large := tier == 0
	var side := 200.0 if large else (120.0 if tier == 1 else 84.0)
	var font_size := 34 if large else 22
	var row := HBoxContainer.new()
	row.name = "Correction"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 20 if large else 10)
	var item_id := rules.ending_item
	var item := StageViewport.posed_model(Rules.item_model_path(item_id), Rules.item_tilt(item_id), Rules.item_turn(item_id))
	var item_name := Label.new()
	item_name.text = _t(String(Rules.item_key(item_id)))
	item_name.theme_type_variation = &"BodyLabel"
	item_name.add_theme_font_size_override("font_size", font_size)
	row.add_child(_picture_over_label(item, side, item_name))
	var arrow := TextureRect.new()
	arrow.texture = load(UiIcons.path("gi_arrowRight.png"))
	arrow.custom_minimum_size = Vector2(side, side) * 0.42
	arrow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	arrow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.modulate = get_theme_color(&"text_soft", &"GameColors")
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)
	var bin := StageViewport.posed_model(Rules.bin_model_path(rules.ending_bin), BIN_PICTURE_TILT, 0.0)
	row.add_child(_picture_over_label(bin, side, _bin_chip(rules.ending_bin, font_size)))
	return row


func _picture_over_label(model: Node3D, side: float, label: Control) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 6)
	var picture := StageViewport.model_picture(model, side)
	picture.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(picture)
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(label)
	return stack


## The bin's name on its own colour, like the strip under each bin in play.
func _bin_chip(bin: StringName, font_size: int) -> PanelContainer:
	var ink: Color = Rules.BIN_COLOURS[bin]
	var box := StyleBoxFlat.new()
	box.bg_color = ink
	box.border_color = get_theme_color(&"text_dark", &"GameColors")
	box.set_border_width_all(3)
	box.set_corner_radius_all(14)
	box.content_margin_left = 18.0
	box.content_margin_right = 18.0
	box.content_margin_top = 2.0
	box.content_margin_bottom = 4.0
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", box)
	var word := Label.new()
	word.text = _bin_name(bin)
	word.theme_type_variation = &"BodyLabel"
	word.add_theme_font_size_override("font_size", font_size)
	word.add_theme_color_override("font_color",
		get_theme_color(&"text_dark", &"GameColors") if ink.get_luminance() > 0.5 else Color.WHITE)
	chip.add_child(word)
	return chip

#endregion


#region Input paths

## Points one hand's module hold at what is under it: a free item, or the bin
## under the item it carries. Also moves that item and runs the carry timeout.
func _step_hand(hand: StringName, point: Vector2, delta: float) -> void:
	var target: StringName = &""
	var held := rules.held_by(hand)
	if _grab_pending.has(hand):
		_step_grab(hand, point, delta)
	elif held != 0:
		if _visuals.has(held):
			_visuals[held].pos = point
			_visuals[held].t = 1.0
		var bin := Rules.bin_at(point, _bin_rects, _reach_up())
		_carry_idle[hand] = 0.0 if bin >= 0 else float(_carry_idle.get(hand, 0.0)) + delta
		if float(_carry_idle[hand]) >= Config.CARRY_TIMEOUT_SECONDS:
			_return_to_belt(held, hand)
		elif bin >= 0:
			target = bin_target(bin, hand)
	else:
		var uid := _item_under(point, Config.PICK_RADIUS_SHARE * size.y)
		if uid != 0:
			target = item_target(uid)
	_claim_game_target(hand, target)


## Counts down a grab. Opening the hand or moving it off the item calls it off.
func _step_grab(hand: StringName, point: Vector2, delta: float) -> void:
	var pending: Dictionary = _grab_pending[hand]
	var uid := int(pending.uid)
	var still_closed := int(_hand_states.get(hand, UTFKctInputManager.HAND_STATE_UNKNOWN)) == UTFKctInputManager.HAND_STATE_CLOSED
	var still_on := _visuals.has(uid) and rules.holder_of(uid) == &"" \
			and point.distance_to(_visuals[uid].pos) <= _grab_radius()
	if not still_closed or not still_on:
		_grab_pending.erase(hand)
		return
	pending.left = float(pending.left) - delta
	if float(pending.left) <= 0.0:
		_grab_pending.erase(hand)
		_finish_grab(uid, hand)


func _finish_grab(uid: int, hand: StringName) -> void:
	if _take(uid, hand):
		_grabbed[hand] = true


func _grab_radius() -> float:
	return Config.PICK_RADIUS_SHARE * Config.GRAB_RADIUS_SCALE * size.y


func _on_target_dwell_completed(hand: StringName, target_id: StringName) -> void:
	var id := String(target_id)
	if not id.begins_with(HOLD_PREFIX):
		return
	UTFKctInputManager.set_hand_owner(hand, &"")
	if not _is_round_live() or rules.is_over():
		return
	if id.begins_with(ITEM_TARGET):
		if _take(int(id.trim_prefix(ITEM_TARGET)), hand):
			_grabbed[hand] = false
	elif id.begins_with(BIN_TARGET):
		var held := rules.held_by(hand)
		if held != 0:
			_drop(held, int(id.trim_prefix(BIN_TARGET).get_slice("_", 0)), hand)


## The grab path. UNKNOWN comes first: a hand that vanishes or goes unreadable
## lets go of what it grabbed, even on a source without hand states.
func _on_hand_state_changed(pointer: StringName, state: int) -> void:
	var previous := int(_hand_states.get(pointer, UTFKctInputManager.HAND_STATE_UNKNOWN))
	_hand_states[pointer] = state
	if state == UTFKctInputManager.HAND_STATE_UNKNOWN:
		var carried := rules.held_by(pointer)
		if carried != 0 and bool(_grabbed.get(pointer, false)):
			_return_to_belt(carried, pointer)
		return
	if not UTFKctInputManager.supports_hand_states():
		return
	if not _is_round_live() or rules.is_over() or not pointer in _game_hand_ids() or not _pointers.has(pointer):
		return
	var point: Vector2 = _pointers[pointer]
	var held := rules.held_by(pointer)
	match Rules.hand_action(previous, state, held != 0):
		&"grab":
			var uid := _item_under(point, _grab_radius())
			if uid == 0:
				return
			if String(UTFKctInputManager.get_hand_owner(pointer)).begins_with(HOLD_PREFIX):
				UTFKctInputManager.set_hand_owner(pointer, &"")
			if Config.GRAB_SECONDS <= 0.0:
				_finish_grab(uid, pointer)
			else:
				_grab_pending[pointer] = {"uid": uid, "left": Config.GRAB_SECONDS}
		&"release":
			# An item picked up by holding stays put when an open hand flickers.
			if not bool(_grabbed.get(pointer, false)):
				return
			var bin := Rules.bin_at(point, _bin_rects, _reach_up())
			if bin >= 0:
				_drop(held, bin, pointer)
			else:
				_return_to_belt(held, pointer)


func _take(uid: int, pointer: StringName) -> bool:
	if uid == 0 or not rules.claim(uid, pointer):
		return false
	AudioManager.play_sfx(&"item_pick", true)
	_carry_idle[pointer] = 0.0
	return true


func _drop(uid: int, bin: int, pointer: StringName) -> void:
	var at: Vector2 = _visuals[uid].pos if _visuals.has(uid) else _bin_rects[bin].get_center()
	var outcome := rules.drop(uid, rules.bins[bin], pointer)
	if outcome.result == &"none":
		return
	_carry_idle.erase(pointer)
	_grabbed.erase(pointer)
	var right := rules.bins.find(outcome.correct_bin)
	match outcome.result:
		&"correct":
			AudioManager.play_sfx(&"good_drop")
			_send_away(uid, _bin_mouth(bin), SINK_SECONDS)
			_cheer(_t("correct") % int(outcome.points), _bin_mouth(bin))
			if int(outcome.streak) >= STREAK_SHOW_AT:
				_cheer(_t("streak") % int(outcome.streak), _bin_mouth(bin), Stickers.Kind.BONUS, 1.15)
			if not _reduced_motion():
				_pop(_bin_nodes[bin], Vector3(1.12, 0.86, 1.12))
		&"wrong":
			AudioManager.play_sfx(&"mistake")
			_glide_home(uid, at, true)
			_hint(right, _t("try_again") % _bin_name(rules.bins[right]))
			_float_penalty(int(outcome.penalty), _bin_mouth(bin))
		&"lost":
			AudioManager.play_sfx(&"mistake")
			_glide_home(uid, at, true)
			_hint(right, _t("guided") % _bin_name(rules.bins[right]))
			_float_penalty(int(outcome.penalty), _bin_mouth(bin))
		&"guided":
			AudioManager.play_sfx(&"mistake")
			_send_away(uid, _bin_mouth(right), GUIDE_SECONDS)
			_hint(right, _t("guided") % _bin_name(rules.bins[right]))
			_float_penalty(int(outcome.penalty), _bin_mouth(bin))
	_update_hud()


func _return_to_belt(uid: int, pointer: StringName) -> void:
	rules.release(uid, pointer)
	_carry_idle.erase(pointer)
	_grabbed.erase(pointer)
	if _visuals.has(uid):
		_glide_home(uid, _visuals[uid].pos, false)


## A hand that rests, leaves or stays frozen past the module's grace puts its
## item back, so a lowered arm cannot drop it into the bin row along the bottom.
func _lose_pointer(pointer: StringName) -> void:
	_grab_pending.erase(pointer)
	var held := rules.held_by(pointer)
	if held != 0:
		_return_to_belt(held, pointer)
	_claim_game_target(pointer, &"")


## A seat that left the round lets go of its item, so the belt slot and the
## item are free for everyone else.
func _release_absent(hands: Array[StringName]) -> void:
	for uid: int in rules.active.keys():
		var holder := rules.holder_of(uid)
		if holder != &"" and not holder in hands:
			rules.drop_pointer(holder)
			_carry_idle.erase(holder)
			_grabbed.erase(holder)
			_grab_pending.erase(holder)
			_hand_states.erase(holder)
			if _visuals.has(uid):
				_glide_home(uid, _visuals[uid].pos, false)


func _let_go_all() -> void:
	_grab_pending.clear()
	_release_holds_with_prefix(HOLD_PREFIX)
	for uid: int in rules.active.keys():
		var holder := rules.holder_of(uid)
		if holder != &"":
			_return_to_belt(uid, holder)


## The free item nearest [param point] within [param radius], or 0.
func _item_under(point: Vector2, radius: float) -> int:
	var uids: Array[int] = []
	var centres: Array[Vector2] = []
	for uid: int in _visuals:
		if rules.active.has(uid) and rules.holder_of(uid) == &"":
			uids.append(uid)
			centres.append(_visuals[uid].pos)
	var index := Rules.item_at(point, centres, radius)
	return uids[index] if index >= 0 else 0


func item_target(uid: int) -> StringName:
	return StringName(ITEM_TARGET + str(uid))


func bin_target(bin: int, pointer: StringName) -> StringName:
	return StringName("%s%d_%s" % [BIN_TARGET, bin, String(pointer)])

#endregion


#region Items and bins

func _add_visual(uid: int, id: StringName) -> void:
	var node := StageViewport.posed_model(Rules.item_model_path(id), Rules.item_tilt(id), Rules.item_turn(id))
	_actors.add_child(node)
	var start := Vector2(size.x + _item_px(), size.y * BELT_Y_SHARE)
	_visuals[uid] = {"node": node, "pos": start, "from": start, "t": 0.0, "dur": ENTER_SECONDS, "arc": false}
	_place_node(node, start, _item_px())


func _on_missed(uid: int, penalty: int) -> void:
	if not _visuals.has(uid):
		return
	var at: Vector2 = _visuals[uid].pos
	AudioManager.play_sfx(&"item_lost")
	_send_away(uid, at + Vector2(-_item_px() * 1.5, 0.0), FADE_SECONDS)
	_float_penalty(penalty, at + Vector2(_item_px(), _item_px()))


func _glide_home(uid: int, from: Vector2, arc: bool) -> void:
	var visual: Dictionary = _visuals[uid]
	visual.from = from
	visual.pos = from
	visual.t = 0.0
	visual.dur = BOUNCE_SECONDS
	visual.arc = arc and not _reduced_motion()


func _send_away(uid: int, to: Vector2, seconds: float) -> void:
	if not _visuals.has(uid):
		return
	var visual: Dictionary = _visuals[uid]
	_visuals.erase(uid)
	_leaving.append({"node": visual.node, "from": visual.pos, "to": to, "t": 0.0, "dur": seconds})


## Where an item sits on the belt now, from its slots behind the front of the line.
func _home(uid: int) -> Vector2:
	var slots := float(rules.active[uid].x) if rules.active.has(uid) else 0.0
	var share := lerpf(BELT_EXIT_SHARE, BELT_ENTRY_SHARE, slots / Config.BELT_SLOTS)
	return Vector2(size.x * share, size.y * BELT_Y_SHARE)


func _update_visuals(delta: float) -> void:
	var px := _item_px()
	var calm := _reduced_motion()
	for uid: int in _visuals:
		var visual: Dictionary = _visuals[uid]
		var holder := rules.holder_of(uid)
		if holder == &"" and rules.active.has(uid):
			var home := _home(uid)
			if float(visual.t) < 1.0:
				visual.t = minf(1.0, float(visual.t) + delta / float(visual.dur))
				var eased := ease(float(visual.t), -2.0)
				var lift := sin(PI * float(visual.t)) * px * 0.6 if visual.arc else 0.0
				visual.pos = Vector2(visual.from).lerp(home, eased) - Vector2(0.0, lift)
			else:
				visual.pos = Vector2(visual.pos).move_toward(home, px * FOLLOW_ITEMS_PER_SECOND * delta)
		var node := visual.node as Node3D
		_place_node(node, visual.pos, px * (1.12 if holder != &"" else 1.0))
		node.rotation.y = 0.0 if calm else deg_to_rad(SWAY_DEGREES) * sin(TAU * SWAY_HZ * _clock + float(uid))
	for i in range(_leaving.size() - 1, -1, -1):
		var leaving: Dictionary = _leaving[i]
		leaving.t = float(leaving.t) + delta / float(leaving.dur)
		var node := leaving.node as Node3D
		if float(leaving.t) >= 1.0:
			node.queue_free()
			_leaving.remove_at(i)
			continue
		var eased := ease(float(leaving.t), -2.0)
		_place_node(node, Vector2(leaving.from).lerp(leaving.to, eased), px * (1.0 - 0.7 * eased))


func _build_bins() -> void:
	for node in _bin_nodes:
		node.queue_free()
	_bin_nodes.clear()
	for bin in rules.bins:
		var node := StageViewport.load_model(Rules.bin_model_path(bin))
		node.name = "Bin_%s" % String(bin)
		_actors.add_child(node)
		_bin_nodes.append(node)
	_bin_rects = Rules.bin_rects(rules.bins.size(), size, rules.bin_gap_share)
	_place_bins()


func _place_bins() -> void:
	for i in mini(_bin_nodes.size(), _bin_rects.size()):
		var rect := _bin_rects[i]
		var side := minf(rect.size.x * 0.75, rect.size.y * 0.62)
		_place_node(_bin_nodes[i], Vector2(rect.get_center().x, rect.position.y + rect.size.y * 0.4), side)


func _bin_mouth(bin: int) -> Vector2:
	var rect := _bin_rects[bin]
	return Vector2(rect.get_center().x, rect.position.y + rect.size.y * 0.2)


func _bin_name(bin: StringName) -> String:
	return _t(String(Rules.bin_key(bin)))


func _hint(bin: int, text: String) -> void:
	var rect := _bin_rects[bin]
	var fresh := true
	for hint in _hints:
		if int(hint.bin) == bin:
			hint.left = Config.HINT_SECONDS
			fresh = false
	if fresh:
		_hints.append({"bin": bin, "left": Config.HINT_SECONDS})
	_cheer(text, Vector2(rect.get_center().x, rect.position.y - _reach_up() * 0.35), Stickers.Kind.INFO, 0.8, Config.HINT_SECONDS, "idea")


func _float_penalty(penalty: int, at: Vector2) -> void:
	if penalty > 0:
		_cheer(_t("penalty") % penalty, at, Stickers.Kind.BAD)


## A quick squash that springs back when a bin takes an item.
func _pop(node: Node3D, squash: Vector3) -> void:
	if node == null:
		return
	var rest: Vector3 = node.get_meta(&"rest_scale", node.scale)
	node.scale = rest * squash
	var tween := create_tween()
	tween.tween_property(node, "scale", rest, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

#endregion


#region Stage

## Puts [param node] at a screen point, [param pixels] across. The models are 1 unit at their largest side.
func _place_node(node: Node3D, point: Vector2, pixels: float) -> void:
	var width := maxf(1.0, size.x)
	node.position = Vector3((point.x / width - 0.5) * STAGE_WIDTH,
		(0.5 - point.y / maxf(1.0, size.y)) * STAGE_WIDTH * size.y / width, 0.0)
	node.scale = Vector3.ONE * pixels * STAGE_WIDTH / width
	node.set_meta(&"rest_scale", node.scale)


func _item_px() -> float:
	return minf(size.y * ITEM_HEIGHT_SHARE, size.x * ITEM_WIDTH_SHARE)


func _reach_up() -> float:
	return size.y * Rules.BIN_REACH_UP_SHARE

#endregion


#region Drawing

func _apply_look() -> void:
	var style := SaveManager.get_settings().background_style
	_background_style = style if style >= 0 and style < GameSettings.BACKGROUNDS.size() else 0
	queue_redraw()


func _redraw() -> void:
	if _board != null:
		_board.queue_redraw()
	if _fx != null:
		_fx.queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101827"))
	var background: Dictionary = GameSettings.BACKGROUNDS[_background_style]
	var tile: Texture2D = background["texture"]
	var side := maxf(64.0, BACKGROUND_TILE_PX * maxf(size.y, 1.0) / 1080.0)
	var source := Rect2(Vector2.ONE, tile.get_size() - Vector2.ONE * 2.0)
	var y := 0.0
	while y < size.y:
		var x := 0.0
		while x < size.x:
			draw_texture_rect_region(tile, Rect2(x, y, side, side), source, background["tint"])
			x += side
		y += side


func _draw_board() -> void:
	var px := _item_px()
	var belt := Rect2(0.0, size.y * BELT_Y_SHARE - px * 0.75, size.x, px * 1.5)
	_board.draw_rect(belt, Color(0.04, 0.06, 0.09, 0.6))
	_board.draw_rect(Rect2(belt.position.x, belt.end.y - 6.0, belt.size.x, 6.0), Color(1, 1, 1, 0.18))
	var speed := 0.0
	if _is_round_live() and not _reduced_motion():
		speed = size.x * (BELT_ENTRY_SHARE - BELT_EXIT_SHARE) * rules.belt_speed() / Config.BELT_SLOTS
	var x := fposmod(-rules.elapsed * speed, BELT_STRIPE_PX)
	while x < size.x:
		_board.draw_line(Vector2(x, belt.position.y + 8.0), Vector2(x, belt.end.y - 10.0), Color(1, 1, 1, 0.06), 3.0)
		x += BELT_STRIPE_PX
	var font_size := clampi(int(size.y / 30.0), 18, 40)
	for i in _bin_rects.size():
		var rect := _bin_rects[i]
		var ink: Color = Rules.BIN_COLOURS[rules.bins[i]]
		_board.draw_rect(rect, Color(ink, 0.22))
		var strip := Rect2(rect.position.x, rect.end.y - rect.size.y * 0.22, rect.size.x, rect.size.y * 0.22)
		_board.draw_rect(strip, ink)
		_draw_centered(_bin_name(rules.bins[i]), Vector2(strip.get_center().x, strip.get_center().y + font_size * 0.35),
			font_size, Color.WHITE, rect.size.x - 12.0, _board)


func _draw_fx() -> void:
	var px := _item_px()
	var calm := _reduced_motion()
	var label_size := clampi(int(size.y / 40.0), 16, 30)
	for uid: int in _visuals:
		var pos: Vector2 = _visuals[uid].pos
		var holder := rules.holder_of(uid)
		if holder == &"":
			var id: StringName = rules.active[uid].id if rules.active.has(uid) else &""
			# Every other label sits a row lower, so neighbours in a full queue stay readable.
			var row := label_size * 1.15 if uid % 2 == 0 else 0.0
			_draw_centered(_t(String(Rules.item_key(id))), pos + Vector2(0.0, px * 0.72 + row), label_size,
				Color.WHITE, px * 2.2, _fx)
		elif UTFKctInputManager.is_together_active():
			_fx.draw_arc(pos, px * 0.62, 0.0, TAU, 40, UTFKctInputManager.get_pointer_color(holder), 4.0, true)
	_draw_belt_warnings(px, label_size)
	for hint in _hints:
		var rect := _bin_rects[int(hint.bin)]
		var glow := 0.9 if calm else 0.55 + 0.35 * sin(TAU * Config.HINT_PULSE_HZ * float(hint.left))
		_fx.draw_rect(rect.grow(6.0), Color(ACCENT, glow), false, 8.0)
	for hand: StringName in _game_hand_ids():
		var claimed := String(UTFKctInputManager.get_hand_owner(hand))
		if not claimed.begins_with(HOLD_PREFIX):
			continue
		# The hand cursor's own ring shows the hold's progress.
		if claimed.begins_with(BIN_TARGET):
			var bin := int(claimed.trim_prefix(BIN_TARGET).get_slice("_", 0))
			if bin < _bin_rects.size():
				_fx.draw_rect(_bin_rects[bin].grow(3.0), Color(1, 1, 1, 0.55), false, 4.0)
		else:
			var uid := int(claimed.trim_prefix(ITEM_TARGET))
			if _visuals.has(uid):
				_fx.draw_arc(_visuals[uid].pos, px * 0.62, 0.0, TAU, 40, Color(1, 1, 1, 0.55), 4.0, true)


## A ring that empties around the item about to leave, and a bar that drains while the belt is too full.
func _draw_belt_warnings(px: float, label_size: int) -> void:
	var share := rules.front_wait_share()
	var front := rules.front_item()
	if share > 0.0 and _visuals.has(front):
		var centre: Vector2 = _visuals[front].pos
		_fx.draw_arc(centre, px * 0.66, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - share), 40, ACCENT, 6.0, true)
	var danger := rules.queue_danger()
	if danger <= 0.0:
		return
	var belt_top := size.y * BELT_Y_SHARE - px * 0.75
	var bar := Rect2(0.0, belt_top - 10.0, size.x * (1.0 - danger), 10.0)
	_fx.draw_rect(bar, ACCENT)
	_draw_notice(_t("belt_full"), Vector2(size.x * 0.5, belt_top - 18.0), Stickers.Kind.BAD, _fx)

#endregion
