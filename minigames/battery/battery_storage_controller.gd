## Carry solar power along a diagonal route four times, then deliver it to the
## city. The route uses the player's calibrated horizontal and vertical reach.
## Two tracked hands can bridge adjacent stations at once; one hand remains enough.
extends MinigameController

enum Phase { CHARGING, DELIVERING }

const SOLAR_MAX_X := 0.24
const SOLAR_MIN_Y := 0.60
const BATTERY_MIN_X := 0.42
const BATTERY_MAX_X := 0.58
const BATTERY_MAX_Y := 0.44
const CITY_MIN_X := 0.76
const CITY_MIN_Y := 0.60
const TRIPS_TO_FILL := 4
const ROUTE_KEYS: Array[String] = [
	"gameplay.battery.battery_storage.zone_solar",
	"gameplay.battery.battery_storage.zone_battery",
	"gameplay.battery.battery_storage.zone_city",
]

@export var battery_path: NodePath
@export var solar_producer_path: NodePath
@export var sun_path: NodePath
@export var city_root_path: NodePath
@export var give_back_audio: StringName = &""

var phase: Phase = Phase.CHARGING
var completed_trips: int = 0
var carrying_energy: bool = false

var _storage: EnergyStorage
var _highlight: Highlightable
var _dwell: DwellTarget
var _route_cards: Array[PanelContainer] = []
var _two_hand_ready: bool = true


func _on_intro() -> void:
	set_process(false)
	var battery := get_node_or_null(battery_path) as Node3D
	if battery == null:
		return
	_storage = battery.get_node_or_null(^"Storage") as EnergyStorage
	_dwell = battery.get_node_or_null(^"Dwell") as DwellTarget
	_highlight = battery.get_node_or_null(^"Highlight") as Highlightable
	_route_cards = [
		get_node(^"RouteLayer/Route/Solar") as PanelContainer,
		get_node(^"RouteLayer/Route/Battery") as PanelContainer,
		get_node(^"RouteLayer/Route/City") as PanelContainer,
	]
	if _dwell != null:
		_dwell.enabled = false
	LocalizationManager.locale_changed.connect(_refresh_route_labels)
	get_viewport().size_changed.connect(_resize_route_ui)
	_resize_route_ui()
	_refresh_route_labels()
	_refresh_route()


func _on_activate() -> void:
	set_process(true)
	_refresh_route()


func _on_input_enabled(enabled: bool) -> void:
	# The old battery dwell stays off even when the base enables all interactables.
	if _dwell != null:
		_dwell.enabled = false
	if not enabled:
		# A missing hand or pause cannot finish a trip from a stale cursor position.
		carrying_energy = false
		_two_hand_ready = true
	_refresh_route()


func _process(delta: float) -> void:
	if state == State.SUCCESS and _storage != null:
		_storage.discharge(delta)
		if _storage.is_empty():
			set_process(false)
		return
	if not is_input_enabled() or not InputManager.is_player_tracked() or _storage == null:
		return
	var hands := InputManager.get_normalized_hands()
	if _try_two_hand_transfer(hands):
		return
	visit_hand_position(InputManager.get_normalized_hand_position())


## Public so the same diagonal visit sequence can be checked with a synthetic
## hand. Input remains gated here; tests do not bypass pause or tracking.
func visit_hand_position(point: Vector2) -> void:
	if not is_input_enabled() or not InputManager.is_player_tracked() or _storage == null:
		return
	if phase == Phase.CHARGING:
		if not carrying_energy and _in_solar(point):
			carrying_energy = true
			_refresh_route()
		elif carrying_energy and _in_battery(point):
			_finish_charge_trip()
	elif not carrying_energy and _in_battery(point):
		carrying_energy = true
		_refresh_route()
	elif carrying_energy and _in_city(point):
		_finish_delivery_trip()


func _in_solar(point: Vector2) -> bool:
	return point.x <= SOLAR_MAX_X and point.y >= SOLAR_MIN_Y


func _in_battery(point: Vector2) -> bool:
	return point.x >= BATTERY_MIN_X and point.x <= BATTERY_MAX_X and point.y <= BATTERY_MAX_Y


func _in_city(point: Vector2) -> bool:
	return point.x >= CITY_MIN_X and point.y >= CITY_MIN_Y


## A simultaneous reach with both hands powers a station as soon as each hand
## occupies one end of the route. One hand must leave before it can count again.
func _try_two_hand_transfer(hands: Dictionary) -> bool:
	if not is_input_enabled() or not InputManager.is_player_tracked() or _storage == null:
		return false
	if hands.size() < 2:
		_two_hand_ready = true
		return false
	var left: Vector2 = hands.get(&"left", Vector2(-1.0, -1.0))
	var right: Vector2 = hands.get(&"right", Vector2(-1.0, -1.0))
	var paired := false
	if phase == Phase.CHARGING:
		paired = (_in_solar(left) and _in_battery(right)) or (_in_solar(right) and _in_battery(left))
	else:
		paired = (_in_battery(left) and _in_city(right)) or (_in_battery(right) and _in_city(left))
	if not paired:
		_two_hand_ready = true
		return false
	if not _two_hand_ready:
		return true
	_two_hand_ready = false
	if phase == Phase.CHARGING:
		_finish_charge_trip()
	else:
		_finish_delivery_trip()
	return true


func _finish_delivery_trip() -> void:
	carrying_energy = false
	_refresh_route()
	complete_objective()


func _finish_charge_trip() -> void:
	carrying_energy = false
	completed_trips += 1
	_storage.add_energy(_storage.capacity / float(TRIPS_TO_FILL))
	feedback().emit_progress(float(completed_trips) / float(TRIPS_TO_FILL))
	AudioManager.play_sfx(&"battery_charging")
	if completed_trips >= TRIPS_TO_FILL:
		phase = Phase.DELIVERING
		complete_objective()
		_sun_goes_down()
		_ask_give_back()
	_refresh_route()


func _ask_give_back() -> void:
	var key := NarrationTexts.key_for(give_back_audio)
	if not key.is_empty() and LocalizationManager.has(key):
		instruct(LocalizationManager.text(key), give_back_audio)


func _on_success() -> void:
	power_city(city_root_path)
	feedback().emit_progress(1.0)
	AudioManager.play_sfx(&"battery_discharging")


func _sun_goes_down() -> void:
	var producer := get_node_or_null(solar_producer_path) as EnergyProducer
	if producer != null:
		producer.current_efficiency = 0.0
	var sun := get_node_or_null(sun_path) as Sprite3D
	if sun != null:
		sun.modulate.a = 0.25


func _refresh_route_labels(_code: String = "") -> void:
	if _route_cards.size() != 3:
		return
	for i in range(3):
		var label := _route_cards[i].get_node(^"Content/Label") as Label
		label.text = "%s  %s" % [LocalizationManager.text(ROUTE_KEYS[i]), "↓" if i == 1 else "↑"]


func _resize_route_ui() -> void:
	if _route_cards.size() != 3:
		return
	var viewport := get_viewport().get_visible_rect().size
	var compact := viewport.x < 1000.0 or viewport.y < 800.0
	var route := get_node(^"RouteLayer/Route") as HBoxContainer
	var instruction_height := minf(176.0, viewport.y * 0.34)
	var instruction_bottom := minf(42.0, viewport.y * 0.05)
	var route_height := 78.0 if compact else 110.0
	route.set_anchors_preset(Control.PRESET_TOP_LEFT)
	route.position = Vector2(viewport.x * 0.08,
		viewport.y - instruction_bottom - instruction_height - route_height - (34.0 if compact else 140.0))
	route.size = Vector2(viewport.x * 0.84, route_height)
	for card in _route_cards:
		var content := card.get_node(^"Content") as HBoxContainer
		var icon := card.get_node(^"Content/Icon") as TextureRect
		var label := card.get_node(^"Content/Label") as Label
		content.add_theme_constant_override(&"separation", 8 if compact else 16)
		icon.custom_minimum_size = Vector2(52, 52) if compact else Vector2(76, 76)
		label.add_theme_font_size_override(&"font_size", 20 if compact else 28)
	_refresh_route()


func _refresh_route() -> void:
	if _route_cards.size() != 3:
		return
	var target := 0
	if phase == Phase.CHARGING:
		target = 1 if carrying_energy else 0
	else:
		target = 2 if carrying_energy else 1
	for i in range(3):
		var active := i == target and state == State.ACTIVE and is_input_enabled()
		_route_cards[i].add_theme_stylebox_override(&"panel", _card_style(active))
		_route_cards[i].modulate.a = 1.0 if active else 0.7
	point_at(_highlight, target == 1 and is_input_enabled())


func _card_style(active: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("12313d") if active else Color(0.07, 0.16, 0.20, 0.82)
	style.border_color = Color("58e6d0") if active else Color("52727a")
	style.set_border_width_all(5 if active else 2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style
