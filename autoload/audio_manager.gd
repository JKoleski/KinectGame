## Sound by semantic id. Callers say what they mean, never where a file lives.
##
## Narration is a queue with exactly one voice at a time, because two spoken
## instructions overlapping is worse than silence for the players this game is
## for. A missing id logs once and is then silent forever, so an unfinished
## audio pass never blocks play or floods the console.
##
## Narration resolves in three steps: a recorded file in
## assets/audio/narration/ wins, then the words for the id's key are spoken
## through the system's text-to-speech voice — picked per line to match the
## locale that served the words, so a line that fell back to English is read
## by an English voice — and only an id with neither is logged as missing.
## Dropping a recording in later silences the TTS for that id with no code
## change. Where TTS does not exist at all (headless, or a system without a
## voice) a text-backed id counts as said and the queue keeps draining, so
## nothing ever stalls waiting for a voice that will not come.
extends Node

const SEARCH_DIRECTORIES: Array[String] = [
	"res://assets/audio/narration/",
	"res://assets/audio/sfx/",
	"res://assets/audio/music/",
	"res://assets/audio/",
]
const EXTENSIONS: Array[String] = [".ogg", ".wav", ".mp3"]
const SFX_VOICES: int = 6

## Seconds the TTS engine may report "not speaking" before the queue decides
## the end callback is never coming and releases itself. Long enough to cover
## the gap between tts_speak() and the engine actually starting, far shorter
## than any sentence.
const TTS_WATCHDOG_SECONDS: float = 1.2

var _narration: AudioStreamPlayer
var _music: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _next_sfx: int = 0

var _narration_queue: Array[StringName] = []
var _narration_enabled: bool = true
var _speaking: bool = false

## Text-to-speech state. _tts_ready stays false on the headless display server
## and on systems with no voices, and every TTS call site checks it first.
## The voice list is cached once; the voice for a given language is picked per
## utterance from that list, because narration text can fall back to English
## while the active locale is not English.
var _tts_ready: bool = false
var _tts_voices: Array = []
var _voice_ids: Dictionary = {}   # language code -> voice id
var _tts_utterance: int = 0
var _tts_live_utterance: int = -1
var _tts_silence: float = 0.0

var _cache: Dictionary = {}
var _missing_reported: Dictionary = {}


func _ready() -> void:
	_narration = AudioStreamPlayer.new()
	_narration.name = "Narration"
	_narration.bus = &"Master"
	_narration.finished.connect(_on_narration_finished)
	add_child(_narration)

	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = &"Master"
	_music.volume_db = -12.0
	add_child(_music)

	for i in SFX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Sfx%d" % i
		voice.bus = &"Master"
		add_child(voice)
		_sfx_pool.append(voice)

	_init_tts()

	# The utfpr_kinect screens speak and click through these hooks. Their
	# narration ids are the same ids NarrationTexts maps for every other screen.
	# Only the autoload registers; a private instance in a test leaves them be.
	if get_parent() == get_tree().root and name == &"AudioManager":
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_INSTRUCTION, play_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_STOP_INSTRUCTION, stop_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_SET_NARRATION_ENABLED, set_narration_enabled)
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_SFX, play_sfx)


func _process(delta: float) -> void:
	_watchdog_tts(delta)


## Cache the system voices and register the utterance callbacks, or quietly
## do nothing when there is no TTS to be had. An empty voice list is a normal
## state here, not an error: headless runs and machines without speech hit it.
## Which voice speaks which line is decided per utterance by select_voice().
func _init_tts() -> void:
	_tts_voices = DisplayServer.tts_get_voices()
	if _tts_voices.is_empty():
		return
	# One handler for both end states: a canceled utterance must release the
	# queue exactly like a finished one, or stop_instruction() would leave it
	# waiting on a voice that was told to shut up.
	DisplayServer.tts_set_utterance_callback(
		DisplayServer.TTS_UTTERANCE_ENDED, _on_tts_utterance_done)
	DisplayServer.tts_set_utterance_callback(
		DisplayServer.TTS_UTTERANCE_CANCELED, _on_tts_utterance_done)
	_tts_ready = true


## Pick which system voice reads a line, from the voices the platform offers
## and the language the line is written in.
##
## Preference order: a voice whose language matches the line's language code,
## then any English voice, then the first voice with an id at all. The middle
## step is what keeps per-key fallback legible — a German player hearing a
## line that fell back to English should hear it in English. Language codes
## are compared on their prefix ("de" matches "de-DE" and "de_DE"), which is
## all the resolution the shipped locale codes ("en", "de") need. Pure and
## side-effect free, so it is unit tested with synthetic voice dictionaries.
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


## Safety net for a platform that drops the end callback: if the engine has
## reported itself idle for TTS_WATCHDOG_SECONDS while we still hold the
## queue, release the queue ourselves. During real speech tts_is_speaking()
## is true and this never accumulates.
func _watchdog_tts(delta: float) -> void:
	if not _speaking or _tts_live_utterance < 0:
		return
	if DisplayServer.tts_is_speaking():
		_tts_silence = 0.0
		return
	_tts_silence += delta
	if _tts_silence >= TTS_WATCHDOG_SECONDS:
		_tts_silence = 0.0
		# A slow-starting utterance can be sitting in the engine's own queue
		# while tts_is_speaking() still reports idle. Stop it before releasing
		# the queue, so it cannot begin speaking under the next line. The
		# CANCELED callback that comes back late is rejected by the
		# utterance-id guard in _on_tts_utterance_done.
		if _tts_ready:
			DisplayServer.tts_stop()
		_on_tts_utterance_done(_tts_live_utterance)


## Queues spoken instruction. Never interrupts, never overlaps.
func play_instruction(id: StringName) -> void:
	if String(id).is_empty():
		return
	if not _narration_enabled:
		return
	_narration_queue.append(id)
	_pump_narration()


func play_sfx(id: StringName) -> void:
	if String(id).is_empty():
		return
	var stream := _resolve(id)
	if stream == null:
		return
	var voice := _sfx_pool[_next_sfx]
	_next_sfx = (_next_sfx + 1) % _sfx_pool.size()
	voice.stream = stream
	voice.play()


func play_music(id: StringName) -> void:
	if String(id).is_empty():
		stop_music()
		return
	var stream := _resolve(id)
	if stream == null:
		return
	if _music.stream == stream and _music.playing:
		return
	_music.stream = stream
	_music.play()


func stop_music() -> void:
	_music.stop()


func stop_instruction() -> void:
	_narration_queue.clear()
	_speaking = false
	_tts_live_utterance = -1
	_tts_silence = 0.0
	_narration.stop()
	if _tts_ready:
		DisplayServer.tts_stop()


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
	if _speaking or _narration_queue.is_empty():
		return
	# Walk the queue: a recorded file wins, then a spoken line from the
	# localization tables, then a logged miss. Nothing stalls the queue.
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
			# No voice here (headless, or no TTS on the system): the line
			# counts as said so the queue drains instead of waiting.
			continue
		_report_missing(id)


func _speak_tts(text: String, language: String) -> void:
	_tts_utterance += 1
	_tts_live_utterance = _tts_utterance
	_tts_silence = 0.0
	_speaking = true
	# Slightly slow, level voice: players who need a beat to parse words.
	DisplayServer.tts_speak(text, _voice_id_for(language), 50, 1.0, 0.9, _tts_live_utterance)


## The voice id for a language, selected once per language and cached.
func _voice_id_for(language: String) -> String:
	if not _voice_ids.has(language):
		_voice_ids[language] = select_voice(_tts_voices, language)
	return str(_voice_ids[language])


## End of one utterance, finished or canceled. Utterance ids guard against a
## stale callback from an utterance stop_instruction() killed releasing the
## queue while a newer line is still talking.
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


## Semantic id to a stream, or null. Resolution is cached including misses, so
## a missing id costs one filesystem probe for the life of the process.
## Pass report_missing = false to probe without logging, which the narration
## pump does before falling back to TTS.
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


## One log line per missing id for the life of the process. Only ids with
## neither a file nor a narration sentence ever reach this.
func _report_missing(id: StringName) -> void:
	if _missing_reported.has(id):
		return
	_missing_reported[id] = true
	print("AudioManager: no audio for \"%s\" yet, continuing silently." % String(id))
