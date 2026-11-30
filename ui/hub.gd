## The game hub: one large hold tile per minigame on disk, plus Play together, Settings and Credits.
##
## The tiles are laid out at REFERENCE size or larger and the whole layout is
## scaled down to fit a smaller window, so every tile keeps the 280 px floor
## of UTFKctDwellTile in layout units. A click on a tile opens it too.
extends Control

const Minigames = preload("res://data/minigames.gd")
const CURSOR := preload("res://addons/utfpr_kinect/ui/cursor.tscn")
const ICONS := "res://assets/ui/theme/icons/"
const UiIcons = preload("res://data/ui_icons.gd")
const HAND_ART := preload("res://assets/ui/theme/icons/touch_hand_open.svg")
const REFERENCE := Vector2(1920.0, 1080.0)
## No tile in the top 15%: with a mouse, that strip is where the hand counts as raised.
const TOP_KEEP_OUT := 0.15
const MARGIN := 60.0
const GAP := 32.0
const MAX_COLUMNS := 4
const MAX_TILE_WIDTH := 720.0
const MAX_TILE_HEIGHT := 560.0
const NAV_TILE_WIDTH := 460.0
const TILE_FLOOR := 280.0
const GAME_ICON := 84.0
const BADGE_RADIUS := 70.0
const BuildInfo = preload("res://data/build_info.gd")
const GAME_PREFIX := "hub_game_"
const TOGETHER_ID: StringName = &"hub_together"
const SETTINGS_ID: StringName = &"hub_settings"
const CREDITS_ID: StringName = &"hub_credits"

var _entries: Array[Dictionary] = []
var _content: Control
var _layout: MarginContainer
var _header: HBoxContainer
var _grid: GridContainer
## Target id -> UTFKctDwellTile, games first in hub order, then Play together and Settings.
var _tiles: Dictionary = {}
var _game_tiles: Array[Control] = []
## Bumped on every _fit, so an older _shrink_to_content stops.
var _fit_pass := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_entries = Minigames.available()
	add_child(make_backdrop(self))
	_build()
	add_child(CURSOR.instantiate())
	resized.connect(_fit)
	_fit()
	LocalizationManager.locale_changed.connect(_on_locale_changed)


func _input(event: InputEvent) -> void:
	# Scene _input runs before UTFKctInputManager's, so check the mouse is not ignored here.
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT \
			or UTFKctInputManager.is_mouse_ignored():
		return
	for id: StringName in _tiles:
		var tile := _tiles[id] as Control
		if tile.is_visible_in_tree() and tile.get_global_rect().has_point(click.position):
			get_viewport().set_input_as_handled()
			AudioManager.play_sfx(&"confirm")
			_open(id)
			return


## The tiles by target id, for tests and tools.
func get_tiles() -> Dictionary:
	return _tiles


## The same soft glow behind the settings screen, so the two read as one place.
static func make_backdrop(owner: Control) -> TextureRect:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([
		owner.get_theme_color(&"background_glow", &"GameColors"), owner.get_theme_color(&"background", &"GameColors")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.1)
	texture.fill_to = Vector2(1.1, 1.1)
	var backdrop := TextureRect.new()
	backdrop.name = "Backdrop"
	backdrop.texture = texture
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return backdrop


func _build() -> void:
	_content = Control.new()
	_content.name = "Content"
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	var layout := MarginContainer.new()
	_layout = layout
	layout.name = "Layout"
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right", "margin_bottom"]:
		layout.add_theme_constant_override(side, int(MARGIN))
	layout.add_theme_constant_override("margin_top", 0)
	_content.add_child(layout)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", int(GAP))
	layout.add_child(column)
	column.add_child(_build_header())

	_grid = GridContainer.new()
	_grid.name = "Games"
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_grid.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	_grid.add_theme_constant_override("h_separation", int(GAP))
	_grid.add_theme_constant_override("v_separation", int(GAP))
	column.add_child(_grid)
	for entry: Dictionary in _entries:
		var tile := _make_game_tile(entry)
		_grid.add_child(tile)
		_game_tiles.append(tile)

	var nav := HBoxContainer.new()
	nav.name = "Nav"
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav.add_theme_constant_override("separation", int(GAP))
	column.add_child(nav)
	var together := _make_tile(TOGETHER_ID, UTFKctDwellTile.Kind.NAV, HAND_ART,
		"ui.minigame.together", &"NavLabel")
	var settings := _make_tile(SETTINGS_ID, UTFKctDwellTile.Kind.NAV, load(UiIcons.path("gi_gear.png")),
		"ui.minigame.settings", &"NavLabel")
	var credits := _make_tile(CREDITS_ID, UTFKctDwellTile.Kind.NAV, load(ICONS + "letters.svg"),
		"ui.minigame.credits", &"NavLabel")
	for tile: Control in [together, settings, credits]:
		tile.custom_minimum_size = Vector2(NAV_TILE_WIDTH, TILE_FLOOR)
		nav.add_child(tile)


## The build name over the prompt, laid out like the settings header.
func _build_header() -> HBoxContainer:
	_header = HBoxContainer.new()
	_header.name = "Header"
	_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header.add_theme_constant_override("separation", 28)
	var mark := TextureRect.new()
	mark.name = "Mark"
	mark.texture = load(ICONS + "bolt.svg")
	mark.custom_minimum_size = Vector2(96.0, 96.0)
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.modulate = get_theme_color(&"font_color", &"PageLabel")
	_header.add_child(mark)
	var titles := VBoxContainer.new()
	titles.name = "Titles"
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_theme_constant_override("separation", 4)
	_header.add_child(titles)
	var brand := Label.new()
	brand.name = "Brand"
	brand.text = BuildInfo.NAME
	brand.theme_type_variation = &"PageLabel"
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_child(brand)
	var title := _label("Title", "ui.hub.title", &"ScreenTitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	titles.add_child(title)
	return _header


## Icon in a badge of the game's colour, title and tagline from the top, and the best score of this session at the foot.
func _make_game_tile(entry: Dictionary) -> UTFKctDwellTile:
	var id := StringName(GAME_PREFIX + String(entry["id"]))
	var accent: Color = entry.get("accent", get_theme_color(&"accent", &"GameColors"))
	var tile := _make_tile(id, UTFKctDwellTile.Kind.SETTING, load(String(entry["icon"])),
		String(entry["title_key"]), &"TileTitleLabel")
	tile.set_meta(&"minigame", entry["id"])
	var column := tile.get_node(^"Column") as VBoxContainer
	column.alignment = BoxContainer.ALIGNMENT_BEGIN
	var icon := column.get_node(^"Icon") as TextureRect
	icon.custom_minimum_size = Vector2(GAME_ICON, GAME_ICON)
	icon.modulate = get_theme_color(&"text_dark", &"GameColors")
	# Room for the badge ring above and below the icon.
	var ring_room := BADGE_RADIUS - GAME_ICON * 0.5
	column.add_child(_spacer("BadgeTop", ring_room + 12.0))
	column.move_child(column.get_node(^"BadgeTop"), 0)
	column.add_child(_spacer("BadgeBottom", ring_room - 12.0))
	column.move_child(column.get_node(^"BadgeBottom"), icon.get_index() + 1)
	column.add_child(_label("Tagline", String(entry["tagline_key"]), &"CaptionLabel"))
	var filler := _spacer("Filler", 0.0)
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(filler)

	var scores: Dictionary = GameManager.get_scores(entry["id"])
	var best := _label("Best", "ui.hub.best", &"AccentLabel")
	best.set_meta(&"value", int(scores.get("best", 0)))
	best.text = LocalizationManager.text("ui.hub.best") % int(scores.get("best", 0))
	best.visible = int(scores.get("rounds", 0)) > 0
	column.add_child(best)

	column.draw.connect(_draw_badge.bind(column, icon, accent))
	column.sort_children.connect(column.queue_redraw)
	return tile


func _draw_badge(column: Control, icon: Control, accent: Color) -> void:
	var centre := icon.position + icon.size * 0.5
	column.draw_circle(centre, BADGE_RADIUS, accent)
	column.draw_arc(centre, BADGE_RADIUS, 0.0, TAU, 96, get_theme_color(&"text_dark", &"GameColors"), 5.0, true)


func _spacer(node_name: String, height: float) -> Control:
	var spacer := Control.new()
	spacer.name = node_name
	spacer.custom_minimum_size = Vector2(0.0, maxf(0.0, height))
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _make_tile(id: StringName, kind: UTFKctDwellTile.Kind, icon: Texture2D, key: String,
		variation: StringName) -> UTFKctDwellTile:
	var tile := UTFKctDwellTile.new()
	tile.name = "Tile_%s" % String(id)
	tile.target_id = id
	tile.kind = kind
	tile.activated.connect(_open.bind(id))
	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override(&"separation", 14)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(column)
	var art := TextureRect.new()
	art.name = "Icon"
	art.texture = icon
	art.custom_minimum_size = Vector2(96.0, 96.0)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.modulate = get_theme_color(&"text_dark", &"GameColors")
	column.add_child(art)
	column.add_child(_label("Title", key, variation))
	_tiles[id] = tile
	return tile


func _label(node_name: String, key: String, variation: StringName) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = LocalizationManager.text(key)
	label.set_meta(&"key", key)
	label.theme_type_variation = variation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Scales the layout into the window and sizes the game tiles to the space left.
func _fit() -> void:
	if _content == null or size.x <= 0.0 or size.y <= 0.0:
		return
	_fit_pass += 1
	var fit := minf(1.0, minf(size.x / REFERENCE.x, size.y / REFERENCE.y))
	_apply_fit(fit)
	_shrink_to_content(fit, _fit_pass)


## Wrapped text sets its height only after a layout pass, so a font that wraps
## more (the dyslexia font) is caught here and the layout scaled down to fit.
func _shrink_to_content(fit: float, pass_id: int) -> void:
	for attempt in 4:
		await get_tree().process_frame
		if pass_id != _fit_pass or not is_inside_tree():
			return
		var needed := _layout.get_combined_minimum_size()
		var over := maxf(needed.x / _content.size.x, needed.y / _content.size.y)
		if over <= 1.001:
			return
		fit /= over
		_apply_fit(fit)


func _apply_fit(fit: float) -> void:
	_content.position = Vector2.ZERO
	_content.scale = Vector2(fit, fit)
	_content.size = size / fit
	var area := _content.size
	_header.custom_minimum_size.y = ceilf(area.y * TOP_KEEP_OUT)
	var count := maxi(1, _game_tiles.size())
	# Past one row, two even rows read better than a full row over a stub.
	var columns := mini(count, MAX_COLUMNS) if count <= MAX_COLUMNS else mini(ceili(count / 2.0), MAX_COLUMNS)
	var rows := ceili(float(count) / columns)
	_grid.columns = columns
	var width := minf(MAX_TILE_WIDTH, (area.x - MARGIN * 2.0 - GAP * (columns - 1)) / columns)
	# 16 px of slack so rounding in the containers never pushes the bottom row off screen.
	var free_height := area.y - _header.custom_minimum_size.y - TILE_FLOOR - MARGIN - GAP * 2.0 - 16.0
	var height := clampf((free_height - GAP * (rows - 1)) / rows, TILE_FLOOR, MAX_TILE_HEIGHT)
	for tile in _game_tiles:
		tile.custom_minimum_size = Vector2(maxf(width, TILE_FLOOR), height)


func _open(id: StringName) -> void:
	match id:
		TOGETHER_ID:
			SceneManager.open_lobby()
		SETTINGS_ID:
			SceneManager.open_settings()
		CREDITS_ID:
			SceneManager.open_credits()
		_:
			var tile := _tiles.get(id) as Control
			if tile != null and tile.has_meta(&"minigame"):
				SceneManager.open_minigame(tile.get_meta(&"minigame"))


func _on_locale_changed(_code: String) -> void:
	for label: Node in find_children("*", "Label", true, false):
		if not label.has_meta(&"key"):
			continue
		var text := LocalizationManager.text(String(label.get_meta(&"key")))
		if label.has_meta(&"value"):
			text = text % int(label.get_meta(&"value"))
		(label as Label).text = text
