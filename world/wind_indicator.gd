## Where the wind is blowing, made visible.
##
## Two parts: a flat arrow on the ground showing the downwind heading, and a
## band of small drifting quads travelling the same way, so the direction can
## be read from motion as well as from a shape. Both answer one call,
## [method set_wind_to_degrees].
##
## The streamers are scenery with an opinion: they never gate anything, they
## stop dead under reduced motion, and they use no Timer nodes, just their own
## process step. The yaw convention is the arrow texture's: 0 degrees points
## along the parent's +X, matching a PlaneMesh whose texture points right.
class_name WindIndicator
extends Node3D

signal wind_changed(to_degrees: float)

## The flat arrow quad. Rotation is driven here; nothing else about it moves.
@export var arrow_path: NodePath

## How many drifting quads ride the wind.
@export_range(2, 16) var streamer_count: int = 6

## Metres a streamer travels per second.
@export var drift_speed: float = 3.0

## Metres of travel before a streamer wraps back upwind.
@export_range(4.0, 60.0) var drift_span: float = 16.0

## How far either side of the wind line the streamers spread.
@export var streamer_spread: float = 5.0

## Quad size in metres.
@export var streamer_size: float = 0.55

## Altitude band for the streamers, above this node's origin.
@export var streamer_height: float = 3.0

const COLOUR_STREAMER := Color(0.95, 0.92, 0.75, 0.6)

var _arrow: Node3D = null
var _streamers: Array[MeshInstance3D] = []
var _direction := Vector3(1.0, 0.0, 0.0)
var _to_degrees: float = 0.0


func _ready() -> void:
	_arrow = get_node_or_null(arrow_path) as Node3D
	_build_streamers()
	set_wind_to_degrees(0.0)


func _process(delta: float) -> void:
	if AccessibilityManager.is_reduced_motion():
		return
	for i in _streamers.size():
		var streamer := _streamers[i]
		var travelled := float(streamer.get_meta(&"travel", 0.0)) + drift_speed * delta
		if travelled > drift_span:
			travelled -= drift_span
		streamer.set_meta(&"travel", travelled)
		streamer.position = _point_along_wind(travelled, float(streamer.get_meta(&"lane", 0.0)))


## Point the arrow and the streamers at a downwind heading. `to_degrees` is a
## yaw about Y in the parent's space; 0 points along +X, 90 along -Z.
func set_wind_to_degrees(to_degrees: float) -> void:
	_to_degrees = wrapf(to_degrees, -180.0, 180.0)
	var radians := deg_to_rad(_to_degrees)
	# Yaw rotates +X toward -Z in Godot's left-handed-looking Y-up convention.
	_direction = Vector3(cos(radians), 0.0, -sin(radians)).normalized()
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.rotation_degrees.y = _to_degrees
	for i in _streamers.size():
		var streamer := _streamers[i]
		streamer.position = _point_along_wind(
			float(streamer.get_meta(&"travel", 0.0)),
			float(streamer.get_meta(&"lane", 0.0))
		)
		# The quad's long side lies along local X, same convention as the
		# arrow texture, so the same yaw squares them both up with the wind.
		streamer.rotation_degrees.y = _to_degrees
	wind_changed.emit(_to_degrees)


func get_wind_to_degrees() -> float:
	return _to_degrees


func _point_along_wind(travelled: float, lane: float) -> Vector3:
	var side := Vector3(-_direction.z, 0.0, _direction.x)
	var along := -0.5 * drift_span + travelled
	return _direction * along + side * lane + Vector3.UP * streamer_height


func _build_streamers() -> void:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(streamer_size * 2.0, streamer_size)
	mesh.orientation = PlaneMesh.FACE_Y

	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = COLOUR_STREAMER
	material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	mesh.material = material

	for i in streamer_count:
		var streamer := MeshInstance3D.new()
		streamer.name = "Streamer%d" % i
		streamer.mesh = mesh
		streamer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Stagger so the band never reads as one solid curtain.
		streamer.set_meta(&"travel", drift_span * float(i) / float(streamer_count))
		var lane := 0.0
		if streamer_count > 1:
			lane = streamer_spread * (float(i) / float(streamer_count - 1) - 0.5) * 2.0
		streamer.set_meta(&"lane", lane)
		add_child(streamer)
		_streamers.append(streamer)
