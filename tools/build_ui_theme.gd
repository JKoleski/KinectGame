## Builds res://assets/ui/theme/game_theme.tres, the one Theme every screen
## uses (project setting gui/theme/custom).
##
##     godot --headless --path . -s tools/build_ui_theme.gd
##
## Generated rather than hand-edited so the palette and panel shapes live in one place. Re-run after changing either.
extends SceneTree

const OUTPUT := "res://assets/ui/theme/game_theme.tres"

const INK := Color("2b2118")
const INK_SOFT := Color("6a5844")
const PAPER := Color("fff4dc")
const BUTTER := Color("f9dfa6")
const LEAF := Color("7fce52")
const LEAF_DEEP := Color("2f7d32")
const SUN := Color("f7a600")
const AMBER_DEEP := Color("9a5a00")
const FOCUS := Color("e8590c")

const OUTLINE := 5
const CARD_SHADOW := 10
const TILE_SHADOW := 7


func _initialize() -> void:
	var theme := Theme.new()
	var display: Font = load("res://assets/ui/theme/fonts/fredoka_display.tres")
	var body: Font = load("res://assets/ui/theme/fonts/fredoka_body.tres")

	theme.default_font = body
	theme.default_font_size = 36

	theme.set_color(&"font_color", &"Label", INK)
	theme.set_color(&"font_outline_color", &"Label", Color(0, 0, 0, 0))
	_label(theme, &"HeadingLabel", display, 68, INK)
	_label(theme, &"ScreenTitleLabel", display, 58, PAPER)
	_label(theme, &"TileTitleLabel", display, 36, INK)
	_label(theme, &"TileValueLabel", display, 44, INK)
	_label(theme, &"CaptionLabel", body, 30, INK_SOFT)
	_label(theme, &"PageLabel", body, 30, PAPER)
	_label(theme, &"BodyLabel", body, 34, INK)
	_label(theme, &"PrimaryLabel", display, 46, INK)
	_label(theme, &"NavLabel", display, 38, INK)
	_label(theme, &"CountdownLabel", display, 260, PAPER)
	_label(theme, &"ScoreLabel", display, 56, INK)
	_label(theme, &"AccentLabel", display, 36, AMBER_DEEP)
	_label(theme, &"OkLabel", display, 36, LEAF_DEEP)

	var tile := _panel(PAPER, 26, TILE_SHADOW, 28)
	var nav := _panel(BUTTER, 26, TILE_SHADOW, 28)
	var primary := _panel(LEAF, 26, TILE_SHADOW, 28)
	var card := _panel(PAPER, 34, CARD_SHADOW, 44)
	var hud := _panel(PAPER, 22, 5, 16)
	hud.border_width_left = 4
	hud.border_width_top = 4
	hud.border_width_right = 4
	hud.border_width_bottom = 4
	hud.content_margin_left = 22.0
	hud.content_margin_right = 22.0

	for variation: StringName in [&"TileSetting", &"TileChoice"]:
		_tile_variation(theme, variation, tile)
	_tile_variation(theme, &"TileNav", nav)
	_tile_variation(theme, &"TilePrimary", primary)

	theme.set_type_variation(&"Card", &"PanelContainer")
	theme.set_stylebox(&"panel", &"Card", card)
	theme.set_type_variation(&"HudPanel", &"PanelContainer")
	theme.set_stylebox(&"panel", &"HudPanel", hud)

	# The active chip is filled and carries a check, so the state never rests on colour alone.
	var chip_on := StyleBoxFlat.new()
	chip_on.bg_color = SUN
	chip_on.border_color = INK
	chip_on.set_border_width_all(3)
	chip_on.set_corner_radius_all(26)
	chip_on.content_margin_left = 18
	chip_on.content_margin_right = 22
	chip_on.content_margin_top = 8
	chip_on.content_margin_bottom = 8
	var chip_off := chip_on.duplicate() as StyleBoxFlat
	chip_off.bg_color = Color(INK, 0.05)
	chip_off.border_color = Color(INK_SOFT, 0.55)
	theme.set_type_variation(&"ChipOn", &"PanelContainer")
	theme.set_stylebox(&"panel", &"ChipOn", chip_on)
	theme.set_type_variation(&"ChipOff", &"PanelContainer")
	theme.set_stylebox(&"panel", &"ChipOff", chip_off)
	_label(theme, &"ChipOnLabel", display, 28, INK)
	_label(theme, &"ChipOffLabel", body, 30, INK_SOFT)

	# Overlays keep real Buttons so a mouse click still works.
	_button(theme, &"Button", display, tile)
	theme.set_type_variation(&"PrimaryButton", &"Button")
	_button(theme, &"PrimaryButton", display, primary)
	theme.set_type_variation(&"NavButton", &"Button")
	_button(theme, &"NavButton", display, nav)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(INK, 0.2)
	bar_bg.set_corner_radius_all(6)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = INK
	bar_fill.set_corner_radius_all(6)
	theme.set_type_variation(&"DwellBar", &"ProgressBar")
	theme.set_stylebox(&"background", &"DwellBar", bar_bg)
	theme.set_stylebox(&"fill", &"DwellBar", bar_fill)
	theme.set_constant(&"outline_size", &"DwellBar", 0)

	theme.set_color(&"accent", &"GameColors", SUN)
	theme.set_color(&"ok", &"GameColors", LEAF_DEEP)
	theme.set_color(&"text", &"GameColors", INK)
	theme.set_color(&"text_soft", &"GameColors", INK_SOFT)
	theme.set_color(&"text_dark", &"GameColors", INK)
	theme.set_color(&"background", &"GameColors", Color("234a40"))
	theme.set_color(&"background_glow", &"GameColors", Color("346452"))

	var error := ResourceSaver.save(theme, OUTPUT)
	print("build_ui_theme: ", OUTPUT, " -> ", error_string(error))
	quit(0 if error == OK else 1)


func _label(theme: Theme, variation: StringName, font: Font, size: int, colour: Color) -> void:
	theme.set_type_variation(variation, &"Label")
	theme.set_font(&"font", variation, font)
	theme.set_font_size(&"font_size", variation, size)
	theme.set_color(&"font_color", variation, colour)


## A filled shape with an ink outline and one short, hard shadow straight below it.
func _panel(fill: Color, radius: int, shadow: int, content: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = INK
	box.set_border_width_all(OUTLINE)
	box.set_corner_radius_all(radius)
	box.corner_detail = 12
	box.shadow_color = INK
	# StyleBoxFlat draws no shadow at size 0, and 1 px of feather still reads as a hard edge.
	box.shadow_size = 1
	box.shadow_offset = Vector2(0, shadow)
	box.content_margin_left = content
	box.content_margin_right = content
	box.content_margin_top = content - 4
	box.content_margin_bottom = content + 4
	return box


func _tile_variation(theme: Theme, variation: StringName, panel: StyleBoxFlat) -> void:
	theme.set_type_variation(variation, &"PanelContainer")
	theme.set_stylebox(&"panel", variation, panel)
	theme.set_stylebox(&"focus", variation, _ring(FOCUS, 8, 10))
	theme.set_stylebox(&"selected", variation, _ring(LEAF_DEEP, 6, 0))
	theme.set_stylebox(&"waiting", variation, _ring(Color(INK_SOFT, 0.6), 4, 8))
	theme.set_color(&"charge", variation, LEAF_DEEP)
	theme.set_color(&"charge_track", variation, Color(INK, 0.16))


func _ring(colour: Color, width: int, expand: int) -> StyleBoxFlat:
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = colour
	ring.set_border_width_all(width)
	ring.set_corner_radius_all(30)
	ring.corner_detail = 12
	ring.set_expand_margin_all(expand)
	ring.anti_aliasing = true
	return ring


func _button(theme: Theme, type: StringName, font: Font, base: StyleBoxFlat) -> void:
	var hover := base.duplicate() as StyleBoxFlat
	hover.bg_color = base.bg_color.lightened(0.14)
	var pressed := base.duplicate() as StyleBoxFlat
	pressed.bg_color = base.bg_color.darkened(0.08)
	pressed.shadow_offset = Vector2(0, 2)
	theme.set_stylebox(&"normal", type, base)
	theme.set_stylebox(&"hover", type, hover)
	theme.set_stylebox(&"pressed", type, pressed)
	theme.set_stylebox(&"hover_pressed", type, pressed)
	theme.set_stylebox(&"disabled", type, base)
	theme.set_stylebox(&"focus", type, _ring(FOCUS, 6, 8))
	theme.set_font(&"font", type, font)
	theme.set_font_size(&"font_size", type, 42)
	for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
		theme.set_color(state, type, INK)
	theme.set_color(&"icon_normal_color", type, INK)
	theme.set_color(&"icon_hover_color", type, INK)
	theme.set_color(&"icon_pressed_color", type, INK)
	theme.set_color(&"icon_focus_color", type, INK)
	theme.set_color(&"icon_disabled_color", type, Color(INK, 0.35))
	theme.set_color(&"font_disabled_color", type, Color(INK, 0.45))
	theme.set_constant(&"h_separation", type, 18)
	theme.set_constant(&"icon_max_width", type, 72)
