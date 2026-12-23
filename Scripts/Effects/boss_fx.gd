extends Node
# The bosses get effects like the characters do (char_fx.gd), so they feel as powerful:
# afterimages when they move fast, dust off their feet, a burst when they dash off, and a quake when they
# land hard. Added to each boss's body sprite by boss_character_light.gd. Same pixel size as everything else.

const FX_SPEED := 1.5   # every effect animation plays this much faster than its fps
const PX := 1.125   # one art pixel in the world
const DUST := preload("res://misc/runsmoke.png")                     # 6 frames of 64
const DUST_RING := preload("res://Sprites/Effects/Pack/dust_ring.png")   # 10 frames of 64
const SPARK := preload("res://Sprites/Effects/Super/spark_heavy.png")    # 5 frames of 128
const BOOM := preload("res://Sprites/Effects/smoke attack.png")          # 3 frames of 75
const StormFx := preload("res://Scripts/Effects/storm_fx.gd")

const FAST := 650.0        # moving faster than this: afterimages
const DASH := 1200.0       # speeding up by this much in a moment: a dash
const LAND := 450.0        # falling this fast then stopping: a landing

# Per boss (by its script's file name): ghost = afterimage colour, heavy = big dust and quakes,
# boom = a sonic boom when it dashes off
const KITS := {
	"Thragg.gd": {ghost = Color(1.0, 0.85, 0.7, 0.4), heavy = true},
	"Kolossos.gd": {ghost = Color(0.5, 0.35, 0.7, 0.35), heavy = true},
	"fleetway.gd": {ghost = Color(1.0, 0.55, 0.15, 0.5), boom = true},
	"goku_black.gd": {ghost = Color(0.75, 0.35, 1.0, 0.45), boom = true},
	"neometalfight.gd": {ghost = Color(1.0, 0.25, 0.25, 0.45), boom = true},
	"surge_boss.gd": {ghost = Color(0.7, 0.9, 1.0, 0.45)},
	"SuperSilverFight.gd": {ghost = Color(0.45, 1.0, 0.9, 0.45)},
	"Caine.gd": {ghost = Color(1.0, 0.3, 0.35, 0.35)},
	"fun_gang.gd": {ghost = Color(1.0, 0.6, 0.6, 0.35), heavy = true},
	"chainsaw_fight.gd": {ghost = Color(1.0, 0.35, 0.2, 0.4), heavy = true},
}
const DEFAULT := {ghost = Color(1, 1, 1, 0.35)}

var body: CanvasItem       # the boss's sprite (Sprite2D or AnimatedSprite2D)
var kit: Dictionary
var _last := Vector2.INF
var _vel := Vector2.ZERO
var _prev := Vector2.ZERO   # last frame's speed, as it was
var _ghost_t := 0.0
var _dust_t := 0.0
var _cool := 0.0


func setup(sprite: CanvasItem, script_path: String) -> void:
	body = sprite
	kit = KITS.get(script_path.get_file(), DEFAULT)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(body) or not body.is_visible_in_tree() or delta <= 0.0:
		_last = Vector2.INF
		return
	var at: Vector2 = (body as Node2D).global_position
	if _last == Vector2.INF:
		_last = at
		return
	var v := (at - _last) / delta
	_last = at
	if v.length() > 6000.0:
		_vel = Vector2.ZERO   # a teleport, not a move
		return
	_cool -= delta
	var speed := v.length()
	# Dashing off
	if speed - _vel.length() > DASH and _cool <= 0.0:
		_cool = 1.0
		_burst(at, v)
	# Landing hard
	var fell := maxf(_prev.y, _vel.y)
	if fell > LAND and v.y < fell * 0.25 and _cool <= 0.0 and _grounded():
		_cool = 0.6
		_land(at)
	_vel = _vel.lerp(v, 0.5)
	_prev = v
	# Afterimages at speed
	if speed > FAST:
		_ghost_t -= delta
		if _ghost_t <= 0.0:
			_ghost_t = 0.05
			_ghost()
		_dust_t -= delta
		if _dust_t <= 0.0 and absf(v.y) < 150.0 and _grounded():
			_dust_t = 0.1 if kit.get("heavy", false) else 0.07
			_dust(_feet(), -signf(v.x))


func _world() -> Node:
	return body.get_parent().get_parent() if body.get_parent() and body.get_parent().get_parent() else body.get_parent()


func _feet() -> Vector2:
	var r := Rect2()
	if body is Sprite2D:
		r = (body as Sprite2D).get_rect()
	elif body is AnimatedSprite2D:
		var a := body as AnimatedSprite2D
		var tex := a.sprite_frames.get_frame_texture(a.animation, a.frame) if a.sprite_frames else null
		if tex:
			r = Rect2(-tex.get_size() * 0.5 if a.centered else Vector2.ZERO, tex.get_size())
	return (body as Node2D).global_transform * Vector2(r.get_center().x, r.end.y)


# Its feet are on (or just over) the ground: no dust in mid-air
func _grounded() -> bool:
	var q := PhysicsPointQueryParameters2D.new()
	q.collision_mask = 4   # the ground
	var feet := _feet()
	for dy in [4.0, 16.0, 32.0]:
		q.position = feet + Vector2(0, dy)
		for r in (body as Node2D).get_world_2d().direct_space_state.intersect_point(q, 1):
			return true
	return false


static func _snap(p: Vector2) -> Vector2:
	return (p / PX).round() * PX


func _anim(tex: Texture2D, frames: int, at: Vector2, fps: float, flip := false, flip_v := false) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.hframes = frames
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.z_index = body.z_index + 1
	s.flip_h = flip
	s.flip_v = flip_v
	s.scale = Vector2.ONE * PX
	_world().add_child(s)
	s.global_position = _snap(at)
	var tw := s.create_tween()
	for i in frames:
		tw.tween_callback(s.set.bind("frame", i))
		tw.tween_interval(1.0 / (fps * FX_SPEED))
	tw.tween_callback(s.queue_free)
	return s


# A flat-tinted copy of the boss's current frame, fading out (like the characters' afterimages)
func _ghost() -> void:
	var g := Sprite2D.new()
	if body is Sprite2D:
		var b := body as Sprite2D
		g.texture = b.texture
		g.hframes = b.hframes
		g.vframes = b.vframes
		g.frame = b.frame
		g.flip_h = b.flip_h
		g.flip_v = b.flip_v
		g.centered = b.centered
		g.offset = b.offset
		g.region_enabled = b.region_enabled
		g.region_rect = b.region_rect
	elif body is AnimatedSprite2D:
		var a := body as AnimatedSprite2D
		if a.sprite_frames == null:
			return
		g.texture = a.sprite_frames.get_frame_texture(a.animation, a.frame)
		g.flip_h = a.flip_h
		g.centered = a.centered
		g.offset = a.offset
	if g.texture == null:
		return
	g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	g.modulate = kit.ghost
	g.z_index = body.z_index - 1
	_world().add_child(g)
	g.global_transform = (body as Node2D).global_transform
	var tw := g.create_tween()
	tw.tween_property(g, "modulate:a", 0.0, 0.25)
	tw.tween_callback(g.queue_free)


func _dust(at: Vector2, dir: float) -> void:
	var s := _anim(DUST, 6, at + Vector2(0, -26) * PX, 24.0, dir > 0.0)
	var tw := s.create_tween()
	tw.tween_property(s, "global_position", s.global_position + Vector2(dir * 18.0, -4.0) * PX, 0.25)


func _burst(at: Vector2, v: Vector2) -> void:
	var dir := signf(v.x) if absf(v.x) > 1.0 else 1.0
	if kit.get("boom", false):
		_anim(BOOM, 3, at, 14.0, dir > 0.0)
	if _grounded():
		_dust(_feet(), -dir)
	StormFx.shake(body, 4.0 if kit.get("heavy", false) else 3.0, 0.15)


func _land(at: Vector2) -> void:
	var feet := _feet()
	_anim(DUST_RING, 10, feet, 18.0)
	_dust(feet, -1.0)
	_dust(feet, 1.0)
	if kit.get("heavy", false):
		_anim(SPARK, 5, feet + Vector2(0, -10) * PX, 24.0, randf() < 0.5)
		_rocks(feet)
		StormFx.shake(body, 9.0, 0.3)
	else:
		StormFx.shake(body, 4.0, 0.2)


# Rocks thrown up (whole pixels, flat colours)
func _rocks(at: Vector2) -> void:
	for i in 6:
		var b := ColorRect.new()
		b.size = Vector2.ONE * (1 if randf() < 0.6 else 2) * PX
		b.color = Color(0.55, 0.5, 0.45).darkened(0.3 * (randi() % 2))
		b.z_index = body.z_index + 1
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_world().add_child(b)
		b.global_position = _snap(at + Vector2(randi_range(-16, 16), -2) * PX)
		var to := b.global_position + Vector2(randi_range(-50, 50), randi_range(-55, -25)) * PX
		var tw := b.create_tween()
		tw.tween_property(b, "global_position", to, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(b, "global_position", Vector2(to.x + (to.x - at.x) * 0.3, at.y), 0.28).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tw.tween_callback(b.queue_free)
