extends Node2D
# Super Silver phase 3: a running fight, like Flowery's (and the Sonic Advance 2 bosses).
# You're always running (let go and you run in place, right to get ahead, left to drop back), the castle
# and the floor go by, and Silver flies ahead of you. He splits off afterimages of himself that each
# pick up a rock with his power and throw it at you: high ones at you, low ones skimming the floor (jump them).
# Every few volleys he drops back next to you: that's your chance to hit him.
# Added by SuperSilverFight.gd when phase 2 runs out.

const StormFx := preload("res://Scripts/Effects/storm_fx.gd")
const FloweryRun := preload("res://Scenes/Boss/flowery/flowery_run.gd")
const ROCKS := preload("res://Sprites/Effects/Psychic/rocks_black.png")    # 4 rocks: black, red outlined, finer detail (they're coming at you)
var _crt := preload("res://Scenes/LevelChunks/super_silver_power.gd").crt(0.0, 0.7)   # the screen's scanlines on them, and a cyan overlay so they stand out
const PSY := Color(0.55, 1.0, 0.95)

@export var run_speed := 650.0              ## how fast the floor goes by
@export var castle_scroll := 0.12           ## the castle goes by this much slower (it's far off)
@export var volley_every := Vector2(1.6, 2.4)   ## seconds between volleys (random in this range)
@export var afterimages := Vector2i(2, 3)   ## afterimages per volley (more below half health)
@export var hold_time := 0.55               ## how long an afterimage holds its rock before throwing (the warning)
@export var rock_speed := 820.0             ## how fast thrown rocks fly
@export var low_chance := 0.4               ## how often a rock skims the floor instead (jump it)
@export var rock_size := 3                  ## how big a thrown rock hits (its art is drawn finer, not blown up)
@export var shake_rumble := 3.0             ## the shake that never stops in phase 3
@export var shake_jolt := 9.0               ## a big jolt now and then (and with every gust)
@export var jolt_chance := 0.12             ## chance each shake is a big jolt
@export var shake_every := 0.18             ## a new shake this often
var _shake_t := 0.0
@export var max_rise := 60.0               ## how far above his hover spot he can ever go (he used to end up by the ceiling)
@export var catch_up_every := 3             ## he drops back to you after this many volleys
@export var catch_up_time := 3.4            ## how long the drop back takes in all (he hangs by you for about half)
@export var catch_up_gap := 150.0           ## how far ahead of you he hangs
@export var catch_up_hitbox := 1.8          ## his hitbox is this much bigger while he's by you
@export var wind_push := 370.0              ## his wind pushes you back toward the wall this fast (gusts: more)
@export var gust_push := 1.8                ## a gust pushes this many times harder

var fight: Node2D
var _px := 1.25
var _home := Vector2.ZERO
var _floor_y := 0.0
var _t := 0.0
var _volley_t := 1.5
var _volleys := 0
var _catching: Tween
var _scrollers: Array = []   # [node, speed share, wrap width]
var _live: Array = []        # afterimages and rocks still out
var _done := false


func _ready() -> void:
	fight = get_parent()
	# his phase 1 throw flashes the whole screen as he lets go: not every volley here
	_flash_rect = fight.get_node_or_null("Sprite2D/CanvasLayer/ColorRect") as CanvasItem
	if _flash_rect:
		_flash_rect.visible = false
	top_level = true
	global_position = Vector2.ZERO
	var spr: Sprite2D = fight.get("sprite")
	if spr:
		_px = absf(spr.global_scale.y)
	var arena := fight.get_parent()
	var centre: Vector2 = arena.get_node("Marker2D").global_position
	_home = centre + Vector2(300, -70)
	var start := arena.get_node_or_null("Start") as Node2D
	_floor_y = start.global_position.y if start else centre.y + 230.0
	# The background goes by: the castle slowly, the floor's rocks at running speed
	var bg := spr.get_node_or_null("CanvasLayer") if spr else null
	if bg:
		for n in ["Castle", "Rockwater", "Rockwater2"]:
			var s := bg.get_node_or_null(n) as Sprite2D
			if s:
				_scrollers.append([s, castle_scroll if n == "Castle" else 1.0])
	# His wind: a gale of cyan pushing you back
	_wind = preload("res://Scenes/LevelChunks/psychic_wind.gd").new()
	_wind.px = 1.125   # the characters' pixels
	add_child(_wind)
	# He's off in the background throwing debris: touching him doesn't hurt in this phase (only the rocks do)
	_touch = fight.get_node_or_null("Sprite2D/AttackBox") as Area2D
	if _touch:
		_touch_groups = _touch.get_groups().filter(func(g): return g == "enemyattack" or g == "hurts_super")
		for g in _touch_groups:
			_touch.remove_from_group(g)


var _touch: Area2D
var _touch_groups: Array = []
var _wind: Node2D

func _give_touch_back() -> void:
	if is_instance_valid(_touch):
		for g in _touch_groups:
			_touch.add_to_group(g)
	_touch_groups = []


var _flash_rect: CanvasItem

func stop() -> void:
	_done = true
	if is_instance_valid(_flash_rect):
		_flash_rect.visible = true
	_give_touch_back()
	if is_instance_valid(_wind):
		_wind.queue_free()
	FloweryRun.stop(get_tree())
	if _catching and _catching.is_valid():
		_catching.kill()
	for n in _live:
		if is_instance_valid(n):
			n.queue_free()
	_live.clear()


func _exit_tree() -> void:
	_give_touch_back()
	FloweryRun.stop(get_tree())


func _physics_process(delta: float) -> void:
	if _done:
		return
	if bool(fight.get("dying")):
		stop()
		return
	_t += delta
	FloweryRun.run(BossTargets.ours(get_tree()), run_speed, delta)
	# everything's going crazy: the screen never stops shaking, with big jolts now and then
	_shake_t -= delta
	if _shake_t <= 0.0:
		_shake_t = shake_every
		var jolt: bool = randf() < jolt_chance or (is_instance_valid(_wind) and _wind.get("_gust") < 0.35)
		StormFx.shake(self, shake_jolt if jolt else shake_rumble, shake_every * (2.5 if jolt else 1.4))
	# the wind shoves you back toward the wall (hard steps for gusts, never through the wall)
	# (it eases off while he's dropped back to you, so you can get your hits in)
	if is_instance_valid(_wind):
		var calm := 0.3 if _catching and _catching.is_valid() and _catching.is_running() else 1.0
		_wind.push(BossTargets.ours(get_tree()), wind_push, gust_push, delta, calm)
	_scroll(delta)
	var p := fight.get("active_player") as Node2D
	if p and is_instance_valid(p):
		fight.sprite.flip_h = true   # looking back at you
	# hovering ahead (unless he's dropping back to you)
	if not (_catching and _catching.is_valid()):
		var bob := Vector2(0, roundf(sin(_t * 2.2) * 6.0))
		fight.global_position = fight.global_position.lerp(_home + bob, minf(delta * 4.0, 1.0))
		fight.global_position.y = clampf(fight.global_position.y, _home.y - max_rise, _floor_y - 60.0)   # never up by the ceiling
		_volley_t -= delta
		if _volley_t <= 0.0 and p and is_instance_valid(p):
			_volleys += 1
			if _volleys % (catch_up_every + 1) == 0:
				_drop_back(p)
				_volley_t = catch_up_time + 0.6
			else:
				_volley(p)
				_volley_t = randf_range(volley_every.x, volley_every.y)
	_live = _live.filter(func(n): return is_instance_valid(n))


# Everything behind goes by to the left, wrapping round
func _scroll(delta: float) -> void:
	var w := get_viewport().get_visible_rect().size.x
	for s in _scrollers:
		var n: Sprite2D = s[0]
		if not is_instance_valid(n):
			continue
		n.position.x -= run_speed * float(s[1]) * delta
		var half := (n.texture.get_width() * absf(n.scale.x)) * 0.5 if n.texture else 200.0
		if n.position.x < -half:
			n.position.x += w + half * 2.0


# --- He drops back to you ---

func _drop_back(p: Node2D) -> void:
	var box := fight.get_node_or_null("Sprite2D/HitBox/CollisionShape2D") as Node2D
	_catching = FloweryRun.catch_up(fight, fight, _home, p, catch_up_time, catch_up_gap, 0.85, box, catch_up_hitbox)


# --- A volley: afterimages split off him, each grabs a rock, then throws it ---

func _volley(p: Node2D) -> void:
	var low_health: bool = float(fight.health) < float(fight.max_health) * 0.5
	var count := afterimages.y if low_health else randi_range(afterimages.x, afterimages.y)
	var spots := [Vector2(-170, -40), Vector2(-60, -150), Vector2(110, -110), Vector2(-230, -170)]
	spots.shuffle()
	StormFx.shake(self, 2.0, 0.15)
	for i in count:
		_afterimage(spots[i], i * 0.18, randf() < low_chance)
	_wind_up((count - 1) * 0.18 + 0.12 + hold_time)


# He winds up like his phase 1 throw while the afterimages hold their rocks, and lets go as they throw
func _wind_up(hold: float) -> void:
	var anim := fight.get("anim") as AnimationPlayer
	if anim == null or not anim.has_animation("Attack1"):
		return
	anim.play("Attack1")
	await get_tree().create_timer(anim.get_animation("Attack1").length, false).timeout
	if _done or not is_instance_valid(fight) or bool(fight.get("dying")):
		return
	anim.play("Attack1to")
	await (Engine.get_main_loop() as SceneTree).create_timer(maxf(hold - 0.13, 0.1), false).timeout
	if _done or not is_instance_valid(fight) or bool(fight.get("dying")):
		return
	anim.play("Attack1end")
	await (Engine.get_main_loop() as SceneTree).create_timer(anim.get_animation("Attack1end").length, false).timeout
	if _done or not is_instance_valid(fight) or bool(fight.get("dying")):
		return
	if anim.current_animation in ["Attack1end", ""]:
		anim.play("Idle")


func _afterimage(offset: Vector2, delay: float, low: bool) -> void:
	if delay > 0.0:
		await (Engine.get_main_loop() as SceneTree).create_timer(delay, false).timeout
	if _done or not is_instance_valid(fight):
		return
	var src: Sprite2D = fight.sprite
	var a := Sprite2D.new()
	a.texture = src.texture
	a.hframes = src.hframes
	a.vframes = src.vframes
	a.frame = src.frame
	a.flip_h = src.flip_h
	a.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	a.modulate = Color(PSY, 0.7)   # a flat copy of him, no shading
	a.z_index = src.z_index
	add_child(a)
	_live.append(a)
	a.scale = src.global_scale
	var at := src.global_position + offset * _px / 1.25
	a.global_position = src.global_position
	# splits off him in a few hard steps
	for k in 3:
		a.global_position = _snap(src.global_position.lerp(at, (k + 1) / 3.0))
		a.visible = k != 1
		await (Engine.get_main_loop() as SceneTree).create_timer(0.04, false).timeout
		if not is_instance_valid(a):
			return
	a.visible = true
	# picks up a rock: it shakes over his hand while he holds it (the warning)
	var rock := _rock(a.global_position + Vector2(0, -26) * _px)
	# a dotted line from the rock to where it'll go (you, or the floor in front of you for a low one)
	preload("res://Scripts/Effects/danger_fx.gd").aim_line(self, rock, func() -> Vector2:
		var pl := fight.get("active_player") as Node2D if is_instance_valid(fight) else null
		var to: Vector2 = pl.global_position + Vector2(0, -20) if pl and is_instance_valid(pl) else rock.global_position + Vector2(-600, 200)
		return Vector2(to.x + 260.0, _floor_y - 14.0 * _px) if low else to, hold_time, 1.125)
	var held := 0.0
	while held < hold_time:
		await (Engine.get_main_loop() as SceneTree).physics_frame
		if not is_instance_valid(a) or not is_instance_valid(rock) or _done:
			return
		held += get_physics_process_delta_time()
		rock.global_position = _snap(a.global_position + Vector2(randi_range(-1, 1), -26 + randi_range(-1, 1)) * _px)
		a.frame = src.frame   # winding up with him
		a.visible = int(held * 20.0) % 4 != 0   # flickers: it's not really him
	# throws it
	var p := fight.get("active_player") as Node2D
	var target: Vector2 = p.global_position + Vector2(0, -20) if p and is_instance_valid(p) else a.global_position + Vector2(-600, 200)
	if low:
		target = Vector2(target.x + 260.0, _floor_y - 14.0 * _px)   # lands in front of you and rolls at you
	_throw(rock, target, low)
	# and fades out in steps
	for k in 3:
		await (Engine.get_main_loop() as SceneTree).create_timer(0.06, false).timeout
		if not is_instance_valid(a):
			return
		a.modulate.a = 0.7 - 0.22 * (k + 1)
	if is_instance_valid(a):   # (may be gone already)
		a.queue_free()


func _rock(at: Vector2) -> Area2D:
	var hit := Area2D.new()
	hit.add_to_group("enemyattack")
	hit.add_to_group("hurts_super")   # Silver's power gets through Super forms too
	hit.monitoring = false
	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 5.0 * _px * rock_size
	shape.shape = c
	shape.disabled = true             # can't hurt you till it's thrown
	hit.add_child(shape)
	var s := Sprite2D.new()
	s.texture = ROCKS
	s.hframes = 4
	s.frame = randi() % 4
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.scale = Vector2.ONE * _px   # (finer art: not blown up)
	s.material = _crt
	hit.add_child(s)
	hit.z_index = 6
	hit.set_meta("psychic_ok", true)   # Silver can grab it and throw it back
	hit.add_to_group("psychic_ok")
	add_child(hit)
	hit.global_position = _snap(at)
	_live.append(hit)
	return hit


func _throw(rock: Area2D, target: Vector2, low: bool) -> void:
	if not is_instance_valid(rock):
		return
	(rock.get_child(0) as CollisionShape2D).disabled = false
	var s := rock.get_child(1) as Sprite2D
	var from := rock.global_position
	var dir := (target - from).normalized()
	var life := 0.0
	var spin := 0.0
	var landed := false
	while is_instance_valid(rock) and not _done and life < 4.0:
		await (Engine.get_main_loop() as SceneTree).physics_frame
		if not is_instance_valid(rock) or rock.has_meta("psychic"):
			return   # (Silver has it now)
		var d := get_physics_process_delta_time()
		life += d
		if low and not landed and rock.global_position.y >= target.y:
			landed = true   # hits the floor and rolls along it at you
			rock.global_position.y = target.y
			dir = Vector2.LEFT
			StormFx.shake(self, 2.0, 0.1)
		var speed := rock_speed + (run_speed if landed else 0.0)
		rock.global_position += dir * speed * d
		preload("res://Scripts/Effects/danger_fx.gd").in_flight(rock, s, life, 1.125)   # flickers red, a trail behind it
		# tumbles: quarter turns only
		spin += d * 14.0
		s.rotation = floorf(spin) * PI * 0.5
		if rock.global_position.x < -4000.0 or rock.global_position.y > _floor_y + 400.0:
			break
		if rock.global_position.distance_to(from) > 3000.0:
			break
	if is_instance_valid(rock):
		rock.queue_free()


func _snap(at: Vector2) -> Vector2:
	return (at / _px).round() * _px
