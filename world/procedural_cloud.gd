## A cloud, built out of flattened spheres.
##
## Kenney has no cloud model in any of the six packs the game uses, and a cloud
## is the one prop the solar activities cannot do without. Rather than block on a
## missing asset, this is the documented fallback: a procedural primitive instead
## of a block, per the asset policy in ARCHITECTURE.md.
##
## Overlapping opaque spheres read as one soft mass; overlapping translucent ones
## show every seam where they intersect. So the default is opaque and unshaded,
## which also keeps the cloud the same flat white whatever the sun is doing,
## exactly like the 2D cloud it replaces.
##
## The material belongs to this cloud alone. Clouds are one of the few things a
## minigame tints (a shaded panel, a cloud clearing), and sharing one material
## between every cloud in the scene would mean tinting them all at once.
class_name ProceduralCloud
extends Node3D

## How many puffs the cloud is made of. Three reads as a cartoon cloud, six as a
## bank of one.
@export_range(1, 12) var puff_count: int = 5

## Radius of the middle puff, in world units. The others are scaled from it.
@export var radius: float = 1.0

## How squashed the cloud is vertically. 1.0 is a ball, 0.35 is a lozenge.
@export_range(0.1, 1.0) var flatten: float = 0.42

## How far the puffs spread sideways, as a multiple of [member radius].
@export var spread: float = 1.35

## Flat cloud white. Alpha below 1 switches the material to transparent, which
## makes the seams between puffs visible, so leave it opaque unless a minigame
## is deliberately fading a cloud out.
@export var color: Color = Color(1.0, 1.0, 1.0, 1.0)

## Same number, same cloud, every run. Two clouds in one scene should differ, so
## give them different seeds rather than leaving this at 0.
@export var shape_seed: int = 0

var _material: StandardMaterial3D = null
var _puffs: Array[MeshInstance3D] = []


func _ready() -> void:
	rebuild()


## Throw the puffs away and build them again. Called at ready, and by anything
## that changed an export at runtime.
func rebuild() -> void:
	for puff in _puffs:
		if is_instance_valid(puff):
			puff.queue_free()
	_puffs.clear()

	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var rng := RandomNumberGenerator.new()
	rng.seed = shape_seed

	var count := maxi(1, puff_count)
	for i in count:
		# Spread the puffs along a line and let the middle ones be the biggest,
		# which is what makes the silhouette read as a cloud and not a caterpillar.
		var t := 0.5 if count == 1 else float(i) / float(count - 1)
		var from_centre := absf(t - 0.5) * 2.0
		var puff_radius := radius * lerpf(1.0, 0.52, from_centre) * rng.randf_range(0.88, 1.12)

		var sphere := SphereMesh.new()
		sphere.radius = puff_radius
		sphere.height = puff_radius * 2.0
		sphere.radial_segments = 12
		sphere.rings = 6

		var instance := MeshInstance3D.new()
		instance.name = "Puff%d" % i
		instance.mesh = sphere
		instance.material_override = _material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.scale = Vector3(1.0, clampf(flatten, 0.1, 1.0), 0.85)
		instance.position = Vector3(
			(t - 0.5) * radius * spread * float(count),
			rng.randf_range(-0.12, 0.12) * radius,
			rng.randf_range(-0.3, 0.3) * radius
		)
		add_child(instance)
		_puffs.append(instance)


## The cloud's own material, for a minigame that wants to fade it.
func get_material() -> StandardMaterial3D:
	return _material


## Roughly how wide the cloud is, for placing it without overlapping the next one.
func width() -> float:
	return radius * spread * float(maxi(1, puff_count))
