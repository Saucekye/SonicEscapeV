extends CanvasLayer
# The Kolossos & Fleetway fight's background: a red flesh wall behind
# (sprites by Shadowtoad16, copyright Crimsom the bat: Sprites/Backgrounds/FleshArena).
# The wall stands still behind the arena (screen-fixed), tiled and mirrored, its pixels 2x the characters'.
# Hides the level's usual sky while it's up. Added by Kolossos.gd.

@export var pixel_times := 2             ## the wall's pixels, times the characters' (whole numbers)
@export var bottom_colour := Color8(36, 2, 4)   ## the dark red under and round the wall

const WALL := preload("res://Sprites/Backgrounds/FleshArena/flesh.png")

var arena: Node2D          # the boss chunk (set by whoever adds this)
var _wall: TextureRect
var _hidden: Array = []


func _ready() -> void:
	layer = -90   # behind the level
	var fill := ColorRect.new()
	fill.color = bottom_colour
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fill)
	_wall = TextureRect.new()
	_wall.texture = WALL
	_wall.stretch_mode = TextureRect.STRETCH_TILE
	_wall.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_wall.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR   # mirrored every other tile, so no seams
	_wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wall)
	_setup.call_deferred()


func _setup() -> void:
	var scene := get_tree().current_scene
	if scene:
		for n in scene.find_children("*", "ParallaxBackground", true, false):
			if n.visible:
				n.visible = false
				_hidden.append(n)


func _process(_delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var cam := get_viewport().get_camera_2d()
	var char_px: float = 1.125 * (cam.zoom.x if cam else 1.0)   # a character pixel, on screen
	var s := maxf(1.0, roundf(char_px * pixel_times * 8.0) / 8.0)
	_wall.scale = Vector2.ONE * s
	var w := float(WALL.get_width())
	_wall.size = Vector2(ceilf(vp.x / (w * s) + 1.0) * w, WALL.get_height())
	_wall.position = Vector2(roundf((vp.x - _wall.size.x * s) * 0.5), 0.0)   # still: centred, from the top


func _exit_tree() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			n.visible = true
