## Big sticker-style feedback over the play area, shared by every minigame: points, mistakes,
## streaks and messages pop in, hold, then lift and fade. Reduced motion keeps the stickers
## and leaves out the pop, the shake and the stars.
extends Control

enum Kind { GOOD, BAD, BONUS, INFO }

const EMOTES := "res://assets/ui/emotes/%s.png"
const STAR := preload("res://assets/ui/kenney/star.svg")
const INK := Color("2b2118")
## Kind -> [face, words].
const PAINT := {
	Kind.GOOD: [Color("7fce52"), INK],
	Kind.BAD: [Color("d9401f"), Color.WHITE],
	Kind.BONUS: [Color("ffc933"), INK],
	Kind.INFO: [Color("fff4dc"), INK],
}
## The emote a sticker of each kind wears unless the caller names another.
const KIND_EMOTES := {Kind.GOOD: "", Kind.BAD: "", Kind.BONUS: "stars", Kind.INFO: ""}
const POP_SECONDS := 0.24
const HOLD_SECONDS := 0.7
const LEAVE_SECONDS := 0.4
const BANNER_SECONDS := 1.8
const BANNER_SCALE := 1.15
const MAX_STICKERS := 16
## How far a sticker tilts either way, in radians.
const TILT := 0.07
## The most a sticker grows while it pops in: the peak of _pop_curve.
const POP_PEAK := 1.21
## A counter shrinks to this share of its size at most to fit its room.
const COUNTER_SHRINK_MIN := 0.75
const SHAKE_SECONDS := 0.3
const SHAKE_HZ := 11.0
const SPARKS_GOOD := 6
const SPARKS_BONUS := 12
const SPARK_SECONDS := 0.6

var reduced_motion := false
## {"text", "at", "kind", "emote", "scale", "hold", "age", "tilt", "banner", "counter"}
var _stickers: Array[Dictionary] = []
## {"at", "velocity", "age", "side", "spin"}
var _sparks: Array[Dictionary] = []
static var _boxes: Dictionary = {}
static var _pictures: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()


## A sticker at [param at] that lifts away. An empty [param text] with an emote is a bare emote.
## [param hold] of -1 means the usual time. [param emote] of "" means the kind's own emote.
func pop(text: String, at: Vector2, kind: int = Kind.GOOD, sticker_scale: float = 1.0, hold: float = -1.0,
		emote: String = "") -> void:
	if _stickers.size() >= MAX_STICKERS:
		_stickers.remove_at(0)
	var chosen := emote if not emote.is_empty() else String(KIND_EMOTES[kind])
	var sticker := {"text": text, "at": _clear_of_others(at, sticker_scale), "kind": kind,
		"emote": chosen, "scale": sticker_scale,
		"hold": hold if hold >= 0.0 else HOLD_SECONDS, "age": 0.0,
		"tilt": _roll_tilt(), "banner": false, "counter": false}
	_stickers.append(sticker)
	if not reduced_motion and not text.is_empty():
		if kind == Kind.GOOD:
			_burst(at, SPARKS_GOOD)
		elif kind == Kind.BONUS:
			_burst(at, SPARKS_BONUS)
	queue_redraw()


## A wide message under the HUD. A new banner replaces the one showing.
func banner(text: String, kind: int = Kind.INFO, hold: float = BANNER_SECONDS, emote: String = "") -> void:
	for i in range(_stickers.size() - 1, -1, -1):
		if bool(_stickers[i].banner):
			_stickers.remove_at(i)
	var chosen := emote if not emote.is_empty() else String(KIND_EMOTES[kind])
	_stickers.append({"text": text, "at": Vector2(size.x * 0.5, size.y * 0.24), "kind": kind, "emote": chosen,
		"scale": BANNER_SCALE, "hold": hold, "age": 0.0, "tilt": 0.0, "banner": true, "counter": false})
	queue_redraw()


## A running count at the right of [param room] that shrinks until its pop and tilt can't leave it, and replaces the one
## showing. A room too small even at COUNTER_SHRINK_MIN sends it to the top right of [param spare_room] instead.
func pop_counter(text: String, room: Rect2, spare_room: Rect2, kind: int = Kind.BONUS,
		sticker_scale: float = 1.0, hold: float = -1.0, emote: String = "") -> void:
	drop_counter()
	var chosen := emote if not emote.is_empty() else String(KIND_EMOTES[kind])
	var fitted := _fit_counter(text, room.size.x, sticker_scale, chosen)
	var outer := _counter_outer_size(text, font_px() * fitted, chosen)
	var at := Vector2(room.end.x - outer.x * 0.5, room.get_center().y)
	if outer.x > room.size.x:
		fitted = _fit_counter(text, spare_room.size.x, sticker_scale, chosen)
		outer = _counter_outer_size(text, font_px() * fitted, chosen)
		at = Vector2(spare_room.end.x - outer.x * 0.5, spare_room.position.y + outer.y * 0.5)
	_stickers.append({"text": text, "at": at, "kind": kind, "emote": chosen,
		"scale": fitted, "hold": hold if hold >= 0.0 else HOLD_SECONDS, "age": 0.0,
		"tilt": _roll_tilt(), "banner": false, "counter": true})
	queue_redraw()


func drop_counter() -> void:
	for i in range(_stickers.size() - 1, -1, -1):
		if bool(_stickers[i].counter):
			_stickers.remove_at(i)
	queue_redraw()


## The showing counter, or an empty dictionary.
func counter() -> Dictionary:
	for sticker: Dictionary in _stickers:
		if bool(sticker.counter):
			return sticker
	return {}


## All the counter can cover at the peak of its pop and tilt, or an empty rect with none showing.
func counter_reach() -> Rect2:
	var sticker := counter()
	if sticker.is_empty():
		return Rect2()
	var outer := _counter_outer_size(sticker.text, font_px() * float(sticker.scale), sticker.emote)
	return Rect2(Vector2(sticker.at) - outer * 0.5, outer)


func clear() -> void:
	_stickers.clear()
	_sparks.clear()
	queue_redraw()


func active_count() -> int:
	return _stickers.size()


func active_kinds() -> Array[int]:
	var kinds: Array[int] = []
	for sticker: Dictionary in _stickers:
		kinds.append(int(sticker.kind))
	return kinds


func font_px() -> float:
	return clampf(size.y / 15.0, 26.0, 76.0)


func _process(delta: float) -> void:
	if _stickers.is_empty() and _sparks.is_empty():
		return
	for i in range(_stickers.size() - 1, -1, -1):
		_stickers[i].age = float(_stickers[i].age) + delta
		if float(_stickers[i].age) >= POP_SECONDS + float(_stickers[i].hold) + LEAVE_SECONDS:
			_stickers.remove_at(i)
	for i in range(_sparks.size() - 1, -1, -1):
		var spark: Dictionary = _sparks[i]
		spark.age = float(spark.age) + delta
		spark.at = Vector2(spark.at) + Vector2(spark.velocity) * delta
		spark.velocity = Vector2(spark.velocity) * exp(-2.5 * delta) + Vector2(0.0, size.y * 0.9) * delta
		if float(spark.age) >= SPARK_SECONDS:
			_sparks.remove_at(i)
	queue_redraw()


func _draw() -> void:
	for spark: Dictionary in _sparks:
		var left := 1.0 - float(spark.age) / SPARK_SECONDS
		var side := float(spark.side) * lerpf(0.5, 1.0, left)
		draw_set_transform(spark.at, float(spark.spin) * float(spark.age), Vector2.ONE)
		draw_texture_rect(STAR, Rect2(Vector2(-side, -side) * 0.5, Vector2(side, side)), false, Color(1, 1, 1, minf(1.0, left * 1.6)))
	draw_set_transform(Vector2.ZERO)
	# Banners go on top, so a sticker popping up under one can't cover its words.
	for banners: bool in [false, true]:
		for sticker: Dictionary in _stickers:
			if bool(sticker.banner) == banners:
				_draw_one(sticker)


func _draw_one(sticker: Dictionary) -> void:
	var age := float(sticker.age)
	var hold := float(sticker.hold)
	var fade := 1.0 - clampf((age - POP_SECONDS - hold) / LEAVE_SECONDS, 0.0, 1.0)
	var grow := 1.0
	var lift := 0.0
	var shake := 0.0
	if not reduced_motion:
		grow = _pop_curve(age / POP_SECONDS)
		if not bool(sticker.banner) and not bool(sticker.counter):
			lift = font_px() * 1.1 * (1.0 - fade)
		if int(sticker.kind) == Kind.BAD and age < SHAKE_SECONDS:
			shake = sin(TAU * SHAKE_HZ * age) * font_px() * 0.14 * (1.0 - age / SHAKE_SECONDS)
	var at: Vector2 = Vector2(sticker.at) + Vector2(shake, -lift)
	draw_sticker(self, String(sticker.text), at, int(sticker.kind), font_px() * float(sticker.scale),
		fade, String(sticker.emote), grow, float(sticker.tilt))


## Draws one sticker centred on [param at] on [param canvas], for words that stay up as long as a
## state lasts, like a warning. It keeps inside the canvas.
static func draw_sticker(canvas: CanvasItem, text: String, at: Vector2, kind: int, font_size: float,
		alpha: float = 1.0, emote: String = "", grow: float = 1.0, tilt: float = 0.0) -> void:
	var paint: Array = PAINT[kind]
	var picture := emote_picture(emote)
	var px := int(font_size)
	if text.is_empty():
		if picture != null:
			var tall := font_size * 1.3 * grow
			var wide := tall * float(picture.get_width()) / float(picture.get_height())
			canvas.draw_texture_rect(picture, Rect2(at - Vector2(wide * 0.5, tall), Vector2(wide, tall)), false, Color(1, 1, 1, alpha))
		return
	var font := ThemeDB.get_project_theme().get_font(&"font", &"HeadingLabel")
	var words := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var picture_size := _picture_size(picture, font_size)
	var pad := _sticker_pad(font_size)
	var gap := _picture_gap(picture, font_size)
	var box_size := Vector2(words.x + picture_size.x + gap, maxf(words.y, picture_size.y)) + pad * 2.0
	var canvas_size := canvas.get_viewport_rect().size
	var half := box_size * 0.5
	var centre := Vector2(clampf(at.x, half.x + 6.0, maxf(half.x + 6.0, canvas_size.x - half.x - 6.0)),
		clampf(at.y, half.y + 6.0, maxf(half.y + 6.0, canvas_size.y - half.y - 12.0)))
	canvas.draw_set_transform(centre, tilt, Vector2.ONE * grow)
	canvas.draw_style_box(_box(paint[0], font_size, alpha), Rect2(-half, box_size))
	var pen := Vector2(-half.x + pad.x, 0.0)
	if picture != null:
		canvas.draw_texture_rect(picture, Rect2(pen - Vector2(0.0, picture_size.y * 0.5), picture_size), false, Color(1, 1, 1, alpha))
		pen.x += picture_size.x + gap
	var baseline := (font.get_ascent(px) - font.get_descent(px)) * 0.5
	canvas.draw_string(font, pen + Vector2(0.0, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px,
		Color(paint[1] as Color, alpha))
	canvas.draw_set_transform(Vector2.ZERO)


## The box [method draw_sticker] draws for these words at [param font_size].
static func sticker_size(text: String, font_size: float, emote: String = "") -> Vector2:
	var picture := emote_picture(emote)
	var font := ThemeDB.get_project_theme().get_font(&"font", &"HeadingLabel")
	var words := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(font_size))
	var picture_size := _picture_size(picture, font_size)
	return Vector2(words.x + picture_size.x + _picture_gap(picture, font_size),
		maxf(words.y, picture_size.y)) + _sticker_pad(font_size) * 2.0


static func _picture_size(picture: Texture2D, font_size: float) -> Vector2:
	if picture == null:
		return Vector2.ZERO
	var tall := font_size * 1.05
	return Vector2(tall * float(picture.get_width()) / float(picture.get_height()), tall)


static func _picture_gap(picture: Texture2D, font_size: float) -> float:
	return font_size * 0.2 if picture != null else 0.0


static func _sticker_pad(font_size: float) -> Vector2:
	return Vector2(font_size * 0.42, font_size * 0.2)


## The emote called [param emote], or null for "". Cached: the renderer draws after this frame's
## code has run, so a texture nothing holds on to would be freed before it shows.
static func emote_picture(emote: String) -> Texture2D:
	if emote.is_empty():
		return null
	if not _pictures.has(emote):
		_pictures[emote] = load(EMOTES % emote)
	return _pictures[emote]


## One box per face colour, reused every frame.
static func _box(face: Color, font_size: float, alpha: float) -> StyleBoxFlat:
	if not _boxes.has(face):
		var made := StyleBoxFlat.new()
		made.shadow_size = 1
		made.corner_detail = 10
		_boxes[face] = made
	var box: StyleBoxFlat = _boxes[face]
	var outline := roundi(clampf(font_size * 0.075, 3.0, 6.0))
	box.bg_color = Color(face, alpha)
	box.border_color = Color(INK, alpha)
	box.shadow_color = Color(INK, alpha)
	box.set_border_width_all(outline)
	box.set_corner_radius_all(roundi(font_size * 0.36))
	box.shadow_offset = Vector2(0.0, outline + 2.0)
	return box


## Grows past full size and settles back.
static func _pop_curve(t: float) -> float:
	if t >= 1.0:
		return 1.0
	var c := 2.6
	var u := t - 1.0
	return maxf(0.05, 1.0 + (c + 1.0) * u * u * u + c * u * u)


## Moves a new sticker above any young one in its way, so a streak doesn't cover its points.
func _clear_of_others(at: Vector2, sticker_scale: float) -> Vector2:
	var step := font_px() * sticker_scale * 1.3
	var spot := at
	for attempt in 6:
		var blocked := false
		for sticker: Dictionary in _stickers:
			if bool(sticker.banner) or bool(sticker.counter):
				continue
			var gap: Vector2 = Vector2(sticker.at) - spot
			if absf(gap.y) < step * 0.9 and absf(gap.x) < font_px() * 5.0:
				blocked = true
				break
		if not blocked:
			break
		spot.y -= step
	return spot


func _roll_tilt() -> float:
	return 0.0 if reduced_motion else _rng.randf_range(-TILT, TILT)


## The largest scale up to [param sticker_scale] that fits [param width], but no smaller than COUNTER_SHRINK_MIN of it.
func _fit_counter(text: String, width: float, sticker_scale: float, emote: String) -> float:
	var fitted := sticker_scale
	var smallest := sticker_scale * COUNTER_SHRINK_MIN
	while fitted > smallest and _counter_outer_size(text, font_px() * fitted, emote).x > width:
		fitted = maxf(fitted * 0.94, smallest)
	return fitted


## A sticker's size at the peak of its pop, with its tilt's corners. Reduced motion has neither.
func _counter_outer_size(text: String, font_size: float, emote: String) -> Vector2:
	var box := sticker_size(text, font_size, emote)
	if reduced_motion:
		return box
	return Vector2(box.x + box.y * sin(TILT), box.y + box.x * sin(TILT)) * POP_PEAK


func _burst(at: Vector2, count: int) -> void:
	var side := font_px() * 0.42
	for i in count:
		var angle := _rng.randf_range(0.0, TAU)
		var speed := _rng.randf_range(size.y * 0.25, size.y * 0.55)
		_sparks.append({"at": at, "velocity": Vector2.RIGHT.rotated(angle) * speed, "age": 0.0,
			"side": side * _rng.randf_range(0.7, 1.2), "spin": _rng.randf_range(-6.0, 6.0)})
