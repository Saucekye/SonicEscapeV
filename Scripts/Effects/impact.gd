extends Node2D
# Weight on a hit: the game stops for a split second, white streaks fly off and a ring flashes

const FREEZE := 0.06       # real seconds everything stops
const STREAKS := 7         # white lines flying off
const LIFE := 0.2          # seconds the streaks last
const SPREAD := 1.1        # radians either side of the hit's direction

static var _frozen := false

var _dir := 1.0
var _t := 0.0
var _lines := []           # [angle, length, speed]


# at: what was hit; from_x: where the hit came from
static func hit(at: Node2D, from_x: float) -> void:
	if at == null or not at.is_inside_tree():
		return
	var fx = load("res://Scripts/Effects/impact.gd").new()
	fx._dir = 1.0 if at.global_position.x >= from_x else -1.0
	at.get_tree().current_scene.add_child(fx)
	fx.global_position = at.global_position + Vector2(0, -12)
	_freeze(at.get_tree())


static func _freeze(tree: SceneTree) -> void:
	if _frozen or Engine.time_scale != 1.0 or Net.online:
		return   # a boss's slow motion, or other players, come first
	_frozen = true
	Engine.time_scale = 0.03
	await tree.create_timer(FREEZE, true, false, true).timeout
	Engine.time_scale = 1.0
	_frozen = false


func _ready() -> void:
	z_index = 60
	for i in STREAKS:
		var a := randf_range(-SPREAD, SPREAD) + (0.0 if _dir > 0.0 else PI)
		_lines.append([a, randf_range(10.0, 22.0), randf_range(260.0, 520.0)])


func _process(_delta: float) -> void:
	_t += _delta   # game time, so they hold still while the game is frozen on the hit
	if _t > LIFE:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / LIFE
	var alpha := 1.0 - k * k
	# A white ring, quick
	if k < 0.5:
		draw_arc(Vector2.ZERO, 8.0 + 60.0 * k, 0.0, TAU, 24, Color(1, 1, 1, alpha * (1.0 - k * 2.0)), 3.0)
	for l in _lines:
		var d := Vector2.from_angle(l[0])
		var start: Vector2 = d * (6.0 + l[2] * _t)
		var end: Vector2 = start + d * l[1] * (1.0 - k)
		draw_line(start, end, Color(1, 1, 1, alpha), 2.0)
