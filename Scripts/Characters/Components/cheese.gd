extends Node2D
# Cheese: Cream's chao, homing in on the nearest enemy or boss, straight through walls

@export var speed := 950.0
@export var turn := 9.0          ## how fast it turns toward its target
@export var reach := 1400.0      ## how far it looks for something to hit
@export var lifetime := 3.0
@export var texture: Texture2D = preload("res://Sprites/Characters/Cream/cheese.png")
@export var sprite_scale := 1.0

var heading := Vector2.RIGHT
var target: Node2D
var _life := 0.0
var _done := false
var _sprite: Sprite2D


func _ready() -> void:
	z_index = 5
	_sprite = Sprite2D.new()
	_sprite.texture = texture
	_sprite.scale = Vector2.ONE * sprite_scale
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)
	# Hits like an attack, so enemies and bosses take it
	var hit := Area2D.new()
	hit.add_to_group("Playerattack")
	hit.collision_layer = 0xFF
	hit.collision_mask = 0xFF
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 14.0 * sprite_scale
	shape.shape = circle
	hit.add_child(shape)
	add_child(hit)
	hit.area_entered.connect(_on_hit)
	target = _find_target()


func _physics_process(delta: float) -> void:
	_life += delta
	if _done:
		return
	if _life > lifetime:
		_fade()
		return
	if not _alive(target):
		target = _find_target()
	if is_instance_valid(target):
		var off := _aim(target) - global_position
		var to := off.normalized()
		if off.length() < speed * 0.3:
			heading = to   # close in, no circling round it
		else:
			heading = heading.lerp(to, clampf(turn * delta, 0.0, 1.0)).normalized()
	global_position += heading * speed * delta
	_sprite.flip_h = heading.x < 0.0
	_sprite.rotation = sin(_life * 18.0) * 0.15   # flapping along


func _on_hit(area: Area2D) -> void:
	if _done:
		return
	var by := area.get_parent()
	if area.is_in_group("Enemy") or (by and "health" in by and "max_health" in by) or (is_instance_valid(target) and (by == target or area == target)):
		_done = true
		visible = false
		get_tree().create_timer(0.1, false).timeout.connect(queue_free)   # gone once it's been felt


# The nearest enemy or boss
func _find_target() -> Node2D:
	var best: Node2D = null
	var best_d := reach
	for e in get_tree().get_nodes_in_group("Enemy"):
		if e is CharacterBody2D and _alive(e):
			var d := global_position.distance_to(e.global_position)
			if d < best_d:
				best_d = d
				best = e
	for b in _bosses():
		if _alive(b):
			var d := global_position.distance_to(_aim(b))
			if d < best_d:
				best_d = d
				best = b
	return best


# Every boss on the floor: anything with health and max health (looked for once, there aren't many)
var _boss_list := []
func _bosses() -> Array:
	if _boss_list.is_empty() and get_tree().current_scene:
		for n in get_tree().current_scene.find_children("*", "", true, false):
			if "health" in n and "max_health" in n:
				_boss_list.append(n)
	return _boss_list


func _alive(n) -> bool:   # untyped, so a boss that's just been freed can't crash it
	if n == null or not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion():
		return false
	if n.get("dying") == true or n.get("hurt") == true:
		return false
	if "health" in n and float(n.health) <= 0.0:
		return false
	return true


# Where to fly at: a boss's hitbox, or the enemy itself
var _hitboxes := {}   # boss -> the area that takes its hits
func _aim(n: Node2D) -> Vector2:
	if not ("health" in n and "max_health" in n):
		return n.global_position
	if not _hitboxes.has(n):
		_hitboxes[n] = _hitbox(n)
	var a: Area2D = _hitboxes[n]
	if not is_instance_valid(a):
		return n.global_position
	for c in a.get_children():
		if c is CollisionShape2D:
			return c.global_position
	return a.global_position


# One whose handler is about getting hit, or else any area it listens to
func _hitbox(n: Node) -> Area2D:
	var any: Area2D = null
	for a in n.find_children("*", "Area2D", true, false):
		for c in a.area_entered.get_connections():
			var m := String(c.callable.get_method()).to_lower()
			if "hit" in m or "hurt" in m:
				return a
			if any == null:
				any = a
	return any


func _fade() -> void:
	_done = true
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, 0.25)
	t.finished.connect(queue_free)
