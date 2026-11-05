## Swaps every font the game draws with for OpenDyslexic Bold, and back.
##
## The swap edits the loaded themes in memory and never saves them, so the
## files on disk keep the normal fonts. It covers the project theme (and the
## module's, when it points elsewhere), the engine default theme the debug
## overlay uses, and ThemeDB.fallback_font, which the minigames draw with.
class_name GameFonts
extends RefCounted

const DYSLEXIC: Font = preload("res://assets/ui/theme/fonts/OpenDyslexic-Bold.otf")
## OpenDyslexic sets wider and taller than the theme fonts at the same size, so
## sizes shrink to keep tile text inside its tile.
const SIZE_SCALE := 0.8
## A tile title (TileTitleLabel, 34) at SIZE_SCALE, for the one title that is always in OpenDyslexic.
const TITLE_SIZE := 27

static var _active := false
static var _fallback: Font = null
## Theme -> {"fonts": [[name, type, Font]], "sizes": [[name, type, int]], "default_font", "default_size"}.
static var _saved: Dictionary = {}


static func is_active() -> bool:
	return _active


## Turns the dyslexia font on or off. Calling it with the current state does nothing.
static func apply(enabled: bool) -> void:
	if enabled == _active:
		return
	_active = enabled
	if enabled:
		_fallback = ThemeDB.fallback_font
		ThemeDB.fallback_font = DYSLEXIC
		for theme in _themes():
			_swap_in(theme)
	else:
		ThemeDB.fallback_font = _fallback
		for theme: Theme in _saved:
			_restore(theme)
		_saved.clear()
	_refresh()


## The font a label shows when the swap is on, whatever the setting is now.
static func dyslexic_font() -> Font:
	return DYSLEXIC


static func _themes() -> Array[Theme]:
	var themes: Array[Theme] = []
	for theme: Theme in [ThemeDB.get_project_theme(), UTFKctSettings.ui_theme(), ThemeDB.get_default_theme()]:
		if theme != null and not themes.has(theme):
			themes.append(theme)
	return themes


static func _swap_in(theme: Theme) -> void:
	var saved := {"fonts": [], "sizes": [], "default_font": theme.default_font,
		"default_size": theme.default_font_size if theme.has_default_font_size() else -1}
	theme.set_block_signals(true)
	for type: StringName in theme.get_font_type_list():
		for font_name: StringName in theme.get_font_list(type):
			saved["fonts"].append([font_name, type, theme.get_font(font_name, type)])
			theme.set_font(font_name, type, DYSLEXIC)
	for type: StringName in theme.get_font_size_type_list():
		for size_name: StringName in theme.get_font_size_list(type):
			var size := theme.get_font_size(size_name, type)
			saved["sizes"].append([size_name, type, size])
			theme.set_font_size(size_name, type, _scaled(size))
	theme.default_font = DYSLEXIC
	if theme.has_default_font_size():
		theme.default_font_size = _scaled(theme.default_font_size)
	theme.set_block_signals(false)
	_saved[theme] = saved
	theme.emit_changed()


static func _restore(theme: Theme) -> void:
	var saved: Dictionary = _saved[theme]
	theme.set_block_signals(true)
	for entry: Array in saved["fonts"]:
		theme.set_font(entry[0], entry[1], entry[2])
	for entry: Array in saved["sizes"]:
		theme.set_font_size(entry[0], entry[1], entry[2])
	theme.default_font = saved["default_font"]
	if int(saved["default_size"]) > 0:
		theme.default_font_size = int(saved["default_size"])
	theme.set_block_signals(false)
	theme.emit_changed()


static func _scaled(size: int) -> int:
	return maxi(1, roundi(size * SIZE_SCALE))


## Controls cache their theme items, so every one on screen re-reads them.
static func _refresh() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		tree.root.propagate_notification(Control.NOTIFICATION_THEME_CHANGED)
