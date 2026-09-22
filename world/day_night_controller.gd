## The day and night the smart-lighting activity is built on.
##
## In 3D that means one [DirectionalLight3D] and one [WorldEnvironment]: the sun
## swings down and cools off, the sky darkens, and the ambient fill drops with
## it. Nothing else in the scene has to know what time it is.
##
## Reduced motion is the constraint that shapes this node. A slow drifting tint
## is exactly the kind of continuous background movement that has to stop, so
## with reduced motion on there is no cycling and no easing: the light steps
## between day and night when something asks it to, and then holds still.
##
## The light level is never the only cue. Buildings swap the shape of their
## status mark from a solid block to a hollow ring, so night is readable with the
## colour and the brightness both taken away.
class_name DayNightController
extends Node

signal phase_changed(phase: float)
signal night_changed(is_night: bool)

## The sun. Its colour, energy and pitch are all driven.
@export var light_path: NodePath

## The [WorldEnvironment] whose sky and ambient colour are driven. A missing
## [Environment] resource is built here rather than being an error, so a scene
## that forgot one still gets a day and a night.
@export var environment_path: NodePath

## Day sky, palette "sky" #2FA8E0.
@export var day_sky: Color = Color("2FA8E0")
## Night sky, palette "slate" #2A3140.
@export var night_sky: Color = Color("2A3140")

@export var day_light: Color = Color(1.0, 0.972, 0.902, 1.0)
@export var night_light: Color = Color(0.435, 0.51, 0.74, 1.0)

@export var day_light_energy: float = 1.15
@export var night_light_energy: float = 0.28

## Ambient fill, which is what stops the shaded side of a Kenney model going to
## pure black at night.
@export var day_ambient_energy: float = 0.45
@export var night_ambient_energy: float = 0.32

## Sun pitch in degrees, negative pointing down. High and overhead by day, low
## and raking at night.
@export var day_sun_pitch: float = -52.0
@export var night_sun_pitch: float = -14.0

## Seconds for one full day to night transition when it is animated.
@export var transition_time: float = 2.0

## Free-running cycle. Off by default and force-disabled under reduced motion.
@export var auto_cycle: bool = false
@export var cycle_duration: float = 40.0

## 0 is full day, 1 is full night.
var phase: float = 0.0

var _goal: float = 0.0
var _light: DirectionalLight3D = null
var _environment: Environment = null
var _is_night: bool = false
var _clock: float = 0.0


func _ready() -> void:
	_light = get_node_or_null(light_path) as DirectionalLight3D
	_resolve_environment()
	_goal = phase
	_apply()
	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	_refresh_processing()


func _on_profile_changed(_profile: AccessibilityProfile) -> void:
	_refresh_processing()
	if AccessibilityManager.is_reduced_motion():
		phase = _goal
		_apply()


func is_night() -> bool:
	return _is_night


## The [Environment] actually being driven, for a caller that wants to read the
## sky colour without guessing where it lives.
func get_environment() -> Environment:
	return _environment


## Ask for day or night. Under reduced motion this lands immediately; otherwise
## it eases over [member transition_time].
func set_night(night: bool) -> void:
	set_phase(1.0 if night else 0.0)


func set_phase(value: float) -> void:
	_goal = clampf(value, 0.0, 1.0)
	if AccessibilityManager.is_reduced_motion() or transition_time <= 0.0:
		phase = _goal
		_apply()
		return
	set_process(true)


## Jump straight there with no transition, whatever the profile says.
func snap_phase(value: float) -> void:
	_goal = clampf(value, 0.0, 1.0)
	phase = _goal
	_apply()


func _resolve_environment() -> void:
	var holder := get_node_or_null(environment_path) as WorldEnvironment
	if holder == null:
		return
	if holder.environment == null:
		var built := Environment.new()
		built.background_mode = Environment.BG_COLOR
		built.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		holder.environment = built
	_environment = holder.environment


func _refresh_processing() -> void:
	var cycling := auto_cycle and not AccessibilityManager.is_reduced_motion()
	set_process(cycling or not is_equal_approx(phase, _goal))


func _process(delta: float) -> void:
	if auto_cycle and not AccessibilityManager.is_reduced_motion():
		var period := maxf(1.0, cycle_duration)
		_clock += delta
		phase = 0.5 - 0.5 * cos(TAU * (fmod(_clock, period) / period))
		_goal = phase
		_apply()
		return

	phase = move_toward(phase, _goal, delta / maxf(0.01, transition_time))
	_apply()
	if is_equal_approx(phase, _goal):
		set_process(false)


func _apply() -> void:
	if _environment != null:
		var sky := day_sky.lerp(night_sky, phase)
		_environment.background_color = sky
		_environment.ambient_light_color = sky.lerp(Color(0.6, 0.66, 0.85, 1.0), phase * 0.6)
		_environment.ambient_light_energy = lerpf(day_ambient_energy, night_ambient_energy, phase)

	if _light != null and is_instance_valid(_light):
		_light.light_color = day_light.lerp(night_light, phase)
		_light.light_energy = lerpf(day_light_energy, night_light_energy, phase)
		_light.rotation_degrees.x = lerpf(day_sun_pitch, night_sun_pitch, phase)

	phase_changed.emit(phase)

	var night := phase >= 0.5
	if night == _is_night:
		return
	_is_night = night
	night_changed.emit(_is_night)
