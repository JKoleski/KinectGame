## The sound of one train: rails and rumble that move around the screen with it, and a whistle as it sets off.
## The 2D players pan and fade with the distance from the screen's centre.
extends Node2D

const RAILS := preload("res://assets/audio/train/rails.ogg")
const WHISTLE := preload("res://assets/audio/train/whistle.ogg")
## How far the rails carry, in window heights. The train starts and ends further out than this, so it fades in and out.
const RAILS_REACH := 1.1
## The whistle blows while the train is still off screen, so it has to carry further.
const WHISTLE_REACH := 3.0
const LEAVE_SECONDS := 0.6
const SILENT_DB := -50.0
## A round that stops feeding positions has paused or lost its player, so the train has stopped too.
const STALL_SECONDS := 0.2

var _rails: AudioStreamPlayer2D
var _whistle: AudioStreamPlayer2D
var _unfed := 0.0
var _leaving := false


func _ready() -> void:
	_rails = _player("Rails", RAILS, RAILS_REACH)
	(_rails.stream as AudioStreamOggVorbis).loop = true
	_whistle = _player("Whistle", WHISTLE, WHISTLE_REACH)


## Call every frame the train moves, with its middle in screen points.
func follow(point: Vector2) -> void:
	global_position = point
	_unfed = 0.0


## The train has gone: fades what is left, then frees itself.
func leave() -> void:
	_leaving = true
	_set_paused(false)
	var fade := create_tween()
	fade.tween_property(_rails, ^"volume_db", SILENT_DB, LEAVE_SECONDS)
	fade.tween_callback(queue_free)


func _process(delta: float) -> void:
	if _leaving:
		return
	_unfed += delta
	_set_paused(_unfed > STALL_SECONDS)


func _set_paused(paused: bool) -> void:
	_rails.stream_paused = paused
	_whistle.stream_paused = paused


func _player(node_name: String, stream: AudioStream, reach: float) -> AudioStreamPlayer2D:
	var player := AudioStreamPlayer2D.new()
	player.name = node_name
	player.stream = stream
	player.max_distance = get_viewport_rect().size.y * reach
	player.attenuation = 1.0
	player.panning_strength = 1.0
	player.bus = AudioManager.GAME_BUS
	add_child(player)
	player.play()
	return player
