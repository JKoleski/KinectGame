## The rules of Sort it: the item queue on the belt, scoring, penalties, stars, the
## ways a round ends, and the pure grab and drop helpers. Scene-free, so
## tests/test_sort_it.gd drives it directly. The numbers live in sort_it_config.gd.
class_name SortItRules
extends RefCounted


const Config = preload("res://minigames/sort_it/sort_it_config.gd")

const EASY := Config.EASY
const NORMAL := Config.NORMAL
const HARD := Config.HARD
const PAPER := Config.PAPER
const PLASTIC := Config.PLASTIC
const GLASS := Config.GLASS
const METAL := Config.METAL
const ORGANIC := Config.ORGANIC
const RECYCLABLE := Config.RECYCLABLE
const BIN_COLOURS := Config.BIN_COLOURS
const ITEMS := Config.ITEMS

## Why a round ended. Empty while it runs.
const END_TIME: StringName = &"time"
const END_QUEUE: StringName = &"queue"
const END_MISSED: StringName = &"missed"
const END_WRONG: StringName = &"wrong"

## Layout as shares of the view. The bin row sits just above the bottom edge,
## so a window whose bottom strip is hidden by a taskbar still shows the bins.
const BIN_BAND_SHARE := 0.27
const BIN_BOTTOM_MARGIN_SHARE := 0.05
const BIN_SIDE_MARGIN_SHARE := 0.04
const BIN_GAP_SHARE := 0.015
## Bins never grow wider than this share of the view height, so two bins stay bin-shaped.
const BIN_MAX_WIDTH_SHARE := 0.42
## The drop zone reaches this share of the view height above each bin's top.
const BIN_REACH_UP_SHARE := 0.12

const MODEL_DIR := "res://assets/models/sort_it/"
const KIT_MODEL_DIR := "res://assets/models/food_kit/"

var difficulty: int = NORMAL
var bin_gap_share: float = BIN_GAP_SHARE
var players: int = 1
var bins: Array[StringName] = []
var remove_hard_items: bool = false
var time_limit: float = 0.0
var queue_limit: int = 0

var elapsed: float = 0.0
var score: int = 0
var spawned: int = 0
var sorted: int = 0
var first_try: int = 0
var wrong_drops: int = 0
var guided: int = 0
var missed: int = 0
var best_streak: int = 0
var end_reason: StringName = &""
## The item that ended the round and the bin it belongs in, when one item did.
var ending_item: StringName = &""
var ending_bin: StringName = &""
## Seconds the belt has stayed at queue_limit or more.
var queue_over: float = 0.0
## uid -> {"uid", "id", "bin", "x", "wait", "tries", "holder"}. x is slots behind the front of the line.
var active: Dictionary = {}
## pointer -> current streak
var streaks: Dictionary = {}
## pointer -> items that seat sorted right
var sorted_by: Dictionary = {}

var _tuning: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _next_uid: int = 1
var _next_spawn_at: float = Config.FIRST_SPAWN_AT
var _bags: Dictionary = {}
var _last_id: StringName = &""


func _init(level: int = NORMAL, seats: int = 1, seed_value: int = 0, remove_hard: bool = false) -> void:
	difficulty = clampi(level, EASY, HARD)
	players = clampi(seats, 1, Config.MAX_PLAYERS)
	remove_hard_items = remove_hard
	_tuning = tuning(difficulty)
	bins = bins_for(difficulty)
	bin_gap_share = float(_tuning.get("bin_gap_share", BIN_GAP_SHARE))
	time_limit = float(_tuning.time_limit)
	queue_limit = int(_tuning.queue_limit)
	_rng.seed = seed_value
	for bin in bins:
		_bags[bin] = []


static func tuning(level: int) -> Dictionary:
	return Config.DIFFICULTIES[clampi(level, EASY, HARD)]


static func bins_for(level: int) -> Array[StringName]:
	var out: Array[StringName] = []
	out.assign(tuning(level).bins)
	return out


## The bin in `bin_set` that takes `material`, or &"" when none does.
static func bin_for(material: StringName, bin_set: Array[StringName]) -> StringName:
	if material in bin_set:
		return material
	if RECYCLABLE in bin_set and material in Config.RECYCLABLES:
		return RECYCLABLE
	return &""


static func item(id: StringName) -> Dictionary:
	for entry in ITEMS:
		if entry.id == id:
			return entry
	return {}


static func item_key(id: StringName) -> StringName:
	return StringName("ui.sort_it.items." + String(id))


static func bin_key(bin: StringName) -> StringName:
	return StringName("ui.sort_it.bins." + String(bin))


static func item_model_path(id: StringName) -> String:
	var entry := item(id)
	if entry.has("kit"):
		return KIT_MODEL_DIR + String(entry.kit) + ".glb"
	return MODEL_DIR + String(id) + ".glb"


static func item_tilt(id: StringName) -> float:
	return float(item(id).get("tilt", Config.ITEM_TILT_DEGREES))


static func item_turn(id: StringName) -> float:
	return Config.KIT_TURN_DEGREES if item(id).has("kit") else Config.OWN_TURN_DEGREES


static func bin_model_path(bin: StringName) -> String:
	return MODEL_DIR + "bin_" + String(bin) + ".glb"


## Points for a right drop at this streak.
static func points_for(streak: int, was_first_try: bool, multiplier: float = 1.0) -> int:
	var base := Config.POINTS_FIRST_TRY if was_first_try else Config.POINTS_RETRY
	return roundi((base + Config.STREAK_BONUS * clampi(streak - 1, 0, Config.STREAK_BONUS_CAP)) * multiplier)


static func stars_for(right_first_time: int, total: int) -> int:
	var share := float(right_first_time) / float(maxi(total, 1))
	if share >= Config.THREE_STARS_AT:
		return 3
	if share >= Config.TWO_STARS_AT:
		return 2
	return 1


## Moves the clock on. Returns the events of this step in order:
## {"type": &"spawn", "uid", "id", "bin"} and {"type": &"missed", "uid", "id", "bin", "penalty"}.
## [param frozen] lists items a hand is holding still on, which keep their place on the belt.
func advance(delta: float, frozen: Array = []) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if is_over():
		return events
	elapsed += delta
	if time_limit > 0.0 and elapsed >= time_limit:
		end_reason = END_TIME
		return events
	_move_belt(delta, frozen, events)
	if is_over():
		return events
	if queue_limit > 0:
		queue_over = queue_over + delta if active.size() >= queue_limit else 0.0
		if queue_over >= float(_tuning.queue_grace):
			end_reason = END_QUEUE
			return events
	if active.size() < Config.BELT_CAPACITY and elapsed >= _next_spawn_at:
		var entry := _spawn()
		events.append({"type": &"spawn", "uid": entry.uid, "id": entry.id, "bin": entry.bin})
	return events


func is_over() -> bool:
	return end_reason != &"" or (time_limit > 0.0 and elapsed >= time_limit)


## Seconds until the next item at this point in the round. It shrinks as the round goes on.
func current_interval() -> float:
	var ramp := maxf(float(_tuning.ramp_seconds), 0.001)
	var interval := lerpf(float(_tuning.interval_start), float(_tuning.interval_min), clampf(elapsed / ramp, 0.0, 1.0))
	return interval / (1.0 + Config.SPAWN_SPEEDUP_PER_PLAYER * float(players - 1))


func resolved() -> int:
	return sorted + guided + missed


func stars() -> int:
	return stars_for(first_try, maxi(resolved(), Config.STARS_MIN_ITEMS))


## Points an item is worth for penalties: its first-try points with the difficulty multiplier.
func item_points() -> int:
	return roundi(Config.POINTS_FIRST_TRY * float(_tuning.score_multiplier))


func score_multiplier() -> float:
	return float(_tuning.score_multiplier)


func belt_speed() -> float:
	return float(_tuning.belt_slots_per_second)


## How long the belt has been too full, from 0 to 1 at the end of the round. 0 when it is fine.
func queue_danger() -> float:
	if queue_limit <= 0:
		return 0.0
	return clampf(queue_over / maxf(float(_tuning.queue_grace), 0.001), 0.0, 1.0)


## The free item waiting at the front of the line, or 0.
func front_item() -> int:
	for uid: int in _belt_order():
		return uid if float(active[uid].x) <= 0.0 else 0
	return 0


## How much of its wait the front item has used, from 0 to 1. 0 on a belt that lets nothing pass.
func front_wait_share() -> float:
	var wait := float(_tuning.front_wait)
	var uid := front_item()
	if wait <= 0.0 or uid == 0:
		return 0.0
	return clampf(float(active[uid].wait) / wait, 0.0, 1.0)


## One seat holds an item at a time; another seat cannot take it from them.
func claim(uid: int, pointer: StringName) -> bool:
	if not active.has(uid):
		return false
	var entry: Dictionary = active[uid]
	if entry.holder != &"" and entry.holder != pointer:
		return false
	for other in active.values():
		if other.holder == pointer and other.uid != uid:
			return false
	entry.holder = pointer
	return true


func holder_of(uid: int) -> StringName:
	return active[uid].holder if active.has(uid) else &""


func held_by(pointer: StringName) -> int:
	for entry in active.values():
		if entry.holder == pointer:
			return entry.uid
	return 0


## Puts a held item back on the belt, for an open hand away from every bin or a carry timeout.
func release(uid: int, pointer: StringName) -> void:
	if active.has(uid) and active[uid].holder == pointer:
		_back_on_belt(active[uid])


## Releases whatever a seat holds, for a seat that leaves or loses its hand.
func drop_pointer(pointer: StringName) -> void:
	for entry in active.values():
		if entry.holder == pointer:
			_back_on_belt(entry)


## Drops item `uid` into `bin`. The result is &"correct", &"wrong" (the item bounces
## back and correct_bin glows for the hint), &"guided" (too many wrong tries: the item
## glides into correct_bin for no points), &"lost" (a wrong bin ended the round) or
## &"none" for an unknown item or a round that is over. "penalty" is the points lost.
func drop(uid: int, bin: StringName, pointer: StringName) -> Dictionary:
	if not active.has(uid) or is_over():
		return {"result": &"none", "points": 0, "correct_bin": &"", "streak": 0, "penalty": 0}
	var entry: Dictionary = active[uid]
	if bin == entry.bin:
		var was_first: bool = entry.tries == 0
		var streak: int = int(streaks.get(pointer, 0)) + 1
		streaks[pointer] = streak
		best_streak = maxi(best_streak, streak)
		var points := points_for(streak, was_first, score_multiplier())
		score += points
		sorted += 1
		if was_first:
			first_try += 1
		sorted_by[pointer] = int(sorted_by.get(pointer, 0)) + 1
		active.erase(uid)
		return {"result": &"correct", "points": points, "correct_bin": entry.bin, "streak": streak,
			"first_try": was_first, "penalty": 0}
	wrong_drops += 1
	streaks[pointer] = 0
	entry.tries += 1
	var penalty := _take_points(float(_tuning.wrong_penalty))
	if bool(_tuning.wrong_loses):
		end_reason = END_WRONG
		ending_item = entry.id
		ending_bin = entry.bin
		_back_on_belt(entry)
		return {"result": &"lost", "points": 0, "correct_bin": entry.bin, "streak": 0, "penalty": penalty}
	var guide_after := int(_tuning.guide_after)
	if guide_after > 0 and entry.tries >= guide_after:
		guided += 1
		active.erase(uid)
		return {"result": &"guided", "points": 0, "correct_bin": entry.bin, "streak": 0, "penalty": penalty}
	_back_on_belt(entry)
	entry.wait = minf(entry.wait, float(_tuning.front_wait) * Config.BOUNCE_WAIT_SHARE)
	return {"result": &"wrong", "points": 0, "correct_bin": entry.bin, "streak": 0, "penalty": penalty,
		"hint_seconds": Config.HINT_SECONDS, "tries": entry.tries}


## What a hand-state change does: &"grab" closes on a free hand, &"release" opens a
## holding hand, &"" otherwise. UNKNOWN and LASSO never act, so a flicker drops nothing.
static func hand_action(previous: int, state: int, holding: bool) -> StringName:
	var closed: int = UTFKctPlayerInputState.HAND_STATE_CLOSED
	if state == closed and previous != closed and not holding:
		return &"grab"
	if state == UTFKctPlayerInputState.HAND_STATE_OPEN and holding:
		return &"release"
	return &""


static func bin_rects(count: int, view: Vector2, gap_share: float = BIN_GAP_SHARE) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if count <= 0:
		return rects
	var band_h := view.y * BIN_BAND_SHARE
	var gap := view.x * gap_share
	var usable := view.x * (1.0 - 2.0 * BIN_SIDE_MARGIN_SHARE)
	var width := minf((usable - gap * float(count - 1)) / float(count), view.y * BIN_MAX_WIDTH_SHARE)
	var row := width * float(count) + gap * float(count - 1)
	var x := (view.x - row) / 2.0
	for i in count:
		rects.append(Rect2(x, view.y * (1.0 - BIN_BOTTOM_MARGIN_SHARE) - band_h, width, band_h))
		x += width + gap
	return rects


## The bin index under `point`, or -1. Each bin's zone spans its column, widened by
## half a gap per side, from `reach_up` above its top down to the bottom of the view.
static func bin_at(point: Vector2, rects: Array[Rect2], reach_up: float) -> int:
	var best := -1
	var best_dx := INF
	for i in rects.size():
		var r: Rect2 = rects[i]
		var slack := 0.0
		if i + 1 < rects.size():
			slack = (rects[i + 1].position.x - r.end.x) / 2.0
		elif i > 0:
			slack = (r.position.x - rects[i - 1].end.x) / 2.0
		if point.y < r.position.y - reach_up:
			continue
		if point.x < r.position.x - slack or point.x > r.end.x + slack:
			continue
		var dx := absf(point.x - r.get_center().x)
		if dx < best_dx:
			best_dx = dx
			best = i
	return best


## The index of the nearest centre within `radius` of `point`, or -1.
static func item_at(point: Vector2, centres: Array[Vector2], radius: float) -> int:
	var best := -1
	var best_d := radius * radius
	for i in centres.size():
		var d := point.distance_squared_to(centres[i])
		if d <= best_d:
			best_d = d
			best = i
	return best


## Oldest first, without the items a hand is carrying.
func _belt_order() -> Array:
	var order: Array = []
	for uid: int in active:
		if active[uid].holder == &"":
			order.append(uid)
	order.sort()
	return order


## Rides each item toward the front, one slot behind the item ahead of it, and lets the front item pass when its wait is up.
func _move_belt(delta: float, frozen: Array, events: Array[Dictionary]) -> void:
	var limit := 0.0
	var front_wait := float(_tuning.front_wait)
	var passing := 0
	for uid: int in _belt_order():
		var entry: Dictionary = active[uid]
		if frozen.has(uid):
			limit = float(entry.x) + 1.0
			continue
		entry.x = maxf(limit, float(entry.x) - belt_speed() * delta)
		limit = float(entry.x) + 1.0
		if front_wait > 0.0 and float(entry.x) <= 0.0:
			entry.wait = float(entry.wait) + delta
			if float(entry.wait) >= front_wait:
				passing = uid
	if passing != 0:
		_pass_item(passing, events)


func _pass_item(uid: int, events: Array[Dictionary]) -> void:
	var entry: Dictionary = active[uid]
	missed += 1
	active.erase(uid)
	for pointer: StringName in streaks:
		streaks[pointer] = 0
	var penalty := _take_points(float(_tuning.miss_penalty))
	if bool(_tuning.miss_loses):
		end_reason = END_MISSED
		ending_item = entry.id
		ending_bin = entry.bin
	events.append({"type": &"missed", "uid": uid, "id": entry.id, "bin": entry.bin, "penalty": penalty})


func _take_points(times: float) -> int:
	var penalty := roundi(item_points() * times)
	score = maxi(Config.SCORE_FLOOR, score - penalty)
	return penalty


## Frees an item and slots it back in by age, one slot behind the older items.
func _back_on_belt(entry: Dictionary) -> void:
	entry.holder = &""
	var slot := 0.0
	for uid: int in _belt_order():
		if uid >= int(entry.uid):
			break
		slot = float(active[uid].x) + 1.0
	entry.x = slot


func _spawn() -> Dictionary:
	var id := _draw_item()
	var x := Config.BELT_SLOTS
	for other: Dictionary in active.values():
		x = maxf(x, float(other.x) + 1.0)
	var entry := {"uid": _next_uid, "id": id, "bin": bin_for(item(id).material, bins),
		"x": x, "wait": 0.0, "tries": 0, "holder": &""}
	active[_next_uid] = entry
	_next_uid += 1
	spawned += 1
	_next_spawn_at = elapsed + current_interval()
	return entry


## Picks a bin evenly, then an item from that bin's shuffled bag, so Easy's lone
## organic bin comes up as often as the recyclable one. No item repeats back to back.
func _draw_item() -> StringName:
	var filled: Array[StringName] = []
	for bin in bins:
		if not _pool(bin).is_empty():
			filled.append(bin)
	var pick: StringName = filled[_rng.randi_range(0, filled.size() - 1)]
	var bag: Array = _bags[pick]
	if bag.is_empty():
		bag.append_array(_pool(pick))
		for i in range(bag.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var swap = bag[i]
			bag[i] = bag[j]
			bag[j] = swap
		if bag.size() > 1 and bag.back() == _last_id:
			bag.push_front(bag.pop_back())
	_last_id = bag.pop_back()
	return _last_id


func _pool(bin: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in ITEMS:
		if int(entry.tier) > difficulty or bin_for(entry.material, bins) != bin:
			continue
		if remove_hard_items and entry.id in Config.HARD_ITEMS:
			continue
		out.append(entry.id)
	return out
