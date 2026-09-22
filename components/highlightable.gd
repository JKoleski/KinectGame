## Makes a thing stand out. Presentation only.
##
## Gameplay never tweens anything itself; it says "this matters now" by calling
## [method highlight] and this node decides what that looks like. Swapping the
## look of every highlight in the game is therefore one file, and gameplay code
## does not change.
##
## [b]It never writes to the shared Kenney material.[/b] Every model in a Kenney
## pack draws from one `colormap` atlas and shares one [Material] resource, so
## setting emission on it in place would light up every building in the city at
## once. This node duplicates the material the first time a thing is highlighted
## and installs the copy as a per-surface override, which leaves the original
## untouched and the neighbours dark. Per SURFACE, not
## [member GeometryInstance3D.material_override], because the Nature Kit meshes
## carry several materials at once and one override would flatten rock, grass and
## water into a single colour.
##
## Reduced motion is honoured by holding a steady bright state instead of
## pulsing. Nothing that carries meaning is ever conveyed by the pulse alone: the
## emission and the halo are both on the whole time the thing is highlighted.
class_name Highlightable
extends Node

## Node whose meshes are brightened. Any Node3D; every [MeshInstance3D] at or
## below it is picked up, which is what an imported Kenney scene looks like.
@export var visual_path: NodePath

## Optional ring or bracket shown while highlighted. Any Node3D; its visibility
## is driven and nothing else about it is touched.
@export var halo_path: NodePath

## Colour added to the model at full strength. Warm and bright, so it reads
## against both the day sky and the night city.
@export var highlight_emission: Color = Color(1.0, 0.84, 0.35, 1.0)

## How hard the emission pushes at full strength. Kenney models are flat-shaded,
## so a little goes a long way before the shape stops reading.
@export var highlight_energy: float = 0.35

## Seconds for one full pulse cycle.
@export var pulse_period: float = 1.1

var _visual: Node3D = null
var _halo: Node3D = null
var _highlighted: bool = false
var _pulses_left: int = 0
var _phase: float = 0.0

## MeshInstance3D -> Array[StandardMaterial3D], one entry per surface. Built on
## the first highlight and kept, so pulsing does not allocate every frame.
var _overrides: Dictionary = {}
var _prepared: bool = false


func _ready() -> void:
	_visual = get_node_or_null(visual_path) as Node3D
	_halo = get_node_or_null(halo_path) as Node3D
	if _halo != null:
		_halo.visible = false
	set_process(false)


func is_highlighted() -> bool:
	return _highlighted


func highlight() -> void:
	_highlighted = true
	_pulses_left = 0
	_phase = 0.0
	set_process(false)
	_paint(1.0)
	if _halo != null and is_instance_valid(_halo):
		_halo.visible = true


func unhighlight() -> void:
	_highlighted = false
	_pulses_left = 0
	_phase = 0.0
	set_process(false)
	_paint(0.0)
	if _halo != null and is_instance_valid(_halo):
		_halo.visible = false


## -1 pulses until told to stop. Under reduced motion this is a steady
## highlight, because a slow throb is exactly the thing that is being avoided.
func pulse(times: int = -1) -> void:
	highlight()
	if AccessibilityManager.is_reduced_motion():
		return
	_pulses_left = times
	_phase = 0.0
	set_process(true)


func _process(delta: float) -> void:
	if pulse_period <= 0.0:
		set_process(false)
		return
	_phase += delta / pulse_period
	while _phase >= 1.0:
		_phase -= 1.0
		if _pulses_left > 0:
			_pulses_left -= 1
			if _pulses_left == 0:
				_phase = 0.0
				set_process(false)
				_paint(1.0)
				return
	# Never drops below half strength, so the highlight still reads at the
	# trough for someone who only glances at the screen.
	_paint(0.5 + 0.5 * (0.5 - 0.5 * cos(_phase * TAU)))


func _paint(strength: float) -> void:
	_prepare()
	var energy := highlight_energy * clampf(strength, 0.0, 1.0)
	for key: Variant in _overrides:
		var instance := key as MeshInstance3D
		if instance == null or not is_instance_valid(instance):
			continue
		var materials: Array = _overrides[key]
		for i in materials.size():
			var material := materials[i] as StandardMaterial3D
			if material == null:
				continue
			material.emission = highlight_emission
			material.emission_energy_multiplier = energy
			material.emission_enabled = energy > 0.0


## Duplicate every surface material once, and install the copies. Idempotent, so
## the first highlight pays for it and nothing after does.
func _prepare() -> void:
	if _prepared:
		return
	if _visual == null or not is_instance_valid(_visual):
		_visual = get_node_or_null(visual_path) as Node3D
		if _visual == null:
			return
	_prepared = true
	for instance in collect_meshes(_visual):
		var materials: Array = []
		for surface in instance.mesh.get_surface_count():
			materials.append(own_surface_material(instance, surface))
		_overrides[instance] = materials


## Every [MeshInstance3D] at or below [param root], including root itself.
##
## An imported Kenney GLB is a wrapper [Node3D] with the mesh underneath, and
## some of them nest a second mesh inside the first, so this walks the lot.
static func collect_meshes(root: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if root == null:
		return found
	var instance := root as MeshInstance3D
	if instance != null and instance.mesh != null:
		found.append(instance)
	for child in root.get_children():
		found.append_array(collect_meshes(child))
	return found


## A [StandardMaterial3D] that belongs to this one mesh instance and nothing
## else, installed as a surface override and returned ready to edit.
##
## Call this instead of touching [method Mesh.surface_get_material], which hands
## back the resource every other copy of the model is drawing with.
static func own_surface_material(instance: MeshInstance3D, surface: int) -> StandardMaterial3D:
	if instance == null or instance.mesh == null:
		return null
	if surface < 0 or surface >= instance.mesh.get_surface_count():
		return null

	var existing := instance.get_surface_override_material(surface)
	if existing is StandardMaterial3D:
		return existing as StandardMaterial3D

	var source := instance.mesh.surface_get_material(surface)
	var copy: StandardMaterial3D = null
	if source is StandardMaterial3D:
		copy = (source as StandardMaterial3D).duplicate() as StandardMaterial3D
	else:
		# A model with no material, or one using something exotic. A plain white
		# override is visible and honest rather than silently doing nothing.
		copy = StandardMaterial3D.new()
	instance.set_surface_override_material(surface, copy)
	return copy
