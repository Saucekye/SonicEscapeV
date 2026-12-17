extends Node2D
# A thin trail of tiny white sparkles left along your path while you fly, glide, hover, double jump or flick

const PX := 3.0                       # world units per sparkle pixel

@export var spacing := 26.0           ## a sparkle every this far you move
@export var jitter := 7.0             ## how far off your path they can sit
@export var life_min := 0.8
@export var life_max := 1.4
@export var star_chance := 0.4        ## some are little crosses, the rest dots

var player: Node2D
var _stars := []                      # {pos, life, max, star}
var _last := Vector2.INF              # where the last one went
var _extra := 0.0
var _rng := RandomNumberGenerator.new()


# Start the trail for this player (one per player, made the first time)
# one_off: a quick move (double jump, flick), keeps going for `for_time` seconds
static func start(p: Node2D, one_off := false, for_time := 0.6) -> void:
	if p == null or not p.is_inside_tree() or not Test.effects_enabled:
		return
	var fx: Node2D = p.get_meta("ability_sparkles") if p.has_meta("ability_sparkles") else null
	if not is_instance_valid(fx):
		fx = load("res://Scripts/Effects/ability_sparkles.gd").new()
		fx.player = p
		p.get_parent().add_child(fx)
		p.set_meta("ability_sparkles", fx)
	fx._start(one_off, for_time)


func _ready() -> void:
	top_level = true
	z_index = 2
	_rng.randomize()


func _start(one_off: bool, for_time: float) -> void:
	_last = player.global_position
	_add(_last)
	if one_off:
		_extra = maxf(_extra, for_time)


func _process(delta: float) -> void:
	if not is_instance_valid(player):
		queue_free()
		return
	_extra -= delta
	var on: bool = player.get("flying") or _extra > 0.0
	if on:
		var here := player.global_position
		if _last == Vector2.INF or _last.distance_to(here) > spacing * 8.0:
			_last = here   # teleported or just started
		while _last.distance_to(here) >= spacing:
			_last = _last.move_toward(here, spacing)
			_add(_last)
	else:
		_last = Vector2.INF
	for s in _stars:
		s.life -= delta
	_stars = _stars.filter(func(s): return s.life > 0.0)
	queue_redraw()


func _add(at: Vector2) -> void:
	var life := _rng.randf_range(life_min, life_max)
	_stars.append({"pos": at + Vector2(_rng.randf_range(-jitter, jitter), _rng.randf_range(-jitter, jitter)),
		"life": life, "max": life, "star": _rng.randf() < star_chance})


func _dot(at: Vector2, col: Color) -> void:
	draw_rect(Rect2(at.snapped(Vector2(PX, PX)), Vector2(PX, PX)), col)


func _draw() -> void:
	for s in _stars:
		var a := clampf(s.life / s.max * 1.5, 0.0, 1.0)
		draw_rect(Rect2(s.pos.snapped(Vector2(PX, PX)) - Vector2(PX, PX), Vector2(PX, PX) * 3.0), Color(1, 1, 1, a * 0.12))   # soft glow
		_dot(s.pos, Color(1, 1, 1, a))
		if s.star:   # faint little arms
			for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				_dot(s.pos + d * PX, Color(1, 1, 1, a * 0.45))
