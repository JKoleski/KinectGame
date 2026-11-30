## Cuts the emotes the game uses out of Kenney's vector sheet into assets/ui/emotes/, at a size that
## stays sharp on a TV, each with an ink outline so it matches the rest of the interface.
##
##     godot --headless --path . -s tools/build_emotes.gd
extends SceneTree

const SHEET := "res://assets/kenney/kenney_emotes-pack/emotes_vector.svg"
const OUTPUT := "res://assets/ui/emotes/%s.png"
## The sheet lays emotes on a grid of 40 unit cells.
const CELL := 40
const SCALE := 4.0
const OUTLINE := 4
const INK := Color("2b2118")
## Name -> cell on the sheet.
const EMOTES := {
	"heart": Vector2i(5, 0), "hearts": Vector2i(6, 0),
	"face_happy": Vector2i(3, 1), "face_sad": Vector2i(4, 1), "face_angry": Vector2i(5, 1),
	"stars": Vector2i(8, 1),
	"drops": Vector2i(1, 2), "anger": Vector2i(2, 2), "cross": Vector2i(5, 2), "idea": Vector2i(7, 2),
}


func _initialize() -> void:
	var sheet := Image.new()
	var error := sheet.load_svg_from_buffer(FileAccess.get_file_as_bytes(SHEET), SCALE)
	if error != OK:
		push_error("build_emotes: cannot read the sheet")
		quit(1)
		return
	var side := roundi(CELL * SCALE)
	for emote: String in EMOTES:
		var cell: Vector2i = EMOTES[emote]
		var tile := sheet.get_region(Rect2i(cell * side, Vector2i(side, side)))
		tile.convert(Image.FORMAT_RGBA8)
		var inked := _with_outline(tile)
		inked = inked.get_region(inked.get_used_rect())
		print(emote, " ", inked.get_size(), " ", error_string(inked.save_png(OUTPUT % emote)))
	quit(0)


func _with_outline(tile: Image) -> Image:
	var size := tile.get_size()
	var out := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	var reach: Array[Vector2i] = []
	for y in range(-OUTLINE, OUTLINE + 1):
		for x in range(-OUTLINE, OUTLINE + 1):
			if x * x + y * y <= OUTLINE * OUTLINE:
				reach.append(Vector2i(x, y))
	for y in size.y:
		for x in size.x:
			if tile.get_pixel(x, y).a < 0.5:
				continue
			for step: Vector2i in reach:
				var at := Vector2i(x, y) + step
				if at.x >= 0 and at.y >= 0 and at.x < size.x and at.y < size.y:
					out.set_pixelv(at, INK)
	for y in size.y:
		for x in size.x:
			var top := tile.get_pixel(x, y)
			if top.a > 0.0:
				out.set_pixel(x, y, out.get_pixel(x, y).blend(top))
	return out
