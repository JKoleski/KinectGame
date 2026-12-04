## Sound by semantic id. Callers say what they mean, never where a file lives.
## Narration plays one voice at a time, because overlapping instructions are worse than silence for these players.
## Music loops on its own bus, under the main volume. A screen change stops narration, so no line outlives its text.
## The main volume sits on the Game bus, which carries every sound but the voice. Narration and TTS follow only
## the voice volume, so a player can turn the game down and still hear the instructions.
## Without TTS a text-backed id counts as said, so the queue never stalls waiting for a voice.
extends Node

const SEARCH_DIRECTORIES: Array[String] = [
	"res://assets/audio/narration/",
	"res://assets/audio/sfx/",
	"res://assets/audio/",
]
const EXTENSIONS: Array[String] = [".ogg", ".wav", ".mp3"]
const TtsProcess = preload("res://autoload/tts_process.gd")
const MUSIC_DIRECTORY: String = "res://assets/audio/music/"
const MUSIC_BUS: StringName = &"Music"
## Every sound but the voice, under the main volume. Game code that plays its own sounds uses it too.
const GAME_BUS: StringName = &"Game"
const VOICE_BUS: StringName = &"Voice"
const MUSIC_FADE_SECONDS: float = 0.5
const MUSIC_SILENT_DB: float = -50.0
const SFX_VOICES: int = 6
const SFX_PITCH_SPREAD: float = 0.06
## The voice level at full volume, on the 0 to 100 scale tts_speak takes.
const TTS_FULL_VOLUME: float = 50.0
## The engine voice's rate at normal speed: slightly slow, for players who need a beat to parse words.
const TTS_BASE_RATE: float = 0.9

## Seconds of TTS idle before the queue gives up on the end callback. Covers the start-up gap, far shorter than any sentence.
const TTS_WATCHDOG_SECONDS: float = 1.2

var _narration: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _next_sfx: int = 0
var _volume: float = 1.0
## Spoken instructions, 0 to 1, apart from _volume.
var _voice_volume: float = 1.0
## The voice speed as a factor of TTS_BASE_RATE.
var _voice_speed: float = 1.0

var _narration_queue: Array[StringName] = []
var _narration_enabled: bool = true
var _speaking: bool = false

## False on headless and on systems with no voices; every TTS call site checks it.
## The voice is picked per utterance because narration text can fall back to English.
var _tts_ready: bool = false
var _tts_voices: Array = []
var _voice_ids: Dictionary = {}   # language code -> voice id
var _tts_utterance: int = 0
var _tts_live_utterance: int = -1
var _tts_silence: float = 0.0
## On Windows, where the engine's TTS stalls the main thread. Null elsewhere and after a failure.
var _tts_process: TtsProcess = null
var _tts_starting: bool = false

var _music: AudioStreamPlayer
var _music_id: StringName = &""
var _music_fade: Tween

var _cache: Dictionary = {}
var _missing_reported: Dictionary = {}


func _add_bus(bus_name: StringName, send: StringName) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, send)


func _ready() -> void:
	_add_bus(GAME_BUS, &"Master")
	_add_bus(VOICE_BUS, &"Master")
	_add_bus(MUSIC_BUS, GAME_BUS)
	_narration = AudioStreamPlayer.new()
	_narration.name = "Narration"
	_narration.bus = VOICE_BUS
	_narration.finished.connect(_on_narration_finished)
	add_child(_narration)

	for i in SFX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Sfx%d" % i
		voice.bus = GAME_BUS
		add_child(voice)
		_sfx_pool.append(voice)

	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = MUSIC_BUS
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music)

	_init_tts()

	# Only the autoload registers; a private test instance leaves the hooks alone.
	if get_parent() == get_tree().root and name == &"AudioManager":
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_INSTRUCTION, play_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_STOP_INSTRUCTION, stop_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_SET_NARRATION_ENABLED, set_narration_enabled)
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_SFX, play_sfx)


func _process(delta: float) -> void:
	_read_tts_process()
	_watchdog_tts(delta)


func _exit_tree() -> void:
	if _tts_process != null:
		_tts_process.close()
		_tts_process = null


## Cache the system voices and register the utterance callbacks. An empty voice list is normal, not an error.
func _init_tts() -> void:
	if OS.get_name() == "Windows" and DisplayServer.get_name() != "headless":
		var command := TtsProcess.windows_command()
		use_tts_process(command[0], command[1])
		if _tts_process != null:
			return
	_init_engine_tts()


## Speaks through a separate process from here on. Lines wait until it reports ready.
func use_tts_process(path: String, arguments: PackedStringArray) -> void:
	var process := TtsProcess.new()
	if not process.start(path, arguments):
		return
	_tts_process = process
	_tts_starting = true
	_tts_ready = false
	_tts_voices = []
	_voice_ids.clear()


func _read_tts_process() -> void:
	if _tts_process == null:
		return
	for line: String in _tts_process.take_lines():
		var parts := line.split(" ")
		match parts[0]:
			"V":
				_tts_voices.append({"id": parts[1], "language": parts[2]})
			"R":
				_tts_starting = false
				_tts_ready = not _tts_voices.is_empty()
				_pump_narration()
			"D":
				_on_tts_utterance_done(int(parts[1]))
			"E", "Z":
				_fall_back_to_engine_tts()
				return


## The process could not start speech or died: the engine stutters, but it still speaks.
func _fall_back_to_engine_tts() -> void:
	_tts_process.close()
	_tts_process = null
	_tts_starting = false
	_tts_ready = false
	_speaking = false
	_tts_live_utterance = -1
	_voice_ids.clear()
	_init_engine_tts()
	_pump_narration()


func _init_engine_tts() -> void:
	_tts_voices = DisplayServer.tts_get_voices()
	if _tts_voices.is_empty():
		return
	# A canceled utterance must release the queue like a finished one, or stop_instruction() would stall it.
	DisplayServer.tts_set_utterance_callback(
		DisplayServer.TTS_UTTERANCE_ENDED, _on_tts_utterance_done)
	DisplayServer.tts_set_utterance_callback(
		DisplayServer.TTS_UTTERANCE_CANCELED, _on_tts_utterance_done)
	_tts_ready = true


## Pick a voice for a line: one matching its language prefix, then any English voice, then the first with an id.
## The English step keeps per-key fallback legible: a line that fell back to English is read in English.
static func select_voice(voices: Array, language: String) -> String:
	var wanted := _language_prefix(language)
	if not wanted.is_empty():
		for voice: Dictionary in voices:
			if _language_prefix(str(voice.get("language", ""))) == wanted:
				return str(voice.get("id", ""))
	if wanted != "en":
		for voice: Dictionary in voices:
			if _language_prefix(str(voice.get("language", ""))) == "en":
				return str(voice.get("id", ""))
	for voice: Dictionary in voices:
		var id := str(voice.get("id", ""))
		if not id.is_empty():
			return id
	return ""


## "de-DE", "de_DE" and "de" all reduce to "de"; anything else to "".
static func _language_prefix(code: String) -> String:
	var trimmed := code.to_lower().strip_edges()
	var separator := trimmed.find("_")
	if separator < 0:
		separator = trimmed.find("-")
	if separator >= 0:
		trimmed = trimmed.substr(0, separator)
	return trimmed


## Safety net for a platform that drops the end callback: release the queue after TTS_WATCHDOG_SECONDS idle.
func _watchdog_tts(delta: float) -> void:
	if _tts_process != null or not _speaking or _tts_live_utterance < 0:
		return
	if DisplayServer.tts_is_speaking():
		_tts_silence = 0.0
		return
	_tts_silence += delta
	if _tts_silence >= TTS_WATCHDOG_SECONDS:
		_tts_silence = 0.0
		# A slow-starting utterance can still be queued while the engine reports idle; stop it so it cannot speak under the next line.
		if _tts_ready:
			DisplayServer.tts_stop()
		_on_tts_utterance_done(_tts_live_utterance)


## Queues a spoken instruction after any already queued. Call stop_instruction first when the old text has gone.
func play_instruction(id: StringName) -> void:
	if String(id).is_empty():
		return
	if not _narration_enabled:
		return
	_narration_queue.append(id)
	_pump_narration()


## Pass vary for a sound that repeats fast, so a run of them does not sound like one sample looping.
func play_sfx(id: StringName, vary: bool = false) -> void:
	if String(id).is_empty():
		return
	var stream := _resolve(id)
	if stream == null:
		return
	var voice := _sfx_pool[_next_sfx]
	_next_sfx = (_next_sfx + 1) % _sfx_pool.size()
	voice.stream = stream
	voice.pitch_scale = randf_range(1.0 - SFX_PITCH_SPREAD, 1.0 + SFX_PITCH_SPREAD) if vary else 1.0
	voice.play()


## Sets every sound but the voice, from 0 to 100. The square makes equal steps sound roughly equal.
func set_volume(percent: int) -> void:
	_volume = clampf(percent / 100.0, 0.0, 1.0)
	var bus := AudioServer.get_bus_index(GAME_BUS)
	AudioServer.set_bus_mute(bus, _volume <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(_volume * _volume, 0.0001)))


func stop_instruction() -> void:
	var was_speaking := _speaking
	_narration_queue.clear()
	_speaking = false
	_tts_live_utterance = -1
	_tts_silence = 0.0
	_narration.stop()
	if not was_speaking:
		return
	if _tts_process != null:
		_tts_process.stop()
	elif _tts_ready:
		DisplayServer.tts_stop()


## Fades to the track at assets/audio/music/<id>.ogg and loops it. The track already playing carries on undisturbed.
func play_music(id: StringName) -> void:
	if id == _music_id:
		return
	if id.is_empty():
		_music_id = &""
		if _music_fade != null:
			_music_fade.kill()
			_music_fade = null
		_music.stop()
		return
	var path := "%s%s.ogg" % [MUSIC_DIRECTORY, String(id)]
	if not ResourceLoader.exists(path):
		_report_missing(id)
		return
	var stream := load(path) as AudioStreamOggVorbis
	_music_id = id
	stream.loop = true
	if _music_fade != null:
		_music_fade.kill()
	_music_fade = create_tween()
	_music_fade.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if _music.playing:
		_music_fade.tween_property(_music, ^"volume_db", MUSIC_SILENT_DB, MUSIC_FADE_SECONDS)
	else:
		_music.volume_db = MUSIC_SILENT_DB
	_music_fade.tween_callback(_start_music.bind(stream))
	_music_fade.tween_property(_music, ^"volume_db", 0.0, MUSIC_FADE_SECONDS)


func _start_music(stream: AudioStream) -> void:
	_music.stream = stream
	_music.play()


func music_id() -> StringName:
	return _music_id


## Sets the music level, from 0 to 100, on the same curve as set_volume.
func set_music_volume(percent: int) -> void:
	var level := clampf(percent / 100.0, 0.0, 1.0)
	var bus := AudioServer.get_bus_index(MUSIC_BUS)
	AudioServer.set_bus_mute(bus, level <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(level * level, 0.0001)))


## Sets the spoken instructions' level, from 0 to 100: the system voice and recorded narration.
func set_voice_volume(percent: int) -> void:
	_voice_volume = clampf(percent / 100.0, 0.0, 1.0)
	var bus := AudioServer.get_bus_index(VOICE_BUS)
	if bus >= 0:
		AudioServer.set_bus_mute(bus, _voice_volume <= 0.0)
		AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(_voice_volume * _voice_volume, 0.0001)))


## Sets the voice speed, in percent faster (+) or slower (-) than normal. Applies from the next line.
func set_voice_speed(percent: int) -> void:
	_voice_speed = 1.0 + clampf(percent, -GameSettings.VOICE_SPEED_LIMIT, GameSettings.VOICE_SPEED_LIMIT) / 100.0


## The Windows speech process takes whole steps from -10 to 10, where 10 is three times as fast.
## Steps are about 12 % apart, so two neighbouring 5 % settings can land on the same step.
static func process_rate(rate: float) -> int:
	return clampi(roundi(10.0 * log(rate) / log(3.0)), -10, 10)


func set_narration_enabled(v: bool) -> void:
	_narration_enabled = v
	if not v:
		stop_instruction()


func is_narration_enabled() -> bool:
	return _narration_enabled


func is_speaking() -> bool:
	return _speaking


func queued_narration_count() -> int:
	return _narration_queue.size()


func _pump_narration() -> void:
	if _speaking or _tts_starting or _narration_queue.is_empty():
		return
	# A recorded file wins, then TTS of the localized line, then a logged miss.
	while not _narration_queue.is_empty():
		var id: StringName = _narration_queue.pop_front()
		var stream := _resolve(id, false)
		if stream != null:
			_speaking = true
			_narration.stream = stream
			_narration.play()
			return
		var line := NarrationTexts.line_for(id)
		if not line.is_empty():
			if _tts_ready:
				_speak_tts(str(line["text"]), str(line["locale"]))
				return
			# No TTS here: the line counts as said so the queue drains.
			continue
		_report_missing(id)


func _speak_tts(text: String, language: String) -> void:
	_tts_utterance += 1
	_tts_live_utterance = _tts_utterance
	_tts_silence = 0.0
	_speaking = true
	if _tts_process != null:
		_tts_process.speak(_tts_live_utterance, _voice_id_for(language), roundi(TTS_FULL_VOLUME * _voice_volume), process_rate(TTS_BASE_RATE * _voice_speed), text)
		return
	DisplayServer.tts_speak(text, _voice_id_for(language), roundi(TTS_FULL_VOLUME * _voice_volume), 1.0,
		TTS_BASE_RATE * _voice_speed, _tts_live_utterance)


## The voice id for a language, selected once per language and cached.
func _voice_id_for(language: String) -> String:
	if not _voice_ids.has(language):
		_voice_ids[language] = select_voice(_tts_voices, language)
	return str(_voice_ids[language])


## End of one utterance, finished or canceled. The id check drops a stale callback from a killed utterance.
func _on_tts_utterance_done(utterance_id: int) -> void:
	if utterance_id != _tts_live_utterance:
		return
	_tts_live_utterance = -1
	_tts_silence = 0.0
	_speaking = false
	_pump_narration()


func _on_narration_finished() -> void:
	_speaking = false
	_pump_narration()


## Semantic id to a stream, or null. Misses are cached too. Pass report_missing = false to probe without logging.
func _resolve(id: StringName, report_missing: bool = true) -> AudioStream:
	if _cache.has(id):
		return _cache[id] as AudioStream
	var found: AudioStream = null
	for directory: String in SEARCH_DIRECTORIES:
		for extension: String in EXTENSIONS:
			var path := "%s%s%s" % [directory, String(id), extension]
			if ResourceLoader.exists(path):
				found = load(path) as AudioStream
				break
		if found != null:
			break
	_cache[id] = found
	if found == null and report_missing:
		_report_missing(id)
	return found


## One log line per missing id for the life of the process.
func _report_missing(id: StringName) -> void:
	if _missing_reported.has(id):
		return
	_missing_reported[id] = true
	print("AudioManager: no audio for \"%s\" yet, continuing silently." % String(id))
