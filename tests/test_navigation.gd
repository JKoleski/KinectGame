## Walks every registered minigame through the real routes: hub tile, the game's own
## Settings button and back, the game's own Games button to the hub.
##
##     godot --headless --path . -s tests/test_navigation.gd
##
## Exits 0 when everything passes, 1 otherwise.
## Nothing that names an autoload is referenced at compile time: the autoloads exist only from the first process frame.
extends SceneTree

const Minigames = preload("res://data/minigames.gd")
const HUB_SCENE := "res://scenes/hub.tscn"
const SETTINGS_SCENE := "res://scenes/settings.tscn"
## Start screens build their buttons over a few frames.
const SETTLE_FRAMES := 8

var _sm: Node
var _text: Node
var _audio: Node
var _unavailable: Array = []
var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	_run.call_deferred()
	return false


func _run() -> void:
	_sm = root.get_node(^"SceneManager")
	_text = root.get_node(^"LocalizationManager")
	_audio = root.get_node(^"AudioManager")
	_sm.connect(&"scene_unavailable", func(id: StringName, _path: String) -> void: _unavailable.append(id))
	print("")
	print("=== Navigation tests ===")
	print("")

	_test_every_game_is_on_the_hub()
	for entry: Dictionary in Minigames.ALL:
		await _test_routes(entry)
	await _test_hub_is_back_after_all_of_them()
	_expect(_unavailable.is_empty(), "no route asked for a missing scene (%s)" % [_unavailable])

	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _test_every_game_is_on_the_hub() -> void:
	print("- the hub offers every registered game")
	_expect(Minigames.available().size() == Minigames.ALL.size(), "every registered scene is on disk")
	for entry: Dictionary in Minigames.available():
		_expect(ResourceLoader.exists(String(entry["icon"])), "%s has its icon" % entry["id"])
		for key: String in [String(entry["title_key"]), String(entry["tagline_key"])]:
			_expect(String(_text.call("text", key)) != key, "%s has words for %s" % [entry["id"], key])


func _test_routes(entry: Dictionary) -> void:
	var id: StringName = entry["id"]
	print("- %s" % id)
	_sm.call("open_hub")
	await _arrive()
	_expect(_scene_path() == HUB_SCENE, "starts on the hub")

	var tile: Object = (current_scene.call("get_tiles") as Dictionary).get(StringName("hub_game_" + String(id)))
	_expect(tile != null, "has a tile on the hub")
	if tile == null:
		return
	tile.emit_signal(&"activated")
	await _arrive()
	_expect(_scene_path() == String(entry["scene"]), "the tile opens the game (%s)" % _scene_path())
	_expect(_sm.call("get_current_scene_id") == id, "SceneManager knows the game is open")
	_expect(_audio.call("music_id") == entry.get("music", id), "the game's track plays (%s)" % _audio.call("music_id"))

	var settings := _find_control_saying("ui.minigame.settings")
	_expect(settings != null, "the start screen has a Settings button")
	if settings != null:
		_fire(settings)
		await _arrive()
		_expect(_scene_path() == SETTINGS_SCENE, "Settings opens the settings screen (%s)" % _scene_path())
		current_scene.call("_on_panel_closed")
		await _arrive()
		_expect(_scene_path() == String(entry["scene"]), "closing settings returns to the game (%s)" % _scene_path())

	var games := _find_control_saying("ui.minigame.games")
	_expect(games != null, "the start screen has a Games button")
	if games != null:
		_fire(games)
		await _arrive()
		_expect(_scene_path() == HUB_SCENE, "Games returns to the hub (%s)" % _scene_path())
		_expect(_audio.call("music_id") == &"menu", "the hub's track plays again")


func _test_hub_is_back_after_all_of_them() -> void:
	print("- after every game")
	_sm.call("open_settings")
	await _arrive()
	current_scene.call("_on_panel_closed")
	await _arrive()
	_expect(_scene_path() == HUB_SCENE, "settings opened from the hub returns to the hub (%s)" % _scene_path())


## A control is found by its words, since each game builds its own screens.
func _find_control_saying(key: String) -> Control:
	var wanted := String(_text.call("text", key)).to_lower()
	return _search(current_scene, wanted)


func _search(node: Node, wanted: String) -> Control:
	for child: Node in node.get_children():
		if child is Control and (child as Control).is_visible_in_tree():
			if _is_pressable(child) and _says(child, wanted):
				return child
			var found := _search(child, wanted)
			if found != null:
				return found
	return null


func _is_pressable(node: Node) -> bool:
	return node.has_signal(&"pressed") or node.has_signal(&"activated")


func _says(node: Node, wanted: String) -> bool:
	if node is Button and (node as Button).text.to_lower() == wanted:
		return true
	if node is Label and (node as Label).text.to_lower() == wanted:
		return true
	for child: Node in node.get_children():
		if _says(child, wanted):
			return true
	return false


func _fire(control: Control) -> void:
	control.emit_signal(&"pressed" if control.has_signal(&"pressed") else &"activated")


func _arrive() -> void:
	await scene_changed
	for frame in SETTLE_FRAMES:
		await process_frame


func _scene_path() -> String:
	return current_scene.scene_file_path if current_scene != null else ""


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
