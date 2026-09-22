## A building in the city. Lit when the grid can feed it, dark when it cannot.
##
## Lit and unlit differ by more than brightness. The building's own material
## fades its emission up, and a status mark on the roof swaps SHAPE: a solid
## block when the building has power, a hollow ring when it does not. That is a
## colour-blindness and low-vision requirement carried over from the 2D art,
## where the windows themselves changed from solid rectangles to hollow rings.
## Do not reduce this to dimming the emission and nothing else.
##
## The building owns its [EnergyConsumer], instantiates its own Kenney model and
## builds its own status mark, so placing one in the city scene is a position, a
## model and a number.
##
## Emission goes onto a duplicated per-surface material, never the shared Kenney
## one. See [Highlightable] for why: every model in a pack draws from the same
## colormap material, so lighting one in place would light the whole city.
class_name CityBuilding
extends Node3D

signal lit_changed(lit: bool)

## The Kenney building. Any imported .glb scene; commercial and suburban both
## work, and so does an industrial one for a works or a depot.
@export var model: PackedScene

## Uniform scale for the model. Kenney city-kit buildings are roughly one road
## tile wide, so 1.0 keeps it on the grid.
@export var model_scale: float = 1.0

## Extra yaw so a row of identical models does not read as a row of clones.
@export var model_yaw_degrees: float = 0.0

## How much this building wants. Passed straight to the consumer.
@export var energy_required: float = 20.0

## Higher is served first when the city is short. The school sits above the
## ornamental towers.
@export var priority: int = 0

## Seconds for the lit/unlit cross-fade. Reduced motion swaps instantly instead.
@export var fade_time: float = 0.45

## Warm window light added to the model while it is powered.
@export var lit_emission: Color = Color(1.0, 0.835, 0.192, 1.0)
@export var lit_energy: float = 0.7

## The roof mark: solid block with power, hollow ring without. This is the cue
## that survives having the colour taken away, so turning it off should be a
## deliberate decision about one particular prop, not a default.
@export var draw_status_mark: bool = true
@export var status_mark_size: float = 0.34

## How far above the roof the mark sits. Small on purpose: far enough that the
## roof geometry does not swallow it, close enough that it still reads as part
## of the building rather than as something hovering over the city.
@export var status_mark_clearance: float = 0.08

## Pitch of the mark, degrees. -63 stands the ring up square to a camera looking
## down at 27 degrees, which is what CityController uses.
@export var status_mark_tilt: float = -63.0

## A flat dark ellipse under the building, standing in for a contact shadow.
@export var draw_ground_shadow: bool = true
@export var shadow_color: Color = Color(0.165, 0.192, 0.251, 0.55)

var _consumer: EnergyConsumer = null
var _model_root: Node3D = null
var _materials: Array[StandardMaterial3D] = []
var _mark: MeshInstance3D = null
var _mark_lit_mesh: Mesh = null
var _mark_unlit_mesh: Mesh = null
var _mark_lit_material: StandardMaterial3D = null
var _mark_unlit_material: StandardMaterial3D = null
var _shadow: MeshInstance3D = null
var _fade: float = 0.0
var _mark_state: int = -1


func _ready() -> void:
	_build_model()
	var bounds := local_bounds()
	_build_ground_shadow(bounds)
	_build_status_mark(bounds)

	_consumer = EnergyConsumer.new()
	_consumer.name = "EnergyConsumer"
	_consumer.energy_required = energy_required
	_consumer.priority = priority
	_consumer.powered_changed.connect(_on_powered_changed)
	add_child(_consumer)

	_fade = 0.0
	_apply_fade()
	set_process(false)


func get_consumer() -> EnergyConsumer:
	return _consumer


func is_lit() -> bool:
	return _consumer != null and _consumer.powered


## The model's bounding box in this node's local space. Empty until the model is
## built, which is why _ready does it in that order.
func local_bounds() -> AABB:
	var bounds := AABB()
	var first := true
	for instance in Highlightable.collect_meshes(_model_root):
		var world := instance.global_transform * instance.get_aabb()
		var local := global_transform.affine_inverse() * world
		if first:
			bounds = local
			first = false
		else:
			bounds = bounds.merge(local)
	return bounds


## Which shape the roof mark is showing: 1 solid block, 0 hollow ring, -1 none.
## The test for "more than brightness alone" reads this.
func status_mark_state() -> int:
	return _mark_state


func _on_powered_changed(powered: bool) -> void:
	lit_changed.emit(powered)
	if fade_time <= 0.0 or AccessibilityManager.is_reduced_motion():
		_fade = 1.0 if powered else 0.0
		_apply_fade()
		return
	set_process(true)


func _process(delta: float) -> void:
	var goal := 1.0 if is_lit() else 0.0
	_fade = move_toward(_fade, goal, delta / maxf(0.01, fade_time))
	_apply_fade()
	if is_equal_approx(_fade, goal):
		set_process(false)


func _apply_fade() -> void:
	var energy := lit_energy * _fade
	for material in _materials:
		if material == null:
			continue
		material.emission = lit_emission
		material.emission_energy_multiplier = energy
		material.emission_enabled = energy > 0.0
	_apply_mark()


## The shape swap. It lands at the halfway point of the fade rather than easing,
## because a shape that is half a block and half a ring says nothing.
func _apply_mark() -> void:
	if _mark == null or not is_instance_valid(_mark):
		return
	var wanted := 1 if _fade >= 0.5 else 0
	if wanted == _mark_state:
		return
	_mark_state = wanted
	if wanted == 1:
		_mark.mesh = _mark_lit_mesh
		_mark.material_override = _mark_lit_material
	else:
		_mark.mesh = _mark_unlit_mesh
		_mark.material_override = _mark_unlit_material


func _build_model() -> void:
	if model == null:
		return
	var instance := model.instantiate() as Node3D
	if instance == null:
		push_warning("CityBuilding at %s: model is not a 3D scene." % str(get_path()))
		return
	instance.name = "Model"
	instance.scale = Vector3.ONE * maxf(0.01, model_scale)
	instance.rotation_degrees.y = model_yaw_degrees
	add_child(instance)
	_model_root = instance

	for mesh_instance in Highlightable.collect_meshes(instance):
		for surface in mesh_instance.mesh.get_surface_count():
			var material := Highlightable.own_surface_material(mesh_instance, surface)
			if material != null:
				_materials.append(material)


func _build_status_mark(bounds: AABB) -> void:
	if not draw_status_mark:
		return

	var size := maxf(0.05, status_mark_size)

	var block := BoxMesh.new()
	block.size = Vector3(size, size, size)
	_mark_lit_mesh = block

	var ring := TorusMesh.new()
	ring.inner_radius = size * 0.42
	ring.outer_radius = size * 0.78
	ring.rings = 10
	ring.ring_segments = 20
	_mark_unlit_mesh = ring

	_mark_lit_material = StandardMaterial3D.new()
	_mark_lit_material.albedo_color = lit_emission
	_mark_lit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mark_lit_material.emission_enabled = true
	_mark_lit_material.emission = lit_emission
	_mark_lit_material.emission_energy_multiplier = 1.0

	# Palette "ink". Unshaded so the ring is the same near-black whichever way the
	# sun is pointing, which is what makes the hollow silhouette read against a
	# bright roof, a dark roof and the sky alike.
	_mark_unlit_material = StandardMaterial3D.new()
	_mark_unlit_material.albedo_color = Color(0.043, 0.055, 0.078, 1.0)
	_mark_unlit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_mark = MeshInstance3D.new()
	_mark.name = "StatusMark"
	_mark.mesh = _mark_unlit_mesh
	_mark.material_override = _mark_unlit_material
	_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var top := bounds.position.y + bounds.size.y if bounds.size.y > 0.0 else 1.0
	var centre := bounds.position + bounds.size * 0.5
	_mark.position = Vector3(centre.x, top + status_mark_clearance + size * 0.5, centre.z)
	# Stand the ring up to meet the camera. Lying flat it projects to a filled
	# ellipse from the game's fixed high angle and the hole stops reading, which
	# is the whole point of it being a ring.
	_mark.rotation_degrees.x = status_mark_tilt
	add_child(_mark)
	_mark_state = 0


func _build_ground_shadow(bounds: AABB) -> void:
	if not draw_ground_shadow or bounds.size.x <= 0.0:
		return
	var disc := CylinderMesh.new()
	disc.top_radius = maxf(bounds.size.x, bounds.size.z) * 0.62
	disc.bottom_radius = disc.top_radius
	disc.height = 0.02
	disc.radial_segments = 16
	disc.rings = 0

	var material := StandardMaterial3D.new()
	material.albedo_color = shadow_color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	_shadow = MeshInstance3D.new()
	_shadow.name = "GroundShadow"
	_shadow.mesh = disc
	_shadow.material_override = material
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var centre := bounds.position + bounds.size * 0.5
	_shadow.position = Vector3(centre.x, bounds.position.y + 0.012, centre.z)
	add_child(_shadow)
