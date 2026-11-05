## Sound by semantic id. Callers say what they mean, never where a file lives.
## Narration plays one voice at a time, because overlapping instructions are worse than silence for these players.
## Without TTS a text-backed id counts as said, so the queue never stalls waiting for a voice.
extends Node

const SEARCH_DIRECTORIES: Array[String] = [
	"res://assets/audio/narration/",
	"res://assets/audio/sfx/",
	"res://assets/audio/",
]
const EXTENSIONS: Array[String] = [".ogg", ".wav", ".mp3"]
const SFX_VOICES: int = 6

## Seconds of TTS idle before the queue gives up on the end callback. Covers the start-up gap, far shorter than any sentence.
const TTS_WATCHDOG_SECONDS: float = 1.2

var _narration: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _next_sfx: int = 0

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

var _cache: Dictionary = {}
var _missing_reported: Dictionary = {}


func _ready() -> void:
	_narration = AudioStreamPlayer.new()
	_narration.name = "Narration"
	_narration.bus = &"Master"
	_narration.finished.connect(_on_narration_finished)
	add_child(_narration)

	for i in SFX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Sfx%d" % i
		voice.bus = &"Master"
		add_child(voice)
		_sfx_pool.append(voice)

	_init_tts()

	# Only the autoload registers; a private test instance leaves the hooks alone.
	if get_parent() == get_tree().root and name == &"AudioManager":
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_INSTRUCTION, play_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_STOP_INSTRUCTION, stop_instruction)
		UTFKctHost.set_hook(UTFKctHost.HOOK_SET_NARRATION_ENABLED, set_narration_enabled)
		UTFKctHost.set_hook(UTFKctHost.HOOK_PLAY_SFX, play_sfx)


func _process(delta: float) -> void:
	_watchdog_tts(delta)


## Cache the system voices and register the utterance callbacks. An empty voice list is normal, not an error.
func _init_tts() -> void:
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
	if not _speaking or _tts_live_utterance < 0:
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
	# Slightly slow, level voice: players who need a beat to parse words.
	DisplayServer.tts_speak(text, _voice_id_for(language), 50, 1.0, 0.9, _tts_live_utterance)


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
