## The forest past the city limits. Scenery only: the rules never see it, and nothing placed in
## the city changes it. Trees are batched per model because hundreds of them fill the view.
extends Node3D

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const MODELS := "res://assets/models/%s.glb"
const FLOOR := Color("4f7f45")
const FLOOR_Y := -0.03
const FLOOR_SIZE := 120.0
## Cells of forest around the grid. Wide enough for a 21:9 window.
const MARGIN_X := 10
const MARGIN_Z := 6
## Each entry: model key, height in tile units, chance weight.
const TALL: Array = [["mini-forest/tree", 1.05, 3.0], ["mini-forest/tree-high", 1.3, 2.0], ["survival-kit/tree", 0.95, 3.0],
	["survival-kit/tree-tall", 1.2, 3.0], ["survival-kit/tree-autumn", 0.95, 1.0], ["survival-kit/tree-autumn-tall", 1.2, 1.0]]
## Low enough to stand right in front of the city without hiding a tile behind it.
const LOW: Array = [["survival-kit/grass-large", 0.12, 4.0], ["survival-kit/rock-a", 0.22, 1.0], ["survival-kit/rock-b", 0.22, 1.0],
	["survival-kit/tree-trunk", 0.16, 1.5], ["survival-kit/tree-log-small", 0.14, 1.0], ["mini-forest/plant", 0.14, 2.0],
	["mini-forest/stones", 0.18, 1.0]]
const CAMP: Array = [["survival-kit/tent", 0.34, 2.0], ["survival-kit/tent-canvas", 0.34, 1.0], ["survival-kit/campfire-pit", 0.1, 2.0]]
const CLEARING_BELOW := -0.18
const CAMP_ABOVE := 0.985

var _batches: Dictionary = {}
var _heights: Dictionary = {}


## Plants the forest around [param rules]' city. Same seed, same forest.
func build(rules: Rules) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = rules.round_seed ^ 0xF0257
	var noise := FastNoiseLite.new()
	noise.seed = rules.round_seed
	noise.frequency = 0.16
	_add_floor()
	var taken := _rail_cells(rules)
	var half := Vector2(float(rules.cols - 1), float(rules.rows - 1)) * 0.5
	for y in range(-MARGIN_Z, rules.rows + MARGIN_Z):
		for x in range(-MARGIN_X, rules.cols + MARGIN_X):
			var cell := Vector2i(x, y)
			if taken.has(cell):
				continue
			if rules.in_bounds(cell) and rules.types[rules.index_of(cell)] != Rules.Tile.FOREST:
				continue
			var centre := Vector2(float(x), float(y)) - half
			if _hides_city(rules, cell):
				_scatter(LOW, centre, rng, 1, 0.22)
				continue
			var shade := noise.get_noise_2d(float(x), float(y))
			if shade < CLEARING_BELOW:
				_scatter(LOW, centre, rng, 2, 0.4)
				if rng.randf() > CAMP_ABOVE:
					_scatter(CAMP, centre, rng, 1, 0.2)
				continue
			_scatter(TALL, centre, rng, 2 if rng.randf() < 0.4 else 1, 0.34)
			if rng.randf() < 0.5:
				_scatter(LOW, centre, rng, 1, 0.42)
	_commit()


func instance_count() -> int:
	var total := 0
	for key: String in _batches:
		total += (_batches[key] as Array).size()
	return total


func _add_floor() -> void:
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2.ONE * FLOOR_SIZE
	var material := StandardMaterial3D.new()
	material.albedo_color = FLOOR
	floor_mesh.material = material
	var ground := MeshInstance3D.new()
	ground.name = "ForestFloor"
	ground.mesh = floor_mesh
	ground.position.y = FLOOR_Y
	add_child(ground)


func _rail_cells(rules: Rules) -> Dictionary:
	var out := {}
	for line: Array in rules.rails:
		for cell: Vector2i in line:
			out[cell] = true
	return out


## A tree here would stand in front of a city tile, because the camera looks north.
func _hides_city(rules: Rules, cell: Vector2i) -> bool:
	for dx in [-1, 0, 1]:
		var behind: Vector2i = cell + Vector2i(dx, -1)
		if rules.in_bounds(behind) and rules.types[rules.index_of(behind)] != Rules.Tile.FOREST:
			return true
	return false


func _scatter(table: Array, centre: Vector2, rng: RandomNumberGenerator, count: int, spread: float) -> void:
	for k in count:
		var entry: Array = _pick(table, rng)
		var at := centre + Vector2(rng.randf_range(-spread, spread), rng.randf_range(-spread, spread))
		var height: float = float(entry[1]) * rng.randf_range(0.85, 1.2)
		var turn := Basis(Vector3.UP, rng.randf() * TAU)
		var fit := height / _model_height(entry[0])
		var place := Transform3D(turn.scaled(Vector3.ONE * fit), Vector3(at.x, FLOOR_Y, at.y))
		if not _batches.has(entry[0]):
			_batches[entry[0]] = []
		(_batches[entry[0]] as Array).append(place)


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


func _model_height(key: String) -> float:
	if not _heights.has(key):
		var model := StageViewport.load_model(MODELS % key)
		var parts: Array = []
		_collect_meshes(model, Transform3D.IDENTITY, parts)
		var box := AABB()
		for part: Array in parts:
			var piece: AABB = (part[1] as Transform3D) * (part[0] as Mesh).get_aabb()
			box = piece if box.size == Vector3.ZERO else box.merge(piece)
		model.free()
		_heights[key] = maxf(box.end.y, 0.01)
	return _heights[key]


func _commit() -> void:
	for key: String in _batches:
		var places: Array = _batches[key]
		var model := StageViewport.load_model(MODELS % key)
		var parts: Array = []
		_collect_meshes(model, Transform3D.IDENTITY, parts)
		for part: Array in parts:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = part[0]
			batch.instance_count = places.size()
			for k in places.size():
				batch.set_instance_transform(k, (places[k] as Transform3D) * (part[1] as Transform3D))
			var holder := MultiMeshInstance3D.new()
			holder.multimesh = batch
			# Only the tall trees throw a shadow worth its cost.
			if not _is_tall(key):
				holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(holder)
		model.free()


func _is_tall(key: String) -> bool:
	for entry: Array in TALL:
		if entry[0] == key:
			return true
	return false


func _collect_meshes(node: Node, parent: Transform3D, out: Array) -> void:
	var here := parent
	if node is Node3D:
		here = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append([(node as MeshInstance3D).mesh, here])
	for child in node.get_children():
		_collect_meshes(child, here, out)
