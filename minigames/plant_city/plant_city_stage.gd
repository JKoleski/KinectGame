## The 3D city for Plant the city: roads, zone buildings, trees, solar panels and the heat colour,
## seen by an orthographic camera tilted down PITCH degrees. Also turns a screen point into a tile.
## Screen points are in the SubViewport's pixels, which match the game's own size because the
## viewport stretches to it.
extends Node3D

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const Catalog = preload("res://minigames/plant_city/plant_city_catalog.gd")
const Life = preload("res://minigames/plant_city/plant_city_life.gd")
const Forest = preload("res://minigames/plant_city/plant_city_forest.gd")
const Batch = preload("res://minigames/plant_city/plant_city_batch.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const MODELS := "res://assets/models/%s.glb"
const PITCH := 60.0
const BUILDING_FOOTPRINT := 0.86
const GROUND_THICKNESS := 0.1
const GROUND_TILE := 0.97
const FLAT_TOP := 0.06
## The kerb that marks the city limits, sticking out past each tile's ground.
const KERB_SIZE := 1.1
const KERB_TOP := -0.005
const KERB_THICKNESS := 0.06
## Forest kept in view around the city's outline, in tiles.
const VIEW_MARGIN := 0.5
## A building may hide this much height in front of what stands behind it, so every tile keeps
## a visible spot to point at.
const HEIGHT_BEFORE_LOT := 0.72
const HEIGHT_BEFORE_ROOF := 1.25
const HEIGHT_BEFORE_STREET := 1.9
const ZONE_KEYS: Array[String] = ["SUBURBS", "DOWNTOWN", "INDUSTRY"]
const KERB := Color("b9bdc4")
const COOL := Color("67bb5c")
const PLANTED := Color("4fa64f")
const WARM := Color("eccb83")
const HOT := Color("dd5a33")
## Seconds for the shown heat to close most of the gap to the real heat.
const HEAT_EASE := 0.35
const GROW_SECONDS := 0.4
## Spaced so that no tree covers another from the camera at TREE_SCALE.
const TREE_SPOTS: Array[Vector3] = [Vector3(-0.29, 0.0, -0.14), Vector3(0.29, 0.0, -0.14), Vector3(0.0, 0.0, 0.24)]
const TREE_SCALE := 1.1

var camera: Camera3D
var rules: Rules
var life: Life
var forest: Forest
## Per tile: {"root", "slot", "pivot", "model", "top", "shown", "decor", "holder"}. "slot" is the tile's
## place in _ground_batch, or -1. "model" holds no mesh of its own: the building is in the merged city.
var _tiles: Array[Dictionary] = []
var _city: Node3D
var _tallest := 0.0
var _ground_mesh: BoxMesh
var _slab_paint: StandardMaterial3D
var _batch: Batch
var _ground_batch: MultiMesh
var _ground_tiles: Array[int] = []
var _decor_meshes: Dictionary = {}


func _ready() -> void:
	camera = StageViewport.add_camera(self, 10.0, Camera3D.KEEP_HEIGHT)
	camera.name = "CityCamera"
	camera.rotation_degrees = Vector3(-PITCH, 0.0, 0.0)
	camera.near = 0.1
	camera.far = 60.0
	StageViewport.add_environment(self, Color("dfe6ee"), 0.4)
	var sun := StageViewport.add_light(self, Vector3(-52.0, -32.0, 0.0), 0.72)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 50.0
	# The tall rock columns speckle with their own shadow at the default.
	sun.shadow_normal_bias = 3.5
	StageViewport.add_light(self, Vector3(-20.0, 150.0, 0.0), 0.12, Color("bfe0ff"))
	_ground_mesh = BoxMesh.new()
	_ground_mesh.size = Vector3(GROUND_TILE, GROUND_THICKNESS, GROUND_TILE)
	_slab_paint = StandardMaterial3D.new()
	_slab_paint.albedo_color = Color("d8dbe0")


## Builds the city for [param city_rules], replacing any earlier one.
func load_city(city_rules: Rules) -> void:
	rules = city_rules
	if _city != null:
		_city.free()
	_city = Node3D.new()
	_city.name = "City"
	add_child(_city)
	_tiles.clear()
	_tallest = 0.0
	forest = Forest.new()
	forest.name = "Forest"
	_city.add_child(forest)
	forest.build(rules)
	_build_kerb()
	_batch = Batch.new()
	_ground_tiles.clear()
	for i in rules.tile_count():
		_tiles.append(_build_tile(i))
	_build_exits()
	_batch.commit(_city, "StaticCity")
	_batch = null
	_build_ground()
	life = Life.new()
	life.name = "Life"
	_city.add_child(life)
	life.start(rules)


## Fits the city into [param view] pixels, leaving [param top_band] pixels at the top for the HUD
## and [param side_band] pixels on the right for the action buttons.
func frame(view: Vector2, top_band: float, side_band: float = 0.0) -> void:
	if camera == null or rules == null or view.x < 1.0 or view.y < 1.0:
		return
	var pitch := deg_to_rad(PITCH)
	var box := rules.city_bounds()
	var need_w := float(box.size.x) + VIEW_MARGIN * 2.0
	var need_h := (float(box.size.y) + VIEW_MARGIN) * sin(pitch) + _tallest * cos(pitch) + 0.4
	var free := clampf(1.0 - top_band / view.y, 0.4, 1.0)
	var wide := clampf(1.0 - side_band / view.x, 0.5, 1.0)
	var extent := maxf(need_h / free, need_w * view.y / (view.x * wide))
	camera.size = extent
	var up := camera.transform.basis.y
	var back := camera.transform.basis.z
	var centre := _tallest * cos(pitch) * 0.5 + extent * (1.0 - free) * 0.5
	var pixels_per_unit := view.y / extent
	var aside := side_band * 0.5 / pixels_per_unit
	var middle := Vector2(box.position) + Vector2(box.size - Vector2i.ONE) * 0.5 - Vector2(rules.cols - 1, rules.rows - 1) * 0.5
	camera.position = up * centre + back * 25.0 + Vector3(aside + middle.x, 0.0, middle.y)


func tile_count() -> int:
	return _tiles.size()


## The world point at the middle of tile [param index]'s top.
func tile_top(index: int) -> Vector3:
	return _tile_centre(index) + Vector3(0.0, float(_tiles[index].top), 0.0)


func tile_screen_point(index: int) -> Vector2:
	return camera.unproject_position(tile_top(index))


## The four corners of a tile at ground level, on screen, for an outline.
func tile_outline(index: int, lift: float = 0.0) -> PackedVector2Array:
	var c := _tile_centre(index) + Vector3(0.0, lift, 0.0)
	var out := PackedVector2Array()
	for corner: Vector2 in [Vector2(-0.48, -0.48), Vector2(0.48, -0.48), Vector2(0.48, 0.48), Vector2(-0.48, 0.48)]:
		out.append(camera.unproject_position(c + Vector3(corner.x, 0.0, corner.y)))
	return out


## The screen point for a district's letter: over its tile nearest the district's middle.
func district_screen_point(district: int) -> Vector2:
	var centre := rules.district_centre(district)
	var best := -1
	var nearest := INF
	for i in rules.tile_count():
		if rules.districts[i] != district:
			continue
		var gap := Vector2(rules.cell_of(i)).distance_squared_to(centre)
		if gap < nearest:
			nearest = gap
			best = i
	return camera.unproject_position(_tile_centre(best))


## The tile under a screen point, or -1. The nearest box along the view ray
## wins, so a tall building covers what it hides.
func tile_at(point: Vector2) -> int:
	if camera == null or _tiles.is_empty():
		return -1
	var origin := camera.project_ray_origin(point)
	var direction := camera.project_ray_normal(point)
	var best := -1
	var nearest := INF
	for i in _tiles.size():
		if rules.districts[i] < 0 and not Rules._is_road(rules.types[i]):
			continue
		var c := _tile_centre(i)
		var low := Vector3(c.x - 0.5, -GROUND_THICKNESS, c.z - 0.5)
		var high := Vector3(c.x + 0.5, maxf(FLAT_TOP, float(_tiles[i].top)), c.z + 0.5)
		var hit := ray_box(origin, direction, low, high)
		if hit >= 0.0 and hit < nearest:
			nearest = hit
			best = i
	return best


## Distance along the ray to an axis-aligned box, or -1 on a miss.
static func ray_box(origin: Vector3, direction: Vector3, low: Vector3, high: Vector3) -> float:
	var near := -INF
	var far := INF
	for axis in 3:
		if absf(direction[axis]) < 0.000001:
			if origin[axis] < low[axis] or origin[axis] > high[axis]:
				return -1.0
			continue
		var a := (low[axis] - origin[axis]) / direction[axis]
		var b := (high[axis] - origin[axis]) / direction[axis]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
	if near > far or far < 0.0:
		return -1.0
	return maxf(near, 0.0)


## Puts tile [param index]'s trees or panels in. [param calm] skips the grow.
func place(index: int, calm: bool) -> void:
	var tile: Dictionary = _tiles[index]
	var holder := Node3D.new()
	holder.name = "Placed"
	if rules.item_at(index) == Rules.Item.SOLAR:
		_place_panels(tile, holder)
	else:
		_place_trees(index, tile, holder)
	if tile.decor != null:
		(tile.decor as Node3D).visible = false
	tile.holder = holder
	if calm:
		return
	var target := holder.scale
	holder.scale = target * 0.2
	var grow := holder.create_tween()
	grow.tween_property(holder, "scale", target, GROW_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Takes tile [param index]'s trees or panels away again. [param calm] skips the shrink.
func remove(index: int, calm: bool) -> void:
	var tile: Dictionary = _tiles[index]
	var holder := tile.holder as Node3D
	tile.holder = null
	if tile.decor != null:
		(tile.decor as Node3D).visible = true
	if holder == null:
		return
	if calm:
		holder.free()
		return
	var shrink := holder.create_tween()
	shrink.tween_property(holder, "scale", holder.scale * 0.05, GROW_SECONDS * 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	shrink.tween_callback(holder.queue_free)


## Eases each tile's ground colour toward its real heat.
func update_heat(delta: float) -> void:
	if rules == null or _tiles.size() != rules.tile_count():
		return
	var step := 1.0 - exp(-delta / HEAT_EASE)
	for i in _tiles.size():
		var tile: Dictionary = _tiles[i]
		if int(tile.slot) < 0:
			continue
		var real: float = rules.heat[i]
		var shown := float(tile.shown)
		if shown == real:
			continue
		shown = lerpf(shown, real, step)
		if absf(shown - real) < 0.002:
			shown = real
		tile.shown = shown
		_ground_batch.set_instance_color(int(tile.slot), heat_color(shown))


## Green at or under the cool line, then warm sand up to red at full heat.
static func heat_color(value: float) -> Color:
	if value <= Rules.COOL_AT + 0.0001:
		return COOL if value > Rules.PLANTED_HEAT + 0.0001 else PLANTED
	var t := clampf((value - Rules.COOL_AT) / (0.9 - Rules.COOL_AT), 0.0, 1.0)
	return WARM.lerp(HOT, t)


func _tile_centre(index: int) -> Vector3:
	var cell := Vector2i(index % rules.cols, index / rules.cols)
	return Vector3(float(cell.x) - float(rules.cols - 1) * 0.5, 0.0, float(cell.y) - float(rules.rows - 1) * 0.5)


## A batch of pale kerb tiles under the city, so its outline reads against the forest floor.
func _build_kerb() -> void:
	var places: Array[Transform3D] = []
	for i in rules.tile_count():
		if rules.districts[i] >= 0 or Rules._is_road(rules.types[i]) or _is_city_rail(i):
			places.append(Transform3D(Basis.IDENTITY, _tile_centre(i) + Vector3(0.0, KERB_TOP - KERB_THICKNESS * 0.5, 0.0)))
	var kerb := BoxMesh.new()
	kerb.size = Vector3(KERB_SIZE, KERB_THICKNESS, KERB_SIZE)
	var material := StandardMaterial3D.new()
	material.albedo_color = KERB
	kerb.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = kerb
	batch.instance_count = places.size()
	for k in places.size():
		batch.set_instance_transform(k, places[k])
	var holder := MultiMeshInstance3D.new()
	holder.name = "Kerb"
	holder.multimesh = batch
	_city.add_child(holder)


## A rail tile beside the city belongs to it, so the line reads as running through town.
func _is_city_rail(index: int) -> bool:
	if rules.types[index] != Rules.Tile.RAIL:
		return false
	for way: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var cell := rules.cell_of(index) + way
		if rules.in_bounds(cell):
			var next := rules.index_of(cell)
			if rules.districts[next] >= 0 or Rules._is_road(rules.types[next]):
				return true
	return false


func _build_tile(index: int) -> Dictionary:
	var root := Node3D.new()
	root.name = "Tile%d" % index
	root.position = _tile_centre(index)
	_city.add_child(root)
	var entry := {"root": root, "slot": -1, "pivot": null, "model": null, "top": FLAT_TOP,
		"shown": rules.heat[index], "decor": null, "holder": null}
	if Rules._is_road(rules.types[index]):
		_build_street(index, root)
		return entry
	if rules.districts[index] < 0:
		return entry
	entry.slot = _ground_tiles.size()
	_ground_tiles.append(index)
	if rules.types[index] == Rules.Tile.ROOF:
		_build_building(index, root, entry)
	else:
		entry.decor = _build_decor(index, root)
	return entry


## All the district ground as one batch. Its heat colour changes per tile through instance colours.
func _build_ground() -> void:
	_ground_batch = MultiMesh.new()
	_ground_batch.transform_format = MultiMesh.TRANSFORM_3D
	_ground_batch.use_colors = true
	_ground_batch.mesh = _ground_mesh
	_ground_batch.instance_count = _ground_tiles.size()
	for slot in _ground_tiles.size():
		var index := _ground_tiles[slot]
		_ground_batch.set_instance_transform(slot, Transform3D(Basis.IDENTITY, _tile_centre(index) + Vector3(0.0, -GROUND_THICKNESS * 0.5, 0.0)))
		_ground_batch.set_instance_color(slot, heat_color(rules.heat[index]))
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	var holder := MultiMeshInstance3D.new()
	holder.name = "DistrictGround"
	holder.multimesh = _ground_batch
	holder.material_override = paint
	_city.add_child(holder)


## Straight road from each street that leaves the city, out past the edge of the view.
func _build_exits() -> void:
	for line: Array in rules.exits:
		for cell: Vector2i in line:
			var yaw := 0.0 if (line[0] as Vector2i).y == (line[1] as Vector2i).y else 90.0
			var at := Vector3(float(cell.x) - float(rules.cols - 1) * 0.5, 0.0, float(cell.y) - float(rules.rows - 1) * 0.5)
			_batch.add_model(MODELS % "city-kit-roads/road-straight", Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), at))


## Doors face the street: towards the camera when one runs there, else the first side that has one.
func _building_yaw(index: int) -> float:
	var sides: Array = [[Vector2i(0, 1), 0.0], [Vector2i(1, 0), 90.0], [Vector2i(-1, 0), 270.0], [Vector2i(0, -1), 180.0]]
	for side: Array in sides:
		if _is_street(index, side[0].x, side[0].y):
			return side[1]
	return 0.0


## What stands behind a tile limits how tall it can be. See HEIGHT_BEFORE_LOT.
func _height_limit(index: int) -> float:
	if index < rules.cols or rules.districts[index - rules.cols] < 0:
		return HEIGHT_BEFORE_STREET
	return HEIGHT_BEFORE_ROOF if rules.types[index - rules.cols] == Rules.Tile.ROOF else HEIGHT_BEFORE_LOT


func _build_building(index: int, root: Node3D, entry: Dictionary) -> void:
	var zone: int = rules.zones[rules.districts[index]]
	var key := _pick_building(zone, rules.sizes[index], _height_limit(index), rules.variants[index])
	var data: Dictionary = Catalog.MODELS[key]
	var fit := _building_fit(data)
	var pivot := Node3D.new()
	pivot.name = "Building"
	pivot.rotation_degrees.y = _building_yaw(index)
	root.add_child(pivot)
	var model := Node3D.new()
	model.name = "Model"
	model.scale = Vector3.ONE * fit
	var low: Array = data.low
	var box: Array = data.size
	model.position = Vector3(-(float(low[0]) + float(box[0]) * 0.5) * fit, 0.0, -(float(low[2]) + float(box[2]) * 0.5) * fit)
	pivot.add_child(model)
	_batch.add_model(MODELS % key, root.transform * pivot.transform * model.transform)
	entry.pivot = pivot
	entry.model = model
	entry.data = data
	entry.top = float(box[1]) * fit
	_tallest = maxf(_tallest, float(entry.top))


## The building of this zone and size that fits under [param limit], chosen by [param roll].
## Falls back to the shortest one when none fits.
func _pick_building(zone: int, size: int, limit: float, roll: int) -> String:
	var keys: Array = Catalog.BUILDINGS[ZONE_KEYS[zone]][size]
	var fitting: Array = []
	var shortest: String = keys[0]
	for key: String in keys:
		var height := _fitted_height(Catalog.MODELS[key])
		if height <= limit:
			fitting.append(key)
		if height < _fitted_height(Catalog.MODELS[shortest]):
			shortest = key
	return shortest if fitting.is_empty() else fitting[roll % fitting.size()]


func _building_fit(data: Dictionary) -> float:
	var box: Array = data.size
	return BUILDING_FOOTPRINT / maxf(float(box[0]), float(box[2]))


func _fitted_height(data: Dictionary) -> float:
	return float((data.size as Array)[1]) * _building_fit(data)


## Open ground starts with something on it that says which zone this is. A tree replaces it.
func _build_decor(index: int, root: Node3D) -> Node3D:
	var zone: int = rules.zones[rules.districts[index]]
	var roll: int = rules.variants[index]
	var holder := Node3D.new()
	holder.name = "Decor"
	root.add_child(holder)
	match zone:
		Rules.Zone.SUBURBS:
			if roll % 2 == 0:
				_decor_model(holder, "suburban/planter", Vector3(0.12, 0.0, 0.1), 0.8)
		Rules.Zone.DOWNTOWN:
			_decor_model(holder, "commercial/detail-parasol-a", Vector3(-0.18, 0.0, -0.1), 1.0)
			if roll % 2 == 0:
				_decor_model(holder, "commercial/detail-parasol-b", Vector3(0.2, 0.0, 0.14), 1.0)
		Rules.Zone.INDUSTRY:
			match roll % 4:
				0:
					_decor_model(holder, "industrial/detail-tank", Vector3.ZERO, 0.8)
				1:
					var van := _decor_model(holder, "car-kit/van", Vector3(0.0, 0.0, 0.0), 0.2)
					van.rotation_degrees.y = 90.0
	return holder


func _decor_model(holder: Node3D, key: String, at: Vector3, scale_by: float) -> Node3D:
	if not _decor_meshes.has(key):
		_decor_meshes[key] = Batch.merged_model(MODELS % key)
	var model := MeshInstance3D.new()
	model.mesh = _decor_meshes[key]
	model.scale = Vector3.ONE * scale_by
	model.position = at
	holder.add_child(model)
	return model


func _build_street(index: int, root: Node3D) -> void:
	var north := _is_street(index, 0, -1)
	var east := _is_street(index, 1, 0)
	var south := _is_street(index, 0, 1)
	var west := _is_street(index, -1, 0)
	var piece := road_piece(north, east, south, west)
	var turn := Basis(Vector3.UP, deg_to_rad(float(piece.yaw)))
	_batch.add_model(MODELS % ("city-kit-roads/" + String(piece.model)), Transform3D(turn, root.position))
	# Under a bend or a road end the corner shows the slab, so give it a sidewalk colour.
	if String(piece.model) != "road-straight" and String(piece.model) != "road-crossroad":
		var under := root.position + Vector3(0.0, -GROUND_THICKNESS * 0.5 - 0.005, 0.0)
		_batch.add_mesh(_ground_mesh, Transform3D(Basis.IDENTITY, under), _slab_paint)
	if String(piece.model) == "road-straight" and rules.types[index] == Rules.Tile.STREET and rules.variants[index] % 3 == 0:
		_batch.add_model(MODELS % "city-kit-roads/light-square", Transform3D(turn, root.position + turn * Vector3(0.0, 0.0, 0.46)))


## The road model and turn for the streets around a tile. Kenney's pieces at yaw 0 open to:
## straight east and west, bend west and south, intersection all but north, end east.
## A quarter turn takes east to north, north to west, west to south and south to east.
static func road_piece(north: bool, east: bool, south: bool, west: bool) -> Dictionary:
	var count := int(north) + int(east) + int(south) + int(west)
	match count:
		4:
			return {"model": "road-crossroad", "yaw": 0.0}
		3:
			var yaw := 0.0
			if not west:
				yaw = 90.0
			elif not south:
				yaw = 180.0
			elif not east:
				yaw = 270.0
			return {"model": "road-intersection", "yaw": yaw}
		2:
			if east and west:
				return {"model": "road-straight", "yaw": 0.0}
			if north and south:
				return {"model": "road-straight", "yaw": 90.0}
			var yaw := 0.0
			if south and east:
				yaw = 90.0
			elif east and north:
				yaw = 180.0
			elif north and west:
				yaw = 270.0
			return {"model": "road-bend", "yaw": yaw}
		1:
			var yaw := 0.0
			if north:
				yaw = 90.0
			elif west:
				yaw = 180.0
			elif south:
				yaw = 270.0
			return {"model": "road-end", "yaw": yaw}
	return {"model": "road-square", "yaw": 0.0}


func _is_street(index: int, dx: int, dy: int) -> bool:
	var cell := rules.cell_of(index) + Vector2i(dx, dy)
	return rules.is_exit(cell) or (rules.in_bounds(cell) and Rules._is_road(rules.types[rules.index_of(cell)]))


func _place_trees(index: int, tile: Dictionary, holder: Node3D) -> void:
	(tile.root as Node3D).add_child(holder)
	var roll: int = rules.variants[index]
	for k in TREE_SPOTS.size():
		var key := "suburban/tree-large" if (roll + k) % 2 == 0 else "suburban/tree-small"
		var tree := StageViewport.load_model(MODELS % key)
		tree.position = TREE_SPOTS[k]
		tree.scale = Vector3.ONE * TREE_SCALE
		tree.rotation_degrees.y = float((roll >> k) % 360)
		holder.add_child(tree)


## Panels sit on the roof plane that faces the camera most. A flat roof takes a tilted group, a
## slope takes flat panels side by side.
func _place_panels(tile: Dictionary, holder: Node3D) -> void:
	var model := tile.model as Node3D
	var pivot := tile.pivot as Node3D
	model.add_child(holder)
	var data: Dictionary = tile.data
	var roofs: Array = data.roofs
	if roofs.is_empty():
		return
	var view := Vector3(0.0, sin(deg_to_rad(PITCH)), cos(deg_to_rad(PITCH)))
	var turn := Basis(Vector3.UP, deg_to_rad(pivot.rotation_degrees.y))
	var best: Array = roofs[0]
	var best_score := -INF
	for roof: Array in roofs:
		var normal := turn * Vector3(roof[3], roof[4], roof[5])
		var score := float(roof[6]) * maxf(0.05, normal.dot(view))
		if score > best_score:
			best_score = score
			best = roof
	var normal := Vector3(best[3], best[4], best[5]).normalized()
	holder.position = Vector3(best[0], best[1], best[2]) + normal * 0.012
	var across := float(best[7])
	var down := float(best[8])
	if normal.y > 0.97:
		_add_tilted_panels(holder, across, down)
		return
	var axis_x := Vector3(normal.z, 0.0, -normal.x).normalized()
	var axis_z := axis_x.cross(normal)
	holder.basis = Basis(axis_x, normal, axis_z)
	var columns := clampi(floori(across / 0.5), 1, 4)
	var fit := minf(1.0, minf(down * 0.8 / 0.71, across * 0.9 / (0.5 * float(columns))))
	for k in columns:
		var panel := StageViewport.load_model(MODELS % "industrial/solar-panel-flat")
		panel.scale = Vector3.ONE * fit
		panel.position = Vector3((float(k) - float(columns - 1) * 0.5) * 0.5 * fit, 0.0, 0.0)
		holder.add_child(panel)


func _add_tilted_panels(holder: Node3D, across: float, down: float) -> void:
	var wide := minf(across * 0.85 / 1.51, down * 0.85 / 0.9)
	var tall := minf(across * 0.85 / 0.92, down * 0.85 / 1.25)
	var key := "industrial/solar-panel-landscape-group" if wide >= tall else "industrial/solar-panel-portrait-group"
	var panel := StageViewport.load_model(MODELS % key)
	panel.scale = Vector3.ONE * minf(1.2, maxf(wide, tall))
	holder.add_child(panel)
