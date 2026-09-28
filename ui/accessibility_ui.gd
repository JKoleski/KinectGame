## The settings, operated the same way as the game.
##
## A settings screen that needs a mouse is useless to a player who cannot use
## one, and those are the players these settings exist for. So every control on
## this screen is a dwell target the size of a gameplay target, and the panel
## can be driven end to end with one hand and no other input.
##
## The screen has three parts: a header (what this is and how to use it), a
## grid of settings grouped by purpose, and a column on the right with the
## way to the other page and the one filled action that leaves.
##
## Two-value settings flip with one hold and show both values, the current one
## filled and checked. Settings with more values open a full-screen picker of
## two to four large named choices, so the player sees every option at once
## instead of cycling blind.
##
## Choosing a specific hand is the one setting that can take the cursor away:
## if that hand is not in view, nothing moves. So a specific hand is only
## applied on trial. The player has to hold Confirm with the new hand; if that
## does not happen within HAND_TRIAL_SECONDS, the previous hand comes back.
class_name AccessibilityUI
extends Control

const PAGE_SETTINGS: int = 0
const PAGE_ACTIONS: int = 1
const PAGE_LOOK: int = 2

enum View { PAGE, PICKER, HAND_TRIAL }

## How long a newly chosen hand has to prove itself on Confirm.
const HAND_TRIAL_SECONDS: float = 10.0

const ICONS := "res://assets/ui/theme/icons/"

## Named steps, not raw numbers alone. The labels are localization keys; the
## words live in locales/<locale>.json.
const DWELL_VALUES: Array = [0.8, 1.4, 2.0, 2.6]
const DWELL_KEYS: Array = [
	&"ui.accessibility.dwell.quick",
	&"ui.accessibility.dwell.standard",
	&"ui.accessibility.dwell.slow",
	&"ui.accessibility.dwell.slowest",
]

const SWIPE_VALUES: Array = [0.18, 0.32, 0.44]
const SWIPE_KEYS: Array = [
	&"ui.accessibility.swipe.small_movement",
	&"ui.accessibility.swipe.standard",
	&"ui.accessibility.swipe.big_movement",
]

const SMOOTHING_VALUES: Array = [0.0, 0.25, 0.50, 0.75]
const SMOOTHING_KEYS: Array = [
	&"ui.accessibility.smoothing.off",
	&"ui.accessibility.smoothing.light",
	&"ui.accessibility.smoothing.medium",
	&"ui.accessibility.smoothing.heavy",
]

## Energy Slice's hand trail colours and backgrounds, in profile index order.
const TRAIL_KEYS: Array = [
	&"ui.accessibility.trail.blue",
	&"ui.accessibility.trail.orange",
	&"ui.accessibility.trail.green",
	&"ui.accessibility.trail.purple",
]
const BACKGROUND_KEYS: Array = [
	&"ui.accessibility.background.dark",
	&"ui.accessibility.background.mid",
	&"ui.accessibility.background.light",
]
const HandTrailScript := preload("res://minigames/energy_slice/hand_trail.gd")
const BACKGROUND_TEXTURES: Array[Texture2D] = [
	preload("res://assets/ui/backgrounds/leaves_dark.webp"),
	preload("res://assets/ui/backgrounds/leaves_mid.webp"),
	preload("res://assets/ui/backgrounds/leaves_light.webp"),
]

## One line under a picker's title saying what the setting changes.
const EXPLAIN_KEYS: Dictionary = {
	&"acc_dwell": &"ui.accessibility.explain.acc_dwell",
	&"acc_swipe": &"ui.accessibility.explain.acc_swipe",
	&"acc_hand": &"ui.accessibility.explain.acc_hand",
	&"acc_smoothing": &"ui.accessibility.explain.acc_smoothing",
	&"acc_lang": &"ui.accessibility.explain.acc_lang",
	&"acc_trail": &"ui.accessibility.explain.acc_trail",
	&"acc_background": &"ui.accessibility.explain.acc_background",
}

## What a toggle actually does, where its name alone does not say.
const NOTE_KEYS: Dictionary = {
	&"acc_motion": &"ui.accessibility.note.acc_motion",
	&"acc_narration": &"ui.accessibility.note.acc_narration",
}

const HAND_KEYS: Array = [
	&"ui.accessibility.hand.either",
	&"ui.accessibility.hand.left",
	&"ui.accessibility.hand.right",
]

## Tile ids double as their label keys: the words for a tile are at
## ui.accessibility.tiles.<id>. acc_lang is the exception in spirit: that key
## holds each language's own name, shown as the tile's value, so the switcher
## is findable whichever language is active. Its title is "Idioma".
##
## role: setting (opens a picker), toggle (flips on one hold), action (does
## one thing), nav (the other page), primary (leaves the screen).
const SETTING_TILES: Array = [
	{"id": &"acc_dwell", "role": &"setting", "icon": "bgi_hourglass.png"},
	{"id": &"acc_swipe", "role": &"setting", "icon": "bgi_arrow_horizontal.png"},
	{"id": &"acc_hand", "role": &"setting", "icon": "bgi_hand.png"},
	{"id": &"acc_seated", "role": &"toggle", "icon": "seat.svg"},
	{"id": &"acc_smoothing", "role": &"setting", "icon": "wave.svg"},
	{"id": &"acc_calibrate", "role": &"action", "icon": "gi_target.png"},
	{"id": &"acc_more", "role": &"nav", "icon": "gi_arrowRight.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

const ACTION_TILES: Array = [
	{"id": &"acc_lang", "role": &"setting", "icon": "globe.svg"},
	{"id": &"acc_narration", "role": &"toggle", "icon": "gi_sound_on.png"},
	{"id": &"acc_motion", "role": &"toggle", "icon": "gi_contrast.png"},
	{"id": &"acc_timers", "role": &"toggle", "icon": "bgi_timer_CW_75.png"},
	{"id": &"acc_reset", "role": &"action", "icon": "gi_return.png"},
	{"id": &"acc_look", "role": &"action", "icon": "leaf.svg"},
	{"id": &"acc_back", "role": &"nav", "icon": "gi_arrowLeft.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

## The third page: how Energy Slice looks. Reached from the Game look tile on
## the second page; its back tile returns there.
const LOOK_TILES: Array = [
	{"id": &"acc_trail", "role": &"setting", "icon": "comet.svg"},
	{"id": &"acc_background", "role": &"setting", "icon": "tiles.svg"},
	{"id": &"acc_back", "role": &"nav", "icon": "gi_arrowLeft.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

## Emitted when the player is finished. A host scene can connect this to decide
## where they go next; with nothing connected the panel returns to Energy Slice.
signal closed()

## Whether the first page offers the calibrate tile. On by default, off when
## the panel is mounted over a running activity, because recalibrating
## mid-activity leaves the game under the player's hands.
@export var allow_calibration: bool = true

@export var title_label_path: NodePath
@export var subtitle_label_path: NodePath
@export var page_label_path: NodePath
@export var icon_path: NodePath
@export var grid_path: NodePath
@export var actions_path: NodePath

var _title: Label
var _subtitle: Label
var _page_label: Label
var _icon: TextureRect
var _grid: GridContainer
var _actions: VBoxContainer

var _view: View = View.PAGE
var _page: int = PAGE_SETTINGS
var _picker_id: StringName = &""
var _tiles: Dictionary = {}

var _trial_hand: int = 0
var _trial_left: float = 0.0
var _trial_previous_auto: bool = true
var _trial_previous_hand: int = 0
var _trial_bar: ProgressBar
var _trial_label: Label


## A distance drawn to scale, so "small movement" and "big movement" can be
## compared at a glance instead of read.
class DistanceArrow:
	extends Control
	var fraction: float = 0.5

	func _draw() -> void:
		var colour := get_theme_color(&"text", &"GameColors")
		var length := lerpf(size.x * 0.3, size.x, fraction)
		var left := Vector2((size.x - length) * 0.5, size.y * 0.5)
		var right := left + Vector2(length, 0.0)
		draw_line(left, right, colour, 8.0, true)
		draw_colored_polygon(PackedVector2Array([
			right + Vector2(14, 0), right + Vector2(-12, -20), right + Vector2(-12, 20),
		]), colour)
		draw_circle(left, 9.0, colour)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	_title = get_node_or_null(title_label_path) as Label
	_subtitle = get_node_or_null(subtitle_label_path) as Label
	_page_label = get_node_or_null(page_label_path) as Label
	_icon = get_node_or_null(icon_path) as TextureRect
	_grid = get_node_or_null(grid_path) as GridContainer
	_actions = get_node_or_null(actions_path) as VBoxContainer

	# The profile is the truth; the audio layer follows it. Doing this on entry
	# means a profile loaded from disk and a narration switch cannot disagree.
	AudioManager.set_narration_enabled(_profile().voice_instructions)

	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	# Every label on this panel comes from the locale tables, so a language
	# switch re-renders whatever is on screen.
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	_show_page(PAGE_SETTINGS)


func _exit_tree() -> void:
	# Leaving mid-trial must never strand the player on an unconfirmed hand.
	if _view == View.HAND_TRIAL:
		_revert_hand_trial()


func _process(delta: float) -> void:
	if _view != View.HAND_TRIAL:
		return
	# Runs whether or not any hand is tracked: an untracked hand is exactly
	# the case the countdown exists for.
	_trial_left = maxf(0.0, _trial_left - delta)
	_update_trial_countdown()
	if _trial_left <= 0.0:
		_end_hand_trial(false)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _view == View.HAND_TRIAL:
		_end_hand_trial(false)
	elif _view == View.PICKER:
		_show_page(_page)
	else:
		return
	get_viewport().set_input_as_handled()


# --- Views -------------------------------------------------------------------


func _show_page(page: int) -> void:
	_view = View.PAGE
	_page = page
	_picker_id = &""
	_render()


func _open_picker(id: StringName) -> void:
	_view = View.PICKER
	_picker_id = id
	_render()


func get_page() -> int:
	return _page


func get_view() -> View:
	return _view


func is_hand_trial_active() -> bool:
	return _view == View.HAND_TRIAL


## The tile ids currently on screen, in order. A test or a host scene can check
## the panel without walking the node tree.
func get_visible_target_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	if _view == View.PAGE:
		for entry: Dictionary in _page_entries():
			ids.append(entry["id"] as StringName)
		return ids
	for id: Variant in _tiles:
		ids.append(id as StringName)
	return ids


func _page_entries() -> Array:
	var entries: Array = []
	var source: Array = SETTING_TILES
	if _page == PAGE_ACTIONS:
		source = ACTION_TILES
	elif _page == PAGE_LOOK:
		source = LOOK_TILES
	for entry: Dictionary in source:
		if (entry["id"] as StringName) == &"acc_calibrate" and not allow_calibration:
			continue
		entries.append(entry)
	return entries


func _render() -> void:
	if _grid == null or _actions == null:
		return
	for container: Node in [_grid, _actions]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	_tiles.clear()
	_trial_bar = null
	_trial_label = null

	match _view:
		View.PAGE:
			_render_page()
		View.PICKER:
			_render_picker()
		View.HAND_TRIAL:
			_render_hand_trial()


func _render_page() -> void:
	_set_header(
		"gi_gear.png",
		LocalizationManager.text(&"ui.accessibility.title"),
		LocalizationManager.text(&"ui.accessibility.instruction"),
		LocalizationManager.text(
			[&"ui.accessibility.subtitle_settings", &"ui.accessibility.subtitle_actions",
				&"ui.accessibility.subtitle_look"][clampi(_page, 0, 2)]
		)
	)
	_grid.columns = 2 if _page == PAGE_LOOK else 3
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for entry: Dictionary in _page_entries():
		var role := entry["role"] as StringName
		var tile := _make_tile(entry)
		if role == &"nav" or role == &"primary":
			_actions.add_child(tile)
		else:
			_grid.add_child(tile)
	_refresh_values()


func _set_header(icon_file: String, title: String, subtitle: String, page: String) -> void:
	if _icon != null:
		_icon.texture = load(ICONS + icon_file)
	if _title != null:
		_title.text = title
	if _subtitle != null:
		_subtitle.text = subtitle
	if _page_label != null:
		_page_label.text = page
		_page_label.visible = not page.is_empty()


# --- Page tiles --------------------------------------------------------------


func _tile_title(id: StringName) -> String:
	if id == &"acc_lang":
		return LocalizationManager.text(&"ui.accessibility.language")
	if id == &"acc_back" and _page == PAGE_LOOK:
		# Back from the look page names the page it returns to.
		return LocalizationManager.text(&"ui.accessibility.tiles.acc_more")
	var key := "ui.accessibility.tiles.%s" % String(id)
	# A tile with no entry in the locale files falls back to its own id rather
	# than an empty title.
	return LocalizationManager.text(key) if LocalizationManager.has(key) else String(id)


func _make_tile(entry: Dictionary) -> DwellTile:
	var id := entry["id"] as StringName
	var role := entry["role"] as StringName

	var tile := _new_tile(id, role)
	tile.activated.connect(_on_tile_activated.bind(id))
	var column := tile.get_node(^"Column") as VBoxContainer

	var dark := role == &"primary"
	column.add_child(_icon_rect(ICONS + String(entry["icon"]), 76.0, dark))

	var title := _label("Title", _tile_title(id), &"TileTitleLabel")
	if role == &"action" or role == &"nav":
		title.theme_type_variation = &"NavLabel"
	elif role == &"primary":
		title.theme_type_variation = &"PrimaryLabel"
	column.add_child(title)

	match role:
		&"setting":
			column.add_child(_label("Value", "", &"TileValueLabel"))
			var detail := _label("Detail", "", &"CaptionLabel")
			detail.visible = false
			column.add_child(detail)
		&"toggle":
			if NOTE_KEYS.has(id):
				column.add_child(_label("Note", LocalizationManager.text(NOTE_KEYS[id]), &"CaptionLabel"))
			var options := HFlowContainer.new()
			options.name = "Options"
			options.alignment = FlowContainer.ALIGNMENT_CENTER
			options.add_theme_constant_override(&"h_separation", 12)
			options.add_theme_constant_override(&"v_separation", 10)
			options.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.add_child(options)
			var keys := _toggle_keys(id)
			options.add_child(_chip("On", LocalizationManager.text(keys[0])))
			options.add_child(_chip("Off", LocalizationManager.text(keys[1])))
		&"nav":
			column.add_child(_label(
				"Caption",
				LocalizationManager.text(
					&"ui.accessibility.nav_next" if id == &"acc_more" else &"ui.accessibility.nav_previous"
				),
				&"CaptionLabel"
			))
	return tile


## An empty tile of the right kind with a centred column, named Tile_<id> so
## tests and hosts can find it.
func _new_tile(id: StringName, role: StringName) -> DwellTile:
	var tile := DwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	match role:
		&"nav":
			tile.kind = DwellTile.Kind.NAV
		&"primary":
			tile.kind = DwellTile.Kind.PRIMARY
		&"choice":
			tile.kind = DwellTile.Kind.CHOICE
		_:
			tile.kind = DwellTile.Kind.SETTING
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(column)
	_tiles[id] = tile
	return tile


func _label(node_name: String, text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.theme_type_variation = variation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _icon_rect(path: String, side: float, dark: bool = false) -> TextureRect:
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = load(path)
	icon.custom_minimum_size = Vector2(side, side)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = get_theme_color(&"text_dark" if dark else &"text_soft", &"GameColors")
	return icon


func _chip(node_name: String, text: String) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.name = node_name
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	var check := TextureRect.new()
	check.name = "Check"
	check.texture = load(ICONS + "gi_checkmark.png")
	check.custom_minimum_size = Vector2(28, 28)
	check.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	check.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check.modulate = get_theme_color(&"text_dark", &"GameColors")
	check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(check)
	var label := _label("Text", text, &"ChipOffLabel")
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(label)
	return chip


func _set_chip(chip: PanelContainer, active: bool) -> void:
	chip.theme_type_variation = &"ChipOn" if active else &"ChipOff"
	(chip.get_node(^"Row/Check") as CanvasItem).visible = active
	(chip.get_node(^"Row/Text") as Label).theme_type_variation = &"ChipOnLabel" if active else &"ChipOffLabel"


# --- Values ------------------------------------------------------------------


func _profile() -> AccessibilityProfile:
	return AccessibilityManager.get_profile()


func _refresh_values() -> void:
	if _view != View.PAGE:
		return
	for id: Variant in _tiles:
		var tile := _tiles[id] as DwellTile
		var value := tile.get_node_or_null(^"Column/Value") as Label
		if value != null:
			var state := _state_for(id as StringName)
			value.text = str(state["label"])
			var detail := tile.get_node_or_null(^"Column/Detail") as Label
			if detail != null:
				detail.text = str(state.get("detail", ""))
				detail.visible = not detail.text.is_empty()
		var options := tile.get_node_or_null(^"Column/Options")
		if options != null:
			var on := bool(_state_for(id as StringName)["index"] == 1)
			_set_chip(options.get_node(^"On") as PanelContainer, on)
			_set_chip(options.get_node(^"Off") as PanelContainer, not on)


## The current label, its place in the list and how long the list is, for one
## setting. Kept in one function so the tile and the picker can never disagree
## about what the options are.
func _state_for(id: StringName) -> Dictionary:
	var profile := _profile()
	match id:
		&"acc_dwell":
			var index := _nearest(DWELL_VALUES, profile.dwell_duration)
			return {
				"label": LocalizationManager.text(DWELL_KEYS[index]),
				"detail": _seconds(float(DWELL_VALUES[index])),
				"index": index, "count": DWELL_VALUES.size(),
			}
		&"acc_swipe":
			var index := _nearest(SWIPE_VALUES, profile.swipe_threshold)
			return {"label": LocalizationManager.text(SWIPE_KEYS[index]), "index": index, "count": SWIPE_VALUES.size()}
		&"acc_smoothing":
			var index := _nearest(SMOOTHING_VALUES, profile.input_smoothing)
			return {"label": LocalizationManager.text(SMOOTHING_KEYS[index]), "index": index, "count": SMOOTHING_VALUES.size()}
		&"acc_hand":
			var index := _hand_index()
			return {"label": LocalizationManager.text(HAND_KEYS[index]), "index": index, "count": HAND_KEYS.size()}
		&"acc_seated":
			return _toggle_state(id, profile.seated_mode)
		&"acc_motion":
			return _toggle_state(id, profile.reduced_motion)
		&"acc_narration":
			return _toggle_state(id, profile.voice_instructions)
		&"acc_timers":
			return _toggle_state(id, profile.timers_enabled)
		&"acc_trail":
			var index := clampi(profile.trail_style, 0, TRAIL_KEYS.size() - 1)
			return {"label": LocalizationManager.text(TRAIL_KEYS[index]), "index": index, "count": TRAIL_KEYS.size()}
		&"acc_background":
			var index := clampi(profile.background_style, 0, BACKGROUND_KEYS.size() - 1)
			return {"label": LocalizationManager.text(BACKGROUND_KEYS[index]), "index": index, "count": BACKGROUND_KEYS.size()}
		&"acc_lang":
			var locales := LocalizationManager.get_available_locales()
			var locale_index := locales.find(LocalizationManager.get_locale())
			return {
				"label": LocalizationManager.text(&"ui.accessibility.tiles.acc_lang"),
				"index": maxi(locale_index, 0),
				"count": locales.size(),
			}
	return {"label": "", "index": 0, "count": 1}


## The words for a toggle's true and false values.
func _toggle_keys(id: StringName) -> Array:
	if id == &"acc_seated":
		return [&"ui.accessibility.sitting_down", &"ui.accessibility.standing_up"]
	return [&"ui.accessibility.on", &"ui.accessibility.off"]


func _toggle_state(id: StringName, value: bool) -> Dictionary:
	var keys := _toggle_keys(id)
	return {
		"label": LocalizationManager.text(keys[0] if value else keys[1]),
		"index": 1 if value else 0,
		"count": 2,
	}


## "1,4 s" in pt-br and de, "1.4 s" in English.
func _seconds(value: float) -> String:
	var number := ("%.1f" % value).replace(".", LocalizationManager.text(&"ui.accessibility.decimal"))
	return LocalizationManager.text(&"ui.accessibility.seconds") % number


func _hand_index() -> int:
	var profile := _profile()
	if profile.auto_hand:
		return 0
	return 1 if profile.preferred_hand == GenericJoint.Id.HAND_LEFT else 2


## Index of the closest option to a value already in the profile. The profile
## can hold anything a previous build or a device default put there, so the
## nearest step is the honest answer rather than a failed lookup.
func _nearest(values: Array, current: float) -> int:
	var best := 0
	var best_distance := INF
	for i in values.size():
		var distance := absf(float(values[i]) - current)
		if distance < best_distance:
			best_distance = distance
			best = i
	return best


# --- Pickers -----------------------------------------------------------------


func _picker_icon(id: StringName) -> String:
	for source: Array in [SETTING_TILES, ACTION_TILES, LOOK_TILES]:
		for entry: Dictionary in source:
			if entry["id"] == id:
				return String(entry["icon"])
	return "gi_gear.png"


## Every choice for one setting, as {name, detail}. Order matches the value
## arrays, so the choice index is the value index.
func _choices_for(id: StringName) -> Array:
	var choices: Array = []
	match id:
		&"acc_dwell":
			for i in DWELL_VALUES.size():
				choices.append({"name": LocalizationManager.text(DWELL_KEYS[i]), "detail": _seconds(float(DWELL_VALUES[i]))})
		&"acc_swipe":
			for i in SWIPE_VALUES.size():
				choices.append({"name": LocalizationManager.text(SWIPE_KEYS[i]), "distance": float(i) / float(SWIPE_VALUES.size() - 1)})
		&"acc_smoothing":
			for key: StringName in SMOOTHING_KEYS:
				choices.append({"name": LocalizationManager.text(key)})
		&"acc_hand":
			for i in HAND_KEYS.size():
				choices.append({"name": LocalizationManager.text(HAND_KEYS[i]), "hand": i})
		&"acc_trail":
			for i in TRAIL_KEYS.size():
				choices.append({"name": LocalizationManager.text(TRAIL_KEYS[i]), "trail": i})
		&"acc_background":
			for i in BACKGROUND_KEYS.size():
				choices.append({"name": LocalizationManager.text(BACKGROUND_KEYS[i]), "background": i})
		&"acc_lang":
			# Each language in its own words, read from its own table, so a
			# player lost in the wrong language can still find theirs.
			var tables: Dictionary = LocalizationManager.get("_tables")
			for code: String in LocalizationManager.get_available_locales():
				var table: Dictionary = tables.get(code, {})
				choices.append({
					"name": str(table.get("ui.accessibility.tiles.acc_lang", code)),
					"detail": _short_code(code),
				})
	return choices


static func choice_id(setting: StringName, index: int) -> StringName:
	return StringName("%s_choice_%d" % [String(setting), index])


func _render_picker() -> void:
	var id := _picker_id
	_set_header(
		_picker_icon(id),
		_tile_title(id),
		LocalizationManager.text(EXPLAIN_KEYS.get(id, &"ui.accessibility.instruction")),
		""
	)
	var choices := _choices_for(id)
	var current := int(_state_for(id)["index"])
	_grid.columns = 2 if choices.size() == 4 else choices.size()
	_grid.size_flags_vertical = (
		Control.SIZE_EXPAND_FILL if choices.size() == 4
		else Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	)

	for i in choices.size():
		var choice: Dictionary = choices[i]
		var tile_id := choice_id(id, i)
		var tile := _new_tile(tile_id, &"choice")
		tile.custom_minimum_size = Vector2(0.0, 360.0)
		tile.selected = i == current
		tile.activated.connect(_on_choice_activated.bind(id, i))
		var column := tile.get_node(^"Column") as VBoxContainer

		if choice.has("distance"):
			var arrow := DistanceArrow.new()
			arrow.name = "Visual"
			arrow.fraction = float(choice["distance"])
			arrow.custom_minimum_size = Vector2(300, 64)
			arrow.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.add_child(arrow)
		elif choice.has("hand"):
			column.add_child(_hand_visual(int(choice["hand"])))
		elif choice.has("trail"):
			column.add_child(_trail_visual(int(choice["trail"])))
		elif choice.has("background"):
			column.add_child(_background_visual(int(choice["background"])))
		elif id == &"acc_dwell":
			column.add_child(_icon_rect(ICONS + "bgi_hourglass.png", 64.0))

		column.add_child(_label("Name", str(choice["name"]), &"TileValueLabel"))
		if choice.has("detail"):
			column.add_child(_label("Detail", str(choice["detail"]), &"CaptionLabel"))
		var marker := _label("Current", LocalizationManager.text(&"ui.accessibility.current"), &"AccentLabel")
		marker.visible = tile.selected
		column.add_child(marker)
		_grid.add_child(tile)

	_actions.add_child(_back_tile(&"acc_picker_back", &"ui.accessibility.back"))


## A nav tile alone in the action column: one row tall and centred beside the
## choices, rather than a full-height strip along the screen edge where a
## resting arm might drift onto it.
func _lone_nav_tile(id: StringName) -> DwellTile:
	var tile := _new_tile(id, &"nav")
	tile.custom_minimum_size = Vector2(0.0, 380.0)
	tile.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	return tile


## Either hand shows both hands; left is the right-hand art mirrored.
func _hand_visual(hand: int) -> Control:
	var row := HBoxContainer.new()
	row.name = "Visual"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sides: Array = [true, false] if hand == 0 else [hand == 1]
	for mirrored: bool in sides:
		var icon := _icon_rect(ICONS + "bgi_hand.png", 80.0)
		icon.flip_h = mirrored
		row.add_child(icon)
	return row


## A still comet in the trail's colours: a tapering streak into a bright head.
func _trail_visual(style: int) -> Control:
	var swatch := TrailSwatch.new()
	swatch.name = "Visual"
	swatch.palette = HandTrailScript.STYLES[clampi(style, 0, HandTrailScript.STYLES.size() - 1)]
	swatch.custom_minimum_size = Vector2(300, 80)
	swatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return swatch


## A crop of the background tile itself, framed so it reads as a sample.
func _background_visual(index: int) -> Control:
	var sample := TextureRect.new()
	sample.name = "Visual"
	sample.texture = BACKGROUND_TEXTURES[clampi(index, 0, BACKGROUND_TEXTURES.size() - 1)]
	sample.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sample.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	sample.custom_minimum_size = Vector2(220, 150)
	sample.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sample


func _back_tile(id: StringName, key: StringName) -> DwellTile:
	var tile := _lone_nav_tile(id)
	var column := tile.get_node(^"Column") as VBoxContainer
	column.add_child(_icon_rect(ICONS + "gi_arrowLeft.png", 76.0))
	var title := _label("Title", LocalizationManager.text(key), &"NavLabel")
	column.add_child(title)
	tile.activated.connect(_on_tile_activated.bind(id))
	return tile


func _on_choice_activated(id: StringName, index: int) -> void:
	var profile := _profile()
	match id:
		&"acc_dwell":
			profile.dwell_duration = float(DWELL_VALUES[index])
			AccessibilityManager.set_profile(profile)
		&"acc_swipe":
			profile.swipe_threshold = float(SWIPE_VALUES[index])
			AccessibilityManager.set_profile(profile)
		&"acc_smoothing":
			# Goes through the manager rather than the field, so a sensor
			# plugged in later cannot quietly overwrite what the player chose.
			AccessibilityManager.set_player_smoothing(float(SMOOTHING_VALUES[index]))
		&"acc_trail":
			profile.trail_style = clampi(index, 0, TRAIL_KEYS.size() - 1)
			AccessibilityManager.set_profile(profile)
		&"acc_background":
			profile.background_style = clampi(index, 0, BACKGROUND_KEYS.size() - 1)
			AccessibilityManager.set_profile(profile)
		&"acc_hand":
			if index != 0 and index != _hand_index():
				_begin_hand_trial(index)
				return
			if index == 0:
				profile.auto_hand = true
				AccessibilityManager.set_profile(profile)
		&"acc_lang":
			var locales := LocalizationManager.get_available_locales()
			_persist()
			_view = View.PAGE
			if index < locales.size() and locales[index] != LocalizationManager.get_locale():
				# set_locale persists and emits locale_changed, whose handler
				# renders the page in the new language.
				LocalizationManager.set_locale(locales[index])
			else:
				_render()
			return
	_persist()
	_show_page(_page)


# --- Hand trial --------------------------------------------------------------


## Applies the chosen hand for real, so the cursor follows it, but does not
## save it. Only a hold on Confirm, which the new hand has to reach, saves it.
func _begin_hand_trial(index: int) -> void:
	var profile := _profile()
	if _view != View.HAND_TRIAL:
		_trial_previous_auto = profile.auto_hand
		_trial_previous_hand = profile.preferred_hand
	_trial_hand = GenericJoint.Id.HAND_LEFT if index == 1 else GenericJoint.Id.HAND_RIGHT
	_trial_left = HAND_TRIAL_SECONDS
	_view = View.HAND_TRIAL
	_picker_id = &"acc_hand"
	profile.auto_hand = false
	profile.preferred_hand = _trial_hand
	AccessibilityManager.set_profile(profile)
	_render()


func _end_hand_trial(confirmed: bool) -> void:
	if _view != View.HAND_TRIAL:
		return
	if confirmed:
		_persist()
	else:
		_revert_hand_trial()
	_show_page(_page)


func _revert_hand_trial() -> void:
	var profile := _profile()
	profile.auto_hand = _trial_previous_auto
	profile.preferred_hand = _trial_previous_hand
	_view = View.PAGE
	AccessibilityManager.set_profile(profile)


func get_hand_trial_seconds_left() -> float:
	return _trial_left if _view == View.HAND_TRIAL else 0.0


func _render_hand_trial() -> void:
	var left := _trial_hand == GenericJoint.Id.HAND_LEFT
	_set_header(
		"bgi_hand.png",
		_tile_title(&"acc_hand"),
		LocalizationManager.text(&"ui.accessibility.hand_trial.left" if left else &"ui.accessibility.hand_trial.right"),
		""
	)
	_grid.columns = 2
	_grid.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER

	# The countdown card. Not a target: it only says how long is left.
	var card := PanelContainer.new()
	card.name = "TrialCard"
	card.theme_type_variation = &"Card"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 20)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.add_child(_hand_visual(1 if left else 2))
	column.add_child(_label("Hand", LocalizationManager.text(HAND_KEYS[1 if left else 2]), &"TileValueLabel"))
	_trial_bar = ProgressBar.new()
	_trial_bar.name = "TrialBar"
	_trial_bar.theme_type_variation = &"DwellBar"
	_trial_bar.show_percentage = false
	_trial_bar.max_value = HAND_TRIAL_SECONDS
	_trial_bar.custom_minimum_size = Vector2(0, 18)
	_trial_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_trial_bar)
	_trial_label = _label("Timeout", "", &"CaptionLabel")
	column.add_child(_trial_label)
	_grid.add_child(card)

	var confirm := _new_tile(&"acc_hand_confirm", &"primary")
	confirm.custom_minimum_size = Vector2(0.0, 380.0)
	var confirm_column := confirm.get_node(^"Column") as VBoxContainer
	confirm_column.add_child(_icon_rect(ICONS + "gi_checkmark.png", 88.0, true))
	confirm_column.add_child(_label("Title", LocalizationManager.text(&"ui.accessibility.hand_trial.confirm"), &"PrimaryLabel"))
	confirm.activated.connect(_on_tile_activated.bind(&"acc_hand_confirm"))
	_grid.add_child(confirm)

	var cancel := _lone_nav_tile(&"acc_hand_cancel")
	var cancel_column := cancel.get_node(^"Column") as VBoxContainer
	cancel_column.add_child(_icon_rect(ICONS + "gi_cross.png", 76.0))
	cancel_column.add_child(_label("Title", LocalizationManager.text(&"ui.accessibility.hand_trial.cancel"), &"NavLabel"))
	cancel.activated.connect(_on_tile_activated.bind(&"acc_hand_cancel"))
	_actions.add_child(cancel)
	_update_trial_countdown()


func _update_trial_countdown() -> void:
	if _trial_bar != null:
		_trial_bar.value = _trial_left
	if _trial_label != null:
		_trial_label.text = LocalizationManager.text(&"ui.accessibility.hand_trial.timeout") % ceili(_trial_left)


# --- Activation --------------------------------------------------------------


func _on_tile_activated(id: StringName) -> void:
	match id:
		&"acc_more":
			_show_page(PAGE_ACTIONS)
		&"acc_back":
			_show_page(PAGE_ACTIONS if _page == PAGE_LOOK else PAGE_SETTINGS)
		&"acc_look":
			_show_page(PAGE_LOOK)
		&"acc_picker_back":
			_show_page(_page)
		&"acc_hand_confirm":
			_end_hand_trial(true)
		&"acc_hand_cancel":
			_end_hand_trial(false)
		&"acc_dwell", &"acc_swipe", &"acc_smoothing", &"acc_hand", &"acc_lang", \
				&"acc_trail", &"acc_background":
			_open_picker(id)
		&"acc_calibrate":
			# Calibration saves the profile itself when it finishes, so the
			# panel does not need to write anything on the way out.
			SceneManager.open_calibration()
		&"acc_done":
			_close()
		&"acc_reset":
			_reset_to_defaults()
		_:
			_toggle_setting(id)
			_persist()
			_refresh_values()


func _toggle_setting(id: StringName) -> void:
	var profile := _profile()
	match id:
		&"acc_seated":
			profile.seated_mode = not profile.seated_mode
		&"acc_motion":
			profile.reduced_motion = not profile.reduced_motion
		&"acc_narration":
			profile.voice_instructions = not profile.voice_instructions
			AudioManager.set_narration_enabled(profile.voice_instructions)
		&"acc_timers":
			profile.timers_enabled = not profile.timers_enabled
		_:
			return
	AccessibilityManager.set_profile(profile)


## "en" -> "EN", "pt-br" -> "PT": the language part of the locale code,
## uppercased, never the raw regional code.
static func _short_code(code: String) -> String:
	var separator := code.find("-")
	if separator >= 0:
		code = code.substr(0, separator)
	return code.to_upper()


## Comfort settings go back to standard. The calibrated reach does not, because
## the player demonstrated that with their own body and throwing it away would
## quietly make the cursor wrong for them. Undoing it has its own tile.
func _reset_to_defaults() -> void:
	var current := _profile()
	var fresh := AccessibilityProfile.new()
	fresh.left_limit = current.left_limit
	fresh.right_limit = current.right_limit
	fresh.down_limit = current.down_limit
	fresh.up_limit = current.up_limit

	AccessibilityManager.set_profile(fresh)
	AudioManager.set_narration_enabled(fresh.voice_instructions)
	_persist()
	_show_page(PAGE_SETTINGS)


func _persist() -> void:
	SaveManager.save_profile(_profile())


func _on_profile_changed(_profile_value: AccessibilityProfile) -> void:
	_refresh_values()


## The panel's one locale_changed consumer. set_locale does the persisting;
## this re-renders whatever view is showing.
func _on_locale_changed(_code: String) -> void:
	_render()


func _close() -> void:
	_persist()
	# A host scene that connected to `closed` decides where the player goes.
	# With nobody listening the panel would be a dead end, so it falls back to
	# Energy Slice rather than leaving the player stuck on a settings screen.
	var listened := not closed.get_connections().is_empty()
	closed.emit()
	if not listened:
		SceneManager.open_energy_slice()


## The picker's picture of one trail style: a streak that tapers and fades
## toward the left into a white-hot head on the right.
class TrailSwatch extends Control:
	var palette: Dictionary = {}

	func _draw() -> void:
		if palette.is_empty():
			return
		var edge: Color = palette["edge"]
		var core: Color = palette["core"]
		var glow: Color = palette["glow"]
		var mid := size.y * 0.5
		var head := Vector2(size.x - mid, mid)
		var steps := 72
		for i in steps:
			var t := float(i) / float(steps - 1)
			var x := lerpf(8.0, head.x, t)
			var width := lerpf(2.0, size.y * 0.34, t)
			draw_circle(Vector2(x, mid), width * 0.5, Color(edge, 0.12 + 0.75 * t * t))
		draw_circle(head, size.y * 0.42, Color(glow, 0.35))
		draw_circle(head, size.y * 0.26, edge)
		draw_circle(head, size.y * 0.15, core)
