## The settings, operated the same way as the game.
##
## A settings screen that needs a mouse is useless to a player who cannot use
## one, and those are the players these settings exist for. So every control on
## this screen is a dwell target the size of a gameplay target, and the panel
## can be driven end to end with one hand and no other input.
##
## Values cycle rather than sliding. A slider asks for a precise hold at a
## precise place; a tile with four named steps asks for one hold anywhere inside
## a 560x280 rectangle. Cycling wraps, so nothing can be got stuck past.
##
## A tile that has just fired will not fire again until the hand leaves it. That
## costs a trip out and back per step, and it buys the guarantee that a resting
## hand can never race a setting past the value the player wanted.
class_name AccessibilityUI
extends Control

const COLUMNS_SETTINGS: int = 3
const COLUMNS_ACTIONS: int = 3

const TILE_SETTING: Vector2 = Vector2(560.0, 280.0)
const TILE_ACTION: Vector2 = Vector2(560.0, 280.0)

const PAGE_SETTINGS: int = 0
const PAGE_ACTIONS: int = 1

const COLOUR_TEXT := Color(1.0, 1.0, 1.0)
const COLOUR_ACCENT := Color(1.0, 0.824, 0.290)
const COLOUR_DIM := Color(0.541, 0.604, 0.753)

## Named steps, not raw numbers. The player is choosing how the game should feel
## and does not need to know that "Standard" hold time is 1.4 seconds. The
## labels are localization keys; the words live in locales/<locale>.json.
const DWELL_VALUES: Array = [0.8, 1.4, 2.0, 2.6]
const DWELL_KEYS: Array = [
	&"ui.accessibility.dwell.quick",
	&"ui.accessibility.dwell.standard",
	&"ui.accessibility.dwell.slow",
	&"ui.accessibility.dwell.slowest",
]

const SWIPE_VALUES: Array = [0.10, 0.18, 0.26]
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

const HAND_KEYS: Array = [
	&"ui.accessibility.hand.either",
	&"ui.accessibility.hand.left",
	&"ui.accessibility.hand.right",
]

## Tile ids double as their label keys: the words for a tile are at
## ui.accessibility.tiles.<id>. The exception in spirit is acc_lang: its key
## holds each language's own name ("English", "Deutsch", "Português"), so the
## switcher is findable no matter which language is active.
const SETTING_TILES: Array = [
	{"id": &"acc_dwell"},
	{"id": &"acc_swipe"},
	{"id": &"acc_hand"},
	{"id": &"acc_seated"},
	{"id": &"acc_motion"},
	{"id": &"acc_narration"},
	{"id": &"acc_lang"},
	{"id": &"acc_more", "action": true},
	{"id": &"acc_done", "action": true},
]

const ACTION_TILES: Array = [
	{"id": &"acc_smoothing"},
	{"id": &"acc_timers"},
	{"id": &"acc_reset", "action": true},
	{"id": &"acc_calibrate", "action": true},
	{"id": &"acc_back", "action": true},
	{"id": &"acc_done", "action": true},
]

## Emitted when the player is finished. A host scene can connect this to decide
## where they go next; with nothing connected the panel returns to the city.
signal closed()

## Whether the actions page offers the recalibrate tile. It is on by default
## and off when the panel is mounted over a running activity, because
## recalibrating mid-activity restarts the session under the player's hands.
@export var allow_calibration: bool = true

@export var title_label_path: NodePath
@export var subtitle_label_path: NodePath
@export var grid_path: NodePath

var _title: Label
var _subtitle: Label
var _grid: GridContainer

var _page: int = PAGE_SETTINGS
var _tiles: Dictionary = {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_title = get_node_or_null(title_label_path) as Label
	_subtitle = get_node_or_null(subtitle_label_path) as Label
	_grid = get_node_or_null(grid_path) as GridContainer

	# The profile is the truth; the audio layer follows it. Doing this on entry
	# means a profile loaded from disk and a narration switch cannot disagree.
	AudioManager.set_narration_enabled(_profile().voice_instructions)

	if _title != null:
		_title.text = LocalizationManager.text(&"ui.accessibility.title")
	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	# Every label on this panel comes from the locale tables, so a language
	# switch re-renders the whole page — tile titles and values included.
	LocalizationManager.locale_changed.connect(_on_locale_changed)
	_show_page(PAGE_SETTINGS)
	get_viewport().size_changed.connect(_fit_layout)


# --- Pages -------------------------------------------------------------------


func _show_page(page: int) -> void:
	_page = page
	if _grid == null:
		return

	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_tiles.clear()

	var settings_page := page == PAGE_SETTINGS
	_grid.columns = COLUMNS_SETTINGS if settings_page else COLUMNS_ACTIONS

	if _subtitle != null:
		_subtitle.text = LocalizationManager.text(
			&"ui.accessibility.subtitle_settings" if settings_page
			else &"ui.accessibility.subtitle_actions"
		)

	var source: Array = SETTING_TILES if settings_page else ACTION_TILES
	var tile_size := TILE_SETTING if settings_page else TILE_ACTION

	for entry: Dictionary in source:
		if (entry["id"] as StringName) == &"acc_calibrate" and not allow_calibration:
			continue
		_grid.add_child(_make_tile(entry, tile_size))

	_refresh_values()
	_fit_layout()


func _fit_layout() -> void:
	if _grid == null:
		return
	var viewport_width := get_viewport_rect().size.x
	var available := viewport_width - 120.0 - 2.0 * 28.0
	var tile_width := minf(TILE_SETTING.x, maxf(DwellTile.MINIMUM_SIDE, available / 3.0))
	for tile in _tiles.values():
		(tile as DwellTile).custom_minimum_size = Vector2(tile_width, TILE_SETTING.y)


func get_page() -> int:
	return _page


## The tile ids currently on screen, in order. A test or a host scene can check
## the panel without walking the node tree.
func get_visible_target_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	var source: Array = SETTING_TILES if _page == PAGE_SETTINGS else ACTION_TILES
	for entry: Dictionary in source:
		var id := entry["id"] as StringName
		if id == &"acc_calibrate" and not allow_calibration:
			continue
		ids.append(id)
	return ids


func _make_tile(entry: Dictionary, tile_size: Vector2) -> DwellTile:
	var id := entry["id"] as StringName

	var tile := DwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	tile.custom_minimum_size = tile_size
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile.activated.connect(_on_tile_activated.bind(id))

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 16)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(column)

	var title := Label.new()
	title.name = "Title"
	var title_key := "ui.accessibility.tiles.%s" % String(id)
	# The tile id is the label key. A tile with no entry in the locale files
	# falls back to its own id rather than an empty title.
	title.text = LocalizationManager.text(title_key) if LocalizationManager.has(title_key) else String(id)
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", COLOUR_DIM)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(title)

	# An action tile has nothing to report, so it gets no value line at all
	# rather than an empty one that looks like something failed to load.
	if not bool(entry.get("action", false)):
		var value := Label.new()
		value.name = "Value"
		value.add_theme_font_size_override("font_size", 56)
		value.add_theme_color_override("font_color", COLOUR_TEXT)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		value.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(value)

		var position := Label.new()
		position.name = "Position"
		position.add_theme_font_size_override("font_size", 28)
		position.add_theme_color_override("font_color", COLOUR_ACCENT)
		position.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		position.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(position)

	_tiles[id] = tile
	return tile


# --- Values ------------------------------------------------------------------


func _profile() -> AccessibilityProfile:
	return AccessibilityManager.get_profile()


func _refresh_values() -> void:
	for id: Variant in _tiles:
		var tile := _tiles[id] as DwellTile
		var value := tile.get_node_or_null(^"Column/Value") as Label
		var position := tile.get_node_or_null(^"Column/Position") as Label
		if value == null:
			continue
		var state := _state_for(id as StringName)
		value.text = str(state["label"])
		if position != null:
			position.text = LocalizationManager.text(&"ui.count") % [int(state["index"]) + 1, int(state["count"])]


## The current label, its place in the cycle and how long the cycle is, for one
## setting. Kept in one function so the tile and the activation path can never
## disagree about what the options are.
func _state_for(id: StringName) -> Dictionary:
	var profile := _profile()
	match id:
		&"acc_dwell":
			var index := _nearest(DWELL_VALUES, profile.dwell_duration)
			return {"label": LocalizationManager.text(DWELL_KEYS[index]), "index": index, "count": DWELL_VALUES.size()}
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
			return _toggle_state(profile.seated_mode, &"ui.accessibility.sitting_down", &"ui.accessibility.standing_up")
		&"acc_motion":
			return _toggle_state(profile.reduced_motion, &"ui.accessibility.on", &"ui.accessibility.off")
		&"acc_narration":
			return _toggle_state(profile.voice_instructions, &"ui.accessibility.on", &"ui.accessibility.off")
		&"acc_timers":
			return _toggle_state(profile.timers_enabled, &"ui.accessibility.on", &"ui.accessibility.off")
		&"acc_lang":
			var locales := LocalizationManager.get_available_locales()
			var locale_index := locales.find(LocalizationManager.get_locale())
			return {
				"label": _short_code(String(LocalizationManager.get_locale())),
				"index": maxi(locale_index, 0),
				"count": locales.size(),
			}
	return {"label": "", "index": 0, "count": 1}


## The two words for a toggle, picked by value. Both keys must exist in the
## locale files for the tile to read at all.
func _toggle_state(value: bool, on_key: StringName, off_key: StringName) -> Dictionary:
	return {
		"label": LocalizationManager.text(on_key if value else off_key),
		"index": 1 if value else 0,
		"count": 2,
	}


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


func _next(values: Array, current: float) -> int:
	return (_nearest(values, current) + 1) % values.size()


# --- Activation --------------------------------------------------------------


func _on_tile_activated(id: StringName) -> void:
	match id:
		&"acc_more":
			_show_page(PAGE_ACTIONS)
			return
		&"acc_back":
			_show_page(PAGE_SETTINGS)
			return
		&"acc_lang":
			_cycle_locale()
			return
		&"acc_calibrate":
			# Calibration saves the profile itself when it finishes, so the
			# panel does not need to write anything on the way out.
			SceneManager.open_calibration()
			return
		&"acc_done":
			_close()
			return
		&"acc_reset":
			_reset_to_defaults()
			return

	_cycle_setting(id)
	_persist()
	_refresh_values()


func _cycle_setting(id: StringName) -> void:
	var profile := _profile()
	match id:
		&"acc_dwell":
			profile.dwell_duration = float(DWELL_VALUES[_next(DWELL_VALUES, profile.dwell_duration)])
		&"acc_swipe":
			profile.swipe_threshold = float(SWIPE_VALUES[_next(SWIPE_VALUES, profile.swipe_threshold)])
		&"acc_smoothing":
			var value := float(SMOOTHING_VALUES[_next(SMOOTHING_VALUES, profile.input_smoothing)])
			# Goes through the manager rather than the field, so a sensor
			# plugged in later cannot quietly overwrite what the player chose.
			AccessibilityManager.set_player_smoothing(value)
			return
		&"acc_hand":
			_cycle_hand(profile)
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


func _cycle_hand(profile: AccessibilityProfile) -> void:
	match _hand_index():
		0:
			profile.auto_hand = false
			profile.preferred_hand = GenericJoint.Id.HAND_LEFT
		1:
			profile.auto_hand = false
			profile.preferred_hand = GenericJoint.Id.HAND_RIGHT
		_:
			profile.auto_hand = true


## Advances to the next shipped locale, wrapping. set_locale persists the
## choice and emits locale_changed, whose consumer re-renders this page — the
## panel never rewrites its own labels by hand after a switch. The tile fires
## the same dwell confirm SFX as every other tile, because it goes through the
## same DwellTile activation path.
func _cycle_locale() -> void:
	var locales := LocalizationManager.get_available_locales()
	if locales.size() < 2:
		return
	var index := locales.find(LocalizationManager.get_locale())
	LocalizationManager.set_locale(locales[(index + 1) % locales.size()])


## "en" -> "EN", "pt-br" -> "PT": the short code on the language tile is the
## language part of the locale code, uppercased, never the raw regional code.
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


## The page's one locale_changed consumer. set_locale does the persisting;
## this does the switching the player sees.
func _on_locale_changed(_code: String) -> void:
	_show_page(_page)


func _close() -> void:
	_persist()
	# A host scene that connected to `closed` decides where the player goes.
	# With nobody listening the panel would be a dead end, so it falls back to
	# the city rather than leaving the player stuck on a settings screen.
	var listened := not closed.get_connections().is_empty()
	closed.emit()
	if not listened:
		SceneManager.return_to_city()
