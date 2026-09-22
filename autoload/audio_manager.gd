## Sound by semantic id. Callers say what they mean, never where a file lives.
##
## Narration is a queue with exactly one voice at a time, because two spoken
## instructions overlapping is worse than silence for the players this game is
## for. A missing id logs once and is then silent forever, so an unfinished
## audio pass never blocks play or floods the console.
extends Node

const SEARCH_DIRECTORIES: Array[String] = [
	"res://assets/audio/narration/",
	"res://assets/audio/sfx/",
	"res://assets/audio/music/",
	"res://assets/audio/",
]
const EXTENSIONS: Array[String] = [".ogg", ".wav", ".mp3"]
const SFX_VOICES: int = 6

var _narration: AudioStreamPlayer
var _music: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _next_sfx: int = 0

var _narration_queue: Array[StringName] = []
var _narration_enabled: bool = true
var _speaking: bool = false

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
	_narration.stop()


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
	# Walk past ids with no audio behind them rather than stalling the queue on
	# the first gap.
	while not _narration_queue.is_empty():
		var id: StringName = _narration_queue.pop_front()
		var stream := _resolve(id)
		if stream == null:
			continue
		_speaking = true
		_narration.stream = stream
		_narration.play()
		return


func _on_narration_finished() -> void:
	_speaking = false
	_pump_narration()


## Semantic id to a stream, or null. Resolution is cached including misses, so
## a missing id costs one filesystem probe for the life of the process.
func _resolve(id: StringName) -> AudioStream:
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
	if found == null and not _missing_reported.has(id):
		_missing_reported[id] = true
		print("AudioManager: no audio for \"%s\" yet, continuing silently." % String(id))
	return found
