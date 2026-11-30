## Plant the city: place a limited stock of trees and solar panels across a generated city, until
## every district reaches its goals. Roofs take panels and open ground takes trees, so a hand never
## has to choose a tool. The title, pause, readiness and overlay holds come from the minigame shell.
extends "res://minigames/common/minigame_base.gd"

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const Stage = preload("res://minigames/plant_city/plant_city_stage.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const TEXT_KEYS := {
	"title": "ui.plant_city.title",
	"tagline": "ui.plant_city.tagline",
	"instructions": "ui.plant_city.instructions",
	"gesture": "ui.plant_city.gesture",
	"game_over_hint": "ui.plant_city.result",
	"trees": "ui.plant_city.trees",
	"panels": "ui.plant_city.panels",
	"undo": "ui.plant_city.undo",
	"finish": "ui.plant_city.finish",
	"no_trees": "ui.plant_city.no_trees",
	"no_panels": "ui.plant_city.no_panels",
	"out_of_stock": "ui.plant_city.out_of_stock",
	"happiness": "ui.plant_city.happiness",
	"district_happy": "ui.plant_city.district_happy",
	"time": "ui.plant_city.time",
	"heat_wave": "ui.plant_city.heat_wave",
	"done": "ui.plant_city.done",
	"unbalanced": "ui.plant_city.unbalanced",
	"time_up": "ui.plant_city.time_up",
	"result": "ui.plant_city.result",
	"stars": "ui.plant_city.stars",
	"close_hint": "ui.plant_city.close_hint",
}
## Every hold this game claims, kept apart from the shell's button prefix.
const HOLD_PREFIX := "plant_city_play_"
const TILE_TARGET := HOLD_PREFIX + "tile_"
const UNDO_TARGET := &"plant_city_play_undo"
const FINISH_TARGET := &"plant_city_play_finish"
## At or above this heat a tile's people are angry, not just sweating.
const ANGRY_AT := 0.7
const EMOTE_DROPS := preload("res://assets/ui/emotes/drops.png")
const EMOTE_ANGER := preload("res://assets/ui/emotes/anger.png")
const EMOTE_HAPPY := preload("res://assets/ui/emotes/face_happy.png")
const EMOTE_IDEA := preload("res://assets/ui/emotes/idea.png")
## The meter's face, from unhappy to full: [happiness below this, emote].
const METER_FACES: Array = [[0.34, "face_angry"], [0.67, "face_sad"], [1.0, "face_happy"], [INF, "hearts"]]
const METER_LOW := Color("d9401f")
const METER_MID := Color("f7a600")
const METER_HIGH := Color("5fb43a")
const METER_EASE := 4.0
const METER_WIDTH := 360.0
const METER_WIDTH_TIGHT := 200.0
## How far a tile's emote bobs, in pixels at 1080 p, and how fast.
const EMOTE_BOB := 5.0
const EMOTE_BOB_HZ := 0.5
## The heat-wave outline pulses at 1 Hz, well under the 3 Hz flash limit.
const WAVE_PULSE_HZ := 1.0
const HUD_DENSITIES := 3
const LEAF_ICON := preload("res://assets/ui/theme/icons/leaf.svg")
const BOLT_ICON := preload("res://assets/ui/theme/icons/bolt.svg")

## A seed of -1 picks a fresh city each round; tests set one.
var round_seed := -1
var rules: Rules
var _stage: Stage
var _view: SubViewport
var _fx: Control
var _trees_label: Label
var _panels_label: Label
var _trees_caption: Label
var _panels_caption: Label
var _time_panel: PanelContainer
var _time_label: Label
var _happiness_bar: ProgressBar
var _happiness_face: TextureRect
var _happiness_caption: Label
var _happiness_number: Label
var _happiness_fill: StyleBoxFlat
var _happiness_shown := 0.0
var _undo_button: Button
var _finish_button: Button
## Action holds that fired and wait for every hand to leave the button, so one hold acts once.
var _spent_actions: Array[StringName] = []
## Pointer id -> tile index under it that can take an item now, or -1.
var _hover: Dictionary = {}
## Pointer id -> open tile under it whose item has run out.
var _hover_empty: Dictionary = {}
var _clock := 0.0
var _balance_shown := 0.0
var _hud_density := 0


func _minigame_id() -> StringName:
	return &"plant_city"


func _text_keys() -> Dictionary:
	return TEXT_KEYS


func _build_game() -> void:
	_view = StageViewport.add_viewport(self, "City3D")
	_stage = Stage.new()
	_stage.name = "City"
	_view.add_child(_stage)
	_fx = Control.new()
	_fx.name = "CityMarks"
	_fx.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	_new_city()
	UTFKctInputManager.hand_dwell_completed.connect(_on_game_dwell_completed)
	UTFKctInputManager.hand_state_changed.connect(_on_hand_state_changed)


func _build_hud_items(row: HBoxContainer) -> void:
	var stock_panel := _hud_panel("StockPanel")
	row.add_child(stock_panel)
	var stock := HBoxContainer.new()
	stock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stock.add_theme_constant_override("separation", 14)
	stock_panel.add_child(stock)
	var trees := _stock_entry(stock, LEAF_ICON)
	_trees_label = trees[0]
	_trees_caption = trees[1]
	var panels := _stock_entry(stock, BOLT_ICON)
	_panels_label = panels[0]
	_panels_caption = panels[1]
	_time_panel = _hud_panel("TimePanel")
	row.add_child(_time_panel)
	_time_label = Label.new()
	_time_label.name = "Time"
	_time_label.theme_type_variation = &"BodyLabel"
	_time_label.add_theme_font_size_override("font_size", 32)
	_time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time_panel.add_child(_time_label)
	row.add_child(_build_happiness_meter())
	_undo_button = _action_button("UndoButton", "gi_return.png", _undo)
	_finish_button = _action_button("FinishButton", "gi_checkmark.png", _finish_early)


## One stock count: an icon and a big number over its word. Returns [number label, word label].
func _stock_entry(parent: Container, icon: Texture2D) -> Array:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	parent.add_child(box)
	box.add_child(_small_icon(icon, 40.0))
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 0)
	box.add_child(column)
	var number := Label.new()
	number.theme_type_variation = &"ScoreLabel"
	number.add_theme_font_size_override("font_size", 40)
	number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(number)
	var word := Label.new()
	word.theme_type_variation = &"CaptionLabel"
	word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(word)
	return [number, word]


func _small_icon(texture: Texture2D, side: float) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2(side, side)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.modulate = get_theme_color(&"text_dark", &"GameColors")
	return icon


func _action_button(button_name: String, icon_file: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = button_name
	button.theme_type_variation = &"NavButton"
	button.icon = load(UiIcons.path(icon_file))
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_font_size_override("font_size", 20)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.visible = false
	button.pressed.connect(action)
	button.add_child(_dwell_bar())
	_hud.add_child(button)
	return button


## The whole city's mood: a face, a bar and the percentage.
func _build_happiness_meter() -> PanelContainer:
	var panel := _hud_panel("HappinessPanel")
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	_happiness_face = TextureRect.new()
	_happiness_face.name = "Face"
	_happiness_face.custom_minimum_size = Vector2(56.0, 60.0)
	_happiness_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_happiness_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_happiness_face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_happiness_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_happiness_face)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	box.add_child(column)
	_happiness_caption = Label.new()
	_happiness_caption.name = "Caption"
	_happiness_caption.theme_type_variation = &"CaptionLabel"
	_happiness_caption.add_theme_font_size_override("font_size", 24)
	_happiness_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_happiness_caption)
	_happiness_bar = ProgressBar.new()
	_happiness_bar.name = "Happiness"
	_happiness_bar.show_percentage = false
	_happiness_bar.max_value = 1.0
	_happiness_bar.step = 0.0
	_happiness_bar.custom_minimum_size = Vector2(METER_WIDTH, 28.0)
	_happiness_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = Color("f1dfba")
	track.border_color = get_theme_color(&"text_dark", &"GameColors")
	track.set_border_width_all(3)
	track.set_corner_radius_all(14)
	_happiness_fill = StyleBoxFlat.new()
	_happiness_fill.bg_color = METER_LOW
	_happiness_fill.border_color = get_theme_color(&"text_dark", &"GameColors")
	_happiness_fill.set_border_width_all(3)
	_happiness_fill.set_corner_radius_all(14)
	_happiness_bar.add_theme_stylebox_override("background", track)
	_happiness_bar.add_theme_stylebox_override("fill", _happiness_fill)
	column.add_child(_happiness_bar)
	_happiness_number = Label.new()
	_happiness_number.name = "Percent"
	_happiness_number.theme_type_variation = &"ScoreLabel"
	_happiness_number.add_theme_font_size_override("font_size", 40)
	_happiness_number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_happiness_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_happiness_number)
	return panel


func _show_happiness() -> void:
	if _happiness_bar == null:
		return
	var real := rules.happiness() if rules != null else 0.0
	_happiness_bar.value = _happiness_shown
	_happiness_number.text = "%d%%" % roundi(real * 100.0)
	_happiness_caption.text = _t("happiness")
	var low := _happiness_shown < 0.5
	_happiness_fill.bg_color = METER_LOW.lerp(METER_MID, _happiness_shown * 2.0) if low \
		else METER_MID.lerp(METER_HIGH, (_happiness_shown - 0.5) * 2.0)
	for face: Array in METER_FACES:
		if real < float(face[0]):
			_happiness_face.texture = Stickers.emote_picture(String(face[1]))
			break


func _on_layout_changed() -> void:
	_stage.frame(size, _top_band(), _side_band())
	if _trees_label != null:
		_fit_hud(true)
		_place_action_buttons()


## Picks how tight the HUD row sets, for the window and the language. Measured, because the width
## depends on the language.
func _fit_hud(from_full: bool) -> void:
	if from_full:
		_hud_density = 0
	var room := size.x - (112.0 if _is_small() else 210.0) - _hud_margin() * 3.0
	while true:
		_apply_hud_density()
		_write_density_text()
		if _hud_density == HUD_DENSITIES - 1 or _hud_row.get_combined_minimum_size().x <= room:
			break
		_hud_density += 1
	_hud_row.reset_size()


## 0 has every word. 1 drops the captions. 2 also shrinks the numbers and the meter.
func _apply_hud_density() -> void:
	var tight := _hud_density == 2
	_hud_row.add_theme_constant_override("separation", 16 - _hud_density * 5)
	for label: Label in [_trees_label, _panels_label]:
		label.add_theme_font_size_override("font_size", 26 if tight else 40)
	_trees_caption.visible = _hud_density == 0
	_panels_caption.visible = _hud_density == 0
	_time_label.add_theme_font_size_override("font_size", 20 if tight else 32)
	_happiness_caption.visible = _hud_density == 0
	_happiness_number.add_theme_font_size_override("font_size", 26 if tight else 40)
	_happiness_bar.custom_minimum_size.x = METER_WIDTH_TIGHT if tight else METER_WIDTH
	_happiness_face.custom_minimum_size = Vector2(36.0, 40.0) if tight else Vector2(56.0, 60.0)


## The HUD words that change with the density.
func _write_density_text() -> void:
	if rules.has_timer():
		var seconds := ceili(rules.time_left())
		var clock := "%d:%02d" % [seconds / 60, seconds % 60]
		_time_label.text = _t("time") % clock if _hud_density == 0 else clock


## Stacked under the shell's pause corner, at its width.
func _place_action_buttons() -> void:
	var small := _is_small()
	var margin := _hud_margin()
	var width := 112.0 if small else 210.0
	var height := 84.0 if small else 138.0
	var y := margin + (104.0 if small else PAUSE_SIZE) + margin * 0.5
	for button: Button in [_undo_button, _finish_button]:
		button.position = Vector2(maxf(0.0, size.x - width - margin), y)
		button.size = Vector2(width, height)
		button.add_theme_constant_override("icon_max_width", 34 if small else 56)
		y += height + margin * 0.5


func _on_hud_refresh() -> void:
	if _trees_label == null or rules == null:
		return
	_trees_label.text = str(rules.trees_left)
	_panels_label.text = str(rules.panels_left)
	_trees_caption.text = _t("trees")
	_panels_caption.text = _t("panels")
	for label: Label in [_trees_label, _panels_label]:
		var empty := label.text == "0"
		if empty:
			label.add_theme_color_override("font_color", HUD_WARNING)
		else:
			label.remove_theme_color_override("font_color")
	_time_panel.visible = rules.has_timer()
	_show_happiness()
	_fit_hud(false)
	var small := _is_small()
	_undo_button.text = str(rules.undos_left) if small else _t("undo") % rules.undos_left
	_undo_button.disabled = not rules.can_undo()
	_undo_button.visible = _running
	_finish_button.text = "" if small else _t("finish")
	_finish_button.tooltip_text = _t("finish")
	_finish_button.visible = _running and not rules.finished and not rules.can_place_any()
	_balance_shown = rules.balance()


func _on_frame(delta: float) -> void:
	_clock += delta
	if _is_round_live() and _overlay == null:
		_update_tile_holds()
	else:
		_release_tile_holds()
	_stage.update_heat(delta)
	_stage.life.advance(delta, _reduced_motion() or _paused)
	if not is_equal_approx(_happiness_shown, rules.happiness() if rules != null else 0.0):
		var real := rules.happiness()
		_happiness_shown = real if _reduced_motion() else lerpf(_happiness_shown, real, 1.0 - exp(-METER_EASE * delta))
		_show_happiness()
	_show_action_holds()
	_fx.queue_redraw()


func _on_round_started() -> void:
	_new_city()
	_on_layout_changed()


func _on_round_process(delta: float) -> void:
	var last_second := ceili(rules.time_left()) if rules.has_timer() else 0
	for event: Dictionary in rules.advance(delta):
		if event.type == &"wave_warning":
			AudioManager.play_sfx(&"warning")
	if rules.finished:
		_end_round()
		return
	if rules.has_timer() and ceili(rules.time_left()) != last_second:
		_update_hud()


func _on_round_paused(now_paused: bool) -> void:
	if now_paused:
		_release_tile_holds()


func _on_game_over(_score: int) -> void:
	_release_tile_holds()
	_hover.clear()
	_hover_empty.clear()
	_undo_button.visible = false
	_finish_button.visible = false


## The close-hand line only shows where the source reports hand shapes.
func _show_title() -> void:
	var body := _t("instructions")
	if UTFKctInputManager.supports_hand_states():
		body += "\n" + _t("close_hint")
	_show_overlay(_t("title"), body, _t("start"), _start_game, true)


func _show_game_over() -> void:
	var title := _t("done")
	if not rules.reached:
		title = _t("time_up") if rules.has_timer() and rules.time_left() <= 0.0 else _t("unbalanced")
	_show_result(title, "", rules.stars())


#region Placing

## Places the item a tile takes, for the whole group. Returns false when the tile can't take it.
func _place(index: int) -> bool:
	var before := rules.happiness()
	var outcome := rules.place(index)
	if not outcome.placed:
		return false
	_stage.place(index, _reduced_motion())
	if rules.placed[index] == Rules.Item.TREE:
		AudioManager.play_sfx(&"plant_tree")
	else:
		AudioManager.play_sfx(&"plant_panel")
	for cooled: int in outcome.cooled:
		_cheer("", _stage.tile_screen_point(cooled), Stickers.Kind.GOOD, 0.8, -1.0, "heart")
	var gained := roundi((rules.happiness() - before) * 100.0)
	if gained > 0:
		_cheer("+%d%%" % gained, _stage.tile_screen_point(index), Stickers.Kind.GOOD)
	for district: int in outcome.done:
		_stage.life.celebrate(district)
		_banner(_t("district_happy"), Stickers.Kind.BONUS, "hearts")
	_update_hud()
	if rules.finished:
		_end_round()
	return true


## Takes the last placement back, for one undo.
## A click reaches the action without a hold, so the action is marked spent here for both paths.
func _spend_action(action: StringName) -> void:
	if not action in _spent_actions:
		_spent_actions.append(action)
	var holder := UTFKctInputManager.get_target_hand(action)
	if not String(holder).is_empty():
		UTFKctInputManager.set_hand_owner(holder, &"")


func _undo() -> void:
	if not _is_round_live() or _overlay != null:
		return
	_spend_action(UNDO_TARGET)
	var outcome := rules.undo()
	if not outcome.undone:
		return
	_stage.remove(outcome.index, _reduced_motion())
	AudioManager.play_sfx(&"undo")
	_update_hud()


func _finish_early() -> void:
	if not _is_round_live() or _overlay != null:
		return
	_spend_action(FINISH_TARGET)
	rules.finish()
	_end_round()


func _end_round() -> void:
	_release_tile_holds()
	if rules.reached:
		AudioManager.play_sfx(&"round_win")
	else:
		AudioManager.play_sfx(&"round_over")
	_finish_round(roundi(rules.happiness() * 100.0))


## Points each playing hand's hold at the button or tile under it. Only a
## pointing hand takes a new target, and never one another hand holds.
func _update_tile_holds() -> void:
	_hover.clear()
	_hover_empty.clear()
	var over: Array[StringName] = []
	for hand: StringName in _game_hand_ids():
		var target := &""
		var tile := -1
		if _pointers.has(hand) and UTFKctInputManager.is_hand_present(hand):
			var point: Vector2 = _pointers[hand]
			var action := _action_at(point)
			if action != &"":
				over.append(action)
				if not action in _spent_actions and float(_hand_speeds.get(hand, 0.0)) <= PAUSE_MAX_SPEED:
					target = action
			else:
				tile = _plantable_at(point)
				if tile >= 0:
					target = tile_target(tile)
				else:
					_note_empty_tile(hand, point)
		_hover[hand] = tile
		_claim_game_target(hand, target)
	_spent_actions = _spent_actions.filter(func(action: StringName) -> bool: return action in over)


func _note_empty_tile(hand: StringName, point: Vector2) -> void:
	if _over_hud(point):
		return
	var tile := _stage.tile_at(point)
	if tile >= 0 and rules.is_open(tile):
		_hover_empty[hand] = tile


## The action button under a point, or &"" when there is none or it can't act now.
func _action_at(point: Vector2) -> StringName:
	if _undo_button.visible and not _undo_button.disabled and _undo_button.get_rect().has_point(point):
		return UNDO_TARGET
	if _finish_button.visible and _finish_button.get_rect().has_point(point):
		return FINISH_TARGET
	return &""


func _show_action_holds() -> void:
	for pair: Array in [[UNDO_TARGET, _undo_button], [FINISH_TARGET, _finish_button]]:
		var holder := UTFKctInputManager.get_target_hand(pair[0])
		_set_bar(pair[1], 0.0 if String(holder).is_empty() else UTFKctInputManager.get_hand_dwell_progress(holder))


func _on_game_dwell_completed(hand: StringName, target_id: StringName) -> void:
	if not String(target_id).begins_with(HOLD_PREFIX):
		return
	UTFKctInputManager.set_hand_owner(hand, &"")
	if not (_is_round_live() and _overlay == null):
		return
	match target_id:
		UNDO_TARGET:
			_undo()
		FINISH_TARGET:
			_finish_early()
		_:
			_place(int(String(target_id).trim_prefix(TILE_TARGET)))


## A closed hand places on the tile under it at once. Only where the source
## reports hand shapes (Kinect v2, mouse button); the dwell covers the rest.
## Placing fires once on the close and grabs nothing, so UNKNOWN has nothing to release.
func _on_hand_state_changed(pointer: StringName, state: int) -> void:
	if state != UTFKctInputManager.HAND_STATE_CLOSED or not UTFKctInputManager.supports_hand_states():
		return
	if not (_is_round_live() and _overlay == null) or not pointer in _game_hand_ids() or not _pointers.has(pointer):
		return
	var tile := _plantable_at(_pointers[pointer])
	if tile < 0:
		return
	if _is_tile_target(UTFKctInputManager.get_hand_owner(pointer)):
		UTFKctInputManager.set_hand_owner(pointer, &"")
	_place(tile)


func _plantable_at(point: Vector2) -> int:
	if _over_hud(point):
		return -1
	var tile := _stage.tile_at(point)
	return tile if tile >= 0 and rules.can_place(tile) else -1


func _over_hud(point: Vector2) -> bool:
	for control: Control in [_pause_button, _hud_row, _undo_button, _finish_button]:
		if control.visible and Rect2(control.position, control.size).has_point(point):
			return true
	return false


func _release_tile_holds() -> void:
	_release_holds_with_prefix(HOLD_PREFIX)


func _game_hold_prefix() -> String:
	return HOLD_PREFIX


func tile_target(index: int) -> StringName:
	return StringName(TILE_TARGET + str(index))


func _is_tile_target(target_id: StringName) -> bool:
	return String(target_id).begins_with(TILE_TARGET)

#endregion


func _new_city() -> void:
	var level := clampi(SaveManager.get_settings().difficulty, Rules.EASY, Rules.HARD)
	rules = Rules.new(level, round_seed if round_seed >= 0 else randi())
	_stage.load_city(rules)
	_hover.clear()
	_hover_empty.clear()
	_spent_actions.clear()
	_happiness_shown = rules.happiness()
	_show_happiness()


## Pixels at the top the city keeps clear for the HUD.
func _top_band() -> float:
	return (104.0 if _is_small() else 132.0) + _hud_margin() * 1.5


## Pixels on the right the city keeps clear for the pause corner and the action buttons.
func _side_band() -> float:
	return (112.0 if _is_small() else 210.0) + _hud_margin() * 2.0


#region Marks over the city

func _draw_fx() -> void:
	if rules == null or _stage.tile_count() != rules.tile_count():
		return
	var line := clampf(size.y / 360.0, 2.0, 5.0)
	for i in rules.tile_count():
		if rules.districts[i] >= 0 and not rules.is_cool(i):
			_draw_tile_emote(i)
	if rules.wave_state != Rules.Wave.IDLE:
		var alpha := 0.85
		if rules.wave_state == Rules.Wave.WARNING and not _reduced_motion():
			alpha = 0.55 + 0.35 * sin(TAU * WAVE_PULSE_HZ * _clock)
		for i in rules.tile_count():
			if rules.is_in_wave(i):
				_outline(_stage.tile_outline(i, 0.02), Color(AMBER, alpha), line * 1.6)
		if rules.wave_state == Rules.Wave.WARNING:
			_draw_notice(_t("heat_wave"), Vector2(size.x * 0.5, _top_band() + 30.0), Stickers.Kind.BAD, _fx)
	if not _reduced_motion() and _balance_shown >= 0.5:
		_draw_birds(line)
	_draw_district_marks()
	if not _is_round_live() or _overlay != null:
		return
	if _finish_button.visible:
		var below_wave := _feedback.font_px() * 1.8 if rules.wave_state == Rules.Wave.WARNING else 0.0
		_draw_notice(_t("out_of_stock"), Vector2(size.x * 0.5, _top_band() + 30.0 + below_wave), Stickers.Kind.INFO, _fx)
	_draw_hover(line)
	var radius := clampf(size.y / 30.0, 16.0, 38.0)
	for hand: StringName in _hover:
		if not _pointers.has(hand) or not UTFKctInputManager.is_hand_present(hand):
			continue
		var at: Vector2 = _pointers[hand]
		if _is_tile_target(UTFKctInputManager.get_hand_owner(hand)):
			var progress := UTFKctInputManager.get_hand_dwell_progress(hand)
			_fx.draw_arc(at, radius, 0.0, TAU, 40, Color(1, 1, 1, 0.35), line * 2.0)
			if progress > 0.0:
				_fx.draw_arc(at, radius, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, ACCENT, line * 2.0)


func _shows_hand_cursors() -> bool:
	return true


## A bigger emote stands on each district: happy once it is done, a light bulb while it still needs power.
func _draw_district_marks() -> void:
	var tall := clampf(size.y / 15.0, 36.0, 72.0)
	for d in rules.district_count():
		var picture: Texture2D = null
		if rules.district_done(d):
			picture = EMOTE_HAPPY
		elif rules.district_power(d) < rules.power_goals[d]:
			picture = EMOTE_IDEA
		if picture != null:
			_draw_emote(picture, _stage.district_screen_point(d), tall)


## An emote standing on [param foot], the point of its balloon.
func _draw_emote(picture: Texture2D, foot: Vector2, tall: float) -> void:
	var wide := tall * float(picture.get_width()) / float(picture.get_height())
	_fx.draw_texture_rect(picture, Rect2(foot - Vector2(wide * 0.5, tall), Vector2(wide, tall)), false)


## What a hand is about to do: the tile, the district it counts for, and what it would change.
func _draw_hover(line: float) -> void:
	for hand: StringName in _hover:
		var tile: int = _hover[hand]
		if tile < 0:
			continue
		for i in rules.tile_count():
			if rules.districts[i] == rules.districts[tile] and i != tile:
				_outline(_stage.tile_outline(i, 0.02), Color(1, 1, 1, 0.3), line * 0.6)
		_outline(_stage.tile_outline(tile, 0.02), Color(1, 1, 1, 0.95), line * 1.4)
		if rules.item_at(tile) == Rules.Item.TREE:
			for cooled: int in rules.would_cool(tile):
				_outline(_stage.tile_outline(cooled, 0.02), Stage.COOL, line * 1.2)
		else:
			_draw_centered("+%d" % rules.sizes[tile], _stage.tile_screen_point(tile) + Vector2(0.0, -18.0),
				30, ACCENT, -1.0, _fx)
	for hand: StringName in _hover_empty:
		var tile: int = _hover_empty[hand]
		_outline(_stage.tile_outline(tile, 0.02), Color(Stage.HOT, 0.95), line * 1.4)
		var word := "no_trees" if rules.item_at(tile) == Rules.Item.TREE else "no_panels"
		_draw_notice(_t(word), _stage.tile_screen_point(tile) + Vector2(0.0, -_feedback.font_px()), Stickers.Kind.BAD, _fx)


## Birds come back once the weakest district is half way to its goals. Reduced motion leaves them out.
func _draw_birds(width: float) -> void:
	var count := 5 if _balance_shown >= 1.0 else 3
	var wing := clampf(size.y / 70.0, 7.0, 16.0)
	for k in count:
		var x := fposmod(_clock * 40.0 + float(k) * (size.x + 80.0) / float(count), size.x + 80.0) - 40.0
		var y := _top_band() * (0.35 + 0.12 * float(k % 3))
		var lift := wing * (0.35 + 0.25 * sin(TAU * 1.2 * _clock + float(k)))
		_fx.draw_polyline(PackedVector2Array([Vector2(x - wing, y - lift), Vector2(x, y), Vector2(x + wing, y - lift)]),
			Color(TEXT_OUTLINE, 0.8), width)


## How a hot tile feels, so heat reads without colour: sweat, or anger when it is very hot.
func _draw_tile_emote(tile: int) -> void:
	var tall := clampf(size.y / 24.0, 22.0, 46.0)
	var foot := _stage.tile_screen_point(tile)
	if not _reduced_motion():
		foot.y += sin(TAU * EMOTE_BOB_HZ * _clock + float(tile) * 1.7) * EMOTE_BOB * size.y / 1080.0
	_draw_emote(EMOTE_ANGER if rules.heat[tile] >= ANGRY_AT else EMOTE_DROPS, foot, tall)


func _outline(points: PackedVector2Array, ink: Color, width: float) -> void:
	var loop := points.duplicate()
	loop.append(points[0])
	_fx.draw_polyline(loop, ink, width, true)

#endregion
