extends RefCounted
# Flowery's running fight, like the Sonic Advance 2 bosses: the floor flies by, you're always
# running (let go and you keep running in place, right to get ahead, left to drop back), and he
# drops back to you now and then so you can catch him.


# Everyone runs in place this fast; the floor scrolls the same speed so feet match the ground
static func run(players: Array, speed: float, delta: float) -> void:
	for p in players:
		if p is CharacterBody2D and is_instance_valid(p):
			p.set("treadmill", speed)
			# move_and_collide respects walls, so you can't be pushed out of the arena
			p.move_and_collide(Vector2.LEFT * speed * delta)


# Back to normal (cutscenes, the black screen parts, the end)
static func stop(tree: SceneTree) -> void:
	if tree == null:
		return
	for p in tree.get_nodes_in_group("all_characters"):
		if is_instance_valid(p) and p.get("treadmill") != null:
			p.set("treadmill", 0.0)


static func floor_speed(arena: Node, speed: float) -> void:
	if arena == null:
		return
	for n in arena.get_children():
		if n is FlowerPlatformSpawner:
			n.scroll_speed = speed


# He falls back to you, hangs there for a bit (your chance to hit him, his hitbox gets bigger),
# then races ahead again. Takes "time" seconds in all and ends back home.
static func catch_up(boss: Node, sprite: Node2D, home: Vector2, player: Node2D, time: float, gap: float, drop: float,
		hitbox: Node2D = null, hit_scale := 1.0) -> Tween:
	if player == null or not is_instance_valid(player) or time < 0.6:
		return null
	var back := Vector2(maxf(player.global_position.x + gap, home.x - 900.0), lerpf(home.y, player.global_position.y - 70.0, drop))
	if back.x >= home.x - 40.0:
		return null # you're already up by him
	var tw := boss.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(time * 0.05)
	tw.tween_property(sprite, "global_position", back, time * 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)   # swoops in and eases to a stop
	if hitbox:
		tw.tween_callback(func() -> void:
			if is_instance_valid(hitbox):
				hitbox.scale = Vector2.ONE * hit_scale)
	tw.tween_interval(time * 0.5)
	if hitbox:
		tw.tween_callback(func() -> void:
			if is_instance_valid(hitbox):
				hitbox.scale = Vector2.ONE)
	tw.tween_property(sprite, "global_position", home, time * 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)   # pulls away and eases in
	return tw
