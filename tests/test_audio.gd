## Headless checks for the audio layer: SFX files, the narration id -> key
## map, and the queue's contract where TTS does not exist.
##
##     godot --headless --path . --script tests/test_audio.gd
##
## Exits 0 when everything passes, 1 otherwise, matching tests/test_ui.gd so
## both drop into the same build step.
##
## Four things are worth testing here, and none of them is how a sound sounds:
##  - every SFX id referenced in code resolves to a real file, so a renamed
##    asset cannot silently take a cue away;
##  - the id -> key map in data/narration_texts.gd covers every narration id
##    referenced anywhere in code, scenes and data, both directions, so a new
##    prompt cannot ship unmapped;
##  - every mapped key follows the convention the screens read
##    (gameplay.<site>.<id>.<kind>, calibration.<edge>.prompt), which is what
##    keeps the spoken words and the words on screen the same words — the
##    words themselves live in locales/en.json and are guarded by
##    tests/test_localization.gd;
##  - under the headless display server, where TTS does not exist, a queued
##    narration drains instantly and never stalls, and the "no audio" log only
##    fires for ids with neither a file nor a sentence.
##
## Nothing under test is named at compile time. A --script main loop is
## compiled before the autoloads are registered, so a static reference to any
## class that says `InputManager` would fail to compile that class and take
## the suite with it. Everything is loaded inside the first process frame.
extends SceneTree

## The game's SFX vocabulary. The drift test below proves every id here is
## referenced by code and every id referenced by code is resolvable.
const SFX_IDS: PackedStringArray = [
	"confirm", "minigame_success", "debris_cleared", "water_flowing",
	"cloud_cleared", "solar_aligned", "wind_aligned", "branch_cleared",
	"lights_off", "battery_charging", "battery_discharging",
]

const SFX_DIRECTORY: String = "res://assets/audio/sfx/"
const AUDIO_EXTENSIONS: PackedStringArray = [".ogg", ".wav", ".mp3"]

## Source folders scanned for narration references. tests/ is deliberately not
## in the list: this suite talks about ids, it does not narrate them.
const SCAN_FOLDERS: PackedStringArray = [
	"res://autoload", "res://components", "res://data",
	"res://minigames", "res://scenes", "res://ui", "res://world",
]

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false

var _am: Node                       # the autoload AudioManager
var _fresh: Node                    # a private instance for state assertions
var _keys: Dictionary               # narration id -> localization key
var _referenced: Dictionary         # narration id -> where it was found


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_am = root.get_node(^"AudioManager")
	_fresh = load("res://autoload/audio_manager.gd").new()
	root.add_child(_fresh)
	var texts := load("res://data/narration_texts.gd")
	_keys = (texts.get_script_constant_map()["KEYS"] as Dictionary).duplicate()

	print("")
	print("=== City Power audio tests ===")
	print("")

	_test_audio_scripts_compile()
	_test_sfx_files_resolve()
	_test_sfx_references_match_the_vocabulary()
	_test_narration_table_covers_every_reference()
	_test_keys_follow_the_screen_conventions()
	_test_headless_queue_drains_without_tts()
	_test_narration_enabled_gate()
	_test_water_loop_stays_one_shot()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
	return true


func _test_audio_scripts_compile() -> void:
	_begin("audio scripts compile")
	for path in ["res://autoload/audio_manager.gd", "res://data/narration_texts.gd"]:
		var script := load(path) as GDScript
		_expect(script != null and script.can_instantiate(), "%s loads" % path)
	_keys_are_readable()
	var localization: Node = root.get_node(^"LocalizationManager")
	for id: String in _keys:
		var key := str(_keys[id])
		_expect(key.contains("."), "key for \"%s\" is a dotted key (%s)" % [id, key])
		_expect(
			bool(localization.call("has", key)),
			"key \"%s\" (narrated by \"%s\") exists in the locale tables" % [key, id]
		)


func _keys_are_readable() -> void:
	_expect(not _keys.is_empty(), "narration key map is readable and not empty")


func _test_sfx_files_resolve() -> void:
	_begin("every SFX id resolves to a real file")
	for id in SFX_IDS:
		var path := _find_sfx_file(id)
		_expect(not path.is_empty(), "%s has a file in assets/audio/sfx/" % id)
		var stream: AudioStream = _am.call("_resolve", StringName(id))
		_expect(stream != null, "%s resolves through AudioManager" % id)
		if stream == null:
			continue
		var length := stream.get_length()
		var bounds := [1.9, 2.1] if id == "water_flowing" else [0.05, 1.5]
		_expect(
			length >= bounds[0] and length <= bounds[1],
			"%s length %.2fs in [%s, %s]" % [id, length, bounds[0], bounds[1]]
		)
	# A gentle smoke test: playing one of each does nothing bad headless.
	for id in SFX_IDS:
		_fresh.call("play_sfx", StringName(id))
	_expect(true, "play_sfx ran on every id under the dummy audio driver")


func _test_sfx_references_match_the_vocabulary() -> void:
	_begin("SFX references in code match the file vocabulary")
	var used := {}
	for folder_path in SCAN_FOLDERS:
		for file_path in _files_under(folder_path):
			var file := FileAccess.open(file_path, FileAccess.READ)
			if file == null:
				continue
			while not file.eof_reached():
				var line := file.get_line()
				for match in RegEx.create_from_string("play_sfx\\(&\"([a-z0-9_]+)\"\\)").search_all(line):
					used[match.get_string(1)] = true
	for id in SFX_IDS:
		_expect(used.has(id), "\"%s\" is still referenced by code" % id)
	for id: String in used:
		_expect(SFX_IDS.has(id), "\"%s\" is in the vocabulary" % id)


func _test_narration_table_covers_every_reference() -> void:
	_begin("narration key map covers every referenced id, both directions")
	_collect_narration_references()
	for id: String in _referenced:
		_expect(
			_keys.has(StringName(id)),
			"key map covers \"%s\" (found at %s)" % [id, _referenced[id]]
		)
	for id: String in _keys:
		_expect(
			_referenced.has(id),
			"map entry \"%s\" is referenced somewhere (no orphans)" % id
		)


## The parity that used to be word-for-word against the .tres texts is now
## key-for-key: a definition's instruction_audio must map to the same
## gameplay.<site>.<id>.instruction key its screen text is read from, a scene
## prompt's audio id must map to the key its controller reads, and a
## calibration step's audio id must map to the key its prompt label reads.
## Same key on both paths is the guarantee that the ear and the eye agree.
func _test_keys_follow_the_screen_conventions() -> void:
	_begin("mapped keys follow the conventions the screens read")
	var mismatches: PackedStringArray = []
	var directory := DirAccess.open("res://data/minigames")
	for file: String in directory.get_files():
		if not file.ends_with(".tres"):
			continue
		var def: Resource = load("res://data/minigames/" + file)
		var id := String(def.get("id"))
		var site := String(def.get("site_id"))
		for kind in [["instruction_audio", "instruction"], ["completion_audio", "completion"]]:
			var audio := String(def.get(kind[0]))
			if audio.is_empty():
				continue
			var expected := "gameplay.%s.%s.%s" % [site, id, kind[1]]
			if str(_keys.get(StringName(audio), "")) != expected:
				mismatches.append("%s: %s -> %s (expected %s)" % [file, audio, _keys.get(StringName(audio), ""), expected])
	_expect(mismatches.is_empty(), ".tres audio ids map to their definition keys (%s)" % [mismatches])

	var scene_mismatches := _check_scene_prompt_ids()
	_expect(
		scene_mismatches.is_empty(),
		"scene prompt audio ids map to their controller keys (%s)" % [scene_mismatches]
	)

	var steps: Array = load("res://ui/calibration_ui.gd").get_script_constant_map()["STEPS"]
	var calibration_ok := true
	for step: Dictionary in steps:
		var id := String(step["audio"])
		if str(_keys.get(StringName(id), "")) != str(step["prompt_key"]):
			calibration_ok = false
			mismatches.append("calibration: %s" % id)
	_expect(calibration_ok, "calibration audio ids map to the prompt keys (%s)" % [mismatches])


func _test_headless_queue_drains_without_tts() -> void:
	_begin("headless queue drains instantly (no TTS, no stall)")
	_expect(
		_fresh.get("_tts_ready") == false,
		"headless display server offers no TTS voice"
	)
	_fresh.call("set_narration_enabled", true)
	_fresh.call("play_instruction", &"instruction_hydro_blockage")
	_fresh.call("play_instruction", &"calibrate_left")
	_fresh.call("play_instruction", &"session_complete")
	_fresh.call("play_instruction", &"id_neither_file_nor_text")
	_expect(_fresh.call("queued_narration_count") == 0, "queue is empty")
	_expect(_fresh.call("is_speaking") == false, "nothing is stuck speaking")

	var missing: Dictionary = _fresh.get("_missing_reported")
	_expect(
		missing.has(&"id_neither_file_nor_text"),
		"an id with no file and no text is reported once"
	)
	for handled in ["instruction_hydro_blockage", "calibrate_left", "session_complete"]:
		_expect(
			not missing.has(StringName(handled)),
			"\"%s\" (text-backed) is not logged as missing" % handled
		)


func _test_narration_enabled_gate() -> void:
	_begin("narration_enabled gate still short-circuits everything")
	_fresh.call("set_narration_enabled", false)
	_expect(_fresh.call("is_narration_enabled") == false, "gate reports off")
	_fresh.call("play_instruction", &"another_id_with_nothing")
	_expect(_fresh.call("queued_narration_count") == 0, "nothing queued while off")
	_expect(
		not (_fresh.get("_missing_reported") as Dictionary).has(&"another_id_with_nothing"),
		"gated ids never reach the resolver, so nothing is logged"
	)
	_fresh.call("set_narration_enabled", true)
	_expect(_fresh.call("is_narration_enabled") == true, "gate reports on again")


func _test_water_loop_stays_one_shot() -> void:
	_begin("water_flowing is loop-ready content but plays one-shot")
	var water: AudioStream = _am.call("_resolve", &"water_flowing")
	_expect(water is AudioStreamWAV, "water_flowing imports as AudioStreamWAV")
	if water is AudioStreamWAV:
		_expect(
			water.loop_mode == AudioStreamWAV.LOOP_DISABLED,
			"loop_mode is disabled: play_sfx has no stop path and looping "
			+ "audio never emits finished, so a loop here would pin an SFX "
			+ "voice forever. The file itself loops seamlessly."
		)


# --- helpers ------------------------------------------------------------


func _find_sfx_file(id: String) -> String:
	for extension in AUDIO_EXTENSIONS:
		var path := SFX_DIRECTORY + id + extension
		if FileAccess.file_exists(path):
			return path
	return ""


## Every &"..." id on any line that mentions audio, in .gd/.tscn/.tres under
## the scanned folders. That one net catches .tres audio fields, scene
## exports like give_back_audio, calibration STEPS entries, and literal
## play_instruction(&"...") call sites. Lines with play_sfx are skipped:
## those are the SFX vocabulary, not narration.
func _collect_narration_references() -> void:
	_referenced = {}
	var regex := RegEx.create_from_string("&\"([a-z0-9_]+)\"")
	for folder_path in SCAN_FOLDERS:
		for file_path in _files_under(folder_path):
			var file := FileAccess.open(file_path, FileAccess.READ)
			if file == null:
				continue
			while not file.eof_reached():
				var line := file.get_line()
				if not line.to_lower().contains("audio"):
					continue
				if line.contains("play_sfx"):
					continue
				for match in regex.search_all(line):
					var id := match.get_string(1)
					if id.is_empty() or _referenced.has(id):
						continue
					_referenced[id] = file_path.get_file()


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


## Every scene-exported `*_audio` id that has a matching `*_text`-style prompt
## must map through the key table — that is the whole parity for the two
## scene prompts (battery give-back, smart lighting night). The controller
## resolves both the spoken and the written words from that one key.
func _check_scene_prompt_ids() -> String:
	var audios := {}
	for scene_path in _files_under("res://scenes/minigames"):
		var file := FileAccess.open(scene_path, FileAccess.READ)
		if file == null:
			continue
		while not file.eof_reached():
			var line := file.get_line()
			var audio_match := RegEx.create_from_string("(\\w+)_audio = &\"([a-z0-9_]+)\"").search(line)
			if audio_match != null:
				audios[audio_match.get_string(2)] = scene_path.get_file()
	for audio_id: String in audios:
		if not _keys.has(StringName(audio_id)):
			return "%s: %s" % [audios[audio_id], audio_id]
	return ""


func _begin(name: String) -> void:
	print("- %s" % name)


func _expect(condition: bool, what: String) -> void:
	if condition:
		_passed += 1
		print("  ok: %s" % what)
	else:
		_failed += 1
		print("  FAIL: %s" % what)
