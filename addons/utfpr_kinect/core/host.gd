## What the module asks of the game it runs in: words, narration and sounds.
##
## Module screens never name a game autoload. They call these static functions,
## and each one runs a replaceable hook. A host game sets the hooks once at
## startup (see set_hook); a host that sets none still gets working screens:
##
##   text(key)                    the module's own tables in
##                                addons/utfpr_kinect/locales/<code>.json
##   has_text(key)                whether those tables know the key
##   play_instruction(id)         nothing
##   stop_instruction()           nothing
##   set_narration_enabled(on)    nothing
##   play_sfx(id)                 nothing
##
## Narration ids are semantic ("calibration_left", "lobby_raise_hand"). The
## host decides what each one says; the default hooks stay silent.
##
## Screens re-read their words on [signal Events.locale_changed]. A host that
## switches language calls notify_locale_changed(code) after the switch.
class_name UTFKctHost
extends RefCounted

const LOCALES_DIRECTORY := "res://addons/utfpr_kinect/locales"
const FALLBACK_LOCALE := "en"

const HOOK_TEXT := &"text"
const HOOK_HAS_TEXT := &"has_text"
const HOOK_PLAY_INSTRUCTION := &"play_instruction"
const HOOK_STOP_INSTRUCTION := &"stop_instruction"
const HOOK_SET_NARRATION_ENABLED := &"set_narration_enabled"
const HOOK_PLAY_SFX := &"play_sfx"
const HOOKS: Array[StringName] = [
	HOOK_TEXT, HOOK_HAS_TEXT, HOOK_PLAY_INSTRUCTION, HOOK_STOP_INSTRUCTION,
	HOOK_SET_NARRATION_ENABLED, HOOK_PLAY_SFX,
]


## Holds the module's one host-facing signal. Static classes cannot declare
## signals, so screens connect to [member events] instead.
class Events extends RefCounted:
	signal locale_changed(code: String)


static var events: Events = Events.new()

static var _hooks: Dictionary = {}
## code -> flat {dot.key -> String}, loaded on first use.
static var _tables: Dictionary = {}
static var _tables_loaded: bool = false
## The language the default text hook reads. Empty: follow TranslationServer.
static var _locale: String = ""


# --- Hooks -------------------------------------------------------------------


## Replaces one hook. [param hook] is one of [constant HOOKS]; an invalid
## Callable puts the default back.
static func set_hook(hook: StringName, callable: Callable) -> void:
	if not HOOKS.has(hook):
		push_warning("UTFKctHost: unknown hook \"%s\"." % hook)
		return
	if callable.is_valid():
		_hooks[hook] = callable
	else:
		_hooks.erase(hook)


## Every hook the host set, by name. Tests save and restore them with
## set_hooks.
static func get_hooks() -> Dictionary:
	return _hooks.duplicate()


static func set_hooks(hooks: Dictionary) -> void:
	_hooks = {}
	for hook: StringName in hooks:
		set_hook(hook, hooks[hook])


## Back to the defaults: no hooks and the locale following TranslationServer.
static func reset() -> void:
	_hooks = {}
	_locale = ""


# --- Calls the module makes ---------------------------------------------------


## The words for a key in the current language. Formatted strings come back
## raw; the caller formats.
static func text(key: String) -> String:
	var hook: Callable = _hooks.get(HOOK_TEXT, Callable())
	if hook.is_valid():
		return str(hook.call(key))
	return default_text(key)


static func has_text(key: String) -> bool:
	var hook: Callable = _hooks.get(HOOK_HAS_TEXT, Callable())
	if hook.is_valid():
		return bool(hook.call(key))
	var tables := module_tables()
	return (tables.get(get_locale(), {}) as Dictionary).has(key) \
		or (tables.get(FALLBACK_LOCALE, {}) as Dictionary).has(key)


static func play_instruction(id: StringName) -> void:
	_call(HOOK_PLAY_INSTRUCTION, [id])


static func stop_instruction() -> void:
	_call(HOOK_STOP_INSTRUCTION, [])


static func set_narration_enabled(enabled: bool) -> void:
	_call(HOOK_SET_NARRATION_ENABLED, [enabled])


static func play_sfx(id: StringName) -> void:
	_call(HOOK_PLAY_SFX, [id])


static func _call(hook: StringName, args: Array) -> void:
	var callable: Callable = _hooks.get(hook, Callable())
	if callable.is_valid():
		callable.callv(args)


# --- Language ----------------------------------------------------------------


## Tells every open module screen to re-read its words. Also sets the language
## the default text hook reads, when the module ships that code.
static func notify_locale_changed(code: String) -> void:
	if module_tables().has(code):
		_locale = code
	events.locale_changed.emit(code)


## Pins the default text hook to one of the module's codes ("en", "pt-br",
## "de"), or "" to follow TranslationServer again.
static func set_locale(code: String) -> void:
	_locale = code if module_tables().has(code) else ""
	events.locale_changed.emit(get_locale())


## The code the default text hook reads: the pinned one, else the
## TranslationServer locale mapped onto a module table, else English.
static func get_locale() -> String:
	if not _locale.is_empty():
		return _locale
	return match_locale(TranslationServer.get_locale(), module_tables().keys())


## "pt_BR" -> "pt-br", "de_AT" -> "de", anything unshipped -> "en".
static func match_locale(system: String, available: Array) -> String:
	var code := system.to_lower().replace("_", "-")
	if available.has(code):
		return code
	var language := code.get_slice("-", 0)
	if available.has(language):
		return language
	for candidate: String in available:
		if candidate.get_slice("-", 0) == language:
			return candidate
	return FALLBACK_LOCALE


## The module's own words: code -> flat {dot.key -> String}. A host
## localization layer can merge these under its own tables.
static func module_tables() -> Dictionary:
	if not _tables_loaded:
		_tables_loaded = true
		_tables = _load_tables(LOCALES_DIRECTORY)
	return _tables


## The module tables' value for a key: current language, then English, then the
## key itself.
static func default_text(key: String) -> String:
	var tables := module_tables()
	var active: Dictionary = tables.get(get_locale(), {})
	if active.has(key):
		return str(active[key])
	var english: Dictionary = tables.get(FALLBACK_LOCALE, {})
	if english.has(key):
		return str(english[key])
	return key


static func _load_tables(directory: String) -> Dictionary:
	var tables := {}
	var dir := DirAccess.open(directory)
	if dir == null:
		push_warning("UTFKctHost: %s could not be opened. Module text falls back to keys." % directory)
		return tables
	for file_name in dir.get_files():
		# Exported builds list remapped or imported names; only .json is read.
		if not file_name.ends_with(".json"):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory + "/" + file_name))
		if parsed is Dictionary:
			tables[file_name.get_basename()] = flatten(parsed)
		else:
			push_warning("UTFKctHost: %s is not a JSON object." % file_name)
	return tables


## Nested JSON to one dictionary of dot-key -> String. Non-string leaves are
## skipped.
static func flatten(data: Dictionary, prefix: String = "") -> Dictionary:
	var flat := {}
	for key: String in data:
		var path := key if prefix.is_empty() else "%s.%s" % [prefix, key]
		var value: Variant = data[key]
		if value is Dictionary:
			flat.merge(flatten(value, path))
		elif value is String:
			flat[path] = value
	return flat
