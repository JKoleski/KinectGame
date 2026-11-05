## The moving part of the city: cars and people on the streets, and trains on the rail lines.
## Nothing here touches the rules. Calm mode (reduced motion or pause) leaves them standing.
extends Node3D

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
const Batch = preload("res://minigames/plant_city/plant_city_batch.gd")
const MODELS := "res://assets/models/%s.glb"
const CARS: Array[String] = ["sedan", "suv", "taxi", "van", "truck", "police", "delivery", "hatchback-sports"]
const PEOPLE: Array[String] = ["female-a", "female-b", "female-c", "female-d", "female-e", "female-f",
	"male-a", "male-b", "male-c", "male-d", "male-e", "male-f"]
const CAR_SCALE := 0.16
const CAR_LANE := 0.13
const CAR_SPEED := 0.9
## A car waits while another going the same way is closer than this ahead of it.
const CAR_GAP := 0.5
const MAX_CARS := 7
const PERSON_SCALE := 0.34
const SIDEWALK := 0.42
const WALK_SPEED := 0.24
const MAX_PEOPLE := 16
const START_PEOPLE := 4
const CHEER_SECONDS := 1.6
const TRAIN_SCALE := 0.32
const TRAIN_SPEED := 1.8
const TRAIN_GAP := 3.0
## Between one car's coupler and the next.
const CAR_COUPLING := 0.03
const RAIL_BED := Color("6f655c")
const RAIL_BED_WIDTH := 0.62
const RAIL_TOP := 0.012
## A mover waits short of a level crossing while a train is this close to it.
const CROSSING_CLEARANCE := 1.3
## How far into its tile a mover walks before it waits for a crossing.
const CROSSING_STOP := 0.3
## Points on the quarter circle that rounds a rail's corner.
const CORNER_POINTS := 6
## Past this many cells beyond the grid a car is off screen even in a 21:9 window, so it hurries.
const OFF_SCREEN_CELLS := 7
const OFF_SCREEN_RUSH := 6.0
## Electric sets: "-a" is the cab, "-b" and "-c" are the coaches that go with it.
const ELECTRIC_SETS: Array[String] = ["train-electric-bullet", "train-electric-city", "train-electric-double",
	"train-electric-square", "train-electric-subway"]
const STEAM: Array[String] = ["train-locomotive-a", "train-locomotive-b", "train-locomotive-c"]
const DIESEL: Array[String] = ["train-diesel-a", "train-diesel-b", "train-diesel-c"]
const STEAM_COACHES: Array[String] = ["train-locomotive-passenger-a", "train-locomotive-passenger-b"]
const BOX_COACHES: Array[String] = ["train-diesel-box-b", "train-diesel-box-c"]
## Wagons that make sense together on one freight train.
const FREIGHT_LOADS: Array = [
	["train-carriage-container-blue", "train-carriage-container-green", "train-carriage-container-red"],
	["train-carriage-coal", "train-carriage-dirt"],
	["train-carriage-lumber", "train-carriage-wood", "train-carriage-flatbed-wood", "train-carriage-flatbed"],
	["train-carriage-tank", "train-carriage-tank-large"],
	["train-carriage-box", "train-carriage-container-blue", "train-carriage-tank", "train-carriage-coal"],
]


class Mover extends RefCounted:
	var node: Node3D
	var cell := Vector2i.ZERO
	var leaves_city := false
	var heading := Vector2i.ZERO
	var out := Vector2i.ZERO
	var along := 0.0
	var speed := 0.0
	var lane := 0.0
	var player: AnimationPlayer
	var cheering := 0.0


class RailLine extends RefCounted:
	var curve: Curve3D
	var cars: Array[Node3D] = []
	## How far behind the front of the train each car's origin rides.
	var offsets := PackedFloat32Array()
	var flipped: Array[bool] = []
	var train_length := 0.0
	var travelled := 0.0


var rules: Rules
var _cars: Array[Mover] = []
var _people: Array[Mover] = []
var _rng := RandomNumberGenerator.new()
var _lines: Array[RailLine] = []
## Only one train runs at a time, so two can never meet where their lines cross.
var _running_line := 0
var _train_wait := 0.0
var _vehicle_meshes: Dictionary = {}


func start(city_rules: Rules) -> void:
	rules = city_rules
	_rng.seed = rules.round_seed ^ 0x11FE
	var streets: Array[int] = []
	for i in rules.tile_count():
		if rules.types[i] == Rules.Tile.STREET:
			streets.append(i)
	if streets.is_empty():
		return
	for k in clampi(streets.size() / 5, 2, MAX_CARS):
		_cars.append(_spawn_car(streets))
	for k in START_PEOPLE:
		_people.append(_spawn_person(streets))
	for line: Array in rules.rails:
		_lines.append(_build_line(line))
	if not _lines.is_empty():
		_lines[0].travelled = _rng.randf_range(_lines[0].curve.get_baked_length() * 0.2, _lines[0].curve.get_baked_length() * 0.35)
	for line in _lines:
		_pose_train(line)
	# One still frame in the right place, so a calm start shows a lived-in street.
	advance(0.0, true)


## Moves everything on by [param delta]. [param calm] keeps them where they stand.
func advance(delta: float, calm: bool) -> void:
	for person in _people:
		if person.player != null:
			person.player.active = not calm
	for car in _cars:
		_pose(car)
	for person in _people:
		_pose(person)
	if calm:
		return
	for car in _cars:
		if not _blocked(car) and not _waiting_for_train(car):
			_step(car, delta)
	for person in _people:
		if person.cheering > 0.0:
			person.cheering -= delta
			if person.cheering <= 0.0:
				_play(person, &"walk")
			continue
		if not _waiting_for_train(person):
			_step(person, delta)
	_advance_trains(delta)


## People near a finished district stop and cheer, and more of them come outside.
func celebrate(district: int) -> void:
	var centre := rules.district_centre(district)
	for person in _people:
		if Vector2(person.cell).distance_to(centre) <= 3.5:
			person.cheering = CHEER_SECONDS
			_play(person, &"emote-yes")
	var streets: Array[int] = []
	for i in rules.tile_count():
		if rules.types[i] == Rules.Tile.STREET:
			streets.append(i)
	streets.sort_custom(func(a: int, b: int) -> bool:
		var da := Vector2(rules.cell_of(a)).distance_squared_to(centre)
		var db := Vector2(rules.cell_of(b)).distance_squared_to(centre)
		return da < db if da != db else a < b)
	streets.resize(mini(6, streets.size()))
	for k in 3:
		if _people.size() >= MAX_PEOPLE or streets.is_empty():
			return
		var person := _spawn_person(streets)
		person.cheering = CHEER_SECONDS
		_play(person, &"emote-yes")
		_people.append(person)


func car_count() -> int:
	return _cars.size()


func person_count() -> int:
	return _people.size()


func train_count() -> int:
	return _lines.size()


func _spawn_car(streets: Array[int]) -> Mover:
	var car := Mover.new()
	car.node = _vehicle("car-kit/" + CARS[_rng.randi_range(0, CARS.size() - 1)])
	car.node.scale = Vector3.ONE * CAR_SCALE
	car.lane = CAR_LANE
	car.leaves_city = true
	car.speed = CAR_SPEED * _rng.randf_range(0.85, 1.1)
	add_child(car.node)
	_enter(car, streets[_rng.randi_range(0, streets.size() - 1)])
	return car


## One draw per vehicle. Nothing on a vehicle moves apart from it, and the mesh is shared.
func _vehicle(key: String) -> MeshInstance3D:
	if not _vehicle_meshes.has(key):
		_vehicle_meshes[key] = Batch.merged_model(MODELS % key)
	var node := MeshInstance3D.new()
	node.mesh = _vehicle_meshes[key]
	return node


func _spawn_person(streets: Array[int]) -> Mover:
	var person := Mover.new()
	var look := PEOPLE[_rng.randi_range(0, PEOPLE.size() - 1)]
	person.node = StageViewport.load_model(MODELS % ("mini-characters/character-" + look))
	person.node.scale = Vector3.ONE * PERSON_SCALE
	person.lane = SIDEWALK
	person.speed = WALK_SPEED * _rng.randf_range(0.8, 1.2)
	add_child(person.node)
	person.player = person.node.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_play(person, &"walk")
	_enter(person, streets[_rng.randi_range(0, streets.size() - 1)])
	return person


func _play(mover: Mover, clip: StringName) -> void:
	if mover.player == null or not mover.player.has_animation(clip):
		return
	var animation := mover.player.get_animation(clip)
	animation.loop_mode = Animation.LOOP_LINEAR if clip == &"walk" else Animation.LOOP_NONE
	mover.player.play(clip)
	if clip == &"walk":
		mover.player.seek(_rng.randf() * animation.length, true)


## Starts [param mover] on [param tile] going any way the street opens.
func _enter(mover: Mover, tile: int) -> void:
	mover.cell = rules.cell_of(tile)
	var ways := _ways(mover)
	mover.heading = ways[_rng.randi_range(0, ways.size() - 1)]
	mover.along = _rng.randf()
	mover.out = _choose_exit(mover)
	_pose(mover)


func _ways(mover: Mover) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for way: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var next := mover.cell + way
		if rules.in_bounds(next) and Rules._is_road(rules.types[rules.index_of(next)]):
			out.append(way)
		elif mover.leaves_city and rules.is_exit(next):
			out.append(way)
	return out


## Any way on except straight back, unless the road ends here. Roads out end past the edge of the
## view, so a car turning round there comes back unseen.
func _choose_exit(mover: Mover) -> Vector2i:
	var ways := _ways(mover).filter(func(way: Vector2i) -> bool: return way != -mover.heading)
	if ways.is_empty():
		return -mover.heading
	return ways[_rng.randi_range(0, ways.size() - 1)]


func _step(mover: Mover, delta: float) -> void:
	var rush := OFF_SCREEN_RUSH if _cells_past_grid(mover.cell) > OFF_SCREEN_CELLS else 1.0
	mover.along += mover.speed * rush * delta
	while mover.along >= 1.0:
		mover.along -= 1.0
		mover.cell += mover.out
		mover.heading = mover.out
		mover.out = _choose_exit(mover)


func _cells_past_grid(cell: Vector2i) -> int:
	var across := maxi(maxi(-cell.x, cell.x - rules.cols + 1), 0)
	var down := maxi(maxi(-cell.y, cell.y - rules.rows + 1), 0)
	return maxi(across, down)


func _blocked(car: Mover) -> bool:
	var at := car.node.position
	for other in _cars:
		if other == car or other.heading != car.heading:
			continue
		var gap := other.node.position - at
		var ahead := gap.x * car.heading.x + gap.z * car.heading.y
		if ahead > 0.0 and gap.length() < CAR_GAP and absf(gap.x * car.heading.y) + absf(gap.z * car.heading.x) < 0.2:
			return true
	return false


## True when the next tile is a level crossing with a train at it. A mover already on the crossing
## keeps going, so nothing ever stops on the tracks.
func _waiting_for_train(mover: Mover) -> bool:
	if mover.along < CROSSING_STOP or (rules.in_bounds(mover.cell) and rules.types[rules.index_of(mover.cell)] == Rules.Tile.CROSSING):
		return false
	var next := mover.cell + mover.out
	if not rules.in_bounds(next) or rules.types[rules.index_of(next)] != Rules.Tile.CROSSING:
		return false
	return _train_near(_cell_point(next))


func _train_near(point: Vector2) -> bool:
	for line in _lines:
		for car in line.cars:
			if car.visible and Vector2(car.position.x, car.position.z).distance_to(point) < CROSSING_CLEARANCE:
				return true
	return false


func _cell_point(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x) - float(rules.cols - 1) * 0.5, float(cell.y) - float(rules.rows - 1) * 0.5)


## Drives on the right. A quadratic curve through the tile takes the corners.
func _pose(mover: Mover) -> void:
	var centre := _cell_point(mover.cell)
	var into := Vector2(mover.heading)
	var onto := Vector2(mover.out)
	var right_in := Vector2(-into.y, into.x) * mover.lane
	var right_out := Vector2(-onto.y, onto.x) * mover.lane
	var start := centre - into * 0.5 + right_in
	var finish := centre + onto * 0.5 + right_out
	var bend := centre + right_in + right_out
	if mover.out == mover.heading:
		bend = (start + finish) * 0.5
	elif mover.out == -mover.heading:
		bend = centre + into * 0.3
	var t := mover.along
	var point := start.lerp(bend, t).lerp(bend.lerp(finish, t), t)
	var tangent := bend.lerp(finish, t) - start.lerp(bend, t)
	mover.node.position = Vector3(point.x, 0.012, point.y)
	if tangent.length_squared() > 0.000001:
		mover.node.rotation.y = atan2(tangent.x, tangent.y)


## One rail line: its rounded path, its bed and sleepers along that path, and its train.
func _build_line(cells: Array) -> RailLine:
	var line := RailLine.new()
	line.curve = Curve3D.new()
	line.curve.bake_interval = 0.05
	for point: Vector2 in _rail_points(cells):
		line.curve.add_point(Vector3(point.x, RAIL_TOP, point.y))
	_build_track(line.curve)
	_dress_train(line)
	return line


## A train the way a railway would run it, as [model key, faces backward]. Only the front car is a
## cab, except on an electric set, which can end in a second cab facing the other way.
static func make_consist(rng: RandomNumberGenerator) -> Array:
	var roll := rng.randf()
	if roll < 0.4:
		var family: String = ELECTRIC_SETS[rng.randi_range(0, ELECTRIC_SETS.size() - 1)]
		var coaches: Array[String] = [family + "-b", family + "-c"]
		var train := _with_coaches([family + "-a", false], coaches, rng.randi_range(1, 3), rng)
		if train.size() >= 3 and rng.randf() < 0.5:
			train.append([family + "-a", true])
		return train
	if roll < 0.55:
		return _with_coaches([STEAM[rng.randi_range(0, STEAM.size() - 1)], false], STEAM_COACHES, rng.randi_range(2, 3), rng)
	if roll < 0.7:
		return _with_coaches(["train-diesel-box-a", false], BOX_COACHES, rng.randi_range(2, 3), rng)
	var engines: Array = DIESEL + STEAM
	var load_kinds: Array = FREIGHT_LOADS[rng.randi_range(0, FREIGHT_LOADS.size() - 1)]
	var wagons: Array[String] = []
	wagons.assign(load_kinds)
	return _with_coaches([engines[rng.randi_range(0, engines.size() - 1)], false], wagons, rng.randi_range(3, 5), rng)


## [param head] followed by [param count] cars from [param kinds], never two the same in a row.
static func _with_coaches(head: Array, kinds: Array[String], count: int, rng: RandomNumberGenerator) -> Array:
	var train: Array = [head]
	var last := ""
	for k in count:
		var pick: String = kinds[rng.randi_range(0, kinds.size() - 1)]
		if pick == last:
			pick = kinds[(kinds.find(pick) + 1) % kinds.size()]
		train.append([pick, false])
		last = pick
	return train


## Replaces the line's train with a newly drawn one, couplers touching, waiting before the line starts.
func _dress_train(line: RailLine) -> void:
	for car in line.cars:
		car.free()
	line.cars.clear()
	line.flipped.clear()
	line.offsets.clear()
	var behind := 0.0
	for part: Array in make_consist(_rng):
		var key: String = part[0]
		var backward: bool = part[1]
		var car := _vehicle("train-kit/" + key)
		car.scale = Vector3.ONE * TRAIN_SCALE
		car.visible = false
		add_child(car)
		# Train models face +Z.
		var box := car.mesh.get_aabb()
		var ahead := -box.position.z if backward else box.end.z
		var tail := -box.end.z if backward else box.position.z
		line.offsets.append(behind + ahead * TRAIN_SCALE)
		line.flipped.append(backward)
		line.cars.append(car)
		behind += (ahead - tail) * TRAIN_SCALE + CAR_COUPLING
	line.train_length = behind


## The middle of each cell, with a quarter circle through any cell where the line turns.
func _rail_points(cells: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for k in cells.size():
		var at := _cell_point(cells[k])
		if k == 0 or k == cells.size() - 1 or cells[k] - cells[k - 1] == cells[k + 1] - cells[k]:
			out.append(at)
			continue
		var into := Vector2(cells[k] - cells[k - 1])
		var onto := Vector2(cells[k + 1] - cells[k])
		var pivot := at - into * 0.5 + onto * 0.5
		for step in CORNER_POINTS + 1:
			var angle := float(step) / float(CORNER_POINTS) * PI * 0.5
			out.append(pivot - onto * 0.5 * cos(angle) + into * 0.5 * sin(angle))
	return out


func _build_track(curve: Curve3D) -> void:
	var track_model := StageViewport.load_model(MODELS % "train-kit/track")
	var source := _first_mesh(track_model)
	var length := curve.get_baked_length()
	var pieces := ceili(length / TRAIN_SCALE)
	var track_places: Array[Transform3D] = []
	var bed_places: Array[Transform3D] = []
	for k in pieces:
		var along := (float(k) + 0.5) * TRAIN_SCALE
		var at := curve.sample_baked(along)
		var yaw := _yaw_at(curve, along)
		track_places.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * TRAIN_SCALE), at))
		var cell := Vector2i(roundi(at.x + float(rules.cols - 1) * 0.5), roundi(at.z + float(rules.rows - 1) * 0.5))
		var on_road: bool = rules.in_bounds(cell) and rules.types[rules.index_of(cell)] == Rules.Tile.CROSSING
		if not on_road:
			bed_places.append(Transform3D(Basis(Vector3.UP, yaw), at + Vector3(0.0, -0.022, 0.0)))
	if source != null:
		_add_batch("Rail", source.mesh, track_places)
	var bed := BoxMesh.new()
	bed.size = Vector3(RAIL_BED_WIDTH, 0.03, TRAIN_SCALE * 1.05)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = RAIL_BED
	bed.material = paint
	_add_batch("RailBed", bed, bed_places)
	track_model.free()


func _add_batch(batch_name: String, mesh: Mesh, places: Array[Transform3D]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = places.size()
	for k in places.size():
		batch.set_instance_transform(k, places[k])
	var holder := MultiMeshInstance3D.new()
	holder.name = batch_name
	holder.multimesh = batch
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(holder)


func _first_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	for child in node.get_children():
		var found := _first_mesh(child)
		if found != null:
			return found
	return null


func _yaw_at(curve: Curve3D, along: float) -> float:
	var length := curve.get_baked_length()
	var ahead := curve.sample_baked(minf(along + 0.1, length))
	var behind := curve.sample_baked(maxf(along - 0.1, 0.0))
	return atan2(ahead.x - behind.x, ahead.z - behind.z)


## Each car on the line, or hidden while it is past either end.
func _pose_train(line: RailLine) -> void:
	var length := line.curve.get_baked_length()
	for k in line.cars.size():
		var along := line.travelled - line.offsets[k]
		var car := line.cars[k]
		car.visible = along > 0.0 and along < length
		if car.visible:
			car.position = line.curve.sample_baked(along)
			car.rotation.y = _yaw_at(line.curve, along) + (PI if line.flipped[k] else 0.0)


func _advance_trains(delta: float) -> void:
	if _lines.is_empty():
		return
	if _train_wait > 0.0:
		_train_wait -= delta
		return
	var line := _lines[_running_line]
	line.travelled += TRAIN_SPEED * delta
	_pose_train(line)
	if line.travelled - line.train_length > line.curve.get_baked_length():
		line.travelled = 0.0
		_dress_train(line)
		_pose_train(line)
		_running_line = (_running_line + 1) % _lines.size()
		_train_wait = TRAIN_GAP
