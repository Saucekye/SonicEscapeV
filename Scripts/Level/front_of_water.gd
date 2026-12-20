extends Node
# Bosses and enemies that drop into a boss arena's water fall in front of it, not behind

var water: Control
var _who := []
var _scan := 0.0
const FRONT_Z := 95   # the water's drawn at 90
const RESCAN := 0.5   # seconds between looking for bosses (later phases spawn new ones)
const CHECK_EVERY := 0.1   # seconds between checking who's dropped in (it looks through every picture of them)
var _check := 0.0


func _find() -> void:
	_who.clear()
	var chunk := water.get_parent().owner if water.get_parent() else null
	if chunk == null:
		return
	for n in chunk.find_children("*", "", true, false):
		if "health" in n and "max_health" in n and n is CanvasItem:
			_who.append(n)


func _process(delta: float) -> void:
	if not is_instance_valid(water):
		return
	_scan -= delta
	if _scan <= 0.0:
		_scan = RESCAN
		_find()
	_check -= delta
	if _check > 0.0:
		return
	_check = CHECK_EVERY
	var top := water.global_position.y - 60.0
	for n in _who + get_tree().get_nodes_in_group("Enemy"):
		if not is_instance_valid(n) or not (n is CanvasItem):
			continue   # a boss that's already gone
		# The boss and every picture of it: some move their sprite, not themselves
		for c in [n] + n.find_children("*", "Node2D", true, false):
			if c is Node2D and (c is Sprite2D or c is AnimatedSprite2D or c == n) \
					and c.global_position.y > top and not (c.z_index == FRONT_Z and not c.z_as_relative):
				c.z_as_relative = false
				c.z_index = FRONT_Z
