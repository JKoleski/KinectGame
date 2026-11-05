## The moving part of the city: cars and people on the streets, and trains on the rail lines.
## Nothing here touches the rules. Calm mode (reduced motion or pause) leaves them standing.
extends Node3D

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const StageViewport = preload("res://minigames/common/stage_viewport.gd")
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
const TRAIN_SPACING := 0.88
const RAIL_BED := Color("6f655c")
const RAIL_BED_WIDTH := 0.62
const RAIL_TOP := 0.012
## A mover waits short of a level crossing while a train is this close to it.
const CROSSING_CLEARANCE := 1.3
## How far into its tile a mover walks before it waits for a crossing.
const CROSSING_STOP := 0.3
## Points on the quarter circle that rounds a rail's corner.
const CORNER_POINTS := 6
const FREIGHT: Array[String] = ["train-diesel-a", "train-carriage-box", "train-carriage-container-red",
	"train-carriage-tank", "train-carriage-coal"]
const PASSENGER: Array[String] = ["train-electric-subway-a", "train-electric-subway-a", "train-electric-subway-a"]
const LOCOMOTIVE: Array[String] = ["train-locomotive-a", "train-carriage-box", "train-carriage-coal"]


class Mover extends RefCounted:
	var node: Node3D
	var tile := -1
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
	var travelled := 0.0


var rules: Rules
var _cars: Array[Mover] = []
var _people: Array[Mover] = []
var _rng := RandomNumberGenerator.new()
var _lines: Array[RailLine] = []
## Only one train runs at a time, so two can never meet where their lines cross.
var _running_line := 0
var _train_wait := 0.0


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
		if Vector2(rules.cell_of(person.tile)).distance_to(centre) <= 3.5:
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
	car.node = StageViewport.load_model(MODELS % ("car-kit/" + CARS[_rng.randi_range(0, CARS.size() - 1)]))
	car.node.scale = Vector3.ONE * CAR_SCALE
	car.lane = CAR_LANE
	car.speed = CAR_SPEED * _rng.randf_range(0.85, 1.1)
	add_child(car.node)
	_enter(car, streets[_rng.randi_range(0, streets.size() - 1)])
	return car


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
	var ways := _ways(tile)
	mover.tile = tile
	mover.heading = ways[_rng.randi_range(0, ways.size() - 1)]
	mover.along = _rng.randf()
	mover.out = _choose_exit(tile, mover.heading)
	_pose(mover)


func _ways(tile: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var cell := rules.cell_of(tile)
	for way: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		var next := cell + way
		if rules.in_bounds(next) and Rules._is_road(rules.types[rules.index_of(next)]):
			out.append(way)
	return out


## Any way on except straight back, unless the street ends here.
func _choose_exit(tile: int, heading: Vector2i) -> Vector2i:
	var ways := _ways(tile).filter(func(way: Vector2i) -> bool: return way != -heading)
	if ways.is_empty():
		return -heading
	return ways[_rng.randi_range(0, ways.size() - 1)]


func _step(mover: Mover, delta: float) -> void:
	mover.along += mover.speed * delta
	while mover.along >= 1.0:
		mover.along -= 1.0
		mover.tile = rules.index_of(rules.cell_of(mover.tile) + mover.out)
		mover.heading = mover.out
		mover.out = _choose_exit(mover.tile, mover.heading)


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
	if mover.along < CROSSING_STOP or rules.types[mover.tile] == Rules.Tile.CROSSING:
		return false
	var next := rules.cell_of(mover.tile) + mover.out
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
	var centre := _cell_point(rules.cell_of(mover.tile))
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
	var sets: Array = [FREIGHT, PASSENGER, LOCOMOTIVE]
	var parts: Array = sets[_rng.randi_range(0, sets.size() - 1)]
	for part: String in parts:
		var car := StageViewport.load_model(MODELS % ("train-kit/" + part))
		car.scale = Vector3.ONE * TRAIN_SCALE
		add_child(car)
		line.cars.append(car)
	return line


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
		var along := line.travelled - float(k) * TRAIN_SPACING
		var car := line.cars[k]
		car.visible = along > 0.0 and along < length
		if car.visible:
			car.position = line.curve.sample_baked(along)
			car.rotation.y = _yaw_at(line.curve, along)


func _advance_trains(delta: float) -> void:
	if _lines.is_empty():
		return
	if _train_wait > 0.0:
		_train_wait -= delta
		return
	var line := _lines[_running_line]
	line.travelled += TRAIN_SPEED * delta
	_pose_train(line)
	if line.travelled - float(line.cars.size()) * TRAIN_SPACING > line.curve.get_baked_length():
		line.travelled = 0.0
		_pose_train(line)
		_running_line = (_running_line + 1) % _lines.size()
		_train_wait = TRAIN_GAP
