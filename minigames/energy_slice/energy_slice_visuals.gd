## Kenney 3D props for the six energy types thrown through Energy Slice.
## Each prop sits inside a glowing orb, drawn in 2D by energy_slice.gd, so it
## remains legible while moving quickly.
extends RefCounted

const MODELS := {
	&"oil": preload("res://assets/models/industrial/detail-tank-large.glb"),
	&"gas": preload("res://assets/models/industrial/detail-tank.glb"),
	&"coal": preload("res://assets/models/nature/rock_largeA.glb"),
	&"water": preload("res://assets/models/industrial/water-tower.glb"),
	&"wind": preload("res://assets/models/industrial/windmill-low.glb"),
	&"solar": preload("res://assets/models/industrial/solar-panel-landscape.glb"),
}

const FOSSIL_COLOR := Color("ffae62")
const CLEAN_COLOR := Color("58e6d0")
const TINTS := {
	&"oil": Color(0.34, 0.48, 0.56),
	&"gas": Color(1.0, 0.79, 0.53),
	&"coal": Color(0.38, 0.40, 0.42),
	&"water": Color(0.65, 0.85, 1.0),
}


static func create_target(kind: StringName) -> Node3D:
	var actor := Node3D.new()
	actor.name = "Energy_%s" % String(kind)
	actor.add_child(_model(kind))
	# The glowing orb around the prop is 2D (energy_orb.gdshader), drawn by
	# energy_slice.gd on a layer under the 3D stage.
	return actor


static func create_fragment(kind: StringName, side: int) -> Node3D:
	var fragment := Node3D.new()
	fragment.name = "Cut_%s" % String(kind)
	var model := _model(kind)
	model.scale.x *= 0.47
	model.position.x += float(side) * 0.20
	fragment.add_child(model)
	var seam := MeshInstance3D.new()
	var surface := BoxMesh.new()
	surface.size = Vector3(0.045, 0.70, 0.54)
	seam.mesh = surface
	seam.position.x = -float(side) * 0.035
	seam.material_override = _glow_material(FOSSIL_COLOR if EnergySliceRules.is_fossil(kind) else CLEAN_COLOR)
	fragment.add_child(seam)
	return fragment


static func _model(kind: StringName) -> Node3D:
	var scene := MODELS.get(kind) as PackedScene
	var model := scene.instantiate() as Node3D
	var max_span := 0.0
	var height := 0.0
	for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := mesh_node as MeshInstance3D
		var bounds := mesh.get_aabb()
		max_span = maxf(max_span, maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)))
		height = maxf(height, bounds.size.y)
		if TINTS.has(kind):
			for surface in range(mesh.mesh.get_surface_count()):
				var source := mesh.get_active_material(surface) as StandardMaterial3D
				if source != null:
					var tinted := source.duplicate() as StandardMaterial3D
					tinted.albedo_color *= TINTS[kind]
					mesh.set_surface_override_material(surface, tinted)
	var factor := 1.0 / maxf(0.1, max_span)
	model.scale = Vector3.ONE * factor
	model.position.y = -height * factor * 0.45
	model.rotation_degrees = Vector3(-12.0, 22.0, 0.0)
	return model


static func _glow_material(ink: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = ink
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = ink
	material.emission_energy_multiplier = 1.7
	return material
