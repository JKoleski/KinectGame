## Headless checks for the localization layer.
##
##     godot --headless --path . --script tests/test_localization.gd
##
## Exits 0 when everything passes, 1 otherwise, matching tests/test_ui.gd so
## both drop into the same build step.
##
## What is worth testing here is the fallback chain and the key nets, not the
## words themselves:
##  - a fixture locale with half its keys deliberately gone resolves missing
##    keys to the English values, keeps the keys it has, and lookup() reports
##    which locale actually served each answer;
##  - every key referenced by code, scenes and data exists in en.json, and
##    every key in en.json is referenced somewhere, so the table can rot in
##    neither direction;
##  - every shipped locale covers exactly the en key set, in both directions,
##    and no shipped value is empty;
##  - boot uses the saved locale, then the pt-br default, and never consults
##    the host OS;
##  - set_locale() persists through SaveManager and announces itself;
##  - the settings language tile cycles the shipped locales, persists the
##    switch, and re-renders the page through its locale_changed consumer;
##  - the TTS voice selector prefers the line's language, then English, then
##    the first voice.
##
## The suite pins the autoload to English right after backing up the profile,
## so a host that booted into German (a saved locale or a German OS language)
## sees exactly the same assertions. Every content check reads a table
## directly or a fixture value; none reads "whatever the host booted with".
##
## Nothing under test is named at compile time. A --script main loop is
## compiled before the autoloads are registered, so a static reference to any
## class that says `LocalizationManager` would fail to compile that class and
## take the suite with it. Everything is loaded inside the first process frame.
extends SceneTree

const PROFILE_PATH: String = "user://profile.cfg"
const BACKUP_PATH: String = "user://profile.cfg.loctestbackup"

const LOCALES_DIRECTORY: String = "res://locales"
const FIXTURE_DIRECTORY: String = "res://tests/fixtures/locales"
const FALLBACK_LOCALE: String = "en"
const SECOND_LOCALE: String = "de"

## Source folders scanned for key references. tests/ is deliberately not in
## the list: this suite talks about keys, it does not display them.
const SCAN_FOLDERS: PackedStringArray = [
	"res://autoload", "res://data", "res://minigames", "res://scenes", "res://ui",
	"res://addons/utfpr_kinect/core", "res://addons/utfpr_kinect/ui",
]

## A quoted dotted literal under one of these domains is read as a key
## reference. Everything else in the sources ("res://...", node paths,
## plain ids) is ignored by the domain filter.
const KEY_PREFIXES: PackedStringArray = ["ui", "calibration"]

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false

var _lm: Node                 # the autoload LocalizationManager
var _fresh: Node              # a private instance for the fixture tests
var _en: Dictionary           # the flat English table
var _de: Dictionary           # the flat German table
var _referenced: Dictionary   # key -> where the reference was found


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_lm = root.get_node(^"LocalizationManager")
	_fresh = load("res://autoload/localization_manager.gd").new()
	root.add_child(_fresh)
	_en = (_lm.get("_tables") as Dictionary).get(FALLBACK_LOCALE, {})
	_de = (_lm.get("_tables") as Dictionary).get(SECOND_LOCALE, {})

	print("")
	print("=== Energy Slice localization tests ===")
	print("")

	_backup_profile()

	# Pin the autoload to English for the whole run. A host that booted into
	# German (saved locale or OS language) would otherwise make every content
	# assertion a coin flip. The profile on disk is restored from the backup
	# at the end.
	_lm.call("set_locale", FALLBACK_LOCALE)

	_test_tables_load()
	_test_boot_locale_detection()
	_test_fixture_fallback()
	_test_english_completeness()
	_test_no_orphans()
	_test_shipped_locales_match()
	_test_set_locale_persists_and_signals()
	_test_language_tile()
	_test_voice_selection()

	_restore_profile()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


func _test_tables_load() -> void:
	_begin("the manager loads the shipped tables")
	var script := load("res://autoload/localization_manager.gd") as GDScript
	_expect(script != null and script.can_instantiate(), "localization_manager.gd loads")
	var available: PackedStringArray = _lm.call("get_available_locales")
	_expect(
		available.has(FALLBACK_LOCALE) and available.has(SECOND_LOCALE) and available.has("pt-br"),
		"en, de and pt-br ship (%s)" % [available]
	)
	_expect(available.has(String(_lm.call("get_locale"))), "the active locale is one of the shipped ones")
	_expect(not _en.is_empty(), "the English table is not empty")
	_expect(not _de.is_empty(), "the German table is not empty")
	_expect(
		String(_lm.call("text", "calibration.got_it")) == str(_en["calibration.got_it"]),
		"text() agrees with the English table for a known key"
	)
	_expect(
		str(_de.get("calibration.got_it", "")) == "Geschafft",
		"the German table holds German words, not a copy of English"
	)
	_expect(
		str((_lm.get("_tables") as Dictionary).get("pt-br", {}).get("ui.accessibility.tiles.acc_lang", ""))
			== "Português",
		"the Portuguese table ships its own endonym"
	)


func _test_fixture_fallback() -> void:
	_begin("a partial fixture locale falls back to English per key")
	_fresh.call("_load_locales", FIXTURE_DIRECTORY)
	var available: PackedStringArray = _fresh.call("get_available_locales")
	_expect(available.has("en") and available.has("xx"), "the fixture locales load")

	var fired: Array = []
	_fresh.connect("locale_changed", func(code: String) -> void: fired.append(code))
	_fresh.call("set_locale", "xx")
	_expect(String(_fresh.call("get_locale")) == "xx", "the fixture locale becomes active")
	_expect(fired == ["xx"], "locale_changed fired exactly once with the new code")

	_expect(
		String(_fresh.call("text", "ui.count")) == "%d von %d",
		"a key present in xx keeps the xx value"
	)
	_expect(
		String(_fresh.call("text", "calibration.left.hint")) == "XX hint",
		"a second present key keeps its xx value"
	)
	_expect(
		String(_fresh.call("text", "ui.only_english")) == "English words",
		"a key missing from xx returns the English value"
	)
	_expect(
		String(_fresh.call("text", "calibration.left.prompt")) == "EN prompt",
		"a second missing key returns the English value"
	)

	var served: Dictionary = _fresh.call("lookup", "calibration.left.prompt")
	_expect(str(served["locale"]) == "en", "lookup reports English as the server of a fallback key")
	var served_present: Dictionary = _fresh.call("lookup", "ui.count")
	_expect(str(served_present["locale"]) == "xx", "lookup reports xx as the server of a present key")

	_expect(
		String(_fresh.call("text", "ui.not_anywhere")) == "ui.not_anywhere",
		"a key in no locale returns the key itself"
	)
	_expect(
		(_fresh.get("_missing_reported") as Dictionary).has("ui.not_anywhere"),
		"a key in no locale is logged once"
	)

	# Leave the private instance somewhere harmless; it is freed with the tree.
	_fresh.call("set_locale", "en")


func _collect_referenced_keys() -> void:
	_referenced = {}
	var literal := RegEx.create_from_string("\"([a-z][a-z0-9_]*(?:\\.[a-z0-9_]+)+)\"")
	for folder_path in SCAN_FOLDERS:
		for file_path in _files_under(folder_path):
			var source := FileAccess.get_file_as_string(file_path)
			for found in literal.search_all(source):
				var candidate := found.get_string(1)
				if _is_localization_key(candidate):
					_referenced[candidate] = file_path.get_file()

	# The narration id -> key mapping is itself a set of references.
	var keys: Dictionary = load("res://data/narration_texts.gd").get_script_constant_map()["KEYS"]
	for id: String in keys:
		_referenced[str(keys[id])] = "narration_texts.gd"

	var access: Dictionary = load("res://addons/utfpr_kinect/ui/accessibility_ui.gd").get_script_constant_map()
	for source: Array in [access["SETTING_TILES"], access["ACTION_TILES"], access["LOOK_TILES"]]:
		for entry: Dictionary in source:
			_referenced["ui.accessibility.tiles.%s" % String(entry["id"])] = "accessibility_ui.gd"


func _is_localization_key(candidate: String) -> bool:
	for prefix in KEY_PREFIXES:
		if candidate.begins_with(prefix + "."):
			return true
	return false


func _test_english_completeness() -> void:
	_begin("every key referenced by code, scenes and data exists in en.json")
	_collect_referenced_keys()
	_expect(
		_referenced.size() >= 60,
		"the reference net found something worth checking (%d keys)" % _referenced.size()
	)
	var missing: PackedStringArray = []
	for key: String in _referenced:
		if not _en.has(key):
			missing.append("%s (at %s)" % [key, _referenced[key]])
	_expect(missing.is_empty(), "every referenced key is in en.json (%s)" % [missing])


func _test_no_orphans() -> void:
	_begin("every key in en.json is referenced somewhere")
	var orphans: PackedStringArray = []
	for key: String in _en:
		if not _referenced.has(key):
			orphans.append(key)
	_expect(orphans.is_empty(), "en.json has no orphan keys (%s)" % [orphans])


func _test_shipped_locales_match() -> void:
	_begin("every shipped locale covers exactly the en key set")
	var tables: Dictionary = _lm.get("_tables")
	_expect(tables.size() >= 3, "at least three locales are shipped (%s)" % [tables.keys()])
	for code: String in tables:
		var table: Dictionary = tables[code]
		var missing: PackedStringArray = []
		var extra: PackedStringArray = []
		for key: String in _en:
			if not table.has(key):
				missing.append(key)
		for key: String in table:
			if not _en.has(key):
				extra.append(key)
		_expect(missing.is_empty(), "%s covers every en key (%s)" % [code, missing])
		_expect(extra.is_empty(), "%s has no key en lacks (%s)" % [code, extra])

	var empty: PackedStringArray = []
	for code: String in tables:
		var table: Dictionary = tables[code]
		for key: String in table:
			if str(table[key]).strip_edges().is_empty():
				empty.append("%s: %s" % [code, key])
	_expect(empty.is_empty(), "no shipped value is empty (%s)" % [empty])


## Boot locale choice: a saved choice wins, and a fresh save boots the game's
## default, Brazilian Portuguese, whatever the host OS reports. The decision
## under test is `_initial_locale` against the real shipped set and against a
## fixture set that ships no pt-br at all.
func _test_boot_locale_detection() -> void:
	_begin("boot uses the saved choice, else the pt-br default, never the OS")
	# The backup at the top of the run holds the original; removing the file
	# here is what a fresh install looks like to the manager.
	if FileAccess.file_exists(PROFILE_PATH):
		DirAccess.remove_absolute(PROFILE_PATH)
	_expect(
		String(_lm.call("_initial_locale")) == "pt-br",
		"a fresh save boots pt-br (got %s)" % String(_lm.call("_initial_locale"))
	)

	# A saved choice the game ships wins over the default. Written straight to
	# the profile so the test does not depend on set_locale's signalling.
	root.get_node(^"SaveManager").call("save_locale", SECOND_LOCALE)
	_expect(
		String(_lm.call("_initial_locale")) == SECOND_LOCALE,
		"a saved choice wins over the default"
	)
	root.get_node(^"SaveManager").call("save_locale", FALLBACK_LOCALE)
	_expect(
		String(_lm.call("_initial_locale")) == FALLBACK_LOCALE,
		"including when the saved choice is English"
	)

	# A saved code the game does not ship is ignored rather than honoured.
	root.get_node(^"SaveManager").call("save_locale", "zz")
	_expect(
		String(_lm.call("_initial_locale")) == "pt-br",
		"an unsaved-shipped code falls to the default"
	)

	# A fixture set without the default still resolves to a shipped locale
	# rather than to a code with no table behind it.
	_fresh.call("_load_locales", FIXTURE_DIRECTORY)
	_fresh.call("set_locale", "en")
	_expect(
		String(_fresh.call("_initial_locale")) == FALLBACK_LOCALE,
		"a set with no pt-br boots its English table"
	)


func _test_set_locale_persists_and_signals() -> void:
	_begin("set_locale persists through SaveManager and signals")
	# A known starting point. This may be a quiet no-op if en is already active.
	_lm.call("set_locale", FALLBACK_LOCALE)

	var fired: Array = []
	_lm.connect("locale_changed", func(code: String) -> void: fired.append(code))

	_lm.call("set_locale", SECOND_LOCALE)
	_expect(String(_lm.call("get_locale")) == SECOND_LOCALE, "get_locale reports the new code")
	_expect(fired == [SECOND_LOCALE], "locale_changed fired exactly once with the new code")
	_expect(
		String(root.get_node(^"SaveManager").call("get_saved_locale")) == SECOND_LOCALE,
		"the choice reached the profile on disk"
	)

	_lm.call("set_locale", FALLBACK_LOCALE)
	_expect(
		String(root.get_node(^"SaveManager").call("get_saved_locale")) == FALLBACK_LOCALE,
		"switching back persists too"
	)

	# An unknown code is refused, not half-applied.
	_lm.call("set_locale", "zz")
	_expect(String(_lm.call("get_locale")) == FALLBACK_LOCALE, "an unknown code changes nothing")
	_expect(fired.size() == 2, "no signal fired for the refused code")


## The settings screen's language tile, driven the way a player drives it: a
## hold on the tile opens a picker listing every shipped language in its own
## words, and a hold on one of them switches to it. The switch lands on disk,
## and the page re-renders because the panel listens to locale_changed, so
## the tile's name, its value and the page cue all come back in the new
## locale, read from that locale's table.
func _test_language_tile() -> void:
	_begin("the settings language picker lists every language, switches, persists and re-renders")
	var panel := _instantiate("res://addons/utfpr_kinect/ui/accessibility_ui.tscn")
	if panel == null:
		return
	var locales: PackedStringArray = _lm.call("get_available_locales")
	_expect(locales.size() >= 2, "at least two locales are shipped")
	panel.call("_show_page", 1)
	var visible: Array = panel.call("get_visible_target_ids")
	_expect(visible.has(&"acc_lang"), "the second settings page offers a language tile")

	var before := String(_lm.call("get_locale"))
	var fired: Array = []
	_lm.connect("locale_changed", func(code: String) -> void: fired.append(code))

	_activate_tile(panel, &"acc_lang")
	var tables: Dictionary = _lm.get("_tables")
	var choices: Array = panel.call("get_visible_target_ids")
	for index in locales.size():
		var endonym := str((tables.get(locales[index], {}) as Dictionary).get("ui.accessibility.tiles.acc_lang", ""))
		_expect(
			choices.has(StringName("acc_lang_choice_%d" % index))
			and _tile_label(panel, StringName("acc_lang_choice_%d" % index), "Name") == endonym,
			"the picker lists %s as %s" % [locales[index], endonym]
		)
	var current := panel.find_child("Tile_acc_lang_choice_%d" % locales.find(before), true, false)
	_expect(current != null and bool(current.get("selected")), "the current language is marked")

	var target_index := (locales.find(before) + 1) % locales.size()
	_activate_tile(panel, StringName("acc_lang_choice_%d" % target_index))
	var after := String(_lm.call("get_locale"))
	_expect(after == locales[target_index], "choosing a language switches to it (%s)" % after)
	_expect(fired == [after], "locale_changed fired exactly once for the switch")
	_expect(
		String(root.get_node(^"SaveManager").call("get_saved_locale")) == after,
		"the switch reached the profile on disk"
	)

	var switched: Dictionary = tables.get(after, {})
	_expect(
		_tile_label(panel, &"acc_lang", "Title") == str(switched.get("ui.accessibility.language", "")),
		"the tile's name switched to the new locale"
	)
	_expect(
		_tile_label(panel, &"acc_lang", "Value") == str(switched.get("ui.accessibility.tiles.acc_lang", "")),
		"the tile's value is the new language's own name"
	)
	var page_cue := panel.get_node_or_null(NodePath("Layout/Header/Page")) as Label
	_expect(
		page_cue != null and page_cue.text == str(switched.get("ui.accessibility.subtitle_actions", "")),
		"the page re-rendered in the new locale"
	)

	# Choosing the language already in use changes nothing.
	_activate_tile(panel, &"acc_lang")
	_activate_tile(panel, StringName("acc_lang_choice_%d" % target_index))
	_expect(fired.size() == 1, "choosing the current language fires nothing")

	_activate_tile(panel, &"acc_lang")
	_activate_tile(panel, StringName("acc_lang_choice_%d" % locales.find(before)))
	_expect(String(_lm.call("get_locale")) == before, "the starting language can be chosen back")

	panel.queue_free()


func _test_voice_selection() -> void:
	_begin("the TTS voice selector prefers language, then English, then first")
	var voices: Array = [
		{"id": "voice_french", "language": "fr-FR"},
		{"id": "voice_english", "language": "en_US"},
		{"id": "voice_german", "language": "de-DE"},
		{"id": "voice_portuguese", "language": "pt-BR"},
	]
	var am: Node = root.get_node(^"AudioManager")
	_expect(String(am.call("select_voice", voices, "de")) == "voice_german", "the line's language wins")
	_expect(String(am.call("select_voice", voices, "fr")) == "voice_french", "the first voice wins when it matches")
	_expect(String(am.call("select_voice", voices, "es")) == "voice_english", "English wins when the language is not offered")
	_expect(String(am.call("select_voice", voices, "en")) == "voice_english", "an English line picks the English voice")
	_expect(String(am.call("select_voice", voices, "de_DE")) == "voice_german", "a region-qualified request still matches on its prefix")
	_expect(String(am.call("select_voice", voices, "pt-br")) == "voice_portuguese", "a two-segment locale matches its voice on the language prefix")

	var no_english: Array = [
		{"id": "first_voice", "language": "fr-FR"},
		{"id": "second_voice", "language": "it-IT"},
	]
	_expect(String(am.call("select_voice", no_english, "es")) == "first_voice", "the first voice is the last resort")
	_expect(String(am.call("select_voice", [], "de")) == "", "no voices means no voice id")
	_expect(String(am.call("select_voice", voices, "")) == "voice_english", "an empty language still gets English over first")


# --- helpers -------------------------------------------------------------


func _instantiate(path: String) -> Node:
	var packed := load(path) as PackedScene
	if packed == null:
		_expect(false, "%s loads" % path)
		return null
	var node := packed.instantiate()
	root.add_child(node)
	return node


## Fires a tile the way a completed hold would, without waiting out a real
## dwell. Same harness trick as tests/test_ui.gd, so the confirm SFX and the
## activated signal take the same path a player's hold takes.
func _activate_tile(panel: Node, target_id: StringName) -> void:
	var tile := panel.find_child("Tile_%s" % String(target_id), true, false)
	if tile == null:
		_expect(false, "the panel has a \"%s\" tile" % String(target_id))
		return
	tile.emit_signal(&"activated")


## One label inside a settings tile, by the names _make_tile gives them.
func _tile_label(panel: Node, target_id: StringName, label_name: String) -> String:
	var tile := panel.find_child("Tile_%s" % String(target_id), true, false)
	if tile == null:
		return ""
	var label := tile.get_node_or_null(NodePath("Column/%s" % label_name)) as Label
	return label.text if label != null else ""


func _files_under(path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var directory := DirAccess.open(path)
	if directory == null:
		return out
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		var full := path + "/" + name
		if directory.current_is_dir():
			out.append_array(_files_under(full))
		elif name.ends_with(".gd") or name.ends_with(".tscn") or name.ends_with(".tres"):
			out.append(full)
		name = directory.get_next()
	return out


func _backup_profile() -> void:
	if not FileAccess.file_exists(PROFILE_PATH):
		return
	var data := FileAccess.get_file_as_bytes(PROFILE_PATH)
	var backup := FileAccess.open(BACKUP_PATH, FileAccess.WRITE)
	if backup != null:
		backup.store_buffer(data)
		backup.close()


func _restore_profile() -> void:
	if FileAccess.file_exists(BACKUP_PATH):
		var data := FileAccess.get_file_as_bytes(BACKUP_PATH)
		var restored := FileAccess.open(PROFILE_PATH, FileAccess.WRITE)
		if restored != null:
			restored.store_buffer(data)
			restored.close()
		DirAccess.remove_absolute(BACKUP_PATH)
	elif FileAccess.file_exists(PROFILE_PATH):
		DirAccess.remove_absolute(PROFILE_PATH)


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
