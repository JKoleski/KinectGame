## The minigames the hub offers, in hub order.
##
## Each game's title and tagline keys are ui.<id>.title and ui.<id>.tagline.
## The game lists both in its own _text_keys(), which is where the
## localization test sees them, so a game that has not landed yet leaves no
## dangling key here.
extends RefCounted

const ICONS := "res://assets/ui/theme/icons/"
## "accent" colours the game's icon and badge on the hub. "music" names the track when it is not the game's id.
const ALL: Array[Dictionary] = [
	{"id": &"energy_slice", "scene": "res://scenes/minigames/energy_slice.tscn", "icon": ICONS + "comet.svg",
		"accent": Color("ffbe3d")},
	{"id": &"sort_it", "scene": "res://scenes/minigames/sort_it.tscn", "icon": ICONS + "bin.svg",
		"accent": Color("5cc9d6")},
	{"id": &"plant_city", "scene": "res://scenes/minigames/plant_city.tscn", "icon": ICONS + "leaf.svg",
		"accent": Color("8fd65a")},
	{"id": &"traffic", "scene": "res://scenes/minigames/traffic.tscn", "icon": ICONS + "traffic_light.svg",
		"accent": Color("ff8f6b")},
	{"id": &"ecobot", "scene": "res://scenes/minigames/ecobot.tscn", "icon": ICONS + "robot.svg",
		"accent": Color("7fc8f8"), "music": &"plant_city"},
	{"id": &"salvar_e_descartar", "scene": "res://scenes/minigames/salvar_e_descartar.tscn",
		"icon": ICONS + "wind_turbine.svg", "accent": Color("c9a7ff"), "music": &"sort_it"},
]


## The entries whose scene is on disk, each with "title_key" and "tagline_key" added.
static func available() -> Array[Dictionary]:
	return filter_available(ALL)


static func filter_available(entries: Array[Dictionary]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry: Dictionary in entries:
		if ResourceLoader.exists(String(entry["scene"])):
			found.append(_described(entry))
	return found


## The entry for [param id] whether or not its scene exists, or an empty dictionary.
static func find(id: StringName) -> Dictionary:
	for entry: Dictionary in ALL:
		if entry["id"] == id:
			return _described(entry)
	return {}


static func is_registered(id: StringName) -> bool:
	return not find(id).is_empty()


static func scene_path(id: StringName) -> String:
	return String(find(id).get("scene", ""))


static func _described(entry: Dictionary) -> Dictionary:
	var described := entry.duplicate()
	described["title_key"] = "ui.%s.title" % String(entry["id"])
	described["tagline_key"] = "ui.%s.tagline" % String(entry["id"])
	return described
