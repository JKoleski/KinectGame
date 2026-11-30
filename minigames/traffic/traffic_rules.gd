## Traffic conductor's rules: a growing grid of crossroads, vehicles, pedestrians,
## trains and the jam clocks. Pure maths on plain values with no scene access, so
## tests drive it directly. All numbers worth tuning are in traffic_config.gd.
##
## The map is a grid: one left/right road per row and one up/down road per column,
## meeting at a crossroad in every cell. Vehicles drive straight through. A Lane is
## one direction of one road, a 1D track. A vehicle's `u` is its nose along the
## lane's direction (world x or z times the lane's dir), so a lane can grow at both
## ends without touching the vehicles on it.
##
## One road at most is green at a crossroad. A change of road always runs green,
## amber, all-red, then green on the other road, and the all-red phase holds until
## the box at the centre and the next road's zebra crossings are empty.
##
## Pedestrians cross a road's zebra while that road is red, which means while the
## other road is green with no change requested. Trains close their level crossing
## to every left/right lane, and nothing the player does opens it early.
class_name TrafficRules
extends RefCounted

const Config = preload("res://minigames/traffic/traffic_config.gd")

## The same values as GameSettings.DIFFICULTY_*, kept here so the rules need no autoload.
const EASY := 0
const NORMAL := 1
const HARD := 2
const TUNING := Config.TUNING

const ROAD_NONE := -1
const ROAD_H := 0
const ROAD_V := 1

const PHASE_GREEN := 0
const PHASE_AMBER := 1
const PHASE_ALL_RED := 2

const LIGHT_RED := 0
const LIGHT_AMBER := 1
const LIGHT_GREEN := 2

## A crossroad's four zebra crossings, by the side of the centre they sit on.
const ARM_WEST := 0
const ARM_EAST := 1
const ARM_NORTH := 2
const ARM_SOUTH := 3

const PED_APPROACH := 0
const PED_WAIT := 1
const PED_CROSS := 2
const PED_LEAVE := 3

const RAIL_IDLE := 0
const RAIL_WARNING := 1
const RAIL_TRAIN := 2

const REASON_NONE: StringName = &""
const REASON_JAM: StringName = &"jam"
const REASON_PEOPLE: StringName = &"people"

## Map geometry, shared with the stage. Crossroads sit SPACING_TILES road tiles apart.
const TILE := 8.0
const SPACING_TILES := 7
const SPACING := TILE * SPACING_TILES
## The box runs from the stop line, over the centre and both zebras, to the exit.
const BOX_HALF := TILE * 1.5
## Lanes start and end this far past the outer crossroads, off screen.
const MAP_MARGIN := 64.0
## Rail stops, measured from the track's centre line.
const RAIL_HALF := 4.5
## A pedestrian's walk: on the pavement towards the kerb, over the zebra, off the far side.
const PED_APPROACH_METRES := 6.0
const PED_CROSS_METRES := 9.0

## Longer frames are cut into steps of this size, so no vehicle jumps a stop line.
const MAX_STEP := 0.05
## A frame hitch longer than this is dropped rather than simulated.
const MAX_FRAME := 0.5
## A vehicle that moves less than this share of its speed in a step is standing still.
const STILL_SHARE := 0.2
const PED_START_DELAY := 0.4
const BOX_MARGIN := 0.05


class Crossroad:
	var cell: Vector2i
	var built: bool = false
	var build_left: float = 0.0
	var phase: int = PHASE_ALL_RED
	var road: int = ROAD_NONE
	var timer: float = 0.0
	var pending: int = ROAD_NONE
	var peds: Array[Dictionary] = []
	var next_ped: float = 0.0
	var jam: int = 0
	var furious: int = 0


class Lane:
	var road: int
	## The row of a left/right lane, the column of an up/down lane.
	var index: int
	## +1 runs towards +x or +z, -1 the other way.
	var dir: int
	var open: bool = false
	var start_u: float = 0.0
	var end_u: float = 0.0
	var next_arrival: float = 0.0
	## Nose first.
	var vehicles: Array[Dictionary] = []
	## Arrivals with no room on the lane yet, as vehicle kinds.
	var backlog: Array[StringName] = []
	## {u, clear, crossroad, rail}, nearest first. crossroad or rail is -1.
	var stops: Array[Dictionary] = []


class Rail:
	var x: float
	var built: bool = false
	var state: int = RAIL_IDLE
	var timer: float = 0.0
	var next_train: float = INF
	var train_number: int = 0


var difficulty: int = NORMAL
var elapsed: float = 0.0
var finished: bool = false
var lost_reason: StringName = REASON_NONE
var score: int = 0
var vehicles_moved: int = 0
var people_crossed: int = 0
var moved_by_kind: Dictionary = {&"car": 0, &"emergency": 0, &"big": 0}
var columns: int = 1
var rows: int = 1
## Seconds the worst jam has been too big, and the same for furious pedestrians.
var jam_clock: float = 0.0
var people_clock: float = 0.0

var amber_seconds: float
var all_red_seconds: float
var min_green_seconds: float
var jam_limit: int
var jam_grace: float
var has_pedestrians: bool
var ped_limit: int = 0
var ped_grace: float = 0.0
var ped_patience: float = 0.0
var has_trains: bool

var _tuning: Dictionary
var _rng := RandomNumberGenerator.new()
var _crossroads: Array[Crossroad] = []
var _lanes: Array[Lane] = []
var _rails: Array[Rail] = []
var _layout: int = 0
var _max_crossroads: int = 1
var _next_growth: float = INF
var _next_id: int = 1
var _last_multiplier: float = 1.0


## [param seats] is the number of players; the map starts with at least one crossroad each.
func _init(level: int = NORMAL, rng_seed: int = 1, seats: int = 1) -> void:
	difficulty = clampi(level, EASY, HARD)
	_tuning = TUNING[difficulty]
	_rng.seed = rng_seed * 7919 + 17
	amber_seconds = float(_tuning["amber"])
	all_red_seconds = float(_tuning["all_red"])
	min_green_seconds = float(_tuning["min_green"])
	jam_limit = int(_tuning["jam_limit"])
	jam_grace = float(_tuning["jam_grace"])
	has_pedestrians = bool(_tuning["pedestrians"])
	has_trains = bool(_tuning["trains"])
	if has_pedestrians:
		ped_limit = int(_tuning["ped_limit"])
		ped_grace = float(_tuning["ped_grace"])
		ped_patience = float(_tuning["ped_patience"])
	var wanted := maxi(1, seats)
	_layout = Config.LAYOUTS.size() - 1
	for i in range(Config.LAYOUTS.size()):
		if Config.LAYOUTS[i].x * Config.LAYOUTS[i].y >= wanted:
			_layout = i
			break
	var size_now := Config.LAYOUTS[_layout]
	_max_crossroads = maxi(int(_tuning["max_crossroads"]), size_now.x * size_now.y)
	_apply_layout(size_now)
	for c in range(_crossroads.size()):
		_finish_crossroad(c)
	_open_lanes()
	_finish_rails()
	_refresh_stops()
	_schedule_growth()


## World position of a crossroad's centre, as (x, z).
static func cell_position(cell: Vector2i) -> Vector2:
	return Vector2(cell) * SPACING


## Which road's traffic an arm's zebra crosses.
static func road_of_arm(arm: int) -> int:
	return ROAD_H if arm == ARM_WEST or arm == ARM_EAST else ROAD_V


static func other_road(road: int) -> int:
	if road == ROAD_H:
		return ROAD_V
	if road == ROAD_V:
		return ROAD_H
	return ROAD_NONE


func _apply_layout(layout: Vector2i) -> Array[int]:
	columns = layout.x
	rows = layout.y
	var added: Array[int] = []
	for row in range(rows):
		for col in range(columns):
			if _crossroad_at(Vector2i(col, row)) < 0:
				var x := Crossroad.new()
				x.cell = Vector2i(col, row)
				x.build_left = Config.BUILD_SECONDS
				added.append(_crossroads.size())
				_crossroads.append(x)
	for row in range(rows):
		_add_road(ROAD_H, row)
	for col in range(columns):
		_add_road(ROAD_V, col)
	if has_trains:
		for i in range(maxi(1, columns - 1)):
			if i >= _rails.size():
				var rail := Rail.new()
				rail.x = SPACING * (float(i) + 0.5)
				_rails.append(rail)
	_refresh_lane_ends()
	return added


func _crossroad_at(cell: Vector2i) -> int:
	for c in range(_crossroads.size()):
		if _crossroads[c].cell == cell:
			return c
	return -1


func _add_road(road: int, index: int) -> void:
	for lane in _lanes:
		if lane.road == road and lane.index == index:
			return
	for dir: int in [1, -1]:
		var lane := Lane.new()
		lane.road = road
		lane.index = index
		lane.dir = dir
		_lanes.append(lane)


func _refresh_lane_ends() -> void:
	for lane in _lanes:
		var last := columns - 1 if lane.road == ROAD_H else rows - 1
		var lo := -MAP_MARGIN
		var hi := float(last) * SPACING + MAP_MARGIN
		lane.start_u = lo if lane.dir > 0 else -hi
		lane.end_u = hi if lane.dir > 0 else -lo


## A finished crossroad opens with the road that already has traffic green, so
## no vehicle meets a red light that was not there a moment ago.
func _finish_crossroad(c: int) -> void:
	var x := _crossroads[c]
	x.built = true
	x.build_left = 0.0
	x.road = ROAD_V if _road_has_traffic(ROAD_V, x.cell.x) and not _road_has_traffic(ROAD_H, x.cell.y) else ROAD_H
	x.phase = PHASE_GREEN
	x.timer = 0.0
	x.pending = ROAD_NONE
	if has_pedestrians:
		x.next_ped = elapsed + _rng.randf_range(0.5, 2.0)


## Opens every lane with a finished crossroad on it. Runs after all of a growth
## step's crossroads have picked their first green.
func _open_lanes() -> void:
	for lane in _lanes:
		if lane.open:
			continue
		for x in _crossroads:
			if x.built and lane.index == (x.cell.y if lane.road == ROAD_H else x.cell.x):
				lane.open = true
				lane.next_arrival = elapsed + _rng.randf_range(0.3, 1.0) * _arrival_interval()
				break


func _road_has_traffic(road: int, index: int) -> bool:
	for lane in _lanes:
		if lane.road == road and lane.index == index and lane.open:
			return true
	return false


func _finish_rails() -> void:
	for rail in _rails:
		if not rail.built:
			rail.built = true
			rail.next_train = elapsed + _rng.randf_range(float(_tuning["train_interval_min"]) * 0.5,
				float(_tuning["train_interval_max"]) * 0.5)


func _refresh_stops() -> void:
	for lane in _lanes:
		lane.stops.clear()
		for c in range(_crossroads.size()):
			var x := _crossroads[c]
			if (x.cell.y if lane.road == ROAD_H else x.cell.x) != lane.index:
				continue
			var centre := cell_position(x.cell)
			var at := (centre.x if lane.road == ROAD_H else centre.y) * lane.dir
			lane.stops.append({"u": at - BOX_HALF, "clear": at + BOX_HALF, "crossroad": c, "rail": -1})
		if lane.road == ROAD_H:
			for r in range(_rails.size()):
				var at := _rails[r].x * lane.dir
				lane.stops.append({"u": at - RAIL_HALF, "clear": at + RAIL_HALF, "crossroad": -1, "rail": r})
		lane.stops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["u"]) < float(b["u"]))


func _schedule_growth() -> void:
	var grow := float(_tuning["grow_seconds"])
	_next_growth = INF
	if grow > 0.0 and _layout + 1 < Config.LAYOUTS.size():
		var next := Config.LAYOUTS[_layout + 1]
		if next.x * next.y <= _max_crossroads:
			_next_growth = elapsed + grow


func crossroad_count() -> int:
	return _crossroads.size()


func built_count() -> int:
	var count := 0
	for x in _crossroads:
		if x.built:
			count += 1
	return count


func get_cell(c: int) -> Vector2i:
	return _crossroads[c].cell


func is_built(c: int) -> bool:
	return _crossroads[c].built


## 0 at the start of the build, 1 when it is done.
func build_progress(c: int) -> float:
	return 1.0 - clampf(_crossroads[c].build_left / Config.BUILD_SECONDS, 0.0, 1.0)


func get_lanes() -> Array[Lane]:
	return _lanes


func get_rails() -> Array[Rail]:
	return _rails


func lane_at(road: int, index: int, dir: int) -> Lane:
	for lane in _lanes:
		if lane.road == road and lane.index == index and lane.dir == dir:
			return lane
	return null


## Asks for [param road] to turn green at crossroad [param c]. The change runs
## through amber and all-red, and waits for the current green's minimum time.
## Returns false when nothing changed.
func request_road(c: int, road: int) -> bool:
	if finished or road == ROAD_NONE or c < 0 or c >= _crossroads.size() or not _crossroads[c].built:
		return false
	var x := _crossroads[c]
	if x.pending == road:
		return false
	if x.pending == ROAD_NONE and x.phase == PHASE_GREEN and x.road == road:
		return false
	x.pending = road
	return true


## The road that is green now or will be next.
func target_road(c: int) -> int:
	var x := _crossroads[c]
	return x.pending if x.pending != ROAD_NONE else x.road


func get_phase(c: int) -> int:
	return _crossroads[c].phase


func get_pending(c: int) -> int:
	return _crossroads[c].pending


## ROAD_NONE unless one road is green.
func get_green_road(c: int) -> int:
	var x := _crossroads[c]
	return x.road if x.phase == PHASE_GREEN else ROAD_NONE


func get_light(c: int, road: int) -> int:
	var x := _crossroads[c]
	if x.road != road:
		return LIGHT_RED
	if x.phase == PHASE_GREEN:
		return LIGHT_GREEN
	if x.phase == PHASE_AMBER:
		return LIGHT_AMBER
	return LIGHT_RED


## The points multiplier for how long the round has lasted.
func multiplier() -> float:
	var steps := floorf(elapsed / Config.MULTIPLIER_STEP_SECONDS)
	return minf(Config.MULTIPLIER_MAX, 1.0 + steps * Config.MULTIPLIER_STEP)


## Vehicles waiting at crossroad [param c], queued off screen included.
func get_jam(c: int) -> int:
	return _crossroads[c].jam


func worst_jam() -> int:
	var worst := 0
	for x in _crossroads:
		worst = maxi(worst, x.jam)
	return worst


func worst_furious() -> int:
	var worst := 0
	for x in _crossroads:
		worst = maxi(worst, x.furious)
	return worst


## True while too big a jam runs the clock towards the end, false while the clock runs back.
func jam_warning_active() -> bool:
	return jam_clock > 0.0 and _jam_too_big()


## True while furious pedestrians are running the clock towards the end of the round.
func people_warning_active() -> bool:
	return has_pedestrians and people_clock > 0.0 and _people_too_furious()


## Seconds left before the jam ends the round, or -1 when it is not too big.
func jam_seconds_left() -> float:
	return jam_grace - jam_clock if jam_warning_active() else -1.0


## Seconds left before furious pedestrians end the round, or -1 when they do not.
func people_seconds_left() -> float:
	return ped_grace - people_clock if people_warning_active() else -1.0


func _jam_too_big() -> bool:
	return worst_jam() >= jam_limit


func _people_too_furious() -> bool:
	return worst_furious() >= ped_limit


## {id, arm, side, d, state, patience}: d is metres walked, patience runs 1 to 0.
## Read them; do not edit them.
func get_pedestrians(c: int) -> Array[Dictionary]:
	return _crossroads[c].peds


## Whether pedestrians may step onto the zebra on [param arm] of crossroad [param c].
func walk_open(c: int, arm: int) -> bool:
	var x := _crossroads[c]
	return x.phase == PHASE_GREEN and x.pending == ROAD_NONE and x.timer >= PED_START_DELAY \
		and x.road == other_road(road_of_arm(arm))


## Vehicles of [param road] in the box at [param c].
func vehicles_in_box(c: int, road: int) -> int:
	var count := 0
	for lane in _lanes:
		if lane.road != road:
			continue
		for stop in lane.stops:
			if int(stop["crossroad"]) != c:
				continue
			for v in lane.vehicles:
				if _in_box(v, stop):
					count += 1
	return count


## Pedestrians on the zebras across [param road] at [param c].
func pedestrians_crossing(c: int, road: int) -> int:
	var count := 0
	for p in _crossroads[c].peds:
		if int(p["state"]) == PED_CROSS and road_of_arm(int(p["arm"])) == road:
			count += 1
	return count


static func _in_box(v: Dictionary, stop: Dictionary) -> bool:
	var u := float(v["u"])
	# The margin ignores a nose that stopped a hair past the line as the light changed.
	return u > float(stop["u"]) + BOX_MARGIN and u - float(v["length"]) < float(stop["clear"])


## Advances the round. Returns events in order:
## {type: &"signal", crossroad, phase, road}
## {type: &"scored", id, kind, points}
## {type: &"crossed", crossroad, id, points}
## {type: &"furious", crossroad, id}
## {type: &"multiplier", value}
## {type: &"grow_started", crossroads: Array[int]}
## {type: &"grow_done", crossroads: Array[int]}
## {type: &"train_warning", rail}
## {type: &"train", rail, seconds, number}
## {type: &"round_over", reason}
func step(delta: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var remaining := minf(delta, MAX_FRAME)
	while remaining > 0.0 and not finished:
		var dt := minf(remaining, MAX_STEP)
		remaining -= dt
		_substep(dt, events)
	return events


func _substep(dt: float, events: Array[Dictionary]) -> void:
	elapsed += dt
	var now_multiplier := multiplier()
	if now_multiplier != _last_multiplier:
		_last_multiplier = now_multiplier
		events.append({"type": &"multiplier", "value": now_multiplier})
	_step_growth(dt, events)
	_step_rails(dt, events)
	for c in range(_crossroads.size()):
		if _crossroads[c].built:
			_step_signal(c, dt, events)
			_step_pedestrians(c, dt, events)
	for lane in _lanes:
		_arrive(lane)
		_step_lane(lane, dt, events)
		_spawn(lane)
	_count_jams()
	_step_pressure(dt, events)


func _step_growth(dt: float, events: Array[Dictionary]) -> void:
	if elapsed >= _next_growth:
		_layout += 1
		var added := _apply_layout(Config.LAYOUTS[_layout])
		_next_growth = INF
		_refresh_stops()
		events.append({"type": &"grow_started", "crossroads": added})
	var building: Array[int] = []
	var left := 0.0
	for c in range(_crossroads.size()):
		var x := _crossroads[c]
		if not x.built:
			x.build_left = maxf(0.0, x.build_left - dt)
			left = maxf(left, x.build_left)
			building.append(c)
	if building.is_empty() or left > 0.0 or not _sites_clear(building):
		return
	for c in building:
		_finish_crossroad(c)
	_open_lanes()
	_finish_rails()
	_refresh_stops()
	events.append({"type": &"grow_done", "crossroads": building})
	_schedule_growth()


## False while a vehicle on a new crossroad or track could end up standing there,
## because it was on the road first and the queue ahead leaves it no room to clear.
func _sites_clear(building: Array[int]) -> bool:
	for lane in _lanes:
		for s in range(lane.stops.size()):
			var stop: Dictionary = lane.stops[s]
			var rail := int(stop["rail"])
			if not (int(stop["crossroad"]) in building or (rail >= 0 and not _rails[rail].built)):
				continue
			for i in range(lane.vehicles.size()):
				if _in_box(lane.vehicles[i], stop) and not _fits_past(lane, s, i):
					return false
	return true


func _arrival_interval() -> float:
	var share := clampf(elapsed / float(_tuning["ramp_seconds"]), 0.0, 1.0)
	return lerpf(float(_tuning["interval_start"]), float(_tuning["interval_end"]), share)


func _arrive(lane: Lane) -> void:
	if not lane.open or elapsed < lane.next_arrival:
		return
	lane.backlog.append(_pick_kind())
	lane.next_arrival = elapsed + _arrival_interval() * _rng.randf_range(0.7, 1.3)


func _pick_kind() -> StringName:
	var roll := _rng.randf()
	var emergency := float(_tuning["emergency"])
	if roll < emergency:
		return &"emergency"
	if roll < emergency + float(_tuning["big"]):
		return &"big"
	return &"car"


func _spawn(lane: Lane) -> void:
	if lane.backlog.is_empty():
		return
	if not lane.vehicles.is_empty():
		var last: Dictionary = lane.vehicles[lane.vehicles.size() - 1]
		if float(last["u"]) - float(last["length"]) < lane.start_u + Config.MIN_GAP:
			return
	var kind: StringName = lane.backlog.pop_front()
	var spec: Dictionary = Config.VEHICLES[kind]
	lane.vehicles.append({
		"id": _next_id, "kind": kind, "u": lane.start_u, "length": float(spec["length"]),
		"speed": float(spec["speed"]), "still": 0.0, "scored": false,
	})
	_next_id += 1


func _step_signal(c: int, dt: float, events: Array[Dictionary]) -> void:
	var x := _crossroads[c]
	x.timer += dt
	if x.phase == PHASE_GREEN:
		if x.pending == x.road:
			x.pending = ROAD_NONE
		if x.pending != ROAD_NONE and x.timer >= min_green_seconds:
			_set_phase(c, PHASE_AMBER, x.road, events)
	elif x.phase == PHASE_AMBER:
		if x.timer >= amber_seconds:
			_set_phase(c, PHASE_ALL_RED, x.road, events)
	elif x.pending != ROAD_NONE and x.timer >= all_red_seconds and _box_clear(c, x.pending):
		var next := x.pending
		x.pending = ROAD_NONE
		_set_phase(c, PHASE_GREEN, next, events)


func _set_phase(c: int, phase: int, road: int, events: Array[Dictionary]) -> void:
	var x := _crossroads[c]
	x.phase = phase
	x.road = road
	x.timer = 0.0
	events.append({"type": &"signal", "crossroad": c, "phase": phase, "road": road})


func _box_clear(c: int, next_road: int) -> bool:
	return vehicles_in_box(c, ROAD_H) == 0 and vehicles_in_box(c, ROAD_V) == 0 \
		and pedestrians_crossing(c, next_road) == 0


func _stop_open(stop: Dictionary, road: int) -> bool:
	var rail := int(stop["rail"])
	if rail >= 0:
		return _rails[rail].state == RAIL_IDLE
	var x := _crossroads[int(stop["crossroad"])]
	# A building site has no lights yet. Its stop only keeps a new queue off it.
	return not x.built or (x.phase == PHASE_GREEN and x.road == road)


func _step_lane(lane: Lane, dt: float, events: Array[Dictionary]) -> void:
	var cars := lane.vehicles
	var leader_rear := INF
	var last_clear := _last_crossroad_clear(lane)
	for i in range(cars.size()):
		var v: Dictionary = cars[i]
		var u := float(v["u"])
		var speed := float(v["speed"])
		var length := float(v["length"])
		var limit := leader_rear - Config.MIN_GAP
		var next := _next_stop_index(lane, u)
		if next >= 0:
			var stop: Dictionary = lane.stops[next]
			var arriving := u + speed * dt >= float(stop["u"])
			if not _stop_open(stop, lane.road) or (arriving and not _fits_past(lane, next, i)):
				limit = minf(limit, float(stop["u"]))
		var target := minf(u + speed * dt, limit)
		if target > u:
			v["u"] = target
		if float(v["u"]) - u >= speed * dt * STILL_SHARE:
			v["still"] = 0.0
		else:
			v["still"] = float(v["still"]) + dt
		leader_rear = float(v["u"]) - length
		if not v["scored"] and last_clear < INF and leader_rear >= last_clear:
			v["scored"] = true
			_score_vehicle(v, events)
	while not cars.is_empty() and float(cars[0]["u"]) - float(cars[0]["length"]) >= lane.end_u:
		cars.pop_front()


func _last_crossroad_clear(lane: Lane) -> float:
	for i in range(lane.stops.size() - 1, -1, -1):
		if int(lane.stops[i]["crossroad"]) >= 0:
			return float(lane.stops[i]["clear"])
	return INF


func _next_stop_index(lane: Lane, u: float) -> int:
	for i in range(lane.stops.size()):
		if float(lane.stops[i]["u"]) >= u - 0.001:
			return i
	return -1


## True when vehicle [param index] would still clear stop [param stop_index]'s box
## if everything ahead of it stopped at the next stop that can close: a crossroad,
## which can turn red at any moment, or a track with a train due. Queues up the
## vehicles ahead from that stop, none of them standing on an open track. So no
## vehicle ever stands on a zebra, in a box or on a track.
func _fits_past(lane: Lane, stop_index: int, index: int) -> bool:
	var stop: Dictionary = lane.stops[stop_index]
	var after: Dictionary = {}
	var open_tracks: Array[Dictionary] = []
	for i in range(stop_index + 1, lane.stops.size()):
		var next: Dictionary = lane.stops[i]
		if int(next["rail"]) < 0 or _rail_closing(int(next["rail"])):
			after = next
			break
		open_tracks.append(next)
	if after.is_empty():
		return true
	var front := float(after["u"])
	for i in range(index + 1):
		var v: Dictionary = lane.vehicles[i]
		var length := float(v["length"])
		if i < index and float(v["u"]) > float(after["u"]):
			front = minf(front, float(v["u"]) - length - Config.MIN_GAP)
			continue
		var nose := front
		for track in open_tracks:
			if nose > float(track["u"]) and nose - length < float(track["clear"]):
				nose = float(track["u"])
		if i == index:
			return nose - length >= float(stop["clear"]) - 0.001
		front = nose - length - Config.MIN_GAP
	return true


## True from TRAIN_CLEAR_LEAD seconds before a train until its barriers lift.
func _rail_closing(r: int) -> bool:
	var rail := _rails[r]
	return rail.state != RAIL_IDLE or rail.next_train - elapsed <= Config.TRAIN_CLEAR_LEAD


## True from a train's warning until it has gone: the crossing lights run.
func rail_warning_active(r: int) -> bool:
	return _rails[r].state != RAIL_IDLE


## True when the gates on [param row] should be down: a warning or train, and both lanes off the track.
func rail_gate_closed(r: int, row: int) -> bool:
	if not rail_warning_active(r):
		return false
	for dir: int in [1, -1]:
		var lane := lane_at(ROAD_H, row, dir)
		if lane == null or not rail_zone_clear(r, lane):
			return false
	return true


## True when no vehicle on [param lane] is on the stretch rail [param r] closes.
func rail_zone_clear(r: int, lane: Lane) -> bool:
	for stop in lane.stops:
		if int(stop["rail"]) != r:
			continue
		for v in lane.vehicles:
			if _in_box(v, stop):
				return false
	return true


func _score_vehicle(v: Dictionary, events: Array[Dictionary]) -> void:
	var kind: StringName = v["kind"]
	var points := _award(int(Config.VEHICLES[kind]["points"]))
	vehicles_moved += 1
	moved_by_kind[kind] = int(moved_by_kind[kind]) + 1
	events.append({"type": &"scored", "id": v["id"], "kind": kind, "points": points})


func _award(base: int) -> int:
	var points := roundi(float(base) * multiplier())
	score += points
	return points


func _step_pedestrians(c: int, dt: float, events: Array[Dictionary]) -> void:
	if not has_pedestrians:
		return
	var x := _crossroads[c]
	if elapsed >= x.next_ped:
		var share := clampf(elapsed / float(_tuning["ramp_seconds"]), 0.0, 1.0)
		var interval := lerpf(float(_tuning["ped_interval_start"]), float(_tuning["ped_interval_end"]), share)
		x.next_ped = elapsed + interval * _rng.randf_range(0.7, 1.3)
		if x.peds.size() < Config.PED_MAX_PER_CROSSROAD:
			x.peds.append({
				"id": _next_id, "arm": _rng.randi_range(ARM_WEST, ARM_SOUTH),
				"side": 1 if _rng.randf() < 0.5 else -1, "d": 0.0, "state": PED_APPROACH, "patience": 1.0,
			})
			_next_id += 1
	var walk := Config.PED_SPEED * dt
	var furious := 0
	for i in range(x.peds.size() - 1, -1, -1):
		var p: Dictionary = x.peds[i]
		match int(p["state"]):
			PED_APPROACH:
				p["d"] = minf(float(p["d"]) + walk, PED_APPROACH_METRES)
				if float(p["d"]) >= PED_APPROACH_METRES:
					p["state"] = PED_WAIT
			PED_WAIT:
				if walk_open(c, int(p["arm"])):
					p["state"] = PED_CROSS
				else:
					var before := float(p["patience"])
					p["patience"] = maxf(0.0, before - dt / ped_patience)
					if before > 0.0 and float(p["patience"]) <= 0.0:
						events.append({"type": &"furious", "crossroad": c, "id": p["id"]})
					if float(p["patience"]) <= 0.0:
						furious += 1
			PED_CROSS:
				p["d"] = float(p["d"]) + walk
				if float(p["d"]) >= PED_APPROACH_METRES + PED_CROSS_METRES:
					p["state"] = PED_LEAVE
					people_crossed += 1
					var points := _award(Config.POINTS_PEDESTRIAN)
					events.append({"type": &"crossed", "crossroad": c, "id": p["id"], "points": points})
			_:
				p["d"] = float(p["d"]) + walk
				if float(p["d"]) >= PED_APPROACH_METRES * 2.0 + PED_CROSS_METRES:
					x.peds.remove_at(i)
	x.furious = furious


func _step_rails(dt: float, events: Array[Dictionary]) -> void:
	for r in range(_rails.size()):
		var rail := _rails[r]
		if not rail.built:
			continue
		rail.timer += dt
		if rail.state == RAIL_IDLE:
			if elapsed >= rail.next_train:
				rail.state = RAIL_WARNING
				rail.timer = 0.0
				events.append({"type": &"train_warning", "rail": r})
		elif rail.state == RAIL_WARNING:
			# The barriers close behind the last vehicle, so the train never meets one.
			var clear := true
			for lane in _lanes:
				if lane.road == ROAD_H and not rail_zone_clear(r, lane):
					clear = false
			if clear and rail.timer >= float(_tuning["train_warning"]):
				rail.state = RAIL_TRAIN
				rail.timer = 0.0
				rail.train_number += 1
				events.append({"type": &"train", "rail": r, "seconds": float(_tuning["train_seconds"]),
					"number": rail.train_number})
		elif rail.timer >= float(_tuning["train_seconds"]):
			rail.state = RAIL_IDLE
			rail.timer = 0.0
			rail.next_train = elapsed + _rng.randf_range(float(_tuning["train_interval_min"]),
				float(_tuning["train_interval_max"]))


func _count_jams() -> void:
	for x in _crossroads:
		x.jam = 0
	for lane in _lanes:
		if lane.stops.is_empty():
			continue
		var first := _jam_crossroad(lane, -INF)
		if first >= 0:
			_crossroads[first].jam += lane.backlog.size()
		for v in lane.vehicles:
			if float(v["still"]) >= Config.JAM_STILL_SECONDS:
				var c := _jam_crossroad(lane, float(v["u"]))
				if c >= 0:
					_crossroads[c].jam += 1


## The next crossroad a vehicle at [param u] is waiting for, or the last one it
## passed when only a level crossing is left ahead of it.
func _jam_crossroad(lane: Lane, u: float) -> int:
	var last := -1
	for stop in lane.stops:
		var c := int(stop["crossroad"])
		if c < 0:
			continue
		if float(stop["u"]) >= u - 0.001:
			return c
		last = c
	return last


func _step_pressure(dt: float, events: Array[Dictionary]) -> void:
	jam_clock = _advance_clock(jam_clock, _jam_too_big(), dt)
	if has_pedestrians:
		people_clock = _advance_clock(people_clock, _people_too_furious(), dt)
	if jam_clock >= jam_grace:
		_lose(REASON_JAM, events)
	elif has_pedestrians and people_clock >= ped_grace:
		_lose(REASON_PEOPLE, events)


func _advance_clock(clock: float, over: bool, dt: float) -> float:
	if over:
		return clock + dt
	return maxf(0.0, clock - dt * Config.PRESSURE_RECOVERY_RATE)


func _lose(reason: StringName, events: Array[Dictionary]) -> void:
	finished = true
	lost_reason = reason
	events.append({"type": &"round_over", "reason": reason})
