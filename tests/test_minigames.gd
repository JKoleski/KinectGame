## Headless checks for the seven activities and the base they share.
##
##     godot --headless --path . tests/test_minigames.tscn
##
## Exits 0 when everything passes, 1 otherwise, matching the other three suites
## so all four drop into the same build step.
##
## It runs as a scene rather than as a --script main loop because the minigames
## use the autoload singletons by name, and a --script main loop is compiled
## before those singletons exist. Running it as a scene is the difference
## between testing the real activities and testing a copy of them with the
## singletons stubbed out.
##
## Every activity here is completed the way a player completes it. Dwell targets
## are driven by putting the synthetic hand over the target's projected screen
## position and holding it there for the profile's own dwell duration; swipes go
## through SwipeReceiver. Nothing calls complete_objective directly, because a
## test that did would prove only that the counter counts.
##
## The claims being defended are mostly accessibility ones. There is no failure
## state and no way to reach one. Losing the player pauses rather than punishes.
## A completion fires once. And two session steps genuinely differ while sharing
## one scene and one controller, which is the load-bearing bit of the design.
extends Node

const MINIGAMES: Array[StringName] = [
	&"hydro_blockage",
	&"solar_alignment",
	&"solar_clouds",
	&"battery_storage",
	&"solar_clouds_battery",
	&"wind_alignment",
	&"wind_obstruction",
	&"smart_lighting",
]

const SCENE_DIRECTORY: String = "res://scenes/minigames/"

## Generous: a dwell is 1.4 s by default and a hold-to-align is 0.8 s, so this
## only trips when something is actually stuck.
const STEP_TIMEOUT: float = 14.0

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false
var _adapter: MouseKeyboardAdapter = null


func _ready() -> void:
	# One frame late, so the autoloads have finished building their children.
	_run.call_deferred()


func _run() -> void:
	if _ran:
		return
	_ran = true

	print("")
	print("=== City Power minigame tests ===")
	print("")

	_adapter = _find_adapter()
	if _adapter == null:
		_expect(false, "the mouse/keyboard adapter is registered")
		get_tree().quit(1)
		return

	await _test_every_minigame_has_a_scene()
	await _test_every_scene_carries_a_matching_definition()
	await _test_no_scene_carries_a_timer()
	await _test_movement_cues_fit_the_screen()

	await _test_hydro_blockage_completes()
	await _test_solar_alignment_completes()
	await _test_solar_clouds_completes()
	await _test_battery_storage_completes()
	await _test_battery_two_hand_bridge()
	await _test_solar_clouds_battery_completes()
	await _test_wind_alignment_completes()
	await _test_wind_obstruction_completes()
	await _test_smart_lighting_completes()

	await _test_the_two_cloud_steps_differ()
	await _test_there_is_no_failure_state()
	await _test_losing_the_player_pauses_rather_than_fails()
	await _test_completion_happens_once()
	await _test_input_is_off_outside_active()
	await _test_retry_is_always_available()

	_report_controller_sizes()

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(1 if _failed > 0 else 0)


# --- Scene and definition wiring ---------------------------------------------


func _test_every_minigame_has_a_scene() -> void:
	_begin("every session step resolves to a scene SceneManager can open")
	for id in MINIGAMES:
		var path := "%s%s.tscn" % [SCENE_DIRECTORY, String(id)]
		_expect(ResourceLoader.exists(path), "%s -> %s" % [String(id), path])


func _test_every_scene_carries_a_matching_definition() -> void:
	_begin("every scene's root is a MinigameController holding its own definition")
	for id in MINIGAMES:
		var game := _open(id)
		if game == null:
			continue
		_expect(game.definition != null, "%s has a definition" % String(id))
		if game.definition != null:
			_expect(game.definition.id == id, "%s definition id matches its path" % String(id))
			_expect(
				not game.definition.instruction().strip_edges().is_empty(),
				"%s has words on screen, never an icon alone" % String(id)
			)
		_close(game)


## Timers exist only when the player has asked for them. A Timer sitting in an
## activity scene is the most likely way that rule gets broken by accident.
func _test_no_scene_carries_a_timer() -> void:
	_begin("no activity ships a Timer")
	for id in MINIGAMES:
		var game := _open(id)
		if game == null:
			continue
		_expect(_count_timers(game) == 0, "%s has no Timer node" % String(id))
		_close(game)


func _test_movement_cues_fit_the_screen() -> void:
	_begin("battery route and city cabinets remain distinct, readable targets")
	var battery := _open(&"battery_storage")
	if battery == null:
		return
	await _wait_frames(4)
	var screen := get_viewport().get_visible_rect()
	var instruction := battery.get_node(^"Stage/UILayer/InstructionPanel/Panel") as Control
	var previous_right := 0.0
	var old_locale := LocalizationManager.get_locale()
	for code in ["en", "de", "pt-br"]:
		LocalizationManager.set_locale(code)
		await _wait_frames(2)
		previous_right = 0.0
		for name in ["Solar", "Battery", "City"]:
			var card := battery.get_node("RouteLayer/Route/%s" % name) as PanelContainer
			var box := card.get_global_rect()
			var label := card.get_node(^"Content/Label") as Label
			_expect(screen.encloses(box), "%s route card fits the viewport in %s" % [name, code])
			_expect(box.position.x >= previous_right, "%s route card follows the previous zone" % name)
			_expect(box.end.y < instruction.get_global_rect().position.y, "%s cue stays above instructions" % name)
			_expect(not label.text.is_empty(), "%s has a translated label in %s" % [name, code])
			previous_right = box.end.x
	LocalizationManager.set_locale(old_locale)
	await _close(battery)

	var lighting := _open(&"smart_lighting")
	if lighting == null:
		return
	await _wait_frames(3)
	var camera := lighting.get_node(^"Stage/Camera") as Camera3D
	var last_x := -INF
	for name in ["SwitchWest", "SwitchCentre", "SwitchEast"]:
		var target := lighting.get_node("Site/%s/Dwell" % name) as DwellTarget
		var point := target.screen_position(camera)
		_expect(screen.has_point(point), "%s projects on screen at %s within %s" % [name, point, screen])
		_expect(point.x - target.radius >= 0.0 and point.x + target.radius <= screen.size.x,
			"%s has its full generous target area inside the viewport" % name)
		_expect(point.x - last_x > target.radius * 1.5, "%s is visibly separated from the previous cabinet" % name)
		last_x = point.x
	await _close(lighting)


# --- Each activity, completed the way a player completes it ------------------


func _test_hydro_blockage_completes() -> void:
	_begin("hydro_blockage: two swipes per log gradually restore water and power")
	var game := _open(&"hydro_blockage")
	if game == null:
		return
	await _activate(game)

	var pieces := game.get_node(^"Site/Debris").get_children()
	_expect(pieces.size() == 6, "six pieces are staged for later days")
	var visible := 0
	for piece in pieces:
		if piece.visible:
			visible += 1
	_expect(visible == 3, "day one puts three in the water")
	_expect(_live_swipe_count(pieces) == 1, "exactly one is live at a time")
	var river := game.get_node(^"Site/RiverWater") as FlowingWater
	var producer := game.get_node(^"Producer") as EnergyProducer
	_expect(not river.flowing, "blocked intake stops the downstream water")

	for i in visible:
		var live := _live_swipe(pieces)
		if live == null:
			break
		live.receive(-1)
		await _wait_frames(4)
		if i == 0:
			_expect(river.flowing, "water begins moving after the first push")
			_expect(producer.current_efficiency > 0.0 and producer.current_efficiency < 1.0, "the first push restores some power")
		live.receive(1)
		await _wait_frames(4)

	await _wait_for_state(game, MinigameController.State.COMPLETE)
	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_expect(river.flowing, "the river below the dam is moving afterwards")
	_expect(
		(game.get_node(^"Producer") as EnergyProducer).output() > 0.0,
		"the plant is generating afterwards"
	)
	_close(game)


func _test_solar_alignment_completes() -> void:
	_begin("solar_alignment: holding the aim on the sun finishes it")
	var game := _open(&"solar_alignment")
	if game == null:
		return
	await _activate(game)

	var rotatable := game.get_node(^"Rotatable") as RotatableTarget
	_expect(not rotatable.is_aligned(), "the array starts pointed away")

	_point_at(Vector2(_normalized_for(rotatable), 0.5))
	await _wait_for_state(game, MinigameController.State.COMPLETE)

	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_expect(rotatable.is_aligned(), "the array ends up on the sun")
	_expect(
		(game.get_node(^"Producer") as EnergyProducer).current_efficiency > 0.9,
		"and generating at full efficiency"
	)
	_close(game)


func _test_solar_clouds_completes() -> void:
	_begin("solar_clouds: sweeping both clouds away finishes it")
	var game := _open(&"solar_clouds")
	if game == null:
		return
	await _activate(game)

	_expect(not (game.get_node(^"Site/Battery") as Node3D).visible, "no battery on screen")

	var clouds := game.get_node(^"Site/Clouds").get_children()
	for i in clouds.size():
		var live := _live_swipe(clouds)
		if live == null:
			break
		live.receive(1)
		await _wait_frames(4)

	await _wait_for_state(game, MinigameController.State.COMPLETE)
	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_expect(
		(game.get_node(^"Producer") as EnergyProducer).current_efficiency > 0.9,
		"the sun is back on the array"
	)
	_close(game)


func _test_solar_clouds_battery_completes() -> void:
	_begin("solar_clouds_battery: the clouds will not move, the battery does")
	var game := _open(&"solar_clouds_battery")
	if game == null:
		return
	await _activate(game)

	var battery := game.get_node(^"Site/Battery") as Node3D
	_expect(battery.visible, "the battery is on screen this time")

	var clouds := game.get_node(^"Site/Clouds").get_children()
	for cloud in clouds:
		(cloud.get_node(^"Swipe") as SwipeReceiver).receive(1)
	await _wait_frames(6)
	for cloud in clouds:
		_expect(
			not (cloud.get_node(^"Movable") as MovableTarget).has_departed(),
			"swiping does not move %s" % cloud.name
		)
	_expect(game.state == MinigameController.State.ACTIVE, "and nothing has failed")

	var storage := battery.get_node(^"Storage") as EnergyStorage
	_expect(storage.is_full(), "the battery arrives holding what step 4 put in it")

	await _dwell_on(game, battery.get_node(^"Dwell") as DwellTarget)
	await _wait_for_state(game, MinigameController.State.COMPLETE)
	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_close(game)


func _test_battery_storage_completes() -> void:
	_begin("battery_storage: hand trips carry solar power into storage, then to the city")
	var game := _open(&"battery_storage")
	if game == null:
		return
	await _activate(game)

	var battery := game.get_node(^"Site/Battery") as Node3D
	var storage := battery.get_node(^"Storage") as EnergyStorage
	var dwell := battery.get_node(^"Dwell") as DwellTarget
	var gauge := battery.get_node(^"Gauge") as BatteryGauge
	_expect(storage.is_empty(), "the battery starts empty")
	_expect(gauge.blocks() == 0, "and the gauge shows no blocks")
	_expect(not dwell.enabled, "the old passive dwell cannot charge the battery")

	for trip in 4:
		_point_at(Vector2(0.15, 0.75))
		await _wait_frames(4)
		_expect(bool(game.get("carrying_energy")), "solar zone picks up power for trip %d" % (trip + 1))
		_point_at(Vector2(0.5, 0.35))
		await _wait_frames(4)
		_expect(storage.block_count() == trip + 1, "battery gains one block after trip %d" % (trip + 1))
		_expect(int(game.get("completed_trips")) == trip + 1, "only the completed hand journey counts")
		if trip == 0:
			await _wait_frames(12)
			_expect(storage.block_count() == 1, "parking the hand on the battery cannot fill it")
	_expect(storage.is_full(), "four journeys fill the battery")
	_expect(gauge.blocks() == 4, "the gauge shows four blocks when full")
	_expect(game.progress() > 0.0 and game.state == MinigameController.State.ACTIVE,
		"one of the two actions is done and the activity is still running")

	_expect(int(game.get("phase")) == 1, "full storage changes the route to the city")
	_point_at(Vector2(0.85, 0.75))
	await _wait_for_state(game, MinigameController.State.COMPLETE)
	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_close(game)


func _test_battery_two_hand_bridge() -> void:
	_begin("battery_storage: a two-hand bridge counts once and needs a new reach")
	var game := _open(&"battery_storage")
	if game == null:
		return
	await _activate(game)
	var storage := (game.get_node(^"Site/Battery") as Node3D).get_node(^"Storage") as EnergyStorage
	var bridge := {&"left": Vector2(0.15, 0.75), &"right": Vector2(0.5, 0.35)}
	game.call("_try_two_hand_transfer", bridge)
	_expect(storage.block_count() == 1, "both hands connect solar and battery")
	game.call("_try_two_hand_transfer", bridge)
	_expect(storage.block_count() == 1, "holding that pose does not repeat the transfer")
	game.call("_try_two_hand_transfer", {&"left": Vector2(0.5, 0.5), &"right": Vector2(0.5, 0.5)})
	game.call("_try_two_hand_transfer", bridge)
	_expect(storage.block_count() == 2, "leaving and returning makes a second trip")
	_close(game)


func _test_wind_alignment_completes() -> void:
	_begin("wind_alignment: every turbine must be aimed into the same wind")
	var game := _open(&"wind_alignment")
	if game == null:
		return
	await _activate(game)

	var rotatables: Array[RotatableTarget] = [
		game.get_node(^"Rotatable0") as RotatableTarget,
		game.get_node(^"Rotatable1") as RotatableTarget,
		game.get_node(^"Rotatable2") as RotatableTarget,
	]
	var wind := rotatables[0].target_angle
	for rotatable in rotatables:
		_expect(rotatable.target_angle == wind, "%s shares the wind's target" % rotatable.name)
		_expect(not rotatable.is_aligned(), "%s starts away from the wind" % rotatable.name)

	# The arrow points downwind of the target, so what reads as "into the
	# wind" on screen and what the controller accepts can never disagree.
	var indicator := game.get_node(^"Wind")
	var offset := float(game.get("turbine_face_offset_degrees"))
	var expected_arrow := wrapf(wind + offset + 180.0, -180.0, 180.0)
	_expect(
		is_equal_approx(wrapf(float(indicator.call("get_wind_to_degrees")) - expected_arrow, -180.0, 180.0), 0.0),
		"the wind arrow agrees with the target (arrow %.0f, target %.0f)"
			% [float(indicator.call("get_wind_to_degrees")), wind]
	)

	var rotor := game.get_node(^"Site/Rotor1") as TurbineAnimation
	var slow := rotor.current_speed()

	# One hold per turbine, three turbines. A sweep past the answer completes
	# nothing: each turbine needs its own settle inside the tolerance band.
	for rotatable in rotatables:
		_point_at(Vector2(_normalized_for(rotatable), 0.5))
		await _wait_until(
			func() -> bool: return rotatable.is_aligned(),
			"%s reaches the wind" % rotatable.name
		)
	await _wait_for_state(game, MinigameController.State.COMPLETE)

	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	for rotatable in rotatables:
		_expect(rotatable.is_aligned(), "%s ends up into the wind" % rotatable.name)
	_expect(rotor.current_speed() > slow, "and the blades are turning faster than they were")
	_close(game)


func _test_wind_obstruction_completes() -> void:
	_begin("wind_obstruction: three swipes ease the branch out and restart the rotor")
	var game := _open(&"wind_obstruction")
	if game == null:
		return
	await _activate(game)

	var branch := game.get_node(^"Site/Branch") as Node3D
	var rotor := game.get_node(^"Site/Rotor") as TurbineAnimation
	_expect(is_zero_approx(rotor.current_speed()), "the jammed rotor is stopped")

	var swipe := branch.get_node(^"Swipe") as SwipeReceiver
	var movable := branch.get_node(^"Movable") as MovableTarget
	for i in 3:
		swipe.receive(-1 if i % 2 == 0 else 1)
		await _wait_frames(4)
		if i == 0:
			_expect(movable.steps_taken() == 1, "the first sweep moves the branch one step")
			_expect(not movable.has_departed(), "the branch still needs two more sweeps")
	await _wait_for_state(game, MinigameController.State.COMPLETE)

	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_expect(movable.has_departed(), "the branch has gone")
	_expect(rotor.current_speed() > 0.0, "and the rotor is turning again")
	_close(game)


func _test_smart_lighting_completes() -> void:
	_begin("smart_lighting: three districts save daylight power, then night automation relights them")
	var game := _open(&"smart_lighting")
	if game == null:
		return
	await _activate(game)

	var lamps := (game.get_node(^"Site/LampsNorth") as ModelRow).get_copies()
	lamps.append_array((game.get_node(^"Site/LampsSouth") as ModelRow).get_copies())
	_expect(lamps.size() > 0, "the row stamped some lamps")
	_expect(_lamps_lit(lamps), "they are burning in daylight, which is the waste")

	var previous_lit := _lit_count(lamps)
	var cabinets := [^"Site/SwitchWest", ^"Site/SwitchCentre", ^"Site/SwitchEast"]
	for i in cabinets.size():
		var dwell := (game.get_node(cabinets[i]) as Node3D).get_node(^"Dwell") as DwellTarget
		_expect(dwell.enabled, "district %d is active in sequence" % (i + 1))
		await _dwell_on(game, dwell)
		var lit := _lit_count(lamps)
		_expect(lit < previous_lit, "district %d switches off its own lamps" % (i + 1))
		if i < cabinets.size() - 1:
			_expect(lit > 0, "other districts stay lit until their turn")
		previous_lit = lit
	_expect(not _lamps_lit(lamps), "every district saves power after the third cabinet")

	var day_night := game.get_node(^"Stage/DayNight") as DayNightController
	await _wait_until(func() -> bool: return day_night.is_night(), "night comes in on its own")
	_expect(_lamps_lit(lamps), "and the lights come back on without being asked")

	await _wait_for_state(game, MinigameController.State.COMPLETE)
	_expect(game.state == MinigameController.State.COMPLETE, "reaches COMPLETE")
	_close(game)


# --- The claims worth defending ----------------------------------------------


## Steps 3 and 5 of the session share a scene file and a controller, and differ
## only in which MinigameDefinition they are handed. If that stops being true,
## the second scene has grown a copy of the first.
func _test_the_two_cloud_steps_differ() -> void:
	_begin("solar_clouds and solar_clouds_battery are one scene and one controller")

	var plain := load("%ssolar_clouds.tscn" % SCENE_DIRECTORY) as PackedScene
	var battery := load("%ssolar_clouds_battery.tscn" % SCENE_DIRECTORY) as PackedScene
	var a := plain.instantiate() as MinigameController
	var b := battery.instantiate() as MinigameController

	_expect(a.get_script() == b.get_script(), "both run the same controller script")
	_expect(a.definition != b.definition, "but are handed different definitions")
	_expect(a.definition.clouds_removable, "step 3's clouds can be swept away")
	_expect(not b.definition.clouds_removable, "step 5's cannot")
	_expect(b.definition.uses_stored_energy, "and step 5 is resolved from storage")
	_expect(
		_node_paths(a) == _node_paths(b),
		"and the two scenes have an identical node tree (%d nodes)" % _node_paths(a).size()
	)

	a.free()
	b.free()


## The state machine has no failure branch, and there is no signal, method or
## enum value that could carry one.
func _test_there_is_no_failure_state() -> void:
	_begin("nothing in the machine can say the player got it wrong")

	var names: Array[String] = []
	for key: String in MinigameController.State.keys():
		names.append(key)
	_expect(names.size() == 7, "the machine has seven states")
	for word in ["FAIL", "FAILED", "LOSE", "LOST", "GAME_OVER", "DEAD", "TIMEOUT"]:
		_expect(not names.has(word), "no %s state" % word)

	var game := _open(&"wind_obstruction")
	if game == null:
		return
	var signals: Array[String] = []
	for entry: Dictionary in game.get_signal_list():
		signals.append(str(entry["name"]))
	for word in ["failed", "lost", "game_over", "timed_out"]:
		_expect(not signals.has(word), "the controller has no \"%s\" signal" % word)
	_close(game)


## Stepping out of the sensor's view is not a mistake. The activity pauses with
## the instruction still up, keeps what the player has done, and says nothing.
func _test_losing_the_player_pauses_rather_than_fails() -> void:
	_begin("losing the player pauses and keeps the progress")
	var game := _open(&"hydro_blockage")
	if game == null:
		return
	await _activate(game)

	var pieces := game.get_node(^"Site/Debris").get_children()
	_live_swipe(pieces).receive(-1)
	await _wait_frames(4)
	_live_swipe(pieces).receive(1)
	await _wait_frames(4)
	var banked := game.progress()
	_expect(banked > 0.0, "one log is clear")

	InputManager.player_lost.emit()
	await _wait_frames(2)
	_expect(game.state == MinigameController.State.WAITING_FOR_PLAYER, "the activity waits")
	_expect(not game.is_input_enabled(), "with the targets switched off")
	_expect(is_equal_approx(game.progress(), banked), "and nothing lost")

	InputManager.player_detected.emit()
	await _wait_frames(2)
	_expect(game.state == MinigameController.State.ACTIVE, "coming back resumes it")
	_expect(is_equal_approx(game.progress(), banked), "still with the same progress")
	_close(game)


func _test_completion_happens_once() -> void:
	_begin("an activity finishes exactly once however hard it is pushed")
	var game := _open(&"wind_obstruction")
	if game == null:
		return
	var fired: Array[StringName] = []
	game.completed.connect(func(id: StringName) -> void: fired.append(id))
	await _activate(game)

	var swipe := (game.get_node(^"Site/Branch") as Node3D).get_node(^"Swipe") as SwipeReceiver
	for i in 3:
		swipe.receive(1)
		await _wait_frames(4)
	await _wait_for_state(game, MinigameController.State.COMPLETE)

	# Everything an over-enthusiastic player or a buggy caller might do after.
	game.complete_objective(5)
	swipe.receive(1)
	game.finish_minigame()
	await _wait_frames(3)

	_expect(fired.size() == 1, "completed fired once (%d)" % fired.size())
	_expect(game.state == MinigameController.State.COMPLETE, "and the state stayed COMPLETE")
	_close(game)


func _test_input_is_off_outside_active() -> void:
	_begin("targets are dead until the activity is running, and after it is done")
	var game := _open(&"smart_lighting", false)
	if game == null:
		return
	var cabinets := [^"Site/SwitchWest", ^"Site/SwitchCentre", ^"Site/SwitchEast"]
	var dwell := (game.get_node(cabinets[0]) as Node3D).get_node(^"Dwell") as DwellTarget
	_expect(not dwell.enabled, "before the start, the switch is off")
	_expect(not game.is_input_enabled(), "and input reports itself off")

	game.start_minigame()
	await _wait_until(func() -> bool: return game.state == MinigameController.State.ACTIVE, "it starts")
	_expect(dwell.enabled, "once running, the switch is live")

	for path in cabinets:
		await _dwell_on(game, (game.get_node(path) as Node3D).get_node(^"Dwell") as DwellTarget)
	await _wait_until(
		func() -> bool: return game.state != MinigameController.State.ACTIVE,
		"the activity leaves ACTIVE"
	)
	_expect(not game.is_input_enabled(), "after success, input is off again")
	for path in cabinets:
		_expect(not ((game.get_node(path) as Node3D).get_node(^"Dwell") as DwellTarget).enabled, "the district switch cannot be held a second time")
	_close(game)


## Retry is a normal thing a player does, not an undo of a loss. Every countable
## target resets without the activity treating it as a setback.
func _test_retry_is_always_available() -> void:
	_begin("a player can always have another go")
	var game := _open(&"hydro_blockage")
	if game == null:
		return
	await _activate(game)

	var piece := game.get_node(^"Site/Debris").get_child(0)
	var movable := piece.get_node(^"Movable") as MovableTarget
	(piece.get_node(^"Swipe") as SwipeReceiver).receive(-1)
	await _wait_frames(3)
	_expect(movable.steps_taken() == 1 and not movable.has_departed(), "one push makes progress without clearing the log")
	(piece.get_node(^"Swipe") as SwipeReceiver).receive(-1)
	await _wait_frames(3)
	_expect(movable.has_departed(), "the log went")

	movable.reset()
	_expect(not movable.has_departed(), "and comes back when asked")
	_expect(movable.steps_taken() == 0, "with its count cleared")
	_expect(game.state == MinigameController.State.ACTIVE, "the activity is unbothered")
	_close(game)


## Not an assertion, a measurement: the architectural claim is that a new
## activity is a scene plus 40 to 80 lines of controller.
func _report_controller_sizes() -> void:
	print("")
	print("- controller sizes against the 40 to 80 line claim")
	var files := [
		"res://minigames/hydro/hydro_blockage_controller.gd",
		"res://minigames/solar/solar_alignment_controller.gd",
		"res://minigames/solar/solar_cloud_controller.gd",
		"res://minigames/battery/battery_storage_controller.gd",
		"res://minigames/wind/wind_alignment_controller.gd",
		"res://minigames/wind/wind_obstruction_controller.gd",
		"res://minigames/smart_city/smart_lighting_controller.gd",
	]
	for path: String in files:
		var text := FileAccess.get_file_as_string(path)
		var total := 0
		var code := 0
		for line: String in text.split("\n"):
			total += 1
			var trimmed := line.strip_edges()
			if not trimmed.is_empty() and not trimmed.begins_with("#"):
				code += 1
		print("    %-52s %3d code, %3d total" % [path.get_file(), code, total])


# --- Helpers -----------------------------------------------------------------


## Open an activity with the session hand-back off, so a test cannot advance the
## real session out from under itself.
func _open(id: StringName, auto_start: bool = true) -> MinigameController:
	var path := "%s%s.tscn" % [SCENE_DIRECTORY, String(id)]
	if not ResourceLoader.exists(path):
		_expect(false, "%s exists" % path)
		return null
	var packed := load(path) as PackedScene
	var game := packed.instantiate() as MinigameController
	if game == null:
		_expect(false, "%s has a MinigameController at its root" % path)
		return null
	game.auto_start = auto_start
	game.hand_back_to_session = false
	add_child(game)
	return game


func _close(game: Node) -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()
	# Let the free land before the next scene installs its own camera.
	await get_tree().process_frame
	await get_tree().process_frame


func _activate(game: MinigameController) -> void:
	await _wait_until(
		func() -> bool: return game.state == MinigameController.State.ACTIVE,
		"%s becomes active" % game.name
	)


func _wait_frames(count: int) -> void:
	for i in maxi(1, count):
		await get_tree().process_frame


func _wait_until(condition: Callable, description: String) -> void:
	var deadline := Time.get_ticks_msec() + int(STEP_TIMEOUT * 1000.0)
	while not condition.call():
		await get_tree().process_frame
		if Time.get_ticks_msec() > deadline:
			_expect(false, "timed out waiting for %s" % description)
			return
	_expect(true, description)


func _wait_for_state(game: MinigameController, state: int) -> void:
	await _wait_until(
		func() -> bool: return game.state == state,
		"%s reaches %s" % [game.name, MinigameController.State.keys()[state]]
	)


## Put the synthetic hand over a target and hold it there until the shared dwell
## clock fires. This is the player's own path: screen projection, cursor claim,
## DwellDetector, DwellTarget.activated.
func _dwell_on(game: MinigameController, target: DwellTarget) -> void:
	var camera := game.get_node(^"Stage/Camera") as Camera3D
	var viewport := get_viewport()
	var size := viewport.get_visible_rect().size
	var screen := target.screen_position(camera)
	_point_at(Vector2(screen.x / size.x, 1.0 - screen.y / size.y))

	var seen := [false]
	var handle := func() -> void: seen[0] = true
	target.activated.connect(handle, CONNECT_ONE_SHOT)
	await _wait_until(func() -> bool: return seen[0], "%s activates by dwell" % String(target.target_id))
	if target.activated.is_connected(handle):
		target.activated.disconnect(handle)


func _point_at(normalized: Vector2) -> void:
	if _adapter != null:
		_adapter.set_normalized_for_test(normalized)


## The 0..1 hand position that lands a rotatable exactly on its target angle.
func _normalized_for(rotatable: RotatableTarget) -> float:
	return clampf(
		inverse_lerp(rotatable.min_angle, rotatable.max_angle, rotatable.target_angle), 0.0, 1.0
	)


func _live_swipe(pieces: Array) -> SwipeReceiver:
	for piece: Node in pieces:
		var receiver := piece.get_node(^"Swipe") as SwipeReceiver
		if receiver != null and receiver.enabled:
			return receiver
	return null


func _live_swipe_count(pieces: Array) -> int:
	var count := 0
	for piece: Node in pieces:
		var receiver := piece.get_node(^"Swipe") as SwipeReceiver
		if receiver != null and receiver.enabled:
			count += 1
	return count


func _lamps_lit(lamps: Array) -> bool:
	for lamp: Node3D in lamps:
		if not (lamp.get_node(^"Head") as Node3D).visible:
			return false
	return lamps.size() > 0


func _lit_count(lamps: Array) -> int:
	var count := 0
	for lamp: Node3D in lamps:
		if (lamp.get_node(^"Head") as Node3D).visible:
			count += 1
	return count


func _count_timers(node: Node) -> int:
	var found := 0
	if node is Timer:
		found += 1
	for child in node.get_children():
		found += _count_timers(child)
	return found


func _node_paths(root: Node) -> PackedStringArray:
	var paths := PackedStringArray()
	_collect_paths(root, root, paths)
	paths.sort()
	return paths


func _collect_paths(root: Node, node: Node, into: PackedStringArray) -> void:
	for child in node.get_children():
		into.append(str(root.get_path_to(child)))
		_collect_paths(root, child, into)


func _find_adapter() -> MouseKeyboardAdapter:
	var adapters: Variant = InputManager.get("_adapters")
	if adapters == null:
		return null
	for adapter: Variant in adapters:
		if adapter is MouseKeyboardAdapter:
			return adapter as MouseKeyboardAdapter
	return null


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
