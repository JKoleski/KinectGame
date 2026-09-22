## How much of the city has its lights on, as five pips.
##
## The on and off pips are different shapes, not different colours: a solid
## zigzag bolt against a hollow socket with a flat dash (docs/ASSETS.md). That
## is deliberate and must survive any restyle, because a player with no colour
## vision has to be able to count this meter. The written count underneath says
## the same thing a third way.
##
## The meter only listens. It never computes city energy and never asks for it
## to change; GameManager owns that number and announces it.
class_name EnergyMeter
extends Control

const PIP_COUNT: int = 5

const TEXTURE_ON: Texture2D = preload("res://assets/ui/symbols/energy_bolt_on.svg")
const TEXTURE_OFF: Texture2D = preload("res://assets/ui/symbols/energy_bolt_off.svg")

@export var pip_container_path: NodePath
@export var count_label_path: NodePath
@export var title_label_path: NodePath

@export var pip_size: Vector2 = Vector2(96.0, 96.0)
## Localization key for the title. A label key, not a sentence: the words live
## in locales/<locale>.json.
@export var title_key: String = "ui.energy_meter.title"

var _pips: Array[TextureRect] = []
var _container: Container
var _count_label: Label
var _title_label: Label
var _lit: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_container = get_node_or_null(pip_container_path) as Container
	_count_label = get_node_or_null(count_label_path) as Label
	_title_label = get_node_or_null(title_label_path) as Label

	if _title_label != null and not title_key.is_empty():
		_title_label.text = LocalizationManager.text(title_key)

	_build_pips()
	GameManager.city_energy_changed.connect(_on_city_energy_changed)
	set_energy(GameManager.get_city_energy())


## Pips lit for a 0..1 city energy value.
##
## Any energy at all lights the first pip. Rounding down would show an empty
## meter to a player who just brought a plant back online, and the first thing
## they do should visibly count for something.
static func pips_for_energy(value: float) -> int:
	var clamped := clampf(value, 0.0, 1.0)
	if clamped <= 0.0:
		return 0
	return clampi(int(ceil(clamped * float(PIP_COUNT))), 1, PIP_COUNT)


func set_energy(value: float) -> void:
	_set_lit(pips_for_energy(value))


func get_lit_count() -> int:
	return maxi(_lit, 0)


func _on_city_energy_changed(value: float) -> void:
	set_energy(value)


func _set_lit(lit: int) -> void:
	if lit == _lit:
		return
	_lit = lit

	for i in _pips.size():
		var pip := _pips[i]
		var on := i < lit
		pip.texture = TEXTURE_ON if on else TEXTURE_OFF
		# The shape already carries the state. This only stops an off pip from
		# competing with a lit one for attention, and never distinguishes them
		# on its own.
		pip.modulate.a = 1.0 if on else 0.75

	if _count_label != null:
		_count_label.text = LocalizationManager.text(&"ui.count") % [lit, PIP_COUNT]


func _build_pips() -> void:
	if _container == null:
		return
	for child in _container.get_children():
		child.queue_free()
	_pips.clear()

	for i in PIP_COUNT:
		var pip := TextureRect.new()
		pip.name = "Pip%d" % i
		pip.texture = TEXTURE_OFF
		pip.custom_minimum_size = pip_size
		pip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_container.add_child(pip)
		_pips.append(pip)
