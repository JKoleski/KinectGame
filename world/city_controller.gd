## The city. What the player comes back to between activities.
##
## Its whole job is: keep the sites in sync with the session script, point the
## camera at whatever is being worked on, and hold the energy network. The player
## never navigates anything here. There is no site selection, no map cursor and
## no menu, because choosing is a barrier and the session already knows what
## comes next.
##
## [b]The camera keeps one pitch and one distance forever.[/b] Only the point it
## aims at moves. Targets are picked in screen space against a fixed pixel radius
## (see [Interactable]), so a camera that dollied in or tilted at one site would
## quietly change how much precision the player needs there. Constant pitch and
## distance is what keeps a 140 px target 140 px wide at every site.
##
## [b]UI mount point.[/b] The scene carries a [CanvasLayer] named [code]UILayer[/code]
## at layer 10, deliberately empty. The interface stays 2D even though the world
## is not, and it mounts into that layer:
##
## [codeblock]
## var layer := (get_tree().current_scene as CityController).get_ui_layer()
## layer.add_child(my_energy_meter)
## [/codeblock]
##
## Everything screen-fixed belongs there: the energy meter, the instruction
## panel, the dwell ring and the cursor. It sits above the world and is unaffected
## by the camera, and nothing in this file adds children to it or reads them, so
## the two layers cannot collide. The cursor should sit on a higher layer than
## the panel; add its own CanvasLayer inside UILayer if ordering matters.
##
## Useful signals for a UI mounting here, all already public elsewhere:
## [signal GameManager.city_energy_changed], [signal GameManager.minigame_started],
## [signal EnergyNetwork.totals_changed] via [method get_energy_network], and
## [signal RenewableSite.problem_activated] on any node in the
## [code]renewable_sites[/code] group.
class_name CityController
extends Node3D

signal site_focused(site_id: StringName)
signal camera_arrived(site_id: StringName)

## Empty CanvasLayer the UI layer mounts into. Never populated here.
@export var ui_layer_path: NodePath

@export var camera_path: NodePath
@export var energy_network_path: NodePath
@export var day_night_path: NodePath

## Seconds for a full pan between two sites. Reduced motion cuts instead, which
## is both the accessible answer and a perfectly readable one.
@export var pan_time: float = 0.9

## Fixed camera framing. These are set once at ready and never touched again;
## changing one at runtime would change how big every target is on screen.
@export var camera_pitch_degrees: float = -27.0
@export var camera_yaw_degrees: float = -18.0
@export var camera_distance: float = 15.0

var _camera: Camera3D = null
var _network: EnergyNetwork = null
var _day_night: DayNightController = null
var _ui_layer: CanvasLayer = null

var _sites: Dictionary = {}
var _focused: StringName = &""
var _pan_from: Vector3 = Vector3.ZERO
var _pan_to: Vector3 = Vector3.ZERO
var _pan_elapsed: float = 0.0
var _panning: bool = false
var _pan_target_site: StringName = &""
var _camera_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	_camera = get_node_or_null(camera_path) as Camera3D
	_network = get_node_or_null(energy_network_path) as EnergyNetwork
	_day_night = get_node_or_null(day_night_path) as DayNightController
	_ui_layer = get_node_or_null(ui_layer_path) as CanvasLayer

	_camera_offset = camera_back_offset()
	if _camera != null and is_instance_valid(_camera):
		_camera.rotation_degrees = Vector3(camera_pitch_degrees, camera_yaw_degrees, 0.0)

	_collect_sites()

	GameManager.minigame_started.connect(_on_minigame_started)
	GameManager.site_restored.connect(_on_site_restored)

	set_process(false)
	# Catch up with a session already in progress: coming back from an activity
	# lands here mid-script, not at the start of one.
	_sync_with_session.call_deferred()


# --- What the UI layer needs -------------------------------------------------


## The empty CanvasLayer reserved for the UI. See the class documentation.
func get_ui_layer() -> CanvasLayer:
	return _ui_layer


func get_energy_network() -> EnergyNetwork:
	return _network


func get_day_night() -> DayNightController:
	return _day_night


func get_site(site_id: StringName) -> RenewableSite:
	return _sites.get(site_id, null) as RenewableSite


func get_sites() -> Array[RenewableSite]:
	var list: Array[RenewableSite] = []
	for key: StringName in _sites:
		list.append(_sites[key] as RenewableSite)
	return list


func get_focused_site() -> StringName:
	return _focused


func get_camera() -> Camera3D:
	return _camera


## Where the camera currently sits relative to whatever it is aiming at. Constant
## for the life of the scene, which is the point.
func camera_back_offset() -> Vector3:
	var basis := Basis.from_euler(Vector3(
		deg_to_rad(camera_pitch_degrees), deg_to_rad(camera_yaw_degrees), 0.0
	))
	return basis.z * maxf(0.1, camera_distance)


## The point the camera is aiming at right now, mid-pan included.
func camera_focus_point() -> Vector3:
	if _camera == null or not is_instance_valid(_camera):
		return Vector3.ZERO
	return _camera.global_position - _camera_offset


# --- Session sync ------------------------------------------------------------


func _collect_sites() -> void:
	for node in get_tree().get_nodes_in_group(RenewableSite.GROUP):
		var site := node as RenewableSite
		if site == null or String(site.site_id).is_empty():
			continue
		if _sites.has(site.site_id):
			push_warning("CityController: duplicate site_id \"%s\"." % String(site.site_id))
			continue
		_sites[site.site_id] = site


func _sync_with_session() -> void:
	for id: StringName in GameManager.get_completed():
		var restored := _site_for_minigame(id)
		if restored != null and not restored.resolved:
			restored.resolve_problem()

	var current := GameManager.get_current_site()
	if String(current).is_empty():
		return
	_focus_site(current)


func _on_minigame_started(id: StringName) -> void:
	var site := _site_for_minigame(id)
	if site == null:
		return
	_focus_site(site.site_id)


func _on_site_restored(site_id: StringName) -> void:
	var site := get_site(site_id)
	if site == null:
		return
	site.resolve_problem()


func _site_for_minigame(id: StringName) -> RenewableSite:
	for key: StringName in _sites:
		var site := _sites[key] as RenewableSite
		if site != null and site.handles_minigame(id):
			return site
	return null


## Highlight the site being worked on and take the camera there. Any previously
## highlighted site stands down, so exactly one place on screen is asking for
## attention at a time.
func _focus_site(site_id: StringName) -> void:
	var site := get_site(site_id)
	if site == null:
		return

	for key: StringName in _sites:
		var other := _sites[key] as RenewableSite
		if other != null and other != site and other.problem_active:
			other.problem_active = false

	_focused = site_id
	if not site.resolved:
		site.activate_problem()
	site_focused.emit(site_id)
	_pan_to_point(site.camera_focus_point(), site_id)


# --- Camera ------------------------------------------------------------------


func _pan_to_point(point: Vector3, site_id: StringName) -> void:
	_pan_target_site = site_id
	if _camera == null or not is_instance_valid(_camera):
		camera_arrived.emit(site_id)
		return

	if pan_time <= 0.0 or AccessibilityManager.is_reduced_motion():
		_camera.global_position = point + _camera_offset
		_panning = false
		set_process(false)
		camera_arrived.emit(site_id)
		return

	_pan_from = _camera.global_position - _camera_offset
	_pan_to = point
	_pan_elapsed = 0.0
	_panning = true
	set_process(true)


func _process(delta: float) -> void:
	if not _panning or _camera == null or not is_instance_valid(_camera):
		set_process(false)
		return
	_pan_elapsed += delta
	var t := clampf(_pan_elapsed / maxf(0.01, pan_time), 0.0, 1.0)
	# Ease in and out. A constant-speed pan starts and stops abruptly, which is
	# harder to follow than one that settles.
	var eased := t * t * (3.0 - 2.0 * t)
	_camera.global_position = _pan_from.lerp(_pan_to, eased) + _camera_offset
	if t >= 1.0:
		_panning = false
		set_process(false)
		camera_arrived.emit(_pan_target_site)
