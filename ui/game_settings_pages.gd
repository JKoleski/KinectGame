## This game's own settings, added to the module's settings panel.
##
## The panel only knows the module's comfort settings. This game adds three
## things through the panel's host API (UTFKctAccessibilityUI.add_tile and
## add_page): the language picker and the voice toggle on the second page, and
## a third page for how Energy Slice looks. All of them read and write
## [GameSettings] through SaveManager, never the module profile.
class_name GameSettingsPages
extends RefCounted

const ICONS := "res://assets/ui/theme/icons/"
const HandTrailScript := preload("res://minigames/energy_slice/hand_trail.gd")

## Energy Slice's hand trail colours and backgrounds, in GameSettings index order.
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
const BACKGROUND_TEXTURES: Array[Texture2D] = [
	preload("res://assets/ui/backgrounds/leaves_dark.webp"),
	preload("res://assets/ui/backgrounds/leaves_mid.webp"),
	preload("res://assets/ui/backgrounds/leaves_light.webp"),
]


## Adds the language and voice tiles and the look page to [param panel].
static func install(panel: UTFKctAccessibilityUI) -> void:
	if panel == null:
		return
	var look_page := panel.add_page(&"ui.accessibility.subtitle_look", 2)

	# The language tile's title is "Idioma"-style, the same in every language,
	# and its value is each language's own name, so the switcher is findable
	# whichever language is active.
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_lang", "role": &"setting", "icon": ICONS + "globe.svg",
		"title_key": &"ui.accessibility.language",
		"explain_key": &"ui.accessibility.explain.acc_lang",
		"state": _language_state,
		"choices": _language_choices,
		"choose": _choose_language,
	}, 0)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_narration", "role": &"toggle", "icon": ICONS + "gi_sound_on.png",
		"note_key": &"ui.accessibility.note.acc_narration",
		"value": func() -> bool: return SaveManager.get_settings().voice_instructions,
		"toggle": _toggle_voice,
	}, 1)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_look", "role": &"action", "icon": ICONS + "leaf.svg",
		"opens_page": look_page,
	})

	panel.add_tile(look_page, {
		"id": &"acc_trail", "role": &"setting", "icon": ICONS + "comet.svg",
		"explain_key": &"ui.accessibility.explain.acc_trail",
		"state": _trail_state,
		"choices": _trail_choices,
		"choose": _choose_trail,
	})
	panel.add_tile(look_page, {
		"id": &"acc_background", "role": &"setting", "icon": ICONS + "tiles.svg",
		"explain_key": &"ui.accessibility.explain.acc_background",
		"state": _background_state,
		"choices": _background_choices,
		"choose": _choose_background,
	})

	# Reset puts this game's settings back too. The calibrated reach and the
	# language stay, as before the split.
	panel.defaults_restored.connect(_restore_defaults)


# --- Language ----------------------------------------------------------------


static func _language_state() -> Dictionary:
	var locales := LocalizationManager.get_available_locales()
	return {
		"label": LocalizationManager.text("ui.accessibility.tiles.acc_lang"),
		"index": maxi(locales.find(LocalizationManager.get_locale()), 0),
		"count": locales.size(),
	}


## Each language in its own words, read from its own table, so a player lost
## in the wrong language can still find theirs.
static func _language_choices() -> Array:
	var choices: Array = []
	for code: String in LocalizationManager.get_available_locales():
		choices.append({
			"name": LocalizationManager.text_in(code, "ui.accessibility.tiles.acc_lang"),
			"detail": short_code(code),
		})
	return choices


static func _choose_language(index: int) -> void:
	var locales := LocalizationManager.get_available_locales()
	# set_locale saves the choice and emits locale_changed, which re-renders
	# the panel in the new language.
	if index < locales.size() and locales[index] != LocalizationManager.get_locale():
		LocalizationManager.set_locale(locales[index])


## "en" -> "EN", "pt-br" -> "PT": the language part of the locale code,
## uppercased, never the raw regional code.
static func short_code(code: String) -> String:
	var separator := code.find("-")
	if separator >= 0:
		code = code.substr(0, separator)
	return code.to_upper()


# --- Voice -------------------------------------------------------------------


## SaveManager applies the new value to AudioManager when it saves.
static func _toggle_voice() -> void:
	var settings := SaveManager.get_settings()
	settings.voice_instructions = not settings.voice_instructions
	SaveManager.save_settings()


# --- Look --------------------------------------------------------------------


static func _trail_state() -> Dictionary:
	var index := clampi(SaveManager.get_settings().trail_style, 0, TRAIL_KEYS.size() - 1)
	return {"label": LocalizationManager.text(TRAIL_KEYS[index]), "index": index, "count": TRAIL_KEYS.size()}


static func _trail_choices() -> Array:
	var choices: Array = []
	for i in TRAIL_KEYS.size():
		choices.append({"name": LocalizationManager.text(TRAIL_KEYS[i]), "visual": _trail_visual(i)})
	return choices


static func _choose_trail(index: int) -> void:
	SaveManager.get_settings().trail_style = clampi(index, 0, TRAIL_KEYS.size() - 1)
	SaveManager.save_settings()


static func _background_state() -> Dictionary:
	var index := clampi(SaveManager.get_settings().background_style, 0, BACKGROUND_KEYS.size() - 1)
	return {"label": LocalizationManager.text(BACKGROUND_KEYS[index]), "index": index, "count": BACKGROUND_KEYS.size()}


static func _background_choices() -> Array:
	var choices: Array = []
	for i in BACKGROUND_KEYS.size():
		choices.append({"name": LocalizationManager.text(BACKGROUND_KEYS[i]), "visual": _background_visual(i)})
	return choices


static func _choose_background(index: int) -> void:
	SaveManager.get_settings().background_style = clampi(index, 0, BACKGROUND_KEYS.size() - 1)
	SaveManager.save_settings()


static func _restore_defaults() -> void:
	var defaults := GameSettings.new()
	var settings := SaveManager.get_settings()
	settings.voice_instructions = defaults.voice_instructions
	settings.trail_style = defaults.trail_style
	settings.background_style = defaults.background_style
	SaveManager.save_settings()


## A still comet in the trail's colours: a tapering streak into a bright head.
static func _trail_visual(style: int) -> Control:
	var swatch := TrailSwatch.new()
	swatch.palette = HandTrailScript.STYLES[clampi(style, 0, HandTrailScript.STYLES.size() - 1)]
	swatch.custom_minimum_size = Vector2(300, 80)
	swatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return swatch


## A crop of the background tile itself, framed so it reads as a sample.
static func _background_visual(index: int) -> Control:
	var sample := TextureRect.new()
	sample.texture = BACKGROUND_TEXTURES[clampi(index, 0, BACKGROUND_TEXTURES.size() - 1)]
	sample.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sample.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	sample.custom_minimum_size = Vector2(220, 150)
	sample.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return sample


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
