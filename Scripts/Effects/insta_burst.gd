extends Node2D
# A landed insta shield: a small sparkle that twinkles, with a couple of tiny ones beside it

@export var time := 0.35
@export var size := 22.0            ## the main sparkle
@export var color := Color(0.75, 0.95, 1.0)
@export var little := 3             ## tiny sparkles round it

var _t := 0.0
var _little := []   # [offset, delay, size]


func _ready() -> void:
	z_index = 20
	for i in little:
		_little.append([Vector2.from_angle(randf() * TAU) * randf_range(14.0, 26.0), randf_range(0.04, 0.12), size * randf_range(0.3, 0.5)])


func _process(delta: float) -> void:
	_t += delta
	if _t >= time:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	_twinkle(Vector2.ZERO, size, _t / time)
	for l in _little:
		var k: float = (_t - l[1]) / (time - l[1])
		if k > 0.0:
			_twinkle(l[0], l[2], k)


# Grows in, then shrinks away
func _twinkle(at: Vector2, s: float, k: float) -> void:
	var r := s * sin(clampf(k, 0.0, 1.0) * PI)
	if r <= 0.5:
		return
	var pts := PackedVector2Array()
	for i in 8:
		var ang := PI * 0.25 * i
		pts.append(at + Vector2.from_angle(ang) * (r if i % 2 == 0 else r * 0.18))
	draw_colored_polygon(pts, color)
	draw_circle(at, r * 0.18, Color.WHITE)
