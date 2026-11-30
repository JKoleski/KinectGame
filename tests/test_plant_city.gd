extends SceneTree

const Rules = preload("res://minigames/plant_city/plant_city_rules.gd")
const Catalog = preload("res://minigames/plant_city/plant_city_catalog.gd")
const CLOSED := UTFKctPlayerInputState.HAND_STATE_CLOSED
const OPEN := UTFKctPlayerInputState.HAND_STATE_OPEN
## The pointer a headless run has: the mouse drives the right hand.
const HAND := &"right"

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_check_items()
	_check_generator()
	_check_every_city_can_be_won()
	_check_cooling()
	_check_rails_block_cooling()
	_check_outline_and_rails()
	_check_stock()
	_check_undo()
	_check_balance()
	_check_round_end()
	_check_heat_waves()
	_check_stars()
	call_deferred("_check_scene")


func _finish() -> void:
	if _failures > 0:
		print("test_plant_city: %d of %d checks FAILED" % [_failures, _checks])
		quit(1)
		return
	print("test_plant_city: all %d checks passed" % _checks)
	quit(0)


func _check_scene() -> void:
	var im = root.get_node(^"UTFKctInputManager")
	# Loaded here, not preloaded: the shell names autoloads that a -s script's
	# constants compile before.
	var _phases: Dictionary = load("res://minigames/common/minigame_base.gd").Phase
	var packed := load("res://scenes/minigames/plant_city.tscn") as PackedScene
	_check(packed != null, "the scene loads")
	if packed == null:
		_finish()
		return
	_check_road_pieces(load("res://minigames/plant_city/plant_city_stage.gd"))
	_check_catalog()
	_check_shared_models(load("res://minigames/plant_city/plant_city_life.gd"))
	await _check_picking(packed, _phases)

	root.get_node(^"SaveManager").get_settings().difficulty = Rules.NORMAL
	var game = packed.instantiate()
	game.round_seed = 9
	root.add_child(game)
	await process_frame
	await process_frame
	_check(game._overlay != null and not game._running, "the title shows first")
	_check(game._stage.tile_count() == game.rules.tile_count(), "the city stands behind the title")
	_check(not game._undo_button.visible and not game._finish_button.visible, "the action buttons wait for the round")

	game._start_game()
	_check(game._running and game._phase == _phases.READY_CHECK, "a round starts with the readiness check")
	_check(game.rules.round_seed == 9 and game.rules.placed_count() == 0 and game._overlay == null)
	game._phase = _phases.PLAY
	await process_frame
	im.set("_tracked", true)
	_check(game._is_round_live() and game._overlay == null, "the board is live in play")
	game._update_hud()
	_check(game._undo_button.visible and game._undo_button.disabled, "undo shows but has nothing to take back yet")
	_check(game._happiness_bar != null and game._hud.find_child("HappinessPanel", true, false) != null, "the HUD shows one happiness meter")
	_check(game._hud.find_child("District0", true, false) == null, "and no card per district")
	_check(is_equal_approx(game.rules.happiness(), 0.0) or game.rules.happiness() < 1.0, "a new city is not fully happy")
	_check(game._hud_row.position.x + game._hud_row.get_combined_minimum_size().x <= game._pause_button.position.x,
		"the HUD row stops short of the pause corner")

	var rules = game.rules
	var stage = game._stage
	_check(stage.tile_at(Vector2(-5000.0, -5000.0)) == -1, "a point off the city picks nothing")

	var first := _open_tile(game)
	_point(game, stage.tile_screen_point(first))
	for k in 80:
		_tile_tick(game, 0.1)
		if rules.is_placed(first):
			break
	_check(rules.is_placed(first), "holding a hand on a tile places its item")
	_check(not game._is_tile_target(im.get_hand_owner(HAND)), "the hold lets go once the tile is taken")
	_check(stage._tiles[first].holder != null, "the item stands on the tile")
	_check_frozen_hand(game)

	await _check_undo_button(game)

	var second := _open_tile(game)
	_point(game, stage.tile_screen_point(second))
	im.set_test_bodies([])
	im.set_test_hand_states_supported(false)
	im.set("_tracked", true)
	_check(not im.supports_hand_states())
	game._on_hand_state_changed(HAND, CLOSED)
	_check(not rules.is_placed(second), "a closed hand does nothing without hand states (Kinect v1)")
	im.set_test_hand_states_supported(true)
	_check(im.supports_hand_states())
	game._on_hand_state_changed(HAND, OPEN)
	_check(not rules.is_placed(second), "an open hand does not place")
	game._on_hand_state_changed(HAND, CLOSED)
	_check(rules.is_placed(second), "a closed hand places at once with hand states")
	im.set_test_bodies(null)

	_check_empty_tile_message(game)
	game.free()
	await process_frame

	await _check_finish_button(packed, _phases)
	await _check_winning_round(packed, _phases)
	_check_life(packed)
	_check_forest(packed)
	await process_frame
	_finish()


## Every open tile needs a spot a hand can point at, on every difficulty, clear of the HUD.
func _check_picking(packed: PackedScene, phases: Dictionary) -> void:
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		root.get_node(^"SaveManager").get_settings().difficulty = level
		for s in 3:
			var game = packed.instantiate()
			game.round_seed = 100 + s * 31 + level
			root.add_child(game)
			await process_frame
			game._start_game()
			game._phase = phases.PLAY
			await process_frame
			var missed: Array[int] = []
			var under_hud: Array[int] = []
			for i in game.rules.tile_count():
				if game.rules.districts[i] < 0:
					continue
				var at: Vector2 = game._stage.tile_screen_point(i)
				if game._over_hud(at):
					under_hud.append(i)
				if game._stage.tile_at(at) != i:
					missed.append(i)
			_check(missed.is_empty(), "level %d seed %d: every open tile can be picked (%s)" % [level, game.round_seed, missed])
			_check(under_hud.is_empty(), "level %d seed %d: no tile sits under the HUD (%s)" % [level, game.round_seed, under_hud])
			game.free()
			await process_frame


func _check_undo_button(game) -> void:
	var im = root.get_node(^"UTFKctInputManager")
	var rules = game.rules
	game._update_hud()
	await process_frame
	var undos: int = rules.undos_left
	var count: int = rules.placed_count()
	_check(rules.can_undo() and not game._undo_button.disabled, "undo is ready once something stands")
	var centre: Vector2 = game._undo_button.get_rect().get_center()
	_check(game._over_hud(centre), "the undo button belongs to the HUD, so no tile plants through it")
	_point(game, centre)
	for k in 200:
		_tile_tick(game, 0.1)
	_check(rules.undos_left == undos - 1 and rules.placed_count() == count - 1, "one hold on undo takes back one item, however long it stays")
	_check(im.get_hand_owner(HAND) == &"", "the hand lets go of undo after it fires")
	var elsewhere := _open_tile(game)
	_point(game, game._stage.tile_screen_point(elsewhere))
	game._release_tile_holds()
	_tile_tick(game, 0.0)
	_check(game._spent_actions.is_empty(), "undo is ready again once the hand leaves")
	game._release_tile_holds()
	_point(game, Vector2(-100.0, -100.0))

	var tile := _open_tile(game)
	game._place(tile)
	game._update_hud()
	var clicks: int = rules.undos_left
	game._undo_button.pressed.emit()
	_check(rules.undos_left == clicks - 1 and not rules.is_placed(tile), "a click on undo works too")
	_check(game._stage._tiles[tile].holder == null, "the item leaves the tile")
	if game._stage._tiles[tile].decor != null:
		_check(game._stage._tiles[tile].decor.visible, "what stood there comes back")

	rules.undos_left = 0
	game._place(_open_tile(game))
	game._update_hud()
	_check(game._undo_button.disabled, "with no undos left the button stops working")
	var placed_now: int = rules.placed_count()
	_point(game, centre)
	for k in 60:
		_tile_tick(game, 0.1)
	_check(rules.placed_count() == placed_now, "and a hold on it does nothing")
	_point(game, Vector2(-100.0, -100.0))
	rules.undos_left = 3
	game._release_tile_holds()


## Pointing at a tile whose item has run out says so, rather than ignoring the hand.
func _check_empty_tile_message(game) -> void:
	var rules = game.rules
	var saved: int = rules.trees_left
	rules.trees_left = 0
	var lot := -1
	for i in rules.tile_count():
		if rules.is_open(i) and rules.item_at(i) == Rules.Item.TREE and game._stage.tile_at(game._stage.tile_screen_point(i)) == i:
			lot = i
			break
	_check(lot >= 0, "a free lot is left to point at")
	_point(game, game._stage.tile_screen_point(lot))
	_tile_tick(game, 0.0)
	_check(game._hover.get(HAND, -1) == -1 and game._hover_empty.get(HAND, -1) == lot, "a lot with no trees left is marked as empty, not offered")
	rules.trees_left = saved
	game._release_tile_holds()
	_point(game, Vector2(-100.0, -100.0))


func _check_finish_button(packed: PackedScene, phases: Dictionary) -> void:
	var im = root.get_node(^"UTFKctInputManager")
	var game = packed.instantiate()
	game.round_seed = 21
	root.add_child(game)
	await process_frame
	game._start_game()
	game._phase = phases.PLAY
	await process_frame
	im.set("_tracked", true)
	game._update_hud()
	_check(not game._finish_button.visible, "finish stays hidden while items can be placed")
	var rules = game.rules
	game._place(_open_tile(game))
	rules.trees_left = 0
	rules.panels_left = 0
	game._update_hud()
	_check(game._finish_button.visible and rules.can_undo() and not rules.finished, "out of stock with an undo left: the round waits and offers finish")
	var centre: Vector2 = game._finish_button.get_rect().get_center()
	_point(game, centre)
	for k in 80:
		_tile_tick(game, 0.1)
		if game._round_over:
			break
	_check(game._round_over and rules.finished and not rules.reached, "holding finish ends the round with what stands")
	_check(game._overlay != null, "and shows the result")
	_check(not game._undo_button.visible and not game._finish_button.visible, "the action buttons leave with the round")
	game.free()
	await process_frame


func _check_winning_round(packed: PackedScene, phases: Dictionary) -> void:
	var im = root.get_node(^"UTFKctInputManager")
	var game = packed.instantiate()
	game.round_seed = 33
	root.add_child(game)
	await process_frame
	game._start_game()
	game._phase = phases.PLAY
	await process_frame
	im.set("_tracked", true)
	var rules = game.rules
	var plan := Rules.solve(_layout_of(rules), rules.tuning)
	for tile: int in plan.panels + plan.trees:
		if game._round_over:
			break
		_check(game._place(tile), "the plan's tile takes its item")
	_check(game._round_over and rules.reached, "balancing every district ends the round")
	_check(game._last_score == 100, "and scores the full balance")
	_check(game._overlay != null, "and shows the result")
	game.free()
	await process_frame


func _check_life(packed: PackedScene) -> void:
	var game = packed.instantiate()
	game.round_seed = 5
	root.add_child(game)
	var life = game._stage.life
	var rules = game.rules
	_check(life.car_count() >= 2 and life.person_count() >= 1, "the streets have cars and people")
	_check(life.train_count() == rules.rails.size() and life.train_count() >= 1, "every rail line has a train")
	var before: Vector3 = life._cars[0].node.position
	life.advance(0.5, true)
	_check(life._cars[0].node.position == before, "calm mode leaves the cars standing")
	var off_street := 0
	var left_city := false
	for k in 1500:
		life.advance(0.1, false)
		for mover in life._cars + life._people:
			var on_road: bool = rules.in_bounds(mover.cell) and Rules._is_road(rules.types[rules.index_of(mover.cell)])
			var on_exit: bool = mover.leaves_city and rules.is_exit(mover.cell)
			left_city = left_city or on_exit
			if not on_road and not on_exit:
				off_street += 1
	_check(off_street == 0, "cars and people stay on the streets (%d off)" % off_street)
	_check(left_city, "cars drive out along the roads that leave the city")
	_check(life._cars[0].node.position != before, "the cars move on otherwise")
	var people: int = life.person_count()
	life.celebrate(0)
	_check(life.person_count() == people + 3, "a finished district brings people outside")
	for k in 20:
		life.celebrate(0)
	_check(life.person_count() <= life.MAX_PEOPLE, "but the street count stays bounded")
	game.free()
	_check_level_crossing(packed)


## Traffic waits short of a crossing while a train is at it, and never stops on the tracks.
func _check_level_crossing(packed: PackedScene) -> void:
	for attempt in 30:
		var game = packed.instantiate()
		game.round_seed = 200 + attempt
		root.add_child(game)
		var life = game._stage.life
		var rules = game.rules
		var crossing := -1
		var approach := -1
		for i in rules.tile_count():
			if rules.types[i] != Rules.Tile.CROSSING:
				continue
			for way: Vector2i in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
				var cell: Vector2i = rules.cell_of(i) - way
				if rules.in_bounds(cell) and rules.types[rules.index_of(cell)] == Rules.Tile.STREET:
					crossing = i
					approach = rules.index_of(cell)
					var car = life._cars[0]
					car.cell = rules.cell_of(approach)
					car.heading = way
					car.out = way
					car.along = 0.5
					var train = life._lines[0]
					train.cars[0].visible = true
					train.cars[0].position = game._stage._tile_centre(crossing)
					_check(life._waiting_for_train(car), "a car waits short of a crossing with a train on it")
					for other in life._lines:
						for part in other.cars:
							part.visible = false
					_check(not life._waiting_for_train(car), "and goes once the crossing is clear")
					train.cars[0].visible = true
					car.cell = rules.cell_of(crossing)
					_check(not life._waiting_for_train(car), "a car already on the crossing keeps going")
					game.free()
					return
		game.free()
	_check(false, "a generated city has a level crossing to test")


## The forest is scenery: it stays off the city and the rails, and the rules never count it.
func _check_forest(packed: PackedScene) -> void:
	var game = packed.instantiate()
	game.round_seed = 77
	root.add_child(game)
	var rules = game.rules
	var forest = game._stage.forest
	_check(forest.instance_count() > 100, "the forest fills the land past the city (%d)" % forest.instance_count())
	var half := Vector2(rules.cols - 1, rules.rows - 1) * 0.5
	var line_cells := {}
	for line: Array in rules.rails + rules.exits:
		for cell: Vector2i in line:
			line_cells[cell] = true
	var in_city := 0
	var on_line := 0
	var hiding := 0
	var trees: Array[Dictionary] = []
	var crags := 0
	for item: Dictionary in forest.items:
		var cell := Vector2i(roundi(float(item.x) + half.x), roundi(float(item.z) + half.y))
		if line_cells.has(cell):
			on_line += 1
		if rules.in_bounds(cell) and rules.types[rules.index_of(cell)] != Rules.Tile.FOREST:
			in_city += 1
		if forest.hides_city(rules, item.x, item.z, float(item.ground) + float(item.height), item.radius):
			hiding += 1
		if item.kind == "tree":
			trees.append(item)
		if item.kind == "crag":
			crags += 1
	_check(in_city == 0, "no forest stands in the city (%d)" % in_city)
	_check(on_line == 0, "no forest stands on a rail line or a road (%d)" % on_line)
	_check(hiding == 0, "nothing in the forest stands in front of a city tile (%d)" % hiding)
	_check(trees.size() > 150, "the forest has plenty of trees (%d)" % trees.size())
	var on_screen := 0
	var shapes: Array = []
	for tree: Dictionary in trees:
		shapes.append(forest.silhouette(tree.x, tree.z, tree.ground, tree.radius, tree.height))
	for a in shapes.size():
		for b in range(a + 1, shapes.size()):
			for one: Rect2 in shapes[a]:
				for two: Rect2 in shapes[b]:
					if one.intersects(two):
						on_screen += 1
	_check(on_screen == 0, "no tree covers another on screen (%d)" % on_screen)
	var touching := 0
	for a in forest.items.size():
		for b in range(a + 1, forest.items.size()):
			var one: Dictionary = forest.items[a]
			var two: Dictionary = forest.items[b]
			if Vector2(one.x, one.z).distance_to(Vector2(two.x, two.z)) < float(one.radius) + float(two.radius):
				touching += 1
	_check(touching == 0, "no two pieces of forest stand in each other (%d)" % touching)
	var raised := 0.0
	var hill_hides := 0
	for j in forest._depth:
		for i in forest._width:
			var height: float = forest._height(i, j)
			raised = maxf(raised, height)
			if forest.hides_city(rules, forest._origin.x + i * forest.STEP, forest._origin.y + j * forest.STEP, height, 0.0) and height > 0.05:
				hill_hides += 1
	_check(raised > 1.0, "the land rises into hills (%.2f)" % raised)
	_check(hill_hides == 0, "no hill stands in front of a city tile (%d)" % hill_hides)
	_check(crags > 0, "rock stands on the high ground")
	var unlevel := 0
	for cell: Vector2i in line_cells:
		if absf(forest.height_at(float(cell.x) - half.x, float(cell.y) - half.y)) > 0.001:
			unlevel += 1
	for i in rules.tile_count():
		if rules.types[i] != Rules.Tile.FOREST and absf(forest.height_at(float(rules.cell_of(i).x) - half.x, float(rules.cell_of(i).y) - half.y)) > 0.001:
			unlevel += 1
	_check(unlevel == 0, "the city, the rails and the roads stand on level ground (%d)" % unlevel)
	var stage = game._stage
	var merged: Mesh = stage._city.get_node(^"StaticCity").mesh
	_check(merged.get_surface_count() <= 8, "the city's static models merge into few draws (%d)" % merged.get_surface_count())
	var heated := -1
	for i in rules.tile_count():
		if rules.districts[i] >= 0:
			heated = i
			break
	rules.heat[heated] = 0.3
	stage.update_heat(60.0)
	# The headless renderer doesn't store instance colours, so this reads what the batch was told.
	_check(is_equal_approx(float(stage._tiles[heated].shown), 0.3), "a tile's shown heat follows its real heat")
	for i in rules.tile_count():
		if rules.types[i] == Rules.Tile.FOREST:
			_check(not rules.is_open(i) and not rules.is_cool(i) and game._stage.tile_at(game._stage.tile_screen_point(i)) != i, "forest tile %d takes nothing and picks nothing" % i)
	var before: float = rules.balance()
	var forest_tile := -1
	for i in rules.tile_count():
		if rules.types[i] == Rules.Tile.FOREST:
			forest_tile = i
			break
	if forest_tile >= 0:
		_check(not rules.place(forest_tile).placed and rules.balance() == before, "placing on forest does nothing and changes no goal")
	game.free()


## The pieces open where the streets are, at their documented turn.
func _check_road_pieces(stage_script) -> void:
	var opens := {
		"road-crossroad": [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)],
		"road-intersection": [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)],
		"road-straight": [Vector2i(1, 0), Vector2i(-1, 0)],
		"road-bend": [Vector2i(-1, 0), Vector2i(0, 1)],
		"road-end": [Vector2i(1, 0)],
		"road-square": [],
	}
	for mask in 16:
		var north: bool = mask & 1 != 0
		var east: bool = mask & 2 != 0
		var south: bool = mask & 4 != 0
		var west: bool = mask & 8 != 0
		var piece: Dictionary = stage_script.road_piece(north, east, south, west)
		var turn := Basis(Vector3.UP, deg_to_rad(float(piece.yaw)))
		var open := [false, false, false, false]
		for way: Vector2i in opens[piece.model]:
			var turned: Vector3 = (turn * Vector3(way.x, 0.0, way.y)).round()
			match Vector2i(int(turned.x), int(turned.z)):
				Vector2i(0, -1):
					open[0] = true
				Vector2i(1, 0):
					open[1] = true
				Vector2i(0, 1):
					open[2] = true
				Vector2i(-1, 0):
					open[3] = true
		_check(open == [north, east, south, west], "road mask %d: %s at %s opens %s" % [mask, piece.model, piece.yaw, open])


func _check_catalog() -> void:
	for zone: String in Catalog.BUILDINGS:
		for size: int in Catalog.BUILDINGS[zone]:
			for key: String in Catalog.BUILDINGS[zone][size]:
				_check(Catalog.MODELS.has(key), "%s is measured" % key)
				_check(not (Catalog.MODELS[key].roofs as Array).is_empty(), "%s has a roof to take panels" % key)
				_check(ResourceLoader.exists("res://assets/models/%s.glb" % key), "%s is in the project" % key)
	for zone: int in [Rules.Zone.SUBURBS, Rules.Zone.DOWNTOWN, Rules.Zone.INDUSTRY]:
		var keys: Dictionary = Catalog.BUILDINGS[["SUBURBS", "DOWNTOWN", "INDUSTRY"][zone]]
		_check(keys.has(Rules.ZONE_MIN_SIZE[zone]) and keys.has(Rules.ZONE_MIN_SIZE[zone] + 1), "zone %d has both roof sizes the generator asks for" % zone)


## These kit folders are shared with Traffic conductor, so a clean-up there must not take them away.
func _check_shared_models(life_script) -> void:
	var models: Array[String] = ["industrial/solar-panel-flat", "industrial/solar-panel-landscape-group",
		"industrial/solar-panel-portrait-group", "industrial/detail-tank", "suburban/tree-large", "suburban/tree-small",
		"suburban/planter", "commercial/detail-parasol-a", "commercial/detail-parasol-b", "train-kit/track",
		"city-kit-roads/light-square"]
	var forest_script = load("res://minigames/plant_city/plant_city_forest.gd")
	for table: Array in [forest_script.TALL, forest_script.LOW, forest_script.CAMP, forest_script.CRAGS]:
		for entry: Array in table:
			models.append(entry[0])
	for piece: String in ["road-crossroad", "road-intersection", "road-straight", "road-bend", "road-end", "road-square"]:
		models.append("city-kit-roads/" + piece)
	for car: String in life_script.CARS:
		models.append("car-kit/" + car)
	for person: String in life_script.PEOPLE:
		models.append("mini-characters/character-" + person)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var makeups := {}
	var drawn_keys := {}
	var extra_cabs := 0
	var repeats := 0
	var short := 0
	for k in 400:
		var train: Array = life_script.make_consist(rng)
		makeups[str(train)] = true
		if train.size() < 2:
			short += 1
		for at in train.size():
			var key: String = train[at][0]
			drawn_keys[key] = true
			var is_cab: bool = key.ends_with("-a") and not key.contains("passenger") and not key.contains("sand")
			var back_cab: bool = train[at][1] and at == train.size() - 1
			var is_engine: bool = key.begins_with("train-diesel-") and not key.contains("box") or key.begins_with("train-locomotive-") and not key.contains("passenger")
			if at > 0 and not back_cab and (is_cab or is_engine):
				extra_cabs += 1
			if at > 0 and not back_cab and train[at - 1][0] == key:
				repeats += 1
	_check(extra_cabs == 0, "a train has one cab at the front, and at most one more facing back at the end (%d)" % extra_cabs)
	_check(repeats == 0, "no car follows one of the same kind (%d)" % repeats)
	_check(short == 0, "every train pulls something (%d)" % short)
	_check(makeups.size() > 100, "trains differ from each other (%d makeups)" % makeups.size())
	for key: String in drawn_keys:
		models.append("train-kit/" + key)
	for key in models:
		_check(ResourceLoader.exists("res://assets/models/%s.glb" % key), "%s is in the project" % key)


## The tiles' roof-size lookup comes from the generator; rebuild the layout the solver takes.
func _layout_of(rules) -> Dictionary:
	return {"cols": rules.cols, "rows": rules.rows, "types": rules.types, "sizes": rules.sizes,
		"districts": rules.districts, "heat": rules.base_heat, "cool_goals": rules.cool_goals,
		"power_goals": rules.power_goals}


func _open_tile(game) -> int:
	for i in game.rules.tile_count():
		if game.rules.can_place(i) and game._stage.tile_at(game._stage.tile_screen_point(i)) == i:
			return i
	return -1


func _point(game, point: Vector2) -> void:
	game._pointers = {HAND: point}


## A frozen hand (INFERRED, so present but not pointing) cannot start a tile; the same hand tracked can.
func _check_frozen_hand(game) -> void:
	var im := root.get_node(^"UTFKctInputManager")
	var saved_active = im.get("_active")
	var saved_state = im.get("_state")
	im.set("_active", null)
	var state := UTFKctPlayerInputState.new()
	state.player_tracked = true
	var tracked := UTFKctGenericJoint.Tracking.TRACKED
	var centre := Vector3(0.0, 0.45, 2.1)
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_LEFT, UTFKctJointData.create(centre + Vector3(-0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.SHOULDER_RIGHT, UTFKctJointData.create(centre + Vector3(0.19, 0, 0), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_LEFT, UTFKctJointData.create(centre + Vector3(-0.1, 0.0, -0.3), tracked))
	state.set_joint(UTFKctGenericJoint.Id.HAND_RIGHT, UTFKctJointData.create(centre + Vector3(0.1, 0.0, -0.3), tracked))
	im.set("_state", state)
	im.set("_tracked", true)
	im.call("_reset_hands")
	im.call("_update_hands", 0.05)
	var right := state.get_joint(UTFKctGenericJoint.Id.HAND_RIGHT)
	right.tracking = UTFKctGenericJoint.Tracking.INFERRED
	im.call("_update_hands", 0.05)
	var tile := _open_tile(game)
	_point(game, game._stage.tile_screen_point(tile))
	_check(im.is_hand_present(HAND) and not im.is_hand_pointing(HAND), "the right hand is frozen")
	game._update_tile_holds()
	_check(im.get_hand_owner(HAND) == &"", "a frozen hand does not start a new tile")
	right.tracking = tracked
	im.call("_update_hands", 0.05)
	game._update_tile_holds()
	_check(im.get_hand_owner(HAND) == game.tile_target(tile), "the same hand tracked takes the tile")
	game._release_tile_holds()
	im.set("_active", saved_active)
	im.set("_state", saved_state)
	im.call("_reset_hands")


## One frame of tile holds without the game's own _process.
func _tile_tick(game, delta: float) -> void:
	# A headless run has no tracker. UTFKctInputManager recomputes this flag on
	# its own next frame, so setting it only lasts for this call.
	var im := root.get_node(^"UTFKctInputManager")
	im.set("_tracked", true)
	game._update_tile_holds()
	var holds: Node = im.get("_holds")
	for hand: StringName in im.get_pointer_ids():
		holds.call("feed", hand, im.is_hand_pointing(hand), delta)


func _check_items() -> void:
	_check(Rules.item_for(Rules.Tile.ROOF) == Rules.Item.SOLAR, "a roof takes panels")
	_check(Rules.item_for(Rules.Tile.LOT) == Rules.Item.TREE, "open ground takes trees")
	_check(Rules.item_for(Rules.Tile.STREET) == Rules.Item.NONE, "a street takes nothing")


func _check_generator() -> void:
	var settings := Rules.tuning_for(Rules.NORMAL)
	var a := Rules.generate(42, settings)
	var b := Rules.generate(42, settings)
	_check(a.types == b.types and a.sizes == b.sizes and a.heat == b.heat and a.districts == b.districts
		and a.variants == b.variants and a.zones == b.zones, "the same seed builds the same city")
	var layouts := {}
	var road_maps := {}
	for s in 40:
		var city := Rules.generate(s, settings)
		layouts[str(city.types)] = true
		var roads := PackedByteArray()
		for kind: int in city.types:
			roads.append(1 if kind == Rules.Tile.STREET else 0)
		road_maps[roads] = true
	_check(layouts.size() == 40, "different seeds build different cities (%d of 40)" % layouts.size())
	_check(road_maps.size() >= 15, "and different road networks (%d of 40)" % road_maps.size())

	var invalid := 0
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var tuning := Rules.tuning_for(level)
		for s in 300:
			if not Rules.is_valid_layout(Rules.generate(s * 7919 + level, tuning)):
				invalid += 1
	_check(invalid == 0, "every generated city is valid (%d invalid)" % invalid)

	var broken := Rules.generate(1, settings)
	var warm: PackedFloat64Array = broken.heat
	for i in warm.size():
		if broken.districts[i] >= 0:
			warm[i] = Rules.COOL_AT
			break
	broken.heat = warm
	_check(not Rules.is_valid_layout(broken), "a tile that starts cool is invalid")
	broken = Rules.generate(1, settings)
	var kinds: PackedInt32Array = broken.types
	for i in kinds.size():
		if kinds[i] == Rules.Tile.LOT:
			kinds[i] = Rules.Tile.ROOF
	broken.types = kinds
	_check(not Rules.is_valid_layout(broken), "a district with no open ground is invalid")
	broken = Rules.generate(1, settings)
	broken.zones = PackedInt32Array([Rules.Zone.SUBURBS, Rules.Zone.SUBURBS, Rules.Zone.SUBURBS])
	_check(not Rules.is_valid_layout(broken), "a city missing a zone is invalid")
	broken = Rules.generate(1, settings)
	broken.rails = []
	_check(not Rules.is_valid_layout(broken), "a city with no rail line is invalid")
	broken = Rules.generate(1, settings)
	var filled: PackedInt32Array = broken.types
	for i in filled.size():
		if filled[i] == Rules.Tile.FOREST:
			filled[i] = Rules.Tile.LOT
	broken.types = filled
	_check(not Rules.is_valid_layout(broken), "a city that fills its bounds is invalid")

	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var rules = Rules.new(level, 11)
		var tuning := Rules.tuning_for(level)
		_check(rules.cols == tuning.cols and rules.rows == tuning.rows and rules.tile_count() == tuning.cols * tuning.rows)
		_check(rules.district_count() == tuning.districts, "the city has its districts")
		_check(rules.cool_fraction() == 0.0, "no tile starts cool")
		_check(rules.undos_left == tuning.undos, "the round starts with its undos")
		_check(rules.trees_left > 0 and rules.panels_left > 0, "the round starts with stock of both")
		_check(rules.index_of(rules.cell_of(rules.tile_count() - 1)) == rules.tile_count() - 1)


## The generator's own plan reaches every goal within the stock, so a limited stock is never unfair.
func _check_every_city_can_be_won() -> void:
	var stuck := 0
	var over_stock := 0
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var tuning := Rules.tuning_for(level)
		for s in 120:
			var city_seed: int = s * 104729 + level
			var rules = Rules.new(level, city_seed)
			var plan := Rules.solve(_layout_of(rules), tuning)
			if plan.trees.size() > rules.trees_left or plan.panels.size() > rules.panels_left:
				over_stock += 1
			for tile: int in plan.panels + plan.trees:
				rules.place(tile)
			if not rules.reached:
				stuck += 1
	_check(stuck == 0, "the plan wins every city (%d stuck)" % stuck)
	_check(over_stock == 0, "the plan fits the stock (%d over)" % over_stock)


func _check_cooling() -> void:
	_check(is_equal_approx(Rules.cooling_at(1.0, 0.4, 1.0), 0.2))
	_check(Rules.cooling_at(sqrt(2.0), 0.4, 1.0) == 0.0, "radius 1 leaves the diagonals alone")
	_check(is_equal_approx(Rules.cooling_at(sqrt(2.0), 0.5, 1.5), 0.5 * (1.0 - sqrt(2.0) / 2.5)))
	_check(Rules.cooling_at(0.0, 0.5, 1.5) == 0.0 and Rules.cooling_at(2.0, 0.5, 1.5) == 0.0)

	var easy = _flat_city(Rules.EASY, 0.8)
	var power: float = easy.tuning.cool_power
	var radius: float = easy.tuning.cool_radius
	var centre: int = easy.index_of(Vector2i(2, 2))
	var outcome: Dictionary = easy.place(centre)
	_check(outcome.placed and easy.is_placed(centre) and outcome.item == Rules.Item.TREE)
	_check(is_equal_approx(easy.heat[centre], Rules.PLANTED_HEAT), "the planted tile turns cool")
	_check(is_equal_approx(easy.heat[easy.index_of(Vector2i(3, 2))], 0.8 - Rules.cooling_at(1.0, power, radius)), "a tree cools a side neighbour")
	_check(is_equal_approx(easy.heat[easy.index_of(Vector2i(3, 3))], 0.8 - Rules.cooling_at(sqrt(2.0), power, radius)), "and a diagonal, by less")
	_check(is_equal_approx(easy.heat[easy.index_of(Vector2i(4, 2))], 0.8 - Rules.cooling_at(2.0, power, radius)), "and reaches two tiles out, far enough to cross a street")
	_check(is_equal_approx(easy.heat[easy.index_of(Vector2i(5, 2))], 0.8), "but no further")
	_check(outcome.cooled.size() == 21, "the outcome lists every cooled tile (%d)" % outcome.cooled.size())
	_check(not easy.place(centre).placed, "a tile takes one item")

	var preview: Array[int] = easy.would_cool(easy.index_of(Vector2i(4, 2)))
	_check(easy.index_of(Vector2i(3, 2)) in preview, "the preview names the tile a second tree would turn cool")
	var side: int = easy.index_of(Vector2i(4, 2))
	easy.place(side)
	_check(easy.is_cool(easy.index_of(Vector2i(3, 2))), "two trees make the tile between them cool")
	_check(easy.heat[easy.index_of(Vector2i(3, 2))] >= Rules.SHADE_FLOOR, "shade stops at the floor")

	var street_city = _flat_city(Rules.EASY, 0.8)
	var street: int = street_city.index_of(Vector2i(3, 3))
	street_city.types[street] = Rules.Tile.STREET
	street_city.districts[street] = -1
	street_city._refresh_heat()
	_check(not street_city.is_cool(street) and not street_city.is_open(street), "a street is neither cool nor open")
	_check(not street_city.place(street).placed, "a street takes nothing")

	var roofs = _flat_city(Rules.EASY, 0.8)
	var roof: int = roofs.index_of(Vector2i(2, 2))
	roofs.types[roof] = Rules.Tile.ROOF
	roofs.sizes[roof] = 3
	var panels: int = roofs.panels_left
	var trees: int = roofs.trees_left
	var result: Dictionary = roofs.place(roof)
	_check(result.item == Rules.Item.SOLAR and roofs.panels_left == panels - 1 and roofs.trees_left == trees, "a roof spends a panel")
	_check(is_equal_approx(roofs.heat[roof], Rules.PLANTED_HEAT), "a panel shades its own roof")
	_check(is_equal_approx(roofs.heat[roofs.index_of(Vector2i(3, 2))], 0.8), "but cools nothing around it")
	_check(roofs.district_power(roofs.districts[roof]) == 3, "and adds its roof's output to the district")


## A street lets a tree's cooling across. A rail line stops it, also diagonally past a bend.
func _check_rails_block_cooling() -> void:
	for kind: int in [Rules.Tile.STREET, Rules.Tile.RAIL, Rules.Tile.CROSSING]:
		var rules = _flat_city(Rules.EASY, 0.8)
		for y in rules.rows:
			var line: int = rules.index_of(Vector2i(3, y))
			rules.types[line] = kind
			rules.districts[line] = -1
		rules.place(rules.index_of(Vector2i(2, 2)))
		var across: float = rules.heat[rules.index_of(Vector2i(4, 2))]
		var slant: float = rules.heat[rules.index_of(Vector2i(4, 3))]
		if kind == Rules.Tile.STREET:
			_check(across < 0.8 and slant < 0.8, "a tree cools across a street")
		else:
			_check(across == 0.8 and slant == 0.8, "a tree does not cool across a rail line (kind %d)" % kind)
		_check(rules.heat[rules.index_of(Vector2i(1, 2))] < 0.8, "and still cools its own side")
		var preview: Array[int] = rules.would_cool(rules.index_of(Vector2i(2, 3)))
		if kind != Rules.Tile.STREET:
			_check(not rules.index_of(Vector2i(4, 3)) in preview, "the hover preview agrees")


func _check_outline_and_rails() -> void:
	var shapes := {}
	var rail_routes := {}
	var bent := 0
	var crossings := 0
	var rails_crossing := 0
	var forest_share := 0.0
	var count := 0
	var stranded := 0
	var edge_only := 0
	var exit_total := 0
	var blocked_exits := 0
	for level in [Rules.EASY, Rules.NORMAL, Rules.HARD]:
		var tuning := Rules.tuning_for(level)
		for s in 60:
			var city := Rules.generate(s * 193 + level, tuning)
			count += 1
			var outline := PackedByteArray()
			var forest := 0
			for kind: int in city.types:
				outline.append(1 if kind == Rules.Tile.FOREST else 0)
				if kind == Rules.Tile.FOREST:
					forest += 1
				if kind == Rules.Tile.CROSSING:
					crossings += 1
			shapes[outline] = true
			forest_share += float(forest) / float(city.types.size())
			rail_routes[str(city.rails)] = true
			if not Rules._every_block_has_a_road(city.types, city.cols, city.rows):
				stranded += 1
			for line: Array in city.rails:
				var inside := 0
				for k in line.size():
					if _rail_cell_inside_city(line, k, city):
						inside += 1
				if inside < Rules.MIN_RAIL_INSIDE_CITY:
					edge_only += 1
			_check((city.exits as Array).size() >= Rules.MIN_EXITS, "a city has roads leading out of it")
			exit_total += (city.exits as Array).size()
			var rail_set := {}
			for line: Array in city.rails:
				for cell: Vector2i in line:
					rail_set[cell] = true
			for line: Array in city.exits:
				var first: Vector2i = line[0]
				var way: Vector2i = line[1] - line[0]
				var from := first - way
				_check(from.x >= 0 and from.y >= 0 and from.x < city.cols and from.y < city.rows and city.types[from.y * city.cols + from.x] == Rules.Tile.STREET, "a road out starts at a street")
				var past := 0
				for cell: Vector2i in line:
					var in_grid: bool = cell.x >= 0 and cell.y >= 0 and cell.x < city.cols and cell.y < city.rows
					past += 0 if in_grid else 1
					if rail_set.has(cell) or (in_grid and city.types[cell.y * city.cols + cell.x] != Rules.Tile.FOREST):
						blocked_exits += 1
				_check(past >= Rules.RAIL_OUT, "a road out runs past the edge of the map")
			var cell_uses := {}
			for line: Array in city.rails:
				_check(_runs_off_grid(line, city.cols, city.rows), "a rail line leaves the map at both ends")
				for k in range(1, line.size() - 1):
					if line[k] - line[k - 1] != line[k + 1] - line[k]:
						bent += 1
					_check(absi(line[k].x - line[k - 1].x) + absi(line[k].y - line[k - 1].y) == 1, "a rail line has no gaps")
				for cell: Vector2i in line:
					if cell_uses.has(cell) and cell.x >= 0 and cell.y >= 0 and cell.x < city.cols and cell.y < city.rows:
						rails_crossing += 1
					cell_uses[cell] = true
					if cell.x >= 0 and cell.y >= 0 and cell.x < city.cols and cell.y < city.rows:
						var kind: int = city.types[cell.y * city.cols + cell.x]
						_check(kind == Rules.Tile.RAIL or kind == Rules.Tile.CROSSING, "rail cells are marked as rail")
	_check(blocked_exits == 0, "a road out crosses only forest (%d)" % blocked_exits)
	_check(float(exit_total) / count >= 2.0, "cities average at least two roads out (%.2f)" % (float(exit_total) / count))
	_check(stranded == 0, "no piece of a city is cut off from the roads (%d)" % stranded)
	_check(edge_only == 0, "every rail line runs through the city, not just along it (%d)" % edge_only)
	_check(shapes.size() >= count / 2, "outlines differ between cities (%d of %d)" % [shapes.size(), count])
	_check(rail_routes.size() >= count / 2, "rail routes differ between cities (%d of %d)" % [rail_routes.size(), count])
	_check(bent > 0, "some rail lines bend (%d)" % bent)
	_check(crossings > 0, "some rail lines cross a street (%d)" % crossings)
	_check(rails_crossing > 0, "some rail lines cross each other in the grid (%d)" % rails_crossing)
	_check(forest_share / count > 0.1, "cities leave forest inside their grid")


## Checks the finished map, so it can't simply repeat what the generator believed when it laid the line.
func _rail_cell_inside_city(line: Array, k: int, city: Dictionary) -> bool:
	if k == 0 or k == line.size() - 1 or line[k] - line[k - 1] != line[k + 1] - line[k]:
		return false
	var way: Vector2i = line[k + 1] - line[k]
	var side := Vector2i(-way.y, way.x)
	for cell: Vector2i in [line[k] + side, line[k] - side]:
		if cell.x < 0 or cell.y < 0 or cell.x >= city.cols or cell.y >= city.rows or city.types[cell.y * city.cols + cell.x] == Rules.Tile.FOREST:
			return false
	return true


func _runs_off_grid(line: Array, width: int, height: int) -> bool:
	var first: Vector2i = line[0]
	var last: Vector2i = line[line.size() - 1]
	var outside := func(cell: Vector2i) -> bool: return cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height
	return outside.call(first) and outside.call(last)


func _check_stock() -> void:
	var rules = _flat_city(Rules.EASY, 0.8)
	rules.trees_left = 2
	_check(rules.place(0).placed and rules.place(1).placed and rules.trees_left == 0, "each tree uses the stock")
	_check(rules.is_open(2) and not rules.can_place(2), "an open tile can't take an item that has run out")
	_check(not rules.place(2).placed, "and placing there does nothing")
	_check(rules.stock_of(Rules.Item.TREE) == 0 and rules.stock_of(Rules.Item.NONE) == 0)


func _check_undo() -> void:
	var rules = _flat_city(Rules.EASY, 0.8)
	var start: PackedFloat64Array = rules.heat.duplicate()
	var trees: int = rules.trees_left
	var undos: int = rules.undos_left
	_check(not rules.can_undo() and not rules.undo().undone, "nothing to undo at the start")
	_check(rules.undos_left == undos, "and trying spends nothing")
	rules.place(rules.index_of(Vector2i(2, 2)))
	var after_one: PackedFloat64Array = rules.heat.duplicate()
	rules.place(rules.index_of(Vector2i(3, 2)))
	var undone: Dictionary = rules.undo()
	_check(undone.undone and undone.index == rules.index_of(Vector2i(3, 2)) and undone.item == Rules.Item.TREE, "the last item comes back first")
	_check(rules.heat == after_one, "undo restores the exact heat")
	_check(rules.trees_left == trees - 1 and rules.undos_left == undos - 1, "undo refunds the item and spends an undo")
	rules.undo()
	_check(rules.heat == start and rules.trees_left == trees, "undoing everything restores the city")
	_check(not rules.can_undo(), "the history is empty again")

	rules.undos_left = 0
	rules.place(0)
	_check(not rules.can_undo() and not rules.undo().undone, "no undos left, no undo")
	_check(rules.is_placed(0), "and the item stays")


func _check_balance() -> void:
	var rules = Rules.new(Rules.EASY, 3)
	_check(rules.balance() == 0.0, "nothing is balanced yet")
	var progress_sum := 0.0
	for d in rules.district_count():
		progress_sum += rules.district_progress(d)
	_check(is_equal_approx(rules.happiness(), progress_sum / float(rules.district_count())), "happiness averages the districts")
	# Pour the whole stock into one district: the rest stay at zero, so the city stays unbalanced.
	var favourite := 0
	for i in rules.tile_count():
		if rules.districts[i] == favourite and rules.can_place(i):
			rules.place(i)
	_check(rules.district_progress(favourite) > 0.0, "the favoured district moves")
	_check(rules.balance() == 0.0 or rules.balance() < rules.district_progress(favourite), "the balance follows the weakest district")
	_check(not rules.reached, "one district does not win the round")
	_check(rules.district_progress(favourite) <= 1.0, "going past a goal earns nothing")


func _check_round_end() -> void:
	# Out of stock with undos left: the round waits so the player can move things.
	var rules = _flat_city(Rules.EASY, 0.8)
	rules.trees_left = 1
	rules.panels_left = 0
	rules.place(0)
	_check(not rules.can_place_any() and rules.can_undo() and not rules.finished, "out of stock with undos left keeps the round open")
	rules.undo()
	_check(rules.can_place_any(), "an undo makes room to place again")
	rules.finish()
	_check(rules.finished and not rules.reached, "finish ends the round with what stands")
	_check(not rules.can_place(1) and not rules.can_undo(), "nothing moves after the round ends")
	_check(rules.advance(1.0).is_empty() and rules.elapsed == 0.0, "the clock stops after the round ends")

	# Out of stock and out of undos: the round ends by itself.
	rules = _flat_city(Rules.EASY, 0.8)
	rules.trees_left = 1
	rules.panels_left = 0
	rules.undos_left = 0
	var outcome: Dictionary = rules.place(0)
	_check(rules.finished and not rules.reached and not outcome.reached, "out of stock and undos ends the round")

	var easy = Rules.new(Rules.EASY, 5)
	_check(not easy.has_timer() and easy.time_left() == INF)
	easy.advance(10000.0)
	_check(not easy.finished, "Easy has no timer")

	var normal = Rules.new(Rules.NORMAL, 5)
	_check(normal.has_timer() and normal.time_left() == 240.0)
	normal.advance(100.0)
	_check(is_equal_approx(normal.time_left(), 140.0))
	var events: Array[Dictionary] = normal.advance(140.0)
	_check(events.size() == 1 and events[0].type == &"time_up")
	_check(normal.finished and not normal.reached and normal.stars() == 1, "time up with nothing placed is one star")


func _check_heat_waves() -> void:
	var normal = Rules.new(Rules.NORMAL, 3)
	var before: PackedFloat64Array = normal.heat.duplicate()
	for i in 200:
		_check(normal.advance(0.5).is_empty())
	_check(normal.wave_state == Rules.Wave.IDLE and normal.heat == before, "Normal has no heat waves")

	var hard = _flat_city(Rules.HARD, 0.8)
	hard.tuning = hard.tuning.duplicate()
	hard.tuning.time_limit = 0.0
	var warning := {}
	while warning.is_empty() and hard.elapsed < Rules.WAVE_FIRST + 1.0:
		for event: Dictionary in hard.advance(0.5):
			if event.type == &"wave_warning":
				warning = event
	_check(not warning.is_empty() and is_equal_approx(hard.elapsed, Rules.WAVE_FIRST), "the first wave is announced on time")
	if warning.is_empty():
		return
	var centre: int = hard.index_of(warning.centre)
	_check(hard.is_in_wave(centre) and not hard.is_placed(centre))
	hard.place(centre)
	var cooled: PackedFloat64Array = hard.heat.duplicate()

	var warmed_at_peak := 0
	var started := false
	var ended := false
	while not ended and hard.elapsed < 120.0:
		for event: Dictionary in hard.advance(0.5):
			started = started or event.type == &"wave_start"
			ended = ended or event.type == &"wave_end"
		if started and not ended:
			for i in hard.tile_count():
				if hard.heat[i] > cooled[i] + 0.0001:
					warmed_at_peak += 1
	_check(started and ended, "the wave starts after its warning and then ends")
	_check(is_equal_approx(hard.elapsed, Rules.WAVE_FIRST + Rules.WAVE_WARNING + Rules.WAVE_DURATION))
	_check(warmed_at_peak > 0, "a wave re-warms the shade around it while it lasts")
	_check(hard.heat == cooled, "and the heat is back to what it was once it passes, so a wave costs no stock")
	_check(hard.wave_state == Rules.Wave.IDLE and hard.wave_index == 1)

	var all_placed = Rules.new(Rules.HARD, 3)
	for i in all_placed.tile_count():
		if all_placed.districts[i] >= 0:
			all_placed.placed[i] = Rules.item_for(all_placed.types[i])
	all_placed.advance(Rules.WAVE_FIRST + 1.0)
	_check(all_placed.wave_state == Rules.Wave.IDLE, "no wave starts with nothing untreated")

	# A wave holds the win back rather than cancelling it.
	var held = Rules.new(Rules.HARD, 3)
	held.tuning = held.tuning.duplicate()
	held.tuning.time_limit = 0.0
	var plan := Rules.solve(_layout_of(held), held.tuning)
	var steps: Array = plan.panels + plan.trees
	for k in steps.size() - 1:
		held.place(steps[k])
	if not held.reached:
		held.wave_state = Rules.Wave.ACTIVE
		held.wave_centre = held.cell_of(steps[steps.size() - 1])
		held.wave_time_left = 3.0
		for i in held.tile_count():
			if held.is_in_wave(i) and held.districts[i] >= 0 and not held.is_placed(i):
				held._wave_heat[i] = 1.0
		held._refresh_heat()
		held.place(steps[steps.size() - 1])
		for k in 8:
			held.advance(0.5)
		_check(held.finished and held.reached, "a win a wave held back lands when the wave passes")


func _check_stars() -> void:
	var easy := Rules.tuning_for(Rules.EASY)
	var normal := Rules.tuning_for(Rules.NORMAL)
	_check(Rules.stars_for(true, 9999.0, 1.0, easy) == 3, "Easy always gives three stars for a balanced city")
	_check(Rules.stars_for(true, 149.0, 1.0, normal) == 3)
	_check(Rules.stars_for(true, 151.0, 1.0, normal) == 2)
	_check(Rules.stars_for(false, 240.0, 0.75, normal) == 2)
	_check(Rules.stars_for(false, 240.0, 0.74, normal) == 1)
	_check(Rules.stars_for(false, 240.0, 0.0, normal) == 1, "the calm game never gives zero stars")


## A city of open lots at one heat in one district, so the maths stays readable.
func _flat_city(level: int, value: float):
	var rules = Rules.new(level, 1)
	for i in rules.tile_count():
		rules.types[i] = Rules.Tile.LOT
		rules.sizes[i] = 0
		rules.districts[i] = 0
		rules.base_heat[i] = value
	rules.zones = PackedInt32Array([Rules.Zone.SUBURBS])
	rules.cool_goals = PackedInt32Array([rules.tile_count()])
	rules.power_goals = PackedInt32Array([1])
	rules.trees_left = 50
	rules.panels_left = 50
	rules._refresh_heat()
	return rules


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
