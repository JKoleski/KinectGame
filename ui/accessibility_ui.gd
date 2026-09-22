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
const COLUMNS_ACTIONS: int = 2

const TILE_SETTING: Vector2 = Vector2(560.0, 280.0)
const TILE_ACTION: Vector2 = Vector2(760.0, 400.0)

const PAGE_SETTINGS: int = 0
const PAGE_ACTIONS: int = 1

const COLOUR_TEXT := Color(1.0, 1.0, 1.0)
const COLOUR_ACCENT := Color(1.0, 0.824, 0.290)
const COLOUR_DIM := Color(0.541, 0.604, 0.753)

## Named steps, not raw numbers. The player is choosing how the game should feel
## and does not need to know that "Standard" hold time is 1.4 seconds.
const DWELL_VALUES: Array = [0.8, 1.4, 2.0, 2.6]
const DWELL_LABELS: Array = ["Quick", "Standard", "Slow", "Slowest"]

const SWIPE_VALUES: Array = [0.10, 0.18, 0.26]
const SWIPE_LABELS: Array = ["Small movement", "Standard", "Big movement"]

const SMOOTHING_VALUES: Array = [0.0, 0.25, 0.50, 0.75]
const SMOOTHING_LABELS: Array = ["Off", "Light", "Medium", "Heavy"]

const HAND_LABELS: Array = ["Either hand", "Left hand", "Right hand"]

const SETTING_TILES: Array = [
	{"id": &"acc_dwell", "title": "Hold time"},
	{"id": &"acc_swipe", "title": "Swipe size"},
	{"id": &"acc_smoothing", "title": "Steadying"},
	{"id": &"acc_hand", "title": "Which hand"},
	{"id": &"acc_seated", "title": "Seated play"},
	{"id": &"acc_motion", "title": "Calmer screen"},
	{"id": &"acc_narration", "title": "Spoken words"},
	{"id": &"acc_timers", "title": "Timers"},
	{"id": &"acc_more", "title": "More", "action": true},
]

const ACTION_TILES: Array = [
	{"id": &"acc_reset", "title": "Back to standard settings", "action": true},
	{"id": &"acc_calibrate", "title": "Set up how I move", "action": true},
	{"id": &"acc_done", "title": "Done", "action": true},
	{"id": &"acc_back", "title": "Back to settings", "action": true},
]

## Emitted when the player is finished. A host scene can connect this to decide
## where they go next; with nothing connected the panel returns to the city.
signal closed()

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

	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	_show_page(PAGE_SETTINGS)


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
		_subtitle.text = "Hold your hand over a box to change it" if settings_page else "Hold your hand over a box to choose"

	var source: Array = SETTING_TILES if settings_page else ACTION_TILES
	var tile_size := TILE_SETTING if settings_page else TILE_ACTION

	for entry: Dictionary in source:
		_grid.add_child(_make_tile(entry, tile_size))

	_refresh_values()


func get_page() -> int:
	return _page


## The tile ids currently on screen, in order. A test or a host scene can check
## the panel without walking the node tree.
func get_visible_target_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	var source: Array = SETTING_TILES if _page == PAGE_SETTINGS else ACTION_TILES
	for entry: Dictionary in source:
		ids.append(entry["id"] as StringName)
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
	title.text = str(entry["title"])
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
			position.text = "%d of %d" % [int(state["index"]) + 1, int(state["count"])]


## The current label, its place in the cycle and how long the cycle is, for one
## setting. Kept in one function so the tile and the activation path can never
## disagree about what the options are.
func _state_for(id: StringName) -> Dictionary:
	var profile := _profile()
	match id:
		&"acc_dwell":
			var index := _nearest(DWELL_VALUES, profile.dwell_duration)
			return {"label": DWELL_LABELS[index], "index": index, "count": DWELL_VALUES.size()}
		&"acc_swipe":
			var index := _nearest(SWIPE_VALUES, profile.swipe_threshold)
			return {"label": SWIPE_LABELS[index], "index": index, "count": SWIPE_VALUES.size()}
		&"acc_smoothing":
			var index := _nearest(SMOOTHING_VALUES, profile.input_smoothing)
			return {"label": SMOOTHING_LABELS[index], "index": index, "count": SMOOTHING_VALUES.size()}
		&"acc_hand":
			var index := _hand_index()
			return {"label": HAND_LABELS[index], "index": index, "count": HAND_LABELS.size()}
		&"acc_seated":
			return _toggle_state(profile.seated_mode, "Sitting down", "Standing up")
		&"acc_motion":
			return _toggle_state(profile.reduced_motion, "On", "Off")
		&"acc_narration":
			return _toggle_state(profile.voice_instructions, "On", "Off")
		&"acc_timers":
			return _toggle_state(profile.timers_enabled, "On", "Off")
	return {"label": "", "index": 0, "count": 1}


func _toggle_state(value: bool, on_label: String, off_label: String) -> Dictionary:
	return {
		"label": on_label if value else off_label,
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


func _close() -> void:
	_persist()
	# A host scene that connected to `closed` decides where the player goes.
	# With nobody listening the panel would be a dead end, so it falls back to
	# the city rather than leaving the player stuck on a settings screen.
	var listened := not closed.get_connections().is_empty()
	closed.emit()
	if not listened:
		SceneManager.return_to_city()
