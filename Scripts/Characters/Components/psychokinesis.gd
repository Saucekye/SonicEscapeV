extends Components_Action
# Silver's psychokinesis (the airspin button)
# First press grabs the nearest enemy, like the homing attack picks its target. It's stunned and floats
# round him. Next press throws it at the nearest other enemy (or boss), homing in. Nothing to grab: a swipe.
# Enemies he defeats are caught too, so he can hold a few and throw them one after another
# (not the ones a thrown enemy knocks out, those blow up).
# Bosses' energy balls (Goku Black's, Super Silver's) can be grabbed and thrown back too, and their other
# small projectiles marked "psychic_ok" (Super Silver's rocks, Super Metal's fireballs).

@export var grab_range := 500.0        ## how far he can grab, like the homing attack's reach
@export var throw_range := 900.0       ## how far a thrown enemy looks for something to hit
@export var pull_speed := 14.0         ## how fast a grabbed enemy is pulled in to him
@export var orbit_radius := 70.0       ## how far out it floats round him
@export var orbit_speed := 5.0         ## turns a second, roughly
@export var throw_speed := 1700.0
@export var throw_turn := 12.0         ## how hard a thrown enemy steers at its target
@export var throw_time := 1.2          ## seconds before a thrown enemy that hit nothing blows up
@export var glow := Color(0.55, 1.0, 0.95)   ## the psychic tint on whatever he's holding
@export var line_colour := Color(0.55, 1.0, 0.95, 0.6)
@export var catch_defeated := true     ## enemies he defeats get caught instead of blowing up
@export var max_held := 5              ## how many he can hold at once
@export var catch_range := 750.0       ## how far away a defeated enemy can be caught from

const SWIPE_TIME := 0.3   # how long the swipe shows for

var held: Array[Node2D] = []  # the enemies floating round him (first one is thrown first)
var _orbit := 0.0
var _line: Line2D


func _ready() -> void:
	super._ready()
	add_to_group("psychic_catcher")
	_line = Line2D.new()
	_line.width = 2.0
	_line.default_color = line_colour
	_line.top_level = true
	_line.z_index = 99
	_line.points = [Vector2.ZERO, Vector2.ZERO]
	_line.visible = false
	get_tree().current_scene.add_child.call_deferred(_line)
	if keep_between_floors:
		_bring_held()


func _exit_tree() -> void:
	if is_instance_valid(_line):
		_line.queue_free()
	_keep_held()


# What he's holding comes with him to the next floor, rest area and boss fight (enemies, not boss shots)
@export var keep_between_floors := true

func _who() -> String:
	return str(player.get_meta("character_id", player.get("character_id"))) if player else ""

func _keep_held() -> void:
	if not keep_between_floors or player == null or not player.is_player or Net.online:
		return
	var paths: Array = []
	for e in held:
		if is_instance_valid(e) and not _is_ball(e) and not (e is Area2D) and e.scene_file_path != "":
			paths.append(e.scene_file_path)
	if paths.is_empty():
		Test.psychic_carry.erase(_who())
	else:
		Test.psychic_carry[_who()] = paths

func _bring_held() -> void:
	await get_tree().create_timer(0.6, false).timeout   # the floor's set up first
	if not is_inside_tree() or player == null or not player.is_player or Net.online:
		return
	var paths: Array = Test.psychic_carry.get(_who(), [])
	Test.psychic_carry.erase(_who())
	for path in paths:
		if held.size() >= max_held or not ResourceLoader.exists(path):
			continue
		var e = (load(path) as PackedScene).instantiate()
		if not (e is Node2D):
			e.free()
			continue
		(Engine.get_main_loop() as SceneTree).current_scene.add_child(e)
		e.global_position = player.global_position + Vector2(orbit_radius, 0).rotated(randf() * TAU)
		e.set_meta("hit_by", player)
		_grab(e, false)


func action() -> void:
	if not (player.inp_just_pressed("airspin") and not player.inp_pressed("ui_down") and not player.dashed and not player.swipe):
		return
	if _holding():
		_throw()
	else:
		var e := _closest(player.global_position, grab_range, null, true)
		if e:
			_grab(e)
		else:
			_swipe()


func _physics_process(delta: float) -> void:
	if player == null:
		return
	held = held.filter(func(e): return is_instance_valid(e) and e.is_inside_tree())
	# Hit, dead or gone: let go (they blow up)
	if _holding() and (player.is_player_dead or player.get("hurt_anim") == true):
		for e in held:
			THROWN.pop(e)
		held.clear()
	if _holding():
		_orbit += orbit_speed * delta
		# Spread evenly round him, a little further out the more he holds
		var r := orbit_radius + 8.0 * (held.size() - 1)
		for i in held.size():
			var a := _orbit + TAU * i / held.size()
			var at: Vector2 = player.global_position + Vector2(cos(a), sin(a) * 0.55) * r + Vector2(0, -20)
			held[i].global_position = held[i].global_position.lerp(at, clampf(pull_speed * delta, 0.0, 1.0))
			THROWN.hurt_anim(held[i])
	_show_line()


# The line to what the next press would grab or hit, like the homing attack's
func _show_line() -> void:
	if not is_instance_valid(_line):
		return
	_line.visible = false
	if not player.is_player or not player.visible:
		return
	var next: Node = held[0] if _holding() else null
	var from: Vector2 = next.global_position if next else player.global_position
	var t := _closest(from, throw_range if next else grab_range, next, not next)
	if t:
		_line.visible = true
		_line.points = [from, _aim(t)]


func _holding() -> bool:
	return not held.is_empty() and is_instance_valid(held[0]) and held[0].is_inside_tree()


# An enemy's about to blow up: is it one of Silver's to catch? (enemies ask from their death())
static func catch(e) -> bool:
	if e == null or not is_instance_valid(e) or e.has_meta("psychic_pop") or Net.applying_remote:
		return false
	for c in e.get_tree().get_nodes_in_group("psychic_catcher"):
		if c.has_method("_catch") and c._catch(e):
			return true
	return false


func _catch(e) -> bool:
	if e in held:
		return true   # still floating round him
	if not catch_defeated or player == null or not player.is_player or player.is_player_dead:
		return false
	if held.size() >= max_held or not _grabbable(e) or e.has_meta("psychic"):
		return false
	if e.get_meta("hit_by", null) != player:
		return false
	if player.global_position.distance_to(e.global_position) > catch_range:
		return false
	Net.obj_gone(e, "enemy")   # online: gone for the others now (only he sees it floating)
	_grab(e, false)
	return true


# GRAB: stunned, harmless, floating
func _grab(e: Node2D, pose := true) -> void:
	if held.is_empty():
		_orbit = (e.global_position - player.global_position).angle()
	held.append(e)
	e.set_physics_process(false)          # no moving or hurting anyone
	if _is_ball(e):
		e.set_process(false)              # balls move in _process
		var timer := e.get_node_or_null("Timer") as Timer
		if timer:
			timer.stop()                  # doesn't fade away while he holds it
		e.remove_from_group("EnemyProjectile")   # the boss clearing its balls doesn't take this one
		if e is Area2D:   # a boss's small projectile: it can't hurt anyone while he holds it
			e.remove_from_group("enemyattack")
			e.remove_from_group("hurts_super")
			e.remove_from_group("psychic_ok")
			e.set_deferred("monitorable", false)
			e.set_deferred("monitoring", false)
	else:
		e.collision_layer = 0
		e.collision_mask = 0
	for a in e.find_children("*", "Area2D", true, false):
		a.set_deferred("monitoring", false)
		a.set_deferred("monitorable", false)
	e.modulate = glow
	e.z_index = 6
	e.set_meta("psychic", true)
	e.rotation = 0.0
	THROWN.hurt_anim(e)
	if pose:
		_pose()


# THROW: homes in on the nearest other enemy or boss
func _throw() -> void:
	var e: Node2D = held.pop_front()
	var target := _closest(e.global_position, throw_range, e, false, _aimed_at())
	var dir := Vector2(-1 if player.sprite.flip_h else 1, 0)
	if target:
		dir = (_aim(target) - e.global_position).normalized()
	var t := THROWN.new()
	t.enemy = e
	t.target = target
	t.heading = dir
	t.speed = throw_speed
	t.turn = throw_turn
	t.life = throw_time
	t.aim = _aim
	player.get_parent().add_child(t)
	_pose()
	shake_a_little()


# Nothing to grab: a quick psychic swipe, so the button always does something
func _swipe() -> void:
	player.swipe = true
	player.dashed = true
	player.flying = false
	player.ball = false
	player.crouch = false
	player.ap.play("swipe")
	shake_a_little()
	await (Engine.get_main_loop() as SceneTree).create_timer(0.25).timeout
	player.dashed = false
	player.falling = false
	player.swipe = false
	player.fall_gravity = player.default


# His psychic pose (the swipe, held so nothing else takes over), and a little hang in the air
func _pose() -> void:
	var on_rail: bool = player.grinding
	player.swipe = true
	player.dashed = true
	player.flying = false
	player.ball = false
	player.crouch = false
	player.ap.stop()
	player.ap.play("swipe")
	if not player.is_on_floor() and not on_rail:
		player.motion.y = minf(player.motion.y, -250.0)
	player.spinaudio()
	await (Engine.get_main_loop() as SceneTree).create_timer(SWIPE_TIME).timeout
	player.swipe = false
	player.dashed = false
	player.fall_gravity = player.default
	if player.grinding:
		player.ap.play(player.grind_anim() if player.has_method("grind_anim") else "skid")   # back to grinding


# The nearest enemy (or boss, when throwing) from here: on screen, in reach,
# and for grabbing nothing solid in the way, the same as the homing attack
func _closest(from: Vector2, reach: float, skip: Node, need_clear: bool, taken: Array = []) -> Node2D:
	var best: Node2D = null
	var best_rank := INF
	for e in get_tree().get_nodes_in_group("Enemy"):
		if e == skip or not _grabbable(e) or not _alive(e) or e.has_meta("psychic"):
			continue
		var d := from.distance_to(e.global_position)
		var rank := d + (10000.0 if e in taken else 0.0)   # one already on its way: something else first
		if d < reach and rank < best_rank and _on_screen(e.global_position) and (not need_clear or _clear_path(e)):
			best_rank = rank
			best = e
	if need_clear:   # grabbing: a boss's ball, if it's nearer
		for b in get_tree().get_nodes_in_group("EnemyProjectile") + get_tree().get_nodes_in_group("psychic_ok"):
			if _is_ball(b) and not b.has_meta("psychic") and _alive(b):
				var d := from.distance_to(b.global_position)
				if d < reach and d < best_rank and _on_screen(b.global_position):
					best_rank = d
					best = b
	if not need_clear:   # a thrown enemy can hit bosses too
		for b in _bosses():
			if _alive(b):
				var d := from.distance_to(_aim(b))
				if d < reach and d < best_rank:
					best_rank = d
					best = b
	return best


# What his thrown enemies are already flying at
func _aimed_at() -> Array:
	var out := []
	for t in player.get_parent().get_children():
		if t is THROWN and not t._done and is_instance_valid(t.target):
			out.append(t.target)
	return out


# A boss's energy ball (Goku Black's, Super Silver's): moves itself, hurts with its Attackbox
func _is_ball(n) -> bool:
	if n is Area2D and n.has_meta("psychic_ok"):
		return true   # a boss's small projectile (the boss lets go of it once he has it)
	return n is Node2D and not (n is CharacterBody2D) and n.is_in_group("EnemyProjectile") \
			and n.get_node_or_null("Attackbox") is Area2D and "heading" in n


# Only regular enemies: never a boss, or any part of one
func _grabbable(e) -> bool:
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


func _alive(n) -> bool:   # untyped, so something just freed can't crash it
	if n == null or not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion():
		return false
	if n.get("dying") == true or n.get("hurt") == true:
		return false
	if "health" in n and float(n.health) <= 0.0:
		return false
	return true


func _on_screen(at: Vector2) -> bool:
	var cam: Camera2D = player.get_viewport().get_camera_2d()
	var coop = player.get_parent().get("coop") if player.get_parent() else null
	if coop and coop.get("p2") == player and coop.get("_cam2"):
		cam = coop._cam2
	if cam == null:
		return true
	var size: Vector2 = cam.get_viewport_rect().size / cam.zoom
	return Rect2(cam.get_screen_center_position() - size * 0.5, size).has_point(at)


func _clear_path(e: Node2D) -> bool:
	var q := PhysicsRayQueryParameters2D.create(player.global_position, e.global_position)
	q.collision_mask = player.collision_mask | player.wall_cast.collision_mask
	q.exclude = [player.get_rid(), e.get_rid()]
	q.collide_with_areas = false
	return player.get_world_2d().direct_space_state.intersect_ray(q).is_empty()


# Every boss on the floor: anything with health and max health
var _boss_list := []
func _bosses() -> Array:
	_boss_list = _boss_list.filter(func(b): return is_instance_valid(b))
	if _boss_list.is_empty() and get_tree().current_scene:
		for n in get_tree().current_scene.find_children("*", "", true, false):
			if "health" in n and "max_health" in n:
				_boss_list.append(n)
	return _boss_list


# Where to aim: a boss's hitbox, or the enemy itself
func _aim(n: Node2D) -> Vector2:
	if not is_instance_valid(n):
		return Vector2.ZERO
	if not ("health" in n and "max_health" in n):
		return n.global_position
	for a in n.find_children("*", "Area2D", true, false):
		var nm := String(a.name).to_lower()
		if "hit" in nm or "hurt" in nm:
			return a.global_position
	return n.global_position


# A THROWN ENEMY: flies at its target like a homing attack, and takes it out
class THROWN extends Node2D:
	var enemy: Node2D
	var target: Node2D
	var heading := Vector2.RIGHT
	var speed := 1700.0
	var turn := 12.0
	var life := 1.2
	var aim: Callable
	var _t := 0.0
	var _done := false

	func _ready() -> void:
		# Hits like an attack, so enemies and bosses take it
		var hit := Area2D.new()
		hit.add_to_group("Playerattack")
		hit.collision_layer = 0xFF
		hit.collision_mask = 0xFF
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 22.0
		shape.shape = circle
		hit.add_child(shape)
		add_child(hit)
		hit.area_entered.connect(_on_hit)
		if is_instance_valid(enemy):
			global_position = enemy.global_position

	func _physics_process(delta: float) -> void:
		if _done:
			return
		_t += delta
		if not is_instance_valid(enemy) or _t > life:
			_finish()
			return
		if is_instance_valid(target) and target.is_inside_tree():
			var off: Vector2 = aim.call(target) - global_position
			if off.length() < 30.0:
				_finish()   # landed
				return
			var to := off.normalized()
			heading = to if off.length() < speed * 0.25 else heading.lerp(to, clampf(turn * delta, 0.0, 1.0)).normalized()
		global_position += heading * speed * delta
		enemy.global_position = global_position
		enemy.rotation += 20.0 * delta   # tumbling
		hurt_anim(enemy)

	func _on_hit(area: Area2D) -> void:
		if _done:
			return
		var by := area.get_parent()
		if by == enemy:
			return
		if area.is_in_group("Enemy") or (by and "health" in by and "max_health" in by) or (is_instance_valid(target) and (by == target or area == target)):
			_finish.call_deferred()

	# Keeps the enemy in its hurt animation (it's short, so it's played again whenever it ends)
	static func hurt_anim(e) -> void:
		if e == null or not is_instance_valid(e):
			return
		var ap := e.get_node_or_null("Sprite2D/AnimationPlayer") as AnimationPlayer
		if ap == null:
			for n in e.find_children("*", "AnimationPlayer", true, false):
				ap = n
				break
		if ap and ap.has_animation("hurt") and not (ap.is_playing() and ap.current_animation == "hurt"):
			ap.play("hurt")

	# Blow it up where it is
	static func pop(e) -> void:
		if e == null or not is_instance_valid(e):
			return
		e.modulate = Color.WHITE
		e.set_meta("psychic_pop", true)   # not caught again
		if e.has_method("death"):
			e.death()
		else:
			e.queue_free()

	func _finish() -> void:
		if _done:
			return
		_done = true
		if is_instance_valid(enemy):
			enemy.rotation = 0.0
			GlobalSignals.emit_signal("camerashake")
			pop(enemy)
		get_tree().create_timer(0.1, false).timeout.connect(queue_free)   # the hit gets felt first
