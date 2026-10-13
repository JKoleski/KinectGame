## The Play together lobby: players join one at a time, then anyone seated
## starts the game.
##
## The screen asks for one seat at a time, always the lowest free one: "Player
## 1, raise your hand", then "Player 2, ..." up to the number of bodies the
## sensor tracks. The roster does the seating (a held raised hand, see
## [UTFKctPlayerRoster]); this screen only says whose turn it is and shows who is in.
## Two players raising together both get seats and the prompt moves past them.
## A player who leaves frees their seat after the roster's grace time, and the
## prompt goes back to that seat.
##
## Every seat has a card with the slot colour, a "P1" badge, the player's name
## and a word for its state, so no player has to tell colours apart to find
## themselves. Every prompt is also spoken (narration ids lobby_*), with
## the same words as on screen. A newer prompt cuts off an older one that has
## not finished, so the voice never lags behind the screen.
##
## Opening the screen opens a lobby session on UTFKctInputManager: multiplayer on
## for this run only and joins allowed. Start keeps the seats, Back frees them
## and puts multiplayer back the way it was. Both then emit [signal closed]; the
## screen never changes scenes, so the host decides where the players go. Run
## on its own with nothing connected (F6 in the editor), it says so in a
## warning instead of leaving Start and Back silently doing nothing.
##
## No tile sits in the top 15% of the screen, because with a mouse that strip
## is where the synthetic hand counts as raised.
class_name UTFKctPlayLobby
extends Control

## Emitted after the lobby session is closed. [param start] is true for Start
## (seats kept) and false for Back (seats freed).
signal closed(start: bool)

const ICONS := "res://addons/utfpr_kinect/ui/theme/icons/"
const HAND_ART := preload("res://addons/utfpr_kinect/assets/kenney/hand_open.svg")
const CHECK_ICON := preload("res://addons/utfpr_kinect/ui/theme/icons/gi_checkmark.png")

## The source id of the always-available mouse adapter. It tracks one body,
## so the lobby has one seat and says how the mouse raises a hand.
const MOUSE_SOURCE: StringName = UTFKctInputAdapter.SOURCE_MOUSE
## Bridge supervisor states in which the sensor is (re)starting. Turning
## multiplayer on restarts a bridge the game launched, and for a moment the
## mouse stands in for it.
const SENSOR_STARTING_STATES: Array[StringName] = [&"probing", &"starting", &"stopping"]

## One sentence per seat, because "Player 2" is placed differently in every
## language. Literal keys, so the localization test can see them.
const RAISE_KEYS: Array[String] = [
	"ui.lobby.raise_hand.p1", "ui.lobby.raise_hand.p2", "ui.lobby.raise_hand.p3",
	"ui.lobby.raise_hand.p4", "ui.lobby.raise_hand.p5", "ui.lobby.raise_hand.p6",
]
const JOINED_KEYS: Array[String] = [
	"ui.lobby.joined.p1", "ui.lobby.joined.p2", "ui.lobby.joined.p3",
	"ui.lobby.joined.p4", "ui.lobby.joined.p5", "ui.lobby.joined.p6",
]
## Narration ids, each mapped in UTFKctHost.NARRATION_KEYS to the key above.
const RAISE_AUDIO: Array[StringName] = [&"lobby_raise_p1", &"lobby_raise_p2", &"lobby_raise_p3", &"lobby_raise_p4", &"lobby_raise_p5", &"lobby_raise_p6"]
const JOINED_AUDIO: Array[StringName] = [&"lobby_joined_p1", &"lobby_joined_p2", &"lobby_joined_p3", &"lobby_joined_p4", &"lobby_joined_p5", &"lobby_joined_p6"]
const INTRO_AUDIO: StringName = &"lobby_intro"
const READY_AUDIO: StringName = &"lobby_ready"
const FULL_AUDIO: StringName = &"lobby_full"

const START_ID: StringName = &"lobby_start"
const BACK_ID: StringName = &"lobby_back"

## No dwell target above this fraction of the screen height.
const TOP_KEEP_OUT: float = 0.15
const DISABLED_ALPHA: float = 0.45
const HEADER_MIN_HEIGHT: float = 120.0

@export var title_label_path: NodePath
@export var subtitle_label_path: NodePath
@export var prompt_badge_path: NodePath
@export var prompt_label_path: NodePath
@export var hint_label_path: NodePath
@export var join_bar_path: NodePath
@export var seats_path: NodePath
@export var actions_path: NodePath

var _title: Label
var _subtitle: Label
var _prompt_badge: PanelContainer
var _prompt_label: Label
var _hint_label: Label
var _join_bar: ProgressBar
var _seats: GridContainer
var _actions: VBoxContainer

var _start_tile: UTFKctDwellTile
var _back_tile: UTFKctDwellTile
## One card per seat, in slot order.
var _cards: Array[PanelContainer] = []
## Slot index -> occupied on the last refresh, to spot new joins.
var _occupied: Array[bool] = []
var _prompt_slot: int = 0
var _waiting: bool = false
## What the voice last announced: "wait", "full" or the prompt slot as "pN".
## Empty until the first refresh, which also speaks the introduction.
var _spoken: String = ""
var _ready_spoken: bool = false
## The narration ids queued by the last announcement, in order.
var _last_spoken: Array[StringName] = []
var _leaving: bool = false

## One warning per process when closed has no listener.
static var _warned_unconnected: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if theme == null:
		theme = UTFKctSettings.ui_theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	_title = get_node_or_null(title_label_path) as Label
	_subtitle = get_node_or_null(subtitle_label_path) as Label
	_prompt_badge = get_node_or_null(prompt_badge_path) as PanelContainer
	_prompt_label = get_node_or_null(prompt_label_path) as Label
	_hint_label = get_node_or_null(hint_label_path) as Label
	_join_bar = get_node_or_null(join_bar_path) as ProgressBar
	_seats = get_node_or_null(seats_path) as GridContainer
	_actions = get_node_or_null(actions_path) as VBoxContainer

	_build_actions()
	resized.connect(_keep_top_clear)
	_keep_top_clear()
	UTFKctHost.events.locale_changed.connect(_on_locale_changed)
	UTFKctInputManager.open_lobby_session()
	refresh()


func _exit_tree() -> void:
	# Leaving by any other route (a recalibration key, a scene change from
	# code) keeps the seats, like Start does.
	if not _leaving and UTFKctInputManager.is_lobby_open():
		UTFKctInputManager.close_lobby_session(true)


func _process(_delta: float) -> void:
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back()


# --- Public ------------------------------------------------------------------


## The seat the screen is asking for, 0-based. -1 when every seat is taken.
func get_prompt_slot() -> int:
	return _prompt_slot


## True once at least one seat is taken.
func is_start_enabled() -> bool:
	return _start_tile != null and _start_tile.enabled


## True while the sensor is starting up and nobody can join yet.
func is_waiting_for_sensor() -> bool:
	return _waiting


## The localization key of the big prompt line on screen right now.
func get_prompt_key() -> String:
	if _waiting:
		return "ui.lobby.waiting_sensor"
	if _prompt_slot < 0:
		return "ui.lobby.full"
	return RAISE_KEYS[_prompt_slot]


## The narration ids of the last announcement, in the order they were queued.
func get_last_spoken() -> Array[StringName]:
	return _last_spoken.duplicate()


## Seat cards in slot order, for tests and hosts.
func get_seat_cards() -> Array[PanelContainer]:
	return _cards.duplicate()


## Re-reads the roster and redraws the screen. Runs every frame; a test can
## call it straight after stepping the roster.
func refresh() -> void:
	var roster := UTFKctInputManager.get_roster()
	if roster == null:
		return
	var count := roster.get_max_players()
	if count != _cards.size():
		_build_seats(count)

	var joined: Array[int] = []
	var first_free := -1
	for index in range(count):
		var slot := roster.get_slot(index)
		var occupied := slot != null and slot.is_occupied()
		if occupied and not _occupied[index]:
			joined.append(index)
		_occupied[index] = occupied
		if not occupied and first_free < 0:
			first_free = index
	_prompt_slot = first_free
	_waiting = _sensor_starting()

	for index in range(count):
		_update_card(index, roster.get_slot(index))
	_update_prompt(roster)
	_update_start(roster.occupied_count() >= 1)
	_narrate(joined)


# --- Building ----------------------------------------------------------------


func _build_actions() -> void:
	if _actions == null:
		return
	_start_tile = _make_tile(START_ID, UTFKctDwellTile.Kind.PRIMARY, "gi_right.png",
		"ui.lobby.start", &"PrimaryLabel")
	_start_tile.size_flags_stretch_ratio = 1.6
	_start_tile.activated.connect(_on_start)
	_actions.add_child(_start_tile)
	_back_tile = _make_tile(BACK_ID, UTFKctDwellTile.Kind.NAV, "gi_arrowLeft.png",
		"ui.lobby.back", &"NavLabel")
	_back_tile.activated.connect(_on_back)
	_actions.add_child(_back_tile)
	_update_start(false)


func _make_tile(id: StringName, kind: UTFKctDwellTile.Kind, icon_file: String,
		key: String, variation: StringName) -> UTFKctDwellTile:
	var tile := UTFKctDwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	tile.kind = kind
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(column)
	var dark := kind == UTFKctDwellTile.Kind.PRIMARY
	column.add_child(_icon_rect(load(ICONS + icon_file), 76.0,
		_color(&"text_dark" if dark else &"text_soft")))
	var title := _label("Title", UTFKctHost.text(key), variation)
	title.set_meta(&"key", key)
	column.add_child(title)
	return tile


func _build_seats(count: int) -> void:
	if _seats == null:
		return
	for card in _cards:
		_seats.remove_child(card)
		card.queue_free()
	_cards.clear()
	_occupied.resize(count)
	_seats.columns = clampi(count, 1, 3)
	for index in range(count):
		var card := _make_card(index)
		_seats.add_child(card)
		_cards.append(card)


func _make_card(index: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "Seat%d" % (index + 1)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 10)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	var badge := _badge(index, 44)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(badge)
	column.add_child(_label("Name", "", &"TileTitleLabel"))
	var row := HBoxContainer.new()
	row.name = "StateRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(row)
	var check := _icon_rect(CHECK_ICON, 34.0, _color(&"ok"))
	check.name = "Check"
	row.add_child(check)
	var state := _label("State", "", &"CaptionLabel")
	state.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(state)
	return card


## A "P1" chip on the slot colour. The text carries the identity; the colour
## only repeats it.
func _badge(index: int, font_size: int) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.name = "Badge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override(&"panel", _badge_box(index))
	var text := Label.new()
	text.name = "Text"
	text.text = _slot_label(index)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.add_theme_font_size_override(&"font_size", font_size)
	text.add_theme_color_override(&"font_color", _color(&"text_dark"))
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(text)
	return badge


func _badge_box(index: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = _slot_color(index)
	box.set_corner_radius_all(40)
	box.content_margin_left = 30.0
	box.content_margin_right = 30.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	return box


func _card_box(index: int, occupied: bool, asked: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = _color(&"background_glow")
	box.set_corner_radius_all(28)
	box.content_margin_left = 20.0
	box.content_margin_right = 20.0
	box.content_margin_top = 20.0
	box.content_margin_bottom = 20.0
	if occupied:
		box.border_color = _slot_color(index)
		box.set_border_width_all(8)
	elif asked:
		# The seat being asked for wears the same yellow as a focused tile.
		box.border_color = _color(&"accent")
		box.set_border_width_all(8)
	else:
		box.border_color = Color(_color(&"text_soft"), 0.35)
		box.set_border_width_all(3)
	return box


# --- Per frame ---------------------------------------------------------------


func _update_card(index: int, slot: UTFKctPlayerSlot) -> void:
	if index >= _cards.size():
		return
	var card := _cards[index]
	var occupied := slot != null and slot.is_occupied()
	var lost := slot != null and slot.is_lost()
	var asked := not _waiting and index == _prompt_slot
	var look := "%d%d%d" % [int(occupied), int(lost), int(asked)]
	if card.get_meta(&"look", "") != look:
		card.set_meta(&"look", look)
		card.add_theme_stylebox_override(&"panel", _card_box(index, occupied, asked))
		card.modulate.a = 1.0 if occupied or asked else 0.7
	(card.get_node(^"Column/Name") as Label).text = \
		UTFKctHost.text("ui.lobby.player_name") % (index + 1)
	var state_key := "ui.lobby.seat_free"
	if lost:
		state_key = "ui.lobby.seat_lost"
	elif occupied:
		state_key = "ui.lobby.seat_joined"
	(card.get_node(^"Column/StateRow/State") as Label).text = UTFKctHost.text(state_key)
	(card.get_node(^"Column/StateRow/Check") as CanvasItem).visible = occupied and not lost


func _update_prompt(roster: UTFKctPlayerRoster) -> void:
	if _title != null:
		_title.text = UTFKctHost.text("ui.lobby.title")
	if _subtitle != null:
		_subtitle.text = UTFKctHost.text("ui.lobby.instruction")
	if _prompt_label != null:
		_prompt_label.text = UTFKctHost.text(get_prompt_key())
	if _prompt_badge != null:
		var asking := not _waiting and _prompt_slot >= 0
		_prompt_badge.visible = asking
		if asking and int(_prompt_badge.get_meta(&"slot", -1)) != _prompt_slot:
			_prompt_badge.set_meta(&"slot", _prompt_slot)
			_prompt_badge.add_theme_stylebox_override(&"panel", _badge_box(_prompt_slot))
			(_prompt_badge.get_node(^"Text") as Label).text = _slot_label(_prompt_slot)
	if _hint_label != null:
		var hints: PackedStringArray = []
		# The roster's source, not the cursor's: while the mouse overrides a
		# sensor the mouse cannot join, so the hint would be wrong.
		if not _waiting and UTFKctInputManager.get_roster_source() == MOUSE_SOURCE:
			hints.append(UTFKctHost.text("ui.lobby.mouse_hint"))
		if not _waiting and _prompt_slot >= 0 and roster.occupied_count() >= 1:
			hints.append(UTFKctHost.text("ui.lobby.ready"))
		_hint_label.text = "\n".join(hints)
		_hint_label.visible = not hints.is_empty()
	if _join_bar != null:
		var progress := 0.0
		if not _waiting and _prompt_slot >= 0:
			for value: Variant in roster.get_join_progress().values():
				progress = maxf(progress, float(value))
		_join_bar.value = progress * 100.0
		_join_bar.modulate.a = 1.0 if progress > 0.0 else 0.0


func _update_start(enabled: bool) -> void:
	if _start_tile == null:
		return
	if _start_tile.enabled != enabled:
		_start_tile.set_enabled(enabled)
	_start_tile.modulate.a = 1.0 if enabled else DISABLED_ALPHA
	for tile: UTFKctDwellTile in [_start_tile, _back_tile]:
		if tile == null:
			continue
		var title := tile.get_node_or_null(^"Column/Title") as Label
		if title != null:
			title.text = UTFKctHost.text(str(title.get_meta(&"key", "")))


## Speaks what changed: a greeting for each new player, the Start hint once,
## then the current prompt. A newer prompt replaces anything still queued.
func _narrate(joined: Array[int]) -> void:
	var line := "wait" if _waiting else ("full" if _prompt_slot < 0 else "p%d" % _prompt_slot)
	if line == _spoken and joined.is_empty():
		return
	var first := _spoken.is_empty()
	_spoken = line
	var lines: Array[StringName] = []
	if first:
		lines.append(INTRO_AUDIO)
		# Seats kept from an earlier visit are not new; nobody is greeted twice.
		joined = []
	for index in joined:
		if index < JOINED_AUDIO.size():
			lines.append(JOINED_AUDIO[index])
	if not _waiting:
		if _prompt_slot < 0:
			lines.append(FULL_AUDIO)
		else:
			if not joined.is_empty() and not _ready_spoken:
				_ready_spoken = true
				lines.append(READY_AUDIO)
			if _prompt_slot < RAISE_AUDIO.size():
				lines.append(RAISE_AUDIO[_prompt_slot])
	_last_spoken = lines
	UTFKctHost.stop_instruction()
	for id in lines:
		UTFKctHost.play_instruction(id)


## Grows the header so the body, and with it every tile, starts below
## TOP_KEEP_OUT on a screen taller than 16:9.
func _keep_top_clear() -> void:
	var header := get_node_or_null(^"Layout/Header") as Control
	var layout := get_node_or_null(^"Layout") as BoxContainer
	if header == null or layout == null:
		return
	var gap := float(layout.get_theme_constant(&"separation"))
	var needed := ceilf(size.y * TOP_KEEP_OUT) - layout.offset_top - gap + 8.0
	header.custom_minimum_size.y = maxf(HEADER_MIN_HEIGHT, needed)


func _sensor_starting() -> bool:
	if String(UTFKctInputManager.get_active_source()).is_empty():
		return true
	var supervisor := UTFKctInputManager.get_bridge_supervisor()
	if is_instance_valid(supervisor):
		return SENSOR_STARTING_STATES.has(supervisor.get_state())
	return false


# --- Leaving -----------------------------------------------------------------


func _on_start() -> void:
	if _leaving or not is_start_enabled():
		return
	_leaving = true
	UTFKctHost.stop_instruction()
	UTFKctInputManager.close_lobby_session(true)
	_warn_if_unconnected()
	closed.emit(true)
	_leaving = false


func _on_back() -> void:
	if _leaving:
		return
	_leaving = true
	UTFKctHost.stop_instruction()
	UTFKctInputManager.close_lobby_session(false)
	_warn_if_unconnected()
	closed.emit(false)
	_leaving = false


func _warn_if_unconnected() -> void:
	if closed.get_connections().is_empty() and not _warned_unconnected:
		_warned_unconnected = true
		push_warning("UTFKctPlayLobby: nothing is connected to closed(start), so the screen stays here. "
			+ "The host connects closed and changes scene from it.")


## Every label is re-read on the next refresh anyway; doing it now means the
## switch shows in the same frame as the rest of the game's.
func _on_locale_changed(_code: String) -> void:
	if is_inside_tree():
		refresh()


# --- Helpers -----------------------------------------------------------------


func _slot_color(index: int) -> Color:
	return UTFKctPlayerSlot.COLORS[index % UTFKctPlayerSlot.COLORS.size()]


## "P1".."P6", the same tag the roster and the cursors use.
func _slot_label(index: int) -> String:
	return "P%d" % (index + 1)


func _color(name: StringName) -> Color:
	return get_theme_color(name, &"GameColors")


func _label(node_name: String, text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.theme_type_variation = variation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _icon_rect(texture: Texture2D, side: float, tint: Color) -> TextureRect:
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = texture
	icon.custom_minimum_size = Vector2(side, side)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = tint
	return icon
