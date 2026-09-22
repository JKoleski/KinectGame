## Carry solar power to the battery in four comfortable hand trips. When the
## sun fades, carry the stored power to the city. Zones are wide and a visit
## counts on entry, with no hold, speed threshold, or time limit.
extends MinigameController

enum Phase { CHARGING, DELIVERING }

const SOLAR_MAX_X := 0.31
const BATTERY_MIN_X := 0.37
const BATTERY_MAX_X := 0.63
const CITY_MIN_X := 0.69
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
	_refresh_route()


func _process(delta: float) -> void:
	if state == State.SUCCESS and _storage != null:
		_storage.discharge(delta)
		if _storage.is_empty():
			set_process(false)
		return
	if not is_input_enabled() or not InputManager.is_player_tracked() or _storage == null:
		return
	visit_hand_x(InputManager.get_normalized_hand_position().x)


## Public so the same visit sequence can be checked with a synthetic hand.
## Input remains gated here; tests do not bypass pause or tracking.
func visit_hand_x(x: float) -> void:
	if not is_input_enabled() or not InputManager.is_player_tracked() or _storage == null:
		return
	if phase == Phase.CHARGING:
		if not carrying_energy and x <= SOLAR_MAX_X:
			carrying_energy = true
			_refresh_route()
		elif carrying_energy and x >= BATTERY_MIN_X and x <= BATTERY_MAX_X:
			_finish_charge_trip()
	elif not carrying_energy and x >= BATTERY_MIN_X and x <= BATTERY_MAX_X:
		carrying_energy = true
		_refresh_route()
	elif carrying_energy and x >= CITY_MIN_X:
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
		label.text = LocalizationManager.text(ROUTE_KEYS[i])


func _resize_route_ui() -> void:
	if _route_cards.size() != 3:
		return
	var compact := get_viewport().get_visible_rect().size.x < 1000.0
	for card in _route_cards:
		var content := card.get_node(^"Content") as HBoxContainer
		var icon := card.get_node(^"Content/Icon") as TextureRect
		var label := card.get_node(^"Content/Label") as Label
		content.add_theme_constant_override(&"separation", 8 if compact else 16)
		icon.custom_minimum_size = Vector2(52, 52) if compact else Vector2(76, 76)
		label.add_theme_font_size_override(&"font_size", 20 if compact else 30)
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
	style.bg_color = Color(0.92, 0.99, 0.96, 0.94) if active else Color(0.91, 0.95, 0.96, 0.88)
	style.border_color = Color(0.06, 0.35, 0.39) if active else Color(0.26, 0.35, 0.39)
	style.set_border_width_all(6 if active else 2)
	style.set_corner_radius_all(18)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style
