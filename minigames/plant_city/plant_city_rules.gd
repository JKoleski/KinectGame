## The rules of Plant the city: the generated city with its outline and rail lines, its districts, the limited stock of trees and
## solar panels, the undos, the heat, the heat waves, the round end and the stars.
## Scene-free, so tests/test_plant_city.gd drives it directly.
class_name PlantCityRules
extends RefCounted

enum Tile { ROOF, LOT, STREET, RAIL, CROSSING, FOREST }
enum Item { NONE, TREE, SOLAR }
enum Zone { SUBURBS, DOWNTOWN, INDUSTRY }
enum Wave { IDLE, WARNING, ACTIVE }

const EASY := 0
const NORMAL := 1
const HARD := 2

## A tile at or below this heat counts as cool.
const COOL_AT := 0.4
const PLANTED_HEAT := 0.15
## Shade from nearby trees cools an open tile down to here, never below.
const SHADE_FLOOR := 0.25
## Starting heat per zone, before the lot discount and the per-tile jitter. All sit above COOL_AT.
const ZONE_HEAT: Array[float] = [0.74, 0.8, 0.88]
const LOT_DISCOUNT := 0.05
const HEAT_JITTER := 0.05
## Chance that a tile on a street is open ground rather than a building, per zone.
const ZONE_LOTS: Array[float] = [0.3, 0.16, 0.26]
## Chance of the larger roof, per zone. Sizes run from ZONE_MIN_SIZE up by one.
const ZONE_LARGE: Array[float] = [0.3, 0.4, 0.5]
const ZONE_MIN_SIZE: Array[int] = [1, 2, 2]
## Each street segment between crossings is removed with this chance, for varied blocks.
const SEGMENT_REMOVAL := 0.25
## How many times the generator may start a city again when one comes out invalid.
const MAX_ATTEMPTS := 40
## Cells a rail line runs past the grid, so a train comes from beyond the edge of the view.
const RAIL_OUT := 12
## A rail line must run this many cells with the city on both sides of it.
const MIN_RAIL_INSIDE_CITY := 3
const EXIT_WAYS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const MIN_EXITS := 2
const MAX_EXITS := 5

## In difficulty order. A time_limit or par of 0 means none. city_share is how much of the grid
## the city covers. cool_goal and power_goal are each district's share of its tiles to cool and of
## its roof output to install. spare is the stock on top of what the generator's own plan needs.
const TUNING: Array[Dictionary] = [
	{"cols": 10, "rows": 7, "city_share": 0.75, "districts": 3, "rails": 1, "cool_goal": 0.55, "power_goal": 0.35,
		"spare": 0.5, "undos": 5, "time_limit": 0.0, "par": 0.0, "cool_power": 0.46, "cool_radius": 2.25, "heat_waves": false},
	{"cols": 12, "rows": 8, "city_share": 0.75, "districts": 3, "rails": 2, "cool_goal": 0.65, "power_goal": 0.45,
		"spare": 0.15, "undos": 3, "time_limit": 240.0, "par": 150.0, "cool_power": 0.37, "cool_radius": 2.25, "heat_waves": false},
	{"cols": 14, "rows": 8, "city_share": 0.78, "districts": 4, "rails": 2, "cool_goal": 0.7, "power_goal": 0.5,
		"spare": 0.05, "undos": 2, "time_limit": 210.0, "par": 150.0, "cool_power": 0.33, "cool_radius": 2.25, "heat_waves": true},
]

const WAVE_FIRST := 30.0
const WAVE_INTERVAL := 35.0
const WAVE_WARNING := 6.0
const WAVE_DURATION := 12.0
const WAVE_WARM_RATE := 0.03
## Chebyshev radius, so a wave covers up to 3x3 tiles.
const WAVE_RADIUS := 1

var difficulty: int = NORMAL
var round_seed: int = 0
var cols: int = 0
var rows: int = 0
var tuning: Dictionary = {}
var types := PackedInt32Array()
## Roof size per tile, which is also the panel output there. 0 off a roof.
var sizes := PackedInt32Array()
## District per tile, -1 where nothing counts: streets, rails and forest.
var districts := PackedInt32Array()
## Each rail line as its cells in order, running off the grid at both ends.
var rails: Array = []
## Roads leading out of the city past the edge of the map, each an Array of Vector2i cells. Their
## cells stay forest in types, so the rules and the camera's framing never count them.
var exits: Array = []
var _exit_cells: Dictionary = {}
## A random number per tile, so the stage picks the same models for the same seed.
var variants := PackedInt32Array()
var zones := PackedInt32Array()
var heat := PackedFloat64Array()
var base_heat := PackedFloat64Array()
## Item per tile.
var placed := PackedInt32Array()
var cool_goals := PackedInt32Array()
var power_goals := PackedInt32Array()
var trees_left: int = 0
var panels_left: int = 0
var undos_left: int = 0
var elapsed: float = 0.0
var finished: bool = false
var reached: bool = false

var wave_state: int = Wave.IDLE
var wave_centre := Vector2i(-1, -1)
var wave_time_left: float = 0.0
var wave_index: int = 0
## Tile indexes in the order they were placed, for undo.
var _history: Array[int] = []
## Extra heat on tiles under the wave. It clears when the wave ends, so a wave
## can delay a finish but can never make a city unwinnable.
var _wave_heat := PackedFloat64Array()
var _next_wave_at: float = WAVE_FIRST
var _wave_rng := RandomNumberGenerator.new()


static func tuning_for(level: int) -> Dictionary:
	return TUNING[clampi(level, EASY, HARD)]


## What a tile takes: panels on a roof, trees on open ground, nothing on a street.
static func item_for(tile: int) -> int:
	match tile:
		Tile.ROOF:
			return Item.SOLAR
		Tile.LOT:
			return Item.TREE
	return Item.NONE


## Cooling a tree gives a tile at `distance` tiles. 0 beyond the radius.
static func cooling_at(distance: float, power: float, radius: float) -> float:
	if distance <= 0.0 or distance > radius + 0.001:
		return 0.0
	return power * (1.0 - distance / (radius + 1.0))


## Builds a city from a seed. Same seed and settings, same city, on every platform.
## Returns {"cols", "rows", "types", "sizes", "districts", "variants", "zones", "heat", "rails",
## "exits", "cool_goals", "power_goals"}.
static func generate(city_seed: int, settings: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = city_seed
	var layout := {}
	for attempt in MAX_ATTEMPTS:
		layout = _build_city(rng, settings)
		if is_valid_layout(layout):
			break
	return layout


static func _build_city(rng: RandomNumberGenerator, settings: Dictionary) -> Dictionary:
	var width: int = settings.cols
	var height: int = settings.rows
	var wanted: int = settings.districts
	var kinds := _city_outline(rng, width, height, settings.city_share)
	_carve_streets(kinds, rng, width, height, wanted)
	var lines: Array = []
	for k in int(settings.rails):
		var line := _lay_rail(kinds, rng, width, height)
		if not line.is_empty():
			lines.append(line)
	var exits := _lay_exits(kinds, lines, rng, width, height)
	var blocks := _blocks(kinds, width, height)
	var owner := PackedInt32Array()
	owner.resize(kinds.size())
	owner.fill(-1)
	var zone_of := PackedInt32Array()
	if blocks.size() >= wanted:
		var assigned := _assign_districts(rng, blocks, wanted, width, height)
		owner = assigned.owner
		zone_of = assigned.zones

	var tall := PackedInt32Array()
	tall.resize(kinds.size())
	var start := PackedFloat64Array()
	start.resize(kinds.size())
	var rolls := PackedInt32Array()
	rolls.resize(kinds.size())
	for i in kinds.size():
		rolls[i] = rng.randi_range(0, 65535)
		if owner[i] < 0:
			continue
		var zone: int = zone_of[owner[i]]
		var fronts_street := _touches_street(kinds, width, height, i)
		kinds[i] = Tile.ROOF if fronts_street and rng.randf() >= ZONE_LOTS[zone] else Tile.LOT
	_ensure_mix(kinds, owner, zone_of.size(), rng)
	for i in kinds.size():
		if owner[i] < 0:
			continue
		var zone: int = zone_of[owner[i]]
		var jitter := rng.randf_range(-HEAT_JITTER, HEAT_JITTER)
		var lot := LOT_DISCOUNT if kinds[i] == Tile.LOT else 0.0
		start[i] = snappedf(ZONE_HEAT[zone] - lot + jitter, 0.01)
		if kinds[i] == Tile.ROOF:
			var large := rng.randf() < ZONE_LARGE[zone]
			var size: int = ZONE_MIN_SIZE[zone] + (1 if large else 0)
			# The tallest towers only stand where they hide no tile the player needs.
			if zone == Zone.DOWNTOWN and size == 3 and i >= width and owner[i - width] >= 0:
				size = 2
			tall[i] = size

	var result := {"cols": width, "rows": height, "types": kinds, "sizes": tall, "districts": owner,
		"variants": rolls, "zones": zone_of, "heat": start, "rails": lines, "exits": exits, "cool_goals": PackedInt32Array(),
		"power_goals": PackedInt32Array()}
	var goals := _district_goals(result, settings)
	result.cool_goals = goals.cool
	result.power_goals = goals.power
	return result


## Roads out of the city. Every street that ends at the city limits carries on, and a junction adds
## another when a city would otherwise have too few. Parallel roads keep a cell of forest between them.
static func _lay_exits(kinds: PackedInt32Array, lines: Array, rng: RandomNumberGenerator, width: int, height: int) -> Array:
	var rail_cells := {}
	for line: Array in lines:
		for cell: Vector2i in line:
			rail_cells[cell] = true
	var ends: Array = []
	var junctions: Array = []
	for i in kinds.size():
		if kinds[i] != Tile.STREET:
			continue
		var from := Vector2i(i % width, i / width)
		var joins: Array[Vector2i] = []
		for way: Vector2i in EXIT_WAYS:
			var next := from + way
			if next.x >= 0 and next.y >= 0 and next.x < width and next.y < height and _is_road(kinds[next.y * width + next.x]):
				joins.append(way)
		for way: Vector2i in EXIT_WAYS:
			var route := _exit_route(from, way, kinds, rail_cells, width, height)
			if route.is_empty():
				continue
			if joins.size() == 1 and joins[0] == -way:
				ends.append(route)
			else:
				junctions.append(route)
	_shuffle(ends, rng)
	_shuffle(junctions, rng)
	var chosen: Array = []
	for route: Array in ends:
		if chosen.size() < MAX_EXITS and _keeps_apart(route, chosen):
			chosen.append(route)
	var wanted := rng.randi_range(MIN_EXITS, MIN_EXITS + 1)
	for route: Array in junctions:
		if chosen.size() < wanted and _keeps_apart(route, chosen):
			chosen.append(route)
	return chosen


## Straight out from a street, over forest only, then RAIL_OUT cells past the grid. Empty if blocked.
static func _exit_route(from: Vector2i, way: Vector2i, kinds: PackedInt32Array, rail_cells: Dictionary, width: int, height: int) -> Array:
	var route: Array = []
	var cell := from + way
	var past := 0
	while past < RAIL_OUT:
		var inside := cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height
		if rail_cells.has(cell) or (inside and kinds[cell.y * width + cell.x] != Tile.FOREST):
			return []
		if not inside:
			past += 1
		route.append(cell)
		cell += way
	return route


static func _keeps_apart(route: Array, chosen: Array) -> bool:
	var taken := {}
	for other: Array in chosen:
		for cell: Vector2i in other:
			taken[cell] = true
	for cell: Vector2i in route:
		for way: Vector2i in EXIT_WAYS:
			if taken.has(cell + way) or taken.has(cell):
				return false
	return true


static func _shuffle(items: Array, rng: RandomNumberGenerator) -> void:
	for k in range(items.size() - 1, 0, -1):
		var other := rng.randi_range(0, k)
		var swap: Variant = items[k]
		items[k] = items[other]
		items[other] = swap


## The generator's own winning plan: {"trees": [tiles], "panels": [tiles]}. The round's stock is
## built from it, so a generated city can always be won. Panels meet each power goal first, then
## trees go where they cool the most. A roof no tree can reach gets a panel of its own.
static func solve(layout: Dictionary, settings: Dictionary) -> Dictionary:
	var kinds: PackedInt32Array = layout.types
	var owner: PackedInt32Array = layout.districts
	var size_of: PackedInt32Array = layout.sizes
	var start: PackedFloat64Array = layout.heat
	var power_goal: PackedInt32Array = layout.power_goals
	var cool_goal: PackedInt32Array = layout.cool_goals
	var count := power_goal.size()
	var taken := PackedByteArray()
	taken.resize(kinds.size())
	var panels: Array[int] = []
	for d in count:
		var roofs: Array[int] = []
		for i in kinds.size():
			if owner[i] == d and kinds[i] == Tile.ROOF:
				roofs.append(i)
		roofs.sort_custom(func(a: int, b: int) -> bool:
			return size_of[a] > size_of[b] if size_of[a] != size_of[b] else a < b)
		var output := 0
		for tile in roofs:
			if output >= power_goal[d]:
				break
			output += size_of[tile]
			panels.append(tile)
			taken[tile] = 1

	var width: int = layout.cols
	var height: int = layout.rows
	var power: float = settings.cool_power
	var radius: float = settings.cool_radius
	var reach := ceili(radius)
	var shade := PackedFloat64Array()
	shade.resize(kinds.size())
	var trees: Array[int] = []
	var reaches := {}
	while true:
		var cool := PackedInt32Array()
		cool.resize(count)
		for i in kinds.size():
			if owner[i] >= 0 and _plan_cool(i, start, shade, taken):
				cool[owner[i]] += 1
		var best := -1
		var best_score := 0.0
		for i in kinds.size():
			if kinds[i] != Tile.LOT or taken[i] == 1:
				continue
			var score := 0.0
			if cool[owner[i]] < cool_goal[owner[i]] and not _plan_cool(i, start, shade, taken):
				score += 1.0
			for near: Vector3i in _reach_cached(i, kinds, width, height, reach, reaches):
				var tile := near.x
				if owner[tile] < 0 or cool[owner[tile]] >= cool_goal[owner[tile]] or _plan_cool(tile, start, shade, taken):
					continue
				var amount := cooling_at(Vector2(near.y, near.z).length(), power, radius)
				var after := _shaded(start[tile], shade[tile] + amount)
				score += 1.0 if after <= COOL_AT + 0.0001 else _shaded(start[tile], shade[tile]) - after
			if score > best_score:
				best_score = score
				best = i
		if best < 0:
			var roof := _hot_roof(kinds, owner, cool, cool_goal, start, shade, taken)
			if roof < 0:
				break
			taken[roof] = 1
			panels.append(roof)
			continue
		taken[best] = 1
		trees.append(best)
		for near: Vector3i in _reach_cached(best, kinds, width, height, reach, reaches):
			shade[near.x] += cooling_at(Vector2(near.y, near.z).length(), power, radius)
	return {"trees": trees, "panels": panels}


## The layout checks the generator promises. Tests run it over many seeds.
static func is_valid_layout(layout: Dictionary) -> bool:
	var width: int = layout.cols
	var height: int = layout.rows
	var kinds: PackedInt32Array = layout.types
	var start: PackedFloat64Array = layout.heat
	var owner: PackedInt32Array = layout.districts
	var zone_of: PackedInt32Array = layout.zones
	if kinds.size() != width * height or start.size() != kinds.size() or owner.size() != kinds.size():
		return false
	if zone_of.is_empty() or (layout.rails as Array).is_empty() or _outline_is_rectangle(kinds, width):
		return false
	if (layout.exits as Array).size() < MIN_EXITS:
		return false
	var roofs := PackedInt32Array()
	roofs.resize(zone_of.size())
	var lots := PackedInt32Array()
	lots.resize(zone_of.size())
	var roads := 0
	for i in kinds.size():
		var counted := kinds[i] == Tile.ROOF or kinds[i] == Tile.LOT
		if not counted:
			if _is_road(kinds[i]):
				roads += 1
			if owner[i] != -1:
				return false
			continue
		if owner[i] < 0 or owner[i] >= zone_of.size():
			return false
		if start[i] <= COOL_AT or start[i] > 1.0:
			return false
		if kinds[i] == Tile.ROOF:
			if layout.sizes[i] < 1 or layout.sizes[i] > 3:
				return false
			roofs[owner[i]] += 1
		else:
			lots[owner[i]] += 1
	if roads == 0:
		return false
	for d in zone_of.size():
		if roofs[d] == 0 or lots[d] == 0:
			return false
	for zone: int in [Zone.SUBURBS, Zone.DOWNTOWN, Zone.INDUSTRY]:
		if not zone in zone_of:
			return false
	return _connected_streets(kinds, width, height) == roads and _every_block_has_a_road(kinds, width, height)


## A rail line can cut a piece off from the streets. No piece of the city may end up with no road.
static func _every_block_has_a_road(kinds: PackedInt32Array, width: int, height: int) -> bool:
	var seen := {}
	for i in kinds.size():
		if (kinds[i] != Tile.ROOF and kinds[i] != Tile.LOT) or seen.has(i):
			continue
		var has_road := false
		seen[i] = true
		var queue: Array[int] = [i]
		while not queue.is_empty():
			var tile: int = queue.pop_back()
			has_road = has_road or _touches_street(kinds, width, height, tile)
			for next in _orthogonal(width, height, tile):
				if (kinds[next] == Tile.ROOF or kinds[next] == Tile.LOT) and not seen.has(next):
					seen[next] = true
					queue.append(next)
		if not has_road:
			return false
	return true


static func stars_for(won: bool, seconds: float, balance_share: float, settings: Dictionary) -> int:
	if won:
		var par: float = settings.par
		return 3 if par <= 0.0 or seconds <= par else 2
	return 2 if balance_share + 0.0001 >= 0.75 else 1


func _init(level: int = NORMAL, city_seed: int = 0) -> void:
	new_round(level, city_seed)


func new_round(level: int, city_seed: int) -> void:
	difficulty = clampi(level, EASY, HARD)
	round_seed = city_seed
	tuning = tuning_for(difficulty)
	var layout := generate(city_seed, tuning)
	var plan := solve(layout, tuning)
	cols = layout.cols
	rows = layout.rows
	types = layout.types
	sizes = layout.sizes
	districts = layout.districts
	variants = layout.variants
	zones = layout.zones
	rails = layout.rails
	exits = layout.exits
	_exit_cells.clear()
	for line: Array in exits:
		for cell: Vector2i in line:
			_exit_cells[cell] = true
	base_heat = layout.heat
	cool_goals = layout.cool_goals
	power_goals = layout.power_goals
	placed = PackedInt32Array()
	placed.resize(types.size())
	_wave_heat = PackedFloat64Array()
	_wave_heat.resize(types.size())
	var spare: float = 1.0 + float(tuning.spare)
	trees_left = ceili((plan.trees as Array).size() * spare)
	panels_left = ceili((plan.panels as Array).size() * spare)
	undos_left = tuning.undos
	_history.clear()
	elapsed = 0.0
	finished = false
	reached = false
	wave_state = Wave.IDLE
	wave_centre = Vector2i(-1, -1)
	wave_time_left = 0.0
	wave_index = 0
	_next_wave_at = WAVE_FIRST
	_wave_rng.seed = city_seed ^ 0x5EED
	_refresh_heat()


func tile_count() -> int:
	return types.size()


func index_of(cell: Vector2i) -> int:
	return cell.y * cols + cell.x


func cell_of(index: int) -> Vector2i:
	return Vector2i(index % cols, index / cols)


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < cols and cell.y < rows


func item_at(index: int) -> int:
	return item_for(types[index])


func is_placed(index: int) -> bool:
	return placed[index] != Item.NONE


func is_cool(index: int) -> bool:
	return districts[index] >= 0 and heat[index] <= COOL_AT + 0.0001


func stock_of(item: int) -> int:
	match item:
		Item.TREE:
			return trees_left
		Item.SOLAR:
			return panels_left
	return 0


## True when the tile could take its item if the stock had one.
func is_open(index: int) -> bool:
	return not finished and index >= 0 and index < types.size() and districts[index] >= 0 \
		and not is_placed(index)


func can_place(index: int) -> bool:
	return is_open(index) and stock_of(item_at(index)) > 0


## True while any tile can still take an item from the stock.
func can_place_any() -> bool:
	for i in types.size():
		if can_place(i):
			return true
	return false


func can_undo() -> bool:
	return not finished and undos_left > 0 and not _history.is_empty()


func placed_count() -> int:
	return _history.size()


func cool_fraction() -> float:
	var open := 0
	var cool := 0
	for i in types.size():
		if districts[i] < 0:
			continue
		open += 1
		if is_cool(i):
			cool += 1
	return float(cool) / float(maxi(open, 1))


func is_exit(cell: Vector2i) -> bool:
	return _exit_cells.has(cell)


## The cells the city covers: its districts, streets and the rails inside them. In grid cells.
func city_bounds() -> Rect2i:
	var box := Rect2i()
	for i in types.size():
		if districts[i] < 0 and not _is_road(types[i]):
			continue
		var cell := Rect2i(cell_of(i), Vector2i.ONE)
		box = cell if not box.has_area() else box.merge(cell)
	return box


func has_timer() -> bool:
	return float(tuning.time_limit) > 0.0


func time_left() -> float:
	return maxf(0.0, float(tuning.time_limit) - elapsed) if has_timer() else INF


#region Districts

func district_count() -> int:
	return zones.size()


func district_cool(district: int) -> int:
	var count := 0
	for i in types.size():
		if districts[i] == district and is_cool(i):
			count += 1
	return count


func district_power(district: int) -> int:
	var output := 0
	for i in types.size():
		if districts[i] == district and placed[i] == Item.SOLAR:
			output += sizes[i]
	return output


func district_done(district: int) -> bool:
	return district_cool(district) >= cool_goals[district] and district_power(district) >= power_goals[district]


## How close a district is to both its goals, from 0 to 1. Going past a goal earns nothing.
func district_progress(district: int) -> float:
	var cool := float(district_cool(district)) / float(maxi(cool_goals[district], 1))
	var power := float(district_power(district)) / float(maxi(power_goals[district], 1))
	return (minf(cool, 1.0) + minf(power, 1.0)) * 0.5


## The whole city's happiness from 0 to 1, each district counting the same. Full only when every
## district has met both goals, which is what wins the round.
func happiness() -> float:
	var total := 0.0
	for d in zones.size():
		total += district_progress(d)
	return total / float(maxi(zones.size(), 1))


## The weakest district's progress: the city is only as balanced as its worst part.
func balance() -> float:
	var lowest := 1.0
	for d in zones.size():
		lowest = minf(lowest, district_progress(d))
	return lowest


## The middle of a district in tile coordinates.
func district_centre(district: int) -> Vector2:
	var total := Vector2.ZERO
	var count := 0
	for i in types.size():
		if districts[i] == district:
			total += Vector2(cell_of(i))
			count += 1
	return total / float(maxi(count, 1))

#endregion


func stars() -> int:
	return stars_for(reached, elapsed, balance(), tuning)


## Uses one item from the stock on a tile. Returns {"placed": false} when it can't take it.
## Otherwise {"placed", "item", "cooled": tiles whose heat dropped, "done": districts this finished,
## "reached": whether every district is now done}.
func place(index: int) -> Dictionary:
	if not can_place(index):
		return {"placed": false}
	var item := item_at(index)
	var before := heat.duplicate()
	var done_before := _done_districts()
	placed[index] = item
	_history.append(index)
	if item == Item.TREE:
		trees_left -= 1
	else:
		panels_left -= 1
	_refresh_heat()
	var cooled: Array[int] = []
	for i in types.size():
		if heat[i] < before[i] - 0.0001:
			cooled.append(i)
	var done: Array[int] = []
	for d: int in _done_districts():
		if not d in done_before:
			done.append(d)
	_settle()
	return {"placed": true, "item": item, "cooled": cooled, "done": done, "reached": reached}


## Takes the last item back into the stock, for one undo. Returns {"undone": false} when none is
## left. Otherwise {"undone", "index", "item"}.
func undo() -> Dictionary:
	if not can_undo():
		return {"undone": false}
	var index: int = _history.pop_back()
	var item: int = placed[index]
	placed[index] = Item.NONE
	undos_left -= 1
	if item == Item.TREE:
		trees_left += 1
	else:
		panels_left += 1
	_refresh_heat()
	return {"undone": true, "index": index, "item": item}


## The player ends the round with what stands. A wave's extra heat does not count against them.
func finish() -> void:
	if finished:
		return
	_wave_heat.fill(0.0)
	wave_state = Wave.IDLE
	_refresh_heat()
	reached = _all_done()
	finished = true


## The tiles a tree on [param index] would turn cool. For the hover preview.
func would_cool(index: int) -> Array[int]:
	var out: Array[int] = []
	if not is_open(index) or item_at(index) != Item.TREE:
		return out
	var power: float = tuning.cool_power
	var radius: float = tuning.cool_radius
	for near: Vector3i in _reach_cells(index, types, cols, rows, ceili(radius)):
		var tile := near.x
		if districts[tile] < 0 or is_placed(tile) or is_cool(tile):
			continue
		var amount := cooling_at(Vector2(near.y, near.z).length(), power, radius)
		if amount > 0.0 and maxf(SHADE_FLOOR, heat[tile] - amount) <= COOL_AT + 0.0001:
			out.append(tile)
	return out


## Moves the round clock on. Returns events in order, each {"type": StringName, ...}:
## &"wave_warning" and &"wave_start" carry "centre", &"wave_end", &"time_up".
func advance(delta: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if finished or delta <= 0.0:
		return events
	elapsed += delta
	if tuning.heat_waves:
		_advance_wave(delta, events)
	if not finished and has_timer() and elapsed >= float(tuning.time_limit):
		finished = true
		events.append({"type": &"time_up"})
	return events


func is_in_wave(index: int) -> bool:
	if wave_state == Wave.IDLE:
		return false
	var cell := cell_of(index)
	return absi(cell.x - wave_centre.x) <= WAVE_RADIUS and absi(cell.y - wave_centre.y) <= WAVE_RADIUS


## Heat follows from what stands now, which is what makes an undo exact.
func _refresh_heat() -> void:
	var shade := PackedFloat64Array()
	shade.resize(types.size())
	var power: float = tuning.cool_power
	var radius: float = tuning.cool_radius
	var reach := ceili(radius)
	for i in types.size():
		if placed[i] != Item.TREE:
			continue
		for near: Vector3i in _reach_cells(i, types, cols, rows, reach):
			shade[near.x] += cooling_at(Vector2(near.y, near.z).length(), power, radius)
	heat = PackedFloat64Array()
	heat.resize(types.size())
	for i in types.size():
		if districts[i] < 0:
			continue
		if placed[i] != Item.NONE:
			heat[i] = minf(base_heat[i], PLANTED_HEAT)
		else:
			heat[i] = minf(base_heat[i], _shaded(base_heat[i], shade[i]) + _wave_heat[i])


func _done_districts() -> Array[int]:
	var out: Array[int] = []
	for d in zones.size():
		if district_done(d):
			out.append(d)
	return out


func _all_done() -> bool:
	return _done_districts().size() == zones.size()


## Ends the round when every district is done, or when nothing is left to place or undo. An active
## wave holds the end back, because its heat clears when it passes.
func _settle() -> void:
	if finished:
		return
	if _all_done():
		finished = true
		reached = true
	elif not can_place_any() and not can_undo() and wave_state != Wave.ACTIVE:
		finished = true


func _advance_wave(delta: float, events: Array[Dictionary]) -> void:
	match wave_state:
		Wave.IDLE:
			if elapsed >= _next_wave_at:
				var untreated: Array[int] = []
				for i in types.size():
					if districts[i] >= 0 and not is_placed(i):
						untreated.append(i)
				_next_wave_at += WAVE_INTERVAL
				if untreated.is_empty():
					return
				wave_centre = cell_of(untreated[_wave_rng.randi_range(0, untreated.size() - 1)])
				wave_state = Wave.WARNING
				wave_time_left = WAVE_WARNING
				wave_index += 1
				events.append({"type": &"wave_warning", "centre": wave_centre})
		Wave.WARNING:
			wave_time_left -= delta
			if wave_time_left <= 0.0:
				wave_state = Wave.ACTIVE
				wave_time_left = WAVE_DURATION
				events.append({"type": &"wave_start", "centre": wave_centre})
		Wave.ACTIVE:
			var step := minf(delta, wave_time_left)
			for i in types.size():
				if is_in_wave(i) and districts[i] >= 0 and not is_placed(i):
					_wave_heat[i] += WAVE_WARM_RATE * step
			_refresh_heat()
			wave_time_left -= delta
			if wave_time_left <= 0.0:
				wave_state = Wave.IDLE
				_wave_heat.fill(0.0)
				_refresh_heat()
				events.append({"type": &"wave_end", "centre": wave_centre})
				_settle()


static func _shaded(start: float, shade: float) -> float:
	return minf(start, maxf(SHADE_FLOOR, start - shade))


## A hot roof in a district still short of its cool goal, or -1.
static func _hot_roof(kinds: PackedInt32Array, owner: PackedInt32Array, cool: PackedInt32Array, cool_goal: PackedInt32Array,
		start: PackedFloat64Array, shade: PackedFloat64Array, taken: PackedByteArray) -> int:
	for i in kinds.size():
		if kinds[i] == Tile.ROOF and cool[owner[i]] < cool_goal[owner[i]] and not _plan_cool(i, start, shade, taken):
			return i
	return -1


static func _plan_cool(tile: int, start: PackedFloat64Array, shade: PackedFloat64Array, taken: PackedByteArray) -> bool:
	return taken[tile] == 1 or _shaded(start[tile], shade[tile]) <= COOL_AT + 0.0001


## Tiles within [param reach] of [param index] that a tree there can shade, itself excluded, as
## (tile, dx, dy). A rail line between the two stops the shade. A street does not.
static func _reach_cells(index: int, kinds: PackedInt32Array, width: int, height: int, reach: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var x := index % width
	var y := index / width
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			if dx == 0 and dy == 0:
				continue
			var nx := x + dx
			var ny := y + dy
			if nx >= 0 and ny >= 0 and nx < width and ny < height and not _rail_between(kinds, width, x, y, dx, dy):
				out.append(Vector3i(ny * width + nx, dx, dy))
	return out


static func _reach_cached(index: int, kinds: PackedInt32Array, width: int, height: int, reach: int, cache: Dictionary) -> Array:
	if not cache.has(index):
		cache[index] = _reach_cells(index, kinds, width, height, reach)
	return cache[index]


## True when the straight line from a tile to the one at (dx, dy) passes over a rail on the way.
static func _rail_between(kinds: PackedInt32Array, width: int, x: int, y: int, dx: int, dy: int) -> bool:
	var steps := maxi(absi(dx), absi(dy)) * 4
	for k in range(1, steps):
		var t := float(k) / float(steps)
		var cell_x := roundi(x + dx * t)
		var cell_y := roundi(y + dy * t)
		if (cell_x == x and cell_y == y) or (cell_x == x + dx and cell_y == y + dy):
			continue
		var kind := kinds[cell_y * width + cell_x]
		if kind == Tile.RAIL or kind == Tile.CROSSING:
			return true
	return false


static func _is_road(kind: int) -> bool:
	return kind == Tile.STREET or kind == Tile.CROSSING


## An irregular outline: a core with rectangles added until the city covers its share of the grid,
## then loose ends trimmed and enclosed gaps filled. Returns kinds with LOT inside and FOREST outside.
static func _city_outline(rng: RandomNumberGenerator, width: int, height: int, share: float) -> PackedInt32Array:
	var kinds := PackedInt32Array()
	kinds.resize(width * height)
	kinds.fill(Tile.FOREST)
	var core := Vector2i(rng.randi_range(width * 2 / 5, width * 3 / 5), rng.randi_range(height * 2 / 5, height * 3 / 5))
	var corner := (Vector2i(width, height) - core) / 2 + Vector2i(rng.randi_range(-1, 1), rng.randi_range(-1, 1))
	_fill_rect(kinds, width, height, Rect2i(corner, core))
	var target := ceili(float(width * height) * share)
	var guard := 0
	while _count_city(kinds) < target and guard < 200:
		guard += 1
		var size := Vector2i(rng.randi_range(2, maxi(3, width / 2)), rng.randi_range(2, maxi(3, height / 2)))
		var at := Vector2i(rng.randi_range(0, width - size.x), rng.randi_range(0, height - size.y))
		var rect := Rect2i(at, size)
		if _rect_touches_city(kinds, width, height, rect):
			_fill_rect(kinds, width, height, rect)
	_trim_outline(kinds, width, height)
	return kinds


static func _fill_rect(kinds: PackedInt32Array, width: int, height: int, rect: Rect2i) -> void:
	for y in range(maxi(rect.position.y, 0), mini(rect.end.y, height)):
		for x in range(maxi(rect.position.x, 0), mini(rect.end.x, width)):
			kinds[y * width + x] = Tile.LOT


static func _count_city(kinds: PackedInt32Array) -> int:
	var count := 0
	for kind in kinds:
		if kind != Tile.FOREST:
			count += 1
	return count


static func _rect_touches_city(kinds: PackedInt32Array, width: int, height: int, rect: Rect2i) -> bool:
	for y in range(maxi(rect.position.y, 0), mini(rect.end.y, height)):
		for x in range(maxi(rect.position.x, 0), mini(rect.end.x, width)):
			if kinds[y * width + x] != Tile.FOREST:
				return true
	return false


## Drops tiles that hang on by one side and fills forest pockets the city encloses.
static func _trim_outline(kinds: PackedInt32Array, width: int, height: int) -> void:
	var changed := true
	while changed:
		changed = false
		for i in kinds.size():
			if kinds[i] == Tile.FOREST:
				continue
			var sides := 0
			for next in _orthogonal(width, height, i):
				if kinds[next] != Tile.FOREST:
					sides += 1
			if sides <= 1:
				kinds[i] = Tile.FOREST
				changed = true
	var reached := {}
	var queue: Array[int] = []
	for i in kinds.size():
		var edge := i % width == 0 or i % width == width - 1 or i < width or i >= kinds.size() - width
		if edge and kinds[i] == Tile.FOREST:
			reached[i] = true
			queue.append(i)
	while not queue.is_empty():
		var i: int = queue.pop_back()
		for next in _orthogonal(width, height, i):
			if kinds[next] == Tile.FOREST and not reached.has(next):
				reached[next] = true
				queue.append(next)
	for i in kinds.size():
		if kinds[i] == Tile.FOREST and not reached.has(i):
			kinds[i] = Tile.LOT


## True when the city fills its own bounding box, which would make it a plain rectangle.
static func _outline_is_rectangle(kinds: PackedInt32Array, width: int) -> bool:
	var box := Rect2i()
	for i in kinds.size():
		if kinds[i] == Tile.FOREST or kinds[i] == Tile.RAIL:
			continue
		var cell := Rect2i(Vector2i(i % width, i / width), Vector2i.ONE)
		box = cell if not box.has_area() else box.merge(cell)
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			var kind := kinds[y * width + x]
			if kind == Tile.FOREST:
				return false
	return true


## Lays one rail line straight across the grid or with one bend, and marks its cells. It may cross
## a street or another rail square on, but never runs along one. Returns its cells, or [] if it
## found no route.
static func _lay_rail(kinds: PackedInt32Array, rng: RandomNumberGenerator, width: int, height: int) -> Array:
	for attempt in 60:
		var route := _rail_route(rng, width, height)
		if _rail_fits(route, kinds, width, height):
			for cell: Vector2i in route:
				if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
					continue
				var i := cell.y * width + cell.x
				kinds[i] = Tile.CROSSING if kinds[i] == Tile.STREET else Tile.RAIL
			return route
	return []


static func _rail_route(rng: RandomNumberGenerator, width: int, height: int) -> Array:
	var column := rng.randi_range(1, width - 2)
	var row := rng.randi_range(1, height - 2)
	var route: Array = []
	var from_west := rng.randf() < 0.5
	var to_south := rng.randf() < 0.5
	match rng.randi_range(0, 2):
		0:
			for x in range(-RAIL_OUT, width + RAIL_OUT):
				route.append(Vector2i(x, row))
		1:
			for y in range(-RAIL_OUT, height + RAIL_OUT):
				route.append(Vector2i(column, y))
		2:
			var xs := range(-RAIL_OUT, column + 1) if from_west else range(width + RAIL_OUT - 1, column - 1, -1)
			for x: int in xs:
				route.append(Vector2i(x, row))
			var ys := range(row + 1, height + RAIL_OUT) if to_south else range(row - 1, -RAIL_OUT - 1, -1)
			for y: int in ys:
				route.append(Vector2i(column, y))
	return route


static func _rail_fits(route: Array, kinds: PackedInt32Array, width: int, height: int) -> bool:
	var inside_city := 0
	var last_taken := false
	for k in route.size():
		var cell: Vector2i = route[k]
		if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
			last_taken = false
			continue
		var kind := kinds[cell.y * width + cell.x]
		if kind == Tile.CROSSING:
			return false
		var taken := kind == Tile.STREET or kind == Tile.RAIL
		if taken:
			if last_taken or _is_bend(route, k):
				return false
		last_taken = taken
		if _city_on_both_sides(route, k, kinds, width, height):
			inside_city += 1
	return inside_city >= MIN_RAIL_INSIDE_CITY


## True when the city lies on both sides of this cell, so the line runs through the city here
## rather than along its edge.
static func _city_on_both_sides(route: Array, k: int, kinds: PackedInt32Array, width: int, height: int) -> bool:
	if k == 0 or k == route.size() - 1 or _is_bend(route, k):
		return false
	var way: Vector2i = route[k + 1] - route[k]
	var side := Vector2i(-way.y, way.x)
	for cell: Vector2i in [route[k] + side, route[k] - side]:
		if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height or kinds[cell.y * width + cell.x] == Tile.FOREST:
			return false
	return true


static func _is_bend(route: Array, k: int) -> bool:
	if k == 0 or k == route.size() - 1:
		return false
	return route[k] - route[k - 1] != route[k + 1] - route[k]


## Road lines every few tiles clipped to the city, then random segments taken out, keeping the
## network in one piece and leaving enough blocks for the districts.
static func _carve_streets(kinds: PackedInt32Array, rng: RandomNumberGenerator, width: int, height: int, wanted: int) -> void:
	var xs: Array[int] = []
	var x := rng.randi_range(2, 3)
	while x <= width - 3:
		xs.append(x)
		x += rng.randi_range(3, 4)
	var ys: Array[int] = []
	var y := rng.randi_range(1, 2)
	while y <= height - 2:
		ys.append(y)
		y += rng.randi_range(3, 4)
	for line in xs:
		for row in height:
			if kinds[row * width + line] == Tile.LOT:
				kinds[row * width + line] = Tile.STREET
	for line in ys:
		for col in width:
			if kinds[line * width + col] == Tile.LOT:
				kinds[line * width + col] = Tile.STREET
	_keep_largest_network(kinds, width, height)

	var segments: Array = []
	for line in xs:
		var stops: Array[int] = [-1]
		stops.append_array(ys)
		stops.append(height)
		for k in stops.size() - 1:
			var cells: Array[int] = []
			for row in range(stops[k] + 1, stops[k + 1]):
				cells.append(row * width + line)
			segments.append(cells)
	for line in ys:
		var stops: Array[int] = [-1]
		stops.append_array(xs)
		stops.append(width)
		for k in stops.size() - 1:
			var cells: Array[int] = []
			for col in range(stops[k] + 1, stops[k + 1]):
				cells.append(line * width + col)
			segments.append(cells)
	# Shuffled by hand so the order comes from this seed's generator, not the global one.
	for k in range(segments.size() - 1, 0, -1):
		var other := rng.randi_range(0, k)
		var held: Array = segments[k]
		segments[k] = segments[other]
		segments[other] = held
	for cells: Array in segments:
		if rng.randf() >= SEGMENT_REMOVAL:
			continue
		var removed: Array[int] = []
		for tile: int in cells:
			if kinds[tile] == Tile.STREET:
				kinds[tile] = Tile.LOT
				removed.append(tile)
		var streets := 0
		for kind in kinds:
			if kind == Tile.STREET:
				streets += 1
		if _connected_streets(kinds, width, height) != streets or _blocks(kinds, width, height).size() < wanted + 1:
			for tile: int in removed:
				kinds[tile] = Tile.STREET


## Turns every street outside the largest connected network back into open ground.
static func _keep_largest_network(kinds: PackedInt32Array, width: int, height: int) -> void:
	var seen := {}
	var best: Dictionary = {}
	for i in kinds.size():
		if kinds[i] != Tile.STREET or seen.has(i):
			continue
		var group := {i: true}
		var queue: Array[int] = [i]
		while not queue.is_empty():
			var tile: int = queue.pop_back()
			for next in _orthogonal(width, height, tile):
				if kinds[next] == Tile.STREET and not group.has(next):
					group[next] = true
					queue.append(next)
		seen.merge(group)
		if group.size() > best.size():
			best = group
	for i in kinds.size():
		if kinds[i] == Tile.STREET and not best.has(i):
			kinds[i] = Tile.LOT


## Size of the street network reached from the first street tile.
static func _connected_streets(kinds: PackedInt32Array, width: int, height: int) -> int:
	var first := -1
	for i in kinds.size():
		if _is_road(kinds[i]):
			first = i
			break
	if first < 0:
		return 0
	var seen := {first: true}
	var queue: Array[int] = [first]
	while not queue.is_empty():
		var i: int = queue.pop_back()
		for next in _orthogonal(width, height, i):
			if _is_road(kinds[next]) and not seen.has(next):
				seen[next] = true
				queue.append(next)
	return seen.size()


## The pieces of the city between streets and rails, each an Array[int] of tiles.
static func _blocks(kinds: PackedInt32Array, width: int, height: int) -> Array:
	var seen := {}
	var out: Array = []
	for i in kinds.size():
		if kinds[i] != Tile.LOT or seen.has(i):
			continue
		seen[i] = true
		var block: Array[int] = []
		var queue: Array[int] = [i]
		while not queue.is_empty():
			var tile: int = queue.pop_back()
			block.append(tile)
			for next in _orthogonal(width, height, tile):
				if kinds[next] == Tile.LOT and not seen.has(next):
					seen[next] = true
					queue.append(next)
		out.append(block)
	return out


## Groups blocks into districts of similar size. Downtown takes a block near the middle, industry
## the block furthest from it, and the rest are suburbs. Returns {"owner", "zones"}.
static func _assign_districts(rng: RandomNumberGenerator, blocks: Array, wanted: int, width: int, height: int) -> Dictionary:
	var owner := PackedInt32Array()
	owner.resize(width * height)
	owner.fill(-1)
	var centres: Array[Vector2] = []
	for block: Array in blocks:
		var total := Vector2.ZERO
		for tile: int in block:
			total += Vector2(tile % width, tile / width)
		centres.append(total / float(block.size()))
	var middle := Vector2(float(width - 1), float(height - 1)) * 0.5
	var by_middle: Array[int] = []
	for b in blocks.size():
		by_middle.append(b)
	by_middle.sort_custom(func(a: int, b: int) -> bool:
		var da := centres[a].distance_to(middle)
		var db := centres[b].distance_to(middle)
		return da < db if da != db else a < b)
	var seeds: Array[int] = [by_middle[rng.randi_range(0, mini(1, by_middle.size() - 1))]]
	var zone_list := PackedInt32Array([Zone.DOWNTOWN])
	while seeds.size() < wanted:
		var farthest := -1
		var farthest_gap := -1.0
		for b in blocks.size():
			if b in seeds:
				continue
			var gap := INF
			for s in seeds:
				gap = minf(gap, centres[b].distance_to(centres[s]))
			if gap > farthest_gap:
				farthest_gap = gap
				farthest = b
		seeds.append(farthest)
		zone_list.append(Zone.INDUSTRY if seeds.size() == 2 else Zone.SUBURBS)

	var tiles := PackedInt32Array()
	tiles.resize(wanted)
	var unassigned: Array[int] = []
	for b in blocks.size():
		var d := seeds.find(b)
		if d < 0:
			unassigned.append(b)
			continue
		tiles[d] += (blocks[b] as Array).size()
		for tile: int in blocks[b]:
			owner[tile] = d
	while not unassigned.is_empty():
		var smallest := 0
		for d in wanted:
			if tiles[d] < tiles[smallest]:
				smallest = d
		var pick := unassigned[0]
		for b in unassigned:
			if centres[b].distance_to(centres[seeds[smallest]]) < centres[pick].distance_to(centres[seeds[smallest]]):
				pick = b
		unassigned.erase(pick)
		tiles[smallest] += (blocks[pick] as Array).size()
		for tile: int in blocks[pick]:
			owner[tile] = smallest
	return {"owner": owner, "zones": zone_list}


## Every district gets at least one roof and one lot, so both goals can always be worked on.
static func _ensure_mix(kinds: PackedInt32Array, owner: PackedInt32Array, count: int, rng: RandomNumberGenerator) -> void:
	for d in count:
		var roofs: Array[int] = []
		var lots: Array[int] = []
		for i in kinds.size():
			if owner[i] != d:
				continue
			if kinds[i] == Tile.ROOF:
				roofs.append(i)
			elif kinds[i] == Tile.LOT:
				lots.append(i)
		if roofs.is_empty() and lots.size() > 1:
			kinds[lots[rng.randi_range(0, lots.size() - 1)]] = Tile.ROOF
		elif lots.is_empty() and roofs.size() > 1:
			kinds[roofs[rng.randi_range(0, roofs.size() - 1)]] = Tile.LOT


static func _district_goals(layout: Dictionary, settings: Dictionary) -> Dictionary:
	var count: int = (layout.zones as PackedInt32Array).size()
	var cool := PackedInt32Array()
	cool.resize(count)
	var power := PackedInt32Array()
	power.resize(count)
	var open := PackedInt32Array()
	open.resize(count)
	var output := PackedInt32Array()
	output.resize(count)
	var owner: PackedInt32Array = layout.districts
	for i in owner.size():
		if owner[i] < 0:
			continue
		open[owner[i]] += 1
		output[owner[i]] += layout.sizes[i]
	for d in count:
		cool[d] = maxi(1, ceili(float(open[d]) * float(settings.cool_goal)))
		power[d] = clampi(ceili(float(output[d]) * float(settings.power_goal)), 1, output[d])
	return {"cool": cool, "power": power}


static func _orthogonal(width: int, height: int, index: int) -> Array[int]:
	var out: Array[int] = []
	var x := index % width
	var y := index / width
	if x > 0:
		out.append(index - 1)
	if x < width - 1:
		out.append(index + 1)
	if y > 0:
		out.append(index - width)
	if y < height - 1:
		out.append(index + width)
	return out


static func _touches_street(kinds: PackedInt32Array, width: int, height: int, index: int) -> bool:
	for next in _orthogonal(width, height, index):
		if _is_road(kinds[next]):
			return true
	return false
