## 3D props for the six energy types thrown through Energy Slice. Style 0 is
## the tinted Kenney set; style 1 is the stylized set in assets/models/stylized.
## Each prop sits inside a glowing orb, drawn in 2D by energy_slice.gd, and
## carries an inverted-hull outline glow in its category colour.
extends RefCounted

const OUTLINE_SHADER := preload("res://minigames/energy_slice/shaders/model_outline.gdshader")
const RIM_SHADER := preload("res://minigames/energy_slice/shaders/model_rim.gdshader")

const MODELS := {
	&"oil": preload("res://assets/models/industrial/detail-tank-large.glb"),
	&"gas": preload("res://assets/models/industrial/detail-tank.glb"),
	&"coal": preload("res://assets/models/nature/rock_largeA.glb"),
	&"water": preload("res://assets/models/industrial/water-tower.glb"),
	&"wind": preload("res://assets/models/industrial/windmill-low.glb"),
	&"solar": preload("res://assets/models/industrial/solar-panel-landscape.glb"),
}
## Loaded on demand, so the game still runs before set B is imported.
const STYLIZED_DIR := "res://assets/models/stylized/"
const STYLE_KENNEY := 0
const STYLE_STYLIZED := 1

const FOSSIL_COLOR := Color("ffae62")
const CLEAN_COLOR := Color("58e6d0")
## Orange around oil, gas and coal, blue around clean sources, on the orb and the outline.
const FOSSIL_GLOW := Color("ff8a2a")
const CLEAN_GLOW := Color("3f9dff")
const TINTS := {
	&"oil": Color(0.34, 0.48, 0.56),
	&"gas": Color(1.0, 0.79, 0.53),
	&"coal": Color(0.38, 0.40, 0.42),
	&"water": Color(0.65, 0.85, 1.0),
}

## Outline widths are in fitted model units, where a prop's longest side is 1.
const OUTLINE_WIDTH := 0.06
const OUTLINE_STRENGTH := 0.9
const EXTRA_OUTLINE_WIDTH := 0.085
const EXTRA_OUTLINE_STRENGTH := 1.2
const RIM_STRENGTH := 0.5
const ROTOR_TURNS_PER_SECOND := 1.5
const CALM_ROTOR_TURNS_PER_SECOND := 0.25
## Hull vertices closer than this, in mesh units, share one averaged normal.
const WELD_STEP := 0.0001

## Every instance of a kind and style shares the same meshes, so the fit, the
## tinted materials and the outline hulls are made once, not on every throw.
## "kind:style" -> {"scale": float, "centre": Vector3}.
static var _fits: Dictionary = {}
## Kind -> {source material -> tinted copy}.
static var _tinted: Dictionary = {}
## Stylized model path -> PackedScene, or null when it is not there.
static var _scenes: Dictionary = {}
## Source Mesh -> its outline hull ArrayMesh.
static var _hulls: Dictionary = {}
## fossil * 2 + extra -> outline material.
static var _outlines: Dictionary = {}
## fossil -> rim material.
static var _rims: Dictionary = {}


static func create_target(kind: StringName, style: int = 0) -> Node3D:
	var actor := Node3D.new()
	actor.name = "Energy_%s" % String(kind)
	actor.set_meta(&"fossil", EnergySliceRules.is_fossil(kind))
	var model := _model(kind, style)
	actor.add_child(model)
	var rotor := model.find_child("Rotor", true, false) as Node3D
	if rotor != null:
		actor.set_meta(&"rotor", rotor)
	return actor


static func create_fragment(kind: StringName, side: int, style: int = 0) -> Node3D:
	var fragment := Node3D.new()
	fragment.name = "Cut_%s" % String(kind)
	fragment.set_meta(&"fossil", EnergySliceRules.is_fossil(kind))
	var model := _model(kind, style)
	model.scale.x *= 0.47
	model.position.x += float(side) * 0.20
	fragment.add_child(model)
	var seam := MeshInstance3D.new()
	var surface := BoxMesh.new()
	surface.size = Vector3(0.045, 0.70, 0.54)
	seam.mesh = surface
	seam.position.x = -float(side) * 0.035
	seam.material_override = _glow_material(FOSSIL_COLOR if EnergySliceRules.is_fossil(kind) else CLEAN_COLOR)
	seam.set_meta(&"seam", true)
	fragment.add_child(seam)
	return fragment


## The wind model's rotor, or null for every other prop.
static func rotor_of(actor: Node3D) -> Node3D:
	return actor.get_meta(&"rotor", null) as Node3D


static func turn_rotor(rotor: Node3D, delta: float, calm: bool) -> void:
	var turns := CALM_ROTOR_TURNS_PER_SECOND if calm else ROTOR_TURNS_PER_SECOND
	rotor.rotation.z = fposmod(rotor.rotation.z + TAU * turns * delta, TAU)


## Switches a prop or cut piece between the plain look and the extra-graphics
## look: a stronger outline and a rim light in the category colour.
static func apply_extra(actor: Node3D, on: bool) -> void:
	var fossil := bool(actor.get_meta(&"fossil", false))
	for node in actor.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.has_meta(&"outline"):
			mesh.material_override = _outline_material(fossil, on)
		elif not mesh.has_meta(&"seam"):
			mesh.material_overlay = _rim_material(fossil) if on else null


## A rim-and-fire overlay for one burning cut, shared by both of its pieces.
static func fire_material(fossil: bool, amount: float, flicker: bool, phase: float) -> ShaderMaterial:
	var material := _overlay_material(fossil)
	material.set_shader_parameter(&"fire_amount", amount)
	material.set_shader_parameter(&"flicker", 1.0 if flicker else 0.0)
	material.set_shader_parameter(&"phase", phase)
	return material


static func ignite(fragment: Node3D, material: ShaderMaterial) -> void:
	for node in fragment.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.has_meta(&"outline") and not mesh.has_meta(&"seam"):
			mesh.material_overlay = material


## The bounds of every model mesh under [param root], in root's own space.
## Outline hulls and the cut seam are left out.
static func bounds_in(root: Node3D) -> AABB:
	return _bounds(root, root.find_children("*", "MeshInstance3D", true, false))


## A fitted, outlined model under a wrapper that holds its display tilt. The
## wrapper's origin is the model's bounds centre, so it spins about its middle.
static func _model(kind: StringName, style: int) -> Node3D:
	var used := style
	var scene: PackedScene = null
	if style == STYLE_STYLIZED:
		scene = _stylized_scene(kind)
	if scene == null:
		used = STYLE_KENNEY
		scene = MODELS.get(kind) as PackedScene
	var instance := scene.instantiate() as Node3D
	var meshes := instance.find_children("*", "MeshInstance3D", true, false)
	var key := "%s:%d" % [kind, used]
	if not _fits.has(key):
		_fits[key] = _fit(instance, meshes)
	if used == STYLE_KENNEY and TINTS.has(kind):
		_tint(kind, meshes)
	var fit: Dictionary = _fits[key]
	var fit_scale := float(fit["scale"])
	instance.scale = Vector3.ONE * fit_scale
	instance.position = -Vector3(fit["centre"]) * fit_scale
	var fossil := EnergySliceRules.is_fossil(kind)
	for mesh_node in meshes:
		_add_outline(mesh_node as MeshInstance3D, fossil)
	var wrapper := Node3D.new()
	wrapper.name = "Model"
	wrapper.rotation_degrees = Vector3(-12.0, 22.0, 0.0)
	wrapper.add_child(instance)
	return wrapper


static func _stylized_scene(kind: StringName) -> PackedScene:
	var path := STYLIZED_DIR + String(kind) + ".glb"
	if not _scenes.has(path):
		var scene: PackedScene = null
		if ResourceLoader.exists(path):
			scene = load(path) as PackedScene
		_scenes[path] = scene
	return _scenes[path] as PackedScene


static func _tint(kind: StringName, meshes: Array[Node]) -> void:
	var tinted: Dictionary = _tinted.get_or_add(kind, {})
	for mesh_node in meshes:
		var mesh := mesh_node as MeshInstance3D
		if mesh.mesh == null:
			continue
		for surface in range(mesh.mesh.get_surface_count()):
			var source := mesh.get_active_material(surface) as StandardMaterial3D
			if source == null:
				continue
			if not tinted.has(source):
				var copy := source.duplicate() as StandardMaterial3D
				copy.albedo_color *= TINTS[kind]
				tinted[source] = copy
			mesh.set_surface_override_material(surface, tinted[source])


## The scale that fits a model's longest side to 1, and its bounds centre
## before scaling, both measured with every node transform under the root.
static func _fit(root: Node3D, meshes: Array[Node]) -> Dictionary:
	var bounds := _bounds(root, meshes)
	var span := maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	return {"scale": 1.0 / maxf(0.001, span), "centre": bounds.get_center()}


static func _bounds(root: Node3D, meshes: Array[Node]) -> AABB:
	var bounds := AABB()
	var first := true
	for node in meshes:
		var mesh := node as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.has_meta(&"outline") or mesh.has_meta(&"seam"):
			continue
		var box := _to_root(mesh, root) * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	return bounds


static func _to_root(node: Node3D, root: Node3D) -> Transform3D:
	var xf := node.transform
	var parent := node.get_parent()
	while parent != null and parent != root:
		if parent is Node3D:
			xf = (parent as Node3D).transform * xf
		parent = parent.get_parent()
	return xf


static func _add_outline(mesh: MeshInstance3D, fossil: bool) -> void:
	if mesh.mesh == null:
		return
	var hull := MeshInstance3D.new()
	hull.name = "Outline"
	hull.mesh = _hull_mesh(mesh.mesh)
	hull.material_override = _outline_material(fossil, false)
	hull.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hull.set_meta(&"outline", true)
	mesh.add_child(hull)


## A copy of [param source] whose normals are averaged across every vertex at
## the same position, so pushing the hull out along them leaves no cracks.
static func _hull_mesh(source: Mesh) -> ArrayMesh:
	var cached := _hulls.get(source) as ArrayMesh
	if cached != null:
		return cached
	# One weld across every surface: a hard edge between two materials must not crack either.
	var lookup: Dictionary = {}
	var sums := PackedVector3Array()
	var parts: Array[Dictionary] = []
	for surface in range(source.get_surface_count()):
		if source is ArrayMesh and (source as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals := PackedVector3Array()
		if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
			normals = arrays[Mesh.ARRAY_NORMAL]
		var indices := PackedInt32Array()
		if arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
			indices = arrays[Mesh.ARRAY_INDEX]
		var ids := PackedInt32Array()
		ids.resize(vertices.size())
		for i in range(vertices.size()):
			var key := Vector3i((vertices[i] / WELD_STEP).round())
			var id := int(lookup.get(key, -1))
			if id < 0:
				id = sums.size()
				lookup[key] = id
				sums.append(Vector3.ZERO)
			ids[i] = id
			if normals.size() == vertices.size():
				sums[id] += normals[i]
		if normals.size() != vertices.size():
			sums = _face_normal_sums(vertices, indices, ids, sums)
		parts.append({"vertices": vertices, "indices": indices, "ids": ids})
	var hull := ArrayMesh.new()
	for part: Dictionary in parts:
		var vertices: PackedVector3Array = part["vertices"]
		var indices: PackedInt32Array = part["indices"]
		var ids: PackedInt32Array = part["ids"]
		var smooth := PackedVector3Array()
		smooth.resize(vertices.size())
		for i in range(vertices.size()):
			var summed := sums[ids[i]]
			smooth[i] = summed.normalized() if summed.length_squared() > 1e-12 else Vector3.UP
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = vertices
		out[Mesh.ARRAY_NORMAL] = smooth
		if not indices.is_empty():
			out[Mesh.ARRAY_INDEX] = indices
		hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	_hulls[source] = hull
	return hull


## For a mesh without normals: area-weighted face normals, assuming Godot's
## clockwise front faces.
static func _face_normal_sums(vertices: PackedVector3Array, indices: PackedInt32Array,
		ids: PackedInt32Array, sums: PackedVector3Array) -> PackedVector3Array:
	var count := indices.size() if not indices.is_empty() else vertices.size()
	for corner in range(0, count - 2, 3):
		var a := indices[corner] if not indices.is_empty() else corner
		var b := indices[corner + 1] if not indices.is_empty() else corner + 1
		var c := indices[corner + 2] if not indices.is_empty() else corner + 2
		var face := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		sums[ids[a]] += face
		sums[ids[b]] += face
		sums[ids[c]] += face
	return sums


static func _outline_material(fossil: bool, extra: bool) -> ShaderMaterial:
	var key := int(fossil) * 2 + int(extra)
	if not _outlines.has(key):
		var material := ShaderMaterial.new()
		material.shader = OUTLINE_SHADER
		material.set_shader_parameter(&"glow_color", FOSSIL_GLOW if fossil else CLEAN_GLOW)
		material.set_shader_parameter(&"width", EXTRA_OUTLINE_WIDTH if extra else OUTLINE_WIDTH)
		material.set_shader_parameter(&"strength", EXTRA_OUTLINE_STRENGTH if extra else OUTLINE_STRENGTH)
		_outlines[key] = material
	return _outlines[key]


static func _rim_material(fossil: bool) -> ShaderMaterial:
	if not _rims.has(fossil):
		_rims[fossil] = _overlay_material(fossil)
	return _rims[fossil]


static func _overlay_material(fossil: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = RIM_SHADER
	material.set_shader_parameter(&"rim_color", FOSSIL_GLOW if fossil else CLEAN_GLOW)
	material.set_shader_parameter(&"rim_strength", RIM_STRENGTH)
	return material


static func _glow_material(ink: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = ink
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = ink
	material.emission_energy_multiplier = 1.7
	return material
