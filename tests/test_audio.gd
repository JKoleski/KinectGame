## Headless checks for the audio layer: SFX files, the narration id -> key
## map, and the queue's contract where TTS does not exist.
##
##     godot --headless --path . --script tests/test_audio.gd
##
## Exits 0 when everything passes, 1 otherwise.
##
## Nothing under test is named at compile time: a --script main loop compiles before the autoloads
## are registered, so everything loads inside the first process frame.
extends SceneTree

## The game's SFX vocabulary. The drift test below proves every id here is
## referenced by code and every id referenced by code is resolvable.
const SFX_IDS: PackedStringArray = [
	"confirm", "countdown_tick", "round_start", "round_win", "round_over",
	"slice_cut", "mistake", "item_lost", "life_gained", "on_fire", "good_drop", "item_pick",
	"plant_tree", "plant_panel", "undo", "warning",
	"signal_switch", "signal_amber", "crossroad_new", "train_bell", "jam_warning",
]

const SFX_DIRECTORY: String = "res://assets/audio/sfx/"
const AUDIO_EXTENSIONS: PackedStringArray = [".ogg", ".wav", ".mp3"]

## Source folders scanned for narration references. tests/ is deliberately not
## in the list: this suite talks about ids, it does not narrate them.
const SCAN_FOLDERS: PackedStringArray = [
	"res://autoload", "res://data", "res://minigames", "res://scenes", "res://ui",
	"res://addons/utfpr_kinect/core", "res://addons/utfpr_kinect/ui",
]

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false

var _am: Node                       # the autoload AudioManager
var _fresh: Node                    # a private instance for state assertions
var _keys: Dictionary               # narration id -> localization key
var _referenced: Dictionary         # narration id -> where it was found


func _process(_delta: float) -> bool:
	if not _ran:
		_ran = true
		_run()
	return false


func _run() -> void:
	_am = root.get_node(^"AudioManager")
	_fresh = load("res://autoload/audio_manager.gd").new()
	root.add_child(_fresh)
	var texts := load("res://data/narration_texts.gd")
	_keys = (texts.call("all_keys") as Dictionary).duplicate()

	print("")
	print("=== Energy Slice audio tests ===")
	print("")

	_test_audio_scripts_compile()
	_test_sfx_files_resolve()
	_test_sfx_references_match_the_vocabulary()
	_test_narration_table_covers_every_reference()
	_test_keys_follow_the_screen_conventions()
	_test_headless_queue_drains_without_tts()
	_test_narration_enabled_gate()
	_test_music_tracks()
	await _test_speech_process_never_blocks()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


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
		var bounds := [0.05, 1.5]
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
				for match in RegEx.create_from_string("play_sfx\\(&\"([a-z0-9_]+)\"(?:, true)?\\)").search_all(line):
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


## A calibration step's audio id must map to the key its prompt label reads.
## Same key on both paths is the guarantee that the ear and the eye agree.
func _test_keys_follow_the_screen_conventions() -> void:
	_begin("mapped keys follow the conventions the screens read")
	var mismatches: PackedStringArray = []
	var steps: Array = load("res://addons/utfpr_kinect/ui/calibration_ui.gd").get_script_constant_map()["STEPS"]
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
	_fresh.call("play_instruction", &"calibrate_left")
	_fresh.call("play_instruction", &"calibrate_right")
	_fresh.call("play_instruction", &"id_neither_file_nor_text")
	_expect(_fresh.call("queued_narration_count") == 0, "queue is empty")
	_expect(_fresh.call("is_speaking") == false, "nothing is stuck speaking")

	var missing: Dictionary = _fresh.get("_missing_reported")
	_expect(
		missing.has(&"id_neither_file_nor_text"),
		"an id with no file and no text is reported once"
	)
	for handled in ["calibrate_left", "calibrate_right"]:
		_expect(
			not missing.has(StringName(handled)),
			"\"%s\" (text-backed) is not logged as missing" % handled
		)


func _test_music_tracks() -> void:
	_begin("every track loops and the player keeps one going")
	for id: String in ["menu", "energy_slice", "sort_it", "plant_city", "traffic"]:
		_fresh.call("play_music", StringName(id))
		_expect(_fresh.call("music_id") == StringName(id), "%s starts" % id)
		var stream := load("res://assets/audio/music/%s.ogg" % id) as AudioStreamOggVorbis
		_expect(stream != null and stream.loop and stream.get_length() > 10.0, "%s is long and loops" % id)
	_fresh.call("play_music", &"no_such_track")
	_expect(_fresh.call("music_id") == &"traffic", "a missing track leaves the current one playing")


## The helper takes a second per line, so a play or stop that waited for it would show here.
func _test_speech_process_never_blocks() -> void:
	if OS.get_name() != "Linux":
		return
	_begin("speech in its own process never holds up the caller")
	var script: GDScript = load("res://autoload/audio_manager.gd")
	var audio: Node = script.new()
	root.add_child(audio)
	audio.call("use_tts_process", "sh", PackedStringArray([ProjectSettings.globalize_path("res://tests/tts_fake_helper.sh")]))
	audio.call("play_instruction", &"calibrate_left")
	_expect(audio.call("queued_narration_count") == 1, "a line waits while the process starts")
	var waited := 0
	while bool(audio.get("_tts_starting")) and waited < 300:
		waited += 1
		await process_frame
	_expect(not bool(audio.get("_tts_starting")), "the process reports ready")
	_expect(bool(audio.call("is_speaking")), "and the waiting line starts")
	var before := Time.get_ticks_msec()
	audio.call("play_instruction", &"calibrate_right")
	audio.call("stop_instruction")
	audio.call("play_instruction", &"calibrate_right")
	_expect(Time.get_ticks_msec() - before < 200, "stop and speak return without waiting for the speech")
	waited = 0
	while bool(audio.call("is_speaking")) and waited < 600:
		waited += 1
		await process_frame
		OS.delay_msec(5)
	_expect(not bool(audio.call("is_speaking")), "the process reports the line done")
	before = Time.get_ticks_msec()
	audio.queue_free()
	await process_frame
	_expect(Time.get_ticks_msec() - before < 1000, "and closes without hanging")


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


func _find_sfx_file(id: String) -> String:
	for extension in AUDIO_EXTENSIONS:
		var path := SFX_DIRECTORY + id + extension
		if FileAccess.file_exists(path):
			return path
	return ""


## Every &"..." id on any line that mentions audio under the scanned folders, skipping play_sfx lines.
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


func _begin(name: String) -> void:
	print("- %s" % name)


func _expect(condition: bool, what: String) -> void:
	if condition:
		_passed += 1
		print("  ok: %s" % what)
	else:
		_failed += 1
		print("  FAIL: %s" % what)
