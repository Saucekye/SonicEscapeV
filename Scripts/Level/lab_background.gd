extends CanvasLayer
# The Surge fight's background: a sci-fi lab (Scifi Lab by ansimuz, Sprites/Backgrounds/ScifiLab).
# Three layers (the wall of circuits, the tanks, the pillars), each tiled across the screen, standing still
# (drift can make them move). Pixels 3x the characters' on screen, so it matches.
# Hides the level's usual sky while it's up. Added by surge_boss.gd.

@export var pixel_times := 3             ## its pixels, times the characters' (whole numbers)
@export var drift := [0.0, 0.0, 0.0]     ## how fast each layer drifts left (screen pixels a second): wall, tanks, pillars (0 = still)
@export var bottom_colour := Color8(4, 19, 26)   ## the lab's dark, below and around it

const LAYERS := [
	preload("res://Sprites/Backgrounds/ScifiLab/back.png"),
	preload("res://Sprites/Backgrounds/ScifiLab/middle.png"),
	preload("res://Sprites/Backgrounds/ScifiLab/front.png"),
]

var _rects: Array[TextureRect] = []
var _off := [0.0, 0.0, 0.0]   # how far each layer has drifted
var _hidden: Array = []
var _scale := 3.0


func _ready() -> void:
	layer = -90   # behind the level
	var fill := ColorRect.new()
	fill.color = bottom_colour
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fill)
	for tex in LAYERS:
		var r := TextureRect.new()
		r.texture = tex
		r.stretch_mode = TextureRect.STRETCH_TILE
		r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
		_rects.append(r)
	_hide_sky.call_deferred()


# The level's usual background (clouds and stars) goes while the lab's up
func _hide_sky() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for n in scene.find_children("*", "ParallaxBackground", true, false):
		if n.visible:
			n.visible = false
			_hidden.append(n)


func _exit_tree() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true


func _process(delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var cam := get_viewport().get_camera_2d()
	var char_px: float = 1.125 * (cam.zoom.x if cam else 1.0)   # a character pixel, on screen
	_scale = maxf(1.0, roundf(char_px * pixel_times * 8.0) / 8.0)
	var h := 240.0 * _scale
	var top := roundf((vp.y - h) * 0.5)
	for i in _rects.size():
		var r := _rects[i]
		r.scale = Vector2.ONE * _scale
		var tile := 320.0 * _scale
		r.size = Vector2(ceilf(vp.x / tile + 2.0) * 320.0, 240.0)
		_off[i] = fposmod(float(_off[i]) - float(drift[i]) * delta, tile)
		r.position = Vector2(roundf((float(_off[i]) - tile) / _scale) * _scale, top)   # moves a whole lab pixel at a time
