## The settings, operated the same way as the game.
##
## A settings screen that needs a mouse is useless to a player who cannot use
## one, and those are the players these settings exist for. So every control on
## this screen is a dwell target the size of a gameplay target, and the panel
## can be driven end to end with one hand and no other input.
##
## The screen has three parts: a header (what this is and how to use it), a
## grid of settings grouped by purpose, and a column on the right with the
## way to the next or previous page and the one filled action that leaves.
##
## Two-value settings flip with one hold and show both values, the current one
## filled and checked. Settings with more values open a full-screen picker of
## two to four large named choices, so the player sees every option at once
## instead of cycling blind.
##
## There is no "hand to play with" setting. Both hands always have their own
## cursor and either can operate every tile, so no choice here can take the
## cursor away from the player.
##
## The module owns two pages: movement and selection, then motion and reset.
## A host adds its own tiles to either page with [method add_tile] and its own
## pages with [method add_page]; see the host tile format above add_tile.
class_name UTFKctAccessibilityUI
extends Control

const PAGE_SETTINGS: int = 0
const PAGE_ACTIONS: int = 1
## The first page index add_page hands out.
const FIRST_HOST_PAGE: int = 2

enum View { PAGE, PICKER }

const ICONS := "res://addons/utfpr_kinect/ui/theme/icons/"
const HAND_ICON := "res://addons/utfpr_kinect/assets/kenney/hand_open.svg"

## Named steps, not raw numbers alone. The labels are localization keys; the
## words live in addons/utfpr_kinect/locales/<locale>.json.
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

## One line under a picker's title saying what the setting changes.
const EXPLAIN_KEYS: Dictionary = {
	&"acc_dwell": &"ui.accessibility.explain.acc_dwell",
	&"acc_swipe": &"ui.accessibility.explain.acc_swipe",
	&"acc_smoothing": &"ui.accessibility.explain.acc_smoothing",
}

## What a toggle actually does, where its name alone does not say.
const NOTE_KEYS: Dictionary = {
	&"acc_motion": &"ui.accessibility.note.acc_motion",
	&"acc_cursors": &"ui.accessibility.note.acc_cursors",
}

## Tile ids double as their label keys: the words for a tile are at
## ui.accessibility.tiles.<id>.
##
## role: setting (opens a picker), toggle (flips on one hold), action (does
## one thing), nav (the next or previous page), primary (leaves the screen).
const SETTING_TILES: Array = [
	{"id": &"acc_dwell", "role": &"setting", "icon": "bgi_hourglass.png"},
	{"id": &"acc_swipe", "role": &"setting", "icon": "bgi_arrow_horizontal.png"},
	{"id": &"acc_seated", "role": &"toggle", "icon": "seat.svg"},
	{"id": &"acc_smoothing", "role": &"setting", "icon": "wave.svg"},
	{"id": &"acc_calibrate", "role": &"action", "icon": "gi_target.png"},
	# Group play: one cursor per player or both hands each. Only on screen
	# while multiplayer is on; saved beside the other multiplayer settings.
	{"id": &"acc_cursors", "role": &"toggle", "icon": HAND_ICON},
	{"id": &"acc_more", "role": &"nav", "icon": "gi_arrowRight.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

const ACTION_TILES: Array = [
	{"id": &"acc_motion", "role": &"toggle", "icon": "gi_contrast.png"},
	{"id": &"acc_reset", "role": &"action", "icon": "gi_return.png"},
	{"id": &"acc_back", "role": &"nav", "icon": "gi_arrowLeft.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

## The way out of every host page: back to the page that opened it, and done.
const HOST_PAGE_NAV_TILES: Array = [
	{"id": &"acc_back", "role": &"nav", "icon": "gi_arrowLeft.png"},
	{"id": &"acc_done", "role": &"primary", "icon": "gi_right.png"},
]

## Emitted when the player is finished. The panel never changes scenes; the
## host scene decides where the player goes next.
signal closed()
## Emitted when the player picks the calibrate tile. The host opens its
## calibration screen.
signal calibration_requested()
## Emitted by the reset tile after the module profile is back to defaults. A
## host resets its own settings here.
signal defaults_restored()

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

## Host tiles by id, and where they go: [{page, position, entry}] in add order.
var _host_entries: Dictionary = {}
var _host_slots: Array[Dictionary] = []
## Host pages, from FIRST_HOST_PAGE on: {subtitle_key, columns, parent}.
var _host_pages: Array[Dictionary] = []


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
	if theme == null:
		theme = UTFKctSettings.ui_theme()

	UTFKctAccessibilityManager.profile_changed.connect(_on_profile_changed)
	# Every label on this panel comes from the locale tables, so a language
	# switch re-renders whatever is on screen.
	UTFKctHost.events.locale_changed.connect(_on_locale_changed)
	# The cursor tile comes and goes with multiplayer.
	UTFKctInputManager.multiplayer_changed.connect(_on_group_play_changed)
	UTFKctInputManager.cursor_mode_changed.connect(_on_group_play_changed)
	_show_page(PAGE_SETTINGS)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _view == View.PICKER:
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


## Module pages plus host pages.
func get_page_count() -> int:
	return FIRST_HOST_PAGE + _host_pages.size()


# --- Host pages and tiles ----------------------------------------------------


## Adds a page and returns its index. [param subtitle_key] names it in the
## header cue ("Game look · 3 of 3") and on the back tile of any page it
## opens. The page gets back and done tiles of its own; open it with a host
## action tile whose entry has "opens_page" set to the returned index.
func add_page(subtitle_key: StringName, columns: int = 3) -> int:
	_host_pages.append({"subtitle_key": subtitle_key, "columns": maxi(1, columns), "parent": PAGE_ACTIONS})
	return FIRST_HOST_PAGE + _host_pages.size() - 1


## Adds a host tile to [param page] at grid [param position] (-1 for the end,
## before the page's back and done tiles). [param entry] keys:
##
##   id           StringName, unique. The tile node is Tile_<id>.
##   role         &"setting" (opens a picker), &"toggle" or &"action".
##   icon         full res:// path of the tile icon.
##   title_key    optional, default ui.accessibility.tiles.<id>.
##   note_key     optional line under a toggle's title.
##   explain_key  optional line under a picker's title.
##   toggle_keys  optional [on_key, off_key], default On and Off.
##   value        toggle: Callable() -> bool.
##   toggle       toggle: Callable() that flips and saves the value.
##   state        setting: Callable() -> {label, index, detail?}.
##   choices      setting: Callable() -> Array of {name, detail?, visual?}.
##                visual is a Control drawn above the name.
##   choose       setting: Callable(index) that applies and saves a choice.
##   activate     action: Callable().
##   opens_page   action: a page index from add_page, instead of activate.
func add_tile(page: int, entry: Dictionary, position: int = -1) -> void:
	var id := entry.get("id", &"") as StringName
	if String(id).is_empty() or page < 0 or page >= get_page_count():
		push_warning("UTFKctAccessibilityUI: host tile needs an id and an existing page.")
		return
	_host_entries[id] = entry
	_host_slots.append({"page": page, "position": position, "entry": entry})
	if entry.has("opens_page"):
		var target := int(entry["opens_page"]) - FIRST_HOST_PAGE
		if target >= 0 and target < _host_pages.size():
			_host_pages[target]["parent"] = page
	if is_inside_tree() and _view == View.PAGE:
		_render()


func _is_host_page(page: int) -> bool:
	return page >= FIRST_HOST_PAGE and page < get_page_count()


func _host_page(page: int) -> Dictionary:
	return _host_pages[page - FIRST_HOST_PAGE] if _is_host_page(page) else {}


func get_view() -> View:
	return _view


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


## The grid tiles first, then the nav and primary tiles of the right column.
func _page_entries() -> Array:
	var grid: Array = []
	var column: Array = []
	var source: Array = SETTING_TILES
	if _page == PAGE_ACTIONS:
		source = ACTION_TILES
	elif _is_host_page(_page):
		source = HOST_PAGE_NAV_TILES
	for entry: Dictionary in source:
		if (entry["id"] as StringName) == &"acc_calibrate" and not allow_calibration:
			continue
		if (entry["id"] as StringName) == &"acc_cursors" and not UTFKctInputManager.is_multiplayer_enabled():
			continue
		var role := entry["role"] as StringName
		(column if role == &"nav" or role == &"primary" else grid).append(entry)
	for slot: Dictionary in _host_slots:
		if int(slot["page"]) != _page:
			continue
		var position := int(slot["position"])
		if position < 0 or position > grid.size():
			grid.append(slot["entry"])
		else:
			grid.insert(position, slot["entry"])
	return grid + column


func _render() -> void:
	if _grid == null or _actions == null:
		return
	for container: Node in [_grid, _actions]:
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	_tiles.clear()

	match _view:
		View.PAGE:
			_render_page()
		View.PICKER:
			_render_picker()


func _render_page() -> void:
	_set_header(
		"gi_gear.png",
		UTFKctHost.text(&"ui.accessibility.title"),
		UTFKctHost.text(&"ui.accessibility.instruction"),
		_page_cue()
	)
	_grid.columns = int(_host_page(_page).get("columns", 3))
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for entry: Dictionary in _page_entries():
		var role := entry["role"] as StringName
		var tile := _make_tile(entry)
		if role == &"nav" or role == &"primary":
			_actions.add_child(tile)
		else:
			_grid.add_child(tile)
	_refresh_values()


## "Movement and selection · 1 of 3": the page's name and where it sits.
func _page_cue() -> String:
	var subtitles := [&"ui.accessibility.subtitle_settings", &"ui.accessibility.subtitle_actions"]
	for host_page: Dictionary in _host_pages:
		subtitles.append(host_page["subtitle_key"])
	var page := clampi(_page, 0, subtitles.size() - 1)
	return UTFKctHost.text(&"ui.accessibility.page_cue") % [
		UTFKctHost.text(subtitles[page]), page + 1, subtitles.size()]


func _set_header(icon_file: String, title: String, subtitle: String, page: String) -> void:
	if _icon != null:
		_icon.texture = load(_icon_path(icon_file))
	if _title != null:
		_title.text = title
	if _subtitle != null:
		_subtitle.text = subtitle
	if _page_label != null:
		_page_label.text = page
		_page_label.visible = not page.is_empty()


# --- Page tiles --------------------------------------------------------------


func _tile_title(id: StringName) -> String:
	if id == &"acc_back" and _is_host_page(_page):
		# Back from a host page names the page it returns to.
		return UTFKctHost.text(_subtitle_key(int(_host_page(_page)["parent"])))
	var key := "ui.accessibility.tiles.%s" % String(id)
	var host_entry: Dictionary = _host_entries.get(id, {})
	if host_entry.has("title_key"):
		key = String(host_entry["title_key"])
	# A tile with no entry in the locale files falls back to its own id rather
	# than an empty title.
	return UTFKctHost.text(key) if UTFKctHost.has_text(key) else String(id)


func _make_tile(entry: Dictionary) -> UTFKctDwellTile:
	var id := entry["id"] as StringName
	var role := entry["role"] as StringName

	var tile := _new_tile(id, role)
	tile.activated.connect(_on_tile_activated.bind(id))
	var column := tile.get_node(^"Column") as VBoxContainer

	var dark := role == &"primary"
	column.add_child(_icon_rect(_icon_path(String(entry["icon"])), 76.0, dark))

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
			var note_key: StringName = NOTE_KEYS.get(id, entry.get("note_key", &""))
			if not String(note_key).is_empty():
				column.add_child(_label("Note", UTFKctHost.text(note_key), &"CaptionLabel"))
			var options := HFlowContainer.new()
			options.name = "Options"
			options.alignment = FlowContainer.ALIGNMENT_CENTER
			options.add_theme_constant_override(&"h_separation", 12)
			options.add_theme_constant_override(&"v_separation", 10)
			options.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.add_child(options)
			var keys := _toggle_keys(id)
			options.add_child(_chip("On", UTFKctHost.text(keys[0])))
			options.add_child(_chip("Off", UTFKctHost.text(keys[1])))
		&"nav":
			column.add_child(_label(
				"Caption",
				UTFKctHost.text(
					&"ui.accessibility.nav_next" if id == &"acc_more" else &"ui.accessibility.nav_previous"
				),
				&"CaptionLabel"
			))
	return tile


## A bare file name is one of the module's icons; a res:// path is used as is.
func _icon_path(icon: String) -> String:
	return icon if icon.begins_with("res://") else ICONS + icon


func _subtitle_key(page: int) -> StringName:
	if page == PAGE_SETTINGS:
		return &"ui.accessibility.subtitle_settings"
	if page == PAGE_ACTIONS:
		return &"ui.accessibility.subtitle_actions"
	return _host_page(page).get("subtitle_key", &"ui.accessibility.subtitle_actions")


## An empty tile of the right kind with a centred column, named Tile_<id> so
## tests and hosts can find it.
func _new_tile(id: StringName, role: StringName) -> UTFKctDwellTile:
	var tile := UTFKctDwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	match role:
		&"nav":
			tile.kind = UTFKctDwellTile.Kind.NAV
		&"primary":
			tile.kind = UTFKctDwellTile.Kind.PRIMARY
		&"choice":
			tile.kind = UTFKctDwellTile.Kind.CHOICE
		_:
			tile.kind = UTFKctDwellTile.Kind.SETTING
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


func _profile() -> UTFKctAccessibilityProfile:
	return UTFKctAccessibilityManager.get_profile()


func _refresh_values() -> void:
	if _view != View.PAGE:
		return
	for id: Variant in _tiles:
		var tile := _tiles[id] as UTFKctDwellTile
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
	if _host_entries.has(id):
		return _host_state(id)
	var profile := _profile()
	match id:
		&"acc_dwell":
			var index := _nearest(DWELL_VALUES, profile.dwell_duration)
			return {
				"label": UTFKctHost.text(DWELL_KEYS[index]),
				"detail": _seconds(float(DWELL_VALUES[index])),
				"index": index, "count": DWELL_VALUES.size(),
			}
		&"acc_swipe":
			var index := _nearest(SWIPE_VALUES, profile.swipe_threshold)
			return {"label": UTFKctHost.text(SWIPE_KEYS[index]), "index": index, "count": SWIPE_VALUES.size()}
		&"acc_smoothing":
			var index := _nearest(SMOOTHING_VALUES, profile.input_smoothing)
			return {"label": UTFKctHost.text(SMOOTHING_KEYS[index]), "index": index, "count": SMOOTHING_VALUES.size()}
		&"acc_seated":
			return _toggle_state(id, profile.seated_mode)
		&"acc_motion":
			return _toggle_state(id, profile.reduced_motion)
		&"acc_cursors":
			return _toggle_state(id, UTFKctInputManager.get_cursor_mode() == UTFKctInputManager.CURSOR_MODE_FOLLOW)
	return {"label": "", "index": 0, "count": 1}


func _host_state(id: StringName) -> Dictionary:
	var entry: Dictionary = _host_entries[id]
	match entry.get("role", &"") as StringName:
		&"toggle":
			var value := entry.get("value", Callable()) as Callable
			return _toggle_state(id, value.is_valid() and bool(value.call()))
		&"setting":
			var state := entry.get("state", Callable()) as Callable
			if state.is_valid():
				var result: Variant = state.call()
				if result is Dictionary:
					var filled := (result as Dictionary).duplicate()
					filled["label"] = str(filled.get("label", ""))
					filled["index"] = int(filled.get("index", 0))
					return filled
	return {"label": "", "index": 0, "count": 1}


## The words for a toggle's true and false values.
func _toggle_keys(id: StringName) -> Array:
	var host_keys: Array = (_host_entries.get(id, {}) as Dictionary).get("toggle_keys", [])
	if host_keys.size() == 2:
		return host_keys
	if id == &"acc_seated":
		return [&"ui.accessibility.sitting_down", &"ui.accessibility.standing_up"]
	if id == &"acc_cursors":
		return [&"ui.accessibility.cursors.follow", &"ui.accessibility.cursors.both"]
	return [&"ui.accessibility.on", &"ui.accessibility.off"]


func _toggle_state(id: StringName, value: bool) -> Dictionary:
	var keys := _toggle_keys(id)
	return {
		"label": UTFKctHost.text(keys[0] if value else keys[1]),
		"index": 1 if value else 0,
		"count": 2,
	}


## "1,4 s" in pt-br and de, "1.4 s" in English.
func _seconds(value: float) -> String:
	var number := ("%.1f" % value).replace(".", UTFKctHost.text(&"ui.accessibility.decimal"))
	return UTFKctHost.text(&"ui.accessibility.seconds") % number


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
	if _host_entries.has(id):
		return String(_host_entries[id].get("icon", "gi_gear.png"))
	for source: Array in [SETTING_TILES, ACTION_TILES]:
		for entry: Dictionary in source:
			if entry["id"] == id:
				return String(entry["icon"])
	return "gi_gear.png"


## Every choice for one setting, as {name, detail}. Order matches the value
## arrays, so the choice index is the value index.
func _choices_for(id: StringName) -> Array:
	var choices: Array = []
	if _host_entries.has(id):
		var host_choices := _host_entries[id].get("choices", Callable()) as Callable
		return host_choices.call() if host_choices.is_valid() else choices
	match id:
		&"acc_dwell":
			for i in DWELL_VALUES.size():
				choices.append({"name": UTFKctHost.text(DWELL_KEYS[i]), "detail": _seconds(float(DWELL_VALUES[i]))})
		&"acc_swipe":
			for i in SWIPE_VALUES.size():
				choices.append({"name": UTFKctHost.text(SWIPE_KEYS[i]), "distance": float(i) / float(SWIPE_VALUES.size() - 1)})
		&"acc_smoothing":
			for key: StringName in SMOOTHING_KEYS:
				choices.append({"name": UTFKctHost.text(key)})
	return choices


static func choice_id(setting: StringName, index: int) -> StringName:
	return StringName("%s_choice_%d" % [String(setting), index])


func _render_picker() -> void:
	var id := _picker_id
	_set_header(
		_picker_icon(id),
		_tile_title(id),
		UTFKctHost.text(EXPLAIN_KEYS.get(id,
			(_host_entries.get(id, {}) as Dictionary).get("explain_key", &"ui.accessibility.instruction"))),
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
		elif choice.get("visual") is Control:
			var visual := choice["visual"] as Control
			visual.name = "Visual"
			visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.add_child(visual)
		elif id == &"acc_dwell":
			column.add_child(_icon_rect(ICONS + "bgi_hourglass.png", 64.0))

		column.add_child(_label("Name", str(choice["name"]), &"TileValueLabel"))
		if choice.has("detail"):
			column.add_child(_label("Detail", str(choice["detail"]), &"CaptionLabel"))
		var marker := _label("Current", UTFKctHost.text(&"ui.accessibility.current"), &"AccentLabel")
		marker.visible = tile.selected
		column.add_child(marker)
		_grid.add_child(tile)

	_actions.add_child(_back_tile(&"acc_picker_back", &"ui.accessibility.back"))


## A nav tile alone in the action column: one row tall and centred beside the
## choices, rather than a full-height strip along the screen edge where a
## resting arm might drift onto it.
func _lone_nav_tile(id: StringName) -> UTFKctDwellTile:
	var tile := _new_tile(id, &"nav")
	tile.custom_minimum_size = Vector2(0.0, 380.0)
	tile.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	return tile


func _back_tile(id: StringName, key: StringName) -> UTFKctDwellTile:
	var tile := _lone_nav_tile(id)
	var column := tile.get_node(^"Column") as VBoxContainer
	column.add_child(_icon_rect(ICONS + "gi_arrowLeft.png", 76.0))
	var title := _label("Title", UTFKctHost.text(key), &"NavLabel")
	column.add_child(title)
	tile.activated.connect(_on_tile_activated.bind(id))
	return tile


func _on_choice_activated(id: StringName, index: int) -> void:
	if _host_entries.has(id):
		# Back on the page before the host applies the choice: a choice that
		# switches language re-renders through locale_changed, and that render
		# must draw the page, not the picker.
		_view = View.PAGE
		_picker_id = &""
		var choose := _host_entries[id].get("choose", Callable()) as Callable
		if choose.is_valid():
			choose.call(index)
		_persist()
		_render()
		return
	var profile := _profile()
	match id:
		&"acc_dwell":
			profile.dwell_duration = float(DWELL_VALUES[index])
			UTFKctAccessibilityManager.set_profile(profile)
		&"acc_swipe":
			profile.swipe_threshold = float(SWIPE_VALUES[index])
			UTFKctAccessibilityManager.set_profile(profile)
		&"acc_smoothing":
			# Goes through the manager rather than the field, so a sensor
			# plugged in later cannot quietly overwrite what the player chose.
			UTFKctAccessibilityManager.set_player_smoothing(float(SMOOTHING_VALUES[index]))
	_persist()
	_show_page(_page)


# --- Activation --------------------------------------------------------------


func _on_tile_activated(id: StringName) -> void:
	if _host_entries.has(id):
		_on_host_tile_activated(id)
		return
	match id:
		&"acc_more":
			_show_page(PAGE_ACTIONS)
		&"acc_back":
			_show_page(int(_host_page(_page)["parent"]) if _is_host_page(_page) else PAGE_SETTINGS)
		&"acc_picker_back":
			_show_page(_page)
		&"acc_dwell", &"acc_swipe", &"acc_smoothing":
			_open_picker(id)
		&"acc_calibrate":
			# Calibration saves the profile itself when it finishes, so the
			# panel does not need to write anything on the way out.
			calibration_requested.emit()
		&"acc_done":
			_close()
		&"acc_reset":
			_reset_to_defaults()
		&"acc_cursors":
			# A group-play setting, saved in the bridge config next to the join
			# mode, not in the comfort profile. Reset leaves it alone.
			var follow := UTFKctInputManager.get_cursor_mode() == UTFKctInputManager.CURSOR_MODE_FOLLOW
			UTFKctInputManager.set_cursor_mode(
				UTFKctInputManager.CURSOR_MODE_BOTH_HANDS if follow else UTFKctInputManager.CURSOR_MODE_FOLLOW, true)
			_refresh_values()
		_:
			_toggle_setting(id)
			_persist()
			_refresh_values()


func _on_host_tile_activated(id: StringName) -> void:
	var entry: Dictionary = _host_entries[id]
	match entry.get("role", &"") as StringName:
		&"setting":
			_open_picker(id)
		&"toggle":
			var toggle := entry.get("toggle", Callable()) as Callable
			if toggle.is_valid():
				toggle.call()
			_persist()
			_refresh_values()
		_:
			if entry.has("opens_page") and _is_host_page(int(entry["opens_page"])):
				_show_page(int(entry["opens_page"]))
				return
			var activate := entry.get("activate", Callable()) as Callable
			if activate.is_valid():
				activate.call()


func _toggle_setting(id: StringName) -> void:
	var profile := _profile()
	match id:
		&"acc_seated":
			profile.seated_mode = not profile.seated_mode
		&"acc_motion":
			profile.reduced_motion = not profile.reduced_motion
		_:
			return
	UTFKctAccessibilityManager.set_profile(profile)


## Comfort settings go back to standard. The calibrated reach does not, because
## the player demonstrated that with their own body and throwing it away would
## quietly make the cursor wrong for them. Undoing it has its own tile.
func _reset_to_defaults() -> void:
	var current := _profile()
	var fresh := UTFKctAccessibilityProfile.new()
	fresh.left_limit = current.left_limit
	fresh.right_limit = current.right_limit
	fresh.down_limit = current.down_limit
	fresh.up_limit = current.up_limit

	UTFKctAccessibilityManager.set_profile(fresh)
	defaults_restored.emit()
	_persist()
	_show_page(PAGE_SETTINGS)


func _persist() -> void:
	UTFKctAccessibilityManager.save_profile()


func _on_profile_changed(_profile_value: UTFKctAccessibilityProfile) -> void:
	_refresh_values()


func _on_group_play_changed(_value: Variant) -> void:
	if _view != View.PAGE:
		return
	if _page == PAGE_SETTINGS and _tiles.has(&"acc_cursors") != UTFKctInputManager.is_multiplayer_enabled():
		_render()
	else:
		_refresh_values()


## The panel's one locale_changed consumer. set_locale does the persisting;
## this re-renders whatever view is showing.
func _on_locale_changed(_code: String) -> void:
	_render()


func _close() -> void:
	_persist()
	closed.emit()

