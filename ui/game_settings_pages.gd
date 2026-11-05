## This game's own settings, added to the module's settings panel. They go through SaveManager, never the module profile.
class_name GameSettingsPages
extends RefCounted

const ICONS := "res://assets/ui/theme/icons/"
const VISUALS := preload("res://minigames/energy_slice/energy_slice_visuals.gd")
## The props each model style sample shows, left to right.
const SAMPLE_KINDS: Array[StringName] = [&"oil", &"wind", &"solar"]
## In GameSettings.DIFFICULTIES order: how the items move at that difficulty.
const DIFFICULTY_DETAILS: Array[StringName] = [
	&"ui.accessibility.difficulty_detail.easy",
	&"ui.accessibility.difficulty_detail.normal",
	&"ui.accessibility.difficulty_detail.hard",
]


## Adds the language, difficulty and voice tiles and the look page, with the font tile, to [param panel].
static func install(panel: UTFKctAccessibilityUI) -> void:
	if panel == null:
		return
	var look_page := panel.add_page(&"ui.accessibility.subtitle_look", 3)

	# The tile reads the same in every language, so a player lost in the wrong one can still find it.
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_lang", "role": &"setting", "icon": ICONS + "globe.svg",
		"title_key": &"ui.accessibility.language",
		"explain_key": &"ui.accessibility.explain.acc_lang",
		"state": _language_state,
		"choices": _language_choices,
		"choose": _choose_language,
	}, 0)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_difficulty", "role": &"setting", "icon": ICONS + "gi_target.png",
		"explain_key": &"ui.accessibility.explain.acc_difficulty",
		"state": _difficulty_state,
		"choices": _difficulty_choices,
		"choose": _choose_difficulty,
	}, 1)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_sort_hard_items", "role": &"toggle", "icon": ICONS + "bin.svg",
		"note_key": &"ui.accessibility.note.acc_sort_hard_items",
		"value": func() -> bool: return SaveManager.get_settings().sort_it_remove_hard_items,
		"toggle": _toggle_sort_hard_items,
	}, 2)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_narration", "role": &"toggle", "icon": ICONS + "gi_sound_on.png",
		"note_key": &"ui.accessibility.note.acc_narration",
		"value": func() -> bool: return SaveManager.get_settings().voice_instructions,
		"toggle": _toggle_voice,
	}, 3)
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
	panel.add_tile(look_page, {
		"id": &"acc_models", "role": &"setting", "icon": ICONS + "leaf.svg",
		"explain_key": &"ui.accessibility.explain.acc_models",
		"state": _models_state,
		"choices": _models_choices,
		"choose": _choose_models,
	})
	panel.add_tile(look_page, {
		"id": &"acc_extra_graphics", "role": &"toggle", "icon": ICONS + "gi_contrast.png",
		"note_key": &"ui.accessibility.note.acc_extra_graphics",
		"value": func() -> bool: return SaveManager.get_settings().extra_graphics,
		"toggle": _toggle_extra_graphics,
	})
	panel.add_tile(look_page, {
		"id": &"acc_traffic_one_signal", "role": &"toggle", "icon": ICONS + "traffic_light.svg",
		"note_key": &"ui.accessibility.note.acc_traffic_one_signal",
		"value": func() -> bool: return SaveManager.get_settings().traffic_one_signal,
		"toggle": _toggle_traffic_one_signal,
	})
	# The title is always in OpenDyslexic, so a player who needs it can recognise the tile before turning it on.
	panel.add_tile(look_page, {
		"id": &"acc_dyslexic_font", "role": &"toggle", "icon": ICONS + "letters.svg",
		"title_font": GameFonts.dyslexic_font(),
		"title_font_size": GameFonts.TITLE_SIZE,
		"value": func() -> bool: return SaveManager.get_settings().dyslexic_font,
		"toggle": _toggle_dyslexic_font,
	})

	# Reset puts this game's settings back too. The calibrated reach and the language stay.
	panel.defaults_restored.connect(_restore_defaults)


static func _language_state() -> Dictionary:
	var locales := LocalizationManager.get_available_locales()
	return {
		"label": LocalizationManager.text("ui.accessibility.tiles.acc_lang"),
		"index": maxi(locales.find(LocalizationManager.get_locale()), 0),
		"count": locales.size(),
	}


## Each language in its own words, so a player lost in the wrong language can still find theirs.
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
	if index < locales.size() and locales[index] != LocalizationManager.get_locale():
		LocalizationManager.set_locale(locales[index])


## "en" -> "EN", "pt-br" -> "PT": the language part only, never the regional code.
static func short_code(code: String) -> String:
	var separator := code.find("-")
	if separator >= 0:
		code = code.substr(0, separator)
	return code.to_upper()


static func _toggle_sort_hard_items() -> void:
	var settings := SaveManager.get_settings()
	settings.sort_it_remove_hard_items = not settings.sort_it_remove_hard_items
	SaveManager.save_settings()


## SaveManager applies the new value to AudioManager when it saves.
static func _toggle_voice() -> void:
	var settings := SaveManager.get_settings()
	settings.voice_instructions = not settings.voice_instructions
	SaveManager.save_settings()


static func _trail_state() -> Dictionary:
	var trails := GameSettings.TRAILS
	var index := clampi(SaveManager.get_settings().trail_style, 0, trails.size() - 1)
	return {"label": LocalizationManager.text(trails[index]["key"]), "index": index, "count": trails.size()}


static func _trail_choices() -> Array:
	var choices: Array = []
	for i in GameSettings.TRAILS.size():
		choices.append({"name": LocalizationManager.text(GameSettings.TRAILS[i]["key"]), "visual": _trail_visual(i)})
	return choices


static func _choose_trail(index: int) -> void:
	SaveManager.get_settings().trail_style = clampi(index, 0, GameSettings.TRAILS.size() - 1)
	SaveManager.save_settings()


static func _background_state() -> Dictionary:
	var backgrounds := GameSettings.BACKGROUNDS
	var index := clampi(SaveManager.get_settings().background_style, 0, backgrounds.size() - 1)
	return {"label": LocalizationManager.text(backgrounds[index]["key"]), "index": index, "count": backgrounds.size()}


static func _background_choices() -> Array:
	var choices: Array = []
	for i in GameSettings.BACKGROUNDS.size():
		choices.append({"name": LocalizationManager.text(GameSettings.BACKGROUNDS[i]["key"]), "visual": _background_visual(i)})
	return choices


static func _choose_background(index: int) -> void:
	SaveManager.get_settings().background_style = clampi(index, 0, GameSettings.BACKGROUNDS.size() - 1)
	SaveManager.save_settings()


static func _difficulty_state() -> Dictionary:
	var difficulties := GameSettings.DIFFICULTIES
	var index := clampi(SaveManager.get_settings().difficulty, 0, difficulties.size() - 1)
	return {"label": LocalizationManager.text(difficulties[index]["key"]), "index": index, "count": difficulties.size()}


static func _difficulty_choices() -> Array:
	var choices: Array = []
	for i in GameSettings.DIFFICULTIES.size():
		choices.append({
			"name": LocalizationManager.text(GameSettings.DIFFICULTIES[i]["key"]),
			"detail": LocalizationManager.text(DIFFICULTY_DETAILS[i]),
		})
	return choices


static func _choose_difficulty(index: int) -> void:
	SaveManager.get_settings().difficulty = clampi(index, 0, GameSettings.DIFFICULTIES.size() - 1)
	SaveManager.save_settings()


static func _models_state() -> Dictionary:
	var styles := GameSettings.MODEL_STYLES
	var index := clampi(SaveManager.get_settings().model_style, 0, styles.size() - 1)
	return {"label": LocalizationManager.text(styles[index]["key"]), "index": index, "count": styles.size()}


static func _models_choices() -> Array:
	var choices: Array = []
	for i in GameSettings.MODEL_STYLES.size():
		choices.append({"name": LocalizationManager.text(GameSettings.MODEL_STYLES[i]["key"]), "visual": _models_visual(i)})
	return choices


static func _choose_models(index: int) -> void:
	SaveManager.get_settings().model_style = clampi(index, 0, GameSettings.MODEL_STYLES.size() - 1)
	SaveManager.save_settings()


static func _toggle_extra_graphics() -> void:
	var settings := SaveManager.get_settings()
	settings.extra_graphics = not settings.extra_graphics
	SaveManager.save_settings()


static func _toggle_traffic_one_signal() -> void:
	var settings := SaveManager.get_settings()
	settings.traffic_one_signal = not settings.traffic_one_signal
	SaveManager.save_settings()


static func _toggle_dyslexic_font() -> void:
	var settings := SaveManager.get_settings()
	settings.dyslexic_font = not settings.dyslexic_font
	SaveManager.save_settings()


## The dyslexia font stays as it is, like the language: a player who needs it could not read the screen to turn it back on.
static func _restore_defaults() -> void:
	var defaults := GameSettings.new()
	var settings := SaveManager.get_settings()
	settings.voice_instructions = defaults.voice_instructions
	settings.trail_style = defaults.trail_style
	settings.background_style = defaults.background_style
	settings.difficulty = defaults.difficulty
	settings.sort_it_remove_hard_items = defaults.sort_it_remove_hard_items
	settings.traffic_one_signal = defaults.traffic_one_signal
	settings.model_style = defaults.model_style
	settings.extra_graphics = defaults.extra_graphics
	SaveManager.save_settings()


## A still comet in the trail's colours: a tapering streak into a bright head.
static func _trail_visual(style: int) -> Control:
	var swatch := TrailSwatch.new()
	swatch.palette = GameSettings.TRAILS[clampi(style, 0, GameSettings.TRAILS.size() - 1)]
	swatch.custom_minimum_size = Vector2(300, 80)
	swatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return swatch


## A crop of the background tile itself, framed so it reads as a sample.
static func _background_visual(index: int) -> Control:
	var sample := TextureRect.new()
	sample.texture = GameSettings.BACKGROUNDS[clampi(index, 0, GameSettings.BACKGROUNDS.size() - 1)]["texture"]
	sample.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sample.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	sample.custom_minimum_size = Vector2(220, 150)
	sample.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return sample


## Oil, wind and solar from one model set, lit and side by side on a clear background.
static func _models_visual(style: int) -> Control:
	var frame := SubViewportContainer.new()
	frame.stretch = true
	frame.custom_minimum_size = Vector2(300, 150)
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.size = Vector2i(300, 150)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	frame.add_child(view)

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 3.6
	camera.position = Vector3(0.0, 0.0, 10.0)
	camera.current = true
	view.add_child(camera)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("a7c9d0")
	environment.environment.ambient_light_energy = 0.75
	view.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-28.0, -24.0, 0.0)
	light.light_energy = 1.5
	view.add_child(light)

	var clamped := clampi(style, 0, GameSettings.MODEL_STYLES.size() - 1)
	for i in SAMPLE_KINDS.size():
		var prop: Node3D = VISUALS.create_target(SAMPLE_KINDS[i], clamped)
		prop.position.x = (float(i) - 1.0) * 1.15
		view.add_child(prop)
	return frame


## The picker's picture of one trail style.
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
