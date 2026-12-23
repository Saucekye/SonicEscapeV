extends Node2D
# In rest areas and boss fights, where the whole team stands around together, a little pixel arrow over
# whoever you're playing so you can tell which one is you (in co-op, player 2's is a different colour).
# Pixel art 1:1 with the characters' pixels, a pixel bob. Hidden while you're saying something in a chat.

@export var p1_colour := Color8(255, 236, 120)   ## your arrow
@export var p2_colour := Color8(120, 214, 255)   ## player 2's (local co-op)
@export var above := 3.0                          ## how far over their head, in the arrow's pixels
@export var size := 2                             ## the arrow's pixels are this many of theirs (whole numbers)
@export var bob_time := 0.3                       ## seconds a bob takes
@export var bob_px := 2.0                         ## how far it bobs, in their pixels
@export var blink_every := 0.9                    ## it flashes white this often, so your eye finds it
@export var blink_time := 0.12

const HEAD_TOP := -30.0   # the top of their head from the middle of their picture, in their pixels
# bigger, so it's easy to find in a busy fight ("o": a lighter edge on top)
const ARROW := [
	"ooooooooooooo",
	"xxxxxxxxxxxxx",
	".xxxxxxxxxxx.",
	"..xxxxxxxxx..",
	"...xxxxxxx...",
	"....xxxxx....",
	".....xxx.....",
	"......x......"]

var banter: Node          # the chat (set by player_controller), to hide the arrow while you talk
var _arrows := {}         # character -> Sprite2D
static var _tex := {}
var _t := 0.0


func _ready() -> void:
	z_index = 40
	top_level = true


func _tex_for(c: Color) -> Texture2D:
	var key := c.to_html()
	if _tex.has(key):
		return _tex[key]
	var w: int = ARROW[0].length() + 2
	var h: int = ARROW.size() + 2
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var on := func(x: int, y: int) -> bool:
		return y >= 1 and y <= ARROW.size() and x >= 1 and x <= ARROW[0].length() and ARROW[y - 1][x - 1] != "."
	for y in h:
		for x in w:
			if on.call(x, y):
				img.set_pixel(x, y, c.lightened(0.45) if ARROW[y - 1][x - 1] == "o" else c)
			else:
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if on.call(x + d.x, y + d.y):
						img.set_pixel(x, y, Color8(20, 16, 30))
						break
	var t := ImageTexture.create_from_image(img)
	_tex[key] = t
	return t


static func wanted() -> bool:
	return Test.in_rest_area or Pause.current_scene == "Boss" or (Test.level > 0 and Test.level % 4 == 0)


func _process(delta: float) -> void:
	_t += delta
	var show := wanted()
	var mine := []
	if show:
		for c in get_tree().get_nodes_in_group("all_characters"):
			if is_instance_valid(c) and c.get("is_player") and not c.get("is_player_dead") and c.visible:
				mine.append(c)
	for c in _arrows.keys():
		if not mine.has(c):
			if is_instance_valid(_arrows[c]):
				_arrows[c].queue_free()
			_arrows.erase(c)
	for c in mine:
		var a: Sprite2D = _arrows.get(c)
		if a == null or not is_instance_valid(a):
			a = Sprite2D.new()
			a.centered = false
			a.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			a.texture = _tex_for(p2_colour if c.get("input_prefix") == "p2_" else p1_colour)
			add_child(a)
			_arrows[c] = a
		var spr := c.get_node_or_null("Sprite2D") as Node2D
		var px: float = absf(spr.global_scale.y) if spr else 1.125
		px *= size
		a.scale = Vector2.ONE * px
		var talking: bool = banter != null and is_instance_valid(banter) and banter.get("_bubble") != null and banter.get("_speaker") == c
		a.visible = not talking
		var bob := bob_px if int(_t / bob_time) % 2 == 0 else 0.0
		a.modulate = Color(2.0, 2.0, 2.0) if fmod(_t, blink_every) < blink_time else Color.WHITE
		var at: Vector2 = (spr.global_position if spr else c.global_position) + Vector2(0, HEAD_TOP) * (px / size) \
				+ Vector2(-a.texture.get_width() * 0.5, -above - a.texture.get_height() - bob) * px
		a.global_position = (at / px).round() * px
