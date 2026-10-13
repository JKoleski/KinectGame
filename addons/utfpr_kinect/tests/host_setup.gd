## Finishes a throwaway test host the way enabling the plugin would: registers
## the utfpr_kinect/ project settings and adds the module's input actions, then
## saves project.godot. run_tests.ps1 and run_tests.sh call it after writing
## the host's project.godot with the two autoloads, because headless runs
## cannot enable an editor plugin.
##
##     godot --headless --path <host> -s res://addons/utfpr_kinect/tests/host_setup.gd
##
## Exits 0 when project.godot was saved.
extends SceneTree

const Plugin = preload("res://addons/utfpr_kinect/plugin.gd")


func _initialize() -> void:
	Plugin.register_settings()
	Plugin._add_actions()
	var err := ProjectSettings.save()
	for action: String in Plugin.ACTIONS:
		if not ProjectSettings.has_setting("input/%s" % action):
			print("host_setup: input/%s is missing" % action)
			err = FAILED
	print("host_setup: %s" % ("project.godot saved" if err == OK else "failed (%s)" % error_string(err)))
	quit(0 if err == OK else 1)
