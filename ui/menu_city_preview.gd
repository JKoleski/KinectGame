## Small Kenney city diorama beside the main menu choices.
extends SubViewportContainer

const HOME := preload("res://assets/models/suburban/building-type-a.glb")
const OFFICE := preload("res://assets/models/commercial/building-a.glb")
const WIND := preload("res://assets/models/industrial/windmill-low.glb")
const SOLAR := preload("res://assets/models/industrial/solar-panel-landscape-group.glb")
const TREE := preload("res://assets/models/nature/tree_simple.glb")

var _island: Node3D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	var viewport := SubViewport.new()
	viewport.size = Vector2i(700, 390)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	_island = Node3D.new()
	stage.add_child(_island)
	_add_base()
	_add_model(HOME, Vector3(-1.5, 0.1, 0.5), 1.4)
	_add_model(OFFICE, Vector3(0.8, 0.1, 0.9), 1.1)
	_add_model(WIND, Vector3(3.1, 0.1, -0.9), 1.35)
	_add_model(SOLAR, Vector3(-3.2, 0.1, -0.6), 1.25)
	for point in [Vector3(-3.7, 0.1, 1.5), Vector3(2.2, 0.1, 2.0),
		Vector3(-0.2, 0.1, -2.1)]:
		_add_model(TREE, point, 0.8)
	var camera := Camera3D.new()
	camera.position = Vector3(6.5, 7.0, 10.0)
	camera.fov = 30.0
	stage.add_child(camera)
	camera.look_at(Vector3(0.0, 0.3, 0.0))
	camera.make_current()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	stage.add_child(sun)
	var atmosphere := WorldEnvironment.new()
	atmosphere.environment = Environment.new()
	atmosphere.environment.background_mode = Environment.BG_COLOR
	atmosphere.environment.background_color = Color.TRANSPARENT
	atmosphere.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	atmosphere.environment.ambient_light_color = Color("bbd9d5")
	atmosphere.environment.ambient_light_energy = 0.85
	stage.add_child(atmosphere)


func _process(delta: float) -> void:
	if _island != null and not AccessibilityManager.is_reduced_motion():
		_island.rotation.y = sin(Time.get_ticks_msec() * 0.0002) * 0.07


func _add_base() -> void:
	var ground := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 5.4
	cylinder.bottom_radius = 5.15
	cylinder.height = 0.45
	ground.mesh = cylinder
	ground.position.y = -0.22
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("356c55")
	material.roughness = 0.9
	ground.material_override = material
	_island.add_child(ground)
	var road := MeshInstance3D.new()
	var road_mesh := BoxMesh.new()
	road_mesh.size = Vector3(10.0, 0.025, 1.1)
	road.mesh = road_mesh
	road.position = Vector3(0.0, 0.04, 0.2)
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color("29424a")
	road.material_override = asphalt
	_island.add_child(road)


func _add_model(scene: PackedScene, point: Vector3, scale_factor: float) -> void:
	var model := scene.instantiate() as Node3D
	model.position = point
	model.scale = Vector3.ONE * scale_factor
	_island.add_child(model)
