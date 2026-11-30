## The shell every minigame shares: the title, pause and game-over overlay,
## the pause corner, the readiness check and countdown, the seated players'
## cursors, pointer reading and the HUD row.
##
## A minigame extends this script by path and overrides the hooks in the
## "Hooks" section. It never overrides _ready, _process or _exit_tree; an
## _input override must call super(event).
##
## Overlay buttons are real Buttons, so a mouse click works, and they also fire
## through the module's per-pointer holds (UTFKctInputManager.set_hand_owner).
## A button under a hand when its screen opens waits for that hand to leave,
## and one hold presses once.
extends Control

## Before play: check the player is visible, then count down. Play only
## starts once a hand (or the mouse) has been seen for READY_HOLD_SECONDS.
enum Phase { READY_CHECK, COUNTDOWN, PLAY }
const READY_HOLD_SECONDS := 1.0
const COUNTDOWN_SECONDS := 3.0
const STAR_POP_GAP := 0.22
## The title card keeps this much of the window free. Its words stop shrinking at this size.
const CARD_WINDOW_GAP := 16.0
const TITLE_TEXT_MIN := 14
## Seconds every button ignores the hand after a screen opens.
const ARM_DELAY := 0.35
## A hand faster than this is moving through the corner, not aiming at it, so
## the pause corner does not charge. Pixels per second at the logical resolution.
const PAUSE_MAX_SPEED := 420.0
const PAUSE_SIZE := 168.0
const ICONS := "res://assets/ui/theme/icons/"
const UiIcons = preload("res://data/ui_icons.gd")
const ICON_SEEN := preload("res://addons/utfpr_kinect/ui/theme/icons/gi_checkmark.png")
const STAR := preload("res://assets/ui/kenney/star.svg")
const STAR_EMPTY := preload("res://assets/ui/kenney/star_outline.svg")
const HAND_ART := preload("res://assets/ui/theme/icons/touch_hand_open.svg")
const ICON_SEARCHING := HAND_ART
const PLAYER_CURSORS := preload("res://addons/utfpr_kinect/ui/cursor.tscn")
## Outline behind text drawn straight on the play area.
const TEXT_OUTLINE := Color(0.05, 0.08, 0.14, 0.85)
const TEAL := Color("57dfd2")
const AMBER := Color("f5ad57")
const ACCENT := Color("ffd447")
## Text on a cream HUD panel, where the bright play-area colours above wash out.
const HUD_WARNING := Color("9a5a00")
const HUD_DANGER := Color("c0321a")
const STAGE_TEXT := Color("fff4dc")
const Stickers = preload("res://minigames/common/feedback_layer.gd")
const SHADE := Color(0.07, 0.13, 0.11, 0.6)
## Shell words every minigame gets. A key in _text_keys() with the same name
## replaces the entry here.
const SHARED_TEXT_KEYS := {
	"start": "ui.minigame.start",
	"pause": "ui.minigame.pause",
	"paused": "ui.minigame.paused",
	"continue": "ui.minigame.continue",
	"settings": "ui.minigame.settings",
	"together": "ui.minigame.together",
	"games": "ui.minigame.games",
	"game_over": "ui.minigame.game_over",
	"game_over_hint": "ui.minigame.game_over_hint",
	"retry": "ui.minigame.retry",
	"ready": "ui.minigame.ready",
	"hand_searching": "ui.minigame.hand_searching",
	"hand_found": "ui.minigame.hand_found",
	"mouse_ready": "ui.minigame.mouse_ready",
	"starts_when_seen": "ui.minigame.starts_when_seen",
}

var _running := false
var _paused := false
## True from the end of a round until the card has played its star reveal, so a resize does not replay it.
var _reveal_stars := false
var _feedback: Stickers
var _reveal_stars_again := false
## How many sizes below the window's own the result card has stepped down to fit its text.
var _result_squeeze := 0
var _phase: Phase = Phase.PLAY
var _seen_for := 0.0
## The number the countdown last sounded, so each one ticks once.
var _counted := 0
var _ready_in := 0.0
## True from _finish_round until the next round starts.
var _round_over := false
var _last_score := 0
var _hud: Control
## The top-left HUD row. Minigames add their panels here in _build_hud_items.
var _hud_row: HBoxContainer
var _pause_button: Button
var _overlay: Control
var _overlay_orb: Control
## Seated players' labelled cursors, over menus and the shared play area.
var _player_cursors: CanvasLayer
## Target id -> Button a hand can hold this frame. One claimable target per button, so two hands cannot fire it twice.
var _dwell_targets: Dictionary = {}
## Buttons that wait for every hand to leave them: whatever was under a hand
## when the overlay opened, and a button that just fired.
var _dwell_blocked: Array[Button] = []
var _dwell_capture := true
var _dwell_age := 0.0
## Pointer id -> screen point of that pointer's cursor, refreshed every frame.
var _pointers: Dictionary = {}
## Pointer id -> smoothed speed in pixels per second.
var _hand_speeds: Dictionary = {}
var _last_pointers: Dictionary = {}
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
## The readiness card's last status, so its words are only rewritten on change.
var _ready_key := ""
var _ink_shift := 0.0
var _text_table: Dictionary = {}
var _dwell_prefix := ""


#region Hooks

## The registry id, as in data/minigames.gd. Required.
func _minigame_id() -> StringName:
	return &""


## Short name -> locale key. Required: "title", "tagline", "instructions" and
## "gesture" (the readiness card's line). Entries here replace SHARED_TEXT_KEYS.
## "game_over_hint" must hold one %d for the score.
func _text_keys() -> Dictionary:
	return {}


## Builds the play area's own nodes as children of this node. Runs before the
## HUD exists, so everything added here draws under the HUD and the overlay.
func _build_game() -> void:
	pass


## Adds HUD panels to [param row], the top-left HUD row. Use _hud_panel().
func _build_hud_items(_row: HBoxContainer) -> void:
	pass


## The size changed. Resize HUD items here; the shell then places the row and the pause corner.
func _on_layout_changed() -> void:
	pass


## Rewrites HUD text. Called from _update_hud, which runs on start, pause, resize and language change.
func _on_hud_refresh() -> void:
	pass


## Every frame, before holds and round logic, whatever the state.
func _on_frame(_delta: float) -> void:
	pass


## A new round starts: reset gameplay state. The shell has already reset the phase.
func _on_round_started() -> void:
	pass


## One frame of play. Called only in PLAY, while not paused and while a player is tracked.
func _on_round_process(_delta: float) -> void:
	pass


## True to draw the module's hand cursors in solo play too. Together play always draws them.
func _shows_hand_cursors() -> bool:
	return false


## After the pause overlay opens or closes.
func _on_round_paused(_now_paused: bool) -> void:
	pass


## After _finish_round recorded [param score], before the game-over overlay shows.
func _on_game_over(_score: int) -> void:
	pass


## The prefix of hold target ids the game claims itself, or "". The shell
## releases them when the scene leaves the tree.
func _game_hold_prefix() -> String:
	return ""

#endregion


func _ready() -> void:
	SceneManager.use_readable_canvas(true)
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_dwell_prefix = "%s_button_" % String(_minigame_id())
	_build_game()
	_build_hud()
	_on_resized()
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	UTFKctInputManager.pointers_changed.connect(_on_pointers_changed)
	UTFKctInputManager.hand_dwell_completed.connect(_on_hand_dwell_completed)
	resized.connect(_on_resized)
	_sync_player_cursors()
	_show_title()
	_update_hud()


func _exit_tree() -> void:
	SceneManager.use_readable_canvas(false)
	UTFKctInputManager.set_game_in_progress(false)
	_release_holds()
	_release_holds_with_prefix(_game_hold_prefix())


func _process(delta: float) -> void:
	_read_pointers()
	_on_frame(delta)
	_track_hand_speed(delta)
	_update_dwell(delta)
	if not _running or _paused:
		_update_prep()
		return
	if _phase != Phase.PLAY:
		# Readiness waits for a TRACKED hand, not just a body in view.
		_advance_readiness(delta, _has_tracked_hand())
		_update_prep()
		return
	# A lost sensor must not silently run the round while the player cannot act.
	if not _has_active_player():
		_update_prep()
		return
	_on_round_process(delta)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _running:
			_toggle_pause()


#region Round flow

func _start_game() -> void:
	_feedback.clear()
	_ready_in = COUNTDOWN_SECONDS
	_phase = Phase.READY_CHECK
	_seen_for = 0.0
	_running = true
	_paused = false
	_round_over = false
	UTFKctInputManager.set_game_in_progress(true)
	_on_round_started()
	_close_overlay()
	_update_hud()


## Ends the round: reports [param score] to GameManager under this minigame's
## id, then shows the game-over overlay. Does nothing outside a round.
func _finish_round(score: int) -> void:
	if not _running:
		return
	_running = false
	_paused = false
	_round_over = true
	UTFKctInputManager.set_game_in_progress(false)
	_last_score = score
	GameManager.finish_round(score, _minigame_id())
	_pause_button.visible = false
	_on_game_over(score)
	_reveal_stars = true
	_result_squeeze = 0
	_show_game_over()


func _toggle_pause() -> void:
	_paused = not _paused
	if _paused:
		_show_pause()
	else:
		_close_overlay()
		# Resuming goes through the same check and count as starting, so a
		# player who stepped away is not dropped straight into play.
		_phase = Phase.READY_CHECK
		_seen_for = 0.0
		_ready_in = COUNTDOWN_SECONDS
	_on_round_paused(_paused)
	_update_hud()
	_update_prep()


## The one "play is live" check: in PLAY, not paused, a player tracked. These
## are the frames _on_round_process runs on. An overlay only shows outside them,
## unless a minigame opens its own with _show_overlay mid-round.
func _is_round_live() -> bool:
	return _running and not _paused and _phase == Phase.PLAY and _has_active_player()


func _advance_readiness(delta: float, tracked: bool) -> void:
	match _phase:
		Phase.READY_CHECK:
			_seen_for = _seen_for + delta if tracked else 0.0
			if _seen_for >= READY_HOLD_SECONDS:
				_phase = Phase.COUNTDOWN
				_ready_in = COUNTDOWN_SECONDS
				_counted = 0
				_sound_countdown()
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
					AudioManager.play_sfx(&"round_start")
				else:
					_sound_countdown()


func _sound_countdown() -> void:
	var second := ceili(_ready_in)
	if second != _counted:
		_counted = second
		AudioManager.play_sfx(&"countdown_tick")

#endregion


#region Pointers

## Seats playing now: the active roster slots during together play, else 1.
func _seat_count() -> int:
	if not UTFKctInputManager.is_together_active():
		return 1
	var seats := 0
	for slot: UTFKctPlayerSlot in UTFKctInputManager.get_roster().get_slots():
		if slot.is_active():
			seats += 1
	return maxi(seats, 1)


## The player's reduced motion setting.
func _reduced_motion() -> bool:
	return UTFKctAccessibilityManager.get_profile().reduced_motion


func _read_pointers() -> void:
	var pointers: Dictionary = {}
	for hand: StringName in UTFKctInputManager.get_pointer_ids():
		pointers[hand] = _cursor_point(hand)
	_pointers = pointers


func _cursor_point(hand: StringName) -> Vector2:
	var cursor := UTFKctInputManager.get_hand_cursor(hand)
	return Vector2(cursor.x * size.x, (1.0 - cursor.y) * size.y)


func _track_hand_speed(delta: float) -> void:
	for hand: StringName in _pointers:
		var point: Vector2 = _pointers[hand]
		if delta > 0.0 and _last_pointers.has(hand):
			var speed := point.distance_to(_last_pointers[hand]) / delta
			# Smoothed so one jittery frame neither opens nor closes the gate.
			_hand_speeds[hand] = lerpf(float(_hand_speeds.get(hand, 0.0)), speed,
				clampf(delta * 12.0, 0.0, 1.0))
		_last_pointers[hand] = point


## The hands that play: every seated pointer during together play, else the player's hands.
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


## Every seated player keeps the same colour and badge from menu to play.
func _sync_player_cursors() -> void:
	var wanted := UTFKctInputManager.is_together_active() or _shows_hand_cursors()
	if wanted and _player_cursors == null:
		_player_cursors = PLAYER_CURSORS.instantiate()
		_player_cursors.name = "PlayerCursors"
		add_child(_player_cursors)
	elif not wanted and _player_cursors != null:
		_player_cursors.queue_free()
		_player_cursors = null


func _on_pointers_changed(_ids: Array[StringName]) -> void:
	_sync_player_cursors()

#endregion


#region HUD

## The narrow layout: a window under 900 logical pixels wide.
func _is_small() -> bool:
	return size.x < 900.0


## Gap between the HUD and the window edge.
func _hud_margin() -> float:
	return 14.0 if _is_small() else 28.0


func _build_hud() -> void:
	_hud = Control.new()
	_hud.name = "ArcadeHud"
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)

	_hud_row = HBoxContainer.new()
	_hud_row.name = "TopLeft"
	_hud_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_row.add_theme_constant_override("separation", 16)
	_hud.add_child(_hud_row)
	_build_hud_items(_hud_row)

	# The pause target sits in the top-right corner and only charges while the
	# hand is nearly still (see _claim_button), so a hand sweeping across it
	# does not pause the round.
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
	_pause_button.add_child(_dwell_bar())
	ExtendedTime.tag(_pause_button, _target_id(_pause_button))

	_feedback = Stickers.new()
	_feedback.name = "Stickers"
	add_child(_feedback)

	_build_prep()


## A big sticker at [param at] that lifts away: points, a mistake, a streak.
func _cheer(text: String, at: Vector2, kind: int = Stickers.Kind.GOOD, sticker_scale: float = 1.0,
		hold: float = -1.0, emote: String = "") -> void:
	_feedback.reduced_motion = _reduced_motion()
	_feedback.pop(text, at, kind, sticker_scale, hold, emote)


## A big message under the HUD.
func _banner(text: String, kind: int = Stickers.Kind.INFO, emote: String = "") -> void:
	_feedback.reduced_motion = _reduced_motion()
	_feedback.banner(text, kind, Stickers.BANNER_SECONDS, emote)


## Words that stay up while a state lasts, in the sticker style, on [param canvas].
func _draw_notice(text: String, at: Vector2, kind: int, canvas: CanvasItem) -> void:
	Stickers.draw_sticker(canvas, text, at, kind, _feedback.font_px() * 0.8)


## A themed HUD panel for the top-left row.
func _hud_panel(panel_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.theme_type_variation = &"HudPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _update_hud() -> void:
	_on_hud_refresh()
	if _pause_button == null:
		return
	_pause_button.tooltip_text = _t("pause")
	_pause_button.text = "" if _is_small() else _t("pause")
	_pause_button.visible = _running


## Light text with a dark outline, so it reads over any play area.
func _outline_label(label: Label, outline: int) -> void:
	label.add_theme_color_override("font_color", STAGE_TEXT)
	label.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
	label.add_theme_constant_override("outline_size", outline)


## Draws [param value] centred on [param baseline] with an outline, shrinking
## the font until it fits [param max_width] (default: the window less 32 px).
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


func _on_resized() -> void:
	if _hud == null:
		return
	_on_layout_changed()
	var small := _is_small()
	var margin := _hud_margin()
	_hud_row.position = Vector2(margin, margin)
	_hud_row.reset_size()
	var side := Vector2(112.0, 104.0) if small else Vector2(210.0, PAUSE_SIZE)
	_pause_button.position = Vector2(maxf(0.0, size.x - side.x - margin), margin)
	_pause_button.size = side
	_pause_button.add_theme_constant_override("icon_max_width", 48 if small else 72)
	_update_hud()
	if _ready_gesture != null:
		_ready_gesture.custom_minimum_size.x = minf(980.0, size.x - 140.0)
		_ready_hint.custom_minimum_size.x = _ready_gesture.custom_minimum_size.x
	_result_squeeze = 0
	if _overlay != null:
		_refresh_overlay()
	queue_redraw()


func _on_locale_changed(_code: String) -> void:
	_ready_key = ""
	_result_squeeze = 0
	_update_hud()
	_update_prep()
	_refresh_overlay()

#endregion


#region Readiness and countdown

## The readiness card and the countdown, drawn under any overlay.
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
	_countdown_caption.add_theme_color_override("font_color", ACCENT)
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


func _update_prep() -> void:
	if _prep == null:
		return
	var live := _running and not _paused
	var checking := live and _phase == Phase.READY_CHECK
	var counting := live and _phase == Phase.COUNTDOWN
	_prep.visible = checking or counting
	_ready_card.visible = checking
	_countdown.visible = counting
	if checking:
		var seen := _has_tracked_hand()
		var key := "hand_searching"
		if seen:
			key = "mouse_ready" if UTFKctInputManager.get_active_source() == UTFKctInputAdapter.SOURCE_MOUSE else "hand_found"
		if key != _ready_key:
			_ready_key = key
			_ready_status.text = _t(key)
			_ready_status.theme_type_variation = &"OkLabel" if seen else &"CaptionLabel"
			_ready_icon.texture = ICON_SEEN if seen else ICON_SEARCHING
			_ready_icon.modulate = get_theme_color(&"ok" if seen else &"text_soft", &"GameColors")
			_ready_gesture.text = _t("gesture")
			_ready_hint.text = _t("starts_when_seen")
		_ready_bar.value = clampf(_seen_for / READY_HOLD_SECONDS, 0.0, 1.0) * 100.0
	if counting:
		var calm := UTFKctAccessibilityManager.is_reduced_motion()
		# Scale around the ink's centre, which sits _ink_shift left of the
		# label's own centre.
		_countdown_number.pivot_offset = _countdown_number.size * 0.5 - Vector2(_ink_shift, 0.0)
		_countdown_caption.text = _t("ready")
		_countdown_number.text = str(ceili(_ready_in))
		# Each number lands slightly large and settles within a quarter
		# second: enough to mark the beat, too short to distract.
		var into := 1.0 - fposmod(_ready_in, 1.0)
		var pop := 1.0 if calm else lerpf(1.3, 1.0, clampf(into / 0.25, 0.0, 1.0))
		_countdown_number.scale = Vector2.ONE * pop
		_centre_ink(_countdown_number)


## Kenney Future's wide right bearing draws centred ink about 27 px left at countdown size, so shift by the measured ink bounds.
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

#endregion


#region Overlay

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
		draw_circle(centre, radius, Color(0.17, 0.13, 0.09, 0.6))
		var art := Rect2(centre - size * GlobalSettings.MARKER_ART_SHARE * 0.5, size * GlobalSettings.MARKER_ART_SHARE)
		draw_texture_rect(HAND_ART, art, false)
		draw_arc(centre, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 4.0, true)
		if progress > 0.0:
			draw_arc(centre, radius, -PI * 0.5, -PI * 0.5 + TAU * clampf(progress, 0.0, 1.0),
				48, ACCENT, 8.0, true)


## The title screen, which is also the minigame's main menu.
func _show_title() -> void:
	_show_overlay(_t("title"), _t("instructions"), _t("start"), _start_game, true)


## Heading over Continue, Settings and Games side by side, each a big icon over a short label.
func _show_pause() -> void:
	var large := size.x >= 1200.0 and size.y >= 800.0
	var wide := size.x >= 760.0 and size.y >= 540.0
	var compact := size.y < 600.0
	var column := _open_card(_t("paused"), large, wide, compact)
	var row := HBoxContainer.new()
	row.name = "PauseActions"
	row.add_theme_constant_override("separation", 32 if large else (12 if compact else 20))
	column.add_child(row)
	var resume := _tile_button(_t("continue"), &"PrimaryButton", "gi_right.png", large, wide, compact)
	resume.pressed.connect(_toggle_pause)
	var settings_button := _tile_button(_t("settings"), &"NavButton", "gi_gear.png", large, wide, compact)
	settings_button.name = "SettingsButton"
	settings_button.pressed.connect(func() -> void: SceneManager.open_settings())
	var games_button := _tile_button(_t("games"), &"NavButton", "tiles.svg", large, wide, compact)
	games_button.name = "GamesButton"
	games_button.pressed.connect(func() -> void: SceneManager.open_hub())
	for button: Button in [resume, settings_button, games_button]:
		row.add_child(button)
	_finish_card(large)


func _show_game_over() -> void:
	_show_result(_t("game_over"))


## The end-of-round card: why the round ended, what was earned, and Play again.
## [param art] is any picture that explains the ending. [param stars] of -1 means
## this game has no stars. The score is the first line of "game_over_hint"; any
## other line in it joins [param reason].
func _show_result(title: String, reason: String = "", stars: int = -1,
		stats: PackedStringArray = PackedStringArray(), art: Control = null) -> void:
	var tier := _result_tier()
	var large := tier == 0
	var stacked := tier < 2
	var wide := size.x >= 760.0 and size.y >= 540.0
	var compact := size.y < 600.0
	var column := _open_card(title, large, wide, compact, 1100.0 if large else (900.0 if stacked else -1.0))
	var score_lines := (_t("game_over_hint") % _last_score).split("\n")
	var why := PackedStringArray([reason] if not reason.is_empty() else [])
	why.append_array(score_lines.slice(1))

	var body: BoxContainer = VBoxContainer.new() if stacked else HBoxContainer.new()
	body.add_theme_constant_override("separation", 30 if large else (12 if compact else 18))
	column.add_child(body)
	var story := VBoxContainer.new()
	story.name = "Result"
	story.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	story.alignment = BoxContainer.ALIGNMENT_CENTER
	story.add_theme_constant_override("separation", 22 if large else 10)
	body.add_child(story)
	if not why.is_empty():
		story.add_child(_result_line("\n".join(why), &"BodyLabel", 32 if large else (18 if compact else 23)))
	# What went wrong on one side, what was earned on the other.
	var outcome := HBoxContainer.new()
	outcome.alignment = BoxContainer.ALIGNMENT_CENTER
	outcome.add_theme_constant_override("separation", 72 if large else 28)
	story.add_child(outcome)
	if art != null:
		outcome.add_child(art)
	var rewards := VBoxContainer.new()
	rewards.name = "Rewards"
	if art == null:
		rewards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rewards.alignment = BoxContainer.ALIGNMENT_CENTER
	rewards.add_theme_constant_override("separation", 12 if large else 6)
	outcome.add_child(rewards)
	if stars >= 0:
		rewards.add_child(_star_row(stars, 104.0 if large else (46.0 if compact else 68.0)))
	rewards.add_child(_result_line(score_lines[0], &"ScoreLabel", 64 if large else (28 if compact else 40)))
	if not stats.is_empty():
		var row := HFlowContainer.new()
		row.name = "Stats"
		row.alignment = FlowContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("h_separation", 36 if large else 20)
		for stat: String in stats:
			row.add_child(_result_line(stat, &"CaptionLabel", 28 if large else (18 if compact else 21)))
		rewards.add_child(row)

	var main_button := _button(_t("retry"), &"PrimaryButton", "gi_right.png", large, compact)
	main_button.pressed.connect(_start_game)
	var settings_button := _button(_t("settings"), &"NavButton", "gi_gear.png", large, compact)
	settings_button.name = "SettingsButton"
	settings_button.pressed.connect(func() -> void: SceneManager.open_settings())
	var games_button := _button(_t("games"), &"NavButton", "tiles.svg", large, compact)
	games_button.name = "GamesButton"
	games_button.pressed.connect(func() -> void: SceneManager.open_hub())
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 22 if large else (10 if compact else 14))
	body.add_child(actions)
	actions.add_child(main_button)
	if stacked:
		var others := HBoxContainer.new()
		others.add_theme_constant_override("separation", 22 if large else 14)
		actions.add_child(others)
		_centre_content(main_button, &"PrimaryLabel")
		for button: Button in [settings_button, games_button]:
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_centre_content(button, &"NavLabel")
			others.add_child(button)
	else:
		actions.custom_minimum_size.x = 260.0 if wide else 220.0
		actions.add_child(settings_button)
		actions.add_child(games_button)
	_finish_card(large)
	_step_down_if_too_tall()


## The result card's size: 0 large, 1 medium, 2 with the buttons beside the
## result. The window picks it, and _step_down_if_too_tall can go smaller.
func _result_tier() -> int:
	var fits := 0 if size.x >= 1200.0 and size.y >= 800.0 else (1 if size.y >= 720.0 else 2)
	return mini(2, fits + _result_squeeze)


## Wrapped text sets its height only after a layout pass, so a long language or
## the dyslexia font is caught here and the card rebuilt one size smaller.
func _step_down_if_too_tall() -> void:
	var opened := _overlay
	var reveal := _reveal_stars_again
	_reveal_stars_again = false
	await get_tree().process_frame
	await get_tree().process_frame
	if opened != _overlay or _overlay == null or not _round_over or _running or _result_tier() >= 2:
		return
	var card := _overlay.find_child("Card", true, false) as Control
	if card != null and card.get_combined_minimum_size().y > size.y - 16.0:
		_result_squeeze += 1
		_reveal_stars = reveal
		_show_game_over()


## Puts a wide button's icon right beside its words. Button alone pins the icon to the far edge.
func _centre_content(button: Button, variation: StringName) -> void:
	var row := HBoxContainer.new()
	row.name = "Content"
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 20)
	var side := float(button.get_theme_constant(&"icon_max_width"))
	var art := TextureRect.new()
	art.texture = button.icon
	art.custom_minimum_size = Vector2(side, side)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art.modulate = get_theme_color(&"text_dark", &"GameColors")
	row.add_child(art)
	var word := Label.new()
	word.text = button.text
	word.theme_type_variation = variation
	word.add_theme_font_size_override("font_size", button.get_theme_font_size(&"font_size"))
	word.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(word)
	button.icon = null
	button.text = ""
	button.add_child(row)
	button.move_child(row, 0)


func _result_line(value: String, variation: StringName, font_size: int) -> Label:
	var label := Label.new()
	label.text = value
	label.theme_type_variation = variation
	label.add_theme_font_size_override("font_size", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if variation == &"BodyLabel" else TextServer.AUTOWRAP_OFF
	return label


## Three stars. The earned ones pop in one after another when the card first opens.
func _star_row(earned: int, side: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Stars"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", int(side * 0.16))
	_reveal_stars_again = _reveal_stars
	for index in 3:
		var star := TextureRect.new()
		star.texture = STAR if index < earned else STAR_EMPTY
		star.custom_minimum_size = Vector2(side, side)
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		star.pivot_offset = Vector2(side, side) * 0.5
		if index >= earned:
			star.modulate = get_theme_color(&"text_soft", &"GameColors")
		elif _reveal_stars and not _reduced_motion():
			star.scale = Vector2.ZERO
			var tween := star.create_tween()
			tween.tween_interval(0.25 + STAR_POP_GAP * index)
			tween.tween_property(star, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		row.add_child(star)
	_reveal_stars = false
	return row


## Rebuilds the overlay the current state calls for, in the current language and size.
func _refresh_overlay() -> void:
	if _round_over and not _running:
		_show_game_over()
	elif _paused:
		_show_pause()
	elif not _running:
		_show_title()


## One card with a heading, an explanation and the primary button, plus Games
## and Settings. [param together] adds Play together, for the title screen.
func _show_overlay(title: String, explanation: String, primary_text: String, action: Callable,
		together: bool = false) -> void:
	var wide := size.x >= 760.0 and size.y >= 540.0
	var large := size.x >= 1200.0 and size.y >= 800.0
	var compact := size.y < 600.0
	var column := _open_card(title, large, wide, compact)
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
	var together_button: Button = null
	if together:
		together_button = _button(_t("together"), &"NavButton", "gi_target.png", large, compact)
		together_button.name = "TogetherButton"
		together_button.icon = HAND_ART
		together_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		together_button.pressed.connect(func() -> void: SceneManager.open_lobby())
	var settings_button := _button(_t("settings"), &"NavButton", "gi_gear.png", large, compact)
	settings_button.name = "SettingsButton"
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.pressed.connect(func() -> void: SceneManager.open_settings())
	var games_button := _button(_t("games"), &"NavButton", "tiles.svg", large, compact)
	games_button.name = "GamesButton"
	games_button.pressed.connect(func() -> void: SceneManager.open_hub())

	if wide:
		actions.add_child(main_button)
		if together_button != null:
			actions.add_child(together_button)
		actions.add_child(settings_button)
		actions.add_child(games_button)
	else:
		# Two rows under the explanation keep the card inside a small window:
		# Games beside the primary button, the rest under it.
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10 if compact else 16)
		actions.add_child(top)
		main_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(main_button)
		top.add_child(games_button)
		var bottom := HBoxContainer.new()
		bottom.add_theme_constant_override("separation", 10 if compact else 16)
		actions.add_child(bottom)
		if together_button != null:
			bottom.add_child(together_button)
			if compact:
				# Two long labels side by side ("Zusammen spielen", "Einstellungen")
				# only fit a very small window in a smaller size and without icons.
				for button: Button in [together_button, settings_button]:
					button.icon = null
					button.add_theme_font_size_override("font_size", 18)
		bottom.add_child(settings_button)
	_finish_card(large)
	_fit_title_card(body)


## Wrapped text sets its height only after a layout pass. Instructions too long for the window widen
## the card, then shrink their words, and the card stays hidden until it fits.
func _fit_title_card(body: Label) -> void:
	var opened := _overlay
	var card := _overlay.find_child("Card", true, false) as Control
	card.modulate.a = 0.0
	var widened := false
	var font_size := body.get_theme_font_size(&"font_size")
	while true:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		await get_tree().process_frame
		if not is_inside_tree() or opened != _overlay or _overlay == null:
			return
		if card.get_combined_minimum_size().y <= size.y - CARD_WINDOW_GAP:
			break
		if not widened:
			widened = true
			card.custom_minimum_size.x = size.x - CARD_WINDOW_GAP
		elif font_size > TITLE_TEXT_MIN:
			font_size -= 2
			body.add_theme_font_size_override("font_size", font_size)
		else:
			break
	card.modulate.a = 1.0


## The shaded overlay and its card, with [param title] as the heading. Returns the card's column.
func _open_card(title: String, large: bool, wide: bool, compact: bool, width: float = -1.0) -> VBoxContainer:
	_close_overlay()
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = SHADE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(shade)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(centre)

	var panel := PanelContainer.new()
	panel.name = "Card"
	panel.theme_type_variation = &"Card"
	if width < 0.0:
		width = 1240.0 if large else (1000.0 if wide else 700.0)
	panel.custom_minimum_size = Vector2(minf(width, size.x - 32.0), 0.0)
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
	return column


func _finish_card(_large: bool) -> void:
	_sync_player_cursors()
	var orb := OverlayOrb.new()
	orb.name = "OverlayOrb"
	orb.size = Vector2.ONE * GlobalSettings.hand_marker_side()
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_orb = orb
	_overlay.add_child(_overlay_orb)


func _close_overlay() -> void:
	_release_holds()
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


func _button(value: String, variation: StringName, icon_file: String, large: bool, compact: bool) -> Button:
	var button := Button.new()
	button.text = value
	button.theme_type_variation = variation
	button.icon = load(UiIcons.path(icon_file))
	button.expand_icon = true
	button.focus_mode = Control.FOCUS_ALL
	# The primary action stands out by size as well as colour.
	var primary := variation == &"PrimaryButton"
	button.custom_minimum_size = Vector2(0, (150 if primary else 112) if large else (68 if compact else (92 if primary else 76)))
	if large:
		button.add_theme_font_size_override("font_size", 50 if primary else 38)
		button.add_theme_constant_override("icon_max_width", 64 if primary else 48)
	else:
		button.add_theme_font_size_override("font_size", 22 if compact else (30 if primary else 26))
		button.add_theme_constant_override("icon_max_width", 30 if compact else 40)
	button.add_child(_dwell_bar())
	ExtendedTime.tag(button, _target_id(button))
	return button


## A square-ish button for a row of equals: the icon large on top, the label small under it.
func _tile_button(value: String, variation: StringName, icon_file: String, large: bool, wide: bool,
		compact: bool) -> Button:
	var button := _button(value, variation, icon_file, large, compact)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0.0, 300.0 if large else (210.0 if wide else (150.0 if compact else 180.0)))
	button.add_theme_constant_override("icon_max_width", 132 if large else (88 if wide else (56 if compact else 72)))
	button.add_theme_font_size_override("font_size", 30 if large else (24 if wide else 20))
	return button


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
	progress.visible = false
	return progress

#endregion


#region Holds

## Overlay buttons and the pause corner as hold targets. This scene picks the hand; UTFKctInputManager runs the hold.
func _update_dwell(delta: float) -> void:
	# A frozen hand still counts as over its button, so one flickering frame cannot unblock it or hand the hold over.
	var present: Dictionary = {}
	for hand: StringName in _dwell_hands():
		if _pointers.has(hand) and UTFKctInputManager.is_hand_present(hand):
			present[hand] = _pointers[hand]
	var buttons: Array[Button] = []
	if _overlay != null:
		_collect_buttons(_overlay, buttons)
	elif _pause_button.visible:
		buttons.append(_pause_button)
	_dwell_targets.clear()
	for button in buttons:
		_dwell_targets[_target_id(button)] = button

	if present.is_empty():
		_release_holds()
	else:
		_dwell_age += delta
		var under: Dictionary = {}
		var over: Array[Button] = []
		for hand: StringName in present:
			var button := _button_at(buttons, present[hand])
			under[hand] = button
			if button != null and not button in over:
				over.append(button)
		if _dwell_capture:
			_dwell_capture = false
			_dwell_blocked = over.duplicate()
		for button in _dwell_blocked.duplicate():
			if not button in over:
				_dwell_blocked.erase(button)
		for hand: StringName in _hand_order():
			_claim_button(hand, under.get(hand) as Button)
	_show_dwell(buttons, present)


## Points [param hand]'s claim at [param button], or releases it. A hand keeps
## the button it holds while it stays over it, frozen or not. Only a pointing
## hand takes a new button, and never one another hand is charging.
func _claim_button(hand: StringName, button: Button) -> void:
	if button != null and (button in _dwell_blocked or _dwell_age < ARM_DELAY):
		button = null
	if button == _pause_button and float(_hand_speeds.get(hand, 0.0)) > PAUSE_MAX_SPEED:
		button = null
	_claim_game_target(hand, _target_id(button) if button != null else &"", _dwell_prefix)


## One frame of [param hand]'s claim on a hold target whose id starts with
## [param prefix] (default: _game_hold_prefix()). [param target_id] is what the
## hand is over now, or &"" for nothing. The hand keeps the target it holds; it
## takes a new one only while pointing (tracked, not frozen), only if the
## target is free, and only if it holds nothing or one of this prefix's
## targets. Otherwise it lets go of a target of this prefix. Claims under any
## other prefix are left alone, so the shell, the game and module tiles never
## release each other's holds. The module then runs the dwell.
func _claim_game_target(hand: StringName, target_id: StringName, prefix: String = "") -> void:
	if prefix.is_empty():
		prefix = _game_hold_prefix()
	var held := UTFKctInputManager.get_hand_owner(hand)
	if held == target_id:
		return
	var mine := not prefix.is_empty() and String(held).begins_with(prefix)
	if not String(target_id).is_empty() and (String(held).is_empty() or mine) \
			and UTFKctInputManager.is_hand_pointing(hand) \
			and String(UTFKctInputManager.get_target_hand(target_id)).is_empty():
		UTFKctInputManager.set_hand_owner(hand, target_id)
	elif mine:
		UTFKctInputManager.set_hand_owner(hand, &"")


## Each button's bar shows its holder's charge. The overlay's hand marker
## follows the hand that is charging, else the first hand in view.
func _show_dwell(buttons: Array[Button], present: Dictionary) -> void:
	for button in buttons:
		var holder := UTFKctInputManager.get_target_hand(_target_id(button))
		_set_bar(button, 0.0 if String(holder).is_empty() else UTFKctInputManager.get_hand_dwell_progress(holder))
	if not buttons.has(_pause_button):
		_set_bar(_pause_button, 0.0)
	var orb := _overlay_orb as OverlayOrb
	if orb == null:
		return
	# The module cursors already draw the hand and its ring.
	orb.visible = not present.is_empty() and _player_cursors == null
	if not orb.visible:
		orb.progress = 0.0
		return
	var shown: StringName = present.keys()[0]
	for hand: StringName in present:
		if _dwell_targets.has(UTFKctInputManager.get_hand_owner(hand)):
			shown = hand
			break
	var at: Vector2 = present[shown]
	orb.position = at - orb.size * 0.5
	var charging := _dwell_targets.has(UTFKctInputManager.get_hand_owner(shown))
	orb.progress = UTFKctInputManager.get_hand_dwell_progress(shown) if charging else 0.0


func _on_hand_dwell_completed(hand: StringName, target_id: StringName) -> void:
	var found: Variant = _dwell_targets.get(target_id)
	if not is_instance_valid(found):
		return
	var button := found as Button
	UTFKctInputManager.set_hand_owner(hand, &"")
	# One activation per hold: the button waits for every hand to leave.
	_dwell_blocked.append(button)
	_set_bar(button, 0.0)
	AudioManager.play_sfx(&"confirm")
	button.pressed.emit()


## Drops every claim this scene holds, so no hold outlives its button.
func _release_holds() -> void:
	_release_holds_with_prefix(_dwell_prefix)


## Drops every hand and pointer claim whose target id starts with [param prefix].
func _release_holds_with_prefix(prefix: String) -> void:
	if prefix.is_empty():
		return
	for ids: Array in [UTFKctInputManager.get_hand_ids(), UTFKctInputManager.get_pointer_ids()]:
		for hand: StringName in ids:
			if String(UTFKctInputManager.get_hand_owner(hand)).begins_with(prefix):
				UTFKctInputManager.set_hand_owner(hand, &"")


## The hold target id UTFKctInputManager sees for [param button].
func _target_id(button: Button) -> StringName:
	return StringName(_dwell_prefix + str(button.get_instance_id()))


## The pointers that can press a button now. During together play the lead seat presses pause for the group.
func _dwell_hands() -> Array[StringName]:
	var order := _hand_order()
	if _overlay != null or not UTFKctInputManager.is_together_active():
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


func _set_bar(button: Button, value: float) -> void:
	var bar := button.get_node_or_null("DwellProgress") as ProgressBar
	if bar == null:
		return
	bar.value = value * 100.0
	bar.visible = value > 0.0


func _collect_buttons(parent: Node, buttons: Array[Button]) -> void:
	for child in parent.get_children():
		if child is Button:
			buttons.append(child)
		_collect_buttons(child, buttons)

#endregion


## The words for [param key], a short name from _text_keys() or SHARED_TEXT_KEYS.
func _t(key: String) -> String:
	if _text_table.is_empty():
		_text_table = SHARED_TEXT_KEYS.merged(_text_keys(), true)
	return LocalizationManager.text(_text_table.get(key, key))
