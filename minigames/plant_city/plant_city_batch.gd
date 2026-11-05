## Merges models that never move into one mesh per material, so a whole city costs a few draw calls.
## Most buildings appear only once in a city, which is why instancing alone wouldn't help them.
extends RefCounted

const StageViewport = preload("res://minigames/common/stage_viewport.gd")

var _tools: Dictionary = {}
var _materials: Dictionary = {}
var _parts: Dictionary = {}


## Each mesh under [param node] as [mesh, transform relative to node].
static func parts_of(node: Node) -> Array:
	var out: Array = []
	_collect(node, Transform3D.IDENTITY, out)
	return out


## The box around [param parts], as parts_of() returns them.
static func bounds_of(parts: Array) -> AABB:
	var box := AABB()
	var first := true
	for part: Array in parts:
		var piece: AABB = (part[1] as Transform3D) * (part[0] as Mesh).get_aabb()
		box = piece if first else box.merge(piece)
		first = false
	return box


static func _collect(node: Node, parent: Transform3D, out: Array) -> void:
	var here := parent
	if node is Node3D:
		here = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append([(node as MeshInstance3D).mesh, here])
	for child in node.get_children():
		_collect(child, here, out)


func add_model(path: String, place: Transform3D) -> void:
	if not _parts.has(path):
		var model := StageViewport.load_model(path)
		_parts[path] = parts_of(model)
		model.free()
	for part: Array in _parts[path]:
		add_mesh(part[0], place * (part[1] as Transform3D))


## [param paint] replaces the mesh's own material.
func add_mesh(mesh: Mesh, place: Transform3D, paint: Material = null) -> void:
	for surface in mesh.get_surface_count():
		var material: Material = paint if paint != null else mesh.surface_get_material(surface)
		var key: Variant = _key_of(material)
		if not _tools.has(key):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			_tools[key] = tool
			_materials[key] = material
		(_tools[key] as SurfaceTool).append_from(mesh, surface, place)


## A model's meshes as one, for a vehicle or prop that is one draw instead of a body and four wheels.
static func merged_model(path: String) -> ArrayMesh:
	# A script with no class_name can't name itself here, so it loads itself.
	var batch = (load("res://minigames/plant_city/plant_city_batch.gd") as GDScript).new()
	batch.add_model(path, Transform3D.IDENTITY)
	return batch.finish()


## Adds the merged mesh under [param parent]. The batch can't be used afterwards.
func commit(parent: Node3D, node_name: String) -> MeshInstance3D:
	var holder := MeshInstance3D.new()
	holder.name = node_name
	holder.mesh = finish()
	parent.add_child(holder)
	return holder


func finish() -> ArrayMesh:
	var merged := ArrayMesh.new()
	for key: Variant in _tools:
		(_tools[key] as SurfaceTool).commit(merged)
		merged.surface_set_material(merged.get_surface_count() - 1, _materials[key])
	_tools.clear()
	_parts.clear()
	return merged


## Each kit imports its own material around one atlas, so the atlas is what decides a merge.
func _key_of(material: Material) -> Variant:
	if material is StandardMaterial3D and (material as StandardMaterial3D).albedo_texture != null:
		return (material as StandardMaterial3D).albedo_texture.get_rid()
	return material
