## Traffic conductor's 3D world, built from Kenney's kits: roads that grow into the
## map, traffic lights, vehicles, pedestrians, trains and the camera. Reads
## TrafficRules state and never changes it.
extends Node3D

const Rules = preload("res://minigames/traffic/traffic_rules.gd")
const Config = preload("res://minigames/traffic/traffic_config.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")

const MODELS := "res://assets/models/"
const ROADS := "city-kit-roads/"
const CARS := "car-kit/"
const TRAINS := "train-kit/"
const PEOPLE := "mini-characters/"
const Land = preload("res://minigames/traffic/traffic_land.gd")
const Forest = preload("res://minigames/plant_city/plant_city_forest.gd")
const Props = preload("res://minigames/traffic/traffic_props.gd")
## The kits have no bus, so the bus is the tram without its pantograph.
const BUS_MODEL := "train-kit/train-tram-modern"
const BUS_HIDDEN_NODE := "collector"
const VEHICLE_MODELS := {
	&"car": ["sedan", "taxi", "suv", "van", "hatchback-sports", "sedan-sports", "suv-luxury"],
	&"emergency": ["police", "ambulance", "firetruck"],
	&"big": ["truck", "garbage-truck", "truck-flat", "delivery", "bus"],
}
const TRAIN_ENGINE := "train-diesel-a"
const TRAIN_CARRIAGES: Array[String] = ["train-carriage-container-red", "train-carriage-box",
	"train-carriage-container-blue", "train-carriage-tank", "train-carriage-coal", "train-carriage-container-green"]
const CHARACTERS: Array[String] = ["character-female-a", "character-male-a", "character-female-b", "character-male-b",
	"character-female-c", "character-male-c", "character-female-d", "character-male-d", "character-female-e",
	"character-male-e", "character-female-f", "character-male-f"]

const TILE := Rules.TILE
## Road tiles past the outer crossroads, enough to run off every screen shape.
const ROAD_MARGIN_TILES := 9
## Tiles are this many world metres above the ground plane.
const ROAD_Y := 0.16
const LANE_OFFSET := 1.75
## Each light stands beside its own road, on opposite corners so the pair never reads
## as side by side: the left-right one above the left arm, the up-down one by the bottom arm.
const POST_H := Vector3(-TILE * 2.2, ROAD_Y, -TILE * 1.0)
const POST_V := Vector3(TILE * 1.0, ROAD_Y, TILE * 2.6)
const LIGHT_SCALE := 13.0
const HEAD_HEIGHT := LIGHT_SCALE * 0.42
## A green road's first car starts at full speed, so this gap and the fast sink keep its nose clear.
const STOP_BARRIER_AHEAD := 1.2
## How close to a stop barrier's spot a vehicle's body keeps the barrier from rising.
const STOP_BARRIER_ROOM := 0.6
const STOP_BARRIER_RISE_SECONDS := 0.35
const STOP_BARRIER_SINK_SECONDS := 0.14
## The strip of moving arrows ahead of a stop line on a green road.
const ARROW_STRIP := Vector2(2.6, 14.0)
const ARROW_SPEED := 1.4
const ARROW_REPEATS := 4.0
const ARROW_SHADER := preload("res://minigames/traffic/road_arrows.gdshader")
const CONE_SCALE := 16.0
## How far past the stop line a crossing gate's boom falls, so a waiting nose never touches it.
const GATE_OFFSET := 1.45
## North of the road, where the north-facing camera sees them whole and a raised boom clears the lanes.
const GATE_NORTH := 4.7
const GATE_OPEN_DEGREES := 88.0
const GATE_FALL_SECONDS := 1.3
const GATE_RISE_SECONDS := 1.0
const GATE_FLASH_SECONDS := 0.45
const GATE_LAMP_OFF := Color("4a1512")
const PERSON_SCALE := 3.4
## Widest a vehicle may be scaled to fit its lane.
const VEHICLE_MAX_WIDTH := 2.9
const VEHICLE_MIN_SCALE := 1.6
const TRACK_SCALE := 4.0
const TRAIN_SCALE := 3.2
const TRAIN_CARRIAGE_COUNT := 6
const TRAIN_RUN_MARGIN := 70.0

const PITCH_DEGREES := 55.0
## cot(PITCH_DEGREES): what stands h tall covers the ground h times this behind it.
const VIEW_COT := 0.7002075
const CAMERA_DISTANCE := 160.0
## View margins around the outer crossroads.
const VIEW_MARGIN_X := Rules.SPACING * 0.76
const VIEW_MARGIN_Z := Rules.SPACING * 0.6
## Extra map above the crossroads, where the HUD covers the view.
const VIEW_HUD_MARGIN := 7.0
const CAMERA_EASE := 2.2

const GROW_SECONDS := 0.55
## Seconds between one road tile and the next as a road grows outward.
const GROW_TILE_DELAY := 0.07
const POST_GROW_DELAY := 0.1

const LAMP_COLOURS := {
	Rules.LIGHT_RED: Color("ff3a2a"), Rules.LIGHT_AMBER: Color("ffb21e"), Rules.LIGHT_GREEN: Color("2ee070"),
}

var camera: Camera3D
var reduced_motion := false
## One big signal per crossroad, drawn by the scene, instead of a light on each road.
var one_signal := false
var _tiles_root: Node3D
var _props_root: Node3D
var _posts_root: Node3D
var _traffic: Node3D
var _people: Node3D
var _rail_root: Node3D
## Vector2i tile -> {node, kind}.
var _tiles: Dictionary = {}
## Crossroad index -> {posts, bars} once finished, {cones} while being built.
var _built: Dictionary = {}
var _cells: Array[Vector2i] = []
var _light_state: Dictionary = {}
var _vehicles: Dictionary = {}
var _peds: Dictionary = {}
var _bounds_cache: Dictionary = {}
var _lit: Dictionary = {}
var _arrow_material: ShaderMaterial
var _stop_barrier_mesh: ArrayMesh
var _boom_mesh: ArrayMesh
var _lamp_mesh: SphereMesh
var _lamp_off: StandardMaterial3D
## Post side (-1 or 1) -> gate mesh.
var _gate_meshes: Dictionary = {}
## Stop barriers still on their way up or down.
var _moving_barriers: Array[Dictionary] = []
var _flash_clock := 0.0
var _rail_count := 0
var _forest: Node3D
var _forest_has_tracks := false
## Rail index -> {node, boom, lamps, row, down, lit} per crossing gate.
var _barriers: Dictionary = {}
## Rail index -> {node, age, seconds, from, to}.
var _trains: Dictionary = {}
var _camera_size := 40.0
var _camera_position := Vector3.ZERO
var _view_size := Vector2(1920.0, 1080.0)
var _columns := 1
var _rows := 1


func _ready() -> void:
	camera = StageViewport.add_camera(self, 42.0, Camera3D.KEEP_HEIGHT)
	camera.name = "Camera"
	camera.far = CAMERA_DISTANCE * 3.0
	StageViewport.add_environment(self, Color("dfe9ee"), 0.5, Color("5e9440"))
	var sun := StageViewport.add_light(self, Vector3(-58.0, -34.0, 0.0), 0.72)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = CAMERA_DISTANCE * 2.5
	for root_name: String in ["Tiles", "Props", "Posts", "Rail", "Traffic", "People"]:
		var node := Node3D.new()
		node.name = root_name
		add_child(node)
	_tiles_root = get_node("Tiles")
	_props_root = get_node("Props")
	_posts_root = get_node("Posts")
	_rail_root = get_node("Rail")
	_traffic = get_node("Traffic")
	_people = get_node("People")
	for state: int in LAMP_COLOURS:
		var ink: Color = LAMP_COLOURS[state]
		var lit := StandardMaterial3D.new()
		lit.albedo_color = ink
		lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_lit[state] = lit
	_arrow_material = ShaderMaterial.new()
	_arrow_material.shader = ARROW_SHADER
	_arrow_material.set_shader_parameter(&"tint", Color(LAMP_COLOURS[Rules.LIGHT_GREEN], 0.85))
	_arrow_material.set_shader_parameter(&"repeats", ARROW_REPEATS)
	_stop_barrier_mesh = Props.stop_barrier_mesh()
	_boom_mesh = Props.boom_mesh()
	_lamp_mesh = Props.lamp_mesh()
	_lamp_off = Props.unlit(GATE_LAMP_OFF)
	for side: float in [-1.0, 1.0]:
		_gate_meshes[side] = Props.gate_mesh(side)


func _process(delta: float) -> void:
	if camera == null:
		return
	if reduced_motion:
		camera.size = _camera_size
		camera.position = _camera_position
		return
	var ease_share := 1.0 - exp(-CAMERA_EASE * delta)
	camera.size = lerpf(camera.size, _camera_size, ease_share)
	camera.position = camera.position.lerp(_camera_position, ease_share)


## A fresh round: every crossroad [param rules] starts with appears at once.
func start_round(rules: Rules) -> void:
	for root_node: Node3D in [_tiles_root, _posts_root, _traffic, _people, _rail_root]:
		for child in root_node.get_children():
			child.queue_free()
	_tiles.clear()
	_built.clear()
	_cells.clear()
	_light_state.clear()
	_vehicles.clear()
	_peds.clear()
	_barriers.clear()
	_moving_barriers.clear()
	_trains.clear()
	_rail_count = 0
	if _forest == null or _forest_has_tracks != rules.has_trains:
		_plant_forest(rules.has_trains)
	_arrow_material.set_shader_parameter(&"speed", 0.0 if reduced_motion else ARROW_SPEED)
	apply_layout(rules, false)
	for c in range(rules.crossroad_count()):
		finish_crossroad(c, false)


## Lays out everything [param rules] now has. With [param animated], new road tiles
## grow outward from each new crossroad and the land around them sprouts.
func apply_layout(rules: Rules, animated: bool) -> void:
	_columns = rules.columns
	_rows = rules.rows
	var fresh: Array[Vector2i] = []
	for c in range(_cells.size(), rules.crossroad_count()):
		_cells.append(rules.get_cell(c))
		fresh.append(rules.get_cell(c))
	var wanted := _wanted_tiles()
	for tile: Vector2i in wanted:
		_place_tile(tile, wanted[tile], fresh, animated)
	_lay_rails(rules, animated)
	if animated and not fresh.is_empty():
		for c in range(_cells.size() - fresh.size(), _cells.size()):
			_add_cones(c)


func _wanted_tiles() -> Dictionary:
	var wanted := {}
	var step := Rules.SPACING_TILES
	for row in range(_rows):
		for i in range(-ROAD_MARGIN_TILES, (_columns - 1) * step + ROAD_MARGIN_TILES + 1):
			wanted[Vector2i(i, row * step)] = &"straight_h"
	for col in range(_columns):
		for i in range(-ROAD_MARGIN_TILES, (_rows - 1) * step + ROAD_MARGIN_TILES + 1):
			wanted[Vector2i(col * step, i)] = &"straight_v"
	for row in range(_rows):
		for col in range(_columns):
			var centre := Vector2i(col, row) * step
			wanted[centre] = &"crossroad"
			wanted[centre + Vector2i(1, 0)] = &"zebra_h"
			wanted[centre + Vector2i(-1, 0)] = &"zebra_h"
			wanted[centre + Vector2i(0, 1)] = &"zebra_v"
			wanted[centre + Vector2i(0, -1)] = &"zebra_v"
			for side: Vector2i in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
				wanted[centre + side] = &"pavement"
	return wanted


func _place_tile(tile: Vector2i, kind: StringName, fresh: Array[Vector2i], animated: bool) -> void:
	var existing: Dictionary = _tiles.get(tile, {})
	if existing.get("kind", &"") == kind:
		return
	if not existing.is_empty():
		(existing["node"] as Node3D).queue_free()
	var node := _tile_node(kind)
	node.position = Vector3(float(tile.x) * TILE, 0.0, float(tile.y) * TILE)
	_tiles_root.add_child(node)
	_tiles[tile] = {"node": node, "kind": kind}
	if animated:
		_grow(node, _tile_delay(tile, fresh))


func _tile_node(kind: StringName) -> Node3D:
	# The kit's straight and zebra tiles run along X.
	var model := "road-straight"
	var yaw := 0.0
	match kind:
		&"straight_v":
			yaw = 90.0
		&"zebra_h":
			model = "road-crossing"
		&"zebra_v":
			model = "road-crossing"
			yaw = 90.0
		&"crossroad":
			model = "road-crossroad"
		&"pavement":
			model = "tile-low"
	var node := _model(ROADS + model)
	node.scale = Vector3.ONE * TILE
	node.rotation_degrees.y = yaw
	return node


## The delay that makes a road appear to grow out of its new crossroad.
func _tile_delay(tile: Vector2i, fresh: Array[Vector2i]) -> float:
	var nearest := INF
	for cell in fresh:
		var centre := cell * Rules.SPACING_TILES
		nearest = minf(nearest, float(absi(tile.x - centre.x) + absi(tile.y - centre.y)))
	return 0.0 if nearest == INF else nearest * GROW_TILE_DELAY


## Scales [param node] up from nothing after [param delay] seconds.
func _grow(node: Node3D, delay: float, seconds: float = GROW_SECONDS) -> void:
	if reduced_motion:
		return
	var full := node.scale
	node.scale = Vector3(full.x, 0.001, full.z) * 0.15
	var tween := node.create_tween()
	tween.tween_interval(delay)
	tween.tween_property(node, "scale", full, seconds).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _shrink_away(node: Node3D) -> void:
	if reduced_motion or not node.is_inside_tree():
		node.queue_free()
		return
	var tween := node.create_tween()
	tween.tween_property(node, "scale", node.scale * 0.01, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(node.queue_free)


func _add_cones(c: int) -> void:
	var centre := crossroad_centre(c)
	var cones: Array[Node3D] = []
	for side: Vector3 in [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]:
		var cone := _model(ROADS + "construction-cone")
		cone.scale = Vector3.ONE * CONE_SCALE
		cone.position = centre + side * TILE * 0.55
		_posts_root.add_child(cone)
		_grow(cone, 0.1)
		cones.append(cone)
	_built[c] = {"cones": cones}


## The crossroad is ready: the cones go and its traffic lights rise.
func finish_crossroad(c: int, animated: bool) -> void:
	var entry: Dictionary = _built.get(c, {})
	for cone in entry.get("cones", []):
		_shrink_away(cone)
	var centre := crossroad_centre(c)
	var posts: Array[Node3D] = []
	if not one_signal:
		for road in [Rules.ROAD_H, Rules.ROAD_V]:
			var post := _model(ROADS + "traffic-light")
			post.scale = Vector3.ONE * LIGHT_SCALE
			post.position = centre + _post_offset(road)
			_posts_root.add_child(post)
			posts.append(post)
			if animated:
				_grow(post, POST_GROW_DELAY)
	var bars: Array = [_stop_barriers(c, Rules.ROAD_H, animated), _stop_barriers(c, Rules.ROAD_V, animated)]
	var arrows: Array = [_arrow_strips(c, Rules.ROAD_H), _arrow_strips(c, Rules.ROAD_V)]
	_built[c] = {"posts": posts, "bars": bars, "arrows": arrows}
	if animated and not reduced_motion:
		_puff(centre)
	for road in [Rules.ROAD_H, Rules.ROAD_V]:
		_light_state.erase(Vector2i(c, road))
		set_light(c, road, Rules.LIGHT_RED)


func _post_offset(road: int) -> Vector3:
	return POST_H if road == Rules.ROAD_H else POST_V


## The barriers across a road's two approaches, one per direction, standing while it is not green.
func _stop_barriers(c: int, road: int, animated: bool) -> Array[Dictionary]:
	var barriers: Array[Dictionary] = []
	var cell := get_cell(c)
	var index := _road_index(cell, road)
	for dir: int in [1, -1]:
		var node := MeshInstance3D.new()
		node.mesh = _stop_barrier_mesh
		var u := _stop_u(cell, road, dir) + STOP_BARRIER_AHEAD
		node.position = lane_world(road, index, dir, u)
		if road == Rules.ROAD_H:
			node.rotation_degrees.y = 90.0
		_posts_root.add_child(node)
		var barrier := {"node": node, "road": road, "index": index, "dir": dir, "u": u, "up": true, "rise": 1.0}
		if animated and not reduced_motion:
			_place_barrier(barrier, 0.0)
		barriers.append(barrier)
	return barriers


func _place_barrier(barrier: Dictionary, rise: float) -> void:
	barrier["rise"] = rise
	var node: MeshInstance3D = barrier["node"]
	node.position.y = ROAD_Y - Props.STOP_BARRIER_TOP * (1.0 - smoothstep(0.0, 1.0, rise))
	node.visible = rise > 0.0


func _step_barriers(rules: Rules, delta: float) -> void:
	for i in range(_moving_barriers.size() - 1, -1, -1):
		var barrier := _moving_barriers[i]
		var up: bool = barrier["up"]
		var rise: float = barrier["rise"]
		if up and rise <= 0.0 and _vehicle_at_barrier(rules, barrier):
			continue
		var seconds := STOP_BARRIER_RISE_SECONDS if up else STOP_BARRIER_SINK_SECONDS
		var target := 1.0 if up else 0.0
		_place_barrier(barrier, move_toward(rise, target, delta / seconds))
		if float(barrier["rise"]) == target:
			_moving_barriers.remove_at(i)


## A car that crossed the line before the light changed is still driving through the spot.
func _vehicle_at_barrier(rules: Rules, barrier: Dictionary) -> bool:
	var lane := rules.lane_at(barrier["road"], barrier["index"], barrier["dir"])
	if lane == null:
		return false
	var u: float = barrier["u"]
	for v in lane.vehicles:
		if float(v["u"]) > u - STOP_BARRIER_ROOM and float(v["u"]) - float(v["length"]) < u + STOP_BARRIER_ROOM:
			return true
	return false


## The moving arrows on a road's two approaches, one per direction, shown while it is green.
func _arrow_strips(c: int, road: int) -> Array[MeshInstance3D]:
	var strips: Array[MeshInstance3D] = []
	var cell := get_cell(c)
	for dir: int in [1, -1]:
		var strip := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = ARROW_STRIP
		strip.mesh = plane
		strip.material_override = _arrow_material
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var u := _stop_u(cell, road, dir) - ARROW_STRIP.y * 0.5
		strip.position = lane_world(road, _road_index(cell, road), dir, u) + Vector3(0.0, 0.06, 0.0)
		strip.rotation_degrees.y = _lane_yaw(road, dir)
		strip.visible = false
		_posts_root.add_child(strip)
		strips.append(strip)
	return strips


func _road_index(cell: Vector2i, road: int) -> int:
	return cell.y if road == Rules.ROAD_H else cell.x


## The stop line of a lane at [param cell], along that lane's direction.
func _stop_u(cell: Vector2i, road: int, dir: int) -> float:
	var centre := Rules.cell_position(cell)
	return (centre.x if road == Rules.ROAD_H else centre.y) * float(dir) - Rules.BOX_HALF


## Yaw that points a model's +Z along a lane.
func _lane_yaw(road: int, dir: int) -> float:
	if road == Rules.ROAD_H:
		return 90.0 if dir > 0 else -90.0
	return 0.0 if dir > 0 else 180.0


## Dust thrown up as a crossroad finishes.
func _puff(at: Vector3) -> void:
	var dust := CPUParticles3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.7
	mesh.height = 1.4
	mesh.radial_segments = 8
	mesh.rings = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("e7e0d2")
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = material
	dust.mesh = mesh
	dust.amount = 26
	dust.lifetime = 0.9
	dust.one_shot = true
	dust.explosiveness = 0.9
	dust.direction = Vector3.UP
	dust.spread = 80.0
	dust.initial_velocity_min = 5.0
	dust.initial_velocity_max = 11.0
	dust.gravity = Vector3(0.0, -6.0, 0.0)
	dust.position = at + Vector3(0.0, 0.5, 0.0)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	dust.color_ramp = fade
	_posts_root.add_child(dust)
	dust.emitting = true
	dust.finished.connect(dust.queue_free)


## Hills, rock and forest around the largest map, from the same builder as Plant the city.
func _plant_forest(with_tracks: bool) -> void:
	if _forest != null:
		remove_child(_forest)
		_forest.free()
	var land := Land.new(randi(), with_tracks)
	var forest := Forest.new()
	forest.name = "Forest"
	forest.scale = Vector3.ONE * Rules.TILE
	forest.position = land.forest_origin()
	forest.view_cot = VIEW_COT
	add_child(forest)
	forest.build(land)
	_forest = forest
	_forest_has_tracks = with_tracks


func _lay_rails(rules: Rules, animated: bool) -> void:
	var rails := rules.get_rails()
	for r in range(_rail_count, rails.size()):
		var x := rails[r].x
		var first := int(floor(-TILE * ROAD_MARGIN_TILES / TRACK_SCALE))
		var last := int(ceil((float(Config.LAYOUTS[Config.LAYOUTS.size() - 1].y - 1) * Rules.SPACING
			+ TILE * ROAD_MARGIN_TILES) / TRACK_SCALE))
		for i in range(first, last + 1):
			var piece := _model(TRAINS + "track")
			piece.scale = Vector3.ONE * TRACK_SCALE
			piece.position = Vector3(x, ROAD_Y * 0.5, float(i) * TRACK_SCALE)
			_rail_root.add_child(piece)
			if animated:
				_grow(piece, absf(float(i)) * 0.02, 0.35)
		_barriers[r] = []
	_rail_count = rails.size()
	# Every row needs gates on every rail, including rows added after the rail.
	for r in range(_rail_count):
		var list: Array = _barriers[r]
		for row in range(list.size() / 2, _rows):
			for dir: int in [1, -1]:
				var gate := _crossing_gate(rails[r].x, row, dir)
				list.append(gate)
				if animated:
					_grow(gate["node"], POST_GROW_DELAY)


## A gate before the track for [param dir] traffic, its long boom reaching across both lanes.
func _crossing_gate(rail_x: float, row: int, dir: int) -> Dictionary:
	var node := Node3D.new()
	var side := -float(dir)
	node.position = Vector3(rail_x + side * (Rules.RAIL_HALF - GATE_OFFSET), ROAD_Y, float(row) * Rules.SPACING - GATE_NORTH)
	var body := MeshInstance3D.new()
	body.mesh = _gate_meshes[side]
	node.add_child(body)
	var boom := MeshInstance3D.new()
	boom.mesh = _boom_mesh
	boom.position.y = Props.BOOM_PIVOT_HEIGHT
	node.add_child(boom)
	var lamps: Array[MeshInstance3D] = []
	for point: Vector3 in Props.lamp_points(side):
		var lamp := MeshInstance3D.new()
		lamp.mesh = _lamp_mesh
		lamp.material_override = _lamp_off
		lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp.position = point
		node.add_child(lamp)
		lamps.append(lamp)
	_rail_root.add_child(node)
	var gate := {"node": node, "boom": boom, "lamps": lamps, "row": row, "down": 0.0, "lit": -1}
	_swing_boom(gate, 0.0)
	return gate


func _swing_boom(gate: Dictionary, down: float) -> void:
	gate["down"] = down
	(gate["boom"] as Node3D).rotation.x = -deg_to_rad(GATE_OPEN_DEGREES) * (1.0 - smoothstep(0.0, 1.0, down))


## Lights one lamp, the other, or both with [param lit] 0, 1 or 2; -1 turns both off.
func _light_lamps(gate: Dictionary, lit: int) -> void:
	if int(gate["lit"]) == lit:
		return
	gate["lit"] = lit
	var lamps: Array[MeshInstance3D] = gate["lamps"]
	var on: StandardMaterial3D = _lit[Rules.LIGHT_RED]
	lamps[0].material_override = on if lit == 0 or lit == 2 else _lamp_off
	lamps[1].material_override = on if lit == 1 or lit == 2 else _lamp_off


## Sends a train down rail [param r]; it takes [param seconds] to cross the whole map.
func start_train(r: int, seconds: float, number: int, x: float) -> void:
	var train := Node3D.new()
	train.name = "Train%d" % r
	var cursor := 0.0
	var models: Array[String] = [TRAIN_ENGINE]
	for i in range(TRAIN_CARRIAGE_COUNT):
		models.append(TRAIN_CARRIAGES[(number + i) % TRAIN_CARRIAGES.size()])
	for model in models:
		var car := _model(TRAINS + model)
		car.scale = Vector3.ONE * TRAIN_SCALE
		var box := _bounds_of(TRAINS + model)
		cursor -= box.size.z * TRAIN_SCALE * 0.5
		car.position.z = cursor
		cursor -= box.size.z * TRAIN_SCALE * 0.5 + 0.3
		train.add_child(car)
	var map_near := -TRAIN_RUN_MARGIN - absf(cursor)
	var map_far := float(_rows - 1) * Rules.SPACING + TRAIN_RUN_MARGIN + absf(cursor)
	var southbound := number % 2 == 0
	var from := Vector3(x, ROAD_Y, map_near if southbound else map_far)
	var to := Vector3(x, ROAD_Y, map_far if southbound else map_near)
	train.rotation_degrees.y = 0.0 if southbound else 180.0
	train.position = from
	_rail_root.add_child(train)
	_trains[r] = {"node": train, "age": 0.0, "seconds": seconds, "from": from, "to": to, "middle": cursor * 0.5}


func _step_trains(rules: Rules, delta: float) -> void:
	_flash_clock += delta
	var flash := 2 if reduced_motion else int(_flash_clock / GATE_FLASH_SECONDS) % 2
	for r: int in _barriers:
		var warning := rules.rail_warning_active(r)
		for gate: Dictionary in _barriers[r]:
			var closed := rules.rail_gate_closed(r, gate["row"])
			var target := 1.0 if closed else 0.0
			var down: float = gate["down"]
			if down != target:
				var seconds := GATE_FALL_SECONDS if closed else GATE_RISE_SECONDS
				_swing_boom(gate, target if reduced_motion else move_toward(down, target, delta / seconds))
			_light_lamps(gate, flash if warning else -1)
	for r in _trains.keys():
		var entry: Dictionary = _trains[r]
		entry["age"] = float(entry["age"]) + delta
		var t := float(entry["age"]) / float(entry["seconds"])
		(entry["node"] as Node3D).position = (entry["from"] as Vector3).lerp(entry["to"], t)
		if t >= 1.0:
			(entry["node"] as Node3D).queue_free()
			_trains.erase(r)


func has_train(r: int) -> bool:
	return _trains.has(r)


## The middle of a running train on screen, or the origin when the rail has none.
func train_screen_point(r: int) -> Vector2:
	if not _trains.has(r):
		return Vector2.ZERO
	var train: Node3D = _trains[r]["node"]
	return screen_point(train.to_global(Vector3(0.0, 0.0, float(_trains[r]["middle"]))))


func gate_count(r: int) -> int:
	return (_barriers.get(r, []) as Array).size()


## How far gate [param i] of rail [param r] has fallen, 0 raised to 1 across the road.
func gate_down(r: int, i: int) -> float:
	return _barriers[r][i]["down"]


func gate_point(r: int, i: int) -> Vector3:
	return (_barriers[r][i]["node"] as Node3D).position


## Which of a gate's two lamps are lit, as [first, second].
func gate_lamps_lit(r: int, i: int) -> Array[bool]:
	var lit: Array[bool] = []
	for lamp: MeshInstance3D in _barriers[r][i]["lamps"]:
		lit.append(lamp.material_override == _lit[Rules.LIGHT_RED])
	return lit


## Fits the whole map in a view of [param view_size] pixels. The camera eases there.
func frame(view_size: Vector2, instant: bool = false) -> void:
	if camera == null:
		return
	_view_size = view_size
	var width := float(_columns - 1) * Rules.SPACING
	var depth := float(_rows - 1) * Rules.SPACING
	var half_x := width * 0.5 + VIEW_MARGIN_X
	var half_z := depth * 0.5 + VIEW_MARGIN_Z + VIEW_HUD_MARGIN * 0.5
	var pitch := deg_to_rad(PITCH_DEGREES)
	var aspect := view_size.x / maxf(1.0, view_size.y)
	_camera_size = maxf(2.0 * half_z * sin(pitch), 2.0 * half_x / maxf(0.2, aspect))
	var target := Vector3(width * 0.5, 0.0, depth * 0.5 - VIEW_HUD_MARGIN * 0.5)
	_camera_position = target + Vector3(0.0, sin(pitch), cos(pitch)) * CAMERA_DISTANCE
	if instant:
		camera.size = _camera_size
		camera.position = _camera_position
	camera.rotation_degrees = Vector3(-PITCH_DEGREES, 0.0, 0.0)


## Screen pixels per world metre at the camera's current zoom.
func pixels_per_metre() -> float:
	return _view_size.y / maxf(1.0, camera.size) if camera != null else 1.0


func screen_point(world: Vector3) -> Vector2:
	if camera == null or not camera.is_inside_tree():
		return Vector2.ZERO
	return camera.unproject_position(world)


func set_light(c: int, road: int, state: int) -> void:
	var entry: Dictionary = _built.get(c, {})
	if not entry.has("bars"):
		return
	var key := Vector2i(c, road)
	if int(_light_state.get(key, -1)) == state:
		return
	_light_state[key] = state
	var ink: StandardMaterial3D = _lit[state]
	var green := state == Rules.LIGHT_GREEN
	for barrier: Dictionary in entry["bars"][road]:
		(barrier["node"] as MeshInstance3D).set_surface_override_material(Props.STOP_CAP_SURFACE, ink)
		barrier["up"] = not green
		if reduced_motion:
			_place_barrier(barrier, 0.0 if green else 1.0)
		elif not _moving_barriers.has(barrier):
			_moving_barriers.append(barrier)
	for strip: MeshInstance3D in entry["arrows"][road]:
		strip.visible = green


func get_light(c: int, road: int) -> int:
	return int(_light_state.get(Vector2i(c, road), -1))


## Whether a road's stop barriers are standing or on their way up.
func stop_barriers_up(c: int, road: int) -> bool:
	var entry: Dictionary = _built.get(c, {})
	return entry.has("bars") and bool(entry["bars"][road][0]["up"])


## How far a road's stop barriers have risen, 0 sunk to 1 standing.
func stop_barriers_rise(c: int, road: int) -> float:
	var entry: Dictionary = _built.get(c, {})
	return float(entry["bars"][road][0]["rise"]) if entry.has("bars") else 0.0


func arrows_showing(c: int, road: int) -> bool:
	var entry: Dictionary = _built.get(c, {})
	return entry.has("arrows") and (entry["arrows"][road][0] as MeshInstance3D).visible


func post_count(c: int) -> int:
	return (_built.get(c, {}).get("posts", []) as Array).size()


func post_point(c: int, road: int) -> Vector3:
	return crossroad_centre(c) + _post_offset(road) + Vector3(0.0, HEAD_HEIGHT, 0.0)


func crossroad_centre(c: int) -> Vector3:
	var at := Rules.cell_position(get_cell(c))
	return Vector3(at.x, 0.0, at.y)


func get_cell(c: int) -> Vector2i:
	return _cells[c] if c >= 0 and c < _cells.size() else Vector2i.ZERO


## Moves everything to its rules position, adding and freeing nodes as they come and go.
func sync(rules: Rules, delta: float) -> void:
	var seen := {}
	for lane in rules.get_lanes():
		for v in lane.vehicles:
			var id := int(v["id"])
			seen[id] = true
			var node := _vehicles.get(id) as Node3D
			if node == null:
				node = _spawn_vehicle(v, lane)
			var centre_u := float(v["u"]) - float(v["length"]) * 0.5
			node.position = lane_world(lane.road, lane.index, lane.dir, centre_u)
	for id in _vehicles.keys():
		if not seen.has(id):
			(_vehicles[id] as Node3D).queue_free()
			_vehicles.erase(id)
	_sync_people(rules)
	_step_barriers(rules, delta)
	_step_trains(rules, delta)


## World point on a lane at [param u] along its direction, on the right-hand side.
func lane_world(road: int, index: int, dir: int, u: float) -> Vector3:
	var along := u * float(dir)
	var fixed := float(index) * Rules.SPACING
	if road == Rules.ROAD_H:
		return Vector3(along, ROAD_Y, fixed + LANE_OFFSET * float(dir))
	return Vector3(fixed - LANE_OFFSET * float(dir), ROAD_Y, along)


func vehicle_count() -> int:
	return _vehicles.size()


func vehicle_position(id: int) -> Vector3:
	var node := _vehicles.get(id) as Node3D
	return node.position if node != null else Vector3.ZERO


func _spawn_vehicle(v: Dictionary, lane: Rules.Lane) -> Node3D:
	var options: Array = VEHICLE_MODELS[v["kind"]]
	var choice: String = options[int(v["id"]) % options.size()]
	var path := BUS_MODEL if choice == "bus" else CARS + choice
	var node := _model(path)
	if choice == "bus":
		var hidden := node.find_child(BUS_HIDDEN_NODE, true, false) as Node3D
		if hidden != null:
			hidden.visible = false
	var box := _bounds_of(path)
	var length := float(v["length"])
	var long_scale := length / maxf(0.1, box.size.z)
	var wide_scale := clampf(VEHICLE_MAX_WIDTH / maxf(0.1, box.size.x), VEHICLE_MIN_SCALE, long_scale)
	node.scale = Vector3(wide_scale, wide_scale, long_scale)
	node.rotation_degrees.y = _lane_yaw(lane.road, lane.dir)
	_traffic.add_child(node)
	_vehicles[int(v["id"])] = node
	return node


func _sync_people(rules: Rules) -> void:
	if not rules.has_pedestrians:
		return
	var seen := {}
	for c in range(rules.crossroad_count()):
		for p in rules.get_pedestrians(c):
			var id := int(p["id"])
			seen[id] = true
			var entry: Dictionary = _peds.get(id, {})
			if entry.is_empty():
				entry = _spawn_person(id)
				_peds[id] = entry
			_place_person(entry, c, p)
	for id in _peds.keys():
		if not seen.has(id):
			(_peds[id]["node"] as Node3D).queue_free()
			_peds.erase(id)


func _spawn_person(id: int) -> Dictionary:
	var node := _model(PEOPLE + CHARACTERS[id % CHARACTERS.size()])
	node.scale = Vector3.ONE * PERSON_SCALE
	_people.add_child(node)
	var player := node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player != null:
		for clip: String in ["walk", "idle", "emote-no"]:
			if player.has_animation(clip):
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	return {"node": node, "player": player, "clip": ""}


func _place_person(entry: Dictionary, c: int, p: Dictionary) -> void:
	var node: Node3D = entry["node"]
	var state := int(p["state"])
	node.position = person_point(c, p)
	var side := float(p["side"])
	var across_h := Rules.road_of_arm(int(p["arm"])) == Rules.ROAD_H
	node.rotation_degrees.y = (0.0 if side > 0.0 else 180.0) if across_h else (90.0 if side > 0.0 else -90.0)
	var clip := "walk"
	if state == Rules.PED_WAIT:
		clip = "emote-no" if float(p["patience"]) <= 0.0 else "idle"
	_play(entry, clip)
	# Walks onto and off the pavement instead of popping in and out.
	var total := Rules.PED_APPROACH_METRES * 2.0 + Rules.PED_CROSS_METRES
	var edge := minf(float(p["d"]), total - float(p["d"]))
	node.scale = Vector3.ONE * PERSON_SCALE * clampf(edge / 1.2, 0.05, 1.0)


func _play(entry: Dictionary, clip: String) -> void:
	var player := entry["player"] as AnimationPlayer
	if entry["clip"] == clip or player == null or not player.has_animation(clip):
		return
	entry["clip"] = clip
	player.play(clip, 0.15)


## Where a pedestrian stands. Each has a place of their own along the zebra's width,
## so a crowd at the kerb stands side by side, and waits a little behind the front row.
func person_point(c: int, p: Dictionary) -> Vector3:
	var centre := crossroad_centre(c)
	var arm := int(p["arm"])
	var id := int(p["id"])
	var d := float(p["d"])
	var mid := Rules.PED_APPROACH_METRES + Rules.PED_CROSS_METRES * 0.5
	var row := float(id % 3) * 1.1
	var back := row if int(p["state"]) == Rules.PED_WAIT else 0.0
	var walk := (d - mid - back) * float(p["side"])
	var width := (float((id * 7) % 5) - 2.0) * 0.7
	var y := ROAD_Y
	match arm:
		Rules.ARM_WEST:
			return centre + Vector3(-TILE + width, y, walk)
		Rules.ARM_EAST:
			return centre + Vector3(TILE + width, y, walk)
		Rules.ARM_NORTH:
			return centre + Vector3(walk, y, -TILE + width)
	return centre + Vector3(walk, y, TILE + width)


func person_position(id: int) -> Vector3:
	var entry: Dictionary = _peds.get(id, {})
	return (entry["node"] as Node3D).position if not entry.is_empty() else Vector3.ZERO


func has_person(id: int) -> bool:
	return _peds.has(id)


func person_count() -> int:
	return _peds.size()


func _model(path: String) -> Node3D:
	return StageViewport.load_model(MODELS + path + ".glb")


## A model's bounds at scale 1, measured once.
func _bounds_of(path: String) -> AABB:
	if _bounds_cache.has(path):
		return _bounds_cache[path]
	var node := _model(path)
	var boxes: Array[AABB] = []
	_collect_bounds(node, Transform3D.IDENTITY, boxes)
	node.free()
	var merged := AABB(Vector3.ZERO, Vector3.ONE)
	if not boxes.is_empty():
		merged = boxes[0]
		for b in boxes:
			merged = merged.merge(b)
	_bounds_cache[path] = merged
	return merged


func _collect_bounds(node: Node, parent: Transform3D, out: Array[AABB]) -> void:
	var here := parent
	if node is Node3D and node.get_parent() != null:
		here = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(here * (node as MeshInstance3D).get_aabb())
	for child in node.get_children():
		_collect_bounds(child, here, out)
