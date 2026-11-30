## The land past the city limits: hills, rock and forest. Scenery only: the rules never see it, and
## nothing placed in the city changes it. Each model is one MultiMesh and the hills are one mesh, so
## a thousand pieces cost a few draw calls.
extends Node3D

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const Batch = preload("res://minigames/plant_city/plant_city_batch.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const MODELS := "res://assets/models/%s.glb"
const GRASS := Color("4f7f45")
const GRASS_HIGH := Color("6d9c55")
const EARTH := Color("8a7058")
const STONE := Color("6f6c78")
const FLOOR_Y := -0.03
const FLOOR_SIZE := 120.0
## Cells of land around the grid. Wide enough for a 21:9 window.
const MARGIN_X := 10
const MARGIN_Z := 6
const STEP := 0.5
## The land stays flat this close to the city, the rails and the roads, then rises by CLEAR_FAR.
const CLEAR_NEAR := 0.6
const CLEAR_FAR := 3.0
const HILL_HEIGHT := 3.2
## Hills snap part of the way to ledges this tall, which reads as terrain from a high camera.
const LEDGE := 0.7
const LEDGE_SHARE := 0.7
## Rise over run, on a triangle, where grass gives way to earth and then to stone.
const EARTH_SLOPE := 0.95
const STONE_SLOPE := 1.5
## The camera's pitch. What stands at height h covers the ground h * VIEW_COT behind it.
const VIEW_SIN := 0.8660254
const VIEW_COS := 0.5
const VIEW_COT := 0.5773503
## Each entry: model key, height in tile units, chance weight.
const TALL: Array = [["mini-forest/tree", 1.05, 3.0], ["mini-forest/tree-high", 1.3, 2.0], ["survival-kit/tree", 0.95, 3.0],
	["survival-kit/tree-tall", 1.2, 3.0], ["survival-kit/tree-autumn", 0.95, 1.0], ["survival-kit/tree-autumn-tall", 1.2, 1.0]]
const LOW: Array = [["survival-kit/grass-large", 0.12, 4.0], ["survival-kit/rock-a", 0.22, 1.0], ["survival-kit/rock-b", 0.22, 1.0],
	["survival-kit/tree-trunk", 0.16, 1.5], ["survival-kit/tree-log-small", 0.14, 1.0], ["mini-forest/plant", 0.14, 2.0],
	["mini-forest/stones", 0.18, 1.0]]
const CAMP: Array = [["survival-kit/tent", 0.34, 2.0], ["survival-kit/tent-canvas", 0.34, 1.0], ["survival-kit/campfire-pit", 0.1, 2.0]]
const CRAGS: Array = [["mini-forest/rocks-high", 1.0, 2.0], ["mini-forest/rocks-low", 0.5, 2.0], ["survival-kit/rock-c", 0.8, 3.0],
	["survival-kit/rock-sand-c", 0.8, 1.0], ["survival-kit/rock-sand-a", 0.8, 1.0], ["survival-kit/rock-flat-grass", 0.2, 2.0]]
const CLEARING_BELOW := -0.3
const CAMP_ABOVE := 0.97
const CRAG_FROM := 0.8
const CRAG_CHANCE := 0.3
const TREE_TRIES := 6
const LOW_PER_CELL := 0.8
## Trees keep off land steeper than this.
const TREE_SLOPE := 1.3
const SINK := 0.04
## The pointed top of a tree is this share of its height and this share of its width.
const SPIRE_HEIGHT := 0.45
const SPIRE_WIDTH := 0.5

## Every piece placed, as {"key", "x", "z", "ground", "radius", "height", "kind"}.
var items: Array[Dictionary] = []
var _batches: Dictionary = {}
var _parts: Dictionary = {}
var _heights := PackedFloat32Array()
var _width := 0
var _depth := 0
var _origin := Vector2.ZERO
var _half := Vector2.ZERO
## Read during build: plant_city_rules or traffic_land, which have the same fields.
var _rules: RefCounted
## cot of the camera's pitch, for games whose camera differs.
var view_cot := VIEW_COT
## Cells nothing may stand on: the city, the rails and the roads leading out.
var _blocked: Dictionary = {}
var _footprints: Dictionary = {}
var _silhouettes: Dictionary = {}


## Raises the land and plants the forest around [param rules]' city. Same seed, same land.
func build(rules: RefCounted) -> void:
	_rules = rules
	_half = Vector2(float(rules.cols - 1), float(rules.rows - 1)) * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = rules.round_seed ^ 0xF0257
	var noise := FastNoiseLite.new()
	noise.seed = rules.round_seed
	noise.frequency = 0.16
	_mark_blocked()
	_raise_land(rules.round_seed)
	_add_floor()
	_add_land_mesh(rng)
	var cells := _land_cells(rng)
	_place_crags(cells, rng)
	_place_trees(cells, noise, rng)
	_place_low(cells, noise, rng)
	_commit()
	_rules = null


func instance_count() -> int:
	return items.size()


## The land's height above the city's ground at a world point. Flat beside the city.
func height_at(x: float, z: float) -> float:
	var u := clampf((x - _origin.x) / STEP, 0.0, float(_width - 1) - 0.001)
	var v := clampf((z - _origin.y) / STEP, 0.0, float(_depth - 1) - 0.001)
	var i := int(u)
	var j := int(v)
	var near := lerpf(_height(i, j), _height(i + 1, j), u - float(i))
	var far := lerpf(_height(i, j + 1), _height(i + 1, j + 1), u - float(i))
	return lerpf(near, far, v - float(j))


## True when something [param top] tall and [param radius] wide at this point covers a city tile,
## because the camera looks north.
func hides_city(rules: RefCounted, x: float, z: float, top: float, radius: float) -> bool:
	var reach := maxf(top, 0.0) * view_cot
	var half := Vector2(float(rules.cols - 1), float(rules.rows - 1)) * 0.5
	var along := 0.0
	while along <= reach:
		for side: float in [-radius, 0.0, radius]:
			var cell := Vector2i(roundi(x + side + half.x), roundi(z - along + half.y))
			if rules.in_bounds(cell) and rules.types[rules.index_of(cell)] != Rules.Tile.FOREST:
				return true
		along += 0.25
	return false


func _height(i: int, j: int) -> float:
	return _heights[j * _width + i]


func _mark_blocked() -> void:
	for i in _rules.tile_count():
		if _rules.types[i] != Rules.Tile.FOREST:
			_blocked[_rules.cell_of(i)] = true
	for line: Array in _rules.rails + _rules.exits:
		for cell: Vector2i in line:
			_blocked[cell] = true


## A chamfer distance from every blocked cell sets how far the land may rise, so it stays flat
## beside the city and opens a valley along each rail and road.
func _raise_land(land_seed: int) -> void:
	_width = (_rules.cols + MARGIN_X * 2) * 2 + 1
	_depth = (_rules.rows + MARGIN_Z * 2) * 2 + 1
	_origin = Vector2(float(-MARGIN_X) - 0.5, float(-MARGIN_Z) - 0.5) - _half
	var clearance := PackedFloat32Array()
	clearance.resize(_width * _depth)
	clearance.fill(1000.0)
	for cell: Vector2i in _blocked:
		_mark_clearance(clearance, cell)
	_sweep_clearance(clearance)
	var hills := FastNoiseLite.new()
	hills.seed = land_seed ^ 0x4111
	hills.frequency = 0.075
	hills.fractal_octaves = 3
	_heights.resize(_width * _depth)
	for j in _depth:
		for i in _width:
			var x := _origin.x + float(i) * STEP
			var z := _origin.y + float(j) * STEP
			var edge := minf(minf(float(i), float(_width - 1 - i)), minf(float(j), float(_depth - 1 - j))) * STEP
			var mask := smoothstep(CLEAR_NEAR, CLEAR_FAR, clearance[j * _width + i]) * smoothstep(0.0, 2.0, edge)
			var rise := clampf((hills.get_noise_2d(x, z) + 0.3) / 0.7, 0.0, 1.0) * HILL_HEIGHT
			rise = lerpf(rise, snappedf(rise, LEDGE), LEDGE_SHARE)
			_heights[j * _width + i] = rise * mask


func _mark_clearance(clearance: PackedFloat32Array, cell: Vector2i) -> void:
	var centre := Vector2(cell) - _half
	var low := Vector2i(((centre - Vector2(0.5, 0.5) - _origin) / STEP).floor())
	var high := Vector2i(((centre + Vector2(0.5, 0.5) - _origin) / STEP).ceil())
	for j in range(maxi(low.y, 0), mini(high.y + 1, _depth)):
		for i in range(maxi(low.x, 0), mini(high.x + 1, _width)):
			clearance[j * _width + i] = 0.0


## Two passes over the grid, the usual distance transform.
func _sweep_clearance(clearance: PackedFloat32Array) -> void:
	var diagonal := STEP * sqrt(2.0)
	var before: Array = [[-1, 0, STEP], [0, -1, STEP], [-1, -1, diagonal], [1, -1, diagonal]]
	var after: Array = [[1, 0, STEP], [0, 1, STEP], [1, 1, diagonal], [-1, 1, diagonal]]
	for j in _depth:
		for i in _width:
			_relax(clearance, i, j, before)
	for j in range(_depth - 1, -1, -1):
		for i in range(_width - 1, -1, -1):
			_relax(clearance, i, j, after)


func _relax(clearance: PackedFloat32Array, i: int, j: int, neighbours: Array) -> void:
	var best := clearance[j * _width + i]
	for next: Array in neighbours:
		var a: int = i + next[0]
		var b: int = j + next[1]
		if a >= 0 and b >= 0 and a < _width and b < _depth:
			best = minf(best, clearance[b * _width + a] + float(next[2]))
	clearance[j * _width + i] = best


## Only the land's own edge shows past this, on a window wider than the margins.
func _add_floor() -> void:
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2.ONE * FLOOR_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = GRASS
	floor_mesh.material = material
	var ground := MeshInstance3D.new()
	ground.name = "ForestFloor"
	ground.mesh = floor_mesh
	ground.position.y = FLOOR_Y - 0.01
	add_child(ground)


## Flat-shaded triangles, each coloured by its height and how steep it is.
func _add_land_mesh(rng: RandomNumberGenerator) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var quads := (_width - 1) * (_depth - 1)
	points.resize(quads * 6)
	normals.resize(quads * 6)
	colours.resize(quads * 6)
	var at := 0
	for j in _depth - 1:
		for i in _width - 1:
			var a := _land_point(i, j)
			var b := _land_point(i + 1, j)
			var c := _land_point(i, j + 1)
			var d := _land_point(i + 1, j + 1)
			var triangles: Array = [[a, b, c], [b, d, c]] if (i + j) % 2 == 0 else [[a, b, d], [a, d, c]]
			for triangle: Array in triangles:
				var normal: Vector3 = ((triangle[2] as Vector3) - (triangle[0] as Vector3)).cross((triangle[1] as Vector3) - (triangle[0] as Vector3)).normalized()
				var colour := _land_colour(triangle, normal, rng)
				for corner: Vector3 in triangle:
					points[at] = corner
					normals[at] = normal
					colours[at] = colour
					at += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	mesh.surface_set_material(0, material)
	var land := MeshInstance3D.new()
	land.name = "Land"
	land.mesh = mesh
	add_child(land)


func _land_point(i: int, j: int) -> Vector3:
	return Vector3(_origin.x + float(i) * STEP, FLOOR_Y + _height(i, j), _origin.y + float(j) * STEP)


func _land_colour(triangle: Array, normal: Vector3, rng: RandomNumberGenerator) -> Color:
	var height := ((triangle[0] as Vector3).y + (triangle[1] as Vector3).y + (triangle[2] as Vector3).y) / 3.0 - FLOOR_Y
	var slope := Vector2(normal.x, normal.z).length() / maxf(absf(normal.y), 0.001)
	var colour := GRASS.lerp(GRASS_HIGH, clampf(height / HILL_HEIGHT, 0.0, 1.0))
	if slope > STONE_SLOPE:
		colour = STONE
	elif slope > EARTH_SLOPE:
		colour = EARTH
	var flat_ground := height < 0.01
	return colour if flat_ground else colour.lightened(rng.randf_range(0.0, 0.03))


## Every land cell in a seeded random order, so no corner of the map fills up first.
func _land_cells(rng: RandomNumberGenerator) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(-MARGIN_Z, _rules.rows + MARGIN_Z):
		for x in range(-MARGIN_X, _rules.cols + MARGIN_X):
			if not _blocked.has(Vector2i(x, y)):
				cells.append(Vector2i(x, y))
	for k in range(cells.size() - 1, 0, -1):
		var other := rng.randi_range(0, k)
		var swap := cells[k]
		cells[k] = cells[other]
		cells[other] = swap
	return cells


## Crags go first and on high ground, which is what makes the hills read as tall.
func _place_crags(cells: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for cell in cells:
		var spot := _jittered(cell, rng, 0.3)
		if height_at(spot.x, spot.y) >= CRAG_FROM and rng.randf() < CRAG_CHANCE:
			_try_place(_pick(CRAGS, rng), spot, rng, "crag")


## A tree goes in only where it covers no other tree on screen, so none ever overlap.
func _place_trees(cells: Array[Vector2i], noise: FastNoiseLite, rng: RandomNumberGenerator) -> void:
	for cell in cells:
		if noise.get_noise_2d(float(cell.x), float(cell.y)) < CLEARING_BELOW:
			continue
		for attempt in TREE_TRIES:
			var spot := _jittered(cell, rng, 0.42)
			if _slope_at(spot.x, spot.y) <= TREE_SLOPE:
				_try_place(_pick(TALL, rng), spot, rng, "tree")


func _place_low(cells: Array[Vector2i], noise: FastNoiseLite, rng: RandomNumberGenerator) -> void:
	for cell in cells:
		var clearing := noise.get_noise_2d(float(cell.x), float(cell.y)) < CLEARING_BELOW
		if clearing and rng.randf() > CAMP_ABOVE:
			_try_place(_pick(CAMP, rng), _jittered(cell, rng, 0.2), rng, "camp")
		if clearing or rng.randf() < LOW_PER_CELL:
			_try_place(_pick(LOW, rng), _jittered(cell, rng, 0.42), rng, "low")


func _jittered(cell: Vector2i, rng: RandomNumberGenerator, spread: float) -> Vector2:
	return Vector2(cell) - _half + Vector2(rng.randf_range(-spread, spread), rng.randf_range(-spread, spread))


func _slope_at(x: float, z: float) -> float:
	var across := height_at(x + STEP, z) - height_at(x - STEP, z)
	var down := height_at(x, z + STEP) - height_at(x, z - STEP)
	return Vector2(across, down).length() / (STEP * 2.0)


func _try_place(entry: Array, spot: Vector2, rng: RandomNumberGenerator, kind: String) -> void:
	var key: String = entry[0]
	var box := _bounds(key)
	var height: float = float(entry[1]) * rng.randf_range(0.85, 1.2)
	var fit := height / maxf(box.size.y, 0.01)
	var radius := maxf(box.size.x, box.size.z) * 0.5 * fit
	var ground := height_at(spot.x, spot.y)
	if _touches_blocked(spot, radius) or _footprint_taken(spot, radius) or hides_city(_rules, spot.x, spot.y, ground + height, radius):
		return
	if kind == "tree" and _silhouette_taken(spot, ground, radius, height):
		return
	_mark_footprint(spot, radius)
	if kind == "tree":
		_mark_silhouette(spot, ground, radius, height)
	items.append({"key": key, "x": spot.x, "z": spot.y, "ground": ground, "radius": radius, "height": height, "kind": kind})
	var turn := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * fit)
	var place := Transform3D(turn, Vector3(spot.x, FLOOR_Y + ground - box.position.y * fit - SINK, spot.y))
	if not _batches.has(key):
		_batches[key] = []
	(_batches[key] as Array).append(place)


func _touches_blocked(spot: Vector2, radius: float) -> bool:
	var cell := Vector2i((spot + _half).round())
	for y in range(cell.y - 1, cell.y + 2):
		for x in range(cell.x - 1, cell.x + 2):
			if _blocked.has(Vector2i(x, y)):
				var gap := (spot + _half - Vector2(x, y)).abs()
				if gap.x < 0.5 + radius and gap.y < 0.5 + radius:
					return true
	return false


func _footprint_taken(spot: Vector2, radius: float) -> bool:
	var cell := Vector2i(spot.floor())
	var reach := ceili(radius) + 1
	for y in range(cell.y - reach, cell.y + reach + 1):
		for x in range(cell.x - reach, cell.x + reach + 1):
			for other: Array in _footprints.get(Vector2i(x, y), []):
				if spot.distance_to(other[0]) < radius + float(other[1]):
					return true
	return false


func _mark_footprint(spot: Vector2, radius: float) -> void:
	var cell := Vector2i(spot.floor())
	if not _footprints.has(cell):
		_footprints[cell] = []
	(_footprints[cell] as Array).append([spot, radius])


## Where a tree shows on screen, as a wide crown and a narrow top: x stays x, and down the screen is
## z * sin(pitch) - y * cos(pitch).
static func silhouette(x: float, z: float, ground: float, radius: float, height: float) -> Array[Rect2]:
	var foot := z * VIEW_SIN - ground * VIEW_COS
	var crown_top := foot - height * (1.0 - SPIRE_HEIGHT) * VIEW_COS
	var crown := Rect2(x - radius, crown_top, radius * 2.0, foot - crown_top + radius * VIEW_SIN)
	var spire_half := radius * SPIRE_WIDTH
	var spire_top := foot - height * VIEW_COS
	return [crown, Rect2(x - spire_half, spire_top, spire_half * 2.0, crown_top - spire_top)]


func _silhouette_taken(spot: Vector2, ground: float, radius: float, height: float) -> bool:
	for rect in silhouette(spot.x, spot.y, ground, radius, height):
		for cell in _cells_under(rect):
			for other: Rect2 in _silhouettes.get(cell, []):
				if rect.intersects(other):
					return true
	return false


func _mark_silhouette(spot: Vector2, ground: float, radius: float, height: float) -> void:
	for rect in silhouette(spot.x, spot.y, ground, radius, height):
		for cell in _cells_under(rect):
			if not _silhouettes.has(cell):
				_silhouettes[cell] = []
			(_silhouettes[cell] as Array).append(rect)


func _cells_under(rect: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(floori(rect.position.y), floori(rect.end.y) + 1):
		for x in range(floori(rect.position.x), floori(rect.end.x) + 1):
			out.append(Vector2i(x, y))
	return out


func _pick(table: Array, rng: RandomNumberGenerator) -> Array:
	var total := 0.0
	for entry: Array in table:
		total += float(entry[2])
	var roll := rng.randf() * total
	for entry: Array in table:
		roll -= float(entry[2])
		if roll <= 0.0:
			return entry
	return table[0]


func _parts_of(key: String) -> Array:
	if not _parts.has(key):
		var model := StageViewport.load_model(MODELS % key)
		_parts[key] = Batch.parts_of(model)
		model.free()
	return _parts[key]


func _bounds(key: String) -> AABB:
	return Batch.bounds_of(_parts_of(key))


func _commit() -> void:
	for key: String in _batches:
		var places: Array = _batches[key]
		for part: Array in _parts_of(key):
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = part[0]
			batch.instance_count = places.size()
			for k in places.size():
				batch.set_instance_transform(k, (places[k] as Transform3D) * (part[1] as Transform3D))
			var holder := MultiMeshInstance3D.new()
			holder.multimesh = batch
			# Only tall pieces throw a shadow worth its cost.
			if not _casts_shadow(key):
				holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(holder)


func _casts_shadow(key: String) -> bool:
	for entry: Array in TALL + CRAGS:
		if entry[0] == key:
			return true
	return false
