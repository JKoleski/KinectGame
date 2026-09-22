## Renders a scene to a PNG and quits. A development tool, not a test.
##
##     godot --path . tests/screenshot.tscn -- res://scenes/minigames/hydro_blockage.tscn out.png 180
##
## Arguments after the bare `--` are: the scene to open, the file to write, and
## optionally how many frames to let run first. The wait matters: the activities
## animate water, spin wheels and fade instruction panels in, so a grab on frame
## one shows a scene that has not settled.
##
## The grabber reparents itself onto the tree root before opening anything,
## because opening a scene frees the one that asked for it.
extends Node

const DEFAULT_FRAMES: int = 150

var _target: String = ""
var _output: String = ""
var _frames: int = DEFAULT_FRAMES
var _elapsed: int = 0
var _opened: bool = false
var _tree: SceneTree = null
var _site: StringName = &""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() >= 1:
		_target = args[0]
	if args.size() >= 2:
		_output = args[1]
	if args.size() >= 3:
		_frames = maxi(2, int(args[2]))
	if args.size() >= 4:
		_site = StringName(args[3])

	if _target.is_empty() or _output.is_empty():
		push_error("screenshot: expected -- <scene> <output.png> [frames]")
		get_tree().quit(2)
		return

	# Survive the scene change that is about to happen. Reparenting has to wait
	# for the tree to stop building children, hence the deferred call.
	_install.call_deferred()


func _install() -> void:
	# Cache the tree: once remove_child has run this node is outside it and
	# get_tree() returns null.
	_tree = get_tree()
	var parent := get_parent()
	if parent != null and parent != _tree.root:
		parent.remove_child(self)
		_tree.root.add_child(self)
	_open.call_deferred()


func _open() -> void:
	var error := _tree.change_scene_to_file(_target)
	if error != OK:
		push_error("screenshot: could not open %s (%d)" % [_target, error])
		_tree.quit(3)
		return
	_opened = true
	set_process(true)


## Put the city camera on a named site, using CityController's own public
## framing, so a screenshot can be taken of a site the session has not reached.
func _focus_site() -> void:
	if String(_site).is_empty():
		return
	var city := _tree.current_scene as CityController
	if city == null:
		return
	var site := city.get_site(_site)
	var camera := city.get_camera()
	if site == null or camera == null:
		push_warning("screenshot: no site \"%s\"" % String(_site))
		return
	camera.global_position = site.camera_focus_point() + city.camera_back_offset()


func _process(_delta: float) -> void:
	if not _opened:
		return
	_elapsed += 1
	# A few frames in, so the new scene has run its own _ready first: the city
	# controller sets the camera up there and would undo an earlier move.
	if _elapsed == 5:
		_focus_site()
	if _elapsed < _frames:
		return
	set_process(false)
	await RenderingServer.frame_post_draw
	var cam := get_viewport().get_camera_3d()
	var scene := _tree.current_scene
	print("DBG scene=%s children=%s" % [scene, scene.get_children()])
	if cam != null:
		print("DBG unproject origin=%s behind=%s" % [cam.unproject_position(Vector3.ZERO), cam.is_position_behind(Vector3.ZERO)])
		print("DBG basis=%s" % cam.global_transform.basis)
		print("DBG viewport size=%s world3d=%s" % [get_viewport().get_visible_rect().size, get_viewport().world_3d])
	print("screenshot: camera %s" % ("none" if cam == null else "%s at %s" % [cam.get_path(), cam.global_position]))
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(_output)
	print("screenshot: %s -> %s (%d), frames %d" % [_target, _output, error, _elapsed])
	_tree.quit(0 if error == OK else 4)
