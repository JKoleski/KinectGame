## Headless checks for the gameplay components and the world layer.
##
##     godot --headless --path . tests/test_components.tscn
##
## Exits 0 when everything passes, 1 otherwise, matching tests/test_input.gd so
## both drop into the same build step.
##
## This one runs as a scene rather than as a --script main loop, because the
## components under test use the autoload singletons by name and a --script main
## loop is compiled before those singletons exist. Running it as a scene is the
## difference between testing the real components and testing a copy of them
## with the singletons stubbed out.
##
## What is being defended here is mostly accessibility, not correctness in the
## usual sense. A push must travel a fixed distance no matter how the player
## moved. A rotation tolerance must stay generous. A completion must fire once,
## because firing twice would advance the session past an activity the player
## never saw. Those are the tests that would catch a well-meaning change.
##
extends Node

var _access: Node
var _game: Node
var _input: Node

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false

var _holder: Node


func _ready() -> void:
	# One frame late, so the autoloads have finished building their children and
	# the tree is idle, exactly as tests/test_input.gd does.
	_run.call_deferred()


func _run() -> void:
	if _ran:
		return
	_ran = true

	var root := get_tree().root
	_access = root.get_node(^"AccessibilityManager")
	_game = root.get_node(^"GameManager")
	_input = root.get_node(^"InputManager")

	_holder = Node.new()
	_holder.name = "TestHolder"
	root.add_child(_holder)

	print("")
	print("=== City Power component tests ===")
	print("")

	_test_rotatable_maps_normalized_range()
	_test_rotatable_tolerance_is_generous()
	_test_rotatable_sensitivity_pivots_about_centre()
	_test_rotatable_drives_yaw_only()
	_test_movable_moves_a_fixed_distance()
	_test_movable_clears_after_its_steps()
	_test_energy_network_totals()
	_test_energy_network_survives_zero_demand()
	_test_energy_network_powers_by_priority()
	_test_energy_network_feeds_game_manager()
	_test_storage_charges_discharges_and_clamps()
	_test_storage_reports_blocks_without_colour()
	_test_completion_fires_once_and_only_once()
	_test_completion_reset_allows_retry()
	_test_producer_output_and_active()
	_test_swipe_receiver_filters_direction()
	_test_dwell_target_claims_and_releases_the_cursor()
	_test_dwell_target_enforces_the_radius_floor()
	_test_screen_radius_is_the_same_wherever_the_camera_is()
	_test_target_behind_the_camera_is_never_hittable()
	_test_highlighting_one_model_leaves_its_neighbours_alone()
	_test_renewable_site_problem_and_restore()
	_test_city_building_lit_state_differs_by_more_than_brightness()
	_test_day_night_respects_reduced_motion()
	_test_city_scene_loads_and_reserves_a_ui_layer()

	_holder.free()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


# --- RotatableTarget ---------------------------------------------------------


## The headline aiming claim: the player's whole calibrated range, whatever its
## physical size, sweeps the whole angle range.
func _test_rotatable_maps_normalized_range() -> void:
	_begin("normalized 0..1 maps across the whole angle range")

	var rot := RotatableTarget.new()
	rot.min_angle = -75.0
	rot.max_angle = 75.0
	rot.target_angle = 0.0
	_holder.add_child(rot)

	rot.set_from_normalized(0.0)
	_expect_near(rot.current_angle, -75.0, "0.0 is the minimum angle")
	rot.set_from_normalized(1.0)
	_expect_near(rot.current_angle, 75.0, "1.0 is the maximum angle")
	rot.set_from_normalized(0.5)
	_expect_near(rot.current_angle, 0.0, "0.5 is the middle")
	rot.set_from_normalized(0.25)
	_expect_near(rot.current_angle, -37.5, "0.25 is a quarter of the way")

	rot.set_from_normalized(-4.0)
	_expect_near(rot.current_angle, -75.0, "below 0 stops at the stop")
	rot.set_from_normalized(9.0)
	_expect_near(rot.current_angle, 75.0, "above 1 stops at the stop")

	rot.set_from_normalized(1.0)
	_expect_near(rot.get_normalized(), 1.0, "the aim reads back where it was put")

	rot.free()


func _test_rotatable_tolerance_is_generous() -> void:
	_begin("alignment tolerance is generous and reported honestly")

	var rot := RotatableTarget.new()
	rot.min_angle = -75.0
	rot.max_angle = 75.0
	rot.target_angle = 30.0
	rot.success_tolerance = 22.0
	_holder.add_child(rot)

	var reached := [0]
	var lost := [0]
	rot.target_reached.connect(func() -> void: reached[0] += 1)
	rot.target_lost.connect(func() -> void: lost[0] += 1)

	rot.set_angle(30.0)
	_expect(rot.is_aligned(), "dead on target counts")
	_expect_near(rot.alignment_score(), 1.0, "and scores 1.0")
	_expect(reached[0] == 1, "target_reached fired once on arrival")

	rot.set_angle(51.0)
	_expect(rot.is_aligned(), "21 degrees off still counts with a 22 degree tolerance")
	_expect_near(rot.error_degrees(), 21.0, "the error is reported as it is")
	_expect(reached[0] == 1, "staying aligned does not re-announce")

	rot.set_angle(60.0)
	_expect(not rot.is_aligned(), "30 degrees off does not count")
	_expect(lost[0] == 1, "target_lost fired once on leaving")
	_expect(rot.alignment_score() > 0.0, "but the score is still above zero, not a failure")

	rot.set_angle(-75.0)
	_expect_near(rot.alignment_score(), 0.3, "the far end scores low without going negative")

	rot.free()


func _test_rotatable_sensitivity_pivots_about_centre() -> void:
	_begin("input sensitivity scales about the middle, never off centre")

	var rot := RotatableTarget.new()
	rot.min_angle = -50.0
	rot.max_angle = 50.0
	rot.input_sensitivity = 0.5
	_holder.add_child(rot)

	rot.set_from_normalized(0.5)
	_expect_near(rot.current_angle, 0.0, "the middle is still the middle")
	rot.set_from_normalized(1.0)
	_expect_near(rot.current_angle, 25.0, "half sensitivity reaches half as far")
	rot.set_from_normalized(0.0)
	_expect_near(rot.current_angle, -25.0, "symmetrically on the other side")

	rot.free()


## Yaw and nothing else. A panel that also pitched or rolled would be a second
## axis for the player to control, which the interaction vocabulary does not have.
func _test_rotatable_drives_yaw_only() -> void:
	_begin("rotation drives yaw on a Node3D and leaves the other axes alone")

	var visual := Node3D.new()
	visual.name = "Visual"
	visual.rotation_degrees = Vector3(11.0, 0.0, -7.0)
	_holder.add_child(visual)

	var rot := RotatableTarget.new()
	rot.visual_path = NodePath("../Visual")
	rot.min_angle = -75.0
	rot.max_angle = 75.0
	_holder.add_child(rot)

	rot.set_angle(42.0)
	_expect_near(visual.rotation_degrees.y, 42.0, "the visual turned about the vertical axis")
	_expect_near(visual.rotation_degrees.x, 11.0, "pitch was left where it was")
	_expect_near(visual.rotation_degrees.z, -7.0, "and so was roll")

	rot.set_from_normalized(0.0)
	_expect_near(visual.rotation_degrees.y, -75.0, "the whole reach still sweeps the whole range")

	rot.free()
	visual.free()


# --- MovableTarget -----------------------------------------------------------


## The accessibility rule made concrete. push() has no magnitude to give, and
## anything that tried to add one would have to change this test first.
func _test_movable_moves_a_fixed_distance() -> void:
	_begin("a push travels a fixed distance regardless of the input")

	var mover := MovableTarget.new()
	mover.step_distance = 1.5
	mover.push_axis = Vector3.RIGHT
	mover.steps_to_clear = 99
	mover.travel_time = 0.0
	_holder.add_child(mover)

	mover.push(1)
	_expect_near(mover.total_offset().x, 1.5, "one push is one step distance")

	# Bigger and smaller "inputs" than the first. Only the sign may be read.
	mover.push(50)
	_expect_near(mover.total_offset().x, 3.0, "a big number moves the same step")
	mover.push(1)
	_expect_near(mover.total_offset().x, 4.5, "a small number moves the same step")

	mover.push(-1)
	_expect_near(mover.total_offset().x, 3.0, "the other direction is the same step back")
	mover.push(-900)
	_expect_near(mover.total_offset().x, 1.5, "magnitude is ignored going back too")

	var before := mover.steps_taken()
	mover.push(0)
	_expect(mover.steps_taken() == before, "a zero push does nothing at all")

	# The axis is a direction, never a second distance: a long push_axis must
	# not make the step longer.
	mover.push_axis = Vector3(0.0, 0.0, 12.0)
	mover.push(1)
	_expect_near(mover.total_offset().z, 1.5, "an exaggerated axis still steps one distance")
	_expect_near(mover.travelled(), Vector3(1.5, 0.0, 1.5).length(), "and the travel is the sum of the steps")

	mover.reset()
	_expect_near(mover.total_offset().length(), 0.0, "reset puts it back")
	_expect(mover.steps_taken() == 0, "and forgets the pushes")

	mover.free()


func _test_movable_clears_after_its_steps() -> void:
	_begin("a thing departs after the steps it was given, once")

	var mover := MovableTarget.new()
	mover.step_distance = 100.0
	mover.steps_to_clear = 2
	mover.travel_time = 0.0
	_holder.add_child(mover)

	var departures := [0]
	var moves: Array[int] = []
	mover.departed.connect(func() -> void: departures[0] += 1)
	mover.moved.connect(func(step: int) -> void: moves.append(step))

	mover.push(1)
	_expect(departures[0] == 0, "one push of two is not clear yet")
	_expect(mover.steps_remaining() == 1, "one step still to go")
	mover.push(1)
	_expect(departures[0] == 1, "the second push clears it")
	mover.push(1)
	mover.push(1)
	_expect(departures[0] == 1, "further pushes change nothing")
	_expect(moves == ([1, 2] as Array[int]), "moved counted the steps in order")

	mover.free()


# --- EnergyNetwork -----------------------------------------------------------


func _test_energy_network_totals() -> void:
	_begin("the network sums producers against demand and clamps 0..1")

	var net := _make_network()
	var producer := _add_producer(net, 100.0, 0.5)
	_add_consumer(net, 100.0, 0)
	net.recalculate()

	_expect_near(net.get_generation(), 50.0, "generation is maximum times efficiency")
	_expect_near(net.get_demand(), 100.0, "demand is the sum of what is wanted")
	_expect_near(net.get_city_energy(), 0.5, "half fed is half lit")
	_expect_near(net.get_surplus(), -50.0, "the shortfall is reported as negative")

	producer.current_efficiency = 1.0
	net.recalculate()
	_expect_near(net.get_city_energy(), 1.0, "meeting demand is full")

	producer.maximum_output = 400.0
	net.recalculate()
	_expect_near(net.get_generation(), 400.0, "generation can exceed demand")
	_expect_near(net.get_city_energy(), 1.0, "but city energy clamps at 1.0")
	_expect_near(net.get_surplus(), 300.0, "the surplus is still visible")

	producer.active = false
	net.recalculate()
	_expect_near(net.get_city_energy(), 0.0, "switching the producer off blacks it out")

	net.free()


## A city scene opened before any building is placed has no demand at all. The
## division that would be a crash lives here.
func _test_energy_network_survives_zero_demand() -> void:
	_begin("zero demand does not divide by zero")

	var net := _make_network()
	net.recalculate()
	_expect_near(net.get_city_energy(), 1.0, "nothing wanted is nothing unmet")
	_expect_near(net.get_demand(), 0.0, "demand really is zero")
	_expect_near(net.get_surplus(), 0.0, "and the surplus is zero, not infinite")
	_expect(is_finite(net.get_city_energy()), "the result is a finite number")

	_add_producer(net, 250.0, 1.0)
	net.recalculate()
	_expect_near(net.get_city_energy(), 1.0, "generation with no demand stays at 1.0")
	_expect(is_finite(net.get_city_energy()), "still finite with generation present")

	var consumer := _add_consumer(net, 0.0, 0)
	net.recalculate()
	_expect_near(net.get_city_energy(), 1.0, "a consumer wanting nothing is harmless")
	_expect(consumer.powered, "and it counts as powered")

	net.free()


func _test_energy_network_powers_by_priority() -> void:
	_begin("a short city feeds its important buildings first")

	var net := _make_network()
	_add_producer(net, 30.0, 1.0)
	var school := _add_consumer(net, 25.0, 5)
	var tower := _add_consumer(net, 25.0, 1)
	net.recalculate()

	_expect(school.powered, "the higher priority building is lit")
	_expect(not tower.powered, "the lower priority one waits")
	_expect_near(net.get_city_energy(), 0.6, "and the meter shows the shortfall")

	net.free()


func _test_energy_network_feeds_game_manager() -> void:
	_begin("the network is what GameManager reports as city energy")

	var seen: Array[float] = []
	var handler := func(value: float) -> void: seen.append(value)
	_game.connect("city_energy_changed", handler)

	var net := _make_network()
	net.feed_game_manager = true
	_add_producer(net, 50.0, 1.0)
	_add_consumer(net, 100.0, 0)
	net.recalculate()

	_expect_near(float(_game.get_city_energy()), 0.5, "GameManager took the network's number")
	_expect(seen.size() >= 1 and is_equal_approx(seen[-1], 0.5), "and announced it once")

	_game.disconnect("city_energy_changed", handler)
	net.feed_game_manager = false
	net.free()


# --- EnergyStorage -----------------------------------------------------------


func _test_storage_charges_discharges_and_clamps() -> void:
	_begin("storage fills, empties, and stops at both ends")

	var store := EnergyStorage.new()
	store.capacity = 100.0
	store.charge_rate = 40.0
	store.discharge_rate = 30.0
	_holder.add_child(store)

	var filled := [0]
	var emptied := [0]
	store.filled.connect(func() -> void: filled[0] += 1)
	store.emptied.connect(func() -> void: emptied[0] += 1)

	store.charge(1.0)
	_expect_near(store.stored_energy, 40.0, "one second of charge is one charge rate")
	_expect_near(store.fill_ratio(), 0.4, "the fill ratio follows")

	store.charge(1.0)
	_expect_near(store.stored_energy, 80.0, "charging accumulates")

	store.charge(10.0)
	_expect_near(store.stored_energy, 100.0, "charging stops at capacity")
	_expect(store.is_full(), "and the battery says it is full")
	_expect(filled[0] == 1, "filled fired once, not once per frame")

	store.charge(5.0)
	_expect_near(store.stored_energy, 100.0, "charging a full battery changes nothing")
	_expect(filled[0] == 1, "and does not re-announce")

	var got := store.discharge(1.0)
	_expect_near(got, 30.0, "one second of discharge delivers one discharge rate")
	_expect_near(store.stored_energy, 70.0, "and comes out of the store")

	got = store.discharge(10.0)
	_expect_near(got, 70.0, "a drained battery delivers only what it had")
	_expect_near(store.stored_energy, 0.0, "and stops at empty, never negative")
	_expect(store.is_empty(), "the battery says it is empty")
	_expect(emptied[0] == 1, "emptied fired once")

	got = store.discharge(5.0)
	_expect_near(got, 0.0, "an empty battery delivers nothing")
	_expect_near(store.stored_energy, 0.0, "and still does not go negative")

	store.free()


func _test_storage_reports_blocks_without_colour() -> void:
	_begin("battery level is a block count, readable with no colour vision")

	var store := EnergyStorage.new()
	store.capacity = 100.0
	_holder.add_child(store)

	_expect(store.block_count() == 0, "empty is zero blocks")
	store.add_energy(50.0)
	_expect(store.block_count() == 2, "half is two of four blocks")
	store.add_energy(50.0)
	_expect(store.block_count() == 4, "full is four blocks")
	_expect_near(store.add_energy(20.0), 0.0, "a full battery accepts nothing more")

	store.free()


# --- CompletionTrigger -------------------------------------------------------


## Firing twice would advance the session past an activity the player never saw.
func _test_completion_fires_once_and_only_once() -> void:
	_begin("completion fires once and only once")

	var trigger := CompletionTrigger.new()
	trigger.required_count = 3
	_holder.add_child(trigger)

	var fired := [0]
	var progress: Array[int] = []
	trigger.completed.connect(func() -> void: fired[0] += 1)
	trigger.progress_changed.connect(func(done: int, _req: int) -> void: progress.append(done))

	trigger.report()
	trigger.report()
	_expect(fired[0] == 0, "two of three is not done")
	_expect_near(trigger.progress(), 2.0 / 3.0, "progress reads two thirds")

	trigger.report()
	_expect(fired[0] == 1, "the third report completes it")

	trigger.report()
	trigger.report(5)
	_expect(fired[0] == 1, "further reports do not complete it again")
	_expect(progress == ([1, 2, 3] as Array[int]), "and stop counting past done")

	trigger.report(0)
	trigger.report(-4)
	_expect(fired[0] == 1, "zero and negative reports are ignored")

	trigger.free()


func _test_completion_reset_allows_retry() -> void:
	_begin("reset lets the player go again")

	var trigger := CompletionTrigger.new()
	trigger.required_count = 1
	_holder.add_child(trigger)

	var fired := [0]
	trigger.completed.connect(func() -> void: fired[0] += 1)

	trigger.report()
	_expect(fired[0] == 1, "it completed")
	trigger.reset()
	_expect(not trigger.is_complete(), "reset clears the done flag")
	trigger.report()
	_expect(fired[0] == 2, "and the next run completes on its own merit")

	trigger.free()


# --- Other components --------------------------------------------------------


func _test_producer_output_and_active() -> void:
	_begin("a producer is its maximum times its efficiency, and nothing else")

	var producer := EnergyProducer.new()
	producer.maximum_output = 80.0
	_holder.add_child(producer)

	var announced: Array[float] = []
	producer.output_changed.connect(func(v: float) -> void: announced.append(v))

	producer.current_efficiency = 0.25
	_expect_near(producer.output(), 20.0, "a quarter efficiency is a quarter of maximum")
	producer.current_efficiency = 4.0
	_expect_near(producer.output(), 80.0, "efficiency clamps at 1.0")
	producer.current_efficiency = -2.0
	_expect_near(producer.output(), 0.0, "and at 0.0")
	producer.current_efficiency = 1.0
	producer.active = false
	_expect_near(producer.output(), 0.0, "an inactive producer makes nothing")
	_expect(announced.size() == 5, "every change was announced exactly once")

	_expect(producer.is_in_group(EnergyProducer.GROUP), "it registered itself by group")

	producer.free()


func _test_swipe_receiver_filters_direction() -> void:
	_begin("a swipe receiver takes only the directions it accepts")

	var receiver := SwipeReceiver.new()
	receiver.accepts = SwipeReceiver.Accept.RIGHT
	_holder.add_child(receiver)

	var got: Array[int] = []
	receiver.swiped.connect(func(d: int) -> void: got.append(d))

	receiver.receive(-1)
	receiver.receive(1)
	_expect(got == ([1] as Array[int]), "a right-only receiver ignores a left swipe")

	receiver.accepts = SwipeReceiver.Accept.BOTH
	receiver.receive(-1)
	_expect(got == ([1, -1] as Array[int]), "and takes both once told to")

	receiver.enabled = false
	receiver.receive(1)
	_expect(got.size() == 2, "a disabled receiver takes nothing")

	receiver.free()


## The target must never time anything itself. All it does is claim and release
## the one dwell clock that lives in InputManager.
func _test_dwell_target_claims_and_releases_the_cursor() -> void:
	_begin("a dwell target claims the shared cursor and lets go again")

	var camera := _make_camera(Vector3(0.0, 0.0, 12.0))

	var target := DwellTarget.new()
	target.target_id = &"test_target"
	target.auto_track_cursor = false
	target.radius = 140.0
	_holder.add_child(target)
	target.global_position = Vector3.ZERO

	var centre := camera.unproject_position(target.global_position)

	_expect(String(_input.get_cursor_owner()).is_empty(), "nobody owns the cursor to begin with")

	target.feed_cursor(centre + Vector2(20.0, 20.0))
	_expect(target.is_focused(), "the cursor inside the radius is focus")
	_expect(_input.get_cursor_owner() == &"test_target", "and the target took the claim")

	target.feed_cursor(centre + Vector2(900.0, 900.0))
	_expect(not target.is_focused(), "the cursor outside is not focus")
	_expect(String(_input.get_cursor_owner()).is_empty(), "and the claim was released")

	target.feed_cursor(centre)
	target.enabled = false
	_expect(String(_input.get_cursor_owner()).is_empty(), "disabling also releases the claim")

	target.free()
	camera.free()


func _test_dwell_target_enforces_the_radius_floor() -> void:
	_begin("a dwell target below 140 px is raised to the floor")

	var target := DwellTarget.new()
	target.target_id = &"tiny_target"
	target.auto_track_cursor = false
	target.radius = 40.0
	_holder.add_child(target)

	_expect_near(target.radius, 140.0, "the radius was raised")
	_expect_near(target.screen_radius, 140.0, "and the hit test uses it, in pixels")

	target.free()


## The accessibility claim behind screen-space picking: the number of pixels a
## player has to be accurate to must not change when the camera does. A world
## space sphere would make the same target far easier up close.
func _test_screen_radius_is_the_same_wherever_the_camera_is() -> void:
	_begin("a target's hit radius stays 140 px however far away the camera is")

	var target := Interactable.new()
	target.auto_track_cursor = false
	target.screen_radius = 140.0
	_holder.add_child(target)
	# Off the cameras' aim point on purpose: a target dead centre projects to the
	# middle of the screen from any distance and would hide a real difference.
	target.global_position = Vector3(1.5, 0.4, 0.0)

	var near_camera := _make_camera(Vector3(0.0, 4.0, 9.0))
	var far_camera := _make_camera(Vector3(0.0, 18.0, 42.0))

	var near_centre := target.screen_position(near_camera)
	var far_centre := target.screen_position(far_camera)
	_expect(not near_centre.is_equal_approx(far_centre),
		"the two cameras really do project it to different places")

	for offset: float in [0.0, 60.0, 139.0]:
		var probe := Vector2(offset, 0.0)
		_expect(target.contains_cursor(near_centre + probe, near_camera),
			"%.0f px off centre is a hit up close" % offset)
		_expect(target.contains_cursor(far_centre + probe, far_camera),
			"%.0f px off centre is a hit far away too" % offset)

	for offset: float in [141.0, 400.0]:
		var probe := Vector2(offset, 0.0)
		_expect(not target.contains_cursor(near_centre + probe, near_camera),
			"%.0f px off centre is a miss up close" % offset)
		_expect(not target.contains_cursor(far_centre + probe, far_camera),
			"%.0f px off centre is a miss far away too" % offset)

	# The world distance 140 px buys is genuinely different at the two cameras,
	# which is exactly the drift this design absorbs.
	var near_world := _world_radius_at(target, near_camera)
	var far_world := _world_radius_at(target, far_camera)
	_expect(far_world > near_world * 2.0,
		"140 px covers much more world far away (%.2f vs %.2f units)" % [far_world, near_world])

	target.free()
	near_camera.free()
	far_camera.free()


func _test_target_behind_the_camera_is_never_hittable() -> void:
	_begin("a target behind the camera cannot be hit")

	var camera := _make_camera(Vector3(0.0, 0.0, 12.0))

	var target := Interactable.new()
	target.auto_track_cursor = false
	target.screen_radius = 140.0
	_holder.add_child(target)
	target.global_position = Vector3(0.0, 0.0, 40.0)

	_expect(camera.is_position_behind(target.global_position), "it is behind the lens")
	_expect(not target.is_on_screen(camera), "so the target says it is not on screen")
	# unproject_position still hands back a plausible looking point for it, which
	# is the trap this guard exists for.
	var ghost := camera.unproject_position(target.global_position)
	_expect(not target.contains_cursor(ghost, camera),
		"and the point it projects to is not a hit")

	target.global_position = Vector3.ZERO
	_expect(target.contains_cursor(camera.unproject_position(Vector3.ZERO), camera),
		"back in front of the camera it is hittable again")

	target.free()
	camera.free()


## Every model in a Kenney pack shares one colormap material. Writing emission
## onto it would light up the whole city, so the highlight must go onto a copy.
func _test_highlighting_one_model_leaves_its_neighbours_alone() -> void:
	_begin("highlighting one model does not tint every other copy of it")

	var packed := load("res://assets/models/commercial/building-a.glb") as PackedScene
	_expect(packed != null, "a Kenney building loads")
	if packed == null:
		return

	var lit_building := packed.instantiate() as Node3D
	lit_building.name = "Highlighted"
	_holder.add_child(lit_building)
	var neighbour := packed.instantiate() as Node3D
	neighbour.name = "Neighbour"
	_holder.add_child(neighbour)

	var lit_meshes := Highlightable.collect_meshes(lit_building)
	var other_meshes := Highlightable.collect_meshes(neighbour)
	_expect(lit_meshes.size() > 0 and other_meshes.size() > 0, "both have meshes")
	if lit_meshes.is_empty() or other_meshes.is_empty():
		return

	var shared_mesh := lit_meshes[0].mesh
	_expect(shared_mesh == other_meshes[0].mesh, "and they share one mesh resource")
	var shared_material := shared_mesh.surface_get_material(0)
	_expect(shared_material != null, "with a material on it")

	var highlight := Highlightable.new()
	highlight.visual_path = NodePath("../Highlighted")
	_holder.add_child(highlight)
	highlight.highlight()

	var own := lit_meshes[0].get_surface_override_material(0) as StandardMaterial3D
	_expect(own != null, "the highlighted model got its own material")
	_expect(own != shared_material, "which is not the shared one")
	_expect(own != null and own.emission_enabled, "and it is the copy that lights up")

	_expect(other_meshes[0].get_surface_override_material(0) == null,
		"the neighbour was left with no override at all")
	if shared_material is StandardMaterial3D:
		_expect(not (shared_material as StandardMaterial3D).emission_enabled,
			"and the shared pack material was never written to")

	highlight.unhighlight()
	_expect(own != null and not own.emission_enabled, "unhighlighting puts the copy back")

	highlight.free()
	lit_building.free()
	neighbour.free()


func _test_renewable_site_problem_and_restore() -> void:
	_begin("a site asks for attention, then produces once it is fixed")

	var site := RenewableSite.new()
	site.site_id = &"test_site"
	site.display_name = "Test site"
	site.associated_minigames = [&"test_minigame"] as Array[StringName]
	site.broken_output = 0.0
	site.restored_output = 35.0
	site.producer_path = NodePath("Producer")

	var producer := EnergyProducer.new()
	producer.name = "Producer"
	producer.maximum_output = 50.0
	site.add_child(producer)
	_holder.add_child(site)

	var activated: Array[StringName] = []
	var resolved: Array[StringName] = []
	site.problem_activated.connect(func(id: StringName) -> void: activated.append(id))
	site.problem_resolved.connect(func(id: StringName) -> void: resolved.append(id))

	_expect(site.handles_minigame(&"test_minigame"), "the site owns its activity")
	_expect(not site.handles_minigame(&"something_else"), "and only its own")
	_expect_near(producer.output(), 0.0, "a broken site makes nothing")

	site.activate_problem()
	site.activate_problem()
	_expect(site.problem_active, "the problem is live")
	_expect(activated.size() == 1, "and announced once, not once per call")

	site.resolve_problem()
	_expect(not site.problem_active, "fixing it stops the asking")
	_expect(resolved == ([&"test_site"] as Array[StringName]), "and says which site")
	_expect_near(producer.output(), 35.0, "the site now produces its restored output")
	_expect(site.is_in_group(RenewableSite.GROUP), "the site registered itself by group")

	site.free()


## Lit and unlit must differ by more than brightness. Emission carries the
## brightness half; the roof mark swaps a solid block for a hollow ring, which is
## what survives colour blindness, a washed-out projector and low vision. This
## test exists to stop anyone reducing it to "turn the glow down".
func _test_city_building_lit_state_differs_by_more_than_brightness() -> void:
	_begin("a lit building changes shape as well as brightness")

	var model := load("res://assets/models/commercial/building-a.glb") as PackedScene
	_expect(model != null, "the building model loads")
	if model == null:
		return

	var building := CityBuilding.new()
	building.model = model
	building.model_scale = 2.0
	building.energy_required = 25.0
	building.priority = 3
	building.fade_time = 0.0
	_holder.add_child(building)

	var consumer := building.get_consumer()
	_expect(consumer != null, "it holds an energy consumer")
	_expect_near(consumer.energy_required, 25.0, "that wants what the building wants")
	_expect(consumer.priority == 3, "at the building's priority")

	var mark := building.get_node_or_null(^"StatusMark") as MeshInstance3D
	_expect(mark != null, "it built a status mark")
	if mark == null:
		return

	_expect(not building.is_lit(), "an unpowered building starts dark")
	_expect(building.status_mark_state() == 0, "showing the hollow ring")
	var dark_mesh := mark.mesh
	_expect(dark_mesh is TorusMesh, "which really is a ring, not a dimmer block")

	var meshes := Highlightable.collect_meshes(building.get_node(^"Model"))
	_expect(meshes.size() > 0, "and the model is in the tree")
	var material := meshes[0].get_surface_override_material(0) as StandardMaterial3D
	_expect(material != null, "with its own material, not the shared pack one")
	_expect(material != null and material.emission_energy_multiplier <= 0.0,
		"and no emission while it is dark")

	consumer.powered = true
	_expect(building.is_lit(), "powering it lights it")
	_expect(material != null and material.emission_energy_multiplier > 0.0,
		"the windows now emit")
	_expect(building.status_mark_state() == 1, "and the mark became solid")
	_expect(mark.mesh != dark_mesh, "the mark is a different mesh entirely")
	_expect(mark.mesh is BoxMesh, "a solid block")

	# Shape, not only colour: the two states must not be the same silhouette.
	var dark_size := (dark_mesh as TorusMesh).outer_radius * 2.0
	var lit_size := (mark.mesh as BoxMesh).size.x
	_expect(dark_size > 0.0 and lit_size > 0.0, "both marks have a real footprint")

	consumer.powered = false
	_expect(building.status_mark_state() == 0, "turning the power off brings the ring back")

	building.free()


func _test_day_night_respects_reduced_motion() -> void:
	_begin("day and night does not drift when reduced motion is on")

	var profile: AccessibilityProfile = _access.get_profile()
	var was_reduced: bool = profile.reduced_motion

	var holder := WorldEnvironment.new()
	holder.name = "TestEnvironment"
	holder.environment = Environment.new()
	holder.environment.background_mode = Environment.BG_COLOR
	_holder.add_child(holder)

	var sun := DirectionalLight3D.new()
	sun.name = "TestSun"
	_holder.add_child(sun)

	profile.reduced_motion = true
	_access.set_profile(profile)

	var day_night := DayNightController.new()
	day_night.environment_path = NodePath("../TestEnvironment")
	day_night.light_path = NodePath("../TestSun")
	day_night.transition_time = 2.0
	day_night.auto_cycle = false
	_holder.add_child(day_night)

	day_night.set_night(true)
	_expect_near(day_night.phase, 1.0, "night lands immediately, with no easing")
	_expect(not day_night.is_processing(), "and nothing is left animating")
	_expect(day_night.is_night(), "the controller reports night")
	_expect(holder.environment.background_color.is_equal_approx(day_night.night_sky),
		"the sky took the night colour")
	_expect(sun.light_energy < day_night.day_light_energy,
		"and the sun dimmed with it")
	var night_pitch := sun.rotation_degrees.x

	day_night.set_night(false)
	_expect_near(day_night.phase, 0.0, "and day comes back the same way")
	_expect(not day_night.is_processing(), "still with nothing animating")
	_expect(not is_equal_approx(sun.rotation_degrees.x, night_pitch),
		"the sun swung back up, so the cue is not brightness alone")

	# A free-running cycle is exactly the drifting background movement reduced
	# motion exists to stop, so turning it on must not start it.
	day_night.auto_cycle = true
	_access.set_profile(profile)
	_expect(not day_night.is_processing(), "auto cycling stays off under reduced motion")

	profile.reduced_motion = false
	_access.set_profile(profile)
	day_night.auto_cycle = false
	day_night.set_night(true)
	_expect(day_night.phase < 1.0, "without reduced motion it eases instead")
	_expect(day_night.is_processing(), "and keeps processing until it arrives")

	day_night.snap_phase(0.0)
	profile.reduced_motion = was_reduced
	_access.set_profile(profile)
	day_night.free()
	sun.free()
	holder.free()


func _test_city_scene_loads_and_reserves_a_ui_layer() -> void:
	_begin("the city scene loads and leaves the UI layer empty for the UI")

	var packed := load("res://scenes/city.tscn") as PackedScene
	_expect(packed != null, "scenes/city.tscn loads")
	if packed == null:
		return

	var city := packed.instantiate() as CityController
	_expect(city != null, "its root is a CityController")
	if city == null:
		return
	_holder.add_child(city)

	var layer := city.get_ui_layer()
	_expect(layer != null, "there is a UILayer to mount into")
	_expect(layer != null and layer.get_child_count() == 0, "and it is empty, as promised")

	var sites := city.get_sites()
	_expect(sites.size() == 5, "five renewable sites are on the map (got %d)" % sites.size())
	for id: StringName in [&"hydro", &"solar", &"battery", &"wind", &"smart_city"]:
		_expect(city.get_site(id) != null, "the %s site is present" % String(id))

	_expect(city.get_energy_network() != null, "the energy network is wired")
	_expect(city.get_day_night() != null, "the day and night controller is wired")
	_expect(city.get_camera() != null, "there is a Camera3D to project targets against")

	# Pitch and distance are what hold a target's pixel size steady between
	# sites, so the offset the camera keeps from whatever it is looking at must
	# be one constant vector.
	var offset := city.camera_back_offset()
	_expect(offset.length() > 0.5, "the camera sits back from what it looks at")
	for site_id: StringName in [&"hydro", &"solar", &"battery", &"wind", &"smart_city"]:
		var here := city.get_site(site_id)
		_expect(here.camera_focus_point() is Vector3, "%s has a 3D focus point" % String(site_id))
	_expect(city.camera_back_offset().is_equal_approx(offset),
		"and that offset never changes, whichever site is in view")

	var buildings := city.get_tree().get_nodes_in_group(EnergyConsumer.GROUP)
	_expect(buildings.size() >= 6, "the city has a cluster of consumers (got %d)" % buildings.size())

	# End to end on the real scene: a city nobody has fixed yet is dark, and
	# fixing every site brings it all the way up. If a site's restored output is
	# ever retuned, this is the test that notices.
	var net := city.get_energy_network()
	_expect_near(net.get_generation(), 0.0, "an unfixed city generates nothing")
	_expect(net.get_demand() > 0.0, "but it wants something (%.0f)" % net.get_demand())
	_expect_near(net.get_city_energy(), 0.0, "so the meter reads empty")
	for building: Node in buildings:
		_expect(not (building as EnergyConsumer).powered, "and nothing is powered yet")
		break

	for site: RenewableSite in city.get_sites():
		site.resolve_problem()
	net.recalculate()
	_expect_near(net.get_city_energy(), 1.0, "fixing every site lights the whole city")
	var dark := 0
	for building: Node in buildings:
		if not (building as EnergyConsumer).powered:
			dark += 1
	_expect(dark == 0, "with no building left dark (got %d)" % dark)

	city.free()


# --- Helpers -----------------------------------------------------------------


## A camera looking at the origin. This works headless: unproject_position is
## arithmetic on the viewport size and the camera transform, not a render.
func _make_camera(position: Vector3) -> Camera3D:
	var camera := Camera3D.new()
	_holder.add_child(camera)
	camera.look_at_from_position(position, Vector3.ZERO, Vector3.UP)
	return camera


## How many world units one screen_radius buys at this camera, measured by
## walking the target sideways until it stops being a hit.
func _world_radius_at(target: Interactable, camera: Camera3D) -> float:
	var centre := target.screen_position(camera)
	var home := target.global_position
	var distance := 0.0

	while distance < 200.0:
		distance += 0.05
		target.global_position = home + Vector3(distance, 0.0, 0.0)
		if not target.contains_cursor(centre, camera):
			break
	target.global_position = home
	return distance


func _make_network() -> EnergyNetwork:
	var net := EnergyNetwork.new()
	net.feed_game_manager = false
	net.auto_collect = false
	_holder.add_child(net)
	return net


func _add_producer(net: EnergyNetwork, maximum: float, efficiency: float) -> EnergyProducer:
	var producer := EnergyProducer.new()
	producer.maximum_output = maximum
	net.add_child(producer)
	producer.current_efficiency = efficiency
	net.register_producer(producer)
	return producer


func _add_consumer(net: EnergyNetwork, required: float, priority: int) -> EnergyConsumer:
	var consumer := EnergyConsumer.new()
	consumer.energy_required = required
	consumer.priority = priority
	net.add_child(consumer)
	net.register_consumer(consumer)
	return consumer


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)


func _expect_near(value: float, target: float, description: String) -> void:
	_expect(absf(value - target) < 0.001, "%s (got %.4f)" % [description, value])
