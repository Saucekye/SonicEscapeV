extends Node
# While boosting, rings close by fly to you

const MAGNET_RANGE := 230.0    # rings this close fly to you while boosting
const MAGNET_SPEED := 600.0    # ...this much faster than you (lower = they drift in slower)


func _process(delta: float) -> void:
	for ch in get_tree().get_nodes_in_group("all_characters"):
		if ch is CharacterBody2D and is_instance_valid(ch) and bool(ch.get("is_boosting")) and ch.is_visible_in_tree():
			_magnet(ch, delta)


# The middle of the character's picture
func _sprite_centre(ch: Node2D) -> Vector2:
	var sp := ch.get_node_or_null("Sprite2D") as Sprite2D
	if sp == null or sp.texture == null:
		return ch.global_position
	return sp.get_global_transform() * sp.get_rect().get_center()


# Rings close by fly to you (and keep up, however fast you're going)
func _magnet(ch: Node2D, delta: float) -> void:
	var me := _sprite_centre(ch)
	var speed: float = MAGNET_SPEED + (ch.velocity.length() if "velocity" in ch else 0.0)
	var catcher: Area2D = null
	for area in get_tree().get_nodes_in_group("Rings"):
		var ring := area.get_parent() as Node2D
		if ring == null or ring.get("_collected") or ring.get("loss"):
			continue
		var d := me - ring.global_position
		var dist := d.length()
		if dist > MAGNET_RANGE:
			continue
		var k := 1.0 - dist / MAGNET_RANGE
		ring.global_position += d / maxf(dist, 0.001) * minf(speed * (0.35 + k) * delta, dist)
		if ring.global_position.distance_to(me) < 24.0 and ring.has_method("_on_node_2d_area_entered"):
			if catcher == null:
				catcher = _player_area(ch)
			if catcher:
				ring._on_node_2d_area_entered(catcher)   # caught


func _player_area(ch: Node) -> Area2D:
	for c in ch.find_children("*", "Area2D", true, false):
		if c.is_in_group("Player"):
			return c
	return null
