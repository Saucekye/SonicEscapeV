extends Node
# Super Sonic's insta shield is a counter: he flickers out like instant transmission, pops back in
# right by the nearest enemy or boss projectile, and picks the enemy up and carries it over his head
# (press trick again to throw it, like Silver), or smacks the projectile back at whoever shot it.
# Nothing near: the normal insta shield.

const PSY := preload("res://Scripts/Characters/Components/psychokinesis.gd")
const SUPER_FX := preload("res://Scripts/Characters/super_fx.gd")
const TELEPORT_SFX := preload("res://Sounds/BossSFX/Goku Black & Caine/teleport).MP3")

const COUNTER_RANGE := 650.0      # how far away he'll counter something
const VANISH_TIME := 0.16         # how long he's gone before he pops back in
const APPEAR_GAP := 75.0          # how far from the target he pops in
const LIFT_TIME := 0.12           # how long the lift up over his head takes
const LIFT_HEIGHT := 95.0         # how high over him he carries it
const CARRY_BOB := 6.0            # it bobs a little while he carries it
const THROW_SPEED := 2100.0
const THROW_RANGE := 1000.0       # how far a thrown enemy looks for something to hit
const REFLECT_SPEED := 2400.0     # how fast a smacked projectile goes back
const HOP := -550.0               # the little hop he gets after

var player: CharacterBody2D
var target: Node2D
var is_ball := false
var carrying := false
var _lifting := false
var _t := 0.0
var _away := Vector2.RIGHT


# Is he carrying an enemy right now?
static func carrying_for(p: Node) -> Node:
	for c in p.get_children():
		if c.get_script() == load("res://Scripts/Characters/super_counter.gd") and (c.carrying or c._lifting):
			return c
	return null


# Starts a counter if there's something to counter. True if it did
static func try(p: CharacterBody2D) -> bool:
	if p.get_meta("counter_throw_frame", -1) == Engine.get_physics_frames():
		return true   # that trick press just threw one
	var held := carrying_for(p)
	if held:
		held.throw()   # carrying one: trick throws it
		return true
	var t := _find(p)
	if t == null:
		return false
	var c := new()
	c.player = p
	c.target = t
	c.is_ball = _ball(t)
	p.add_child(c)
	return true


static func _find(p: CharacterBody2D) -> Node2D:
	var best: Node2D = null
	var best_d := COUNTER_RANGE
	for e in p.get_tree().get_nodes_in_group("EnemyProjectile"):
		if _ball(e) and not e.has_meta("psychic") and _alive(e):
			var d := p.global_position.distance_to(e.global_position)
			if d < best_d and _on_screen(p, e.global_position):
				best_d = d
				best = e
	if best:
		return best   # a projectile coming at him first
	for e in p.get_tree().get_nodes_in_group("Enemy"):
		if _grabbable(e) and _alive(e) and not e.has_meta("psychic"):
			var d := p.global_position.distance_to(e.global_position)
			if d < best_d and _on_screen(p, e.global_position):
				best_d = d
				best = e
	return best


func _ready() -> void:
	_run()


func _run() -> void:
	var spr: Sprite2D = player.get_node("Sprite2D")
	var from := player.global_position
	# freeze what he's after
	_hold(target)
	# out: a gold afterimage where he was, a flicker, gone
	player.set_physics_process(false)
	player.motion = Vector2.ZERO
	player.velocity = Vector2.ZERO
	if player.has_method("_afterimage"):
		player._afterimage(Color(1.0, 0.9, 0.4, 0.7))
	SUPER_FX.vfx("spark", spr.global_position, player.get_parent(), 1.4)
	_sfx()
	var tw := create_tween()
	tw.tween_property(spr, "modulate:a", 0.0, 0.05)
	await get_tree().create_timer(VANISH_TIME).timeout
	if not is_instance_valid(player):
		return queue_free()
	if not is_instance_valid(target):
		return _done(spr)
	# in: on the far side of it, facing it
	var side := -signf(from.x - target.global_position.x)
	if side == 0.0:
		side = 1.0
	player.global_position = target.global_position + Vector2(side * APPEAR_GAP, -10.0) - (spr.global_position - player.global_position) * Vector2(0, 1)
	spr.flip_h = side > 0.0   # facing back at it
	spr.rotation = 0.0
	_sfx()
	var tw2 := create_tween()
	tw2.tween_property(spr, "modulate:a", 1.0, 0.03)
	tw2.tween_property(spr, "modulate:a", 0.3, 0.03)
	tw2.tween_property(spr, "modulate:a", 1.0, 0.03)
	if player.has_method("_afterimage"):
		player._afterimage(Color(1.0, 0.9, 0.4, 0.7))
	var at := target.global_position
	var away := Vector2(-side, 0)   # the way he sends it: back where he came from
	if is_ball:
		_reflect(at, away)
		_done(spr)
	else:
		_lift(spr, away)


# an enemy: up over his head, and he carries it till trick is pressed again
func _lift(spr: Sprite2D, away: Vector2) -> void:
	SUPER_FX.vfx("scratch", target.global_position, player.get_parent(), 1.6, away.angle() - PI / 4.0)
	_away = away
	_lifting = true
	_release(spr)
	var tw := target.create_tween()
	tw.tween_property(target, "global_position", _carry_spot(), LIFT_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished
	_lifting = false
	carrying = is_instance_valid(target)
	if not carrying:
		queue_free()


func _carry_spot() -> Vector2:
	var spr: Sprite2D = player.get_node("Sprite2D")
	return spr.global_position + Vector2(0, -LIFT_HEIGHT + sin(_t * 6.0) * CARRY_BOB)


func _physics_process(delta: float) -> void:
	if not carrying:
		return
	_t += delta
	if not is_instance_valid(target) or not is_instance_valid(player) or player.is_player_dead:
		if is_instance_valid(target):
			PSY.THROWN.pop(target)
		queue_free()
		return
	target.global_position = _carry_spot()
	target.rotation = 0.0
	PSY.THROWN.hurt_anim(target)
	# trick throws it, on the ground or in the air
	if player.inp_just_pressed("trick"):
		throw()


# THROW: at the nearest enemy or boss the way he's facing, or straight ahead
func throw() -> void:
	if not carrying or not is_instance_valid(target):
		return
	carrying = false
	player.set_meta("counter_throw_frame", Engine.get_physics_frames())
	var spr: Sprite2D = player.get_node("Sprite2D")
	var facing := Vector2(-1 if spr.flip_h else 1, 0)
	var hit := _nearest_enemy(target.global_position, target, facing)
	var dir := facing
	if hit:
		dir = (_aim(hit) - target.global_position).normalized()
	SUPER_FX.vfx("spark", target.global_position, player.get_parent(), 1.8)
	GlobalSignals.emit_signal("camerashake")
	if player.has_method("_afterimage"):
		player._afterimage(Color(1.0, 0.9, 0.4, 0.6))
	_throw(target, hit, dir, THROW_SPEED)
	queue_free()


# a boss projectile: smacked straight back at the boss
func _reflect(at: Vector2, away: Vector2) -> void:
	SUPER_FX.vfx("spark", at, player.get_parent(), 2.4)
	SUPER_FX.vfx("scratch", at, player.get_parent(), 1.8, away.angle() - PI / 4.0)
	GlobalSignals.emit_signal("camerashake")
	var boss := _nearest_boss(at)
	var dir := away
	if boss:
		dir = (_aim(boss) - at).normalized()
	_throw(target, boss, dir, REFLECT_SPEED)


func _throw(e: Node2D, at: Node2D, dir: Vector2, speed: float) -> void:
	var t = PSY.THROWN.new()
	t.enemy = e
	t.target = at
	t.heading = dir
	t.speed = speed
	t.turn = 14.0
	t.life = 1.2
	t.aim = _aim
	player.get_parent().add_child(t)


func _done(spr: Sprite2D) -> void:
	_release(spr)
	queue_free()


# he's back: moving again with a little hop
func _release(spr: Sprite2D) -> void:
	if is_instance_valid(spr):
		spr.modulate.a = 1.0
	if is_instance_valid(player):
		player.set_physics_process(true)
		player.motion = Vector2(0, HOP)
		player.insta_used = false   # landed it, so you get another


# frozen and harmless, the same as Silver's psychokinesis grab
func _hold(e: Node2D) -> void:
	e.set_physics_process(false)
	if is_ball:
		e.set_process(false)
		var timer := e.get_node_or_null("Timer") as Timer
		if timer:
			timer.stop()
		e.remove_from_group("EnemyProjectile")
	else:
		e.collision_layer = 0
		e.collision_mask = 0
	for a in e.find_children("*", "Area2D", true, false):
		a.set_deferred("monitoring", false)
		a.set_deferred("monitorable", false)
	e.modulate = Color(1.0, 0.92, 0.55)
	e.z_index = 6
	e.set_meta("psychic", true)
	e.rotation = 0.0
	PSY.THROWN.hurt_anim(e)


func _sfx() -> void:
	var s := AudioStreamPlayer2D.new()
	s.stream = TELEPORT_SFX
	s.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	player.get_parent().add_child(s)
	s.global_position = player.global_position
	s.finished.connect(s.queue_free)
	s.play()


func _nearest_enemy(from: Vector2, skip: Node, facing := Vector2.ZERO) -> Node2D:
	var best: Node2D = _nearest_boss(from)
	var best_d := from.distance_to(_aim(best)) if best else THROW_RANGE
	if best and facing != Vector2.ZERO and (_aim(best) - from).dot(facing) < 0.0:
		best = null   # behind him
		best_d = THROW_RANGE
	for e in get_tree().get_nodes_in_group("Enemy"):
		if e == skip or not _grabbable(e) or not _alive(e) or e.has_meta("psychic"):
			continue
		if facing != Vector2.ZERO and (e.global_position - from).dot(facing) < 0.0:
			continue   # only the way he's facing
		var d := from.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _nearest_boss(from: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d := INF
	if get_tree().current_scene == null:
		return null
	for n in get_tree().current_scene.find_children("*", "", true, false):
		if n is Node2D and "health" in n and "max_health" in n and _alive(n):
			var d := from.distance_to(_aim(n))
			if d < best_d:
				best_d = d
				best = n
	return best


static func _aim(n: Node2D) -> Vector2:
	if not is_instance_valid(n):
		return Vector2.ZERO
	if not ("health" in n and "max_health" in n):
		return n.global_position
	for a in n.find_children("*", "Area2D", true, false):
		var nm := String(a.name).to_lower()
		if "hit" in nm or "hurt" in nm:
			return a.global_position
	return n.global_position


static func _ball(n) -> bool:
	return n is Node2D and not (n is CharacterBody2D) and n.is_in_group("EnemyProjectile") \
			and n.get_node_or_null("Attackbox") is Area2D and "heading" in n


static func _grabbable(e) -> bool:
	if not (e is CharacterBody2D) or not e.has_method("dead") or e.get("dying") == null:
		return false
	if "/Boss/" in e.scene_file_path:
		return false
	var n: Node = e
	while n:
		if ("health" in n and "max_health" in n) or n.is_in_group("Boss"):
			return false
		n = n.get_parent()
	return true


static func _alive(n) -> bool:
	if n == null or not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion():
		return false
	if n.get("dying") == true or n.get("hurt") == true:
		return false
	if "health" in n and float(n.health) <= 0.0:
		return false
	return true


static func _on_screen(p: Node2D, at: Vector2) -> bool:
	var cam: Camera2D = p.get_viewport().get_camera_2d()
	if cam == null:
		return true
	var size: Vector2 = cam.get_viewport_rect().size / cam.zoom
	return Rect2(cam.get_screen_center_position() - size * 0.5, size).has_point(at)
