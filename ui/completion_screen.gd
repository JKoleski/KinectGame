## What the player did, at the end of a day.
##
## Stars measure how far through the session the player went and how well the
## city ended up running, and nothing else. A player who spent four minutes on
## one solar panel gets the same stars as one who took twenty seconds, because
## the thing being celebrated is having done it, not having done it quickly.
## Finishing a day offers the next one: more to do, a new wind, the same city.
##
## Nothing on this screen may be a measurement of the player's body. No seconds,
## no percentage, no accuracy, no range, no comparison with a previous run.
## [method collect_displayed_text] exists so a test can hold the screen to that.
class_name CompletionScreen
extends Control

const STAR_SLOTS: int = 3

const TEXTURE_STAR_FILLED: Texture2D = preload("res://assets/ui/kenney/star.svg")
const TEXTURE_STAR_EMPTY: Texture2D = preload("res://assets/ui/kenney/star_outline.svg")

## The order the city is walked through. The plain name for each site comes
## from the locale files at completion.sites.<id>.
const SITES: Array = [
	{"id": &"hydro"},
	{"id": &"solar"},
	{"id": &"battery"},
	{"id": &"wind"},
	{"id": &"smart_city"},
]

## Both words are plain statements of fact, read from the locale files.
## "Not yet" is not a failure and is never dressed as one: there is no red, no
## cross, and no wording that suggests the player should have got there.
const KEY_WORKING: StringName = &"completion.working"
const KEY_NOT_DONE: StringName = &"completion.not_yet"

const COLOUR_TEXT := Color(1.0, 1.0, 1.0)
const COLOUR_DIM := Color(0.647, 0.698, 0.776)
const COLOUR_ACCENT := Color(1.0, 0.824, 0.290)

@export var title_label_path: NodePath
@export var star_row_path: NodePath
@export var day_label_path: NodePath
@export var systems_list_path: NodePath
@export var concepts_label_path: NodePath
@export var heading_label_path: NodePath
@export var again_tile_path: NodePath
@export var again_label_path: NodePath
@export var menu_tile_path: NodePath
@export var menu_label_path: NodePath

## Localization key for the title. The game's name and this screen's words all
## live in locales/<locale>.json.
@export var title_key: String = "completion.title"

var _title: Label
var _star_row: Container
var _day: Label
var _systems: Container
var _concepts: Label
var _heading: Label
var _again: DwellTile
var _again_label: Label
var _menu: DwellTile
var _menu_label: Label

var _stars: int = 0
var _rows: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_title = get_node_or_null(title_label_path) as Label
	_star_row = get_node_or_null(star_row_path) as Container
	_day = get_node_or_null(day_label_path) as Label
	_systems = get_node_or_null(systems_list_path) as Container
	_concepts = get_node_or_null(concepts_label_path) as Label
	_heading = get_node_or_null(heading_label_path) as Label
	_again = get_node_or_null(again_tile_path) as DwellTile
	_again_label = get_node_or_null(again_label_path) as Label
	_menu = get_node_or_null(menu_tile_path) as DwellTile
	_menu_label = get_node_or_null(menu_label_path) as Label

	if _title != null and not title_key.is_empty():
		_title.text = LocalizationManager.text(title_key)
	if _heading != null:
		_heading.text = LocalizationManager.text(&"completion.heading")
	if _again_label != null:
		_again_label.text = LocalizationManager.text(&"completion.next_day")
	if _menu_label != null:
		_menu_label.text = LocalizationManager.text(&"completion.main_menu")
	if _again != null:
		_again.activated.connect(_on_play_again)
	if _menu != null:
		_menu.activated.connect(_on_main_menu)

	refresh()
	AudioManager.play_instruction(&"session_complete")


## Reads the session record and rebuilds the screen from it. Called on entry and
## safe to call again.
func refresh() -> void:
	var summary := GameManager.get_summary()
	_stars = clampi(int(summary.get("stars", 0)), 0, STAR_SLOTS)
	_rows = _build_rows(summary.get("sites", {}) as Dictionary)

	_fill_stars()
	_fill_day(int(summary.get("day", 1)))
	_fill_systems()
	_fill_concepts(summary.get("concepts", []) as Array)


## One plain line about how far the run went. Not a score: the day is where
## the player got to, and the first day is too ordinary to be worth a line.
func _fill_day(day: int) -> void:
	if _day == null:
		return
	_day.text = LocalizationManager.text(&"completion.day_reached") % day if day > 1 else ""


func get_star_count() -> int:
	return _stars


## One entry per site: `{id, name, done}`. The test compares this against
## GameManager rather than against a hard-coded expectation.
func get_rows() -> Array[Dictionary]:
	return _rows.duplicate(true)


## Every string the player can read on this screen, so a test can prove that
## none of it is a measurement of how they moved.
func collect_displayed_text() -> PackedStringArray:
	var found := PackedStringArray()
	_collect_text_from(self, found)
	return found


func _collect_text_from(node: Node, into: PackedStringArray) -> void:
	if node is Label:
		into.append((node as Label).text)
	elif node is RichTextLabel:
		into.append((node as RichTextLabel).get_parsed_text())
	for child in node.get_children():
		_collect_text_from(child, into)


func _build_rows(sites: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for entry: Dictionary in SITES:
		var id := entry["id"] as StringName
		# A site the session never visited is absent from the summary, and is
		# reported the same way as one that was left for another day.
		var done := bool(sites.get(id, false))
		rows.append({
			"id": id,
			"name": LocalizationManager.text("completion.sites.%s" % String(id)),
			"done": done,
		})
	return rows


## Three slots always, filled or hollow. A hollow star is a different shape from
## a filled one, so the count is readable with no colour vision, and the written
## line underneath says it a second way.
func _fill_stars() -> void:
	if _star_row == null:
		return
	for child in _star_row.get_children():
		child.queue_free()

	for i in STAR_SLOTS:
		var star := TextureRect.new()
		star.name = "Star%d" % i
		star.texture = TEXTURE_STAR_FILLED if i < _stars else TEXTURE_STAR_EMPTY
		star.custom_minimum_size = Vector2(112.0, 112.0)
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_star_row.add_child(star)

	var caption := Label.new()
	caption.name = "StarCaption"
	caption.text = LocalizationManager.text(&"completion.stars") % [_stars, STAR_SLOTS]
	caption.add_theme_font_size_override("font_size", 36)
	caption.add_theme_color_override("font_color", COLOUR_ACCENT)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_star_row.add_child(caption)


func _fill_systems() -> void:
	if _systems == null:
		return
	for child in _systems.get_children():
		child.queue_free()

	for row: Dictionary in _rows:
		_systems.add_child(_make_system_row(row))


func _make_system_row(row: Dictionary) -> Control:
	var line := HBoxContainer.new()
	line.name = "System_%s" % String(row["id"])
	line.add_theme_constant_override("separation", 28)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.texture = InstructionPanel.icon_for_site(row["id"] as StringName)
	icon.custom_minimum_size = Vector2(72.0, 72.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(icon)

	var done := bool(row["done"])

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = str(row["name"])
	name_label.add_theme_font_size_override("font_size", 44)
	name_label.add_theme_color_override("font_color", COLOUR_TEXT if done else COLOUR_DIM)
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.custom_minimum_size = Vector2(460.0, 72.0)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(name_label)

	# The word is what carries the state. Colour only follows it.
	var status := Label.new()
	status.name = "Status"
	status.text = LocalizationManager.text(KEY_WORKING if done else KEY_NOT_DONE)
	status.add_theme_font_size_override("font_size", 44)
	status.add_theme_color_override("font_color", COLOUR_ACCENT if done else COLOUR_DIM)
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(status)

	return line


func _fill_concepts(concepts: Array) -> void:
	if _concepts == null:
		return
	if concepts.is_empty():
		_concepts.text = ""
		return
	var lines := PackedStringArray()
	for concept: Variant in concepts:
		lines.append("- %s" % _concept_text(str(concept)))
	_concepts.text = "\n".join(lines)


## Concept ids in the summary are localized here. A tag with no entry in the
## locale files falls back to its own raw value rather than showing a dotted
## key, so an unlocalised tag is still readable.
func _concept_text(concept: String) -> String:
	var key := "completion.concepts.%s" % concept
	if LocalizationManager.has(key):
		return LocalizationManager.text(key)
	return concept


func _on_play_again() -> void:
	GameManager.start_next_day()


func _on_main_menu() -> void:
	GameManager.abandon_session()
	SceneManager.open_menu()
