## A comet trail that follows one hand: a glowing head on the hand, a tapered
## ribbon along the hand's recent path, and sparkles shed along the tail.
##
## The ribbon is a Line2D, so its points are the hand's last few positions and
## the shaders get UV.x running from the oldest sample (0) to the hand (1).
## A still hand lets its samples age out, so the tail shrinks back into the
## head instead of hanging in the air.
extends Node2D

## Core, edge and glow colours for each trail style, in the order of
## AccessibilityProfile.trail_style: blue, orange, green, purple.
const STYLES: Array[Dictionary] = [
	{"core": Color("e8f6ff"), "edge": Color("2f7dff"), "glow": Color("3d8bff")},
	{"core": Color("fff0dc"), "edge": Color("ff6414"), "glow": Color("ff7a2e")},
	{"core": Color("eaffdf"), "edge": Color("20c048"), "glow": Color("3ce05e")},
	{"core": Color("fbeaff"), "edge": Color("a23cf0"), "glow": Color("b85cff")},
]

const RIBBON_SHADER := preload("res://minigames/energy_slice/shaders/trail_ribbon.gdshader")
const GLOW_SHADER := preload("res://minigames/energy_slice/shaders/trail_glow.gdshader")
const HEAD_SHADER := preload("res://minigames/energy_slice/shaders/trail_head.gdshader")

## Seconds of path the tail remembers. Reduced motion keeps a short tail: long
## enough to show which way the hand went, short enough not to sweep the screen.
const TAIL_SECONDS := 0.30
const REDUCED_TAIL_SECONDS := 0.12
const MAX_SAMPLES := 48
## Samples closer than this are merged, so a slow hand does not pile points up.
const MIN_STEP := 3.0
## Sparkles only while the hand actually moves, in pixels per second.
const SPARKLE_SPEED := 260.0

## Width of the ribbon at the head, in pixels at 1080 p. The host scales it.
var width := 26.0:
	set(value):
		width = value
		_apply_sizes()

var _style := 0
var _reduced := false
var _samples: Array[Dictionary] = []
var _clock := 0.0
var _glow_line: Line2D
var _ribbon: Line2D
var _bloom: ColorRect
var _head: ColorRect
var _sparkles: CPUParticles2D


func _init() -> void:
	name = "HandTrail"
	_glow_line = _make_line(GLOW_SHADER)
	_glow_line.name = "Glow"
	(_glow_line.material as ShaderMaterial).set_shader_parameter(&"shape", 0)
	(_glow_line.material as ShaderMaterial).set_shader_parameter(&"intensity", 0.55)
	_ribbon = _make_line(RIBBON_SHADER)
	_ribbon.name = "Ribbon"
	_sparkles = _make_sparkles()
	add_child(_sparkles)
	_bloom = _make_quad(GLOW_SHADER)
	_bloom.name = "Bloom"
	(_bloom.material as ShaderMaterial).set_shader_parameter(&"shape", 1)
	(_bloom.material as ShaderMaterial).set_shader_parameter(&"intensity", 0.8)
	_head = _make_quad(HEAD_SHADER)
	_head.name = "Head"
	set_style(0, false)
	_apply_sizes()
	visible = false


## Picks the colours and how much motion the trail shows.
func set_style(index: int, reduced_motion: bool) -> void:
	_style = clampi(index, 0, STYLES.size() - 1)
	_reduced = reduced_motion
	var palette: Dictionary = STYLES[_style]
	var ribbon := _ribbon.material as ShaderMaterial
	ribbon.set_shader_parameter(&"core_color", palette["core"])
	ribbon.set_shader_parameter(&"edge_color", palette["edge"])
	(_glow_line.material as ShaderMaterial).set_shader_parameter(&"glow_color", palette["glow"])
	(_bloom.material as ShaderMaterial).set_shader_parameter(&"glow_color", palette["glow"])
	var head := _head.material as ShaderMaterial
	head.set_shader_parameter(&"core_color", palette["core"])
	head.set_shader_parameter(&"halo_color", palette["edge"])
	var ramp := Gradient.new()
	ramp.set_color(0, Color(palette["core"], 1.0))
	ramp.set_color(1, Color(palette["glow"], 0.0))
	_sparkles.color_ramp = ramp
	if _reduced:
		_sparkles.emitting = false
	_trim()
	_rebuild()


func get_style() -> int:
	return _style


func is_reduced_motion() -> bool:
	return _reduced


func tail_seconds() -> float:
	return REDUCED_TAIL_SECONDS if _reduced else TAIL_SECONDS


func sample_count() -> int:
	return _samples.size()


func sparkles_enabled() -> bool:
	return _sparkles.emitting


## Adds this frame's hand position. Call once per frame while the hand is seen.
func feed(point: Vector2, delta: float) -> void:
	_clock += maxf(delta, 0.0)
	var speed := 0.0
	if not _samples.is_empty():
		var last: Dictionary = _samples.back()
		speed = point.distance_to(last["point"]) / maxf(delta, 0.001)
		if point.distance_to(last["point"]) < MIN_STEP:
			# Keep the newest position without adding a sample, so a resting
			# hand's tail still ages away.
			last["point"] = point
			_samples[_samples.size() - 1] = last
		else:
			_samples.append({"point": point, "time": _clock})
	else:
		_samples.append({"point": point, "time": _clock})
	_trim()
	visible = true
	_sparkles.position = point
	_sparkles.emitting = not _reduced and speed > SPARKLE_SPEED and _samples.size() > 2
	_rebuild()


## Forgets the path and hides the trail, for a lost hand or a closed round.
func clear() -> void:
	_samples.clear()
	_sparkles.emitting = false
	visible = false
	_rebuild()


func _trim() -> void:
	var oldest := _clock - tail_seconds()
	# Keep the newest sample whatever its age: it is where the head is drawn.
	while _samples.size() > 1 and float(_samples[0]["time"]) < oldest:
		_samples.remove_at(0)
	while _samples.size() > MAX_SAMPLES:
		_samples.remove_at(0)


func _rebuild() -> void:
	var points := PackedVector2Array()
	for sample in _samples:
		points.append(sample["point"])
	# A Line2D needs two points; a single sample is drawn as the head alone.
	if points.size() < 2:
		points = PackedVector2Array()
	_ribbon.points = points
	_glow_line.points = points
	var has_head := not _samples.is_empty()
	_head.visible = has_head
	_bloom.visible = has_head
	if has_head:
		var tip: Vector2 = _samples.back()["point"]
		_head.position = tip - _head.size * 0.5
		_bloom.position = tip - _bloom.size * 0.5


func _apply_sizes() -> void:
	if _ribbon == null:
		return
	_ribbon.width = width
	_glow_line.width = width * 2.6
	_head.size = Vector2.ONE * width * 1.9
	_bloom.size = Vector2.ONE * width * 5.0
	_sparkles.scale_amount_min = width * 0.012
	_sparkles.scale_amount_max = width * 0.028
	_rebuild()


func _make_line(shader: Shader) -> Line2D:
	var line := Line2D.new()
	var material := ShaderMaterial.new()
	material.shader = shader
	line.material = material
	# The shaders need UVs along the line; STRETCH maps the whole path to 0..1.
	line.texture = _white_texture()
	line.texture_mode = Line2D.LINE_TEXTURE_STRETCH
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_NONE
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	var taper := Curve.new()
	taper.add_point(Vector2(0.0, 0.08))
	taper.add_point(Vector2(1.0, 1.0))
	line.width_curve = taper
	add_child(line)
	return line


func _make_quad(shader: Shader) -> ColorRect:
	var quad := ColorRect.new()
	var material := ShaderMaterial.new()
	material.shader = shader
	quad.material = material
	quad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(quad)
	return quad


func _make_sparkles() -> CPUParticles2D:
	var particles := CPUParticles2D.new()
	particles.name = "Sparkles"
	particles.emitting = false
	particles.amount = 28
	particles.lifetime = 0.45
	particles.local_coords = false
	particles.texture = _spark_texture()
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 6.0
	particles.direction = Vector2.ZERO
	particles.spread = 180.0
	particles.gravity = Vector2.ZERO
	particles.initial_velocity_min = 12.0
	particles.initial_velocity_max = 55.0
	particles.damping_min = 30.0
	particles.damping_max = 60.0
	return particles


static func _white_texture() -> Texture2D:
	var image := Image.create(4, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	return ImageTexture.create_from_image(image)


static func _spark_texture() -> Texture2D:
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
