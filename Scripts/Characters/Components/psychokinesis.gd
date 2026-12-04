extends Components_Action
# Silver's psychokinesis (the airspin button)
# First press grabs the nearest enemy, like the homing attack picks its target. It's stunned and floats
# round him. Next press throws it at the nearest other enemy (or boss), homing in. Nothing to grab: a swipe.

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

var held: CharacterBody2D              # the enemy floating round him
var _orbit := 0.0
var _line: Line2D


func _ready() -> void:
	super._ready()
	_line = Line2D.new()
	_line.width = 2.0
	_line.default_color = line_colour
	_line.top_level = true
	_line.z_index = 99
	_line.points = [Vector2.ZERO, Vector2.ZERO]
	_line.visible = false
	get_tree().current_scene.add_child.call_deferred(_line)


func _exit_tree() -> void:
	if is_instance_valid(_line):
		_line.queue_free()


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
	# Hit, dead or gone: let go (it blows up)
	if _holding() and (player.is_player_dead or player.get("hurt_anim") == true):
		THROWN.pop(held)
		held = null
	if _holding():
		_orbit += orbit_speed * delta
		var at: Vector2 = player.global_position + Vector2(cos(_orbit), sin(_orbit) * 0.55) * orbit_radius + Vector2(0, -20)
		held.global_position = held.global_position.lerp(at, clampf(pull_speed * delta, 0.0, 1.0))
		THROWN.hurt_anim(held)
	_show_line()


# The line to what the next press would grab or hit, like the homing attack's
func _show_line() -> void:
	if not is_instance_valid(_line):
		return
	_line.visible = false
	if not player.is_player or not player.visible:
		return
	var from: Vector2 = held.global_position if _holding() else player.global_position
	var t := _closest(from, throw_range if _holding() else grab_range, held, not _holding())
	if t:
		_line.visible = true
		_line.points = [from, _aim(t)]


func _holding() -> bool:
	return held != null and is_instance_valid(held) and held.is_inside_tree()


# GRAB: stunned, harmless, floating
func _grab(e: CharacterBody2D) -> void:
	held = e
	_orbit = (e.global_position - player.global_position).angle()
	e.set_physics_process(false)          # no moving or hurting anyone
	e.collision_layer = 0
	e.collision_mask = 0
	for a in e.find_children("*", "Area2D", true, false):
		a.set_deferred("monitoring", false)
		a.set_deferred("monitorable", false)
	e.modulate = glow
	e.z_index = 6
	e.set_meta("psychic", true)
	THROWN.hurt_anim(e)
	_pose()


# THROW: homes in on the nearest other enemy or boss
func _throw() -> void:
	var e := held
	held = null
	var target := _closest(e.global_position, throw_range, e, false)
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
	await get_tree().create_timer(0.25).timeout
	player.dashed = false
	player.falling = false
	player.swipe = false
	player.fall_gravity = player.default


# His psychic pose, and a little hang in the air
func _pose() -> void:
	player.dashed = true
	player.flying = false
	player.ball = false
	player.crouch = false
	player.ap.play("swipe")
	if not player.is_on_floor():
		player.motion.y = minf(player.motion.y, -250.0)
	player.spinaudio()
	await get_tree().create_timer(0.25).timeout
	player.dashed = false
	player.fall_gravity = player.default


# The nearest enemy (or boss, when throwing) from here: on screen, in reach,
# and for grabbing nothing solid in the way, the same as the homing attack
func _closest(from: Vector2, reach: float, skip: Node, need_clear: bool) -> Node2D:
	var best: Node2D = null
	var best_d := reach
	for e in get_tree().get_nodes_in_group("Enemy"):
		if e == skip or not _grabbable(e) or not _alive(e) or e.has_meta("psychic"):
			continue
		var d := from.distance_to(e.global_position)
		if d < best_d and _on_screen(e.global_position) and (not need_clear or _clear_path(e)):
			best_d = d
			best = e
	if not need_clear:   # a thrown enemy can hit bosses too
		for b in _bosses():
			if _alive(b):
				var d := from.distance_to(_aim(b))
				if d < best_d:
					best_d = d
					best = b
	return best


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
	var enemy: CharacterBody2D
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
