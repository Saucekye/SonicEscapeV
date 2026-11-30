extends Node
# Bosses and enemies that drop into a boss arena's water fall in front of it, not behind

var water: Control
var _who := []
const FRONT_Z := 95   # the water's drawn at 90


func _ready() -> void:
	var chunk := water.get_parent().owner if water.get_parent() else null
	if chunk:
		for n in chunk.find_children("*", "", true, false):
			if "health" in n and "max_health" in n and n is CanvasItem:
				_who.append(n)


func _process(_delta: float) -> void:
	if not is_instance_valid(water):
		return
	var top := water.global_position.y - 60.0
	for n in _who + get_tree().get_nodes_in_group("Enemy"):
		if not is_instance_valid(n) or not (n is CanvasItem):
			continue   # a boss that's already gone
		if n.global_position.y > top and n.z_index != FRONT_Z:
			n.z_as_relative = false
			n.z_index = FRONT_Z
	_who = _who.filter(is_instance_valid)
