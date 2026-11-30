## Road furniture no kit has: vertex-coloured boxes merged into one mesh per prop, to save draw calls.
extends RefCounted

const RED := Color("e8262a")
const WHITE := Color("f7f7f2")
const DARK := Color("333845")
const STEEL := Color("8b93a3")

const STOP_BARRIER_WIDTH := 3.2
const STOP_BARRIER_DEPTH := 0.8
const STOP_BARRIER_STRIPES := 5
const STOP_BARRIER_TOP := 1.75
## Second surface of a stop barrier, painted in its light's colour.
const STOP_CAP_SURFACE := 1

const BOOM_LENGTH := 8.2
const BOOM_WIDTH := 0.7
const BOOM_STRIPES := 7
const BOOM_PIVOT_HEIGHT := 1.25
## How far a gate's post stands from its boom, so the raised boom never covers the lamps.
const POST_OFFSET := 1.8
const POST_TOP := 5.8
const LAMP_HEIGHT := 3.2
const LAMP_SPREAD := 0.75
const LAMP_RADIUS := 0.62
## The head leans back from the upright to face the high camera.
const HEAD_TILT_DEGREES := 22.0
const CROSSBUCK_ARM := Vector3(3.0, 0.42, 0.12)
const CROSSBUCK_ANGLE_DEGREES := 32.0

## Face brightness baked into the unshaded paint. A raised boom shows the camera its underside.
const TOP_LIGHT := 1.0
const FRONT_LIGHT := 0.82
const SIDE_LIGHT := 0.68
const UNDER_LIGHT := 0.94


static func stop_barrier_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var body := _begin()
	var stripe := STOP_BARRIER_WIDTH / float(STOP_BARRIER_STRIPES)
	for i in range(STOP_BARRIER_STRIPES):
		var x := (float(i) + 0.5) * stripe - STOP_BARRIER_WIDTH * 0.5
		_box(body, Transform3D(Basis.IDENTITY, Vector3(x, 0.98, 0.0)),
			Vector3(stripe, 0.6, STOP_BARRIER_DEPTH), RED if i % 2 == 0 else WHITE)
	var caps := _begin()
	for side: float in [-1.0, 1.0]:
		var x := side * (STOP_BARRIER_WIDTH * 0.5 - 0.22)
		_box(body, Transform3D(Basis.IDENTITY, Vector3(x, 0.75, 0.0)), Vector3(0.36, 1.5, 0.36), DARK)
		_box(caps, Transform3D(Basis.IDENTITY, Vector3(x, 1.6, 0.0)), Vector3(0.54, 0.3, 0.54), WHITE)
	_commit(body, mesh, paint())
	caps.commit(mesh)
	return mesh


## The boom along +Z from its pivot at the origin, with its counterweight behind.
static func boom_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var boom := _begin()
	var stripe := BOOM_LENGTH / float(BOOM_STRIPES)
	for i in range(BOOM_STRIPES):
		_box(boom, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, (float(i) + 0.5) * stripe)),
			Vector3(BOOM_WIDTH, 0.36, stripe), RED if i % 2 == 0 else WHITE)
	_box(boom, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.75)), Vector3(0.8, 0.8, 1.1), DARK)
	_commit(boom, mesh, paint())
	return mesh


## Post, lamp board and crossbuck, with the origin under the boom's pivot and the post [param post_side] along X.
static func gate_mesh(post_side: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var gate := _begin()
	var post_x := post_side * POST_OFFSET
	_box(gate, Transform3D(Basis.IDENTITY, Vector3(post_x, POST_TOP * 0.5, 0.0)), Vector3(0.42, POST_TOP, 0.42), DARK)
	_box(gate, Transform3D(Basis.IDENTITY, Vector3(post_x, 0.2, 0.0)), Vector3(1.2, 0.4, 1.2), DARK)
	_box(gate, Transform3D(Basis.IDENTITY, Vector3(post_x * 0.5, BOOM_PIVOT_HEIGHT, 0.0)),
		Vector3(POST_OFFSET, 0.46, 0.46), DARK)
	_box(gate, Transform3D(Basis.IDENTITY, Vector3(0.0, BOOM_PIVOT_HEIGHT, 0.0)), Vector3(0.9, 0.95, 0.95), STEEL)
	var head := _head_basis()
	_box(gate, Transform3D(head, Vector3(post_x, LAMP_HEIGHT, 0.0)),
		Vector3(LAMP_SPREAD * 2.0 + LAMP_RADIUS * 2.4, LAMP_RADIUS * 2.5, 0.18), DARK)
	var buck_at := Vector3(post_x, POST_TOP, 0.0)
	for turn: float in [-CROSSBUCK_ANGLE_DEGREES, CROSSBUCK_ANGLE_DEGREES]:
		var arm := head * Basis(Vector3.BACK, deg_to_rad(turn))
		_box(gate, Transform3D(arm, buck_at + head * Vector3(0.0, 0.0, -0.05)),
			CROSSBUCK_ARM + Vector3(0.2, 0.2, -0.06), DARK)
	for turn: float in [-CROSSBUCK_ANGLE_DEGREES, CROSSBUCK_ANGLE_DEGREES]:
		var arm := head * Basis(Vector3.BACK, deg_to_rad(turn))
		_box(gate, Transform3D(arm, buck_at + head * Vector3(0.0, 0.0, 0.03 if turn > 0.0 else 0.0)),
			CROSSBUCK_ARM, WHITE)
	_commit(gate, mesh, paint())
	return mesh


## Where the two lamps sit on a gate from [method gate_mesh].
static func lamp_points(post_side: float) -> Array[Vector3]:
	var at := Vector3(post_side * POST_OFFSET, LAMP_HEIGHT, 0.0)
	var head := _head_basis()
	return [at + head * Vector3(-LAMP_SPREAD, 0.0, 0.16), at + head * Vector3(LAMP_SPREAD, 0.0, 0.16)]


static func lamp_mesh() -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = LAMP_RADIUS
	mesh.height = LAMP_RADIUS * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh


static func unlit(ink: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = ink
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


static func paint() -> StandardMaterial3D:
	var material := unlit(Color.WHITE)
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	return material


static func _head_basis() -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(-HEAD_TILT_DEGREES))


static func _begin() -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	return tool


static func _commit(tool: SurfaceTool, mesh: ArrayMesh, material: Material) -> void:
	tool.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _box(tool: SurfaceTool, at: Transform3D, size: Vector3, ink: Color) -> void:
	var half := size * 0.5
	var x := Vector3(half.x, 0.0, 0.0)
	var y := Vector3(0.0, half.y, 0.0)
	var z := Vector3(0.0, 0.0, half.z)
	_face(tool, at, y, z, x, Vector3.UP, ink, TOP_LIGHT)
	_face(tool, at, -y, x, z, Vector3.DOWN, ink, UNDER_LIGHT)
	_face(tool, at, z, x, y, Vector3.BACK, ink, FRONT_LIGHT)
	_face(tool, at, -z, y, x, Vector3.FORWARD, ink, FRONT_LIGHT)
	_face(tool, at, x, y, z, Vector3.RIGHT, ink, SIDE_LIGHT)
	_face(tool, at, -x, z, y, Vector3.LEFT, ink, SIDE_LIGHT)


## One quad around [param centre], wound clockwise from outside as Godot expects.
static func _face(tool: SurfaceTool, at: Transform3D, centre: Vector3, u: Vector3, v: Vector3, normal: Vector3,
		ink: Color, light: float) -> void:
	tool.set_color(Color(ink.r * light, ink.g * light, ink.b * light))
	tool.set_normal((at.basis * normal).normalized())
	for corner: Vector3 in [-u - v, u + v, u - v, -u - v, -u + v, u + v]:
		tool.add_vertex(at * (centre + corner))
