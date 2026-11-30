## The credits screen, opened from the hub. One hold tile leads back; a click on it works too.
extends Control

const Hub = preload("res://ui/hub.gd")
const CURSOR := preload("res://addons/utfpr_kinect/ui/cursor.tscn")
const LOGO := preload("res://assets/ui/credits/utfpr_logo.png")
const BACK_ICON := preload("res://addons/utfpr_kinect/ui/theme/icons/gi_return.png")
const BACK_ID: StringName = &"credits_back"
const STUDENT_NAMES: PackedStringArray = ["Lucas Ribeiro de Carvalho", "João K.", "Lucas Stadler"]
const ART_AUTHOR := "Kenney"
const ART_SITE := "kenney.nl"
## OpenGameArt.org authors of the files tools/build_sfx.py uses.
const SOUND_AUTHORS: PackedStringArray = [
	"artisticdude", "bart", "Kenney", "looneybits", "PWL",
	"qubodup", "Robin Lamb", "rubberduck", "themightyglider",
]
## The one sound file that is not CC0, so it needs its title, author and license shown.
const RUMBLE_CREDIT := "Background Rumble Noise, gryc, CC BY 3.0"
## Title, author and license of each track. docs/ASSETS.md has the links.
const MUSIC: Array = [
	["Eye of the Storm", "Joth", "CC0"],
	["Summer Park", "Scribe (Daniel Stephens)", "CC0"],
	["Drum Dirty Loop", "Gega", "CC BY 3.0"],
	["Mysterious Calm", "bart", "CC BY 3.0"],
	["Happy Land", "Retimer, WrathGames Studio\nwrathgames.com/blog", "CC BY 3.0"],
]
const REFERENCE := Vector2(1920.0, 1080.0)
const MARGIN := 60
const GAP := 28
const CARD_PADDING := 16
const LOGO_SIZE := Vector2(560.0, 222.0)
const LEFT_WIDTH := 640.0
const MUSIC_TITLE_WIDTH := 320.0
const MUSIC_LICENSE_WIDTH := 170.0
const BACK_SIZE := Vector2(460.0, 280.0)

var _content: Control
var _layout: MarginContainer
var _back: UTFKctDwellTile
var _fit_pass := 0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(Hub.make_backdrop(self))
	_build()
	add_child(CURSOR.instantiate())
	resized.connect(_fit)
	_fit()


func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT \
			or UTFKctInputManager.is_mouse_ignored():
		return
	if _back.get_global_rect().has_point(click.position):
		get_viewport().set_input_as_handled()
		AudioManager.play_sfx(&"confirm")
		SceneManager.open_hub()


func _build() -> void:
	_content = Control.new()
	_content.name = "Content"
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)
	_layout = MarginContainer.new()
	_layout.name = "Layout"
	_layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		_layout.add_theme_constant_override(side, MARGIN if side != "margin_top" else GAP)
	_content.add_child(_layout)
	var column := _box(VBoxContainer.new())
	_layout.add_child(column)
	column.add_child(_label("Title", LocalizationManager.text("ui.minigame.credits"), &"ScreenTitleLabel"))

	var body := _box(HBoxContainer.new())
	body.name = "Body"
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var left := _box(VBoxContainer.new())
	left.custom_minimum_size.x = LEFT_WIDTH
	body.add_child(left)
	left.add_child(_school_card())
	_back = _back_tile()
	left.add_child(_back)
	var right := _box(VBoxContainer.new())
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	right.add_child(_art_card())
	right.add_child(_sounds_card())
	right.add_child(_music_card())


func _school_card() -> Control:
	var card := _card("School")
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stack := card.get_child(0) as VBoxContainer
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.texture = LOGO
	logo.custom_minimum_size = LOGO_SIZE
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(logo)
	for student: String in STUDENT_NAMES:
		stack.add_child(_label("Student_" + student.validate_node_name(), student, &"NavLabel"))
	stack.add_child(_label("Role", LocalizationManager.text("ui.credits.student"), &"CaptionLabel"))
	stack.add_child(_label("GroupGames", LocalizationManager.text("ui.credits.group_games"), &"CaptionLabel"))
	return card


func _art_card() -> Control:
	var card := _card("Art")
	var stack := card.get_child(0) as VBoxContainer
	stack.add_child(_label("Heading", LocalizationManager.text("ui.credits.art"), &"NavLabel"))
	stack.add_child(_label("Author", "%s, %s" % [ART_AUTHOR, ART_SITE], &"BodyLabel"))
	return card


func _sounds_card() -> Control:
	var card := _card("Sounds")
	var stack := card.get_child(0) as VBoxContainer
	stack.add_child(_label("Heading", LocalizationManager.text("ui.credits.sounds"), &"NavLabel"))
	var names := GridContainer.new()
	names.name = "Authors"
	names.columns = 5
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_theme_constant_override(&"h_separation", GAP)
	stack.add_child(names)
	for author: String in SOUND_AUTHORS:
		var line := _label(author, author, &"BodyLabel")
		line.autowrap_mode = TextServer.AUTOWRAP_OFF
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.add_child(line)
	stack.add_child(_label("Rumble", RUMBLE_CREDIT, &"CaptionLabel"))
	return card


func _music_card() -> Control:
	var card := _card("Music")
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stack := card.get_child(0) as VBoxContainer
	stack.add_child(_label("Heading", LocalizationManager.text("ui.credits.music"), &"NavLabel"))
	var tracks := GridContainer.new()
	tracks.name = "Tracks"
	tracks.columns = 3
	tracks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tracks.add_theme_constant_override(&"h_separation", GAP)
	stack.add_child(tracks)
	for track: Array in MUSIC:
		var title := _label(track[0], track[0], &"BodyLabel")
		title.custom_minimum_size.x = MUSIC_TITLE_WIDTH
		tracks.add_child(title)
		var author := _label(track[1], track[1], &"CaptionLabel")
		author.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tracks.add_child(author)
		var license := _label(track[2], track[2], &"CaptionLabel")
		license.custom_minimum_size.x = MUSIC_LICENSE_WIDTH
		tracks.add_child(license)
	return card


func _back_tile() -> UTFKctDwellTile:
	var tile := UTFKctDwellTile.new()
	tile.name = "Back"
	tile.target_id = BACK_ID
	tile.kind = UTFKctDwellTile.Kind.NAV
	tile.custom_minimum_size = BACK_SIZE
	tile.activated.connect(SceneManager.open_hub)
	var stack := _box(VBoxContainer.new())
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	tile.add_child(stack)
	var art := TextureRect.new()
	art.texture = BACK_ICON
	art.custom_minimum_size = Vector2(96.0, 96.0)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.modulate = get_theme_color(&"text_dark", &"GameColors")
	stack.add_child(art)
	stack.add_child(_label("Title", LocalizationManager.text("ui.accessibility.back"), &"NavLabel"))
	return tile


func _card(node_name: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = node_name
	card.theme_type_variation = &"Card"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stack := _box(VBoxContainer.new())
	stack.add_theme_constant_override(&"separation", CARD_PADDING)
	card.add_child(stack)
	return card


func _box(box: BoxContainer) -> BoxContainer:
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", GAP)
	return box


func _label(node_name: String, text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.name = node_name.validate_node_name()
	label.text = text
	label.theme_type_variation = variation
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _fit() -> void:
	if _content == null or size.x <= 0.0 or size.y <= 0.0:
		return
	_fit_pass += 1
	var fit := minf(1.0, minf(size.x / REFERENCE.x, size.y / REFERENCE.y))
	_apply_fit(fit)
	_shrink_to_content(fit, _fit_pass)


## Wrapped text sets its height only after a layout pass, so a wider font is caught here.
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
