@tool
extends Node2D

@export var sheet: Texture2D:
	set(v):
		sheet = v
		_rebuild()
@export var shader: Shader:
	set(v):
		shader = v
		_rebuild()
@export var top_y := 0.0:                 # horizon line, in this node's own units
	set(v):
		top_y = v
		_rebuild()
@export var step := 9.0:                  # vertical offset between strip tops, in sheet pixels
	set(v):
		step = v
		_rebuild()
@export var repeats := 2.0:               # copies across; raise if the camera shows more width
	set(v):
		repeats = v
		_rebuild()
@export var base_speed := 0.0:            # the reference ground is still
	set(v):
		base_speed = v
		_rebuild()
@export var strip_ids: Array[int] = [0, 1, 2, 3, 4, 5]:   # 0-based, light to dark
	set(v):
		strip_ids = v
		_rebuild()

# Ground strips on the Cliffs sheet (inset 1 px each side to skip the cell border)
const STRIPS := [
	Rect2(1684, 1711, 319, 163),
	Rect2(1684, 1875, 319, 147),
	Rect2(1684, 2023, 319, 147),
	Rect2(1684, 2171, 319, 147),
	Rect2(1684, 2319, 319, 147),
	Rect2(1684, 2467, 319, 147),
	Rect2(1684, 2615, 319, 147),
	Rect2(1684, 2763, 319, 147),
	Rect2(1684, 2911, 319, 147),
]

func _ready() -> void:
	_rebuild()

func _rebuild() -> void:
	if not is_inside_tree():
		return

	for c in get_children():
		remove_child(c)
		c.queue_free()

	if sheet == null or shader == null:
		return

	var copies := maxi(1, ceili(repeats))

	var y := top_y
	for i in strip_ids.size():
		var r: Rect2 = STRIPS[clampi(strip_ids[i], 0, STRIPS.size() - 1)]

		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("region", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
		m.set_shader_parameter("scroll_speed", Vector2(base_speed * (i + 1), 0.0))

		# Tile at native width instead of stretching one rect, so the texture keeps its detail
		for k in copies:
			var tr := TextureRect.new()
			tr.texture = sheet
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_SCALE
			tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			tr.position = Vector2(k * r.size.x, y)
			tr.size = r.size
			tr.material = m   # shared; all copies use the same region and scroll
			add_child(tr)

		y += step    # each strip overlaps the previous; later ones draw on top
