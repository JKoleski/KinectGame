## Adds up what the city makes, compares it to what the city wants, and hands the
## answer to GameManager.
##
## There is no grid simulation here and there is not going to be one. No voltage,
## no frequency, no losses, no time of day. The player needs one relationship to
## be legible: more generation means more of the city lit. Anything else would
## make the cause and effect harder to see without teaching anything.
##
## Producers, consumers and storage register themselves through groups, so a
## building dropped into the city scene is wired by existing rather than by a
## NodePath someone has to remember to set.
class_name EnergyNetwork
extends Node

signal totals_changed(generation: float, demand: float, city_energy: float)

## Push the result into GameManager so [signal GameManager.city_energy_changed]
## reflects real generation instead of the placeholder step count.
@export var feed_game_manager: bool = true

## Pick everything in the energy groups up automatically at ready. Off is for a
## caller that wants to hand-pick its members, which is mostly tests.
@export var auto_collect: bool = true

## Let storage cover the gap when generation falls short. The battery activities
## turn this on; before that the city simply dims.
@export var storage_covers_shortfall: bool = false

var _producers: Array[EnergyProducer] = []
var _consumers: Array[EnergyConsumer] = []
var _storage: Array[EnergyStorage] = []

var _generation: float = 0.0
var _demand: float = 0.0
var _city_energy: float = 0.0
var _recalculation_queued: bool = false


func _ready() -> void:
	if auto_collect:
		collect_from_groups()
	recalculate()


## Pick up everything already in the tree. Called once at ready; call it again
## after spawning something that carries energy components.
func collect_from_groups() -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group(EnergyProducer.GROUP):
		register_producer(node as EnergyProducer)
	for node in get_tree().get_nodes_in_group(EnergyConsumer.GROUP):
		register_consumer(node as EnergyConsumer)
	for node in get_tree().get_nodes_in_group(EnergyStorage.GROUP):
		register_storage(node as EnergyStorage)


func register_producer(p: EnergyProducer) -> void:
	if p == null or _producers.has(p):
		return
	_producers.append(p)
	p.output_changed.connect(_on_component_changed)
	p.tree_exiting.connect(_on_producer_leaving.bind(p))
	queue_recalculation()


func register_consumer(c: EnergyConsumer) -> void:
	if c == null or _consumers.has(c):
		return
	_consumers.append(c)
	c.tree_exiting.connect(_on_consumer_leaving.bind(c))
	queue_recalculation()


func register_storage(s: EnergyStorage) -> void:
	if s == null or _storage.has(s):
		return
	_storage.append(s)
	s.stored_changed.connect(_on_storage_changed)
	s.tree_exiting.connect(_on_storage_leaving.bind(s))
	queue_recalculation()


func get_city_energy() -> float:
	return _city_energy


func get_generation() -> float:
	return _generation


func get_demand() -> float:
	return _demand


func get_surplus() -> float:
	return _generation - _demand


## How much the batteries are holding, 0..1 across all of them.
func get_storage_ratio() -> float:
	var total := 0.0
	var capacity := 0.0
	for s in _storage:
		if is_instance_valid(s):
			total += s.stored_energy
			capacity += maxf(0.0, s.capacity)
	if capacity <= 0.0:
		return 0.0
	return clampf(total / capacity, 0.0, 1.0)


## Batch several changes into one recompute, and land after whatever else is
## happening this frame. GameManager nudges city energy itself when a minigame
## completes; deferring means the real total is the value that sticks.
func queue_recalculation() -> void:
	if _recalculation_queued:
		return
	_recalculation_queued = true
	recalculate.call_deferred()


func recalculate() -> void:
	_recalculation_queued = false
	_prune()

	_generation = 0.0
	for p in _producers:
		_generation += p.output()

	_demand = 0.0
	for c in _consumers:
		_demand += c.demand()

	var available := _generation
	if storage_covers_shortfall and available < _demand:
		available += _stored_total()

	# A city that wants nothing is a city whose needs are met. Saying 0 here
	# would black out an empty scene, and dividing would be worse.
	if _demand <= 0.0:
		_city_energy = 1.0
	else:
		_city_energy = clampf(available / _demand, 0.0, 1.0)

	_allocate(available)

	totals_changed.emit(_generation, _demand, _city_energy)
	if feed_game_manager:
		GameManager.set_city_energy(_city_energy)


## Serve consumers highest priority first until the budget runs out. This is the
## whole of the "grid": a queue and a running total.
func _allocate(budget: float) -> void:
	var ordered: Array[EnergyConsumer] = _consumers.duplicate()
	ordered.sort_custom(func(a: EnergyConsumer, b: EnergyConsumer) -> bool:
		return a.priority > b.priority)

	var left := budget
	for c: EnergyConsumer in ordered:
		var need := c.demand()
		if need <= left:
			left -= need
			c.powered = true
		else:
			c.powered = false


func _stored_total() -> float:
	var total := 0.0
	for s in _storage:
		if is_instance_valid(s):
			total += s.stored_energy
	return total


func _prune() -> void:
	_producers = _producers.filter(func(p: EnergyProducer) -> bool: return is_instance_valid(p))
	_consumers = _consumers.filter(func(c: EnergyConsumer) -> bool: return is_instance_valid(c))
	_storage = _storage.filter(func(s: EnergyStorage) -> bool: return is_instance_valid(s))


func _on_component_changed(_output: float) -> void:
	queue_recalculation()


func _on_storage_changed(_stored: float, _capacity: float) -> void:
	if storage_covers_shortfall:
		queue_recalculation()


func _on_producer_leaving(p: EnergyProducer) -> void:
	_producers.erase(p)
	queue_recalculation()


func _on_consumer_leaving(c: EnergyConsumer) -> void:
	_consumers.erase(c)
	queue_recalculation()


func _on_storage_leaving(s: EnergyStorage) -> void:
	_storage.erase(s)
	queue_recalculation()
