extends Node
# Darker, moodier stages: the background sits back, the edges of the screen fall into shadow
# and the light stays on the characters. Cheap enough for Low graphics too.

# Background id -> look. "back": how much the background is dimmed (multiplied),
# "edge": the colour the screen's edges fall to, "light": how far the light around the player reaches
const LOOKS := {
	1: {"back": Color(0.52, 0.56, 0.74), "edge": Color(0.5, 0.52, 0.66), "light": 0.75},   # night city
	2: {"back": Color(0.72, 0.62, 0.66), "edge": Color(0.62, 0.52, 0.58), "light": 0.75},  # sunset
	4: {"back": Color(0.6, 0.54, 0.74), "edge": Color(0.52, 0.46, 0.66), "light": 0.75},   # purple
	5: {"back": Color(0.68, 0.52, 0.46), "edge": Color(0.6, 0.46, 0.42), "light": 0.75},   # grey city
}
const ENABLED := true

var look: Dictionary
var _spot: Sprite2D
var _warm: Sprite2D


static func applies_to(id: int) -> bool:
	return ENABLED and LOOKS.has(id)


func setup(id: int) -> void:
	look = LOOKS[id]
	var low: bool = Test.display != null and Test.display.low()
	# Warm light carried by the player (cool world, warm light)
	var warm_layer := CanvasLayer.new()
	warm_layer.layer = 6
	add_child(warm_layer)
	_warm = Sprite2D.new()
	_warm.texture = _warm_texture(look.get("warm", Color(1.0, 0.62, 0.3)))
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_warm.material = add
	warm_layer.add_child(_warm)
	if not low:
		_add_spot()
		return   # High: the colour grade sets the background back and keeps its lights bright
	# The background, dimmed behind the play
	var back_layer := CanvasLayer.new()
	back_layer.layer = -2   # over the backgrounds, under the world
	add_child(back_layer)
	var dim := ColorRect.new()
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = look.back
	dim.material = _multiply()
	back_layer.add_child(dim)
	_add_spot()


# Light around the player, shadow at the edges
func _add_spot() -> void:
	var spot_layer := CanvasLayer.new()
	spot_layer.layer = 6   # over the world and its effects, under the HUD
	add_child(spot_layer)
	_spot = Sprite2D.new()
	_spot.texture = _spot_texture(look.edge)
	_spot.material = _multiply()
	spot_layer.add_child(_spot)


func _process(_delta: float) -> void:
	if _spot == null:
		return
	var view := get_viewport().get_visible_rect().size
	var p = _player_on_screen()
	_spot.position = p if p != null else view * 0.5
	# The light reaches this share of the screen's height; the texture is 4x that so the edges are covered
	var reach: float = view.y * float(look.light)
	_spot.scale = Vector2.ONE * (reach * 4.0 / _spot.texture.get_width())
	if _warm:
		_warm.position = _spot.position
		_warm.scale = Vector2.ONE * (reach * 1.6 / _warm.texture.get_width())


func _player_on_screen():
	# The one you're playing: the first character that isn't an AI follower
	var pick: CanvasItem = null
	for c in get_tree().get_nodes_in_group("all_characters"):
		if c is CanvasItem and c.is_visible_in_tree():
			if not c.is_in_group("AICharacters"):
				pick = c
				break
			if pick == null:
				pick = c
	if pick == null:
		return null
	return pick.get_global_transform_with_canvas().origin + Vector2(0, -20)


static func _multiply() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	return m


# White in the middle (no change), falling to the edge colour
static func _spot_texture(edge: Color) -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.5, 1.0])
	g.colors = PackedColorArray([Color.WHITE, Color.WHITE, edge.lerp(Color.WHITE, 0.35), edge])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 256
	t.height = 256
	return t


# A faint warm glow, strongest in the middle
static func _warm_texture(warm: Color) -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	g.colors = PackedColorArray([Color(warm.r, warm.g, warm.b, 1.0) * 0.16, Color(0, 0, 0, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	return t
