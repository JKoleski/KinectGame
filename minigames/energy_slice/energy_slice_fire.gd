## Combo fire for the extra-graphics look, in layers that all scale with heat, 0 to 1:
## flames and a warm light along the bottom edge, embers rising from it, flame
## tongues off each hand trail head, and flames and embers from cuts and burning
## pieces. Calm mode (reduced motion) keeps only a still light, with no particles.
##
## Particles live in fixed-size packed arrays, so a frame allocates nothing.
extends Node2D

const GLOW_SHADER := preload("res://minigames/energy_slice/shaders/combo_fire_glow.gdshader")
const Config = preload("res://minigames/energy_slice/energy_slice_config.gd")

## Combo at which heat starts, and the combo at which it is full.
const HEAT_START_COMBO := Config.FIRE_START_COMBO
const HEAT_FULL_COMBO := Config.FIRE_FULL_COMBO
const CAPACITY := 240
const FLAMES_PER_SECOND := Config.FIRE_FLAMES_PER_SECOND
const SMOULDER_EMBERS_PER_SECOND := 26.0
const SMOULDER_FLAMES_PER_SECOND := 34.0
const DRIFT_PER_SECOND := Config.FIRE_EMBERS_PER_SECOND
const CUT_FLAMES := Config.FIRE_CUT_FLAMES
## Share of the screen height the bottom glow strip covers.
const GLOW_HEIGHT := Config.FIRE_GLOW_HEIGHT
## The shader's clock wraps here, long before a float loses its precision.
const CLOCK_WRAP := 900.0
const KIND_EMBER := 0
const KIND_FLAME := 1
const KIND_DRIFT := 2
const FLAME_HOT := Color("ffc95c")
const FLAME_COOL := Color("ff4a12")
const EMBER := Color("ffb347")
const EMBER_CORE := Color("fff0c4")

## The bottom-edge glow. The host parents it under the props.
var glow: ColorRect
var _glow_material: ShaderMaterial
var _calm := false
var _heat := 0.0
var _position := PackedVector2Array()
var _velocity := PackedVector2Array()
var _life := PackedFloat32Array()
var _span := PackedFloat32Array()
var _radius := PackedFloat32Array()
var _kind := PackedByteArray()
var _next := 0
var _alive := 0
## Hand id -> flames owed to that hand's trail head.
var _owed: Dictionary = {}
var _drift_owed := 0.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()
var _soft: Texture2D


## Heat for [param combo], or 0 once [param since_cut] has outrun the combo window.
static func heat_for(combo: int, since_cut: float) -> float:
	if combo < HEAT_START_COMBO or since_cut > EnergySliceRules.COMBO_WINDOW:
		return 0.0
	return clampf(float(combo - HEAT_START_COMBO + 1) / float(HEAT_FULL_COMBO - HEAT_START_COMBO + 1), 0.0, 1.0)


func _init() -> void:
	name = "ComboFire"
	_rng.randomize()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive
	_position.resize(CAPACITY)
	_velocity.resize(CAPACITY)
	_life.resize(CAPACITY)
	_span.resize(CAPACITY)
	_radius.resize(CAPACITY)
	_kind.resize(CAPACITY)
	_life.fill(0.0)
	_soft = _soft_texture()
	glow = ColorRect.new()
	glow.name = "FireGlow"
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.anchor_left = 0.0
	glow.anchor_right = 1.0
	glow.anchor_top = 1.0 - GLOW_HEIGHT
	glow.anchor_bottom = 1.0
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = GLOW_SHADER
	_glow_material.set_shader_parameter(&"strip_share", GLOW_HEIGHT)
	glow.material = _glow_material
	glow.visible = false


func set_calm(calm: bool) -> void:
	_calm = calm
	_glow_material.set_shader_parameter(&"calm", 1.0 if calm else 0.0)
	if calm:
		clear()


## Its own generator, so the fire never shifts the round's throw sequence.
func random_phase() -> float:
	return _rng.randf_range(0.0, TAU)


func get_heat() -> float:
	return _heat


func live_particles() -> int:
	return _alive


## Drops every particle, for a new round or calm mode.
func clear() -> void:
	_life.fill(0.0)
	_alive = 0
	_owed.clear()
	queue_redraw()


## Frees the glow strip with this node.
func dispose() -> void:
	if is_instance_valid(glow):
		glow.queue_free()
	queue_free()


## One frame: [param heads] maps hand ids to trail head points, [param flame_size]
## is the width of a hand's flames in pixels, and [param area] is the play area's size.
func tick(delta: float, heat: float, heads: Dictionary, flame_size: float, area: Vector2) -> void:
	_heat = heat
	_glow_material.set_shader_parameter(&"heat", heat)
	glow.visible = heat > 0.01
	if glow.visible and not _calm:
		_clock = fposmod(_clock + delta, CLOCK_WRAP)
		_glow_material.set_shader_parameter(&"clock", _clock)
	if not _calm and heat > 0.02:
		_drift_owed += DRIFT_PER_SECOND * heat * delta
		while _drift_owed >= 1.0:
			_drift_owed -= 1.0
			_spawn_drift(area)
		for hand in heads:
			var owed := float(_owed.get(hand, 0.0)) + FLAMES_PER_SECOND * heat * delta
			while owed >= 1.0:
				owed -= 1.0
				_spawn_flame(heads[hand], flame_size, heat)
			_owed[hand] = owed
	if _owed.size() > heads.size():
		_owed.clear()
	var drawn := _alive > 0
	_step(delta)
	if drawn or _alive > 0:
		queue_redraw()


## A spray of embers at a hot cut.
func burst(point: Vector2, count: int) -> void:
	if _calm:
		return
	for i in range(count):
		_spawn_ember(point, _rng.randf_range(140.0, 320.0))


## Flames licking up from a cut, more and bigger the hotter it is. [param flame_size] is
## the width of a hand's flames in pixels.
func flare(point: Vector2, heat: float, flame_size: float) -> void:
	if _calm or heat < 0.05:
		return
	for i in range(ceili(CUT_FLAMES * heat)):
		var from := point + Vector2(_rng.randf_range(-0.9, 0.9), _rng.randf_range(-0.6, 0.6)) * flame_size
		var velocity := Vector2(_rng.randf_range(-110.0, 110.0), -_rng.randf_range(90.0, 300.0))
		_claim(from, velocity, _rng.randf_range(0.3, 0.6),
			flame_size * _rng.randf_range(0.7, 1.5) * (0.7 + 0.5 * heat), KIND_FLAME)


## Flames and embers rising off a burning piece, at [param strength] 0..1 for [param delta] seconds.
func smoulder(point: Vector2, strength: float, delta: float) -> void:
	if _calm:
		return
	if _rng.randf() < SMOULDER_EMBERS_PER_SECOND * strength * delta:
		_spawn_ember(point, _rng.randf_range(50.0, 130.0))
	if _rng.randf() < SMOULDER_FLAMES_PER_SECOND * strength * delta:
		_claim(point, Vector2(_rng.randf_range(-30.0, 30.0), -_rng.randf_range(90.0, 170.0)),
			_rng.randf_range(0.22, 0.4), _rng.randf_range(14.0, 26.0), KIND_FLAME)


func _spawn_flame(point: Vector2, flame_size: float, heat: float) -> void:
	var lift := 0.6 + 0.6 * heat
	_claim(point + Vector2(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.2, 0.2)) * flame_size,
		Vector2(_rng.randf_range(-40.0, 40.0), -_rng.randf_range(140.0, 250.0) * lift),
		_rng.randf_range(0.26, 0.48), flame_size * _rng.randf_range(0.55, 1.05) * (0.7 + 0.5 * heat), KIND_FLAME)


func _spawn_ember(point: Vector2, speed: float) -> void:
	var angle := _rng.randf_range(-PI * 0.92, -PI * 0.08)
	_claim(point, Vector2.RIGHT.rotated(angle) * speed, _rng.randf_range(0.5, 0.9),
		_rng.randf_range(2.5, 5.0), KIND_EMBER)


## An ember rising from a random spot on the bottom edge.
func _spawn_drift(area: Vector2) -> void:
	var px := maxf(area.y, 1.0) / 1080.0
	_claim(Vector2(_rng.randf_range(0.0, area.x), area.y - _rng.randf_range(0.0, 60.0) * px),
		Vector2(_rng.randf_range(-24.0, 24.0), -_rng.randf_range(150.0, 340.0)) * px,
		_rng.randf_range(1.0, 2.1), _rng.randf_range(2.2, 5.2) * px, KIND_DRIFT)


## Writes a particle into the next ring slot, overwriting the oldest when full.
func _claim(point: Vector2, velocity: Vector2, span: float, radius: float, kind: int) -> void:
	if _life[_next] <= 0.0:
		_alive += 1
	_position[_next] = point
	_velocity[_next] = velocity
	_life[_next] = span
	_span[_next] = span
	_radius[_next] = radius
	_kind[_next] = kind
	_next = (_next + 1) % CAPACITY


func _step(delta: float) -> void:
	if _alive == 0:
		return
	var alive := 0
	for i in range(CAPACITY):
		if _life[i] <= 0.0:
			continue
		var life := _life[i] - delta
		_life[i] = life
		if life <= 0.0:
			continue
		alive += 1
		var velocity := _velocity[i]
		match _kind[i]:
			KIND_FLAME:
				velocity.y -= 90.0 * delta
				velocity.x *= 1.0 - minf(1.0, 3.0 * delta)
			KIND_DRIFT:
				velocity.x += sin(life * 4.0 + float(i)) * 150.0 * delta
			_:
				velocity.y += 260.0 * delta
		_velocity[i] = velocity
		_position[i] += velocity * delta
	_alive = alive


func _draw() -> void:
	if _alive == 0:
		return
	for i in range(CAPACITY):
		var life := _life[i]
		if life <= 0.0:
			continue
		var left := life / _span[i]
		var radius := _radius[i]
		var at := _position[i]
		if _kind[i] == KIND_FLAME:
			var ink := FLAME_COOL.lerp(FLAME_HOT, left * left * left)
			ink.a = left * (0.45 + 0.4 * _heat)
			radius *= 0.45 + 0.55 * left
			# Taller than wide, so a tongue of fire and not a ball.
			draw_texture_rect(_soft, Rect2(at - Vector2(radius, radius * 1.5), Vector2(radius * 2.0, radius * 3.0)), false, ink)
			continue
		var fade := minf(left * 2.0, 1.0)
		draw_texture_rect(_soft, Rect2(at - Vector2.ONE * radius * 2.4, Vector2.ONE * radius * 4.8), false, Color(EMBER, fade * 0.55))
		draw_texture_rect(_soft, Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false, Color(EMBER_CORE, fade))


static func _soft_texture() -> Texture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1, 1, 1, 0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = 32
	texture.height = 32
	return texture
