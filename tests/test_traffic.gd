extends SceneTree

const Rules = preload("res://minigames/traffic/traffic_rules.gd")
const Config = preload("res://minigames/traffic/traffic_config.gd")
const SCENE := "res://scenes/minigames/traffic.tscn"
const FRAME := 1.0 / 30.0

var _checks := 0
var _failures := 0
var _im: Node
var _clock := 1000
var _bodies: Array = []


func _initialize() -> void:
	_check_start()
	_check_difficulties()
	_check_no_conflicts()
	_check_amber_timing()
	_check_all_red_waits()
	_check_points()
	_check_multiplier()
	_check_queue_and_box()
	_check_nobody_stands_in_the_way()
	_check_jam_loss()
	_check_pedestrians()
	_check_pedestrian_loss()
	_check_warnings_follow_the_danger()
	_check_trains()
	_check_gate_rules()
	_check_growth()
	_check_endless()
	_check_replay()
	# The scene needs the autoloads, which exist from the first frame.
	call_deferred("_run_scene")


## The sound follows the train, pauses when the round stops feeding it, and goes when the train does.
func _check_train_sound() -> void:
	var settings: GameSettings = root.get_node(^"SaveManager").call("get_settings")
	var was_difficulty := settings.difficulty
	settings.difficulty = Rules.HARD
	var game := (load(SCENE) as PackedScene).instantiate() as Control
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game._start_game()
	game._phase = game.Phase.PLAY
	game._close_overlay()
	game._handle_event({"type": &"train", "rail": 0, "seconds": 1.0, "number": 0})
	await process_frame
	_check(game._train_sounds.has(0), "a train starts its sound")
	var sound: Node2D = game._train_sounds[0]
	var rails: AudioStreamPlayer2D = sound.get_node(^"Rails")
	var whistle: AudioStreamPlayer2D = sound.get_node(^"Whistle")
	_check(rails.stream.get_length() >= 7.0 and rails.stream.loop, "the rails loop")
	_check(whistle.stream != null and whistle.stream.get_length() > 1.0, "and it has a whistle")
	_check(whistle.max_distance > rails.max_distance, "the whistle carries further than the rails")
	var start: Vector2 = game._stage.train_screen_point(0)
	game._stage._step_trains(game.rules, 0.5)
	game._follow_trains()
	var middle: Vector2 = game._stage.train_screen_point(0)
	_check(start.distance_to(middle) > 50.0, "the train moves across the screen")
	_check(sound.global_position.is_equal_approx(middle), "and the sound moves with it")
	sound._process(1.0)
	_check(rails.stream_paused, "a round that stops moving the train pauses its sound")
	game._follow_trains()
	sound._process(0.01)
	_check(not rails.stream_paused, "and picks up when the round does")
	game._stage._step_trains(game.rules, 0.6)
	_check(not game._stage.has_train(0), "the train leaves")
	game._follow_trains()
	_check(not game._train_sounds.has(0), "its sound stops following")
	_check(sound._leaving and is_instance_valid(sound), "and fades rather than cutting off")
	for i in 60:
		await process_frame
		if not is_instance_valid(sound):
			break
		OS.delay_msec(16)
	_check(not is_instance_valid(sound), "then is gone")
	game._handle_event({"type": &"train", "rail": 0, "seconds": 5.0, "number": 1})
	var second: Node2D = game._train_sounds[0]
	game._on_game_over(0)
	await process_frame
	_check(game._train_sounds.is_empty() and not is_instance_valid(second), "a round's end silences a running train")
	game.queue_free()
	await process_frame
	settings.difficulty = was_difficulty


func _run_scene() -> void:
	await _check_scene()
	await _check_real_hold()
	await _check_stage_barriers()
	await _check_stage_gates()
	await _check_train_sound()
	if _failures > 0:
		print("Traffic rules and scene: FAIL (%d of %d checks)" % [_failures, _checks])
		quit(1)
		return
	print("Traffic rules and scene: PASS (%d checks)" % _checks)
	quit(0)


## Counts instead of asserting. A bare assert() in a headless SceneTree can
## stop in the debugger and hang the run instead of failing it.
func _check(condition: bool, description: String = "") -> void:
	_checks += 1
	if condition:
		return
	_failures += 1
	var where := ""
	var stack := get_stack()
	if stack.size() > 1:
		where = " (line %d)" % int(stack[1]["line"])
	print("    FAIL  %s%s" % [description if not description.is_empty() else "check", where])


func _step_for(rules: Rules, seconds: float, dt: float = 0.05) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var t := 0.0
	while t < seconds - 0.0001 and not rules.finished:
		events.append_array(rules.step(dt))
		t += dt
	return events


func _lane(rules: Rules, road: int, index: int, dir: int) -> Rules.Lane:
	for lane in rules.get_lanes():
		if lane.road == road and lane.index == index and lane.dir == dir:
			return lane
	return null


func _vehicle(id: int, kind: StringName, u: float) -> Dictionary:
	var spec: Dictionary = Config.VEHICLES[kind]
	return {"id": id, "kind": kind, "u": u, "length": float(spec["length"]), "speed": float(spec["speed"]),
		"still": 0.0, "scored": false}


## Stops every lane's arrivals, so a test owns all the traffic on the map.
func _no_arrivals(rules: Rules) -> void:
	for lane in rules.get_lanes():
		lane.next_arrival = INF
	for c in range(rules.crossroad_count()):
		rules._crossroads[c].next_ped = INF
	rules._next_growth = INF
	for rail in rules.get_rails():
		rail.next_train = INF


## A player who serves the road with the most waiting vehicles, then whichever
## side has the most waiting pedestrians when no vehicle is waiting.
func _serve(rules: Rules) -> void:
	for c in range(rules.crossroad_count()):
		if not rules.is_built(c):
			continue
		var waiting := [0, 0]
		for lane in rules.get_lanes():
			for stop in lane.stops:
				if int(stop["crossroad"]) != c:
					continue
				waiting[lane.road] += lane.backlog.size()
				for v in lane.vehicles:
					if float(v["u"]) <= float(stop["u"]) and float(v["u"]) > float(stop["u"]) - 30.0:
						waiting[lane.road] += 1
		if rules.has_pedestrians:
			for p in rules.get_pedestrians(c):
				if int(p["state"]) == Rules.PED_WAIT:
					# A pedestrian across one road needs the other road green.
					var weight := 1 if float(p["patience"]) > 0.5 else 4
					waiting[Rules.other_road(Rules.road_of_arm(int(p["arm"])))] += weight
		if waiting[Rules.ROAD_H] > waiting[Rules.ROAD_V] + 1:
			rules.request_road(c, Rules.ROAD_H)
		elif waiting[Rules.ROAD_V] > waiting[Rules.ROAD_H] + 1:
			rules.request_road(c, Rules.ROAD_V)


func _check_start() -> void:
	var rules := Rules.new(Rules.EASY, 3)
	_check(rules.crossroad_count() == 1, "easy starts with one crossroad")
	_check(rules.get_cell(0) == Vector2i.ZERO)
	_check(rules.get_lanes().size() == 4, "one crossroad has four lanes")
	_check(rules.get_green_road(0) != Rules.ROAD_NONE, "a crossroad opens with a green")
	_check(Rules.new(Rules.NORMAL, 3, 4).crossroad_count() == 4, "one crossroad per seat")
	_check(Rules.new(Rules.NORMAL, 3, 3).crossroad_count() == 4, "seats round up to a full grid")
	var road := rules.get_green_road(0)
	var other := Rules.other_road(road)
	_check(not rules.request_road(0, road), "asking for the green road changes nothing")
	_check(rules.request_road(0, other))
	_check(not rules.request_road(0, other), "a repeat request changes nothing")
	_check(not rules.request_road(5, other), "no such crossroad")
	_check(rules.get_light(0, road) == Rules.LIGHT_GREEN)
	_check(rules.get_light(0, other) == Rules.LIGHT_RED)


func _check_difficulties() -> void:
	var easy := Rules.new(Rules.EASY, 1)
	var normal := Rules.new(Rules.NORMAL, 1)
	var hard := Rules.new(Rules.HARD, 1)
	_check(not easy.has_pedestrians and not easy.has_trains, "easy is vehicles only")
	_check(normal.has_pedestrians and not normal.has_trains, "normal adds pedestrians")
	_check(hard.has_pedestrians and hard.has_trains, "hard adds trains")
	_check(easy.get_rails().is_empty() and normal.get_rails().is_empty())
	_check(hard.get_rails().size() == 1)
	_check(int(Rules.TUNING[Rules.EASY]["max_crossroads"]) == 1, "easy stays on one crossroad")
	_check(int(Rules.TUNING[Rules.NORMAL]["max_crossroads"]) > 1)
	_check(easy.amber_seconds > normal.amber_seconds and normal.amber_seconds > hard.amber_seconds,
		"easier levels get a longer amber")


## Random players, random frame times, every difficulty, with the map growing: at
## no step may both roads show a non-red light, or traffic share a box with
## crossing traffic or with pedestrians on its zebra.
func _check_no_conflicts() -> void:
	var conflicts := 0
	var bad_transitions := 0
	var walked_into := 0
	var steps := 0
	var moved := 0
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		for trial in range(8):
			var rng := RandomNumberGenerator.new()
			rng.seed = 9000 + trial * 31 + level
			var rules := Rules.new(level, trial + 1, 1)
			rules.jam_grace = INF
			rules.ped_grace = INF
			var last_phase: Dictionary = {}
			var last_road: Dictionary = {}
			var t := 0.0
			while t < 150.0:
				var c := rng.randi_range(0, rules.crossroad_count() - 1)
				var action := rng.randi_range(0, 9)
				if action == 0:
					rules.request_road(c, Rules.ROAD_H)
				elif action == 1:
					rules.request_road(c, Rules.ROAD_V)
				var dt := rng.randf_range(0.005, 0.2)
				if rng.randf() < 0.02:
					dt = 0.9
				t += dt
				for e in rules.step(dt):
					if e["type"] == &"scored":
						moved += 1
					if e["type"] != &"signal":
						continue
					var k := int(e["crossroad"])
					var phase := int(e["phase"])
					var road := int(e["road"])
					var was: int = last_phase.get(k, Rules.PHASE_GREEN)
					var ok := true
					if phase == Rules.PHASE_GREEN:
						ok = was == Rules.PHASE_ALL_RED
					elif phase == Rules.PHASE_AMBER:
						ok = was == Rules.PHASE_GREEN and (not last_road.has(k) or road == last_road[k])
					else:
						ok = was == Rules.PHASE_AMBER and road == last_road.get(k, road)
					if not ok:
						bad_transitions += 1
					last_phase[k] = phase
					last_road[k] = road
				steps += 1
				for k in range(rules.crossroad_count()):
					if not rules.is_built(k):
						continue
					var lit := 0
					for road in [Rules.ROAD_H, Rules.ROAD_V]:
						if rules.get_light(k, road) != Rules.LIGHT_RED:
							lit += 1
					if lit > 1:
						conflicts += 1
					var h := rules.vehicles_in_box(k, Rules.ROAD_H)
					var v := rules.vehicles_in_box(k, Rules.ROAD_V)
					if h > 0 and v > 0:
						conflicts += 1
					if h > 0 and rules.pedestrians_crossing(k, Rules.ROAD_H) > 0 \
							and rules.get_light(k, Rules.ROAD_H) == Rules.LIGHT_GREEN:
						walked_into += 1
					if v > 0 and rules.pedestrians_crossing(k, Rules.ROAD_V) > 0 \
							and rules.get_light(k, Rules.ROAD_V) == Rules.LIGHT_GREEN:
						walked_into += 1
	_check(steps > 5000, "property test ran %d steps" % steps)
	_check(moved > 100, "random play still moved traffic")
	_check(conflicts == 0, "%d conflicting steps" % conflicts)
	_check(bad_transitions == 0, "%d skipped phases" % bad_transitions)
	_check(walked_into == 0, "%d steps with traffic going across walking people" % walked_into)


func _check_amber_timing() -> void:
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var rules := Rules.new(level, 5)
		_no_arrivals(rules)
		var from := rules.get_green_road(0)
		var to := Rules.other_road(from)
		_step_for(rules, rules.min_green_seconds + 0.2)
		rules.request_road(0, to)
		var amber_at := -1.0
		var red_at := -1.0
		var green_at := -1.0
		while green_at < 0.0 and rules.elapsed < 30.0:
			for e in rules.step(0.01):
				if e["type"] != &"signal":
					continue
				if int(e["phase"]) == Rules.PHASE_AMBER:
					amber_at = rules.elapsed
					_check(rules.get_light(0, from) == Rules.LIGHT_AMBER, "the old road shows amber")
					_check(rules.get_light(0, to) == Rules.LIGHT_RED)
				elif int(e["phase"]) == Rules.PHASE_ALL_RED:
					red_at = rules.elapsed
				elif int(e["phase"]) == Rules.PHASE_GREEN:
					green_at = rules.elapsed
		_check(amber_at > 0.0, "the change starts with amber")
		_check(absf(red_at - amber_at - rules.amber_seconds) < 0.03, "amber lasts %.2f s" % rules.amber_seconds)
		_check(green_at - red_at >= rules.all_red_seconds - 0.02, "all-red lasts its time")
		_check(rules.get_green_road(0) == to)

	var flip := Rules.new(Rules.NORMAL, 5)
	_no_arrivals(flip)
	var road := flip.get_green_road(0)
	flip.step(0.05)
	flip.request_road(0, Rules.other_road(road))
	flip.step(0.1)
	flip.request_road(0, road)
	_step_for(flip, 3.0)
	_check(flip.get_green_road(0) == road, "changing your mind before amber keeps the green")
	_check(flip.get_pending(0) == Rules.ROAD_NONE)


func _check_all_red_waits() -> void:
	var rules := Rules.new(Rules.NORMAL, 8)
	_no_arrivals(rules)
	_step_for(rules, 2.0)
	var road := rules.get_green_road(0)
	var other := Rules.other_road(road)
	rules.request_road(0, other)
	while rules.get_phase(0) != Rules.PHASE_ALL_RED:
		rules.step(0.01)
	var lane := _lane(rules, road, 0, 1)
	var slow := _vehicle(-1, &"big", -5.0)
	slow["speed"] = 1.0
	lane.vehicles.push_front(slow)
	_step_for(rules, rules.all_red_seconds + 1.0, 0.02)
	_check(rules.get_phase(0) == Rules.PHASE_ALL_RED, "all-red holds while the box is busy")
	while rules.vehicles_in_box(0, road) > 0 and rules.elapsed < 90.0:
		rules.step(0.05)
		_check(rules.get_green_road(0) != other, "no green across a busy box")
	_step_for(rules, 0.1)
	_check(rules.get_green_road(0) == other, "green follows once the box is empty")

	# Pedestrians still on the next road's zebra hold the green back too.
	var walkers := Rules.new(Rules.NORMAL, 8)
	_no_arrivals(walkers)
	_step_for(walkers, 2.0)
	var green := walkers.get_green_road(0)
	var next := Rules.other_road(green)
	var arm := Rules.ARM_WEST if next == Rules.ROAD_H else Rules.ARM_NORTH
	walkers.get_pedestrians(0).append({"id": -5, "arm": arm, "side": 1, "d": Rules.PED_APPROACH_METRES,
		"state": Rules.PED_CROSS, "patience": 1.0})
	walkers.request_road(0, next)
	_step_for(walkers, walkers.min_green_seconds + walkers.amber_seconds + walkers.all_red_seconds + 0.2)
	if walkers.pedestrians_crossing(0, next) > 0:
		_check(walkers.get_green_road(0) != next, "no green while people are on the zebra")
	_step_for(walkers, 6.0)
	_check(walkers.get_green_road(0) == next, "green follows once the zebra is empty")


func _check_points() -> void:
	_check(Config.POINTS_CAR == 5 and Config.POINTS_EMERGENCY == 15 and Config.POINTS_BIG == 20, "default points")
	_check(int(Config.VEHICLES[&"car"]["points"]) == Config.POINTS_CAR)
	_check(int(Config.VEHICLES[&"emergency"]["points"]) == Config.POINTS_EMERGENCY)
	_check(int(Config.VEHICLES[&"big"]["points"]) == Config.POINTS_BIG)
	for kind: StringName in [&"car", &"emergency", &"big"]:
		var rules := Rules.new(Rules.EASY, 11)
		_no_arrivals(rules)
		var green := rules.get_green_road(0)
		_lane(rules, green, 0, 1).vehicles.append(_vehicle(-1, kind, -20.0))
		var points := 0
		for e in _step_for(rules, 10.0):
			if e["type"] == &"scored":
				points = int(e["points"])
		_check(points == int(Config.VEHICLES[kind]["points"]), "%s scores its points once through" % kind)
		_check(rules.score == points and rules.vehicles_moved == 1)
		_check(int(rules.moved_by_kind[kind]) == 1)

	var waiting := Rules.new(Rules.EASY, 11)
	_no_arrivals(waiting)
	var red := Rules.other_road(waiting.get_green_road(0))
	var lane := _lane(waiting, red, 0, 1)
	lane.vehicles.append(_vehicle(-1, &"car", -30.0))
	_step_for(waiting, 10.0)
	_check(waiting.score == 0, "a red light stops a vehicle")
	_check(is_equal_approx(float(lane.vehicles[0]["u"]), -Rules.BOX_HALF), "it waits at the stop line")


func _check_multiplier() -> void:
	var rules := Rules.new(Rules.EASY, 1)
	_check(is_equal_approx(rules.multiplier(), 1.0), "the multiplier starts at 1")
	rules.elapsed = Config.MULTIPLIER_STEP_SECONDS + 0.1
	_check(is_equal_approx(rules.multiplier(), 1.0 + Config.MULTIPLIER_STEP), "surviving raises it")
	rules.elapsed = 100000.0
	_check(is_equal_approx(rules.multiplier(), Config.MULTIPLIER_MAX), "it stops at its maximum")

	var fresh := Rules.new(Rules.EASY, 1)
	_no_arrivals(fresh)
	fresh.elapsed = Config.MULTIPLIER_STEP_SECONDS * 2.0 + 0.1
	var green := fresh.get_green_road(0)
	_lane(fresh, green, 0, 1).vehicles.append(_vehicle(-1, &"big", -5.0))
	var points := 0
	var raised := false
	for e in _step_for(fresh, 8.0):
		if e["type"] == &"scored":
			points = int(e["points"])
		elif e["type"] == &"multiplier":
			raised = true
	_check(points == roundi(Config.POINTS_BIG * (1.0 + Config.MULTIPLIER_STEP * 2.0)), "points use the multiplier")
	_check(raised, "a raise is announced")


func _check_queue_and_box() -> void:
	var rules := Rules.new(Rules.NORMAL, 21)
	_no_arrivals(rules)
	var red := Rules.other_road(rules.get_green_road(0))
	var lane := _lane(rules, red, 0, 1)
	lane.vehicles.append(_vehicle(-1, &"car", -30.0))
	lane.vehicles.append(_vehicle(-2, &"car", -40.0))
	_step_for(rules, 8.0)
	var first: Dictionary = lane.vehicles[0]
	var second: Dictionary = lane.vehicles[1]
	var gap := float(first["u"]) - float(first["length"]) - float(second["u"])
	_check(gap >= Config.MIN_GAP - 0.01, "a queue keeps its gap")
	_check(rules.get_jam(0) == 2, "both count as the jam, got %d" % rules.get_jam(0))
	lane.backlog.append(&"car")
	_step_for(rules, 0.1)
	_check(rules.get_jam(0) >= 2, "the jam counts queued vehicles")

	# Two crossroads in a row: no vehicle starts across the first when the queue
	# for the second leaves it no room to clear the box.
	var row := Rules.new(Rules.NORMAL, 22, 2)
	_no_arrivals(row)
	var east := _lane(row, Rules.ROAD_H, 0, 1)
	row.request_road(1, Rules.ROAD_V)
	_step_for(row, 8.0)
	_check(row.get_green_road(1) == Rules.ROAD_V, "the far crossroad is red for the row")
	_check(row.get_green_road(0) == Rules.ROAD_H, "the near one is green for it")
	var stops := east.stops
	var near_stop := float(stops[0]["u"])
	var near_clear := float(stops[0]["clear"])
	var far_stop := float(stops[1]["u"])
	var u := far_stop
	var id := -10
	while u - 4.5 >= near_clear:
		east.vehicles.append(_vehicle(id, &"car", u))
		u -= 6.0
		id -= 1
	east.vehicles.append(_vehicle(id, &"car", near_stop - 2.0))
	_step_for(row, 6.0)
	var last: Dictionary = east.vehicles[east.vehicles.size() - 1]
	_check(float(last["u"]) <= near_stop + 0.01, "a green does not send a vehicle into a blocked box")


## Every level with random and attentive players, across trains and new crossroads:
## no vehicle ever stands in a box, on a zebra or on a track.
func _check_nobody_stands_in_the_way() -> void:
	var standing := 0
	var steps := 0
	var trains := 0
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		for trial in range(6):
			var rng := RandomNumberGenerator.new()
			rng.seed = 7000 + trial * 13 + level
			var rules := Rules.new(level, trial + 40)
			rules.jam_grace = INF
			rules.ped_grace = INF
			var t := 0.0
			while t < 260.0:
				if trial % 2 == 0:
					var c := rng.randi_range(0, rules.crossroad_count() - 1)
					if rng.randi_range(0, 19) == 0:
						rules.request_road(c, Rules.ROAD_H if rng.randf() < 0.5 else Rules.ROAD_V)
				elif int(t * 10.0) % 20 == 0:
					_serve(rules)
				for e in rules.step(0.1):
					if e["type"] == &"train":
						trains += 1
				t += 0.1
				steps += 1
				for lane in rules.get_lanes():
					for stop in lane.stops:
						for v in lane.vehicles:
							if float(v["still"]) >= 1.0 and Rules._in_box(v, stop) and _stop_in_service(rules, stop):
								standing += 1
	_check(steps > 10000 and trains > 20, "ran %d steps and %d trains" % [steps, trains])
	_check(standing == 0, "%d vehicle steps standing in a box, on a zebra or on a track" % standing)

	# A train due soon: nothing starts across a box it could not clear.
	var rules := Rules.new(Rules.HARD, 71)
	_no_arrivals(rules)
	rules.request_road(0, Rules.ROAD_H)
	_step_for(rules, 6.0)
	var east := _lane(rules, Rules.ROAD_H, 0, 1)
	var rail: Rules.Rail = rules.get_rails()[0]
	var crossroad_stop := -INF
	var rail_stop := -INF
	var rail_clear := -INF
	for stop in east.stops:
		if int(stop["crossroad"]) == 0:
			crossroad_stop = float(stop["u"])
		else:
			rail_stop = float(stop["u"])
			rail_clear = float(stop["clear"])
	rail.next_train = rules.elapsed + 1.0
	for i in range(6):
		east.vehicles.append(_vehicle(-1 - i, &"car", crossroad_stop - 1.0 - float(i) * 6.0))
	_check(_step_is_clear_of_track(rules, east, rail_stop, rail_clear), "the train never meets a vehicle")
	_check(rail.state == Rules.RAIL_TRAIN or rail.train_number > 0, "the train still ran")


## False for a stop still being built, where a queue may have been standing first.
func _stop_in_service(rules: Rules, stop: Dictionary) -> bool:
	var rail := int(stop["rail"])
	if rail >= 0:
		return rules.get_rails()[rail].built
	return rules.is_built(int(stop["crossroad"]))


## Steps through a whole train. False if a vehicle is on the track while the train runs.
func _step_is_clear_of_track(rules: Rules, lane: Rules.Lane, rail_stop: float, rail_clear: float) -> bool:
	var ok := true
	for i in range(160):
		rules.step(0.05)
		if rules.get_rails()[0].state != Rules.RAIL_TRAIN:
			continue
		for v in lane.vehicles:
			if float(v["u"]) > rail_stop and float(v["u"]) - float(v["length"]) < rail_clear:
				ok = false
	return ok


func _check_jam_loss() -> void:
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var idle := Rules.new(level, 4)
		idle.ped_grace = INF
		var reason: StringName = &""
		var overs := 0
		var first_warning := -1.0
		while not idle.finished and idle.elapsed < 600.0:
			for e in idle.step(0.1):
				if e["type"] == &"round_over":
					reason = e["reason"]
					overs += 1
			if first_warning < 0.0 and idle.jam_seconds_left() >= 0.0:
				first_warning = idle.elapsed
		_check(idle.finished and reason == Rules.REASON_JAM, "ignoring traffic loses to the jam on level %d" % level)
		_check(overs == 1, "the round ends once")
		_check(first_warning > 0.0 and idle.elapsed - first_warning >= idle.jam_grace - 0.2,
			"the jam gets its grace on level %d" % level)
		_check(idle.step(0.1).is_empty(), "a finished round stays still")
		_check(not idle.request_road(0, Rules.other_road(idle.target_road(0))), "a finished round ignores requests")

	var clock := Rules.new(Rules.EASY, 2)
	_no_arrivals(clock)
	var red := Rules.other_road(clock.get_green_road(0))
	var lane := _lane(clock, red, 0, 1)
	for i in range(clock.jam_limit):
		lane.backlog.append(&"car")
	_step_for(clock, 14.0)
	_check(clock.jam_clock > 4.0, "too big a jam runs the clock")
	_check(clock.jam_seconds_left() > 0.0 and not clock.finished)
	lane.backlog.clear()
	lane.vehicles.clear()
	var before := clock.jam_clock
	_step_for(clock, 2.0)
	_check(clock.jam_clock < before, "the clock runs back once the jam clears")
	_step_for(clock, 10.0)
	_check(clock.jam_clock == 0.0 and clock.jam_seconds_left() < 0.0)

	var hitch := Rules.new(Rules.EASY, 1)
	hitch.step(30.0)
	_check(hitch.elapsed <= Rules.MAX_FRAME + 0.001, "a frame hitch is not simulated")


func _check_pedestrians() -> void:
	_check(Config.POINTS_PEDESTRIAN > 0)
	var rules := Rules.new(Rules.NORMAL, 31)
	_no_arrivals(rules)
	_step_for(rules, 1.0)
	var green := rules.get_green_road(0)
	var same_arm := Rules.ARM_WEST if green == Rules.ROAD_H else Rules.ARM_NORTH
	var cross_arm := Rules.ARM_NORTH if green == Rules.ROAD_H else Rules.ARM_WEST
	_check(not rules.walk_open(0, same_arm), "no walking across a green road")
	_check(rules.walk_open(0, cross_arm), "walking across the red road")
	var peds := rules.get_pedestrians(0)
	peds.append({"id": -1, "arm": same_arm, "side": 1, "d": 0.0, "state": Rules.PED_APPROACH, "patience": 1.0})
	peds.append({"id": -2, "arm": cross_arm, "side": -1, "d": 0.0, "state": Rules.PED_APPROACH, "patience": 1.0})
	var crossed: Array[int] = []
	for e in _step_for(rules, 10.0):
		if e["type"] == &"crossed":
			crossed.append(int(e["id"]))
	_check(crossed == [-2], "only the pedestrian across the red road gets over")
	_check(rules.people_crossed == 1 and rules.score == Config.POINTS_PEDESTRIAN, "a crossing scores")
	_check(peds.size() == 1 and int(peds[0]["state"]) == Rules.PED_WAIT, "the other waits at the kerb")
	_check(float(peds[0]["patience"]) < 1.0, "waiting costs patience")
	rules.request_road(0, Rules.other_road(green))
	_step_for(rules, 10.0)
	_check(rules.people_crossed == 2, "a change of light lets them go")

	var pending := Rules.new(Rules.NORMAL, 31)
	_no_arrivals(pending)
	_step_for(pending, 1.0)
	var road := pending.get_green_road(0)
	var arm := Rules.ARM_NORTH if road == Rules.ROAD_H else Rules.ARM_WEST
	pending.request_road(0, Rules.other_road(road))
	_check(not pending.walk_open(0, arm), "nobody starts across while the light is about to change")

	var spawns := Rules.new(Rules.NORMAL, 33)
	spawns.jam_grace = INF
	spawns.ped_grace = INF
	spawns._next_growth = INF
	_step_for(spawns, 300.0, 0.1)
	_check(spawns.get_pedestrians(0).size() <= Config.PED_MAX_PER_CROSSROAD, "the crowd has a cap")
	_check(spawns.get_pedestrians(0).size() > 0, "pedestrians arrive on their own")
	_check(Rules.new(Rules.EASY, 33).get_pedestrians(0).is_empty())
	var easy := Rules.new(Rules.EASY, 33)
	easy.jam_grace = INF
	_step_for(easy, 60.0, 0.1)
	_check(easy.get_pedestrians(0).is_empty(), "easy has no pedestrians")


func _check_pedestrian_loss() -> void:
	var rules := Rules.new(Rules.NORMAL, 41)
	_no_arrivals(rules)
	var green := rules.get_green_road(0)
	var arm := Rules.ARM_WEST if green == Rules.ROAD_H else Rules.ARM_NORTH
	for i in range(rules.ped_limit):
		rules.get_pedestrians(0).append({"id": -1 - i, "arm": arm, "side": 1, "d": Rules.PED_APPROACH_METRES,
			"state": Rules.PED_WAIT, "patience": 0.05})
	var furious := 0
	var reason: StringName = &""
	var clock_seen := false
	var ended_at := -1.0
	while not rules.finished and rules.elapsed < 90.0:
		for e in rules.step(0.05):
			if e["type"] == &"furious":
				furious += 1
			elif e["type"] == &"round_over":
				reason = e["reason"]
				ended_at = rules.elapsed
		clock_seen = clock_seen or rules.people_seconds_left() >= 0.0
	_check(furious == rules.ped_limit, "each pedestrian turns furious once")
	_check(clock_seen, "too many furious pedestrians run the clock")
	_check(reason == Rules.REASON_PEOPLE, "they end the round")
	_check(ended_at >= rules.ped_grace, "after their grace")

	var saved := Rules.new(Rules.NORMAL, 41)
	_no_arrivals(saved)
	var green2 := saved.get_green_road(0)
	var arm2 := Rules.ARM_WEST if green2 == Rules.ROAD_H else Rules.ARM_NORTH
	for i in range(saved.ped_limit):
		saved.get_pedestrians(0).append({"id": -1 - i, "arm": arm2, "side": 1, "d": Rules.PED_APPROACH_METRES,
			"state": Rules.PED_WAIT, "patience": 0.0})
	_step_for(saved, 3.0)
	_check(saved.people_clock > 0.0)
	saved.request_road(0, Rules.other_road(green2))
	_step_for(saved, 25.0)
	_check(not saved.finished and saved.people_clock == 0.0, "letting them cross clears the clock")


func _check_warnings_follow_the_danger() -> void:
	var jam := Rules.new(Rules.EASY, 2)
	_no_arrivals(jam)
	_check(not jam.jam_warning_active() and jam.jam_seconds_left() < 0.0, "no jam, no warning")
	var lane := _lane(jam, Rules.other_road(jam.get_green_road(0)), 0, 1)
	for i in range(jam.jam_limit * 3):
		lane.backlog.append(&"car")
	_step_for(jam, 1.0)
	_check(jam.jam_warning_active(), "too big a jam warns")
	var left := jam.jam_seconds_left()
	for i in range(8):
		_step_for(jam, 0.5)
		_check(jam.jam_warning_active() and jam.jam_seconds_left() < left, "the jam warning only counts down")
		left = jam.jam_seconds_left()
	lane.backlog.clear()
	lane.vehicles.clear()
	var running := jam.jam_clock
	_step_for(jam, 0.5)
	_check(jam.jam_clock > 0.0 and jam.jam_clock < running, "the clock is still running back")
	_check(not jam.jam_warning_active() and jam.jam_seconds_left() < 0.0, "and the warning has gone")

	var crowd := Rules.new(Rules.NORMAL, 41)
	_no_arrivals(crowd)
	var green := crowd.get_green_road(0)
	var arm := Rules.ARM_WEST if green == Rules.ROAD_H else Rules.ARM_NORTH
	for i in range(crowd.ped_limit):
		crowd.get_pedestrians(0).append({"id": -1 - i, "arm": arm, "side": 1, "d": Rules.PED_APPROACH_METRES,
			"state": Rules.PED_WAIT, "patience": 0.0})
	_check(not crowd.people_warning_active(), "no clock yet, no warning")
	_step_for(crowd, 2.0)
	_check(crowd.people_warning_active(), "too many furious pedestrians warn")
	left = crowd.people_seconds_left()
	_step_for(crowd, 1.0)
	_check(crowd.people_seconds_left() < left, "the pedestrian warning counts down")
	crowd.request_road(0, Rules.other_road(green))
	while crowd.worst_furious() >= crowd.ped_limit and crowd.elapsed < 40.0:
		crowd.step(0.05)
	_check(crowd.people_clock > 0.0, "the pedestrian clock is still running back")
	_check(not crowd.people_warning_active() and crowd.people_seconds_left() < 0.0, "and their warning has gone")
	_check(not Rules.new(Rules.EASY, 41).people_warning_active(), "easy has no pedestrian warning")


func _check_gate_rules() -> void:
	var rules := Rules.new(Rules.HARD, 51)
	_no_arrivals(rules)
	var rail: Rules.Rail = rules.get_rails()[0]
	_check(not rules.rail_warning_active(0) and not rules.rail_gate_closed(0, 0), "an idle crossing is open")
	rail.next_train = rules.elapsed
	rules.step(0.05)
	_check(rail.state == Rules.RAIL_WARNING and rules.rail_warning_active(0), "the warning runs the lights")
	_check(rules.rail_gate_closed(0, 0), "and drops the gates")
	var west := _lane(rules, Rules.ROAD_H, 0, -1)
	for stop in west.stops:
		if int(stop["rail"]) == 0:
			west.vehicles.append(_vehicle(-1, &"car", float(stop["u"]) + 1.0))
	_check(not rules.rail_gate_closed(0, 0), "a gate waits for the last vehicle on either lane")
	west.vehicles.clear()
	while rail.state == Rules.RAIL_WARNING:
		rules.step(0.05)
	_check(rail.state == Rules.RAIL_TRAIN and rules.rail_warning_active(0) and rules.rail_gate_closed(0, 0),
		"the gates stay down for the train")
	while rail.state == Rules.RAIL_TRAIN:
		rules.step(0.05)
	_check(not rules.rail_warning_active(0) and not rules.rail_gate_closed(0, 0), "and rise after it")


func _check_stage_barriers() -> void:
	var rules := Rules.new(Rules.HARD, 51)
	_no_arrivals(rules)
	var stage: Variant = load("res://minigames/traffic/traffic_stage.gd").new()
	root.add_child(stage)
	stage.start_round(rules)
	var road := Rules.ROAD_H
	_check(stage.stop_barriers_up(0, road) and stage.stop_barriers_rise(0, road) == 1.0, "a red road's barrier stands")
	stage.set_light(0, road, Rules.LIGHT_GREEN)
	_check(not stage.stop_barriers_up(0, road), "green clears it at once")
	stage.sync(rules, 0.05)
	_check(stage.stop_barriers_rise(0, road) > 0.0 and stage.stop_barriers_rise(0, road) < 1.0, "and it sinks over time")
	stage.sync(rules, stage.STOP_BARRIER_SINK_SECONDS)
	_check(stage.stop_barriers_rise(0, road) == 0.0, "before the first car reaches it")
	stage.set_light(0, road, Rules.LIGHT_AMBER)
	_check(stage.stop_barriers_up(0, road), "amber brings it back, as red does")
	stage.sync(rules, stage.STOP_BARRIER_RISE_SECONDS)
	_check(stage.stop_barriers_rise(0, road) == 1.0, "it stands again")
	stage.set_light(0, road, Rules.LIGHT_RED)
	_check(stage.stop_barriers_up(0, road), "and stays up on red")

	stage.set_light(0, road, Rules.LIGHT_GREEN)
	stage.sync(rules, 1.0)
	var lane := _lane(rules, road, 0, 1)
	lane.vehicles.append(_vehicle(9001, &"car", -Rules.BOX_HALF + stage.STOP_BARRIER_AHEAD + 1.0))
	stage.set_light(0, road, Rules.LIGHT_AMBER)
	stage.sync(rules, 0.1)
	_check(stage.stop_barriers_up(0, road) and stage.stop_barriers_rise(0, road) == 0.0,
		"a barrier does not rise through a car still driving past")
	lane.vehicles.clear()
	stage.sync(rules, 0.1)
	_check(stage.stop_barriers_rise(0, road) > 0.0, "it rises once the car has gone")
	stage.sync(rules, 1.0)

	stage.reduced_motion = true
	stage.set_light(0, road, Rules.LIGHT_GREEN)
	_check(stage.stop_barriers_rise(0, road) == 0.0, "reduced motion clears it at once")
	stage.set_light(0, road, Rules.LIGHT_RED)
	_check(stage.stop_barriers_rise(0, road) == 1.0, "and raises it at once")
	stage.queue_free()
	await process_frame


func _check_stage_gates() -> void:
	var rules := Rules.new(Rules.HARD, 51)
	_no_arrivals(rules)
	var stage: Variant = load("res://minigames/traffic/traffic_stage.gd").new()
	root.add_child(stage)
	stage.start_round(rules)
	var rail: Rules.Rail = rules.get_rails()[0]
	_check(stage.gate_count(0) == 2 * rules.rows, "a gate each side of the track on every road")
	var land: Variant = load("res://minigames/traffic/traffic_land.gd").new(7, true)
	for i in range(stage.gate_count(0)):
		var at: Vector3 = stage.gate_point(0, i)
		_check(at.z < -Rules.TILE * 0.5, "a gate stands north of its road, in front of the forest")
		for x: float in [at.x, at.x + stage.Props.POST_OFFSET * signf(at.x - rail.x)]:
			var cell := Vector2i(land.PAD + roundi(x / Rules.TILE), land.PAD + roundi(at.z / Rules.TILE))
			_check(land.types[land.index_of(cell)] != land.CityRules.Tile.FOREST, "no tree stands on a gate")
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) == 0.0 and stage.gate_lamps_lit(0, 0) == [false, false], "an idle gate stands open and dark")

	rail.next_train = rules.elapsed
	rules.step(0.05)
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) > 0.0 and stage.gate_down(0, 0) < 1.0, "the warning swings the boom down")
	var seen := [false, false]
	var one_at_a_time := true
	for step in range(30):
		stage.sync(rules, 0.05)
		var lit: Array[bool] = stage.gate_lamps_lit(0, 0)
		one_at_a_time = one_at_a_time and lit[0] != lit[1]
		seen = [seen[0] or lit[0], seen[1] or lit[1]]
	_check(one_at_a_time and seen == [true, true], "the two lamps flash in turn")
	stage.sync(rules, stage.GATE_FALL_SECONDS)
	_check(stage.gate_down(0, 0) == 1.0, "the boom is across the road")
	while rail.state != Rules.RAIL_TRAIN:
		rules.step(0.05)
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) == 1.0 and stage.gate_lamps_lit(0, 0).has(true), "it stays down and flashing for the train")
	while rail.state != Rules.RAIL_IDLE:
		rules.step(0.05)
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) < 1.0 and stage.gate_lamps_lit(0, 0) == [false, false], "after the train it rises, dark")
	stage.sync(rules, stage.GATE_RISE_SECONDS)
	_check(stage.gate_down(0, 0) == 0.0, "all the way")

	stage.reduced_motion = true
	rail.next_train = rules.elapsed
	rules.step(0.05)
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) == 1.0, "reduced motion snaps the boom down")
	for step in range(30):
		stage.sync(rules, 0.05)
		_check(stage.gate_lamps_lit(0, 0) == [true, true], "and both lamps hold steady")
	while rail.state != Rules.RAIL_IDLE:
		rules.step(0.05)
	stage.sync(rules, 0.05)
	_check(stage.gate_down(0, 0) == 0.0, "and snaps it up")
	stage.queue_free()
	await process_frame


func _check_trains() -> void:
	var rules := Rules.new(Rules.HARD, 51)
	_no_arrivals(rules)
	rules.request_road(0, Rules.ROAD_H)
	_step_for(rules, 6.0)
	_check(rules.get_green_road(0) == Rules.ROAD_H)
	var rail: Rules.Rail = rules.get_rails()[0]
	var stop_u := -INF
	var west := _lane(rules, Rules.ROAD_H, 0, -1)
	for stop in west.stops:
		if int(stop["rail"]) == 0:
			stop_u = float(stop["u"])
	_check(stop_u > -INF, "the track stops the left-right road")
	_check(_lane(rules, Rules.ROAD_V, 0, 1).stops.size() == 1, "the up-down road has no track")
	west.vehicles.append(_vehicle(-1, &"car", stop_u - 40.0))
	rail.next_train = rules.elapsed
	var warned := false
	var train_seen := false
	var seconds := float(Rules.TUNING[Rules.HARD]["train_warning"]) + float(Rules.TUNING[Rules.HARD]["train_seconds"])
	var t := 0.0
	while t < seconds - 0.2:
		for e in rules.step(0.05):
			if e["type"] == &"train_warning":
				warned = true
			elif e["type"] == &"train":
				train_seen = true
		t += 0.05
		rules.request_road(0, Rules.ROAD_H)
		_check(float(west.vehicles[0]["u"]) <= stop_u + 0.01, "the level crossing holds traffic, whatever the player does")
	_check(warned and train_seen, "a warning, then the train")
	_check(rules.get_green_road(0) == Rules.ROAD_H, "the light stays green and it makes no difference")
	_step_for(rules, 3.0)
	_check(rail.state == Rules.RAIL_IDLE, "the barriers lift")
	_step_for(rules, 3.0)
	_check(float(west.vehicles[0]["u"]) > stop_u + 1.0 if not west.vehicles.is_empty() else true, "traffic moves on")

	var regular := Rules.new(Rules.HARD, 52)
	regular.jam_grace = INF
	regular.ped_grace = INF
	regular._next_growth = INF
	var trains := 0
	for e in _step_for(regular, 240.0, 0.1):
		if e["type"] == &"train":
			trains += 1
	_check(trains >= 4, "trains keep coming, got %d" % trains)


func _check_growth() -> void:
	var easy := Rules.new(Rules.EASY, 61)
	easy.jam_grace = INF
	_step_for(easy, 400.0, 0.1)
	_check(easy.crossroad_count() == 1, "easy never grows")

	var rules := Rules.new(Rules.NORMAL, 62)
	rules.jam_grace = INF
	rules.ped_grace = INF
	var grow := float(Rules.TUNING[Rules.NORMAL]["grow_seconds"])
	_step_for(rules, grow - 1.0, 0.1)
	_check(rules.crossroad_count() == 1, "no new crossroad before its time")
	var east := _lane(rules, Rules.ROAD_H, 0, 1)
	var old_end := east.end_u
	var started: Array = []
	var done: Array = []
	var waited := 0.0
	while done.is_empty() and waited < 30.0:
		for e in rules.step(0.1):
			if e["type"] == &"grow_started":
				started = e["crossroads"]
				_check(not rules.is_built(1), "a new crossroad starts as a building site")
				_check(rules.build_progress(1) < 0.1)
				_check(not rules.request_road(1, Rules.ROAD_V), "a building site has no lights to switch")
			elif e["type"] == &"grow_done":
				done = e["crossroads"]
		waited += 0.1
	_check(started == [1] and done == [1], "the second crossroad is built")
	_check(rules.is_built(1) and rules.get_cell(1) == Vector2i(1, 0))
	_check(rules.get_green_road(1) == Rules.ROAD_H, "it opens green for the road already running")
	_check(east.end_u > old_end, "the road now runs further")
	_check(_lane(rules, Rules.ROAD_V, 1, 1) != null and _lane(rules, Rules.ROAD_V, 1, 1).open, "a new road opens")
	_check(east.stops.size() == 2, "the row stops at both crossroads")

	var sizes: Array[int] = [rules.crossroad_count()]
	var more := 0.0
	while more < grow * 4.0 + 60.0:
		_serve(rules)
		_step_for(rules, 1.0, 0.1)
		more += 1.0
		if rules.built_count() != sizes[sizes.size() - 1]:
			sizes.append(rules.built_count())
	_check(sizes == [2, 4, 6], "the map grows 1, 2, 4, 6 (got %s)" % str(sizes))
	_check(rules.crossroad_count() == 6, "it stops at the difficulty's maximum")
	var full_cells := {}
	for c in range(rules.crossroad_count()):
		full_cells[rules.get_cell(c)] = true
	_check(full_cells.size() == 6 and full_cells.has(Vector2i(2, 1)), "every road crosses at a crossroad")

	var hard := Rules.new(Rules.HARD, 63)
	hard.jam_grace = INF
	hard.ped_grace = INF
	for i in range(400):
		_serve(hard)
		_step_for(hard, 1.0, 0.1)
	_check(hard.get_rails().size() == 2, "a third column brings a second track")

	# A queue standing on the site holds the opening, and new vehicles stay off it.
	var held := Rules.new(Rules.NORMAL, 64)
	_no_arrivals(held)
	held.request_road(0, Rules.ROAD_V)
	_step_for(held, 6.0)
	_check(held.get_green_road(0) == Rules.ROAD_V, "the row is red at the first crossroad")
	var west := _lane(held, Rules.ROAD_H, 0, -1)
	for i in range(9):
		west.vehicles.append(_vehicle(-1 - i, &"car", -Rules.BOX_HALF - float(i) * 6.0))
	held.jam_grace = INF
	held._next_growth = held.elapsed
	_step_for(held, Config.BUILD_SECONDS + 2.0)
	_check(held.crossroad_count() == 2 and not held.is_built(1), "the site waits for the queue on it")
	held.request_road(0, Rules.ROAD_H)
	_step_for(held, 30.0)
	_check(held.is_built(1), "the crossroad opens once the queue has gone")


## An attentive player lasts well past the time an idle one fails, and the round
## has no time limit of its own.
func _check_endless() -> void:
	var report := ""
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var worst := INF
		var total := 0.0
		for s in range(4):
			var rules := Rules.new(level, 100 + s)
			var t := 0.0
			while not rules.finished and t < 900.0:
				_serve(rules)
				rules.step(0.2)
				t += 0.2
			worst = minf(worst, rules.elapsed)
			total += rules.elapsed
		var idle := Rules.new(level, 100)
		while not idle.finished and idle.elapsed < 900.0:
			idle.step(0.2)
		report += " level %d: bot worst %.0f s mean %.0f s, idle %.0f s;" % [level, worst, total / 4.0, idle.elapsed]
		_check(worst > idle.elapsed + 60.0, "playing well beats doing nothing on level %d" % level)
		_check(idle.elapsed > 40.0, "an idle player is not out at once on level %d" % level)
	print("    balance:%s" % report)


func _check_replay() -> void:
	var one := Rules.new(Rules.HARD, 77)
	var two := Rules.new(Rules.HARD, 77)
	for i in range(1500):
		if i % 70 == 0:
			for rules: Rules in [one, two]:
				rules.request_road(0, Rules.other_road(rules.target_road(0)))
		one.step(0.1)
		two.step(0.1)
	_check(one.score == two.score and one.elapsed == two.elapsed, "a replay scores the same")
	_check(one.vehicles_moved == two.vehicles_moved and one.people_crossed == two.people_crossed)
	var other := Rules.new(Rules.HARD, 78)
	for i in range(600):
		other.step(0.1)
	_check(one.score != other.score or one.vehicles_moved != other.vehicles_moved, "another seed differs")


## The scene on a stand-in Kinect v1: no hand shapes, so only holds and keys drive it.
func _check_scene() -> void:
	var packed := load(SCENE) as PackedScene
	_check(packed != null, "the scene loads")
	if packed == null:
		return
	var im := root.get_node(^"UTFKctInputManager")
	var save := root.get_node(^"SaveManager")
	var saved_level: int = save.get_settings().difficulty
	save.get_settings().difficulty = Rules.HARD
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	var saved_tracked = im.get("_tracked")
	var game := packed.instantiate() as Control
	root.add_child(game)
	await process_frame
	await process_frame
	_check(game._overlay != null, "the title card shows first")
	_check(game.get_node_or_null("TrafficStage3D") != null, "the 3D stage is built")
	_check(game._t("title") != "ui.traffic.title", "the title resolves to words, not its key")
	_check(game._t("game_over_hint").count("%d") == 1)
	_check(game._shows_hand_cursors(), "the hand shows in solo play")

	game._start_game()
	_check(game._running and game._phase == game.Phase.READY_CHECK, "a round starts with the readiness check")
	_check(game.rules.crossroad_count() == 1, "solo play starts with one crossroad")
	_check(game.rules.difficulty == Rules.HARD, "the round reads the saved difficulty")

	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(Vector3(-0.2, 0.4, 1.8), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(Vector3(0.2, 0.4, 1.8), tracked))
	im.set_test_hand_states_supported(false)
	im.set_test_bodies([state])
	im.set("_active", null)
	im.set("_state", state)
	im.set("_tracked", true)
	_check(not im.supports_hand_states(), "the stand-in sensor reports no hand shapes")
	game._phase = game.Phase.PLAY
	_check(game._is_round_live(), "the round is live")
	_check(not game.has_method("_feed_raise"), "raising a hand is gone")

	var green: int = game.rules.get_green_road(0)
	var red: int = Rules.other_road(green)
	game._pointers = {&"right": game._signal_rect(0, green).get_center()}
	_check(game._signal_under(&"right") == &"", "the light already green is not a target")
	game._pointers = {&"right": game._signal_rect(0, red).get_center()}
	_check(game._signal_under(&"right") == game._signal_id(0, red), "the red light is")
	game._on_signal_dwell_completed(&"right", game._signal_id(0, red))
	_check(game.rules.get_pending(0) == red, "a hold on a light asks for its road")
	for i in range(240):
		game._on_round_process(0.05)
		if game.rules.get_green_road(0) == red:
			break
	_check(game.rules.get_green_road(0) == red, "the hold changes the light")
	_check(game._stage.get_light(0, red) == Rules.LIGHT_GREEN, "the post shows green")
	_check(game._stage.get_light(0, green) == Rules.LIGHT_RED, "the other post shows red")
	_check(game._stage.arrows_showing(0, red), "arrows run on the road that has green")
	_check(not game._stage.arrows_showing(0, green), "and not on the road that has red")
	_check(not game._stage.stop_barriers_up(0, red), "the road with green has no stop barrier")
	_check(game._stage.stop_barriers_up(0, green), "the road with red has one")
	var rect: Rect2 = game._signal_rect(0, Rules.ROAD_H)
	_check(rect.size.x >= game.SIGNAL_TARGET_MIN, "the target is hand sized")
	var h_point: Vector3 = game._stage.post_point(0, Rules.ROAD_H)
	var v_point: Vector3 = game._stage.post_point(0, Rules.ROAD_V)
	_check(absf(h_point.z) < absf(v_point.z) and absf(h_point.x) > absf(v_point.x),
		"each light stands by its own road: left-right by the side arm, up-down by the bottom arm")
	_check(game._stage.post_count(0) == 2, "a light on each road")
	_check(not rect.intersects(game._signal_rect(0, Rules.ROAD_V)), "the two targets do not overlap")

	game._feed_closed_hands(true)
	_check(game._closed.is_empty(), "no hand shapes are read without support")

	var key := InputEventKey.new()
	key.keycode = KEY_LEFT if game.rules.get_green_road(0) == Rules.ROAD_V else KEY_UP
	key.pressed = true
	game._pointers = {}
	game._input(key)
	_check(game.rules.get_pending(0) != Rules.ROAD_NONE, "the arrow keys ask for a road")

	# Grow to the full map through the real events, then play some of it.
	game.rules.jam_grace = INF
	game.rules.ped_grace = INF
	var grown := 0
	var trains := 0
	var ran := 0.0
	while game.rules.built_count() < 6 and ran < 700.0:
		_serve(game.rules)
		for e in game.rules.step(0.25):
			if e["type"] == &"grow_started":
				grown += 1
			elif e["type"] == &"train":
				trains += 1
			if e["type"] != &"round_over":
				game._handle_event(e)
		game._stage.sync(game.rules, 0.25)
		ran += 0.25
	_check(game.rules.built_count() == 6, "the map fills out")
	_check(grown == 3, "three rounds of building")
	_check(trains > 0, "trains ran")
	_check(game._stage.vehicle_count() > 0, "vehicles are on the road")
	_check(game._stage.person_count() > 0, "pedestrians are on the street")
	game._on_frame(0.05)
	await process_frame
	var tiny := INF
	for c in range(game.rules.crossroad_count()):
		for road in [Rules.ROAD_H, Rules.ROAD_V]:
			tiny = minf(tiny, game._signal_rect(c, road).size.x)
	_check(tiny >= game.SIGNAL_TARGET_MIN, "lights stay hand sized on the full map")

	game.rules.jam_grace = 0.1
	for lane in game.rules.get_lanes():
		for i in range(game.rules.jam_limit):
			lane.backlog.append(&"car")
	for i in range(10):
		if game._running:
			game._on_round_process(0.1)
	_check(not game._running and game._round_over, "too big a jam ends the round")
	_check(game._overlay != null, "the result card shows")
	_check(game.rules.lost_reason == Rules.REASON_JAM)

	save.get_settings().difficulty = saved_level
	im.set_test_bodies(null)
	im.set_test_hand_states_supported(true)
	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.set("_tracked", saved_tracked)
	game.queue_free()
	await process_frame


## The module's real input step on a stand-in Kinect v1 body: a hand held on a red
## light charges a module hold, which switches the light. Only the cursor point is
## set by hand, through _pointers, because the game's _process is off.
func _check_real_hold() -> void:
	_im = root.get_node(^"UTFKctInputManager")
	var saved_active = _im.get("_active")
	var settings = root.get_node(^"SaveManager").get_settings()
	var saved_level: int = settings.difficulty
	settings.difficulty = Rules.EASY
	_im.set("_active", null)
	_im.set_process(false)
	_im.set_test_kinect_available(true)
	_im.set_test_hand_states_supported(false)
	_bodies = [_hold_body()]
	_input_step(10)
	_check(_im.is_hand_pointing(&"right"), "the test body points with its right hand")
	var game := (load(SCENE) as PackedScene).instantiate() as Control
	root.add_child(game)
	game.set_process(false)
	await process_frame
	game._start_game()
	game._phase = game.Phase.PLAY
	game._close_overlay()
	_check(game._is_round_live(), "the round is live on the test body")

	var green: int = game.rules.get_green_road(0)
	var red: int = Rules.other_road(green)
	var on_green: Vector2 = game._signal_rect(0, green).get_center()
	var on_red: Vector2 = game._signal_rect(0, red).get_center()
	_hold(game, on_green, 40)
	_check(_im.get_hand_owner(&"right") == &"", "a hand on the green light charges nothing")
	_check(game.rules.get_pending(0) == Rules.ROAD_NONE, "and asks for nothing")

	_hold(game, on_red, 6)
	_check(_im.get_hand_owner(&"right") == game._signal_id(0, red), "a hand on the red light charges a hold")
	_check(game.rules.get_pending(0) == Rules.ROAD_NONE, "a short touch does not switch")
	var frames := 6
	while game.rules.get_pending(0) == Rules.ROAD_NONE and frames < 90:
		_hold(game, on_red, 1)
		frames += 1
	_check(game.rules.get_pending(0) == red, "holding on the red light asks for its road")
	var seconds := float(frames) * FRAME
	_check(absf(seconds - Config.SIGNAL_HOLD_SECONDS) < 0.2, "the hold takes the configured time, took %.2f s" % seconds)
	_check(_im.get_hand_owner(&"right") == &"", "the hold lets go once it fires")

	game._release_holds_with_prefix(game.SIGNAL_PREFIX)
	game.queue_free()
	await process_frame

	# One big signal: one target that flips the road, once per hold.
	settings.traffic_one_signal = true
	var big := (load(SCENE) as PackedScene).instantiate() as Control
	root.add_child(big)
	big.set_process(false)
	await process_frame
	big._start_game()
	big._phase = big.Phase.PLAY
	big._close_overlay()
	_check(big._stage.post_count(0) == 0, "no separate lights with the big signal")
	var first: int = big.rules.get_green_road(0)
	var on_big: Vector2 = big._signal_rect(0, Rules.ROAD_NONE).get_center()
	_hold(big, on_big, 90)
	_check(big.rules.get_pending(0) == Rules.other_road(first), "holding the big signal asks for the other road")
	_hold(big, on_big, 60)
	_check(big.rules.get_pending(0) == Rules.other_road(first), "a hand left there does not flip it back")
	_hold(big, Vector2(-500.0, -500.0), 4)
	_hold(big, on_big, 40)
	_check(big.rules.target_road(0) == first, "lifting the hand and holding again flips it back")
	big._release_holds_with_prefix(big.SIGNAL_PREFIX)
	big.queue_free()
	await process_frame
	settings.traffic_one_signal = false
	settings.difficulty = saved_level
	_im.set_test_bodies(null)
	_im.set_test_clock(-1)
	_im.set_test_kinect_available(false)
	_im.set_test_hand_states_supported(true)
	_im.set("_active", saved_active)
	_im.set_process(true)


func _hold(game: Control, point: Vector2, frames: int) -> void:
	for i in range(frames):
		_input_step(1)
		game._pointers = {&"right": point}
		game._update_signal_holds(game._is_round_live())


func _input_step(frames: int) -> void:
	for i in range(frames):
		_clock += 33
		_im.set_test_clock(_clock)
		_im.set_test_bodies(_bodies)
		_im.step_roster_for_test(FRAME)


func _hold_body() -> UTFKctPlayerInputState:
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	state.body_id = 101
	state.source_id = &"kinect_v1"
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	for entry in [
		[UTFKctGenericJoint.Id.HEAD, Vector3(0.0, 0.60, 2.2)],
		[UTFKctGenericJoint.Id.TORSO, Vector3(0.0, 0.20, 2.2)],
		[UTFKctGenericJoint.Id.HIP_CENTER, Vector3(0.0, 0.0, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_LEFT, Vector3(-0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.SHOULDER_RIGHT, Vector3(0.18, 0.45, 2.2)],
		[UTFKctGenericJoint.Id.HAND_LEFT, Vector3(-0.20, 0.0, 2.1)],
		[UTFKctGenericJoint.Id.HAND_RIGHT, Vector3(0.20, 0.80, 2.0)],
	]:
		state.set_joint(entry[0], UTFKctJointData.create(entry[1], tracked))
	return state
