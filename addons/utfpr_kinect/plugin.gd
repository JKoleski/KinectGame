## Turns the utfpr_kinect module on and off in a project.
##
## Enabling the plugin adds the two autoloads the module needs, in the order it
## needs them (UTFKctAccessibilityManager first, because UTFKctInputManager
## reads the profile in its own _ready), adds the module's input actions when
## the project does not already have them, and saves project.godot. Disabling
## it removes the autoloads that point at this module and leaves everything
## else, including the input actions, in place. Enabling it again over a
## project that lists UTFKctInputManager first moves it after the other.
##
## Every time the editor loads the plugin it also registers the utfpr_kinect/
## project settings with their defaults and hints (see [UTFKctSettings]), so
## they show in Project Settings. A setting left at its default is not written
## to project.godot.
@tool
extends EditorPlugin

const ACCESSIBILITY_AUTOLOAD := "UTFKctAccessibilityManager"
const INPUT_AUTOLOAD := "UTFKctInputManager"
const AUTOLOADS: Array[Array] = [
	[ACCESSIBILITY_AUTOLOAD, "res://addons/utfpr_kinect/core/accessibility_manager.gd"],
	[INPUT_AUTOLOAD, "res://addons/utfpr_kinect/core/input_manager.gd"],
]

## Action name -> physical keys. Added only when the project lacks the action,
## so a host's own bindings always win.
const ACTIONS: Dictionary = {
	"debug_swipe_left": [KEY_A, KEY_LEFT],
	"debug_swipe_right": [KEY_D, KEY_RIGHT],
	"debug_toggle_overlay": [KEY_F1],
	"debug_recalibrate": [KEY_F2],
	"calibration_skip": [KEY_SPACE, KEY_ENTER],
}


func _enter_tree() -> void:
	register_settings()


func _enable_plugin() -> void:
	register_settings()
	_add_autoloads()
	_add_actions()
	ProjectSettings.save()


func _disable_plugin() -> void:
	for autoload: Array in AUTOLOADS:
		var key := "autoload/%s" % autoload[0]
		if ProjectSettings.has_setting(key) and _autoload_path(str(ProjectSettings.get_setting(key))) == autoload[1]:
			remove_autoload_singleton(autoload[0])


## The script path behind an autoload entry. The editor stores "*res://..." or,
## since 4.4, "*uid://...".
static func _autoload_path(value: String) -> String:
	var path := value.trim_prefix("*")
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if ResourceUID.has_id(id):
			return ResourceUID.get_id_path(id)
	return path


## Every utfpr_kinect/ setting with its default as the revert value and its
## hint for the inspector. A value the project already set is kept.
static func register_settings() -> void:
	for entry: Dictionary in UTFKctSettings.TABLE:
		var name: String = UTFKctSettings.PREFIX + str(entry["name"])
		if not ProjectSettings.has_setting(name):
			ProjectSettings.set_setting(name, entry["default"])
		ProjectSettings.set_initial_value(name, entry["default"])
		ProjectSettings.add_property_info({
			"name": name,
			"type": entry["type"],
			"hint": entry["hint"],
			"hint_string": entry["hint_string"],
		})
		ProjectSettings.set_as_basic(name, true)


func _add_autoloads() -> void:
	var access_key := "autoload/%s" % ACCESSIBILITY_AUTOLOAD
	var input_key := "autoload/%s" % INPUT_AUTOLOAD
	var has_access := ProjectSettings.has_setting(access_key)
	var has_input := ProjectSettings.has_setting(input_key)
	var ordered := has_access and has_input and ProjectSettings.get_order(input_key) > ProjectSettings.get_order(access_key)
	if ordered:
		return
	# The input manager must load after the accessibility manager. If it is
	# alone, or listed first, take it out; adding it again puts it last.
	if has_input:
		remove_autoload_singleton(INPUT_AUTOLOAD)
	for autoload: Array in AUTOLOADS:
		if autoload[0] == ACCESSIBILITY_AUTOLOAD and has_access:
			continue
		add_autoload_singleton(autoload[0], autoload[1])


static func _add_actions() -> void:
	for action: String in ACTIONS:
		var key := "input/%s" % action
		if ProjectSettings.has_setting(key):
			continue
		var events: Array = []
		for keycode: Key in ACTIONS[action]:
			var event := InputEventKey.new()
			event.device = -1
			event.physical_keycode = keycode
			events.append(event)
		ProjectSettings.set_setting(key, {"deadzone": 0.2, "events": events})
