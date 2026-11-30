## This game's own settings, added to the module's settings panel. They go through SaveManager, never the module profile.
class_name GameSettingsPages
extends RefCounted

const ICONS := "res://assets/ui/theme/icons/"
const UiIcons = preload("res://data/ui_icons.gd")
const VISUALS := preload("res://minigames/energy_slice/energy_slice_visuals.gd")
const SliceConfig = preload("res://minigames/energy_slice/energy_slice_config.gd")
const HandTrail = preload("res://minigames/energy_slice/hand_trail.gd")
## In picker order: how many pixels each hand size tile adds.
const HAND_STEPS: Array[int] = [-20, -5, 5, 20]
const VOLUME_STEP := 10
## The props each model style sample shows, left to right.
const SAMPLE_KINDS: Array[StringName] = [&"oil", &"wind", &"solar"]
## In GameSettings.DIFFICULTIES order: how the items move at that difficulty.
const DIFFICULTY_DETAILS: Array[StringName] = [
	&"ui.accessibility.difficulty_detail.easy",
	&"ui.accessibility.difficulty_detail.normal",
	&"ui.accessibility.difficulty_detail.hard",
]


## Adds the settings for the whole game to the second page, and a third page for the settings that only reach some games.
static func install(panel: UTFKctAccessibilityUI) -> void:
	if panel == null:
		return
	var game_page := panel.add_page(&"ui.accessibility.subtitle_look", 3, &"ui.accessibility.back")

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
		"id": &"acc_difficulty", "role": &"setting", "icon": UiIcons.path("gi_target.png"),
		"explain_key": &"ui.accessibility.explain.acc_difficulty",
		"state": _difficulty_state,
		"choices": _difficulty_choices,
		"choose": _choose_difficulty,
	}, 1)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_sound", "role": &"setting", "icon": ICONS + "gi_sound_on.png",
		"state": _sound_state,
		"choices": _sound_choices,
		"choose": _choose_sound,
		"keep_open": true,
		"picker_columns": 4,
		"picker_side": func() -> Control: return SoundLevels.new(),
	}, 2)
	# The title is always in OpenDyslexic, so a player who needs it can recognise the tile before turning it on.
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_dyslexic_font", "role": &"toggle", "icon": ICONS + "letters.svg",
		"title_font": GameFonts.dyslexic_font(),
		"title_font_size": GameFonts.TITLE_SIZE,
		"value": func() -> bool: return SaveManager.get_settings().dyslexic_font,
		"toggle": _toggle_dyslexic_font,
	}, 3)
	# The cursor size reaches every game: the hand cursor, its selector, the menus' hand marker and Energy Slice's sphere.
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_slice_hand", "role": &"setting", "icon": ICONS + "touch_hand_open.svg",
		"state": _hand_size_state,
		"choices": _hand_size_choices,
		"choose": _choose_hand_size,
		"keep_open": true,
		"picker_side": func() -> Control: return HandSizePreview.new(),
	}, 3)
	panel.add_tile(UTFKctAccessibilityUI.PAGE_ACTIONS, {
		"id": &"acc_look", "role": &"nav", "icon": ICONS + "tiles.svg",
		"opens_page": game_page,
	})

	panel.add_tile(game_page, {
		"id": &"acc_trail", "role": &"setting", "icon": ICONS + "comet.svg",
		"explain_key": &"ui.accessibility.explain.acc_trail",
		"state": _trail_state,
		"choices": _trail_choices,
		"choose": _choose_trail,
	})
	panel.add_tile(game_page, {
		"id": &"acc_models", "role": &"setting", "icon": ICONS + "leaf.svg",
		"explain_key": &"ui.accessibility.explain.acc_models",
		"state": _models_state,
		"choices": _models_choices,
		"choose": _choose_models,
	})
	panel.add_tile(game_page, {
		"id": &"acc_extra_graphics", "role": &"toggle", "icon": UiIcons.path("gi_contrast.png"),
		"note_key": &"ui.accessibility.note.acc_extra_graphics",
		"value": func() -> bool: return SaveManager.get_settings().extra_graphics,
		"toggle": _toggle_extra_graphics,
	})
	panel.add_tile(game_page, {
		"id": &"acc_background", "role": &"setting", "icon": ICONS + "tiles.svg",
		"explain_key": &"ui.accessibility.explain.acc_background",
		"state": _background_state,
		"choices": _background_choices,
		"choose": _choose_background,
	})
	panel.add_tile(game_page, {
		"id": &"acc_sort_hard_items", "role": &"toggle", "icon": ICONS + "bin.svg",
		"note_key": &"ui.accessibility.note.acc_sort_hard_items",
		"value": func() -> bool: return SaveManager.get_settings().sort_it_remove_hard_items,
		"toggle": _toggle_sort_hard_items,
	})
	panel.add_tile(game_page, {
		"id": &"acc_traffic_one_signal", "role": &"toggle", "icon": ICONS + "traffic_light.svg",
		"note_key": &"ui.accessibility.note.acc_traffic_one_signal",
		"value": func() -> bool: return SaveManager.get_settings().traffic_one_signal,
		"toggle": _toggle_traffic_one_signal,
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
	return {"label": LocalizationManager.text(trails[index]["key"]), "index": index, "count": trails.size(),
		"detail": LocalizationManager.text(&"ui.accessibility.note.acc_slice_hand")}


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
	return {"label": LocalizationManager.text(backgrounds[index]["key"]), "index": index, "count": backgrounds.size(),
		"detail": LocalizationManager.text(&"ui.accessibility.note.acc_background")}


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
	return {"label": LocalizationManager.text(difficulties[index]["key"]), "index": index, "count": difficulties.size(),
		"detail": LocalizationManager.text(&"ui.accessibility.note.acc_difficulty")}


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
	return {"label": LocalizationManager.text(styles[index]["key"]), "index": index, "count": styles.size(),
		"detail": LocalizationManager.text(&"ui.accessibility.note.acc_slice_hand")}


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


## No index: no step is the current one, so the picker marks none of them.
static func _hand_size_state() -> Dictionary:
	return {
		"label": hand_size_text(SaveManager.get_settings().slice_hand_size),
		"index": -1,
		"count": HAND_STEPS.size(),
	}


static func _hand_size_choices() -> Array:
	var choices: Array = []
	for step: int in HAND_STEPS:
		choices.append({"name": "%+d" % step})
	return choices


static func _choose_hand_size(index: int) -> void:
	var settings := SaveManager.get_settings()
	settings.slice_hand_size = clampi(settings.slice_hand_size + HAND_STEPS[index],
		SliceConfig.HAND_SIZE_MIN, SliceConfig.HAND_SIZE_MAX)
	SaveManager.save_settings()


## No index: no choice is the current one, so the picker marks none of them.
static func _sound_state() -> Dictionary:
	var settings := SaveManager.get_settings()
	return {
		"label": volume_text(settings.volume),
		"detail": LocalizationManager.text(&"ui.accessibility.sound_status") % [settings.music_volume, _on_off_text(settings.voice_instructions)],
		"index": -1,
		"count": 5,
	}


## In four columns: main volume and music down and up, then the voice on or off, slower and faster.
static func _sound_choices() -> Array:
	var volume_name := LocalizationManager.text(&"ui.accessibility.volume_label")
	var music_name := LocalizationManager.text(&"ui.accessibility.music_label")
	var speed_name := LocalizationManager.text(&"ui.accessibility.voice_speed_label")
	return [
		{"name": "-%d%%" % VOLUME_STEP, "detail": volume_name},
		{"name": "+%d%%" % VOLUME_STEP, "detail": volume_name},
		{"name": "-%d%%" % VOLUME_STEP, "detail": music_name},
		{"name": "+%d%%" % VOLUME_STEP, "detail": music_name},
		{
			"name": LocalizationManager.text(&"ui.accessibility.tiles.acc_narration"),
			"detail": LocalizationManager.text(&"ui.accessibility.note.acc_narration"),
			"visual": VoiceState.new(),
		},
		{"name": "-%d%%" % GameSettings.VOICE_SPEED_STEP, "detail": speed_name},
		{"name": "+%d%%" % GameSettings.VOICE_SPEED_STEP, "detail": speed_name},
	]


static func _choose_sound(index: int) -> void:
	var settings := SaveManager.get_settings()
	match index:
		0:
			set_level(&"volume", settings.volume - VOLUME_STEP)
		1:
			set_level(&"volume", settings.volume + VOLUME_STEP)
		2:
			set_level(&"music_volume", settings.music_volume - VOLUME_STEP)
		3:
			set_level(&"music_volume", settings.music_volume + VOLUME_STEP)
		4:
			_toggle_voice()
		5:
			set_voice_speed(settings.voice_speed - GameSettings.VOICE_SPEED_STEP)
		6:
			set_voice_speed(settings.voice_speed + GameSettings.VOICE_SPEED_STEP)


static func set_voice_speed(percent: int) -> void:
	SaveManager.get_settings().voice_speed = clampi(percent, -GameSettings.VOICE_SPEED_LIMIT, GameSettings.VOICE_SPEED_LIMIT)
	SaveManager.save_settings()


static func voice_speed_text(percent: int) -> String:
	return ("+" if percent > 0 else "") + volume_text(percent)


## Sets a level setting, volume, music_volume or voice_volume, in percent.
static func set_level(property: StringName, percent: int) -> void:
	SaveManager.get_settings().set(property, clampi(percent, 0, 100))
	SaveManager.save_settings()


static func volume_text(percent: int) -> String:
	return LocalizationManager.text(&"ui.accessibility.volume_value") % percent


static func _on_off_text(on: bool) -> String:
	return LocalizationManager.text(&"ui.accessibility.on" if on else &"ui.accessibility.off")


## The setting shown as the hand's real height on screen at 1080 p.
static func hand_size_text(cursor_size: int) -> String:
	return LocalizationManager.text(&"ui.accessibility.hand_size_value") % roundi(GlobalSettings.hand_pixels_for(cursor_size))


## The dyslexia font stays as it is, like the language: a player who needs it could not read the screen to turn it back on.
static func _restore_defaults() -> void:
	var defaults := GameSettings.new()
	var settings := SaveManager.get_settings()
	settings.voice_instructions = defaults.voice_instructions
	settings.volume = defaults.volume
	settings.music_volume = defaults.music_volume
	settings.voice_volume = defaults.voice_volume
	settings.voice_speed = defaults.voice_speed
	settings.trail_style = defaults.trail_style
	settings.background_style = defaults.background_style
	settings.difficulty = defaults.difficulty
	settings.sort_it_remove_hard_items = defaults.sort_it_remove_hard_items
	settings.traffic_one_signal = defaults.traffic_one_signal
	settings.model_style = defaults.model_style
	settings.extra_graphics = defaults.extra_graphics
	settings.slice_hand_size = defaults.slice_hand_size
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


## The voice setting's live state, drawn on its picker tile, which stays open across presses.
class VoiceState extends Label:
	func _ready() -> void:
		theme_type_variation = &"AccentLabel"
		horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		SaveManager.settings_changed.connect(_show)
		_show(SaveManager.get_settings())

	func _show(settings: GameSettings) -> void:
		text = GameSettingsPages._on_off_text(settings.voice_instructions)


## Every level, each named over its slider. Follows every press.
class SoundLevels extends VBoxContainer:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_constant_override(&"separation", 8)
		add_child(LevelCaption.new(&"ui.accessibility.volume_label", &"volume"))
		add_child(LevelBar.new(&"volume", "VolumeBar"))
		add_child(LevelCaption.new(&"ui.accessibility.music_label", &"music_volume"))
		add_child(LevelBar.new(&"music_volume", "MusicBar"))
		add_child(LevelCaption.new(&"ui.accessibility.voice_label", &"voice_volume"))
		add_child(LevelBar.new(&"voice_volume", "VoiceBar"))
		add_child(SpeedCaption.new())


class SpeedCaption extends Label:
	func _ready() -> void:
		name = "VoiceSpeed"
		theme_type_variation = &"PageLabel"
		horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		SaveManager.settings_changed.connect(_show)
		_show(SaveManager.get_settings())

	func _show(settings: GameSettings) -> void:
		text = "%s  %s" % [LocalizationManager.text(&"ui.accessibility.voice_speed_label"),
			GameSettingsPages.voice_speed_text(settings.voice_speed)]


class LevelCaption extends Label:
	var _key: StringName
	var _property: StringName

	func _init(key: StringName, property: StringName) -> void:
		_key = key
		_property = property

	func _ready() -> void:
		theme_type_variation = &"PageLabel"
		horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		SaveManager.settings_changed.connect(_show)
		_show(SaveManager.get_settings())

	func _show(settings: GameSettings) -> void:
		text = "%s  %s" % [LocalizationManager.text(_key), GameSettingsPages.volume_text(int(settings.get(_property)))]


## A slider. The mouse drags it. A hand held on it for HAND_WAIT takes it and moves it until the hand leaves,
## so a hand passing on its way to Back changes nothing.
class LevelBar extends Control:
	const STEP := 5
	const HAND_WAIT := 0.5
	const TICK_MS := 150
	const TRACK_HEIGHT := 28.0
	const KNOB_RADIUS := 30.0

	var _property: StringName
	var _hand_held := 0.0
	var _last_tick_ms := -TICK_MS

	func _init(property: StringName, node_name: String) -> void:
		_property = property
		name = node_name

	func _ready() -> void:
		custom_minimum_size = Vector2(320.0, 72.0)
		SaveManager.settings_changed.connect(_redraw)

	func _redraw(_settings: GameSettings) -> void:
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		var press := event as InputEventMouseButton
		var drag := event as InputEventMouseMotion
		if press != null and press.pressed and press.button_index == MOUSE_BUTTON_LEFT:
			set_from_x(press.position.x)
			accept_event()
		elif drag != null and drag.button_mask & MOUSE_BUTTON_MASK_LEFT:
			set_from_x(drag.position.x)
			accept_event()

	func _process(delta: float) -> void:
		if not UTFKctInputManager.is_mouse_ignored():
			_hand_held = 0.0
			return
		var point: Variant = _hand_on_bar()
		_hand_held = _hand_held + delta if point != null else 0.0
		if point != null and _hand_held >= HAND_WAIT:
			set_from_x((get_global_transform().affine_inverse() * (point as Vector2)).x)

	func _hand_on_bar() -> Variant:
		var screen := get_viewport().get_visible_rect().size
		for hand: StringName in UTFKctInputManager.get_pointer_ids():
			if UTFKctInputManager.is_hand_present(hand):
				var point := UTFKctHandCursor.to_screen(UTFKctInputManager.get_hand_cursor(hand), screen)
				if get_global_rect().has_point(point):
					return point
		return null

	## Ticks as it moves, so the player hears the level they are choosing.
	func set_from_x(x: float) -> void:
		var usable := maxf(size.x - KNOB_RADIUS * 2.0, 1.0)
		var percent := roundi(snappedf(clampf((x - KNOB_RADIUS) / usable, 0.0, 1.0) * 100.0, STEP))
		if percent == int(SaveManager.get_settings().get(_property)):
			return
		GameSettingsPages.set_level(_property, percent)
		var now := Time.get_ticks_msec()
		if now - _last_tick_ms >= TICK_MS:
			_last_tick_ms = now
			AudioManager.play_sfx(&"confirm")

	func _draw() -> void:
		var ink := get_theme_color(&"text_dark", &"GameColors")
		var fill := get_theme_color(&"accent", &"GameColors")
		var mid := size.y * 0.5
		var usable := maxf(size.x - KNOB_RADIUS * 2.0, 1.0)
		var at := KNOB_RADIUS + usable * int(SaveManager.get_settings().get(_property)) / 100.0
		var track := StyleBoxFlat.new()
		track.set_corner_radius_all(int(TRACK_HEIGHT * 0.5))
		track.set_border_width_all(4)
		track.border_color = ink
		track.bg_color = get_theme_color(&"background", &"GameColors")
		draw_style_box(track, Rect2(KNOB_RADIUS - TRACK_HEIGHT * 0.5, mid - TRACK_HEIGHT * 0.5, usable + TRACK_HEIGHT, TRACK_HEIGHT))
		var filled := track.duplicate() as StyleBoxFlat
		filled.bg_color = fill
		draw_style_box(filled, Rect2(KNOB_RADIUS - TRACK_HEIGHT * 0.5, mid - TRACK_HEIGHT * 0.5, at - KNOB_RADIUS + TRACK_HEIGHT, TRACK_HEIGHT))
		draw_circle(Vector2(at, mid), KNOB_RADIUS, ink)
		draw_circle(Vector2(at, mid), KNOB_RADIUS - 6.0, fill)


## The hand sphere at the size Energy Slice draws it, in the player's trail colours, with its value. Follows every press.
class HandSizePreview extends VBoxContainer:
	var _sphere := Control.new()
	var _trail := HandTrail.new()
	var _value := Label.new()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_constant_override(&"separation", 0)
		_sphere.name = "Sphere"
		_sphere.custom_minimum_size = Vector2.ONE * GlobalSettings.hand_pixels_for(SliceConfig.HAND_SIZE_MAX) * 1.2
		_sphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sphere.add_child(_trail)
		add_child(_sphere)
		_value.name = "Value"
		_value.theme_type_variation = &"ScreenTitleLabel"
		_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_value)
		SaveManager.settings_changed.connect(_show)
		_show(SaveManager.get_settings())

	func _process(delta: float) -> void:
		_trail.feed(_sphere.size * 0.5, delta)

	func _show(settings: GameSettings) -> void:
		_value.text = GameSettingsPages.hand_size_text(settings.slice_hand_size)
		_trail.set_style(settings.trail_style, true)
		_trail.sphere_diameter = GlobalSettings.hand_pixels_for(settings.slice_hand_size)
		_trail.sphere_fill = inverse_lerp(float(SliceConfig.HAND_SIZE_MIN), float(SliceConfig.HAND_SIZE_MAX),
			float(settings.slice_hand_size))
