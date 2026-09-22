## Makes water look like it is going somewhere.
##
## A dam that holds water back and lets it out is the one thing at the hydro site
## a player has to be able to read, and a flat blue plane beside a pale wall does
## not say it. This node scrolls a banded texture across whatever surfaces it is
## pointed at, so the spillway sheets fall and the river below moves.
##
## It lives in [code]minigames/base[/code] beside [BatteryGauge] for the same
## reason that one does: it is shared presentation with no gameplay in it, used
## by the hydro activity and by the hydro site in the city scene, and neither of
## those owns it.
##
## [b]It builds its own texture.[/b] Scrolling the UVs of a plain coloured
## material shows nothing at all, and no pack in the project ships a water
## texture, so the bands are generated here: the procedural-primitive fallback
## from ARCHITECTURE.md rather than a blocker.
##
## [b]It never writes to a shared material.[/b] Two spillway sheets in one scene
## normally point at the same [StandardMaterial3D] sub-resource, so the material
## is duplicated per mesh instance and installed as a surface override, the same
## rule [Highlightable] follows and for the same reason.
##
## Under reduced motion the scroll stops and the bands hold still. The water
## still reads as water, because the banding is shape rather than movement, and
## nothing in the game depends on the flow being animated.
class_name FlowingWater
extends Node3D

## The [MeshInstance3D]s to animate. Every one gets its own copy of its own
## material, so they can share a sub-resource in the scene file safely.
@export var surfaces: Array[NodePath] = []

## UV units per second. One unit is one full band cycle, so with
## [member band_count] at 6 this is roughly "six ripples a second per unit".
@export var flow_speed: float = 0.35

## Which way the bands travel in UV space. Down the face of a spillway is
## +V; along a river is usually +V as well once the plane is laid out.
@export var flow_direction: Vector2 = Vector2(0.0, 1.0)

## Body of the water, palette "deep" #1667A8 by default.
@export var water_color: Color = Color(0.086, 0.404, 0.659, 1.0)

## The bright crest between bands. White foam on a spillway, a paler blue on a
## river.
@export var foam_color: Color = Color(0.85, 0.94, 0.98, 1.0)

## How many bright bands fit across one tile of the texture.
@export_range(1, 24) var band_count: int = 6

## How many times the texture repeats across the surface. Raise it on a long
## river so the bands do not stretch into stripes.
@export var uv_tiling: Vector2 = Vector2(1.0, 1.0)

## Roughen or smooth the bands. 0 is a hard-edged ladder, 1 is a soft swell.
@export_range(0.0, 1.0) var softness: float = 0.65

## Off for water that is being held back. The hydro activity starts with this
## false on the spillways and turns it on when the intake clears.
@export var flowing: bool = true:
	set = set_flowing

const TEXTURE_HEIGHT: int = 64
const TEXTURE_WIDTH: int = 4

var _materials: Array[StandardMaterial3D] = []
var _offset: float = 0.0


func _ready() -> void:
	var texture := build_band_texture(water_color, foam_color, band_count, softness)
	for path in surfaces:
		var instance := get_node_or_null(path) as MeshInstance3D
		if instance == null:
			continue
		var material := _own_material(instance)
		if material == null:
			continue
		material.albedo_texture = texture
		material.texture_repeat = true
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		material.uv1_scale = Vector3(maxf(0.01, uv_tiling.x), maxf(0.01, uv_tiling.y), 1.0)
		_materials.append(material)
	AccessibilityManager.profile_changed.connect(_on_profile_changed)
	_refresh_processing()


func set_flowing(value: bool) -> void:
	flowing = value
	_refresh_processing()


## Where the bands currently sit. Exposed so a test can prove the water moved
## without watching pixels.
func scroll_offset() -> float:
	return _offset


func _on_profile_changed(_profile: AccessibilityProfile) -> void:
	_refresh_processing()


func _refresh_processing() -> void:
	if not is_inside_tree():
		return
	set_process(flowing and not _materials.is_empty() and not AccessibilityManager.is_reduced_motion())


func _process(delta: float) -> void:
	_offset += flow_speed * delta
	# Wrap so the number never grows without bound over a long session, which
	# would eventually cost the texture lookup its precision.
	_offset = fmod(_offset, 1.0)
	var direction := flow_direction if not flow_direction.is_zero_approx() else Vector2.DOWN
	var step := direction.normalized() * _offset
	for material in _materials:
		material.uv1_offset = Vector3(step.x, step.y, 0.0)


## The mesh's own material, duplicated once so this node cannot tint every other
## surface sharing the same sub-resource.
func _own_material(instance: MeshInstance3D) -> StandardMaterial3D:
	var source := instance.get_surface_override_material(0)
	if source == null and instance.mesh != null and instance.mesh.get_surface_count() > 0:
		source = instance.mesh.surface_get_material(0)
	var copy: StandardMaterial3D = null
	if source is StandardMaterial3D:
		copy = (source as StandardMaterial3D).duplicate() as StandardMaterial3D
	else:
		copy = StandardMaterial3D.new()
		copy.albedo_color = water_color
	instance.set_surface_override_material(0, copy)
	return copy


## A vertical ladder of bright bands on a darker body, tiling seamlessly.
##
## Static and public so the dam face can borrow the same bands for its
## streaking without a second copy of the arithmetic.
static func build_band_texture(
	body: Color, band: Color, bands: int, soften: float
) -> ImageTexture:
	var image := Image.create(TEXTURE_WIDTH, TEXTURE_HEIGHT, false, Image.FORMAT_RGBA8)
	var count := maxi(1, bands)
	for y in TEXTURE_HEIGHT:
		var t := float(y) / float(TEXTURE_HEIGHT)
		var wave := 0.5 - 0.5 * cos(t * TAU * float(count))
		# A hard edge reads as a painted stripe, a pure sine reads as a gradient.
		# Mixing the two is what looks like moving water.
		var hard := 1.0 if wave > 0.5 else 0.0
		var mixed := lerpf(hard, wave, clampf(soften, 0.0, 1.0))
		var colour := body.lerp(band, mixed)
		for x in TEXTURE_WIDTH:
			image.set_pixel(x, y, colour)
	return ImageTexture.create_from_image(image)
