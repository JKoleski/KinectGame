## Builds res://assets/ui/theme/game_theme.tres, the one Theme every screen
## uses (project setting gui/theme/custom).
##
##     godot --headless --path . -s tools/build_ui_theme.gd
##
## The theme is generated rather than hand-edited so the palette and the
## 9-slice margins live in one readable place. Re-run after changing either.
##
## Look: night-sky navy panels cut from the Kenney UI pack's beveled grey
## rectangle (modulated, so the bevel and the bottom lip survive), Kenney
## Future for headings and values, Kenney Future Narrow for everything a
## player has to read in a sentence, and one accent, solar yellow, for focus,
## the current choice and the single primary action.
extends SceneTree

const OUTPUT := "res://assets/ui/theme/game_theme.tres"
const PANELS := "res://assets/ui/theme/panels/"

const TEXT := Color("f4f7fb")
const TEXT_SOFT := Color("b8c7d9")
const TEXT_TITLE := Color("dce6f2")
const TEXT_DARK := Color("14213a")
const ACCENT := Color("ffd447")
const OK_COLOUR := Color("57dfd2")

## Multiplied onto the light-grey Kenney panel. Face ends up near #1f3552,
## the highlight near the modulate itself, the lip near #0e192d.
const TILE_TINT := Color("2a4a70")
const NAV_TINT := Color("2d6a80")
const CARD_TINT := Color("1d3150")
const HUD_TINT := Color(0.13, 0.2, 0.32, 0.92)


func _initialize() -> void:
	var theme := Theme.new()
	var display: Font = load("res://assets/ui/theme/fonts/kenney_future.ttf")
	var narrow: Font = load("res://assets/ui/theme/fonts/kenney_future_narrow.ttf")

	# Body text stays in the engine's own sans (it has lowercase and every
	# accent the three locales need); Kenney Future is capitals only, which is
	# right for a heading and tiring for a sentence.
	theme.default_font_size = 36

	# Labels ---------------------------------------------------------------
	theme.set_color(&"font_color", &"Label", TEXT)
	theme.set_color(&"font_outline_color", &"Label", Color(0, 0, 0, 0))
	_label(theme, &"HeadingLabel", display, 60, TEXT)
	_label(theme, &"ScreenTitleLabel", display, 52, TEXT)
	_label(theme, &"TileTitleLabel", null, 34, TEXT_TITLE)
	_label(theme, &"TileValueLabel", display, 42, TEXT)
	_label(theme, &"CaptionLabel", null, 30, TEXT_SOFT)
	_label(theme, &"PageLabel", narrow, 28, TEXT_SOFT)
	_label(theme, &"BodyLabel", null, 34, TEXT_TITLE)
	_label(theme, &"PrimaryLabel", display, 42, TEXT_DARK)
	_label(theme, &"NavLabel", display, 36, TEXT)
	_label(theme, &"CountdownLabel", display, 260, TEXT)
	_label(theme, &"ScoreLabel", display, 56, TEXT)
	_label(theme, &"AccentLabel", display, 36, ACCENT)
	_label(theme, &"OkLabel", display, 36, OK_COLOUR)

	# Tiles (PanelContainer variations used by UTFKctDwellTile) --------------------
	var tile := _panel("tile_depth.png", TILE_TINT)
	var nav := _panel("tile_depth_border.png", NAV_TINT)
	var primary := _panel("primary_depth.png", Color.WHITE)
	var card := _panel("tile_depth.png", CARD_TINT, 44)
	var hud := _panel("tile_flat.png", HUD_TINT, 18)
	hud.texture_margin_bottom = 24
	hud.content_margin_bottom = 18

	for variation: StringName in [&"TileSetting", &"TileChoice"]:
		_tile_variation(theme, variation, tile)
	_tile_variation(theme, &"TileNav", nav)
	_tile_variation(theme, &"TilePrimary", primary)

	theme.set_type_variation(&"Card", &"PanelContainer")
	theme.set_stylebox(&"panel", &"Card", card)
	theme.set_type_variation(&"HudPanel", &"PanelContainer")
	theme.set_stylebox(&"panel", &"HudPanel", hud)

	# Two-value settings show both values as chips; the active one is filled
	# and carries a check, so the state never rests on colour alone.
	var chip_on := StyleBoxFlat.new()
	chip_on.bg_color = ACCENT
	chip_on.set_corner_radius_all(26)
	chip_on.content_margin_left = 18
	chip_on.content_margin_right = 22
	chip_on.content_margin_top = 8
	chip_on.content_margin_bottom = 8
	var chip_off := chip_on.duplicate() as StyleBoxFlat
	chip_off.bg_color = Color(0, 0, 0, 0.18)
	chip_off.border_color = Color(TEXT_SOFT, 0.45)
	chip_off.set_border_width_all(2)
	theme.set_type_variation(&"ChipOn", &"PanelContainer")
	theme.set_stylebox(&"panel", &"ChipOn", chip_on)
	theme.set_type_variation(&"ChipOff", &"PanelContainer")
	theme.set_stylebox(&"panel", &"ChipOff", chip_off)
	_label(theme, &"ChipOnLabel", display, 28, TEXT_DARK)
	_label(theme, &"ChipOffLabel", null, 30, TEXT_SOFT)

	# Buttons (Energy Slice overlays and the HUD pause keep real Buttons so a
	# mouse click still works; the look matches the dwell tiles) ------------
	_button(theme, &"Button", display, tile, TEXT)
	theme.set_type_variation(&"PrimaryButton", &"Button")
	_button(theme, &"PrimaryButton", display, primary, TEXT_DARK)
	theme.set_type_variation(&"NavButton", &"Button")
	_button(theme, &"NavButton", display, nav, TEXT)

	# The hold bar on overlay buttons ---------------------------------------
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0, 0, 0, 0.35)
	bar_bg.set_corner_radius_all(6)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = ACCENT
	bar_fill.set_corner_radius_all(6)
	theme.set_type_variation(&"DwellBar", &"ProgressBar")
	theme.set_stylebox(&"background", &"DwellBar", bar_bg)
	theme.set_stylebox(&"fill", &"DwellBar", bar_fill)
	theme.set_constant(&"outline_size", &"DwellBar", 0)

	theme.set_color(&"accent", &"GameColors", ACCENT)
	theme.set_color(&"ok", &"GameColors", OK_COLOUR)
	theme.set_color(&"text", &"GameColors", TEXT)
	theme.set_color(&"text_soft", &"GameColors", TEXT_SOFT)
	theme.set_color(&"text_dark", &"GameColors", TEXT_DARK)
	theme.set_color(&"background", &"GameColors", Color("0e1726"))
	theme.set_color(&"background_glow", &"GameColors", Color("183253"))

	var error := ResourceSaver.save(theme, OUTPUT)
	print("build_ui_theme: ", OUTPUT, " -> ", error_string(error))
	quit(0 if error == OK else 1)


func _label(theme: Theme, variation: StringName, font: Font, size: int, colour: Color) -> void:
	theme.set_type_variation(variation, &"Label")
	if font != null:
		theme.set_font(&"font", variation, font)
	theme.set_font_size(&"font_size", variation, size)
	theme.set_color(&"font_color", variation, colour)


## Kenney's "Double" rectangles are 384x128 with 4 px outline, 4 px highlight
## and a 12 px lip at the bottom, so the 9-slice keeps 24 px on three sides and
## 32 px at the bottom. Content margins leave room for the focus ring.
func _panel(file: String, tint: Color, content: int = 30) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = load(PANELS + file)
	box.texture_margin_left = 24
	box.texture_margin_right = 24
	box.texture_margin_top = 24
	box.texture_margin_bottom = 32
	box.modulate_color = tint
	box.content_margin_left = content
	box.content_margin_right = content
	box.content_margin_top = content - 4
	box.content_margin_bottom = content + 8
	return box


func _tile_variation(theme: Theme, variation: StringName, panel: StyleBoxTexture) -> void:
	theme.set_type_variation(variation, &"PanelContainer")
	theme.set_stylebox(&"panel", variation, panel)
	# Extra items UTFKctDwellTile draws on top of the panel.
	theme.set_stylebox(&"focus", variation, _ring(ACCENT, 8, 12))
	theme.set_stylebox(&"selected", variation, _ring(ACCENT, 5, 0))
	theme.set_stylebox(&"waiting", variation, _ring(Color(TEXT_SOFT, 0.55), 4, 6))
	theme.set_color(&"charge", variation, ACCENT)
	theme.set_color(&"charge_track", variation, Color(0, 0, 0, 0.4))


func _ring(colour: Color, width: int, expand: int) -> StyleBoxFlat:
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = colour
	ring.set_border_width_all(width)
	ring.set_corner_radius_all(22)
	ring.set_expand_margin_all(expand)
	ring.anti_aliasing = true
	return ring


func _button(theme: Theme, type: StringName, font: Font, base: StyleBoxTexture, colour: Color) -> void:
	var hover := base.duplicate() as StyleBoxTexture
	hover.modulate_color = base.modulate_color.lightened(0.18)
	var pressed := base.duplicate() as StyleBoxTexture
	pressed.modulate_color = base.modulate_color.darkened(0.15)
	theme.set_stylebox(&"normal", type, base)
	theme.set_stylebox(&"hover", type, hover)
	theme.set_stylebox(&"pressed", type, pressed)
	theme.set_stylebox(&"hover_pressed", type, pressed)
	theme.set_stylebox(&"disabled", type, base)
	theme.set_stylebox(&"focus", type, _ring(ACCENT, 6, 8))
	theme.set_font(&"font", type, font)
	theme.set_font_size(&"font_size", type, 40)
	for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
		theme.set_color(state, type, colour)
	theme.set_color(&"icon_normal_color", type, colour)
	theme.set_color(&"icon_hover_color", type, colour)
	theme.set_color(&"icon_pressed_color", type, colour)
	theme.set_color(&"icon_focus_color", type, colour)
	theme.set_constant(&"h_separation", type, 18)
	theme.set_constant(&"icon_max_width", type, 72)
