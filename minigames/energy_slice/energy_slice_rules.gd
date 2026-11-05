class_name EnergySliceRules
extends RefCounted

const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")

const MAX_LIVES := Config.MAX_LIVES
const RECOVERY_CUTS := Config.RECOVERY_CUTS
const COMBO_WINDOW := Config.COMBO_WINDOW
const FOSSILS: Array[StringName] = [&"oil", &"gas", &"coal"]
const RENEWABLES: Array[StringName] = [&"water", &"wind", &"solar"]

var score: int = 0
var lives: int = MAX_LIVES
var combo: int = 0
var recovery_progress: int = 0
var last_cut_time: float = -100.0


static func is_fossil(kind: StringName) -> bool:
	return kind in FOSSILS


func cut(kind: StringName, elapsed: float) -> Dictionary:
	if not is_fossil(kind):
		lives = maxi(0, lives - 1)
		combo = 0
		recovery_progress = 0
		return {"points": 0, "life_gained": false, "mistake": true}

	combo = combo + 1 if elapsed - last_cut_time <= COMBO_WINDOW else 1
	last_cut_time = elapsed
	var points := Config.POINTS_PER_CUT * mini(combo, Config.COMBO_MAX_MULTIPLIER)
	score += points
	var life_gained := false
	if lives < MAX_LIVES:
		recovery_progress += 1
		if recovery_progress >= RECOVERY_CUTS:
			lives += 1
			recovery_progress = 0
			life_gained = true
	else:
		recovery_progress = 0
	return {"points": points, "life_gained": life_gained, "mistake": false}


## Stops the combo window for [param delta] seconds, for frames with nothing to cut.
func hold_combo(delta: float) -> void:
	last_cut_time += delta


func miss_fossil() -> void:
	lives = maxi(0, lives - 1)
	combo = 0


static func segment_hits_circle(start: Vector2, end: Vector2, centre: Vector2, radius: float) -> bool:
	var step := end - start
	var length_squared := step.length_squared()
	if length_squared < 0.001:
		return false
	var fraction := clampf((centre - start).dot(step) / length_squared, 0.0, 1.0)
	return centre.distance_squared_to(start + step * fraction) <= radius * radius
