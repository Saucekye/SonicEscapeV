extends Node2D
# Super Silver's phase 3: he's pushing you back with his power. A gale of cyan wind tears across the
# screen right to left - flat pixel streaks, 1:1 with the characters' pixels (no glow, no blur), lots of them.

@export var per_second := 230.0        ## streaks a second (a lot: it's a gale)
@export var speed := Vector2(1700.0, 2600.0)   ## how fast they fly (world px a second)
@export var length := Vector2i(10, 46) ## streak length, in pixels
@export var gust_every := 1.1          ## a gust now and then: more, thicker streaks
const COLS := [Color(0.55, 1.0, 0.95, 0.85), Color(0.8, 1.0, 0.98, 0.7), Color(0.3, 0.85, 0.85, 0.75)]

var px := 1.125
var cols: Array = COLS     # (Super Metal's is gold)
var strength := 1.0        # 0..1+ (the fight sets it: gusts)
var _streaks: Array = []   # [pos, len_px, thick_px, speed, colour]
var _spawn := 0.0
var _gust := 0.0


func _ready() -> void:
	z_index = 8
	top_level = true


func _view() -> Rect2:
	var vp := get_viewport()
	var inv := vp.get_canvas_transform().affine_inverse()
	var r := vp.get_visible_rect()
	var a: Vector2 = inv * r.position
	var b: Vector2 = inv * r.end
	return Rect2(a, b - a)


func _process(delta: float) -> void:
	var view := _view()
	_gust -= delta
	var gusting := _gust < 0.35
	if _gust <= 0.0:
		_gust = gust_every * randf_range(0.7, 1.3)
	_spawn += per_second * strength * (2.2 if gusting else 1.0) * delta
	while _spawn >= 1.0:
		_spawn -= 1.0
		var y := randf_range(view.position.y, view.end.y)
		var x := view.end.x + randf_range(0.0, view.size.x * 0.3)
		var thick := 2 if (gusting and randf() < 0.4) else 1
		_streaks.append([Vector2(x, y), randi_range(length.x, length.y) * (2 if thick == 2 else 1), thick,
				randf_range(speed.x, speed.y) * (1.25 if gusting else 1.0), cols[randi() % cols.size()]])
	var keep: Array = []
	for s in _streaks:
		s[0].x -= s[3] * delta
		s[0].y += 30.0 * delta   # a little downwind drift
		if s[0].x + s[1] * px > view.position.x - 50.0:
			keep.append(s)
	_streaks = keep
	queue_redraw()


func _draw() -> void:
	for s in _streaks:
		var at: Vector2 = (s[0] / px).floor() * px   # on the pixel grid
		draw_rect(Rect2(at, Vector2(s[1] * px, s[2] * px)), s[4])


# Push everyone back toward the wall (never through it). Holding forward always gains ground, boost
# or not: running into it you only feel some of it. Gusts push harder.
const FORWARD_SHARE := 0.36  ## holding forward, you feel this much of the push (so anyone can reach the boss)
func push(players: Array, base: float, gust_mult: float, delta: float, calm := 1.0) -> void:
	var g: float = gust_mult if _gust < 0.35 else 1.0
	for q in players:
		if q is CharacterBody2D and is_instance_valid(q) and not q.get("is_player_dead"):
			var into: bool = float(q.get("direction") if q.get("direction") != null else 0.0) > 0.0 or bool(q.get("is_boosting"))
			q.move_and_collide(Vector2.LEFT * base * g * (FORWARD_SHARE if into else 1.0) * calm * delta)
