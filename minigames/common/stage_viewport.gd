## Builders for a minigame's 3D layer, plus a model loader that never returns null.
##
##     const StageViewport = preload("res://minigames/common/stage_viewport.gd")
##     var view := StageViewport.add_viewport(self, "MyGame3D")
##     var world := Node3D.new()
##     view.add_child(world)
##     StageViewport.add_camera(world, 16.0)
##     StageViewport.add_environment(world, Color("c9d6dc"), 0.8)
##     StageViewport.add_light(world, Vector3(-30.0, -24.0, 0.0), 1.4)
##     world.add_child(StageViewport.load_model("res://assets/models/x/y.glb"))
extends RefCounted

## A model_picture's camera width, so a model of 1 unit keeps a small margin.
const PICTURE_MARGIN := 1.12

## Paths already warned about, so a missing model warns once per run.
static var _warned: Dictionary = {}


## A full-rect SubViewportContainer named [param node_name] under [param parent]
## that ignores the mouse, holding a SubViewport with its own 3D world. Returns
## the SubViewport; the container is its parent. [param viewport_size] is only
## the size before the first layout, because the container stretches it.
static func add_viewport(parent: Control, node_name: String, viewport_size: Vector2i = Vector2i.ZERO,
		transparent: bool = true) -> SubViewport:
	var container := SubViewportContainer.new()
	container.name = node_name
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(container)
	var view := SubViewport.new()
	if viewport_size != Vector2i.ZERO:
		view.size = viewport_size
	view.transparent_bg = transparent
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	container.add_child(view)
	return view


## An orthographic camera under [param parent], made current.
static func add_camera(parent: Node, ortho_size: float, keep_aspect: Camera3D.KeepAspect = Camera3D.KEEP_WIDTH,
		at: Vector3 = Vector3(0.0, 0.0, 20.0)) -> Camera3D:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = keep_aspect
	camera.size = ortho_size
	camera.position = at
	parent.add_child(camera)
	camera.make_current()
	return camera


## A flat-colour background (transparent by default) with a flat ambient light.
static func add_environment(parent: Node, ambient: Color, ambient_energy: float,
		background: Color = Color.TRANSPARENT) -> WorldEnvironment:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = background
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = ambient
	environment.environment.ambient_light_energy = ambient_energy
	parent.add_child(environment)
	return environment


static func add_light(parent: Node, rotation: Vector3, energy: float,
		color: Color = Color.WHITE) -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = rotation
	light.light_energy = energy
	light.light_color = color
	parent.add_child(light)
	return light


## An instance of the scene at [param path]. A missing, unimported or non-3D
## file gives an empty Node3D and one warning, so a build without a model still runs.
static func load_model(path: String) -> Node3D:
	var packed: PackedScene = null
	if ResourceLoader.exists(path):
		packed = load(path) as PackedScene
	if packed != null:
		var node := packed.instantiate()
		if node is Node3D:
			return node as Node3D
		if node != null:
			node.free()
	if not _warned.has(path):
		_warned[path] = true
		push_warning("StageViewport: no 3D model at %s; showing nothing in its place." % path)
	var empty := Node3D.new()
	empty.name = "MissingModel"
	return empty


## The model at [param path] inside a new pivot: turned, then tilted toward the
## camera, centred on the pivot, with its larger on-screen side 1 unit long. For
## packs modelled upright at any size. The pivot is free for the caller to move.
static func posed_model(path: String, tilt_degrees: float, turn_degrees: float) -> Node3D:
	var pose := Basis(Vector3.RIGHT, deg_to_rad(tilt_degrees)) * Basis(Vector3.UP, deg_to_rad(turn_degrees))
	var model := load_model(path)
	var bounds := _mesh_bounds(model, Transform3D(pose, Vector3.ZERO))
	var span := maxf(bounds.size.x, bounds.size.y)
	var fit := 1.0 / span if span > 0.0 else 1.0
	model.transform = Transform3D(pose.scaled(Vector3.ONE * fit), -bounds.get_center() * fit)
	var pivot := Node3D.new()
	pivot.name = path.get_file().get_basename().validate_node_name()
	pivot.add_child(model)
	return pivot


## A square picture of [param pivot], a model 1 unit at its largest side such as
## posed_model returns, in its own world and light. For cards and tiles.
static func model_picture(pivot: Node3D, side: float) -> SubViewportContainer:
	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(side, side)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := SubViewport.new()
	view.size = Vector2i(ceili(side), ceili(side))
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	container.add_child(view)
	var world := Node3D.new()
	view.add_child(world)
	add_camera(world, PICTURE_MARGIN)
	add_environment(world, Color("c9d6dc"), 0.8)
	add_light(world, Vector3(-30.0, -24.0, 0.0), 1.1)
	world.add_child(pivot)
	return container


## Reads the bounds from each mesh's AABB, not its vertices, because a headless run has no mesh arrays.
static func _mesh_bounds(node: Node, to_pivot: Transform3D) -> AABB:
	var bounds := AABB()
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		bounds = to_pivot * (node as MeshInstance3D).mesh.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var inner := _mesh_bounds(child, to_pivot * (child as Node3D).transform)
			if inner.size != Vector3.ZERO:
				bounds = inner if bounds.size == Vector3.ZERO else bounds.merge(inner)
	return bounds
