## Headless check that addons/utfpr_kinect stands on its own.
##
##     godot --headless --path . -s tests/test_module_boundary.gd
##
## Exits 0 when everything passes, 1 otherwise. No .gd, .tscn or .tres under
## the addon, comments included, may name one of this game's autoloads or data
## scripts, or point at a res:// path outside the addon. The list of names is
## this game's, so the check lives here and not in the module.
##
## The module's own screen checks are
## res://addons/utfpr_kinect/tests/test_module_screens.gd.
extends SceneTree

const ADDON := "res://addons/utfpr_kinect"
const SCANNED_EXTENSIONS: PackedStringArray = ["gd", "tscn", "tres"]
const FORBIDDEN_NAMES: PackedStringArray = [
	"LocalizationManager", "AudioManager", "SceneManager", "SaveManager", "GameManager",
	"NarrationTexts", "EnergySliceRules",
]
## Folders under the addon that hold no Godot sources (the bridge is C# and
## native binaries).
const SKIPPED_FOLDERS: PackedStringArray = ["bridge"]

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
	print("")
	print("=== Module boundary tests ===")
	print("")
	_test_sources_stay_inside_the_addon()
	print("")
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


# --- Source scan -------------------------------------------------------------


func _test_sources_stay_inside_the_addon() -> void:
	_begin("no addon source names a game autoload or a path outside the addon")
	var files := _files_under(ADDON)
	_expect(files.size() >= 40, "the scan found the addon sources (%d files)" % files.size())
	# A path with at least one folder, so "res://" itself and prose such as
	# "a res:// path" do not count.
	var outside := RegEx.create_from_string("res://(?!addons/utfpr_kinect(?![A-Za-z0-9_.-]))[A-Za-z0-9_.-]+/[^\"'\\s)]*")
	var offenders: PackedStringArray = []
	for path in files:
		var source := FileAccess.get_file_as_string(path)
		for word in FORBIDDEN_NAMES:
			if source.contains(word):
				offenders.append("%s names %s" % [path.trim_prefix(ADDON + "/"), word])
		for found in outside.search_all(source):
			offenders.append("%s points at %s" % [path.trim_prefix(ADDON + "/"), found.get_string()])
	_expect(offenders.is_empty(), "every addon source stays inside the addon (%s)" % [offenders])


func _files_under(folder: String) -> PackedStringArray:
	var found: PackedStringArray = []
	for file_name in DirAccess.get_files_at(folder):
		if SCANNED_EXTENSIONS.has(file_name.get_extension()):
			found.append("%s/%s" % [folder, file_name])
	for child in DirAccess.get_directories_at(folder):
		if folder == ADDON and SKIPPED_FOLDERS.has(child):
			continue
		found.append_array(_files_under("%s/%s" % [folder, child]))
	return found


# --- Helpers -----------------------------------------------------------------


func _begin(title: String) -> void:
	print("- %s" % title)


func _expect(condition: bool, description: String) -> void:
	if condition:
		_passed += 1
		print("    ok    %s" % description)
	else:
		_failed += 1
		print("    FAIL  %s" % description)
