## The largest Traffic conductor map as the plan the city's forest builder reads: which cells of road
## network, rail and junction stay clear. The forest is laid out once for that largest map, so a road
## that grows later runs through a gap already waiting for it.
extends RefCounted

const CityRules = preload("res://minigames/plant_city/plant_city_rules.gd")
const Rules = preload("res://minigames/traffic/traffic_rules.gd")
const Config = preload("res://minigames/traffic/traffic_config.gd")

## Cells of road kept past the outer crossroads, the same reach as the stage's road tiles.
const PAD := 9
## Cells around a crossroad kept open for its pavements.
const JUNCTION_CLEAR := 2
## Cells around each signal post, relative to the crossroad. The posts stand on opposite corners.
const POST_CLEAR: Array[Vector2i] = [Vector2i(-2, -1), Vector2i(1, 3)]

var cols := 0
var rows := 0
var round_seed := 0
var types := PackedInt32Array()
var rails: Array = []
var exits: Array = []


## [param with_tracks] keeps the columns clear where tracks would run, for levels that have trains.
func _init(land_seed: int, with_tracks: bool) -> void:
	round_seed = land_seed
	var last: Vector2i = Config.LAYOUTS[Config.LAYOUTS.size() - 1]
	var step := Rules.SPACING_TILES
	cols = (last.x - 1) * step + PAD * 2 + 1
	rows = (last.y - 1) * step + PAD * 2 + 1
	types.resize(cols * rows)
	types.fill(CityRules.Tile.FOREST)
	for row in last.y:
		var line: Array[Vector2i] = []
		for x in cols:
			line.append(Vector2i(x, PAD + row * step))
		rails.append(line)
	for col in last.x:
		var line: Array[Vector2i] = []
		for y in rows:
			line.append(Vector2i(PAD + col * step, y))
		rails.append(line)
	# Tracks run north to south halfway between crossroads, covering two cells.
	if with_tracks:
		for col in last.x:
			for offset: int in [step / 2, step / 2 + 1]:
				var line: Array[Vector2i] = []
				for y in rows:
					line.append(Vector2i(PAD + col * step + offset, y))
				rails.append(line)
	for line: Array in rails:
		for cell: Vector2i in line:
			_clear(cell)
	for col in last.x:
		for row in last.y:
			var centre := Vector2i(PAD + col * step, PAD + row * step)
			for y in range(-JUNCTION_CLEAR, JUNCTION_CLEAR + 1):
				for x in range(-JUNCTION_CLEAR, JUNCTION_CLEAR + 1):
					_clear(centre + Vector2i(x, y))
			for post: Vector2i in POST_CLEAR:
				for y in range(-1, 2):
					for x in range(-1, 2):
						_clear(centre + post + Vector2i(x, y))


func tile_count() -> int:
	return types.size()


func cell_of(index: int) -> Vector2i:
	return Vector2i(index % cols, index / cols)


func index_of(cell: Vector2i) -> int:
	return cell.y * cols + cell.x


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < cols and cell.y < rows


## Where the forest's own origin belongs, in stage metres: its grid is centred on its origin, and
## cell (PAD, PAD) is the first crossroad, which the stage keeps at its origin.
func forest_origin() -> Vector3:
	var half := Vector2(float(cols - 1), float(rows - 1)) * 0.5
	return Vector3(half.x - float(PAD), 0.0, half.y - float(PAD)) * Rules.TILE


func _clear(cell: Vector2i) -> void:
	if in_bounds(cell):
		types[index_of(cell)] = CityRules.Tile.FOREST + 1
