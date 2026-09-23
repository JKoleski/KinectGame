## Plays the whole session start to finish on mouse and keyboard alone.
##
##     godot --headless --path . tests/test_session.tscn
##
## This is the headline check: calibration, the eight activities in the order
## docs/ARCHITECTURE.md lays them out, and the completion screen with the right
## number of stars, with no sensor, no bridge and nothing stubbed.
##
## Every frame it looks at
## whatever scene is on screen and asks one question: is there something here
## the player could act on? A live [DwellTarget] gets the hand parked on its
## projected screen position until the shared dwell clock fires. A
## [RotatableTarget] gets the hand moved to the position that aims it. A live
## [SwipeReceiver] gets a swipe. The battery route gets comfortable travel
## between its three zones. The driver uses the same normalized hand input as
## the mouse and sensor adapters; it never reports an objective directly.
##
## The driver reparents itself onto the tree root, because every scene change
## frees the scene that asked for it.
extends Node

## The session as docs/ARCHITECTURE.md writes it, which is what is being proved.
const EXPECTED_ORDER: Array[StringName] = [
	&"hydro_blockage",
	&"solar_alignment",
	&"solar_clouds",
	&"battery_storage",
	&"solar_clouds_battery",
	&"wind_alignment",
	&"wind_obstruction",
	&"smart_lighting",
]

## Whole-session ceiling. A real run is around a minute; this only trips when
## something is genuinely stuck.
const SESSION_TIMEOUT: float = 240.0

## Seconds between swipes. Comfortably over SwipeDetector's own cooldown.
const SWIPE_INTERVAL: float = 0.7

## Where the hand goes for each calibration step, in normalized cursor space.
const CALIBRATION_POINTS: Array[Vector2] = [
	Vector2(0.02, 0.5),   # as far left as is comfortable
	Vector2(0.98, 0.5),   # as far right
	Vector2(0.5, 0.98),   # as far up
	Vector2(0.5, 0.02),   # as far down
]

var _passed: int = 0
var _failed: int = 0
var _tree: SceneTree = null
var _adapter: MouseKeyboardAdapter = null

var _seen: Array[StringName] = []
var _swipe_clock: float = 0.0
var _started_at: int = 0
var _done: bool = false


func _ready() -> void:
	_tree = get_tree()
	_install.call_deferred()


func _install() -> void:
	var parent := get_parent()
	if parent != null and parent != _tree.root:
		parent.remove_child(self)
		_tree.root.add_child(self)
	_begin.call_deferred()


func _begin() -> void:
	print("")
	print("=== City Power full session, mouse and keyboard only ===")
	print("")

	_adapter = _find_adapter()
	if _adapter == null:
		_expect(false, "the mouse/keyboard adapter is registered")
		_finish()
		return
	_expect(InputManager.get_active_source() == &"mouse_keyboard",
		"the active input source is the mouse/keyboard adapter, with no sensor attached")

	GameManager.minigame_started.connect(_on_minigame_started)
	GameManager.session_complete.connect(_on_session_complete)

	_started_at = Time.get_ticks_msec()
	# Step 0. Calibration hands off to GameManager.start_session() itself, which
	# is how the real game gets from the first screen to the first activity.
	print("- step 0  calibration")
	SceneManager.open_calibration()
	set_process(true)


func _process(delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() - _started_at > int(SESSION_TIMEOUT * 1000.0):
		_expect(false, "the session finished inside %.0f seconds" % SESSION_TIMEOUT)
		_finish()
		return

	var scene := _tree.current_scene
	if scene == null or not is_instance_valid(scene):
		return

	# scenes/completion.tscn wraps the screen in a plain Control, so the screen
	# is a descendant rather than the root.
	var screen := _find_completion(scene)
	if screen != null:
		_check_completion(screen)
		return

	if scene.get("_step_index") != null:
		_drive_calibration(scene)
		return

	var game := scene as MinigameController
	if game != null:
		_drive_minigame(game, delta)


# --- Step 0 ------------------------------------------------------------------


## Put the hand at the extreme the screen is currently asking for and leave it
## there. The panel's own dwell decides when that counts, exactly as it would
## for a player holding still.
func _drive_calibration(scene: Node) -> void:
	var index := int(scene.get("_step_index"))
	if index < 0 or index >= CALIBRATION_POINTS.size():
		return
	_adapter.set_normalized_for_test(CALIBRATION_POINTS[index])


# --- Steps 1 to 8 ------------------------------------------------------------


## Route, aim, hold, sweep. Only one action is live at a time.
func _drive_minigame(game: MinigameController, delta: float) -> void:
	if game.state != MinigameController.State.ACTIVE:
		return
	if game.has_method("visit_hand_position"):
		_drive_route(game)
		return

	var dwell := _live_dwell(game)
	if dwell != null:
		var camera := _camera(game)
		if camera != null:
			var size := Vector2(_tree.root.get_visible_rect().size)
			var screen := dwell.screen_position(camera)
			_adapter.set_normalized_for_test(
				Vector2(screen.x / size.x, 1.0 - screen.y / size.y)
			)
		return

	var rotatable := _rotatable(game)
	if rotatable != null:
		_adapter.set_normalized_for_test(Vector2(
			clampf(inverse_lerp(rotatable.min_angle, rotatable.max_angle, rotatable.target_angle),
				0.0, 1.0),
			0.5
		))
		return

	var swipe := _live_swipe(game)
	if swipe == null:
		return
	_swipe_clock += delta
	if _swipe_clock < SWIPE_INTERVAL:
		return
	_swipe_clock = 0.0
	swipe.receive(1)


func _drive_route(game: MinigameController) -> void:
	var carrying := bool(game.get("carrying_energy"))
	var delivering := int(game.get("phase")) == 1
	var x := 0.85 if carrying and delivering else 0.5 if carrying or delivering else 0.15
	_adapter.set_normalized_for_test(Vector2(x, 0.35 if x == 0.5 else 0.75))


# --- Step 9 ------------------------------------------------------------------


func _check_completion(screen: CompletionScreen) -> void:
	_done = true
	var completed := GameManager.get_completed()
	var elapsed := float(Time.get_ticks_msec() - _started_at) / 1000.0

	print("")
	print("- step 9  completion screen, after %.1f s" % elapsed)
	_expect(completed.size() == EXPECTED_ORDER.size(),
		"all %d activities completed (%d)" % [EXPECTED_ORDER.size(), completed.size()])
	_expect(_seen == EXPECTED_ORDER,
		"and in the scripted order: %s" % ", ".join(_as_strings(_seen)))
	_expect(GameManager.get_stars() == 3, "three stars (%d)" % GameManager.get_stars())
	_expect(screen.get_star_count() == 3,
		"and the screen draws three (%d)" % screen.get_star_count())

	var summary := GameManager.get_summary()
	var sites: Dictionary = summary["sites"]
	for site: StringName in sites:
		_expect(bool(sites[site]), "site \"%s\" is working" % String(site))
	_expect((summary["concepts"] as Array).size() == EXPECTED_ORDER.size(),
		"one concept recorded per activity (%d)" % (summary["concepts"] as Array).size())

	var text := " ".join(screen.collect_displayed_text())
	for word in ["score", "time", "seconds", "accuracy", "failed", "attempts"]:
		_expect(not text.to_lower().contains(word),
			"the completion screen never says \"%s\"" % word)

	_finish()


# --- Plumbing ----------------------------------------------------------------


func _on_minigame_started(id: StringName) -> void:
	_seen.append(id)
	print("- step %d  %-22s (%.1f s in)" % [
		_seen.size(), String(id), float(Time.get_ticks_msec() - _started_at) / 1000.0
	])
	_swipe_clock = 0.0


func _on_session_complete(_summary: Dictionary) -> void:
	pass


func _find_completion(root: Node) -> CompletionScreen:
	if root is CompletionScreen:
		return root as CompletionScreen
	for node in _descendants(root):
		var screen := node as CompletionScreen
		if screen != null:
			return screen
	return null


func _live_dwell(root: Node) -> DwellTarget:
	for node in _descendants(root):
		var dwell := node as DwellTarget
		if dwell != null and dwell.enabled and not String(dwell.target_id).is_empty():
			return dwell
	return null


func _rotatable(root: Node) -> RotatableTarget:
	for node in _descendants(root):
		var rotatable := node as RotatableTarget
		if rotatable != null and not rotatable.is_aligned():
			return rotatable
	return null


func _live_swipe(root: Node) -> SwipeReceiver:
	for node in _descendants(root):
		var receiver := node as SwipeReceiver
		if receiver != null and receiver.enabled:
			return receiver
	return null


func _camera(root: Node) -> Camera3D:
	for node in _descendants(root):
		var camera := node as Camera3D
		if camera != null and camera.current:
			return camera
	return null


func _descendants(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	for child in node.get_children():
		found.append(child)
		found.append_array(_descendants(child))
	return found


func _find_adapter() -> MouseKeyboardAdapter:
	var adapters: Variant = InputManager.get("_adapters")
	if adapters == null:
		return null
	for adapter: Variant in adapters:
		if adapter is MouseKeyboardAdapter:
			return adapter as MouseKeyboardAdapter
	return null


func _as_strings(ids: Array[StringName]) -> PackedStringArray:
	var out := PackedStringArray()
	for id in ids:
		out.append(String(id))
	return out


func _finish() -> void:
	_done = true
	set_process(false)
	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	_tree.quit(1 if _failed > 0 else 0)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
